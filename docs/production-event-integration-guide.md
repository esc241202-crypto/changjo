# Production Event Integration Guide

이 문서는 다른 프로젝트에서도 동일한 결과를 재현할 수 있도록, 현재 적용된 변경 사항을 단계별로 정리한 통합 가이드입니다. 목표는 PLC 업데이트 이후 랜덤 품목/불량 여부를 이벤트로 기록하고, 대시보드가 이 이벤트만을 집계해 표시하도록 하는 것입니다.

## 결과 요약
- 데이터 수집: `dbo.ProductionEvent` 테이블에 이벤트(품목 랜덤, 수량 +1, 불량 Y/N)를 기록
- API 응답: `/api/production`은 `ProductionEvent`만 집계해 반환(날짜+품목별 수량/불량 합계)
- UI: 기존 대시보드는 `/api/production` 결과를 그대로 표시(변경 없음)

## 사전 준비
- SQL Server가 동작 중이며 대상 DB가 선택되어 있어야 함(예: `smartgreen_total`)
- 앱이 DB 접속 정보를 `.env.local` 등에서 올바르게 읽고 있어야 함
- 권한: 이벤트 프로시저 실행 권한이 PLC/시뮬레이터 로그인에 부여되어야 함

## 1) SQL: 이벤트 테이블과 랜덤 이벤트 프로시저 생성
- 실행 파일: `docs/sql/production_events.sql`
- 동일 내용을 아래 스니펫으로도 실행 가능

```sql
USE [smartgreen_total];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID('dbo.ProductionEvent','U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionEvent (
    id         int            IDENTITY(1,1) PRIMARY KEY,
    vendor     varchar(50)    NOT NULL DEFAULT('DEFAULT'),
    event_time datetime2(0)   NOT NULL DEFAULT(sysdatetime()),
    work_date  date           NOT NULL DEFAULT(CAST(getdate() AS date)),
    item_name  nvarchar(100)  NOT NULL,
    qty        int            NOT NULL DEFAULT(1),
    defect_yn  char(1)        NOT NULL CHECK (defect_yn IN ('Y','N')),
    created_at datetime2(0)   NOT NULL DEFAULT(sysdatetime())
  );
END
GO

CREATE OR ALTER PROCEDURE dbo.sp_AppendProductionEvent_Random
  @vendor varchar(50) = 'DEFAULT'
AS
BEGIN
  SET NOCOUNT ON;

  DECLARE @items TABLE (
    rn int IDENTITY(1,1) PRIMARY KEY,
    item_name nvarchar(100),
    defect_prob decimal(5,2) -- percentage
  );
  INSERT @items(item_name, defect_prob)
  VALUES (N'Ø50', 1.50), (N'Ø80', 1.00), (N'Ø100', 0.80), (N'Ø150', 2.00);

  DECLARE @count int = (SELECT COUNT(*) FROM @items);
  DECLARE @idx int = (ABS(CHECKSUM(NEWID())) % @count) + 1;

  DECLARE @picked_item nvarchar(100);
  DECLARE @picked_prob decimal(5,2);
  SELECT @picked_item = item_name, @picked_prob = defect_prob FROM @items WHERE rn = @idx;

  DECLARE @r float = RAND(CHECKSUM(NEWID()));
  DECLARE @is_defect bit = CASE WHEN (@r * 100.0) < @picked_prob THEN 1 ELSE 0 END;

  INSERT INTO dbo.ProductionEvent(vendor, event_time, work_date, item_name, qty, defect_yn)
  VALUES(@vendor, SYSDATETIME(), CAST(GETDATE() AS date), @picked_item, 1, CASE WHEN @is_defect = 1 THEN 'Y' ELSE 'N' END);
END
GO

-- 권한(환경에 맞게 조정)
GRANT EXECUTE ON dbo.sp_AppendProductionEvent_Random TO public;
GO
```

### 1-1) 시간대별 품목 스케줄(선택)
- 파일: `docs/sql/item_slot_config.sql` 실행
- 목적: 시간대(시 단위)별로 특정 품목만 생성되도록 제어
- 동작: `sp_AppendProductionEvent_Random`가 실행 시점의 시(hour)를 기준으로 `ItemSlotConfig`를 우선 조회하여 해당 시간대/벤더에 매핑된 품목을 선택합니다. 매핑이 없으면 기존 랜덤 품목 셋으로 폴백합니다.

샘플 스케줄(설치 스크립트에 포함):
```
INSERT INTO dbo.ItemSlotConfig(vendor, start_hour, end_hour, item_name, defect_prob, enabled)
VALUES
('DEFAULT', 0, 5,  N'Ø50',  1.50, 1),
('DEFAULT', 6, 13, N'Ø80',  1.00, 1),
('DEFAULT', 14,21, N'Ø150', 2.00, 1),
('DEFAULT', 22,23, N'Ø100', 0.80, 1);
```
- 교차 자정(예: 22~03)도 지원됩니다(`start_hour > end_hour`로 등록 시 처리).
- 벤더별로 다른 스케줄이 필요하면 `vendor` 값을 바꿔 다건 등록하세요.

## 2) PLC 경로 연결: 기존 프로시저 또는 트리거
PLC/시뮬레이터가 반드시 테이블 직접 `UPDATE`가 아닌 “프로시저 또는 트리거” 경로를 타야 이벤트가 생성됩니다. 두 가지 옵션 중 하나를 선택하세요(중복 방지를 위해 둘 중 하나만 사용 권장).

### 옵션 A: 기존 운영 프로시저에 이벤트 호출 추가
- 예시 파일: `docs/sql/patch_P_Device_M_append_event.sql`
- 원리: `P_Device_M`/`P_Device_V`의 `InsertData:` 및 `UpdateData:` 처리 직후에 아래 한 줄 추가

```sql
-- D0006 업데이트일 때만 호출(패치 파일에 포함)
DECLARE @prevCurVal varchar(100);
SELECT @prevCurVal = curVal FROM Device WHERE deviceId = @deviceId;

IF @plcAddr = 'D0006' AND ISNULL(@prevCurVal,'') <> ISNULL(@curVal,'')
BEGIN
  EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
END
```

- 벤더가 필요하면 프로시저 인자 또는 `Device` 테이블에서 조회해 채워 넣을 수 있습니다.

### 옵션 B: `Device` 트리거로 강제 이벤트 생성
- 테이블 직접 갱신 경로를 바꾸기 어려울 때 사용(성능/중복 관리 고려 필요)

```sql
CREATE OR ALTER TRIGGER dbo.trg_Device_append_event
ON dbo.Device
AFTER INSERT, UPDATE
AS
BEGIN
  SET NOCOUNT ON;
  -- D0006 갱신(값 변경)일 때만 생성
  IF EXISTS (
    SELECT 1 FROM INSERTED i
    JOIN DELETED d ON d.deviceId = i.deviceId
    WHERE i.plcAddr = 'D0006' AND ISNULL(i.curVal,'') <> ISNULL(d.curVal,'')
  )
  BEGIN
    EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
  END
END
GO
```

> 주의: 옵션 A와 B를 동시에 사용하면 이벤트가 2배로 쌓일 수 있습니다. 반드시 하나만 활성화하세요.

## 3) API: 이벤트만 집계하도록 수정
- 대상 파일: `app/api/production/route.ts`
- 핵심 쿼리: `ProductionEvent`에서 날짜+품목별로 집계

```ts
const result = await request.query(`
  SELECT 
    e.work_date,
    e.item_name,
    SUM(e.qty) AS qty,
    SUM(CASE WHEN e.defect_yn = 'Y' THEN 1 ELSE 0 END) AS defects
  FROM dbo.ProductionEvent AS e WITH (NOLOCK)
  WHERE e.work_date BETWEEN @startDate AND @endDate
    AND e.vendor = @vendor
  GROUP BY e.work_date, e.item_name
  ORDER BY e.work_date ASC, e.item_name ASC;
`);

// 결과가 없으면 빈 배열 반환(다른 테이블로의 폴백 제거)
if (tableRows && tableRows.length > 0) {
  return NextResponse.json(tableRows);
}
return NextResponse.json([]);
```

## 4) 검증 절차
- 수동 테스트:
  - `EXEC dbo.sp_AppendProductionEvent_Random;`
  - `SELECT TOP 5 * FROM dbo.ProductionEvent ORDER BY id DESC;`로 생성 확인
- PLC/시뮬레이터 경로:
  - 옵션 A: `P_Device_M`/`P_Device_V` 호출 후 이벤트 생성 확인
  - 옵션 B: `Device` 트리거가 동작해 이벤트 생성 확인
- API/대시보드:
  - `GET http://localhost:3001/api/production?vendor=DEFAULT&start=YYYY-MM-DD&end=YYYY-MM-DD`
  - 프런트 개발 서버 기동 후 대시보드에서 수치 반영 확인(`npm run dev` → `http://localhost:3000/`)

## 5) 운영 팁/조정 포인트
- 품목/불량 확률 변경: `sp_AppendProductionEvent_Random` 내부의 `@items` 값을 수정
- 벤더 고정: 벤더 분리 DB면 `'DEFAULT'` 고정으로 충분
- 증가량 반영: 한 번의 PLC 업데이트로 생산이 N 증가하면 프로시저 내부에서 N번 호출로 이벤트 누적 가능
- 권한: PLC 로그인에 `GRANT EXECUTE ON dbo.sp_AppendProductionEvent_Random` 필요
- 중복 방지: 트리거와 프로시저를 동시에 쓰지 않기, 필요 시 `devicelog`의 키를 `ProductionEvent`에 참조로 저장해 중복 제어
- 성능: 이벤트가 많아지면 주기적 아카이브/파티셔닝 검토

## 6) 참고 파일 목록
- `docs/sql/production_events.sql`: 이벤트 테이블/프로시저 생성 스크립트
- `docs/sql/patch_P_Device_M_append_event.sql`: `P_Device_M`에 이벤트 호출 추가 예시
- `app/api/production/route.ts`: 이벤트 집계로 API 수정된 코드

이 가이드의 순서대로 적용하면, 다른 프로젝트에서도 동일하게 이벤트 기반 생산 데이터가 대시보드에 표시됩니다.
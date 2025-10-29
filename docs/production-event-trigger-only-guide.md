# Trigger-Only Production Event Setup (D0006 Gate)

이 문서는 다른 프로젝트에서도 에이전트가 그대로 적용할 수 있도록, “트리거만 사용”하는 최종 구성을 단계별로 정리합니다. 목표는 `Device` 테이블에서 `plcAddr='D0006'`이 실제로 바뀔 때만 생산 이벤트를 쌓는 것입니다.

## 사전 준비
- 대상 DB 선택(예: `smartgreen_total`)
- 적용 계정이 `CREATE/ALTER PROCEDURE`, `CREATE/ALTER TRIGGER` 권한을 가짐
- 애플리케이션/PLC 로그인에 실행 권한을 부여할 준비

## 1) 이벤트 테이블/프로시저 설치
- 실행 파일: `docs/sql/production_events.sql`
- 내용: `dbo.ProductionEvent` 테이블과 `dbo.sp_AppendProductionEvent_Random` 프로시저 생성
- 특이사항: 시간대별 품목 스케줄 테이블(`ItemSlotConfig`)이 있으면 해당 시간의 품목을 우선 선택하고, 없으면 랜덤 품목셋으로 폴백함

선택: 시간대 스케줄
- 실행 파일: `docs/sql/item_slot_config.sql`
- 목적: 시간대(시 단위)별로 품목/불량확률을 지정하고 활성화(`enabled=1`)

## 2) D0006 전용 트리거 설치/활성화
- 실행 파일: `docs/sql/trg_Device_append_event_D0006.sql`
- 동작: `dbo.Device`에서 `AFTER UPDATE` 시, `plcAddr='D0006'`이고 `curVal`이 실제 변경된 경우에만 이벤트 생성
- 기본 호출: `sp_AppendProductionEvent_Random @vendor='DEFAULT'`

필요 시 변경(벤더 로트/중량 시나리오):
- 먼저 벤더 스키마/프로시저 설치: `docs/sql/production_events_vendor_lot_weight.sql`
- 트리거 내부에서 아래로 변경
```
-- Option B: Vendor lot weight based on D0013
EXEC dbo.sp_AppendProductionEvent_FromDevice_D0013
    @lot_no = NULL,
    @work_time_min = 0.0,
    @rework_yn = 'N';
```
- 필요하면 `@device_id`를 전달하도록 트리거를 수정하세요.

## 3) 기존 운영 프로시저에서 이벤트 호출 제거
중복 방지를 위해 `P_Device_M`/`P_Device_V` 등 기존 프로시저 내부의 이벤트 호출을 제거합니다.
- 제거 대상 예시(주석/삭제):
```
-- IF @plcAddr = 'D0006' AND ...
-- BEGIN
--   EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
-- END
```
- 운영 환경에 따라 절차 본문이 다를 수 있으므로, `sp_AppendProductionEvent_%` 문자열을 검색해 해당 호출 블록만 제거하세요.

## 4) 권한 설정
- 랜덤 이벤트: `GRANT EXECUTE ON dbo.sp_AppendProductionEvent_Random TO [app_or_plc_login];`
- 벤더 로트/중량: `GRANT EXECUTE ON dbo.sp_AppendProductionEvent_FromDevice_D0013 TO [app_or_plc_login];`

## 5) 검증 절차
- D0006이 아닌 주소 업데이트: 이벤트 생성 안 됨
```
EXEC dbo.P_Device_M @MODE='U', @deviceId='M01', @plcAddr='D0013', @curVal='123', @remark='', @useYN='Y';
```
- D0006 동일 값 업데이트: 이벤트 생성 안 됨
```
EXEC dbo.P_Device_M @MODE='U', @deviceId='M01', @plcAddr='D0006', @curVal='123', @remark='', @useYN='Y';
```
- D0006 값 변경: 이벤트 1건 생성
```
EXEC dbo.P_Device_M @MODE='U', @deviceId='M01', @plcAddr='D0006', @curVal='456', @remark='', @useYN='Y';
```
- 확인:
```
SELECT TOP (10) * FROM dbo.ProductionEvent ORDER BY created_at DESC;
```

## 5-1) 문제 해결 체크리스트
- 스크립트 실행 DB 확인: 맨 앞에 `USE [smartgreen_total];`를 실행한 뒤 진행했는지 확인
  - 현재 DB 확인: `SELECT DB_NAME();`
- 트리거 설치 여부/상태 확인:
  ```
  SELECT name, is_disabled
  FROM sys.triggers
  WHERE parent_id = OBJECT_ID('dbo.Device');
  ```
  - `trg_Device_append_event_D0006`가 목록에 있고 `is_disabled = 0`인지 확인
- 이벤트 테이블 존재 확인:
  ```
  SELECT OBJECT_ID('dbo.ProductionEvent','U') AS production_event_object_id;
  ```
- 직접 업데이트로 트리거 발화 테스트(프로시저 경유 대신):
  ```
  UPDATE dbo.Device
  SET curVal = CASE WHEN curVal = '0' THEN '1' ELSE '0' END
  WHERE deviceId = 'M01' AND plcAddr = 'D0006';

  SELECT TOP (10) * FROM dbo.ProductionEvent ORDER BY created_at DESC;
  ```
- 대소문자/공백 문제 회피: 트리거는 `UPPER(plcAddr) = 'D0006'`로 비교하도록 구성됨
- 권한 오류 여부: 이벤트 생성 실패 시 업데이트가 롤백되며 오류가 발생함 → 애플리케이션/PLC 로그인에 아래 권한이 있어야 함
  - `GRANT EXECUTE ON dbo.sp_AppendProductionEvent_Random TO [app_or_plc_login];`
  - 벤더 시나리오 사용 시: `GRANT EXECUTE ON dbo.sp_AppendProductionEvent_FromDevice_D0013 TO [app_or_plc_login];`
- 다중 행 업데이트에서 행 단위 이벤트가 필요하면 트리거의 주석 블록(Row-level events)을 활성화하세요.

## 6) 운영 팁/주의사항
- 중복 방지: 트리거와 절차 내 호출을 동시에 쓰지 않기(이번 가이드는 트리거만 사용)
- 컬럼명 확인: 트리거가 참조하는 `deviceId`, `plcAddr`, `curVal` 등이 실제 스키마와 맞는지 점검
- 품목/불량 확률 조정: `sp_AppendProductionEvent_Random` 내부 또는 `ItemSlotConfig`에서 변경
- 성능: 잦은 업데이트 환경에서는 트리거로 초당 다수의 이벤트가 생성될 수 있음 → 필요 시 배치/아카이브 설계
- 권한: PLC/앱 로그인에 실행 권한을 부여하지 않으면 트리거 내 프로시저 호출이 실패할 수 있음

## 7) 적용 파일(순서)
- `docs/sql/production_events.sql` → `docs/sql/item_slot_config.sql`(선택) → `docs/sql/production_events_vendor_lot_weight.sql`(선택) → `docs/sql/trg_Device_append_event_D0006.sql`
- 이후 기존 운영 프로시저에서 `sp_AppendProductionEvent_%` 호출 제거

이 가이드의 순서대로 실행하면, 다른 프로젝트에서도 `D0006` 값 변경을 트리거로 감지해 이벤트를 정확히 1회 생성하는 구성이 재현됩니다.
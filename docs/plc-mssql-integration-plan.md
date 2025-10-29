# PLC → MSSQL → Dashboard 간소화 설계(v1, 다중 업체 재사용)

## 1) 목표
- 최소 구성으로 빠르게 운영: `Device`, `DeviceLog`만 사용해도 집계/표시 가능.
- 복제 프로젝트(업체별)도 설정 파일만 교체하여 동일 코드 재사용.
- 화면 포맷 고정: `date | item | qty | defects | defect_rate`.

## 2) 핵심 아이디어
- 사전 집계/스케줄러 없이, **요청 시 계산(on‑demand)**.
- 업체별 차이는 **설정 파일(`vendors.json`)**로 처리.
- 불량률은 서버 또는 클라이언트에서 `qty>0 ? (defects/qty)*100 : 0` 계산.

## 3) 데이터 흐름
- PLC → `P_DeviceLog_M(deviceId, val)` → 값 변경 시 `DeviceLog(regDt, regTim, deviceId, val)` 적재.
- API 호출 시 기간 내 로그를 읽어 일자별로 `qty/defects` 계산.
- UI는 동일 포맷으로 수신하여 표/차트 바인딩.

## 4) 최소 스키마(존치)
- `Device(deviceId, deviceNm, plcAddr, curVal, useYN, editdate, ...)`
- `DeviceLog(idx, regDt, regTim, deviceId, val)`
- 추가 테이블 불필요(초기 단계).

## 5) 설정 파일(`config/vendors.json`)
- 예시:
```json
{
  "ACME": {
    "workCounterDeviceId": "D0006",
    "defectCounterDeviceId": "D0010",
    "items": [{ "itemCode": "ITEM-A", "deviceId": "D0006" }]
  },
  "BETA": {
    "workCounterDeviceId": "X1001",
    "items": [{ "itemCode": "ITEM-B" }]
  }
}
```
- 필수: `workCounterDeviceId`
- 선택: `defectCounterDeviceId`, `items`(장치→품목 매핑 필요 시만)

## 6) 집계 규칙(단순 명확)
- 수량(`qty`): 같은 날 범위에서 `MAX(0, val - LAG(val))`의 합. 감소/리셋은 무시.
- 불량(`defects`): `defectCounterDeviceId`가 있으면 동일 방식 합, 없으면 `0`.
- 불량률(`defect_rate`): `qty > 0 ? (defects / qty) * 100 : 0`.
- SQL 예시(개념):
```sql
;WITH logs AS (
  SELECT CAST(dbo.F_RegToDatetime(regDt, regTim) AS DATE) AS work_date,
         val,
         LAG(val) OVER (ORDER BY regDt, regTim) AS prev_val
  FROM DeviceLog
  WHERE deviceId = @workCounterId
    AND CAST(dbo.F_RegToDatetime(regDt, regTim) AS DATE) BETWEEN @start AND @end
), deltas AS (
  SELECT work_date,
         CASE WHEN prev_val IS NULL THEN 0
              WHEN val > prev_val THEN val - prev_val
              ELSE 0 END AS delta
  FROM logs
)
SELECT work_date, SUM(delta) AS qty
FROM deltas
GROUP BY work_date;
```
- 함수가 없다면 Node에서 일시 변환+증가분 계산(JS)로 처리 가능.

## 7) API 계약(단일 엔드포인트)
- `GET /api/production?vendor=ACME&start=YYYY-MM-DD&end=YYYY-MM-DD`
- 응답: `[ { date, item, qty, defects, defect_rate } ]`
- 내부: `vendors.json`에서 `work/defect` 카운터 조회 → `DeviceLog` 읽기 → 일자별 합산 → 반환.

## 8) 구현 순서(바로 적용)
1. `lib/mssql.ts` 작성: 커넥션 풀(`.env.local`에 `MSSQL_*` 변수).
2. `config/vendors.json` 생성: 업체별 카운터/품목 매핑.
3. `app/api/production/route.ts` 구현: on‑demand 집계(API).
4. 프론트: 기존 `getProductionData()`를 새 API로 교체. 표/차트 바인딩 유지.
5. 테스트: 벤더 1~2개로 기간 조회, `qty/defects/defect_rate` 검증.

## 9) 확장 경로(필요 시에만)
- 로그가 매우 많거나 복잡 규칙 필요: 그때 `ProductionFact` 같은 사전 집계 테이블과 SQL Agent Job 도입.
- 다중 품목/라인 세밀화: 추후 `VendorDeviceMap` 테이블 추가.

## 10) 운영 체크리스트
- 인덱스: `DeviceLog(deviceId, regDt, regTim)`.
- 안정성: `WITH (NOLOCK)` 사용 시 더티 리드 허용 범위 확인.
- 관찰: 최근 24h 로그량, API 응답시간, 결측일 처리(`qty=0` → `defect_rate=0`).
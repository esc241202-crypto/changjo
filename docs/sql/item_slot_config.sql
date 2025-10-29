/*
ItemSlotConfig: 시간대별 품목 생성 스케줄 구성 테이블
- 시간(HOUR) 단위로 특정 품목만 생성하도록 제어
- dbo.sp_AppendProductionEvent_Random 에서 우선 조회되어 적용됨

필드 설명:
- id: PK
- vendor: 벤더 식별(기본 'DEFAULT')
- start_hour, end_hour: 적용 시간대(0~23). 교차 자정 구간 지원
- item_name: 생성할 품목명
- defect_prob: 불량 확률(%)
- enabled: 사용 여부
*/

IF OBJECT_ID('dbo.ItemSlotConfig','U') IS NULL
BEGIN
  CREATE TABLE dbo.ItemSlotConfig (
    id          int           IDENTITY(1,1) PRIMARY KEY,
    vendor      varchar(50)   NOT NULL DEFAULT('DEFAULT'),
    start_hour  tinyint       NOT NULL,
    end_hour    tinyint       NOT NULL,
    item_name   nvarchar(100) NOT NULL,
    defect_prob decimal(5,2)  NOT NULL,
    enabled     bit           NOT NULL DEFAULT(1)
  );
END
GO

-- 샘플 스케줄(필요에 맞게 수정하세요)
-- 00:00-05:59 Ø50, 06:00-13:59 Ø80, 14:00-21:59 Ø150, 22:00-23:59 Ø100
INSERT INTO dbo.ItemSlotConfig(vendor, start_hour, end_hour, item_name, defect_prob, enabled)
VALUES
('DEFAULT', 0, 5,  N'Ø50',  1.50, 1),
('DEFAULT', 6, 13, N'Ø80',  1.00, 1),
('DEFAULT', 14,21, N'Ø150', 2.00, 1),
('DEFAULT', 22,23, N'Ø100', 0.80, 1);
GO

/* 운영 팁
- 교차 자정(예: 22~03)의 경우 start_hour > end_hour로 등록하면 자동 처리됩니다.
- 벤더별 다른 스케줄이 필요하면 vendor 값을 바꿔 다건 등록하세요.
- 비활성화하려면 enabled=0으로 설정하세요.
*/
GO
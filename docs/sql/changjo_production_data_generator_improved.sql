-- 창조정밀 생산실적 데이터 생성 스크립트 (개선된 버전)
-- 기간: 2025년 9월 22일 ~ 10월 2일, 10월 10일 ~ 10월 29일 (평일만)
-- 일별 총 생산량: 150~166개 (평균 158개)
-- 불량률: 1.6~2.0% (평균 1.8%)

-- 기존 데이터 삭제
DELETE FROM ProductionEvent WHERE work_date >= '2025-09-22';

-- 변수 선언
DECLARE @CurrentDate DATE;
DECLARE @EndDate1 DATE = '2025-10-02';  -- 첫 번째 기간 종료
DECLARE @StartDate2 DATE = '2025-10-10'; -- 두 번째 기간 시작
DECLARE @EndDate2 DATE = '2025-10-29';   -- 두 번째 기간 종료
DECLARE @DailyTotal INT;
DECLARE @DailyDefectRate FLOAT;
DECLARE @ItemCode NVARCHAR(50);
DECLARE @ItemName NVARCHAR(200);
DECLARE @ItemProduction INT;
DECLARE @ItemDefects INT;
DECLARE @EventCounter INT;
DECLARE @EventTime DATETIME;

-- 품목 리스트 테이블 생성
DECLARE @Items TABLE (
    ItemCode NVARCHAR(50),
    ItemName NVARCHAR(200),
    Weight FLOAT
);

-- 지정된 6개 품목 삽입
INSERT INTO @Items VALUES 
('SGP-75x75x3.2', 'SGP 각형각관 75 x 75 x 3.2T (KS D 3507)', 1.0),
('SGP-50x50x2.3', 'SGP 각형각관 50 x 50 x 2.3T (KS D 3507)', 1.0),
('STK400-80x80x3.2', 'STK400 각형각관 80 x 80 x 3.2T (KS D 3556)', 1.0),
('STK400-100x100x4.5', 'STK400 각형각관 100 x 100 x 4.5T (KS D 3556)', 1.0),
('STK400-60x60x2.3', 'STK400 각형각관 60 x 60 x 2.3T (KS D 3556)', 1.0),
('SGP-100x100x4.0', 'SGP 각형각관 100 x 100 x 4.0T (KS D 3507)', 1.0);

-- 첫 번째 기간: 2025년 9월 22일 ~ 10월 2일
SET @CurrentDate = '2025-09-22';

WHILE @CurrentDate <= @EndDate1
BEGIN
    -- 평일만 처리 (월요일=2, 화요일=3, 수요일=4, 목요일=5, 금요일=6)
    IF DATEPART(WEEKDAY, @CurrentDate) BETWEEN 2 AND 6
    BEGIN
        -- 일별 총 생산량: 150~166개 (평균 158개)
        SET @DailyTotal = 150 + (ABS(CHECKSUM(NEWID())) % 17);
        
        -- 일별 불량률: 1.6~2.0% (평균 1.8%)
        SET @DailyDefectRate = 1.6 + (ABS(CHECKSUM(NEWID())) % 41) * 0.01;
        
        -- 일별 전체 불량 수량 계산
        DECLARE @TotalDailyDefects INT = ROUND(@DailyTotal * @DailyDefectRate / 100.0, 0);
        DECLARE @RemainingDefects INT = @TotalDailyDefects;
        DECLARE @ItemIndex INT = 1;
        DECLARE @TotalItems INT = 6;
        
        -- 각 품목별 생산량 분배
        DECLARE item_cursor CURSOR FOR 
        SELECT ItemCode, ItemName FROM @Items;
        
        OPEN item_cursor;
        FETCH NEXT FROM item_cursor INTO @ItemCode, @ItemName;
        
        WHILE @@FETCH_STATUS = 0
        BEGIN
            -- 품목별 생산량 (전체의 1/6 + 랜덤 변동)
            SET @ItemProduction = (@DailyTotal / 6) + (ABS(CHECKSUM(NEWID())) % 11) - 5;
            IF @ItemProduction < 1 SET @ItemProduction = 1;
            
            -- 품목별 불량 수량 분배 (남은 불량을 랜덤하게 분배)
            IF @ItemIndex = @TotalItems
                -- 마지막 품목은 남은 모든 불량 할당
                SET @ItemDefects = @RemainingDefects;
            ELSE
                -- 남은 불량의 일부를 랜덤하게 할당 (0 ~ 남은 불량의 절반)
                SET @ItemDefects = ABS(CHECKSUM(NEWID())) % ((@RemainingDefects / (@TotalItems - @ItemIndex + 1)) + 1);
            
            -- 불량 수량이 생산량을 초과하지 않도록 제한
            IF @ItemDefects > @ItemProduction
                SET @ItemDefects = @ItemProduction;
            
            SET @RemainingDefects = @RemainingDefects - @ItemDefects;
            
            -- 개별 생산 이벤트 생성
            SET @EventCounter = 1;
            WHILE @EventCounter <= @ItemProduction
            BEGIN
                -- 8시간 근무시간 내 랜덤 시간 생성 (09:00 ~ 17:00)
                SET @EventTime = DATEADD(MINUTE, 
                    540 + (ABS(CHECKSUM(NEWID())) % 480), 
                    CAST(@CurrentDate AS DATETIME));
                
                -- 생산 이벤트 삽입
                INSERT INTO ProductionEvent (
                    vendor,
                    event_time,
                    work_date,
                    item_name,
                    qty,
                    defect_yn,
                    created_at
                ) VALUES (
                    'DEFAULT',
                    @EventTime,
                    @CurrentDate,
                    @ItemName,
                    1,
                    CASE WHEN @EventCounter <= @ItemDefects THEN 'Y' ELSE 'N' END,
                    SYSDATETIME()
                );
                
                SET @EventCounter = @EventCounter + 1;
            END;
            
            SET @ItemIndex = @ItemIndex + 1;
            FETCH NEXT FROM item_cursor INTO @ItemCode, @ItemName;
        END;
        
        CLOSE item_cursor;
        DEALLOCATE item_cursor;
    END;
    
    SET @CurrentDate = DATEADD(DAY, 1, @CurrentDate);
END;

-- 두 번째 기간: 2025년 10월 10일 ~ 10월 29일
SET @CurrentDate = @StartDate2;

WHILE @CurrentDate <= @EndDate2
BEGIN
    -- 평일만 처리 (월요일=2, 화요일=3, 수요일=4, 목요일=5, 금요일=6)
    IF DATEPART(WEEKDAY, @CurrentDate) BETWEEN 2 AND 6
    BEGIN
        -- 일별 총 생산량: 150~166개 (평균 158개)
        SET @DailyTotal = 150 + (ABS(CHECKSUM(NEWID())) % 17);
        
        -- 일별 불량률: 1.6~2.0% (평균 1.8%)
        SET @DailyDefectRate = 1.6 + (ABS(CHECKSUM(NEWID())) % 41) * 0.01;
        
        -- 일별 전체 불량 수량 계산
        DECLARE @TotalDailyDefects2 INT = ROUND(@DailyTotal * @DailyDefectRate / 100.0, 0);
        DECLARE @RemainingDefects2 INT = @TotalDailyDefects2;
        DECLARE @ItemIndex2 INT = 1;
        DECLARE @TotalItems2 INT = 6;
        
        -- 각 품목별 생산량 분배
        DECLARE item_cursor2 CURSOR FOR 
        SELECT ItemCode, ItemName FROM @Items;
        
        OPEN item_cursor2;
        FETCH NEXT FROM item_cursor2 INTO @ItemCode, @ItemName;
        
        WHILE @@FETCH_STATUS = 0
        BEGIN
            -- 품목별 생산량 (전체의 1/6 + 랜덤 변동)
            SET @ItemProduction = (@DailyTotal / 6) + (ABS(CHECKSUM(NEWID())) % 11) - 5;
            IF @ItemProduction < 1 SET @ItemProduction = 1;
            
            -- 품목별 불량 수량 분배 (남은 불량을 랜덤하게 분배)
            IF @ItemIndex2 = @TotalItems2
                -- 마지막 품목은 남은 모든 불량 할당
                SET @ItemDefects = @RemainingDefects2;
            ELSE
                -- 남은 불량의 일부를 랜덤하게 할당 (0 ~ 남은 불량의 절반)
                SET @ItemDefects = ABS(CHECKSUM(NEWID())) % ((@RemainingDefects2 / (@TotalItems2 - @ItemIndex2 + 1)) + 1);
            
            -- 불량 수량이 생산량을 초과하지 않도록 제한
            IF @ItemDefects > @ItemProduction
                SET @ItemDefects = @ItemProduction;
            
            SET @RemainingDefects2 = @RemainingDefects2 - @ItemDefects;
            
            -- 개별 생산 이벤트 생성
            SET @EventCounter = 1;
            WHILE @EventCounter <= @ItemProduction
            BEGIN
                -- 8시간 근무시간 내 랜덤 시간 생성 (09:00 ~ 17:00)
                SET @EventTime = DATEADD(MINUTE, 
                    540 + (ABS(CHECKSUM(NEWID())) % 480), 
                    CAST(@CurrentDate AS DATETIME));
                
                -- 생산 이벤트 삽입
                INSERT INTO ProductionEvent (
                    vendor,
                    event_time,
                    work_date,
                    item_name,
                    qty,
                    defect_yn,
                    created_at
                ) VALUES (
                    'DEFAULT',
                    @EventTime,
                    @CurrentDate,
                    @ItemName,
                    1,
                    CASE WHEN @EventCounter <= @ItemDefects THEN 'Y' ELSE 'N' END,
                    SYSDATETIME()
                );
                
                SET @EventCounter = @EventCounter + 1;
            END;
            
            SET @ItemIndex2 = @ItemIndex2 + 1;
            FETCH NEXT FROM item_cursor2 INTO @ItemCode, @ItemName;
        END;
        
        CLOSE item_cursor2;
        DEALLOCATE item_cursor2;
    END;
    
    SET @CurrentDate = DATEADD(DAY, 1, @CurrentDate);
END;

-- 생성된 데이터 요약 조회
SELECT 
    '데이터 생성 완료' AS Status,
    COUNT(*) AS TotalRecords,
    MIN(work_date) AS StartDate,
    MAX(work_date) AS EndDate,
    COUNT(DISTINCT work_date) AS WorkingDays,
    AVG(CAST(qty AS FLOAT)) AS AvgDailyProduction,
    AVG(CASE WHEN defect_yn = 'Y' THEN 100.0 ELSE 0.0 END) AS AvgDefectRate
FROM ProductionEvent 
WHERE work_date >= '2025-09-22';

-- 일별 생산량 및 불량률 확인
SELECT 
    work_date,
    COUNT(*) AS DailyTotal,
    SUM(CASE WHEN defect_yn = 'Y' THEN 1 ELSE 0 END) AS DailyDefects,
    CAST(SUM(CASE WHEN defect_yn = 'Y' THEN 1 ELSE 0 END) * 100.0 / COUNT(*) AS DECIMAL(5,2)) AS DefectRate
FROM ProductionEvent 
WHERE work_date >= '2025-09-22'
GROUP BY work_date
ORDER BY work_date;
-- 창조 프로젝트용 생산 데이터 생성 쿼리
-- 기간: 2025년 9월22일~10월2일, 10월10일~10월29일 (평일만)
-- 일별 생산량: 150~166개 (평균 158개)
-- 불량률: 1.6~2.0% (평균 1.8%)

-- 임시 테이블로 평일 날짜 생성
WITH WeekdayDates AS (
    -- 첫 번째 기간: 2025-09-22 ~ 2025-10-02
    SELECT CAST('2025-09-22' AS DATE) AS production_date
    UNION ALL SELECT CAST('2025-09-23' AS DATE)
    UNION ALL SELECT CAST('2025-09-24' AS DATE)
    UNION ALL SELECT CAST('2025-09-25' AS DATE)
    UNION ALL SELECT CAST('2025-09-26' AS DATE)
    UNION ALL SELECT CAST('2025-09-29' AS DATE)
    UNION ALL SELECT CAST('2025-09-30' AS DATE)
    UNION ALL SELECT CAST('2025-10-01' AS DATE)
    UNION ALL SELECT CAST('2025-10-02' AS DATE)
    
    -- 두 번째 기간: 2025-10-10 ~ 2025-10-29
    UNION ALL SELECT CAST('2025-10-10' AS DATE)
    UNION ALL SELECT CAST('2025-10-13' AS DATE)
    UNION ALL SELECT CAST('2025-10-14' AS DATE)
    UNION ALL SELECT CAST('2025-10-15' AS DATE)
    UNION ALL SELECT CAST('2025-10-16' AS DATE)
    UNION ALL SELECT CAST('2025-10-17' AS DATE)
    UNION ALL SELECT CAST('2025-10-20' AS DATE)
    UNION ALL SELECT CAST('2025-10-21' AS DATE)
    UNION ALL SELECT CAST('2025-10-22' AS DATE)
    UNION ALL SELECT CAST('2025-10-23' AS DATE)
    UNION ALL SELECT CAST('2025-10-24' AS DATE)
    UNION ALL SELECT CAST('2025-10-27' AS DATE)
    UNION ALL SELECT CAST('2025-10-28' AS DATE)
    UNION ALL SELECT CAST('2025-10-29' AS DATE)
),

-- 품목 리스트
ProductList AS (
    SELECT 'SGP 각형각관 75 x 75 x 3.2T (KS D 3507)' AS product_name, 'SGP_75x75x3.2' AS product_code
    UNION ALL SELECT 'SGP 각형각관 50 x 50 x 2.3T (KS D 3507)', 'SGP_50x50x2.3'
    UNION ALL SELECT 'STK400 각형각관 80 x 80 x 3.2T (KS D 3556)', 'STK400_80x80x3.2'
    UNION ALL SELECT 'STK400 각형각관 100 x 100 x 4.5T (KS D 3556)', 'STK400_100x100x4.5'
    UNION ALL SELECT 'STK400 각형각관 60 x 60 x 2.3T (KS D 3556)', 'STK400_60x60x2.3'
    UNION ALL SELECT 'SGP 각형각관 100 x 100 x 4.0T (KS D 3507)', 'SGP_100x100x4.0'
),

-- 일별 총 생산량 생성 (150~166개, 평균 158개)
DailyTotalProduction AS (
    SELECT 
        production_date,
        -- 하루 전체 생산량 (150~166개, 평균 158개가 되도록 조정)
        CASE 
            WHEN ABS(CHECKSUM(NEWID()) % 100) < 20 THEN 150 + (ABS(CHECKSUM(NEWID()) % 4))  -- 150-153 (20%)
            WHEN ABS(CHECKSUM(NEWID()) % 100) < 50 THEN 154 + (ABS(CHECKSUM(NEWID()) % 6))  -- 154-159 (30%)
            WHEN ABS(CHECKSUM(NEWID()) % 100) < 80 THEN 158 + (ABS(CHECKSUM(NEWID()) % 4))  -- 158-161 (30%)
            ELSE 162 + (ABS(CHECKSUM(NEWID()) % 5))                                         -- 162-166 (20%)
        END AS daily_total_production,
        
        -- 불량률 (1.6~2.0%, 평균 1.8%가 되도록 조정)
        CASE 
            WHEN ABS(CHECKSUM(NEWID()) % 100) < 25 THEN 1.6 + (ABS(CHECKSUM(NEWID()) % 10) * 0.01)  -- 1.6-1.69 (25%)
            WHEN ABS(CHECKSUM(NEWID()) % 100) < 75 THEN 1.7 + (ABS(CHECKSUM(NEWID()) % 20) * 0.005) -- 1.7-1.89 (50%)
            ELSE 1.9 + (ABS(CHECKSUM(NEWID()) % 11) * 0.01)                                          -- 1.9-2.0 (25%)
        END AS defect_rate_percent
    FROM WeekdayDates
),

-- 품목별 가중치 (균등 분배)
ProductWeights AS (
    SELECT 
        product_name,
        product_code,
        ROW_NUMBER() OVER (ORDER BY product_code) as product_seq,
        1.0 / (SELECT COUNT(*) FROM ProductList) as weight_ratio
    FROM ProductList
),

-- 일별 품목별 생산량 분배
DailyProduction AS (
    SELECT 
        dtp.production_date,
        pw.product_name,
        pw.product_code,
        pw.product_seq,
        -- 하루 총 생산량을 품목별로 분배 (소수점 반올림)
        CAST(ROUND(dtp.daily_total_production * pw.weight_ratio, 0) AS INT) AS total_production,
        dtp.defect_rate_percent,
        dtp.daily_total_production
    FROM DailyTotalProduction dtp
    CROSS JOIN ProductWeights pw
)

,

-- 최종 생산 데이터 계산
FinalProductionData AS (
    SELECT 
        production_date,
        product_name,
        product_code,
        total_production,
        CAST(ROUND(total_production * defect_rate_percent / 100, 0) AS INT) AS defect_quantity,
        total_production - CAST(ROUND(total_production * defect_rate_percent / 100, 0) AS INT) AS good_quantity,
        CAST(defect_rate_percent AS DECIMAL(4,2)) AS defect_rate_percent,
        product_seq
    FROM DailyProduction
),

-- 개별 이벤트로 확장
ExpandedEvents AS (
    -- 각 생산량만큼 개별 이벤트로 확장
    SELECT 
        fpd.production_date as work_date,
        fpd.product_name as item_name,
        1 as qty,
        CASE 
            WHEN n.number <= fpd.defect_quantity THEN 'Y'
            ELSE 'N'
        END as defect_yn,
        'DEFAULT' as vendor
    FROM FinalProductionData fpd
    CROSS JOIN (
        -- 1부터 최대 생산량까지의 숫자 시퀀스 생성 (최대 166개)
        SELECT ROW_NUMBER() OVER(ORDER BY (SELECT NULL)) as number
        FROM sys.objects s1 
        CROSS JOIN sys.objects s2
    ) n
    WHERE n.number <= fpd.total_production
)

-- 데이터 조회용 쿼리 (주석 해제하여 사용)
/*
SELECT 
    production_date,
    product_name,
    product_code,
    total_production,
    defect_quantity,
    good_quantity,
    defect_rate_percent
FROM FinalProductionData
ORDER BY production_date, product_seq;
*/

-- 데이터 검증 쿼리 (평균값 확인)
/*
SELECT 
    COUNT(*) as total_records,
    AVG(CAST(total_production AS FLOAT)) as avg_production,
    AVG(CAST(defect_rate_percent AS FLOAT)) as avg_defect_rate,
    MIN(total_production) as min_production,
    MAX(total_production) as max_production,
    MIN(defect_rate_percent) as min_defect_rate,
    MAX(defect_rate_percent) as max_defect_rate
FROM FinalProductionData;
*/

-- ProductionEvent 테이블에 데이터 삽입
INSERT INTO dbo.ProductionEvent (vendor, work_date, item_name, qty, defect_yn)
SELECT 
    vendor,
    work_date,
    item_name,
    qty,
    defect_yn
FROM ExpandedEvents
ORDER BY work_date, item_name, defect_yn DESC;
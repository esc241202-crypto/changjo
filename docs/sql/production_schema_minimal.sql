/*
Minimal production schema for per-vendor databases
- No VendorDeviceConfig table
- No ItemMaster (items are inlined inside the procedure)
- Lot number derived from date (YYYYMMDD)
- Keeps `vendor` column for API compatibility; set a constant value if DB is per-vendor
- Use optional procedure parameters to pass device IDs directly

Trade-offs:
- Simpler setup, fewer tables; faster to start
- Less flexible (items/thresholds are compiled into the procedure)
- If you need to tune items/thresholds at runtime, prefer the full schema
*/

IF OBJECT_ID('dbo.ProductionDaily','U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionDaily (
    id         int            IDENTITY(1,1) PRIMARY KEY,
    vendor     varchar(50)    NOT NULL DEFAULT('DEFAULT'),
    work_date  date           NOT NULL,
    lot_no     varchar(16)    NOT NULL,
    item_code  varchar(50)    NOT NULL,
    item_name  nvarchar(100)  NULL,
    qty        int            NOT NULL,
    defects    int            NOT NULL,
    created_at datetime2(0)   NOT NULL DEFAULT(sysdatetime()),
    CONSTRAINT UQ_ProductionDaily UNIQUE(vendor, work_date, item_code)
  );
END
GO

CREATE OR ALTER PROCEDURE dbo.sp_UpdateProductionDaily_Simple
  @startDate date = NULL,
  @endDate   date = NULL,
  @workCounterDeviceId  varchar(50) = NULL,
  @defectCounterDeviceId varchar(50) = NULL,
  @vendor varchar(50) = 'DEFAULT'
AS
BEGIN
  SET NOCOUNT ON;

  IF @startDate IS NULL SET @startDate = CAST(GETDATE() AS date);
  IF @endDate   IS NULL SET @endDate   = @startDate;

  DECLARE @WORK_DEVICE   varchar(50) = ISNULL(@workCounterDeviceId,  'WORK-COUNTER-001');
  DECLARE @DEFECT_DEVICE varchar(50) = @defectCounterDeviceId; -- optional

  -- Inline items (4~5개 고정 품목)
  DECLARE @items TABLE (
    item_code  varchar(50),
    item_name  nvarchar(100),
    weight     decimal(9,6),  -- 생산량 배분 가중치
    target_rate decimal(5,2)  -- 목표 불량률(%), 결함 카운터 없을 때 사용
  );
  INSERT @items(item_code,item_name,weight,target_rate) VALUES
    ('PIPE-50',  N'Ø50',  1.00, 1.50),
    ('PIPE-80',  N'Ø80',  1.00, 1.00),
    ('PIPE-100', N'Ø100', 1.00, 0.80),
    ('PIPE-150', N'Ø150', 1.00, 2.00);

  ;WITH logs AS (
    SELECT 
      DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) AS work_date,
      TRY_CONVERT(float, val) AS val_num,
      LAG(TRY_CONVERT(float, val)) OVER (ORDER BY regDt ASC, regTim ASC) AS prev_val_num
    FROM DeviceLog WITH (NOLOCK)
    WHERE deviceId = @WORK_DEVICE
      AND DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) BETWEEN @startDate AND @endDate
  ), qty_per_day AS (
    SELECT work_date,
      SUM(CASE WHEN prev_val_num IS NULL OR val_num IS NULL THEN 0 WHEN val_num > prev_val_num THEN val_num - prev_val_num ELSE 0 END) AS total_qty
    FROM logs
    GROUP BY work_date
  ), defect_logs AS (
    SELECT 
      DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) AS work_date,
      TRY_CONVERT(float, val) AS val_num,
      LAG(TRY_CONVERT(float, val)) OVER (ORDER BY regDt ASC, regTim ASC) AS prev_val_num
    FROM DeviceLog WITH (NOLOCK)
    WHERE @DEFECT_DEVICE IS NOT NULL AND deviceId = @DEFECT_DEVICE
      AND DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) BETWEEN @startDate AND @endDate
  ), defects_per_day AS (
    SELECT work_date,
      SUM(CASE WHEN prev_val_num IS NULL OR val_num IS NULL THEN 0 WHEN val_num > prev_val_num THEN val_num - prev_val_num ELSE 0 END) AS total_defects
    FROM defect_logs
    GROUP BY work_date
  ), sum_weight AS (
    SELECT SUM(weight) AS sum_w FROM @items
  ), alloc AS (
    SELECT q.work_date, i.item_code, i.item_name, i.target_rate,
           CAST(ROUND(q.total_qty * i.weight / NULLIF((SELECT sum_w FROM sum_weight),0), 0) AS int) AS alloc_qty,
           q.total_qty AS total_qty
    FROM qty_per_day q
    CROSS JOIN @items i
  ), final_quantities AS (
    SELECT work_date, item_code, item_name, target_rate,
           alloc_qty + CASE WHEN ROW_NUMBER() OVER(PARTITION BY work_date ORDER BY item_code DESC) = 1
                            THEN (total_qty - SUM(alloc_qty) OVER(PARTITION BY work_date))
                            ELSE 0 END AS qty
    FROM alloc
  ), computed AS (
    SELECT fq.work_date,
           CONVERT(varchar(8), fq.work_date, 112) AS lot_no,
           fq.item_code, fq.item_name, fq.qty,
           CASE WHEN d.work_date IS NOT NULL AND (SELECT SUM(qty) FROM final_quantities WHERE work_date = fq.work_date) > 0 THEN 
             CAST(ROUND( (fq.qty * 1.0 / NULLIF((SELECT SUM(qty) FROM final_quantities WHERE work_date = fq.work_date),0)) * d.total_defects, 0) AS int)
           ELSE 
             CAST(ROUND(fq.qty * (fq.target_rate / 100.0), 0) AS int)
           END AS defects
    FROM final_quantities fq
    LEFT JOIN defects_per_day d ON d.work_date = fq.work_date
  )
  MERGE dbo.ProductionDaily AS tgt
  USING (
    SELECT @vendor AS vendor, work_date, lot_no, item_code, item_name, qty, defects
    FROM computed
  ) AS src
  ON (tgt.vendor = src.vendor AND tgt.work_date = src.work_date AND tgt.item_code = src.item_code)
  WHEN MATCHED THEN 
    UPDATE SET qty = src.qty, defects = src.defects, item_name = src.item_name, lot_no = src.lot_no
  WHEN NOT MATCHED THEN
    INSERT (vendor, work_date, lot_no, item_code, item_name, qty, defects)
    VALUES (src.vendor, src.work_date, src.lot_no, src.item_code, src.item_name, src.qty, src.defects);
END
GO

-- Usage examples
-- 1) Default devices (compiled constants): today only
-- EXEC dbo.sp_UpdateProductionDaily_Simple;
-- 2) Specific range and devices
-- EXEC dbo.sp_UpdateProductionDaily_Simple @startDate='2025-10-20', @endDate='2025-10-27', @workCounterDeviceId='WORK-COUNTER-001', @defectCounterDeviceId=NULL, @vendor='DEFAULT';
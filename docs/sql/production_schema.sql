-- Schema: ItemMaster, ProductionDaily, VendorDeviceConfig

IF OBJECT_ID('dbo.ItemMaster','U') IS NULL
BEGIN
  CREATE TABLE dbo.ItemMaster (
    item_code        varchar(50)   NOT NULL PRIMARY KEY,
    item_name        nvarchar(100) NOT NULL,
    defect_target_rate decimal(5,2) NOT NULL DEFAULT(0.0), -- percentage
    weight           decimal(9,6)  NOT NULL DEFAULT(1.0),  -- allocation weight when a single counter is used
    active           bit           NOT NULL DEFAULT(1)
  );
END

IF OBJECT_ID('dbo.ProductionDaily','U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionDaily (
    id         int            IDENTITY(1,1) PRIMARY KEY,
    vendor     varchar(50)    NOT NULL DEFAULT('DEFAULT'),
    work_date  date           NOT NULL,
    item_code  varchar(50)    NOT NULL,
    item_name  nvarchar(100)  NULL,
    qty        int            NOT NULL,
    defects    int            NOT NULL,
    created_at datetime2(0)   NOT NULL DEFAULT(sysdatetime()),
    CONSTRAINT UQ_ProductionDaily UNIQUE(vendor, work_date, item_code)
  );
END

IF OBJECT_ID('dbo.VendorDeviceConfig','U') IS NULL
BEGIN
  CREATE TABLE dbo.VendorDeviceConfig (
    vendor               varchar(50)  NOT NULL PRIMARY KEY,
    workCounterDeviceId  varchar(50)  NOT NULL,
    defectCounterDeviceId varchar(50) NULL
  );
END

GO

-- Function: calculate defects based on qty and target rate
CREATE OR ALTER FUNCTION dbo.fn_CalcDefects(
  @qty int,
  @rate decimal(5,2) -- percentage
)
RETURNS int
AS
BEGIN
  DECLARE @defects int = CAST(ROUND(@qty * (@rate / 100.0), 0) AS int);
  IF (@defects < 0) SET @defects = 0;
  IF (@defects > @qty) SET @defects = @qty; -- guard
  RETURN @defects;
END
GO

-- Procedure: upsert daily production from DeviceLog into ProductionDaily
CREATE OR ALTER PROCEDURE dbo.sp_UpdateProductionDaily
  @vendor    varchar(50) = 'DEFAULT',
  @startDate date        = NULL,       -- default: today
  @endDate   date        = NULL        -- default: startDate
AS
BEGIN
  SET NOCOUNT ON;

  IF @startDate IS NULL SET @startDate = CAST(GETDATE() AS date);
  IF @endDate   IS NULL SET @endDate   = @startDate;

  DECLARE @workCounterDeviceId varchar(50);
  DECLARE @defectCounterDeviceId varchar(50);

  SELECT 
    @workCounterDeviceId = workCounterDeviceId,
    @defectCounterDeviceId = defectCounterDeviceId
  FROM dbo.VendorDeviceConfig WITH (NOLOCK)
  WHERE vendor = @vendor;

  IF (@workCounterDeviceId IS NULL)
  BEGIN
    RAISERROR('workCounterDeviceId not configured for vendor %s', 16, 1, @vendor);
    RETURN;
  END

  ;WITH logs AS (
    SELECT 
      DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) AS work_date,
      TRY_CONVERT(float, val) AS val_num,
      LAG(TRY_CONVERT(float, val)) OVER (ORDER BY regDt ASC, regTim ASC) AS prev_val_num
    FROM DeviceLog WITH (NOLOCK)
    WHERE deviceId = @workCounterDeviceId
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
    WHERE @defectCounterDeviceId IS NOT NULL AND deviceId = @defectCounterDeviceId
      AND DATEFROMPARTS(regDt / 10000, (regDt / 100) % 100, regDt % 100) BETWEEN @startDate AND @endDate
  ), defects_per_day AS (
    SELECT work_date,
      SUM(CASE WHEN prev_val_num IS NULL OR val_num IS NULL THEN 0 WHEN val_num > prev_val_num THEN val_num - prev_val_num ELSE 0 END) AS total_defects
    FROM defect_logs
    GROUP BY work_date
  ), items AS (
    SELECT item_code, item_name, weight, defect_target_rate
    FROM dbo.ItemMaster WITH (NOLOCK)
    WHERE active = 1
  ), sum_weight AS (
    SELECT SUM(weight) AS sum_w FROM items
  ), alloc AS (
    SELECT q.work_date, i.item_code, i.item_name, i.defect_target_rate,
           CAST(ROUND(q.total_qty * i.weight / NULLIF((SELECT sum_w FROM sum_weight),0), 0) AS int) AS alloc_qty,
           q.total_qty AS total_qty
    FROM qty_per_day q
    CROSS JOIN items i
  ), final_quantities AS (
    SELECT work_date, item_code, item_name, defect_target_rate,
           alloc_qty + CASE WHEN ROW_NUMBER() OVER(PARTITION BY work_date ORDER BY item_code DESC) = 1
                            THEN (total_qty - SUM(alloc_qty) OVER(PARTITION BY work_date))
                            ELSE 0 END AS qty
    FROM alloc
  ), computed AS (
    SELECT fq.work_date, fq.item_code, fq.item_name, fq.qty,
           CASE WHEN d.total_defects IS NOT NULL THEN 
             -- if defect counter exists, distribute defects by qty share
             CAST(ROUND( (fq.qty * 1.0 / NULLIF((SELECT SUM(qty) FROM final_quantities WHERE work_date = fq.work_date),0)) * d.total_defects, 0) AS int)
           ELSE 
             dbo.fn_CalcDefects(fq.qty, fq.defect_target_rate)
           END AS defects
    FROM final_quantities fq
    LEFT JOIN defects_per_day d ON d.work_date = fq.work_date
  )
  MERGE dbo.ProductionDaily AS tgt
  USING (
    SELECT @vendor AS vendor, work_date, item_code, item_name, qty, defects
    FROM computed
  ) AS src
  ON (tgt.vendor = src.vendor AND tgt.work_date = src.work_date AND tgt.item_code = src.item_code)
  WHEN MATCHED THEN 
    UPDATE SET qty = src.qty, defects = src.defects, item_name = src.item_name
  WHEN NOT MATCHED THEN
    INSERT (vendor, work_date, item_code, item_name, qty, defects)
    VALUES (src.vendor, src.work_date, src.item_code, src.item_name, src.qty, src.defects);
END
GO

-- Example seed data (adjust as needed)
IF NOT EXISTS (SELECT 1 FROM dbo.ItemMaster WHERE item_code = 'PIPE-50')
INSERT INTO dbo.ItemMaster(item_code, item_name, defect_target_rate, weight) VALUES
('PIPE-50',  N'Ø50',  1.50, 1.0),
('PIPE-80',  N'Ø80',  1.00, 1.0),
('PIPE-100', N'Ø100', 0.80, 1.0),
('PIPE-150', N'Ø150', 2.00, 1.0);

IF NOT EXISTS (SELECT 1 FROM dbo.VendorDeviceConfig WHERE vendor = 'DEFAULT')
INSERT INTO dbo.VendorDeviceConfig(vendor, workCounterDeviceId, defectCounterDeviceId)
VALUES('DEFAULT', 'WORK-COUNTER-001', NULL);

-- Wrapper example: call existing device update proc then sync ProductionDaily
-- CREATE OR ALTER PROCEDURE dbo.sp_DeviceUpdate_WithProductionSync
-- AS
-- BEGIN
--   EXEC dbo.sp_DeviceUpdate; -- existing vendor/device update procedure
--   EXEC dbo.sp_UpdateProductionDaily @vendor = 'DEFAULT', @startDate = CAST(GETDATE() AS date), @endDate = CAST(GETDATE() AS date);
-- END
-- GO
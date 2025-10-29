/*
Vendor-specific Production Event schema and data generator

Requirements (provided by vendor):
- Fields: date, lot_no (e.g., Lot-20251027-001), weight_kg, work_time_min (0.0), rework_yn (Y/N)
- Weight comes from PLC tag D0013

Usage notes:
- Adjust column names for Device/devicelog to match your actual schema
- If you cannot pass weight directly, the procedure will attempt to read D0013
*/

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'dbo.ProductionEvent', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.ProductionEvent
    (
        event_id       BIGINT IDENTITY(1,1) PRIMARY KEY,
        event_date     DATE NOT NULL,
        lot_no         NVARCHAR(64) NOT NULL,
        weight_kg      DECIMAL(12,3) NOT NULL,
        work_time_min  DECIMAL(10,2) NOT NULL,
        rework_yn      CHAR(1) NOT NULL,
        device_id      NVARCHAR(64) NULL,
        source_d_code  NVARCHAR(16) NULL,
        created_at     DATETIME2(0) NOT NULL CONSTRAINT DF_ProductionEvent_created_at DEFAULT SYSDATETIME(),
        CONSTRAINT CK_ProductionEvent_rework_yn CHECK (rework_yn IN ('Y','N')),
        CONSTRAINT UQ_ProductionEvent_date_lot UNIQUE (event_date, lot_no)
    );
END
GO

IF NOT EXISTS (
    SELECT 1 FROM sys.indexes WHERE name = N'IX_ProductionEvent_event_date_lot' AND object_id = OBJECT_ID(N'dbo.ProductionEvent')
)
BEGIN
    CREATE INDEX IX_ProductionEvent_event_date_lot ON dbo.ProductionEvent(event_date, lot_no);
END
GO

/*
Data generator: Appends a production event using weight from D0013

Parameters:
- @lot_no: Lot identifier (if NULL, auto-generates Lot-YYYYMMDD-###)
- @work_time_min: Work time in minutes (default 0.0)
- @rework_yn: 'Y' or 'N' (default 'N')
- @device_id: Optional device identifier used to read D0013 from Device
- @source_d_code: PLC tag code, default 'D0013'
- @weight_kg: Optional direct weight value. If provided, Device/devicelog read is skipped.

Adjust SELECTs for Device/devicelog to your actual schema.
*/
CREATE OR ALTER PROCEDURE dbo.sp_AppendProductionEvent_FromDevice_D0013
    @lot_no         NVARCHAR(64) = NULL,
    @work_time_min  DECIMAL(10,2) = 0.0,
    @rework_yn      CHAR(1) = 'N',
    @device_id      NVARCHAR(64) = NULL,
    @source_d_code  NVARCHAR(16) = N'D0013',
    @weight_kg      DECIMAL(12,3) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @today DATE = CAST(SYSDATETIME() AS DATE);
    DECLARE @seq INT;

    IF @lot_no IS NULL
    BEGIN
        SELECT @seq = COUNT(*) + 1 FROM dbo.ProductionEvent WHERE event_date = @today;
        SET @lot_no = N'Lot-' + CONVERT(NVARCHAR(8), @today, 112) + N'-' + RIGHT(N'000' + CAST(@seq AS NVARCHAR(10)), 3);
    END

    -- Normalize rework
    SET @rework_yn = CASE WHEN UPPER(@rework_yn) = 'Y' THEN 'Y' ELSE 'N' END;

    -- Resolve weight if not provided
    IF @weight_kg IS NULL
    BEGIN
        IF @device_id IS NOT NULL
        BEGIN
            /*
            Adjust the following SELECT to match your Device schema.
            Expected: Device table has a numeric column D0013 holding weight.
            Replace d.DeviceID, d.D0013, d.UpdatedAt as needed.
            */
            SELECT TOP (1)
                @weight_kg = TRY_CONVERT(DECIMAL(12,3), d.D0013)
            FROM dbo.Device AS d
            WHERE d.DeviceID = @device_id
            ORDER BY d.UpdatedAt DESC;
        END
        ELSE
        BEGIN
            /*
            Fallback: read the latest D0013 from devicelog.
            Adjust l.D0013 and l.log_dt to your actual devicelog schema.
            */
            SELECT TOP (1)
                @weight_kg = TRY_CONVERT(DECIMAL(12,3), l.D0013)
            FROM dbo.devicelog AS l
            ORDER BY l.log_dt DESC;
        END
    END

    IF @weight_kg IS NULL SET @weight_kg = 0.0;

    INSERT INTO dbo.ProductionEvent (event_date, lot_no, weight_kg, work_time_min, rework_yn, device_id, source_d_code)
    VALUES (@today, @lot_no, @weight_kg, @work_time_min, @rework_yn, @device_id, @source_d_code);
END
GO

/* Optional: grant execute to application/PLC login */
-- GRANT EXECUTE ON dbo.sp_AppendProductionEvent_FromDevice_D0013 TO [your_app_login];
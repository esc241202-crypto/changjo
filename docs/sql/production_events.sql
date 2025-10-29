/*
New event table and simple appending procedure
- Each PLC/device update can call this to append one event row
- Randomly chooses item from a small fixed set
- Increments qty by 1 per event
- Assigns defect Y/N by pre-defined probability (per item)
- UI/API will aggregate this table by date+item
*/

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

  -- Time-slot aware selection using ItemSlotConfig; fallback to inline set
  DECLARE @currentHour int = DATEPART(HOUR, SYSDATETIME());
  DECLARE @picked_item nvarchar(100);
  DECLARE @picked_prob decimal(5,2);

  IF OBJECT_ID('dbo.ItemSlotConfig','U') IS NOT NULL
  BEGIN
    DECLARE @slot TABLE (
      rn int IDENTITY(1,1) PRIMARY KEY,
      item_name nvarchar(100),
      defect_prob decimal(5,2)
    );

    INSERT @slot(item_name, defect_prob)
    SELECT isc.item_name, isc.defect_prob
    FROM dbo.ItemSlotConfig AS isc WITH (NOLOCK)
    WHERE isc.vendor = @vendor AND isc.enabled = 1
      AND (
        (isc.start_hour <= isc.end_hour AND @currentHour BETWEEN isc.start_hour AND isc.end_hour)
        OR (isc.start_hour > isc.end_hour AND (@currentHour >= isc.start_hour OR @currentHour <= isc.end_hour))
      );

    IF EXISTS (SELECT 1 FROM @slot)
    BEGIN
      DECLARE @slot_count int = (SELECT COUNT(*) FROM @slot);
      DECLARE @slot_idx int = (ABS(CHECKSUM(NEWID())) % @slot_count) + 1;
      SELECT @picked_item = item_name, @picked_prob = defect_prob FROM @slot WHERE rn = @slot_idx;
    END
  END

  IF @picked_item IS NULL OR @picked_prob IS NULL
  BEGIN
    -- Inline random set with per-item defect probability (%)
    DECLARE @items TABLE (
      rn int IDENTITY(1,1) PRIMARY KEY,
      item_name nvarchar(100),
      defect_prob decimal(5,2) -- percentage
    );
    INSERT @items(item_name, defect_prob)
    VALUES (N'Ø50', 1.50), (N'Ø80', 1.00), (N'Ø100', 0.80), (N'Ø150', 2.00);

    DECLARE @count int = (SELECT COUNT(*) FROM @items);
    DECLARE @idx int = (ABS(CHECKSUM(NEWID())) % @count) + 1;
    SELECT @picked_item = item_name, @picked_prob = defect_prob FROM @items WHERE rn = @idx;
  END

  DECLARE @r float = RAND(CHECKSUM(NEWID()));
  DECLARE @is_defect bit = CASE WHEN (@r * 100.0) < @picked_prob THEN 1 ELSE 0 END;

  INSERT INTO dbo.ProductionEvent(vendor, event_time, work_date, item_name, qty, defect_yn)
  VALUES(@vendor, SYSDATETIME(), CAST(GETDATE() AS date), @picked_item, 1, CASE WHEN @is_defect = 1 THEN 'Y' ELSE 'N' END);
END
GO

-- Usage examples
-- Append one event for current time/date, default vendor
-- EXEC dbo.sp_AppendProductionEvent_Random;
-- Append multiple events in a loop (sample)
-- DECLARE @i int = 0; WHILE @i < 50 BEGIN EXEC dbo.sp_AppendProductionEvent_Random; SET @i += 1; END;
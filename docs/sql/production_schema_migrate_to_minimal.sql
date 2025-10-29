/*
Migration script to adapt full schema to minimal schema without losing ProductionDaily data.
- Keeps dbo.ProductionDaily and adds lot_no column
- Removes sp_UpdateProductionDaily, fn_CalcDefects, ItemMaster, VendorDeviceConfig
- After running this, execute docs/sql/production_schema_minimal.sql to create the simple procedure
*/

-- Add lot_no to ProductionDaily if missing, populate from work_date, and enforce NOT NULL
IF COL_LENGTH('dbo.ProductionDaily','lot_no') IS NULL
BEGIN
  ALTER TABLE dbo.ProductionDaily ADD lot_no varchar(16) NULL;
  UPDATE dbo.ProductionDaily SET lot_no = CONVERT(varchar(8), work_date, 112) WHERE lot_no IS NULL;
  ALTER TABLE dbo.ProductionDaily ALTER COLUMN lot_no varchar(16) NOT NULL;
END
GO

-- Drop stored procedures and function from the full schema
IF OBJECT_ID('dbo.sp_DeviceUpdate_WithProductionSync','P') IS NOT NULL
  DROP PROCEDURE dbo.sp_DeviceUpdate_WithProductionSync;
GO
IF OBJECT_ID('dbo.sp_UpdateProductionDaily','P') IS NOT NULL
  DROP PROCEDURE dbo.sp_UpdateProductionDaily;
GO
IF OBJECT_ID('dbo.fn_CalcDefects','FN') IS NOT NULL
  DROP FUNCTION dbo.fn_CalcDefects;
GO

-- Drop tables no longer needed
IF OBJECT_ID('dbo.ItemMaster','U') IS NOT NULL
  DROP TABLE dbo.ItemMaster;
GO
IF OBJECT_ID('dbo.VendorDeviceConfig','U') IS NOT NULL
  DROP TABLE dbo.VendorDeviceConfig;
GO

/*
Next steps:
1) Run docs/sql/production_schema_minimal.sql to create dbo.sp_UpdateProductionDaily_Simple
2) Optionally remove vendor filter from API if each DB is single-vendor
*/
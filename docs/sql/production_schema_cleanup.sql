/*
Cleanup script for full schema (production_schema.sql)
- Drops stored procedures: sp_UpdateProductionDaily, sp_DeviceUpdate_WithProductionSync (if exists)
- Drops function: fn_CalcDefects
- Drops tables: ItemMaster, VendorDeviceConfig, ProductionDaily

WARNING: Dropping ProductionDaily will DELETE all production data.
Run this only if you intend to recreate the table using the minimal schema.
*/

-- Drop stored procedures
IF OBJECT_ID('dbo.sp_DeviceUpdate_WithProductionSync', 'P') IS NOT NULL
  DROP PROCEDURE dbo.sp_DeviceUpdate_WithProductionSync;
GO
IF OBJECT_ID('dbo.sp_UpdateProductionDaily', 'P') IS NOT NULL
  DROP PROCEDURE dbo.sp_UpdateProductionDaily;
GO

-- Drop function
IF OBJECT_ID('dbo.fn_CalcDefects', 'FN') IS NOT NULL
  DROP FUNCTION dbo.fn_CalcDefects;
GO

-- Drop tables (includes data)
IF OBJECT_ID('dbo.ProductionDaily', 'U') IS NOT NULL
  DROP TABLE dbo.ProductionDaily;
GO
IF OBJECT_ID('dbo.ItemMaster', 'U') IS NOT NULL
  DROP TABLE dbo.ItemMaster;
GO
IF OBJECT_ID('dbo.VendorDeviceConfig', 'U') IS NOT NULL
  DROP TABLE dbo.VendorDeviceConfig;
GO
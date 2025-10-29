-- Fix Data Generation Issue - Updated for Real Data
-- 실제 Device 테이블 데이터에 맞게 트리거 조건 수정

USE [smartgreen_changjo];
GO

-- 현재 데이터베이스 확인
SELECT DB_NAME() AS current_database;
GO

-- 기존 트리거 제거
IF OBJECT_ID('dbo.trg_Device_append_event_D0006', 'TR') IS NOT NULL
    DROP TRIGGER dbo.trg_Device_append_event_D0006;
GO

-- 새로운 트리거 생성 (실제 데이터에 맞게 수정)
CREATE TRIGGER trg_Device_append_event_D0006
ON dbo.Device
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- deviceId='D0006' (plcAddr='40007')인 경우에만 실행
    IF EXISTS (
        SELECT 1 
        FROM inserted i 
        INNER JOIN deleted d ON i.deviceId = d.deviceId
        WHERE i.deviceId = 'D0006' 
        AND i.curVal != d.curVal
    )
    BEGIN
        -- sp_AppendProductionEvent_Random 프로시저 호출
        EXEC dbo.sp_AppendProductionEvent_Random;
        
        PRINT 'Production event generated for deviceId=D0006 (plcAddr=40007)';
    END
END;
GO

-- 트리거 상태 확인
SELECT 
    name,
    is_disabled,
    OBJECT_NAME(parent_id) AS table_name
FROM sys.triggers 
WHERE name LIKE '%trg_Device_append_event%';
GO

-- 필요한 객체들 확인
SELECT 
    CASE 
        WHEN OBJECT_ID('dbo.sp_AppendProductionEvent_Random', 'P') IS NOT NULL 
        THEN 'sp_AppendProductionEvent_Random: EXISTS' 
        ELSE 'sp_AppendProductionEvent_Random: NOT FOUND' 
    END AS procedure_status;
GO

SELECT 
    CASE 
        WHEN OBJECT_ID('dbo.ProductionEvent', 'U') IS NOT NULL 
        THEN 'ProductionEvent table: EXISTS' 
        ELSE 'ProductionEvent table: NOT FOUND' 
    END AS table_status;
GO

PRINT 'Trigger updated successfully for deviceId=D0006 (plcAddr=40007)';
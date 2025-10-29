-- 간단한 트리거 생성 스크립트
USE [smartgreen_changjo];
GO

-- 기존 트리거 제거
IF EXISTS (SELECT 1 FROM sys.triggers WHERE name = 'trg_Device_append_event_D0006')
BEGIN
  DROP TRIGGER trg_Device_append_event_D0006 ON dbo.Device;
END
GO

-- 새 트리거 생성
CREATE TRIGGER dbo.trg_Device_append_event_D0006
ON dbo.Device
AFTER UPDATE
AS
BEGIN
  SET NOCOUNT ON;

  DECLARE @changed_cnt int = (
    SELECT COUNT(*)
    FROM INSERTED i
    JOIN DELETED d ON d.deviceId = i.deviceId
    WHERE UPPER(ISNULL(i.plcAddr,'')) = 'D0006'
      AND ISNULL(i.curVal,'') <> ISNULL(d.curVal,'')
  );

  IF @changed_cnt > 0
  BEGIN
    EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
  END
END
GO

-- 상태 확인
SELECT 
  name as trigger_name,
  is_disabled,
  CASE WHEN is_disabled = 0 THEN '활성' ELSE '비활성' END as status
FROM sys.triggers 
WHERE parent_id = OBJECT_ID('dbo.Device');
GO
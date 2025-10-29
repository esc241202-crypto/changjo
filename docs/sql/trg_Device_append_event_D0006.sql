USE [smartgreen_changjo]
GO

/*
Trigger: Generate production event ONLY when Device updates D0006
- Fires AFTER UPDATE on dbo.Device
- Filters rows where plcAddr='D0006' (case-insensitive) and curVal actually changed
- Default action: call dbo.sp_AppendProductionEvent_Random
- Alternative: call dbo.sp_AppendProductionEvent_FromDevice_D0013 (weight from D0013)
*/

CREATE OR ALTER TRIGGER dbo.trg_Device_append_event_D0006
ON dbo.Device
AFTER UPDATE
AS
BEGIN
  SET NOCOUNT ON;

  -- Count rows that match D0006 and actually changed curVal
  DECLARE @changed_cnt int = (
    SELECT COUNT(*)
    FROM INSERTED i
    JOIN DELETED d ON d.deviceId = i.deviceId
    WHERE UPPER(ISNULL(i.plcAddr,'')) = 'D0006'
      AND ISNULL(i.curVal,'') <> ISNULL(d.curVal,'')
  );

  IF @changed_cnt > 0
  BEGIN
    -- Option A: Random event (default). Call once per statement, or per row if desired.
    -- Statement-level single event:
    EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';

    -- Row-level events (uncomment to generate one event per changed row):
    -- WHILE @changed_cnt > 0 BEGIN
    --   EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
    --   SET @changed_cnt -= 1;
    -- END

    -- Option B: Vendor lot weight based on D0013 (replace Option A if needed)
    -- EXEC dbo.sp_AppendProductionEvent_FromDevice_D0013 @device_id = (
    --   SELECT TOP (1) i.deviceId FROM INSERTED i WHERE UPPER(ISNULL(i.plcAddr,'')) = 'D0006'
    -- );
  END
END
GO

/* Usage notes
- Ensure only ONE generation path is enabled (either proc calls in P_Device_M or this trigger), to avoid duplication.
- If you enable Option B above, comment out the Random event line.
- Make sure you run this script in the target DB (smartgreen_total).
*/
GO
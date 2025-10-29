USE [smartgreen_total]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

/*
Patch: Append a production event in P_Device_M ONLY when D0006 updates
- Calls dbo.sp_AppendProductionEvent_Random only if @MODE='U' and @plcAddr='D0006'
- Vendor is set to 'DEFAULT' (adjust if you have vendor context)
*/

ALTER PROCEDURE [dbo].[P_Device_M]

	 @MODE       	 CHAR(1),
	 @deviceId   	 varchar(5),
	 @deviceNm   	 varchar(50),
	 @unitNm     	 varchar(50),
	 @plcAddr    	 varchar(10),
	 @curVal     	 varchar(100),
	 @remark     	 varchar(100),
	 @useYN      	 varchar(1)
AS
SET NOCOUNT ON

----------------------------------------------------------------------------------------------

IF @MODE = 'I' GOTO InsertData

IF @MODE = 'U' GOTO UpdateData

IF @MODE = 'D' GOTO DeleteData

IF @MODE = 'S' GOTO SaveData

RETURN

----------------------------------------------------------------------------------------------

InsertData:

	 INSERT INTO Device (deviceId,deviceNm,unitNm,plcAddr,curVal,remark,useYN,editdate)
	 VALUES (@deviceId,@deviceNm,@unitNm,@plcAddr,@curVal,@remark,@useYN,GETDATE())

RETURN

UpdateData:

	 -- 이전 curVal을 가져와 값 변경 여부를 확인
	 DECLARE @prevCurVal varchar(100);
	 SELECT @prevCurVal = curVal FROM Device WHERE deviceId = @deviceId;

	 UPDATE Device SET      deviceNm = @deviceNm
	 				 ,unitNm = @unitNm
	 				 ,plcAddr = @plcAddr
	 				 ,curVal = @curVal
	 				 ,remark = @remark
	 				 ,useYN = @useYN
	 				 ,editdate = GETDATE()
	 WHERE  deviceId = @deviceId


	 -- Gate: only when actual row plcAddr is D0006 AND value actually changed
	 DECLARE @newPlcAddr varchar(10), @newCurVal varchar(100);
	 SELECT @newPlcAddr = plcAddr, @newCurVal = curVal FROM Device WHERE deviceId = @deviceId;

	 IF UPPER(ISNULL(@newPlcAddr,'')) = 'D0006' AND ISNULL(@prevCurVal,'') <> ISNULL(@newCurVal,'')
	 BEGIN
		 EXEC dbo.sp_AppendProductionEvent_Random @vendor = 'DEFAULT';
	 END

RETURN

DeleteData:

	 DELETE FROM Device
	 WHERE  deviceId = @deviceId

RETURN

SaveData:

	 IF NOT EXISTS (SELECT 1 FROM  Device WHERE  deviceId = @deviceId  ) BEGIN

			 GOTO InsertData

	  END ELSE BEGIN

			 GOTO UpdateData

	  END

RETURN
----------------------------------------------------------------------------------------------
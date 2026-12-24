-- Studio smoke test: values and the log reader shared by SmokeServer and SmokeClient. Not part of the game.
local LogService = game:GetService("LogService")

local SmokeConfig = {}

-- Number of step() calls in SmokeClient. A run that reports fewer or more results has failed.
SmokeConfig.EXPECTED_CHECKS = 22
SmokeConfig.REMOTE_NAME = "EldoriaSmokeControl"
-- The server ends the run with a failure when the client has not finished after this many seconds.
SmokeConfig.RUN_DEADLINE = 600

-- Error messages of this side (server or client) since it started; the returned list keeps growing.
-- Warnings are not errors: offline the game warns about the missing DataStore, assets and ground.
function SmokeConfig.collectErrors()
	local errors = {}
	local function add(message, messageType)
		if messageType == Enum.MessageType.MessageError then
			table.insert(errors, message)
		end
	end
	for _, entry in LogService:GetLogHistory() do
		add(entry.message, entry.messageType)
	end
	LogService.MessageOut:Connect(add)
	return errors
end

return SmokeConfig

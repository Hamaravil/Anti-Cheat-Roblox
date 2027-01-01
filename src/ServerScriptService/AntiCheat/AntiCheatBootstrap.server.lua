local AntiCheatService = require(script.Parent:WaitForChild("AntiCheatService"))
AntiCheatService.Start()

game:BindToClose(function()
    AntiCheatService.Stop()
end)

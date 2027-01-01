local AntiCheatService = require(script.Parent:WaitForChild("AntiCheatService"))
local CanaryGuard = require(script.Parent:WaitForChild("CanaryGuard"))

AntiCheatService.Start()
CanaryGuard.Start()

game:BindToClose(function()
    CanaryGuard.Stop()
    AntiCheatService.Stop()
end)

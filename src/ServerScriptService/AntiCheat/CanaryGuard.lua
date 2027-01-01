local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Service = require(script.Parent:WaitForChild("AntiCheatService"))
local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local CanaryGuard = {}

local remote
local connection
local createdByGuard = false

function CanaryGuard.Start()
    if connection then
        return remote
    end

    if not Config.CANARY_ENABLED then
        return nil
    end

    local existing = ReplicatedStorage:FindFirstChild(Config.CANARY_REMOTE_NAME)
    if existing then
        if not existing:IsA("RemoteEvent") then
            warn("[CanaryGuard] Reserved canary name is already occupied by another instance")
            return nil
        end
        remote = existing
    else
        remote = Instance.new("RemoteEvent")
        remote.Name = Config.CANARY_REMOTE_NAME
        remote.Parent = ReplicatedStorage
        createdByGuard = true
    end

    connection = remote.OnServerEvent:Connect(function(player)
        Service.Report(player, "CanaryRemoteTriggered", 35)
    end)

    return remote
end

function CanaryGuard.Stop()
    if connection then
        connection:Disconnect()
        connection = nil
    end

    if createdByGuard and remote and remote.Parent and remote.Name == Config.CANARY_REMOTE_NAME then
        remote:Destroy()
    end

    remote = nil
    createdByGuard = false
end

return CanaryGuard

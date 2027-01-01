local Players = game:GetService("Players")

local Service = require(script.Parent:WaitForChild("AntiCheatService"))
local RemoteGuard = require(script.Parent:WaitForChild("RemoteGuard"))
local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local WeaponGuard = {}

local lastShots = {}

local function finiteVector(vector)
    return RemoteGuard.IsVector3(vector, 1.05) and vector.Magnitude >= 0.95
end

local function getMuzzle(tool, attachmentName)
    local muzzle = tool:FindFirstChild(attachmentName, true)
    if muzzle and muzzle:IsA("Attachment") then
        return muzzle.WorldPosition
    end

    if muzzle and muzzle:IsA("BasePart") then
        return muzzle.Position
    end

    local handle = tool:FindFirstChild("Handle")
    if handle and handle:IsA("BasePart") then
        return handle.Position
    end

    return nil
end

function WeaponGuard.BindHitscan(remote, options, onHit)
    assert(typeof(remote) == "Instance" and remote:IsA("RemoteEvent"), "A RemoteEvent is required")
    assert(type(options) == "table", "Weapon options are required")
    assert(type(options.ToolName) == "string" and options.ToolName ~= "", "ToolName is required")
    assert(type(onHit) == "function", "A server hit callback is required")

    local settings = {
        ToolName = options.ToolName,
        AmmoAttribute = options.AmmoAttribute or "Ammo",
        MuzzleAttachment = options.MuzzleAttachment or "Muzzle",
        FireInterval = math.clamp(tonumber(options.FireInterval) or 0.2, 0.03, 5),
        Range = math.clamp(tonumber(options.Range) or 500, 1, 5000),
        Capacity = math.clamp(tonumber(options.Capacity) or 8, 1, Config.MAX_REMOTE_CAPACITY),
        RefillPerSecond = math.clamp(tonumber(options.RefillPerSecond) or 12, 0.1, Config.MAX_REMOTE_REFILL),
        CollisionGroup = options.CollisionGroup
    }

    local pending = {}

    local connection = RemoteGuard.BindEvent(
        remote,
        "WeaponFire:" .. settings.ToolName,
        {
            Capacity = settings.Capacity,
            RefillPerSecond = settings.RefillPerSecond,
            MaxArguments = 1,
            InvalidWeight = Config.WEAPON_INVALID_FLAG_WEIGHT
        },
        function(player, direction)
            if not finiteVector(direction) then
                return false, "invalid_direction"
            end

            local character = player.Character
            if not character then
                return false, "missing_character"
            end

            local humanoid = character:FindFirstChildOfClass("Humanoid")
            if not humanoid or humanoid.Health <= 0 then
                return false, "character_not_alive"
            end

            local tool = character:FindFirstChild(settings.ToolName)
            if not tool or not tool:IsA("Tool") then
                return false, "weapon_not_equipped"
            end

            local muzzlePosition = getMuzzle(tool, settings.MuzzleAttachment)
            if not muzzlePosition then
                return false, "missing_muzzle"
            end

            local unitDirection = direction.Unit
            pending[player] = {
                Character = character,
                Tool = tool,
                Origin = muzzlePosition,
                Direction = unitDirection
            }

            return true
        end,
        function(player)
            local shot = pending[player]
            pending[player] = nil

            if not shot or player.Character ~= shot.Character or shot.Tool.Parent ~= shot.Character then
                return
            end

            local timeNow = os.clock()
            local previousShot = lastShots[player] or 0

            if timeNow - previousShot < settings.FireInterval then
                Service.Report(player, "WeaponFireRate:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
                return
            end

            local ammo = shot.Tool:GetAttribute(settings.AmmoAttribute)
            if type(ammo) ~= "number" or ammo ~= ammo or ammo < 1 or ammo == math.huge then
                Service.Report(player, "InvalidWeaponAmmo:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
                return
            end

            lastShots[player] = timeNow
            shot.Tool:SetAttribute(settings.AmmoAttribute, ammo - 1)

            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {shot.Character}
            params.IgnoreWater = true

            if settings.CollisionGroup then
                params.CollisionGroup = settings.CollisionGroup
            end

            local result = workspace:Raycast(shot.Origin, shot.Direction * settings.Range, params)

            local ok, err = pcall(onHit, player, result, shot.Tool)
            if not ok then
                warn("[WeaponGuard] Hit callback error: " .. tostring(err))
            end
        end
    )

    Players.PlayerRemoving:Connect(function(player)
        pending[player] = nil
        lastShots[player] = nil
    end)

    return connection
end

return WeaponGuard

local Players = game:GetService("Players")

local Service = require(script.Parent:WaitForChild("AntiCheatService"))
local RemoteGuard = require(script.Parent:WaitForChild("RemoteGuard"))
local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local WeaponGuard = {}

local bindings = setmetatable({}, {__mode = "k"})
local playerConnections = {}
local lastShots = {}

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function finiteDirection(direction)
    return RemoteGuard.IsVector3(direction, 1.1)
        and direction.Magnitude >= 0.9
end

local function getMuzzle(tool, attachmentName)
    local muzzle = tool:FindFirstChild(attachmentName, true)

    if muzzle and muzzle:IsA("Attachment") and muzzle:IsDescendantOf(tool) then
        return muzzle.WorldPosition
    end

    if muzzle and muzzle:IsA("BasePart") and muzzle:IsDescendantOf(tool) then
        return muzzle.Position
    end

    local handle = tool:FindFirstChild("Handle")
    if handle and handle:IsA("BasePart") then
        return handle.Position
    end

    return nil
end

local function getLastShot(player, tool)
    local playerShots = lastShots[player]
    if not playerShots then
        playerShots = setmetatable({}, {__mode = "k"})
        lastShots[player] = playerShots
    end
    return playerShots[tool] or 0, playerShots
end

function WeaponGuard.SetAmmo(tool, amount, maxAmmo, attributeName)
    if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
        return false
    end

    if not finiteNumber(amount) or amount < 0 or amount % 1 ~= 0 then
        return false
    end

    local cap = finiteNumber(maxAmmo) and math.clamp(math.floor(maxAmmo), 0, 100000) or 100000
    if amount > cap then
        return false
    end

    tool:SetAttribute(attributeName or "Ammo", amount)
    return true
end

function WeaponGuard.GetAmmo(tool, attributeName)
    if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then
        return nil
    end

    local amount = tool:GetAttribute(attributeName or "Ammo")
    if not finiteNumber(amount) or amount < 0 or amount % 1 ~= 0 then
        return nil
    end

    return amount
end

function WeaponGuard.BindHitscan(remote, options, onHit)
    assert(typeof(remote) == "Instance" and remote:IsA("RemoteEvent"), "A RemoteEvent is required")
    assert(not bindings[remote], "This weapon remote is already bound")
    assert(type(options) == "table", "Weapon options are required")
    assert(type(options.ToolName) == "string" and options.ToolName ~= "", "ToolName is required")
    assert(type(onHit) == "function", "A server hit callback is required")

    local settings = {
        ToolName = options.ToolName,
        AmmoAttribute = options.AmmoAttribute or "Ammo",
        MaxAmmoAttribute = options.MaxAmmoAttribute or "MaxAmmo",
        MuzzleAttachment = options.MuzzleAttachment or "Muzzle",
        FireInterval = math.clamp(tonumber(options.FireInterval) or 0.2, 0.03, 5),
        Range = math.clamp(tonumber(options.Range) or 500, 1, Config.WEAPON_MAX_RANGE),
        Capacity = math.clamp(tonumber(options.Capacity) or 8, 1, Config.MAX_REMOTE_CAPACITY),
        RefillPerSecond = math.clamp(tonumber(options.RefillPerSecond) or 12, 0.1, Config.MAX_REMOTE_REFILL),
        MaxMuzzleDistance = math.clamp(tonumber(options.MaxMuzzleDistance) or Config.WEAPON_MAX_MUZZLE_DISTANCE, 2, 100),
        CollisionGroup = options.CollisionGroup,
        CanFire = options.CanFire
    }

    assert(settings.CanFire == nil or type(settings.CanFire) == "function", "CanFire must be a function or nil")

    local connection = remote.OnServerEvent:Connect(function(player, direction, ...)
        if select("#", ...) > 0 then
            Service.Report(player, "WeaponExtraArguments:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        if not Service.CheckRemote(player, "WeaponFire:" .. settings.ToolName, settings.Capacity, settings.RefillPerSecond) then
            return
        end

        if not finiteDirection(direction) then
            Service.Report(player, "WeaponInvalidDirection:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        local character = player.Character
        if not character then
            return
        end

        local humanoid = character:FindFirstChildOfClass("Humanoid")
        local root = character:FindFirstChild("HumanoidRootPart")
        if not humanoid or humanoid.Health <= 0 or not root then
            return
        end

        local tool = character:FindFirstChild(settings.ToolName)
        if not tool or not tool:IsA("Tool") or not tool.Enabled then
            Service.Report(player, "WeaponNotEquipped:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        if tool:GetAttribute("Reloading") == true or tool:GetAttribute("Disabled") == true then
            return
        end

        if settings.CanFire then
            local ok, accepted = pcall(settings.CanFire, player, tool)
            if not ok or accepted ~= true then
                return
            end
        end

        local origin = getMuzzle(tool, settings.MuzzleAttachment)
        if not origin or (origin - root.Position).Magnitude > settings.MaxMuzzleDistance then
            Service.Report(player, "WeaponInvalidMuzzle:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        local ammo = WeaponGuard.GetAmmo(tool, settings.AmmoAttribute)
        local maxAmmo = tool:GetAttribute(settings.MaxAmmoAttribute)
        if ammo == nil or ammo < 1 then
            Service.Report(player, "WeaponNoAmmo:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        if maxAmmo ~= nil and (not finiteNumber(maxAmmo) or maxAmmo < 0 or ammo > maxAmmo) then
            Service.Report(player, "WeaponAmmoOutOfRange:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        local timeNow = os.clock()
        local previousShot, playerShots = getLastShot(player, tool)
        if timeNow - previousShot < settings.FireInterval then
            Service.Report(player, "WeaponFireRate:" .. settings.ToolName, Config.WEAPON_INVALID_FLAG_WEIGHT)
            return
        end

        local unitDirection = direction.Unit
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {character}
        params.IgnoreWater = true

        if settings.CollisionGroup then
            params.CollisionGroup = settings.CollisionGroup
        end

        local result = workspace:Raycast(origin, unitDirection * settings.Range, params)

        playerShots[tool] = timeNow
        tool:SetAttribute(settings.AmmoAttribute, ammo - 1)

        local ok, err = pcall(onHit, player, result, tool, origin, unitDirection)
        if not ok then
            warn("[WeaponGuard] Hit callback error: " .. tostring(err))
        end
    end)

    bindings[remote] = connection

    if not playerConnections[remote] then
        playerConnections[remote] = Players.PlayerRemoving:Connect(function(player)
            lastShots[player] = nil
        end)
    end

    return connection
end

function WeaponGuard.Unbind(remote)
    local connection = bindings[remote]
    if not connection then
        return false
    end

    connection:Disconnect()
    bindings[remote] = nil

    local cleanup = playerConnections[remote]
    if cleanup then
        cleanup:Disconnect()
        playerConnections[remote] = nil
    end

    return true
end

return WeaponGuard

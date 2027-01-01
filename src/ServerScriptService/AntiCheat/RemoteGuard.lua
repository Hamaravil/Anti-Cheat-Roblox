local Service = require(script.Parent:WaitForChild("AntiCheatService"))
local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local RemoteGuard = {}

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function parseSettings(options)
    local settings = type(options) == "table" and options or {}
    return {
        Capacity = finiteNumber(settings.Capacity) and settings.Capacity or 8,
        RefillPerSecond = finiteNumber(settings.RefillPerSecond) and settings.RefillPerSecond or 4,
        InvalidWeight = finiteNumber(settings.InvalidWeight) and settings.InvalidWeight or Config.REMOTE_INVALID_FLAG_WEIGHT,
        MaxArguments = finiteNumber(settings.MaxArguments) and math.clamp(math.floor(settings.MaxArguments), 0, 20) or 8
    }
end

local function validateRemote(remote, key, validator, handler)
    assert(typeof(remote) == "Instance", "Remote must be an Instance")
    assert(remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction"), "Remote must be a RemoteEvent or RemoteFunction")
    assert(type(key) == "string" and #key > 0 and #key <= 64, "A valid remote key is required")
    assert(type(handler) == "function", "Handler must be a function")
    assert(validator == nil or type(validator) == "function", "Validator must be a function or nil")
end

local function execute(player, key, settings, validator, handler, ...)
    if not Service.CheckRemote(player, key, settings.Capacity, settings.RefillPerSecond) then
        return false, "rate_limited"
    end

    if select("#", ...) > settings.MaxArguments then
        Service.Report(player, "RemoteArgumentOverflow:" .. key, settings.InvalidWeight)
        return false, "too_many_arguments"
    end

    if validator then
        local ok, accepted, reason = pcall(validator, player, ...)
        if not ok then
            warn("[RemoteGuard] Validator error for " .. key .. ": " .. tostring(accepted))
            Service.Report(player, "RemoteValidatorError:" .. key, settings.InvalidWeight)
            return false, "validator_error"
        end

        if accepted ~= true then
            Service.Report(player, "InvalidRemotePayload:" .. key, settings.InvalidWeight)
            return false, tostring(reason or "invalid_payload")
        end
    end

    local ok, result = pcall(handler, player, ...)
    if not ok then
        warn("[RemoteGuard] Handler error for " .. key .. ": " .. tostring(result))
        Service.Report(player, "RemoteHandlerError:" .. key, settings.InvalidWeight)
        return false, "handler_error"
    end

    return true, result
end

function RemoteGuard.BindEvent(remote, key, options, validator, handler)
    validateRemote(remote, key, validator, handler)
    assert(remote:IsA("RemoteEvent"), "BindEvent requires a RemoteEvent")
    local settings = parseSettings(options)

    return remote.OnServerEvent:Connect(function(player, ...)
        execute(player, key, settings, validator, handler, ...)
    end)
end

function RemoteGuard.BindFunction(remote, key, options, validator, handler)
    validateRemote(remote, key, validator, handler)
    assert(remote:IsA("RemoteFunction"), "BindFunction requires a RemoteFunction")
    local settings = parseSettings(options)

    remote.OnServerInvoke = function(player, ...)
        local packed = table.pack(execute(player, key, settings, validator, handler, ...))
        if not packed[1] then
            return false, packed[2]
        end
        return true, packed[2]
    end
end

function RemoteGuard.IsFiniteNumber(value, minimum, maximum)
    if not finiteNumber(value) then
        return false
    end
    if minimum ~= nil and value < minimum then
        return false
    end
    if maximum ~= nil and value > maximum then
        return false
    end
    return true
end

function RemoteGuard.IsVector3(value, maxMagnitude)
    if typeof(value) ~= "Vector3" then
        return false
    end
    if not finiteNumber(value.X) or not finiteNumber(value.Y) or not finiteNumber(value.Z) then
        return false
    end
    return maxMagnitude == nil or value.Magnitude <= maxMagnitude
end

function RemoteGuard.IsCFrame(value)
    if typeof(value) ~= "CFrame" then
        return false
    end

    local components = {value:GetComponents()}
    for _, component in ipairs(components) do
        if not finiteNumber(component) then
            return false
        end
    end
    return true
end

function RemoteGuard.IsString(value, minimumLength, maximumLength)
    if type(value) ~= "string" then
        return false
    end
    local length = #value
    return length >= (minimumLength or 0) and length <= (maximumLength or 128)
end

function RemoteGuard.IsInstanceOf(value, className)
    return typeof(value) == "Instance" and type(className) == "string" and value:IsA(className)
end

function RemoteGuard.IsOwnedByPlayer(instance, player)
    if typeof(instance) ~= "Instance" or not player or not player:IsA("Player") then
        return false
    end

    local character = player.Character
    local backpack = player:FindFirstChildOfClass("Backpack")

    return (character ~= nil and instance:IsDescendantOf(character))
        or (backpack ~= nil and instance:IsDescendantOf(backpack))
end

function RemoteGuard.HasOnlyKeys(value, allowedKeys)
    if type(value) ~= "table" or type(allowedKeys) ~= "table" then
        return false
    end

    local allowed = {}
    for _, key in ipairs(allowedKeys) do
        allowed[key] = true
    end

    for key in pairs(value) do
        if not allowed[key] then
            return false
        end
    end

    return true
end

return RemoteGuard

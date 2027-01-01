local Service = require(script.Parent:WaitForChild("AntiCheatService"))
local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local RemoteGuard = {}

local boundRemotes = setmetatable({}, {__mode = "k"})

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function finiteVector3(value)
    return typeof(value) == "Vector3"
        and finiteNumber(value.X)
        and finiteNumber(value.Y)
        and finiteNumber(value.Z)
end

local function finiteCFrame(value)
    if typeof(value) ~= "CFrame" then
        return false
    end

    for _, component in ipairs({value:GetComponents()}) do
        if not finiteNumber(component) then
            return false
        end
    end
    return true
end

local function inspectValue(value, depth, budget, seen, settings)
    budget.Nodes += 1
    if budget.Nodes > settings.MaxTotalNodes then
        return false
    end

    local valueType = typeof(value)

    if valueType == "nil" or valueType == "boolean" then
        return true
    end

    if valueType == "number" then
        return finiteNumber(value)
    end

    if valueType == "string" then
        return #value <= settings.MaxStringLength
    end

    if valueType == "Vector3" then
        return finiteVector3(value)
    end

    if valueType == "Vector2" then
        return finiteNumber(value.X) and finiteNumber(value.Y)
    end

    if valueType == "CFrame" then
        return finiteCFrame(value)
    end

    if valueType == "Color3" then
        return finiteNumber(value.R) and finiteNumber(value.G) and finiteNumber(value.B)
    end

    if valueType == "UDim" then
        return finiteNumber(value.Scale) and finiteNumber(value.Offset)
    end

    if valueType == "UDim2" then
        return finiteNumber(value.X.Scale)
            and finiteNumber(value.X.Offset)
            and finiteNumber(value.Y.Scale)
            and finiteNumber(value.Y.Offset)
    end

    if valueType == "Rect" then
        return finiteNumber(value.Min.X)
            and finiteNumber(value.Min.Y)
            and finiteNumber(value.Max.X)
            and finiteNumber(value.Max.Y)
    end

    if valueType == "NumberRange" then
        return finiteNumber(value.Min) and finiteNumber(value.Max)
    end

    if valueType == "BrickColor" then
        return finiteNumber(value.Number)
    end

    if valueType == "EnumItem" or valueType == "Instance" then
        if valueType == "Instance" then
            budget.Instances += 1
            return budget.Instances <= settings.MaxInstances
        end
        return true
    end

    if type(value) ~= "table" or depth >= settings.MaxDepth or seen[value] then
        return false
    end

    seen[value] = true
    local entries = 0

    for key, child in pairs(value) do
        entries += 1
        if entries > settings.MaxTableEntries then
            return false
        end

        local keyType = typeof(key)
        if keyType ~= "string" and keyType ~= "number" then
            return false
        end
        if keyType == "string" and #key > settings.MaxStringLength then
            return false
        end
        if keyType == "number" and not finiteNumber(key) then
            return false
        end

        if not inspectValue(child, depth + 1, budget, seen, settings) then
            return false
        end
    end

    seen[value] = nil
    return true
end

local function parseSettings(options)
    local settings = type(options) == "table" and options or {}
    return {
        Capacity = finiteNumber(settings.Capacity) and settings.Capacity or 8,
        RefillPerSecond = finiteNumber(settings.RefillPerSecond) and settings.RefillPerSecond or 4,
        InvalidWeight = finiteNumber(settings.InvalidWeight) and settings.InvalidWeight or Config.REMOTE_INVALID_FLAG_WEIGHT,
        MaxArguments = finiteNumber(settings.MaxArguments) and math.clamp(math.floor(settings.MaxArguments), 0, Config.MAX_REMOTE_ARGUMENTS) or 8,
        MaxDepth = finiteNumber(settings.MaxDepth) and math.clamp(math.floor(settings.MaxDepth), 1, Config.MAX_REMOTE_TABLE_DEPTH) or Config.MAX_REMOTE_TABLE_DEPTH,
        MaxTableEntries = finiteNumber(settings.MaxTableEntries) and math.clamp(math.floor(settings.MaxTableEntries), 1, Config.MAX_REMOTE_TABLE_ENTRIES) or Config.MAX_REMOTE_TABLE_ENTRIES,
        MaxTotalNodes = finiteNumber(settings.MaxTotalNodes) and math.clamp(math.floor(settings.MaxTotalNodes), 1, Config.MAX_REMOTE_TOTAL_NODES) or Config.MAX_REMOTE_TOTAL_NODES,
        MaxStringLength = finiteNumber(settings.MaxStringLength) and math.clamp(math.floor(settings.MaxStringLength), 1, Config.MAX_REMOTE_STRING_LENGTH) or Config.MAX_REMOTE_STRING_LENGTH,
        MaxInstances = finiteNumber(settings.MaxInstances) and math.clamp(math.floor(settings.MaxInstances), 0, Config.MAX_REMOTE_INSTANCES) or Config.MAX_REMOTE_INSTANCES
    }
end

local function validateRemote(remote, key, validator, handler)
    assert(typeof(remote) == "Instance", "Remote must be an Instance")
    assert(remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction"), "Remote must be a RemoteEvent or RemoteFunction")
    assert(type(key) == "string" and #key > 0 and #key <= 64, "A valid remote key is required")
    assert(type(handler) == "function", "Handler must be a function")
    assert(validator == nil or type(validator) == "function", "Validator must be a function or nil")
    assert(not boundRemotes[remote], "This remote is already bound to RemoteGuard")
end

local function validateArguments(player, key, settings, ...)
    local arguments = table.pack(...)
    if arguments.n > settings.MaxArguments then
        Service.Report(player, "RemoteArgumentOverflow:" .. key, settings.InvalidWeight)
        return false
    end

    local budget = {Nodes = 0, Instances = 0}
    local seen = {}

    for index = 1, arguments.n do
        if not inspectValue(arguments[index], 0, budget, seen, settings) then
            Service.Report(player, "UnsafeRemotePayload:" .. key, settings.InvalidWeight)
            return false
        end
    end

    return true
end

local function execute(player, key, settings, validator, handler, ...)
    if not Service.CheckRemote(player, key, settings.Capacity, settings.RefillPerSecond) then
        return false, "rate_limited"
    end

    if not validateArguments(player, key, settings, ...) then
        return false, "unsafe_payload"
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

    local connection = remote.OnServerEvent:Connect(function(player, ...)
        execute(player, key, settings, validator, handler, ...)
    end)

    boundRemotes[remote] = connection
    return connection
end

function RemoteGuard.BindFunction(remote, key, options, validator, handler)
    validateRemote(remote, key, validator, handler)
    assert(remote:IsA("RemoteFunction"), "BindFunction requires a RemoteFunction")
    assert(remote.OnServerInvoke == nil, "RemoteFunction already has a server callback")
    local settings = parseSettings(options)

    local callback = function(player, ...)
        local packed = table.pack(execute(player, key, settings, validator, handler, ...))
        if not packed[1] then
            return false, packed[2]
        end
        return true, packed[2]
    end

    remote.OnServerInvoke = callback
    boundRemotes[remote] = callback
    return callback
end

function RemoteGuard.Unbind(remote)
    local binding = boundRemotes[remote]
    if not binding then
        return false
    end

    if typeof(binding) == "RBXScriptConnection" then
        binding:Disconnect()
    elseif remote:IsA("RemoteFunction") and remote.OnServerInvoke == binding then
        remote.OnServerInvoke = nil
    end

    boundRemotes[remote] = nil
    return true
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
    if not finiteVector3(value) then
        return false
    end
    return maxMagnitude == nil or value.Magnitude <= maxMagnitude
end

function RemoteGuard.IsCFrame(value)
    return finiteCFrame(value)
end

function RemoteGuard.IsString(value, minimumLength, maximumLength)
    if type(value) ~= "string" then
        return false
    end
    local length = #value
    return length >= (minimumLength or 0) and length <= (maximumLength or Config.MAX_REMOTE_STRING_LENGTH)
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

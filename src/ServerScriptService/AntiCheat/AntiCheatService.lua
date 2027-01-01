local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local Service = {}

local states = {}
local playerConnections = {}
local serviceConnections = {}
local heartbeatConnection
local started = false

local function now()
    return os.clock()
end

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function finiteVector3(value)
    return typeof(value) == "Vector3"
        and finiteNumber(value.X)
        and finiteNumber(value.Y)
        and finiteNumber(value.Z)
        and math.abs(value.X) <= Config.MAX_WORLD_COORDINATE
        and math.abs(value.Y) <= Config.MAX_WORLD_COORDINATE
        and math.abs(value.Z) <= Config.MAX_WORLD_COORDINATE
end

local function disconnectAll(connections)
    for _, connection in ipairs(connections) do
        connection:Disconnect()
    end
    table.clear(connections)
end

local function getState(player)
    local state = states[player]
    if state then
        return state
    end

    state = {
        player = player,
        score = 0,
        evidence = {},
        reportTimes = {},
        kicked = false,
        profile = {
            MaxWalkSpeed = Config.DEFAULT_MAX_WALK_SPEED,
            MaxJumpPower = Config.DEFAULT_MAX_JUMP_POWER,
            MaxJumpHeight = Config.DEFAULT_MAX_JUMP_HEIGHT,
            UseJumpPower = Config.DEFAULT_USE_JUMP_POWER,
            MaxHorizontalSpeed = nil,
            AllowFlight = false,
            AllowPhysicsMotion = false,
            IgnoreSpeedCheck = false,
            IgnoreNoclipCheck = false,
            IgnorePropertyCheck = false
        },
        remoteBuckets = {},
        character = nil,
        humanoid = nil,
        root = nil,
        lastPosition = nil,
        lastSampleAt = now(),
        nextSample = 0,
        graceUntil = 0,
        speedStrikes = 0,
        airborneSince = nil,
        lastFlightFlagAt = 0,
        lastNoclipFlagAt = 0,
        lastPropertyFlagAt = 0,
        lastVelocityFlagAt = 0,
        characterConnections = {}
    }

    states[player] = state
    return state
end

local function appendEvidence(state, category, weight)
    local evidence = state.evidence
    table.insert(evidence, {
        Timestamp = os.time(),
        Category = category,
        Weight = weight,
        Score = state.score
    })

    while #evidence > Config.MAX_EVIDENCE_PER_PLAYER do
        table.remove(evidence, 1)
    end
end

function Service.Report(player, category, weight)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return 0
    end

    local state = getState(player)
    local safeCategory = type(category) == "string" and string.sub(category, 1, 64) or "Unknown"
    local timeNow = now()
    local previousReport = state.reportTimes[safeCategory] or 0

    if timeNow - previousReport < Config.REPORT_CATEGORY_COOLDOWN then
        return state.score
    end

    state.reportTimes[safeCategory] = timeNow
    local amount = math.clamp(finiteNumber(weight) and weight or 1, 1, 100)
    state.score += amount
    appendEvidence(state, safeCategory, amount)

    warn(string.format("[AntiCheat v%s] %s | %s | +%d | score %.1f", Config.VERSION, player.Name, safeCategory, amount, state.score))

    if Config.KICK_ENABLED and not state.kicked and state.score >= Config.KICK_SCORE then
        state.kicked = true
        player:Kick("Se ha detectado actividad invalida. Si crees que es un error, contacta con el equipo del juego.")
    end

    return state.score
end

function Service.GetScore(player)
    local state = states[player]
    return state and state.score or 0
end

function Service.GetEvidence(player)
    local state = states[player]
    if not state then
        return {}
    end

    local copy = {}
    for index, item in ipairs(state.evidence) do
        copy[index] = table.clone(item)
    end
    return copy
end

function Service.GetSnapshot(player)
    local state = states[player]
    if not state then
        return {
            Score = 0,
            Evidence = {},
            Version = Config.VERSION,
            Profile = nil
        }
    end

    return {
        Score = state.score,
        Evidence = Service.GetEvidence(player),
        Version = Config.VERSION,
        Profile = table.clone(state.profile)
    }
end

function Service.GrantMovementGrace(player, duration)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return false
    end

    local state = getState(player)
    local seconds = math.clamp(finiteNumber(duration) and duration or 1, 0, Config.MOVEMENT_GRACE_MAX)
    local timeNow = now()

    state.graceUntil = math.max(state.graceUntil, timeNow + seconds)
    state.speedStrikes = 0
    state.airborneSince = nil
    state.lastSampleAt = timeNow

    if state.root and state.root.Parent then
        state.lastPosition = state.root.Position
    end

    return true
end

function Service.TeleportPlayer(player, destination, graceDuration)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return false
    end

    if typeof(destination) ~= "CFrame" then
        return false
    end

    local components = {destination:GetComponents()}
    for _, component in ipairs(components) do
        if not finiteNumber(component) then
            return false
        end
    end

    local position = destination.Position
    if math.abs(position.X) > Config.MAX_WORLD_COORDINATE
        or math.abs(position.Y) > Config.MAX_WORLD_COORDINATE
        or math.abs(position.Z) > Config.MAX_WORLD_COORDINATE then
        return false
    end

    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not character or not humanoid or humanoid.Health <= 0 then
        return false
    end

    Service.GrantMovementGrace(player, graceDuration or 2)
    character:PivotTo(destination)
    return true
end

local function applyMovementProfile(state)
    local humanoid = state.humanoid
    if not humanoid or not humanoid.Parent then
        return
    end

    humanoid.WalkSpeed = state.profile.MaxWalkSpeed
    humanoid.UseJumpPower = state.profile.UseJumpPower
    humanoid.JumpPower = state.profile.MaxJumpPower
    humanoid.JumpHeight = state.profile.MaxJumpHeight
end

function Service.SetMovementProfile(player, profile)
    if not player or not player:IsA("Player") or player.Parent ~= Players or type(profile) ~= "table" then
        return false
    end

    local state = getState(player)
    local nextProfile = table.clone(state.profile)
    local numericKeys = {
        "MaxWalkSpeed",
        "MaxJumpPower",
        "MaxJumpHeight",
        "MaxHorizontalSpeed"
    }
    local booleanKeys = {
        "AllowFlight",
        "AllowPhysicsMotion",
        "IgnoreSpeedCheck",
        "IgnoreNoclipCheck",
        "IgnorePropertyCheck",
        "UseJumpPower"
    }
    local allowed = {}

    for _, key in ipairs(numericKeys) do
        allowed[key] = true
    end
    for _, key in ipairs(booleanKeys) do
        allowed[key] = true
    end

    for key in pairs(profile) do
        if not allowed[key] then
            return false
        end
    end

    for _, key in ipairs(numericKeys) do
        local value = profile[key]
        if value ~= nil then
            if key == "MaxHorizontalSpeed" and value == false then
                nextProfile[key] = nil
            else
                if not finiteNumber(value) or value < 0 or value > 500 then
                    return false
                end
                nextProfile[key] = value
            end
        end
    end

    for _, key in ipairs(booleanKeys) do
        local value = profile[key]
        if value ~= nil then
            if type(value) ~= "boolean" then
                return false
            end
            nextProfile[key] = value
        end
    end

    state.profile = nextProfile
    applyMovementProfile(state)
    Service.GrantMovementGrace(player, 1)
    return true
end

function Service.ResetMovementProfile(player)
    return Service.SetMovementProfile(player, {
        MaxWalkSpeed = Config.DEFAULT_MAX_WALK_SPEED,
        MaxJumpPower = Config.DEFAULT_MAX_JUMP_POWER,
        MaxJumpHeight = Config.DEFAULT_MAX_JUMP_HEIGHT,
        UseJumpPower = Config.DEFAULT_USE_JUMP_POWER,
        MaxHorizontalSpeed = false,
        AllowFlight = false,
        AllowPhysicsMotion = false,
        IgnoreSpeedCheck = false,
        IgnoreNoclipCheck = false,
        IgnorePropertyCheck = false
    })
end

function Service.CheckRemote(player, key, capacity, refillPerSecond)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return false
    end

    if type(key) ~= "string" or key == "" or #key > 64 then
        return false
    end

    local state = getState(player)
    local cap = math.clamp(finiteNumber(capacity) and capacity or 8, 1, Config.MAX_REMOTE_CAPACITY)
    local refill = math.clamp(finiteNumber(refillPerSecond) and refillPerSecond or 4, 0.1, Config.MAX_REMOTE_REFILL)
    local timeNow = now()
    local bucket = state.remoteBuckets[key]

    if not bucket then
        bucket = {
            tokens = cap,
            lastUpdate = timeNow,
            lastFlagAt = 0
        }
        state.remoteBuckets[key] = bucket
    end

    local elapsed = math.max(0, timeNow - bucket.lastUpdate)
    bucket.tokens = math.min(cap, bucket.tokens + elapsed * refill)
    bucket.lastUpdate = timeNow

    if bucket.tokens >= 1 then
        bucket.tokens -= 1
        return true
    end

    if timeNow - bucket.lastFlagAt >= 1 then
        bucket.lastFlagAt = timeNow
        Service.Report(player, "RemoteRateLimit:" .. key, Config.REMOTE_LIMIT_FLAG_WEIGHT)
    end

    return false
end

local function auditMovementProperties(player, state, timeNow)
    if not Config.ENFORCE_MOVEMENT_PROPERTIES or state.profile.IgnorePropertyCheck or timeNow < state.graceUntil then
        return
    end

    local humanoid = state.humanoid
    if not humanoid or not humanoid.Parent then
        return
    end

    local profile = state.profile
    local invalidProperty

    if humanoid.UseJumpPower ~= profile.UseJumpPower then
        invalidProperty = "UseJumpPower"
        humanoid.UseJumpPower = profile.UseJumpPower
    elseif humanoid.WalkSpeed > profile.MaxWalkSpeed + Config.PROPERTY_TOLERANCE then
        invalidProperty = "WalkSpeed"
        humanoid.WalkSpeed = profile.MaxWalkSpeed
    elseif humanoid.UseJumpPower and humanoid.JumpPower > profile.MaxJumpPower + Config.PROPERTY_TOLERANCE then
        invalidProperty = "JumpPower"
        humanoid.JumpPower = profile.MaxJumpPower
    elseif not humanoid.UseJumpPower and humanoid.JumpHeight > profile.MaxJumpHeight + Config.PROPERTY_TOLERANCE then
        invalidProperty = "JumpHeight"
        humanoid.JumpHeight = profile.MaxJumpHeight
    end

    if invalidProperty and timeNow - state.lastPropertyFlagAt >= Config.PROPERTY_FLAG_COOLDOWN then
        state.lastPropertyFlagAt = timeNow
        Service.Report(player, "MovementProperty:" .. invalidProperty, Config.PROPERTY_FLAG_WEIGHT)
    end
end

local function checkNoclip(player, state, previousPosition, currentPosition, timeNow)
    if not Config.NOCLIP_CHECK_ENABLED or state.profile.IgnoreNoclipCheck or state.profile.AllowPhysicsMotion then
        return
    end

    if timeNow - state.lastNoclipFlagAt < Config.NOCLIP_FLAG_COOLDOWN then
        return
    end

    local direction = currentPosition - previousPosition
    if direction.Magnitude < 2 then
        return
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {state.character}
    params.RespectCanCollide = true

    local result = workspace:Raycast(previousPosition + Vector3.new(0, 1.5, 0), direction, params)

    if result and result.Instance and result.Instance.CanCollide then
        state.lastNoclipFlagAt = timeNow
        Service.Report(player, "Noclip", Config.NOCLIP_FLAG_WEIGHT)
    end
end

local function samplePlayer(player, state, timeNow)
    local humanoid = state.humanoid
    local root = state.root

    if not humanoid or not root or not root.Parent or humanoid.Health <= 0 then
        return
    end

    auditMovementProperties(player, state, timeNow)

    local currentPosition = root.Position
    if not finiteVector3(currentPosition) then
        Service.Report(player, "InvalidCharacterPosition", 25)
        return
    end

    local previousPosition = state.lastPosition
    local elapsed = math.max(0.05, timeNow - state.lastSampleAt)
    state.lastPosition = currentPosition
    state.lastSampleAt = timeNow

    if not previousPosition then
        return
    end

    if timeNow < state.graceUntil then
        state.speedStrikes = 0
        state.airborneSince = nil
        return
    end

    local displacement = currentPosition - previousPosition
    local profile = state.profile
    local physicsAllowed = profile.AllowPhysicsMotion
    local seated = humanoid.SeatPart ~= nil

    if Config.TELEPORT_CHECK_ENABLED then
        local dynamicAllowance = Config.MAX_POSITION_DELTA + profile.MaxWalkSpeed * elapsed * 2
        if displacement.Magnitude > dynamicAllowance and not physicsAllowed then
            Service.Report(player, "UnauthorizedTeleport", Config.TELEPORT_FLAG_WEIGHT)
            state.speedStrikes = 0
            state.airborneSince = nil
            return
        end
    end

    local speedCheckAllowed = not profile.IgnoreSpeedCheck and not physicsAllowed and not seated

    if Config.SPEED_CHECK_ENABLED and speedCheckAllowed then
        local horizontalDistance = Vector3.new(displacement.X, 0, displacement.Z).Magnitude
        local horizontalSpeed = horizontalDistance / elapsed
        local maxSpeed = profile.MaxHorizontalSpeed or (profile.MaxWalkSpeed * Config.SPEED_MULTIPLIER + Config.SPEED_ALLOWANCE)

        if horizontalSpeed > maxSpeed then
            state.speedStrikes += 1
            if state.speedStrikes >= Config.SPEED_STRIKES_BEFORE_FLAG then
                Service.Report(player, "MovementSpeed", Config.SPEED_FLAG_WEIGHT)
                state.speedStrikes = 0
            end
        else
            state.speedStrikes = math.max(0, state.speedStrikes - 1)
        end
    else
        state.speedStrikes = 0
    end

    if Config.VELOCITY_CHECK_ENABLED and not physicsAllowed and not seated and timeNow - state.lastVelocityFlagAt >= Config.VELOCITY_FLAG_COOLDOWN then
        local velocity = root.AssemblyLinearVelocity
        local horizontalVelocity = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

        if horizontalVelocity > Config.MAX_HORIZONTAL_VELOCITY then
            state.lastVelocityFlagAt = timeNow
            Service.Report(player, "ExcessiveHorizontalVelocity", Config.VELOCITY_FLAG_WEIGHT)
        end
    end

    checkNoclip(player, state, previousPosition, currentPosition, timeNow)

    if Config.FLIGHT_CHECK_ENABLED and not profile.AllowFlight and not physicsAllowed then
        if humanoid.FloorMaterial == Enum.Material.Air then
            state.airborneSince = state.airborneSince or timeNow
            if timeNow - state.airborneSince >= Config.MAX_AIR_TIME and timeNow - state.lastFlightFlagAt >= Config.FLIGHT_FLAG_COOLDOWN then
                state.lastFlightFlagAt = timeNow
                Service.Report(player, "ProlongedAirTime", Config.FLIGHT_FLAG_WEIGHT)
            end
        else
            state.airborneSince = nil
        end
    end
end

local function detachCharacter(state)
    disconnectAll(state.characterConnections)
    state.character = nil
    state.humanoid = nil
    state.root = nil
    state.lastPosition = nil
    state.airborneSince = nil
    state.speedStrikes = 0
end

local function attachCharacter(player, character)
    local state = getState(player)
    detachCharacter(state)
    state.character = character
    state.graceUntil = now() + Config.SPAWN_GRACE_SECONDS
    state.profile = {
        MaxWalkSpeed = Config.DEFAULT_MAX_WALK_SPEED,
        MaxJumpPower = Config.DEFAULT_MAX_JUMP_POWER,
        MaxJumpHeight = Config.DEFAULT_MAX_JUMP_HEIGHT,
        UseJumpPower = Config.DEFAULT_USE_JUMP_POWER,
        MaxHorizontalSpeed = nil,
        AllowFlight = false,
        AllowPhysicsMotion = false,
        IgnoreSpeedCheck = false,
        IgnoreNoclipCheck = false,
        IgnorePropertyCheck = false
    }

    task.spawn(function()
        local humanoid = character:WaitForChild("Humanoid", 10)
        local root = character:WaitForChild("HumanoidRootPart", 10)

        if not humanoid or not root or player.Character ~= character or state.character ~= character then
            return
        end

        state.humanoid = humanoid
        state.root = root
        state.lastPosition = root.Position
        state.lastSampleAt = now()
        state.nextSample = now() + Config.SAMPLE_INTERVAL

        local function audit()
            if state.character == character then
                auditMovementProperties(player, state, now())
            end
        end

        table.insert(state.characterConnections, humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(audit))
        table.insert(state.characterConnections, humanoid:GetPropertyChangedSignal("JumpPower"):Connect(audit))
        table.insert(state.characterConnections, humanoid:GetPropertyChangedSignal("JumpHeight"):Connect(audit))
        table.insert(state.characterConnections, humanoid:GetPropertyChangedSignal("UseJumpPower"):Connect(audit))
        table.insert(state.characterConnections, humanoid.Died:Connect(function()
            state.airborneSince = nil
        end))

        if Config.ENFORCE_MOVEMENT_PROPERTIES then
            applyMovementProfile(state)
        end
    end)
end

local function addPlayer(player)
    if states[player] then
        return
    end

    getState(player)

    playerConnections[player] = player.CharacterAdded:Connect(function(character)
        attachCharacter(player, character)
    end)

    if player.Character then
        attachCharacter(player, player.Character)
    end
end

local function removePlayer(player)
    local state = states[player]
    if state then
        detachCharacter(state)
    end

    local connection = playerConnections[player]
    if connection then
        connection:Disconnect()
        playerConnections[player] = nil
    end

    states[player] = nil
end

function Service.Start()
    if started then
        return
    end

    started = true

    table.insert(serviceConnections, Players.PlayerAdded:Connect(addPlayer))
    table.insert(serviceConnections, Players.PlayerRemoving:Connect(removePlayer))

    for _, player in ipairs(Players:GetPlayers()) do
        addPlayer(player)
    end

    heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime)
        local timeNow = now()

        for player, state in pairs(states) do
            state.score = math.max(0, state.score - Config.FLAG_DECAY_PER_SECOND * deltaTime)

            if timeNow >= state.nextSample then
                state.nextSample = timeNow + Config.SAMPLE_INTERVAL
                samplePlayer(player, state, timeNow)
            end
        end
    end)
end

function Service.Stop()
    if not started then
        return
    end

    started = false

    if heartbeatConnection then
        heartbeatConnection:Disconnect()
        heartbeatConnection = nil
    end

    disconnectAll(serviceConnections)

    for player in pairs(states) do
        removePlayer(player)
    end
end

return Service

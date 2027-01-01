local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local Service = {}

local states = {}
local playerConnections = {}
local heartbeatConnection
local started = false

local function clock()
    return os.clock()
end

local function getState(player)
    local state = states[player]
    if state then
        return state
    end

    state = {
        player = player,
        score = 0,
        profile = {
            MaxWalkSpeed = Config.DEFAULT_MAX_WALK_SPEED,
            MaxHorizontalSpeed = nil,
            AllowFlight = false,
            IgnoreSpeedCheck = false,
            IgnoreNoclipCheck = false
        },
        remoteBuckets = {},
        character = nil,
        humanoid = nil,
        root = nil,
        lastPosition = nil,
        nextSample = 0,
        graceUntil = 0,
        speedStrikes = 0,
        airborneSince = nil,
        lastFlightFlagAt = 0,
        lastNoclipFlagAt = 0
    }

    states[player] = state
    return state
end

function Service.Report(player, category, weight)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return 0
    end

    local state = getState(player)
    local amount = math.clamp(tonumber(weight) or 1, 1, 100)
    state.score += amount

    warn(string.format("[AntiCheat] %s | %s | +%d | score %.1f", player.Name, tostring(category), amount, state.score))

    if Config.KICK_ENABLED and state.score >= Config.KICK_SCORE then
        player:Kick("Se ha detectado actividad invalida. Si crees que es un error, contacta con el equipo del juego.")
    end

    return state.score
end

function Service.GetScore(player)
    local state = states[player]
    return state and state.score or 0
end

function Service.GrantMovementGrace(player, duration)
    local state = getState(player)
    local seconds = math.clamp(tonumber(duration) or 1, 0, 30)
    state.graceUntil = math.max(state.graceUntil, clock() + seconds)
    state.speedStrikes = 0
    state.airborneSince = nil

    if state.root then
        state.lastPosition = state.root.Position
        state.nextSample = clock() + Config.SAMPLE_INTERVAL
    end
end

function Service.SetMovementProfile(player, profile)
    if type(profile) ~= "table" then
        return false
    end

    local state = getState(player)
    local nextProfile = table.clone(state.profile)

    for _, key in ipairs({"MaxWalkSpeed", "MaxHorizontalSpeed"}) do
        local value = profile[key]
        if value ~= nil then
            if type(value) ~= "number" or value ~= value or value < 0 or value > 500 then
                return false
            end
            nextProfile[key] = value
        end
    end

    for _, key in ipairs({"AllowFlight", "IgnoreSpeedCheck", "IgnoreNoclipCheck"}) do
        local value = profile[key]
        if value ~= nil then
            if type(value) ~= "boolean" then
                return false
            end
            nextProfile[key] = value
        end
    end

    state.profile = nextProfile
    Service.GrantMovementGrace(player, 1)
    return true
end

function Service.CheckRemote(player, key, capacity, refillPerSecond)
    if not player or not player:IsA("Player") or player.Parent ~= Players then
        return false
    end

    if type(key) ~= "string" or key == "" or #key > 64 then
        return false
    end

    local state = getState(player)
    local maxCapacity = Config.MAX_REMOTE_CAPACITY
    local maxRefill = Config.MAX_REMOTE_REFILL
    local cap = math.clamp(tonumber(capacity) or 8, 1, maxCapacity)
    local refill = math.clamp(tonumber(refillPerSecond) or 4, 0.1, maxRefill)
    local timeNow = clock()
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

local function attachCharacter(player, character)
    local state = getState(player)
    state.character = character
    state.humanoid = nil
    state.root = nil
    state.lastPosition = nil
    state.speedStrikes = 0
    state.airborneSince = nil
    state.graceUntil = clock() + Config.SPAWN_GRACE_SECONDS

    task.spawn(function()
        local humanoid = character:WaitForChild("Humanoid", 10)
        local root = character:WaitForChild("HumanoidRootPart", 10)

        if not humanoid or not root or player.Character ~= character then
            return
        end

        state.humanoid = humanoid
        state.root = root
        state.lastPosition = root.Position
        state.nextSample = clock() + Config.SAMPLE_INTERVAL
    end)
end

local function checkNoclip(state, previousPosition, currentPosition, timeNow)
    if not Config.NOCLIP_CHECK_ENABLED or state.profile.IgnoreNoclipCheck then
        return
    end

    if timeNow - state.lastNoclipFlagAt < Config.NOCLIP_FLAG_COOLDOWN then
        return
    end

    local direction = Vector3.new(
        currentPosition.X - previousPosition.X,
        0,
        currentPosition.Z - previousPosition.Z
    )

    if direction.Magnitude < 2 then
        return
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {state.character}
    params.RespectCanCollide = true

    local origin = previousPosition + Vector3.new(0, 1.5, 0)
    local result = workspace:Raycast(origin, direction, params)

    if result and result.Instance and result.Instance.CanCollide then
        state.lastNoclipFlagAt = timeNow
        Service.Report(state.player, "Noclip", Config.NOCLIP_FLAG_WEIGHT)
    end
end

local function samplePlayer(player, state, timeNow)
    local humanoid = state.humanoid
    local root = state.root

    if not humanoid or not root or not root.Parent or humanoid.Health <= 0 then
        return
    end

    local currentPosition = root.Position
    local previousPosition = state.lastPosition
    state.lastPosition = currentPosition

    if not previousPosition then
        return
    end

    if timeNow < state.graceUntil then
        state.speedStrikes = 0
        state.airborneSince = nil
        return
    end

    local displacement = currentPosition - previousPosition

    if Config.TELEPORT_CHECK_ENABLED and displacement.Magnitude > Config.MAX_POSITION_DELTA then
        Service.Report(player, "UnauthorizedTeleport", Config.TELEPORT_FLAG_WEIGHT)
        state.speedStrikes = 0
        state.airborneSince = nil
        return
    end

    local elapsed = math.max(Config.SAMPLE_INTERVAL, timeNow - (state.lastSample or timeNow - Config.SAMPLE_INTERVAL))
    state.lastSample = timeNow

    if Config.SPEED_CHECK_ENABLED and not state.profile.IgnoreSpeedCheck and not humanoid.SeatPart then
        local horizontalDistance = Vector3.new(displacement.X, 0, displacement.Z).Magnitude
        local horizontalSpeed = horizontalDistance / elapsed
        local expectedWalkSpeed = math.max(humanoid.WalkSpeed, state.profile.MaxWalkSpeed, Config.DEFAULT_MAX_WALK_SPEED)
        local maxSpeed = state.profile.MaxHorizontalSpeed or (expectedWalkSpeed * Config.SPEED_MULTIPLIER + Config.SPEED_ALLOWANCE)

        if horizontalSpeed > maxSpeed then
            state.speedStrikes += 1
            if state.speedStrikes >= Config.SPEED_STRIKES_BEFORE_FLAG then
                Service.Report(player, "MovementSpeed", Config.SPEED_FLAG_WEIGHT)
                state.speedStrikes = 0
            end
        else
            state.speedStrikes = math.max(0, state.speedStrikes - 1)
        end
    end

    checkNoclip(state, previousPosition, currentPosition, timeNow)

    if Config.FLIGHT_CHECK_ENABLED and not state.profile.AllowFlight then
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

local function addPlayer(player)
    getState(player)

    local characterConnection = player.CharacterAdded:Connect(function(character)
        attachCharacter(player, character)
    end)

    playerConnections[player] = characterConnection

    if player.Character then
        attachCharacter(player, player.Character)
    end
end

local function removePlayer(player)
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

    Players.PlayerAdded:Connect(addPlayer)
    Players.PlayerRemoving:Connect(removePlayer)

    for _, player in ipairs(Players:GetPlayers()) do
        addPlayer(player)
    end

    heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime)
        local timeNow = clock()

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

    for player in pairs(states) do
        removePlayer(player)
    end
end

return Service

local Players = game:GetService("Players")

local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local CombatGuard = {}

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function CombatGuard.ApplyDamage(attacker, targetHumanoid, amount, options)
    if not attacker or not attacker:IsA("Player") or attacker.Parent ~= Players then
        return false, "invalid_attacker"
    end

    if typeof(targetHumanoid) ~= "Instance" or not targetHumanoid:IsA("Humanoid") then
        return false, "invalid_target"
    end

    if not finiteNumber(amount) or amount <= 0 or amount > Config.COMBAT_MAX_DAMAGE_PER_HIT then
        return false, "invalid_damage"
    end

    local attackerCharacter = attacker.Character
    local attackerRoot = attackerCharacter and attackerCharacter:FindFirstChild("HumanoidRootPart")
    local targetCharacter = targetHumanoid.Parent
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    local attackerHumanoid = attackerCharacter and attackerCharacter:FindFirstChildOfClass("Humanoid")

    if not attackerCharacter or not attackerCharacter:IsDescendantOf(workspace) or not attackerRoot or not attackerHumanoid or attackerHumanoid.Health <= 0 then
        return false, "attacker_not_alive"
    end

    if not targetCharacter or not targetCharacter:IsDescendantOf(workspace) or not targetRoot or targetHumanoid.Health <= 0 or targetCharacter == attackerCharacter then
        return false, "invalid_target_state"
    end

    local settings = type(options) == "table" and options or {}
    local maximumRange = finiteNumber(settings.MaxRange) and math.clamp(settings.MaxRange, 1, 5000) or 300
    local distance = (targetRoot.Position - attackerRoot.Position).Magnitude

    if distance > maximumRange then
        return false, "out_of_range"
    end

    if settings.RequireLineOfSight ~= false then
        local origin = attackerRoot.Position + Vector3.new(0, 1.5, 0)
        local destination = targetRoot.Position + Vector3.new(0, 1, 0)
        local direction = destination - origin
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {attackerCharacter}
        params.IgnoreWater = true

        local result = workspace:Raycast(origin, direction, params)
        if not result or not result.Instance:IsDescendantOf(targetCharacter) then
            return false, "blocked_line_of_sight"
        end
    end

    local targetPlayer = Players:GetPlayerFromCharacter(targetCharacter)
    if targetPlayer and settings.AllowFriendlyFire ~= true then
        if attacker.Team ~= nil and attacker.Team == targetPlayer.Team then
            return false, "friendly_fire"
        end
    end

    if type(settings.ValidateTarget) == "function" then
        local ok, accepted = pcall(settings.ValidateTarget, attacker, targetHumanoid, targetCharacter)
        if not ok or accepted ~= true then
            return false, "target_rejected"
        end
    end

    targetHumanoid:TakeDamage(amount)
    return true, amount
end

return CombatGuard

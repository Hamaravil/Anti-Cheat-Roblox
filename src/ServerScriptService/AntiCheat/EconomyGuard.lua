local Config = require(script.Parent:WaitForChild("AntiCheatConfig"))

local EconomyGuard = {}

local function finiteNumber(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function validBalance(valueObject, player)
    if typeof(valueObject) ~= "Instance" then
        return false
    end

    if not valueObject:IsA("IntValue") and not valueObject:IsA("NumberValue") then
        return false
    end

    if not player or not player:IsA("Player") or not valueObject:IsDescendantOf(player) then
        return false
    end

    return finiteNumber(valueObject.Value) and valueObject.Value >= 0
end

local function validAmount(amount)
    return finiteNumber(amount)
        and amount > 0
        and amount <= Config.ECONOMY_MAX_TRANSACTION
        and amount % 1 == 0
end

function EconomyGuard.Debit(player, balance, amount)
    if not validBalance(balance, player) or not validAmount(amount) then
        return false, "invalid_transaction"
    end

    if balance.Value < amount then
        return false, "insufficient_funds"
    end

    balance.Value -= amount
    return true, balance.Value
end

function EconomyGuard.Credit(player, balance, amount, maximumBalance)
    if not validBalance(balance, player) or not validAmount(amount) then
        return false, "invalid_transaction"
    end

    local cap = finiteNumber(maximumBalance) and math.max(0, maximumBalance) or math.huge
    if balance.Value + amount > cap then
        return false, "balance_limit"
    end

    balance.Value += amount
    return true, balance.Value
end

function EconomyGuard.Transfer(sender, senderBalance, receiver, receiverBalance, amount, maximumBalance)
    if sender == receiver then
        return false, "same_player"
    end

    if not validBalance(senderBalance, sender) or not validBalance(receiverBalance, receiver) or not validAmount(amount) then
        return false, "invalid_transaction"
    end

    if senderBalance.Value < amount then
        return false, "insufficient_funds"
    end

    local cap = finiteNumber(maximumBalance) and math.max(0, maximumBalance) or math.huge
    if receiverBalance.Value + amount > cap then
        return false, "balance_limit"
    end

    senderBalance.Value -= amount
    receiverBalance.Value += amount
    return true, senderBalance.Value, receiverBalance.Value
end

return EconomyGuard

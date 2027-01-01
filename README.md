# Roblox Anti-Cheat

Sistema inicial de deteccion del lado del servidor para experiencias Roblox. Esta carpeta contiene un proyecto Rojo independiente del Beam Showcase.

## Incluye

- Muestreo de movimiento en el servidor.
- Deteccion configurable de velocidad anomala y teletransportes grandes.
- Limiter de tipo token bucket para RemoteEvents.
- Perfiles de movimiento para sprint, dash, vehiculos y vuelo autorizado.
- Detecciones opcionales de noclip y tiempo prolongado en el aire.
- Puntuacion de sospecha con decay temporal.
- Registro en Output del servidor.
- Kick desactivado por defecto para reducir falsos positivos.
- Scripts Lua sin comentarios.

## Instalacion con Rojo

Desde esta carpeta ejecuta:

```bash
rojo build -o RobloxAntiCheat.rbxlx
```

Abre el archivo generado en Roblox Studio. El proyecto coloca los scripts en `ServerScriptService/AntiCheat` y arranca el servicio automaticamente.

## Instalacion manual

Crea `ServerScriptService/AntiCheat` y agrega:

- `AntiCheatConfig` como ModuleScript.
- `AntiCheatService` como ModuleScript.
- `AntiCheatBootstrap` como Script.

Copia cada archivo de `src/ServerScriptService/AntiCheat` en su instancia correspondiente.

## API para mecanicas legitimas

En un Script del servidor:

```lua
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)

AntiCheat.GrantMovementGrace(player, 2)

AntiCheat.SetMovementProfile(player, {
    MaxWalkSpeed = 26,
    MaxHorizontalSpeed = 55
})

AntiCheat.SetMovementProfile(player, {
    AllowFlight = true
})
```

Llama a `GrantMovementGrace` antes o inmediatamente despues de teletransportar a un jugador, aplicar un impulso fuerte, lanzar una animacion de dash o moverlo por una mecanica especial.

Cuando termine el efecto temporal, restablece el perfil normal:

```lua
AntiCheat.SetMovementProfile(player, {
    MaxWalkSpeed = 16,
    MaxHorizontalSpeed = 48,
    AllowFlight = false
})
```

## Proteccion de RemoteEvents

El servicio proporciona un limiter, pero cada RemoteEvent del juego debe validarse en su propio Script del servidor:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)
local BuyItem = ReplicatedStorage:WaitForChild("BuyItem")

BuyItem.OnServerEvent:Connect(function(player, itemId)
    if not AntiCheat.CheckRemote(player, "BuyItem", 6, 2) then
        return
    end

    if typeof(itemId) ~= "string" or #itemId > 40 then
        AntiCheat.Report(player, "InvalidItemId", 8)
        return
    end

    local item = game.ServerStorage.ShopItems:FindFirstChild(itemId)
    if not item then
        AntiCheat.Report(player, "UnknownItem", 8)
        return
    end

    local price = item:GetAttribute("Price")
    if typeof(price) ~= "number" or price < 0 then
        return
    end

    local stats = player:FindFirstChild("leaderstats")
    local coins = stats and stats:FindFirstChild("Coins")
    if not coins or coins.Value < price then
        return
    end

    coins.Value -= price
    item:Clone().Parent = player.Backpack
end)
```

No aceptes del cliente precios, saldos, permisos, daño, recompensas ni resultados de compras. Calcula y verifica esos valores en el servidor. El limiter no sustituye la validacion de argumentos ni las comprobaciones de propiedad.

## Configuracion

Edita `AntiCheatConfig.lua`:

- `SPEED_CHECK_ENABLED`: control de velocidad.
- `SPEED_MULTIPLIER` y `SPEED_ALLOWANCE`: tolerancia de movimiento.
- `TELEPORT_CHECK_ENABLED` y `MAX_POSITION_DELTA`: saltos de posicion grandes.
- `NOCLIP_CHECK_ENABLED`: raycast aproximado para atravesar paredes. Desactivado por defecto.
- `FLIGHT_CHECK_ENABLED`: tiempo prolongado en el aire. Desactivado por defecto.
- `KICK_ENABLED`: kick automatico. Desactivado por defecto.
- `KICK_SCORE`: umbral de puntuacion si activas el kick.

## Limites importantes

Ningun anti-cheat generico detecta todos los exploits. El control de velocidad y distancia puede marcar falsos positivos con vehiculos, plataformas moviles, impulsos, teletransportes, ragdolls o habilidades especiales. Registra estas mecanicas con los metodos de perfil y gracia.

Noclip y vuelo son heuristicas y estan desactivados por defecto. Prueba los umbrales en un servidor privado antes de activarlos. No uses sanciones permanentes basadas solamente en una puntuacion heuristica.

La seguridad de economia, inventario, combate y progresion depende de que el servidor sea la autoridad y valide cada accion remota.

# Roblox Anti-Cheat V2

Sistema de deteccion y validacion del lado del servidor para experiencias Roblox. La V2 amplía la V1 con auditoria de propiedades de movimiento, perfiles para mecanicas legitimas y un wrapper opcional para RemoteEvents y RemoteFunctions.

## Funciones

- Deteccion configurable de velocidad anomala y desplazamientos extremos.
- Auditoria y restauracion de WalkSpeed, JumpPower y JumpHeight.
- Perfiles de movimiento para sprint, dash, ragdoll, vehiculos y vuelo autorizado.
- Ventana de gracia para teletransportes e impulsos controlados por el servidor.
- Rate limit por jugador y por RemoteEvent.
- Validacion de payloads con funciones reutilizables.
- Puntuacion de sospecha con decay temporal.
- Registro en Output del servidor.
- Detecciones heuristicas opcionales de noclip y tiempo prolongado en el aire.
- Kick desactivado por defecto.
- Scripts Lua sin comentarios.

## Instalacion con Rojo

Desde esta carpeta ejecuta:

```bash
rojo build -o RobloxAntiCheatV2.rbxlx
```

Abre el archivo en Roblox Studio. El proyecto coloca los modulos y el Script de inicio dentro de `ServerScriptService/AntiCheat`.

## Instalacion manual

Crea `ServerScriptService/AntiCheat` y agrega:

- `AntiCheatConfig` como ModuleScript.
- `AntiCheatService` como ModuleScript.
- `RemoteGuard` como ModuleScript.
- `AntiCheatBootstrap` como Script.

Copia los archivos de `src/ServerScriptService/AntiCheat` en las instancias correspondientes.

## API de movimiento

Usa la API desde Scripts del servidor. No permitas que un LocalScript elija su propio perfil o llame directamente a estas funciones.

```lua
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)

AntiCheat.SetMovementProfile(player, {
    MaxWalkSpeed = 26,
    MaxHorizontalSpeed = 58
})

task.delay(8, function()
    if player.Parent then
        AntiCheat.ResetMovementProfile(player)
    end
end)
```

Para dash, impulso o teletransporte:

```lua
AntiCheat.GrantMovementGrace(player, 1.5)
character:PivotTo(destination)
```

Para un juego con ragdoll:

```lua
AntiCheat.SetMovementProfile(player, {
    AllowPhysicsMotion = true
})
```

Al terminar el ragdoll:

```lua
AntiCheat.SetMovementProfile(player, {
    AllowPhysicsMotion = false,
    MaxWalkSpeed = 16,
    MaxHorizontalSpeed = false
})
```

Para permitir vuelo en una habilidad autorizada:

```lua
AntiCheat.SetMovementProfile(player, {
    AllowFlight = true
})
```

Devuelve el perfil normal cuando termine la habilidad. Para cualquier mecánica que modifique velocidad o salto, actualiza el perfil desde el servidor antes de cambiar esas propiedades. El servicio aplica los limites de WalkSpeed y salto autorizados.

## Proteger RemoteEvents

RemoteGuard ofrece rate limiting y validacion opcional del payload. Ejemplo:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Guard = require(ServerScriptService.AntiCheat.RemoteGuard)
local BuyItem = ReplicatedStorage:WaitForChild("BuyItem")

Guard.BindEvent(
    BuyItem,
    "BuyItem",
    {Capacity = 5, RefillPerSecond = 1},
    function(player, itemId)
        return Guard.IsString(itemId, 1, 40), "invalid_item_id"
    end,
    function(player, itemId)
        local item = game.ServerStorage.ShopItems:FindFirstChild(itemId)
        if not item then
            return
        end

        local price = item:GetAttribute("Price")
        if not Guard.IsFiniteNumber(price, 0, 1000000) then
            return
        end

        local stats = player:FindFirstChild("leaderstats")
        local coins = stats and stats:FindFirstChild("Coins")
        if not coins or coins.Value < price then
            return
        end

        coins.Value -= price
        item:Clone().Parent = player:WaitForChild("Backpack")
    end
)
```

Para un RemoteFunction, utiliza `Guard.BindFunction`. El wrapper devuelve `true, resultado` cuando el handler termina correctamente y `false, motivo` cuando rechaza la llamada.

No aceptes del cliente precios, saldos, permisos, daño, recompensas, cooldowns o resultados de compras. Calcula y verifica esos valores en el servidor. El guard no reemplaza la validacion de reglas del juego.

## Configuracion

Edita `AntiCheatConfig.lua`:

- `SPEED_CHECK_ENABLED`: deteccion de movimiento horizontal anomalo.
- `SPEED_MULTIPLIER` y `SPEED_ALLOWANCE`: tolerancia de movimiento.
- `TELEPORT_CHECK_ENABLED` y `MAX_POSITION_DELTA`: desplazamientos grandes.
- `ENFORCE_MOVEMENT_PROPERTIES`: restaura WalkSpeed y salto por encima del perfil.
- `NOCLIP_CHECK_ENABLED`: raycast heuristico para atravesar paredes. Desactivado por defecto.
- `FLIGHT_CHECK_ENABLED`: tiempo prolongado en el aire. Desactivado por defecto.
- `KICK_ENABLED`: expulsion automatica. Desactivada por defecto.

## Compatibilidad y limites

Para sprint, dash, ragdoll, vehiculos, plataformas moviles e impulsos, registra el perfil o aplica una ventana de gracia desde el servidor. No cambies WalkSpeed o JumpPower sin actualizar primero el perfil autorizado.

El control de movimiento analiza posiciones replicadas y propiedades observables por el servidor. La propiedad de red del personaje y la fisica distribuida implican que ningun anti-cheat generico detecta todos los exploits.

Noclip y vuelo son heuristicas y permanecen desactivados por defecto. Pueden generar falsos positivos en mapas complejos, caidas largas, trampolines, teletransportes y mecanicas especiales. Prueba los umbrales en un servidor privado antes de activarlos.

Ninguna sancion heuristica debe considerarse prueba suficiente para un baneo permanente. La seguridad de economia, inventario, combate y progresion depende de que cada accion se valide en el servidor.

# Roblox Anti-Cheat V3

Anti-cheat del lado del servidor para Roblox. V3 refuerza el control de movimiento, registra evidencias acotadas por jugador, endurece la validacion de remotos y añade disparos hitscan validados por el servidor.

## Seguridad incluida

- Auditoria de WalkSpeed, JumpPower y JumpHeight con restauracion de valores autorizados.
- Deteccion configurable de speed hack, desplazamientos extremos y velocidad fisica anomala.
- Rate limit independiente por jugador y por RemoteEvent o RemoteFunction.
- Validacion de cantidad de argumentos, tipos, rangos numericos, vectores, CFrames e instancias.
- Buffer de evidencias limitado por jugador y puntuacion temporal.
- Perfiles autorizados para sprint, dash, ragdoll, vehiculos y vuelo.
- WeaponGuard para herramientas equipadas, municion del servidor, cadencia de disparo y raycast del servidor.
- Detecciones heuristicas opcionales de noclip y tiempo prolongado en el aire.
- Kick desactivado por defecto.
- Scripts Lua sin comentarios.

## Instalacion con Rojo

Desde la carpeta del proyecto ejecuta:

```bash
rojo build -o RobloxAntiCheatV3.rbxlx
```

Abre el archivo generado en Roblox Studio. El proyecto coloca los modulos y el Script de inicio dentro de `ServerScriptService/AntiCheat`.

## Instalacion manual

Crea `ServerScriptService/AntiCheat` y agrega:

- `AntiCheatConfig` como ModuleScript.
- `AntiCheatService` como ModuleScript.
- `RemoteGuard` como ModuleScript.
- `WeaponGuard` como ModuleScript.
- `AntiCheatBootstrap` como Script.

Copia los archivos Lua de `src/ServerScriptService/AntiCheat` a sus instancias correspondientes.

## API de movimiento

Usa esta API solo desde Scripts del servidor. Nunca permitas que un LocalScript elija su propio perfil o invoque directamente estas funciones.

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

Antes de dash o teletransporte controlado por el servidor:

```lua
AntiCheat.GrantMovementGrace(player, 1.5)
character:PivotTo(destination)
```

Para ragdoll:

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

Para modificar velocidades de manera legitima, actualiza el perfil desde el servidor antes de cambiar las propiedades del Humanoid.

## Proteccion de armas hitscan

Cada arma debe tener un RemoteEvent, una Tool equipada por el jugador, un atributo numerico de municion `Ammo` y un Attachment llamado `Muzzle` dentro del Handle. Si no existe Muzzle, WeaponGuard usa la posicion de Handle.

Ejemplo de Script del servidor:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local WeaponGuard = require(ServerScriptService.AntiCheat.WeaponGuard)
local FireRemote = ReplicatedStorage:WaitForChild("FireWeapon")

WeaponGuard.BindHitscan(
    FireRemote,
    {
        ToolName = "LaserGun",
        AmmoAttribute = "Ammo",
        MuzzleAttachment = "Muzzle",
        FireInterval = 0.18,
        Range = 450,
        Capacity = 8,
        RefillPerSecond = 12
    },
    function(player, result, tool)
        if not result then
            return
        end

        local model = result.Instance:FindFirstAncestorOfClass("Model")
        local targetHumanoid = model and model:FindFirstChildOfClass("Humanoid")

        if targetHumanoid and model ~= player.Character and targetHumanoid.Health > 0 then
            targetHumanoid:TakeDamage(20)
        end
    end
)
```

El cliente debe enviar solamente un Vector3 de direccion normalizado:

```lua
FireRemote:FireServer(direction.Unit)
```

El servidor obtiene la herramienta equipada, origen, municion y cadencia. El servidor calcula el raycast y determina la pieza alcanzada. El cliente nunca envia el objetivo, el daño, el origen, el precio ni el resultado del impacto.

El callback del ejemplo necesita las reglas propias del juego para equipos, escudos, zonas seguras, headshots y armas especiales. Nunca uses el ejemplo sin adaptar esas reglas.

## Proteger otros remotos

RemoteGuard limita y valida RemoteEvents y RemoteFunctions:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Guard = require(ServerScriptService.AntiCheat.RemoteGuard)
local BuyItem = ReplicatedStorage:WaitForChild("BuyItem")

Guard.BindEvent(
    BuyItem,
    "BuyItem",
    {Capacity = 5, RefillPerSecond = 1, MaxArguments = 1},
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

Para RemoteFunction, utiliza `Guard.BindFunction`. El wrapper devuelve `true, resultado` o `false, motivo`.

Validadores disponibles: `IsFiniteNumber`, `IsVector3`, `IsCFrame`, `IsString`, `IsInstanceOf`, `IsOwnedByPlayer` y `HasOnlyKeys`.

## Evidencias

```lua
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)

local score = AntiCheat.GetScore(player)
local evidence = AntiCheat.GetEvidence(player)
local snapshot = AntiCheat.GetSnapshot(player)
```

La evidencia se mantiene en memoria del servidor y el buffer tiene un limite por jugador. No es un sistema de baneos persistentes. Si necesitas moderacion persistente, almacena revisiones verificadas con un sistema de DataStore separado y controles de acceso del servidor.

## Configuracion

Edita `AntiCheatConfig.lua`:

- `SPEED_CHECK_ENABLED`: movimiento horizontal anomalo.
- `TELEPORT_CHECK_ENABLED`: desplazamientos grandes.
- `ENFORCE_MOVEMENT_PROPERTIES`: restaura propiedades no autorizadas.
- `VELOCITY_CHECK_ENABLED`: velocidad horizontal fisica muy elevada. Desactivada por defecto.
- `NOCLIP_CHECK_ENABLED`: raycast heuristico. Desactivada por defecto.
- `FLIGHT_CHECK_ENABLED`: tiempo prolongado en el aire. Desactivada por defecto.
- `KICK_ENABLED`: expulsion automatica. Desactivada por defecto.
- `KICK_SCORE`: umbral de puntuacion si activas el kick.

## Limites y despliegue seguro

Ningun anti-cheat generico detecta todos los exploits. Los personajes suelen usar fisica con propiedad de red del cliente, por lo que movimiento y velocidad observados por el servidor son señales, no prueba absoluta.

Noclip, vuelo y velocidad fisica pueden marcar falsos positivos con ragdoll, knockback, plataformas, vehiculos, trampolines, caidas y habilidades. Mantén las heuristicas opcionales desactivadas hasta calibrarlas en un servidor privado.

Prueba primero en un servidor de pruebas. Revisa Output, evidencia y telemetria antes de activar kicks. No uses una puntuacion heuristica como unica base para baneos permanentes.

La proteccion real de economia, inventario, combate y progresion requiere que el servidor calcule recompensas, valide propiedad, compruebe cooldowns y determine resultados.

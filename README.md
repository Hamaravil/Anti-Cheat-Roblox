# Roblox Anti-Cheat V4

V4 es un conjunto de defensas del lado del servidor para Roblox. Refuerza validacion de movimiento, payloads remotos, armas hitscan, daño, economia y registro de evidencias. No existe un anti-cheat universal ni puede confiarse en la deteccion cliente-servidor como prueba absoluta.

## Modulos

- `AntiCheatConfig`: limites y funciones opcionales.
- `AntiCheatService`: perfiles autorizados, control de movimiento, teletransportes del servidor y evidencias.
- `RemoteGuard`: rate limit, limites de payload, comprobacion de tipos y validacion de argumentos.
- `WeaponGuard`: arma equipada, origen del servidor, municion, cadencia y raycast del servidor.
- `CombatGuard`: verificacion de objetivo, rango, linea de vision, equipo y daño maximo.
- `EconomyGuard`: transacciones de moneda enteras, acotadas y ligadas a valores del jugador.
- `CanaryGuard`: RemoteEvent trampa opcional para detectar clientes que disparan remotos reservados.
- `AntiCheatBootstrap`: inicializacion y limpieza.

## Instalacion con Rojo

Desde esta carpeta ejecuta:

```bash
rojo build -o RobloxAntiCheatV4.rbxlx
```

Abre el archivo en Roblox Studio. Todos los modulos se colocan dentro de `ServerScriptService/AntiCheat`.

## Instalacion manual

Crea `ServerScriptService/AntiCheat` y crea los siguientes objetos:

- ModuleScript: `AntiCheatConfig`
- ModuleScript: `AntiCheatService`
- ModuleScript: `RemoteGuard`
- ModuleScript: `WeaponGuard`
- ModuleScript: `CombatGuard`
- ModuleScript: `EconomyGuard`
- ModuleScript: `CanaryGuard`
- Script: `AntiCheatBootstrap`

Copia el contenido de cada archivo de `src/ServerScriptService/AntiCheat`.

## Movimiento autorizado

Solo los Scripts del servidor deben cambiar perfiles:

```lua
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)

AntiCheat.SetMovementProfile(player, {
    MaxWalkSpeed = 24,
    MaxHorizontalSpeed = 48
})

task.delay(8, function()
    if player.Parent then
        AntiCheat.ResetMovementProfile(player)
    end
end)
```

Dash, impulso y teletransporte:

```lua
AntiCheat.GrantMovementGrace(player, 1.5)
character:PivotTo(destination)
```

O utiliza el helper que valida el destino y concede la ventana de gracia:

```lua
AntiCheat.TeleportPlayer(player, destinationCFrame, 2)
```

Ragdoll o movimiento por fisica:

```lua
AntiCheat.SetMovementProfile(player, {
    AllowPhysicsMotion = true
})
```

Restablece el perfil cuando termine. Actualiza el perfil desde el servidor antes de cambiar velocidad o salto.

## Blindaje de RemoteEvents

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Guard = require(game.ServerScriptService.AntiCheat.RemoteGuard)
local PurchaseRemote = ReplicatedStorage:WaitForChild("PurchaseItem")

Guard.BindEvent(
    PurchaseRemote,
    "PurchaseItem",
    {Capacity = 5, RefillPerSecond = 1, MaxArguments = 1},
    function(player, itemId)
        return Guard.IsString(itemId, 1, 40), "invalid_item"
    end,
    function(player, itemId)
        local item = game.ServerStorage.ShopItems:FindFirstChild(itemId)
        if not item then
            return
        end
        local stats = player:FindFirstChild("leaderstats")
        local coins = stats and stats:FindFirstChild("Coins")
        local price = item:GetAttribute("Price")
        if not coins or not Guard.IsFiniteNumber(price, 0, 100000) or coins.Value < price then
            return
        end
        coins.Value -= price
        item:Clone().Parent = player:WaitForChild("Backpack")
    end
)
```

RemoteGuard limita frecuencia, argumentos, profundidad y tamaño de tablas, longitud de cadenas e instancias. Los validadores siguen siendo obligatorios para reglas de negocio: tipo de objeto, propiedad, cooldown, dinero y permisos. Nunca confies en precios, daño, objetivos, recompensas ni permisos enviados por el cliente.

## Armas hitscan con autoridad del servidor

Configura Tool con atributo numerico `Ammo`, opcionalmente `MaxAmmo`, y Attachment `Muzzle` dentro del arma:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local WeaponGuard = require(game.ServerScriptService.AntiCheat.WeaponGuard)
local CombatGuard = require(game.ServerScriptService.AntiCheat.CombatGuard)
local FireRemote = ReplicatedStorage:WaitForChild("FireWeapon")

WeaponGuard.BindHitscan(
    FireRemote,
    {
        ToolName = "LaserGun",
        AmmoAttribute = "Ammo",
        MaxAmmoAttribute = "MaxAmmo",
        MuzzleAttachment = "Muzzle",
        FireInterval = 0.18,
        Range = 450
    },
    function(player, result, tool)
        if not result then
            return
        end
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        local humanoid = model and model:FindFirstChildOfClass("Humanoid")
        if humanoid and model ~= player.Character then
            CombatGuard.ApplyDamage(player, humanoid, 20, {
                MaxRange = 450,
                RequireLineOfSight = false,
                AllowFriendlyFire = false
            })
        end
    end
)
```

El cliente envia solo `direction.Unit`. El servidor obtiene arma, municion, origen, cadencia y resultado del raycast. El callback debe añadir reglas del juego: equipos, escudos, zonas seguras, headshots, daño y clases de NPC. Nunca uses un objetivo ni un daño enviado por el cliente.

Para recargar usa un Script del servidor y actualiza el atributo desde el servidor. `WeaponGuard.SetAmmo(tool, amount, maxAmmo)` valida valores enteros dentro de los limites.

## Validar daño

Para armas o habilidades que no usen hitscan, valida los objetivos antes de aplicar daño:

```lua
local CombatGuard = require(game.ServerScriptService.AntiCheat.CombatGuard)

local accepted, reason = CombatGuard.ApplyDamage(
    attacker,
    targetHumanoid,
    25,
    {
        MaxRange = 80,
        RequireLineOfSight = true,
        AllowFriendlyFire = false
    }
)
```

Este helper aplica comprobaciones generales. Adapta la politica de equipos, escudos, zonas y NPC a las reglas de tu experiencia.

## Economia segura

```lua
local EconomyGuard = require(game.ServerScriptService.AntiCheat.EconomyGuard)

local success, result = EconomyGuard.Debit(player, player.leaderstats.Coins, 100)
if success then
    print("Nuevo saldo", result)
end
```

Las funciones aceptan valores IntValue o NumberValue descendientes del jugador. Llámalas solo desde Scripts del servidor. No expongas una operación de crédito directa a un RemoteEvent que acepte la cantidad del cliente; calcula cantidad y permisos en el servidor.

## Evidencias y revision

```lua
local AntiCheat = require(game.ServerScriptService.AntiCheat.AntiCheatService)

local score = AntiCheat.GetScore(player)
local evidence = AntiCheat.GetEvidence(player)
local snapshot = AntiCheat.GetSnapshot(player)
```

La evidencia se guarda en memoria y tiene un limite por jugador. Para moderacion persistente utiliza un DataStore desde el servidor, con controles de acceso, retencion y revision humana. No uses solo la puntuacion heuristica para baneos permanentes.

## Remote canary opcional

`CANARY_ENABLED` esta desactivado por defecto. Si se activa, crea un RemoteEvent reservado en ReplicatedStorage. Ningun LocalScript legitimo debe invocarlo; cada llamada genera una evidencia de alta severidad. No es una proteccion principal y puede generar falsos positivos si un script de tu juego reutiliza el nombre reservado.

## Configuracion y despliegue

- `KICK_ENABLED = false` hasta terminar pruebas privadas.
- `NOCLIP_CHECK_ENABLED = false` y `FLIGHT_CHECK_ENABLED = false` hasta calibrar el mapa.
- `CANARY_ENABLED = false` hasta reservar el nombre remoto y comprobar que ningun LocalScript lo utiliza.
- `VELOCITY_CHECK_ENABLED = false` hasta calibrar knockback, ragdoll y fisicas.
- `CANARY_ENABLED = false` hasta reservar el nombre y comprobar todos los LocalScripts.
- Ajusta limites a las habilidades reales del juego.
- Prueba con dos clientes y distintos estados de red.
- Inspecciona logs y evidencias antes de sancionar.

## Limites

Los personajes Roblox pueden usar network ownership del cliente. El servidor observa señales replicadas, pero no puede demostrar con certeza absoluta si cada movimiento procede de un exploit o de fisicas legitimas. No se puede detectar todo aimbot de forma fiable desde un servidor generico. Las defensas mas fuertes son validar el resultado de cada accion en el servidor y no confiar en datos del cliente.

Este proyecto no ha sido ejecutado dentro de Roblox Studio en el momento de publicarse. Tratalo como una base avanzada que requiere pruebas, calibracion y adaptacion a las mecanicas de tu juego.

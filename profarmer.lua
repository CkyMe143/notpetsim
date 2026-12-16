if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")
local SoundService = game:GetService("SoundService")
local UIS = game:GetService("UserInputService")
local Terrain = Workspace:FindFirstChildOfClass("Terrain")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(1) until LocalPlayer and LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

----------------------------------------------------------------
-- CONFIG
----------------------------------------------------------------
getgenv().Config = {
    AreaName = "279 | Hollow Veil Castle",

    -- One-Time Startup Enchants (exact same format as Piñata script)
    clearEnchants = true,
    autoEquipEnchants = true,
    Enchants = {
        { name = "Treasure Hunter", count = 3 },
        { name = "Criticals", count = 2 },
    },

    -- Tuning
    DamageInterval = 0.02,  -- seconds between damage hits (several hits are sent per frame when FPS is low)
    MaxHitsPerFrame = 10,   -- safety cap on hits sent in a single frame
    InventoryInterval = 3,  -- seconds between save-data scans
    HideFps = 8,            -- FPS cap while the dark overlay is showing
    ShowFps = 30,           -- FPS cap while the game is shown
    RateWindowMin = 10,     -- minutes used for the rolling gems/min rate (UI)
    StripMap = true,        -- pass at start (and on a timer) that hides/strips map objects
    StripMemory = true,     -- also clear texture, mesh, sound and clothing references to free RAM (needs StripMap)
    StripEverySec = 300,    -- re-run the strip this often (seconds) to catch newly loaded objects
    HideGameUI = true,      -- disable the game's own GUI while the overlay is up
}

----------------------------------------------------------------
-- 1. LOW CPU / LOW GPU
----------------------------------------------------------------
local function setRendering(enabled)
    pcall(function() RunService:Set3dRenderingEnabled(enabled) end)
end

pcall(function()
    UserSettings():GetService("UserGameSettings").MasterVolume = 0
    StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
end)
pcall(function() SoundService.Volume = 0 end)
pcall(function() sethiddenproperty(Lighting, "Technology", 2) end)
pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)

Lighting.GlobalShadows = false
Lighting.FogEnd = 9e9
Lighting.Brightness = 0

for _, v in ipairs(Lighting:GetChildren()) do
    if v:IsA("PostEffect") then
        v.Enabled = false
    end
end

if Terrain then
    pcall(function() sethiddenproperty(Terrain, "Decoration", false) end)
    Terrain.WaterWaveSize = 0
    Terrain.WaterWaveSpeed = 0
    Terrain.WaterReflectance = 0
    Terrain.WaterTransparency = 1
end

local function hidePart(v)
    v.Material = Enum.Material.Plastic
    v.Transparency = 1
    v.Reflectance = 0
end
local function hideMeshPart(v)
    hidePart(v)
    v.TextureID = ""
    if Config.StripMemory then v.RenderFidelity = Enum.RenderFidelity.Performance end
end
local function hideDecal(v)
    v.Transparency = 1
    if Config.StripMemory then v.Texture = "" end
end
local function disable(v) v.Enabled = false end
local function clearEmitter(v)
    v.Enabled = false
    if Config.StripMemory then v.Texture = "" end
end
local function clearSpecialMesh(v)
    v.TextureId = ""
    if Config.StripMemory then v.MeshId = "" end
end
local function shrinkExplosion(v)
    v.BlastPressure = 1
    v.BlastRadius = 1
end
local function clearSurfaceAppearance(v)
    v.ColorMap = ""
    v.NormalMap = ""
    v.MetalnessMap = ""
    v.RoughnessMap = ""
end
local function clearSound(v)
    v:Stop()
    v.Volume = 0
    v.SoundId = ""
end
local function clearShirt(v) v.ShirtTemplate = "" end
local function clearPants(v) v.PantsTemplate = "" end
local function clearShirtGraphic(v) v.Graphic = "" end
local function clearSky(v)
    v.SkyboxBk = ""
    v.SkyboxDn = ""
    v.SkyboxFt = ""
    v.SkyboxLf = ""
    v.SkyboxRt = ""
    v.SkyboxUp = ""
end

local classHandlers = {}
local function resolveHandler(v)
    if v:IsA("MeshPart") then return hideMeshPart
    elseif v:IsA("BasePart") then return hidePart
    elseif v:IsA("Decal") or v:IsA("Texture") then return hideDecal
    elseif v:IsA("ParticleEmitter") or v:IsA("Trail") or v:IsA("Beam") then return clearEmitter
    elseif v:IsA("Fire") or v:IsA("Smoke") or v:IsA("Sparkles") or v:IsA("Light") then return disable
    elseif v:IsA("SpecialMesh") then return clearSpecialMesh
    elseif v:IsA("Explosion") then return shrinkExplosion
    elseif Config.StripMemory then
        if v:IsA("SurfaceAppearance") then return clearSurfaceAppearance
        elseif v:IsA("Sound") then return clearSound
        elseif v:IsA("Shirt") then return clearShirt
        elseif v:IsA("Pants") then return clearPants
        elseif v:IsA("ShirtGraphic") then return clearShirtGraphic
        elseif v:IsA("Sky") then return clearSky
        end
    end
    return false
end

local function optimizeObject(v)
    local className = v.ClassName
    local handler = classHandlers[className]
    if handler == nil then
        handler = resolveHandler(v)
        classHandlers[className] = handler
    end
    if handler then pcall(handler, v) end
end

local function stripWorkspace()
    local n = 0
    for _, root in ipairs({ Workspace, Lighting, SoundService }) do
        for _, v in ipairs(root:GetDescendants()) do
            optimizeObject(v)
            n += 1
            if n % 500 == 0 then task.wait() end
        end
    end
end

if Config.StripMap then
    task.spawn(stripWorkspace)
end
if Config.StripMemory then
    pcall(function() settings().Rendering.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01 end)
end

setRendering(false)
if setfpscap then setfpscap(Config.HideFps) end

----------------------------------------------------------------
-- 2. CORE MODULES, INFINITE PET SPEED & ONE-TIME ENCHANT SETUP
----------------------------------------------------------------
local function getGuiParent()
    local pg = LocalPlayer:WaitForChild("PlayerGui", 10)
    local ok, parent = pcall(function()
        if gethui then
            local h = gethui()
            if h then return h end
        end
        local probe = Instance.new("ScreenGui")
        probe.Parent = CoreGui
        probe:Destroy()
        return CoreGui
    end)
    if ok and parent then return parent end
    return pg
end

local CG = getGuiParent()
local Library = ReplicatedStorage:WaitForChild("Library", 15)
local Client = Library and Library:WaitForChild("Client", 15)
if not Client then
    warn("Failed to locate Client Library!")
    return
end

local function safeRequire(parent, name)
    local mod
    pcall(function()
        local inst = parent and parent:FindFirstChild(name)
        if inst then
            mod = require(inst)
        end
    end)
    return mod
end

local Network, Save
for _ = 1, 10 do
    Network = safeRequire(Client, "Network")
    Save = safeRequire(Client, "Save")
    if Network and Save then break end
    task.wait(1)
end
if not (Network and Save) then
    warn("Failed to load Network/Save modules!")
    return
end

local PlayerPet    = safeRequire(Client, "PlayerPet")
local UltimateCmds = safeRequire(Client, "UltimateCmds")
local FruitCmds    = safeRequire(Client, "FruitCmds")
local PotionCmds   = safeRequire(Client, "PotionCmds")

-- Always-On Infinite Pet Speed Hook
if type(PlayerPet) == "table" and type(PlayerPet.GetPetSpeed) == "function" and not PlayerPet._KaitunSpeedHooked then
    PlayerPet._KaitunSpeedHooked = true
    local origGetPetSpeed = PlayerPet.GetPetSpeed
    PlayerPet.GetPetSpeed = function(...)
        local base = origGetPetSpeed(...)
        return math.max(tonumber(base) or 0, 9999)
    end
end

-- One-time startup enchant clear then equip configured highest-tier enchants
task.spawn(function()
    local NetworkFolder = ReplicatedStorage:WaitForChild("Network", 10)
    if not NetworkFolder then return end

    local ok, data = pcall(Save.Get)
    local maxSlots = (ok and type(data) == "table" and tonumber(data.MaxEnchantsEquipped)) or 8

    if Config.clearEnchants then
        local ClearEvent = NetworkFolder:FindFirstChild("Enchants_ClearSlot")
        if ClearEvent then
            for i = 1, maxSlots do
                pcall(function()
                    ClearEvent:FireServer(i)
                end)
                task.wait(0.2)
            end
            task.wait(0.5)
        end
    end

    if Config.autoEquipEnchants and type(Config.Enchants) == "table" then
        local enchants = ok and type(data) == "table" and type(data.Inventory) == "table" and data.Inventory.Enchant
        if type(enchants) ~= "table" then return end

        local targets = {}
        local targetIndex = {}
        for _, entry in ipairs(Config.Enchants) do
            local rawName, count
            if type(entry) == "string" then
                rawName, count = entry, 1
            elseif type(entry) == "table" then
                rawName = entry.name or entry[1]
                count = tonumber(entry.count or entry.amount or entry[2]) or 1
            end
            if type(rawName) == "string" and rawName ~= "" and count > 0 then
                local key = rawName:lower()
                if not targetIndex[key] then
                    targetIndex[key] = #targets + 1
                    targets[#targets + 1] = { key = key, count = count, books = {} }
                else
                    targets[targetIndex[key]].count += count
                end
            end
        end

        for uid, item in pairs(enchants) do
            if type(item) == "table" and item.id then
                local idx = targetIndex[tostring(item.id):lower()]
                if idx then
                    table.insert(targets[idx].books, {
                        uid = uid,
                        tier = tonumber(item.tn) or 1,
                        amount = tonumber(item._am) or 1,
                    })
                end
            end
        end

        local EquipEvent = NetworkFolder:FindFirstChild("Enchants_Equip")
        if EquipEvent then
            for _, target in ipairs(targets) do
                table.sort(target.books, function(a, b) return a.tier > b.tier end)
                local equipped = 0
                for _, book in ipairs(target.books) do
                    local toEquip = math.min(target.count - equipped, book.amount)
                    for _ = 1, toEquip do
                        pcall(function()
                            EquipEvent:FireServer(book.uid)
                        end)
                        equipped += 1
                        task.wait(0.2)
                    end
                    if equipped >= target.count then break end
                end
            end
        end
    end
end)

local things = Workspace:WaitForChild("__THINGS", 10)
local Breakables = things and things:WaitForChild("Breakables", 10)

local function getHRP()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

----------------------------------------------------------------
-- 3. STATE / TRACKING
----------------------------------------------------------------
local lastInput = tick()
local diamondsGained = 0

local inventory = {
    diamonds = 0,
    flagUid = nil,
}

local hasBaseline = false
local lastDiamonds = 0
local cachedSaveData = nil

UIS.InputBegan:Connect(function(_, gp) if not gp then lastInput = tick() end end)

----------------------------------------------------------------
-- 4. ONE-PASS INVENTORY SCAN (DIAMONDS + FORTUNE FLAG)
----------------------------------------------------------------
local FLAG_CATEGORIES = { "Misc", "Consumables", "Flag" }

local function refreshInventory()
    local ok, data = pcall(Save.Get)
    if not ok or type(data) ~= "table" or type(data.Inventory) ~= "table" then return end
    cachedSaveData = data
    local inv = data.Inventory

    local flagUid
    for _, catName in ipairs(FLAG_CATEGORIES) do
        local cat = inv[catName]
        if type(cat) == "table" then
            for uid, item in pairs(cat) do
                if type(item) == "table" and item.id == "Fortune Flag" then
                    flagUid = uid
                    break
                end
            end
        end
        if flagUid then break end
    end

    local diamonds, fallback = 0, 0
    if type(inv.Currency) == "table" then
        for _, item in pairs(inv.Currency) do
            if type(item) == "table" then
                if item.id == "Diamonds" then
                    diamonds += tonumber(item._am) or 0
                elseif item.id == "Currency" then
                    fallback += tonumber(item._am) or 0
                end
            end
        end
    end
    if diamonds == 0 then diamonds = fallback end

    if hasBaseline and diamonds > lastDiamonds then
        diamondsGained += diamonds - lastDiamonds
    end
    hasBaseline = true
    lastDiamonds = diamonds

    inventory.diamonds = diamonds
    inventory.flagUid = flagUid
end

----------------------------------------------------------------
-- 5. SINGLE FARM ZONE (cached)
----------------------------------------------------------------
local areaPart, areaKind, cachedAreaName
local MAP_FOLDERS = { "Map", "Map2", "Map3" }

local function getCleanZoneName()
    return tostring(Config.AreaName or ""):gsub("^%d+%s*|%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function findArea()
    local target = tostring(Config.AreaName or "")
    if target == "" then return nil end
    local targetLower = target:lower()
    local cleanLower = getCleanZoneName():lower()

    for _, name in ipairs(MAP_FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        if folder then
            local exact = folder:FindFirstChild(target)
            if exact then return exact end
            for _, child in ipairs(folder:GetChildren()) do
                local cLower = child.Name:lower()
                if cLower == targetLower or (cleanLower ~= "" and cLower:find(cleanLower, 1, true)) then
                    return child
                end
            end
        end
    end

    local zonesFolder = things and things:FindFirstChild("Zones")
    if zonesFolder then
        local exact = zonesFolder:FindFirstChild(target) or zonesFolder:FindFirstChild(getCleanZoneName())
        if exact then return exact end
        for _, child in ipairs(zonesFolder:GetChildren()) do
            local cLower = child.Name:lower()
            if cLower == targetLower or (cleanLower ~= "" and cLower:find(cleanLower, 1, true)) then
                return child
            end
        end
    end

    return nil
end

local function getAreaPart()
    if cachedAreaName ~= Config.AreaName then
        cachedAreaName = Config.AreaName
        areaPart, areaKind = nil, nil
    end

    if areaPart and areaKind == "BREAK_ZONE" and areaPart:IsDescendantOf(Workspace) then
        return areaPart
    end
    areaPart, areaKind = nil, nil

    local area = findArea()
    if not area then return nil end

    local interact = area:FindFirstChild("INTERACT")
    local zones = interact and interact:FindFirstChild("BREAK_ZONES")
    local zone = zones and zones:FindFirstChild("BREAK_ZONE")
    if zone then
        areaPart, areaKind = zone, "BREAK_ZONE"
        return areaPart
    end

    local spawns = interact and interact:FindFirstChild("BREAKABLE_SPAWNS")
    local mainSpawn = spawns and (spawns:FindFirstChild("Main") or spawns:GetChildren()[1])
    if mainSpawn and mainSpawn:IsA("BasePart") then
        areaPart, areaKind = mainSpawn, "BREAK_ZONE"
        return areaPart
    end

    local persistent = area:FindFirstChild("PERSISTENT")
    local tp = persistent and persistent:FindFirstChild("Teleport")
    if tp then
        areaPart, areaKind = tp, "TELEPORT"
        return areaPart
    end
    return nil
end

----------------------------------------------------------------
-- 6. EVENT-DRIVEN AREA BREAKABLE TRACKING
----------------------------------------------------------------
local areaBreakables = {}

local function isBreakableInArea(v)
    local cleanZone = getCleanZoneName():lower()
    local pZone = tostring(v:GetAttribute("ParentZone") or v:GetAttribute("Zone") or ""):lower()
    if cleanZone ~= "" and pZone ~= "" then
        return pZone == cleanZone or pZone:find(cleanZone, 1, true) ~= nil
    end

    local ref = (areaPart and areaPart:IsDescendantOf(Workspace)) and areaPart.Position
    if not ref then
        local hrp = getHRP()
        ref = hrp and hrp.Position
    end
    if ref then
        local pos = v:IsA("Model") and v:GetPivot().Position or (v:IsA("BasePart") and v.Position)
        if pos and (pos - ref).Magnitude <= 125 then
            return true
        end
    end
    return false
end

local function trackBreakable(v)
    if not (v:IsA("Model") or v:IsA("BasePart")) then return end
    if isBreakableInArea(v) then
        areaBreakables[v] = true
    else
        local conn1, conn2
        local function check()
            if isBreakableInArea(v) then
                areaBreakables[v] = true
                if conn1 then conn1:Disconnect() end
                if conn2 then conn2:Disconnect() end
            end
        end
        conn1 = v:GetAttributeChangedSignal("ParentZone"):Connect(check)
        conn2 = v:GetAttributeChangedSignal("Zone"):Connect(check)
    end
end

local function rescanAreaBreakables()
    if not Breakables then return end
    for _, v in ipairs(Breakables:GetChildren()) do
        if isBreakableInArea(v) then
            areaBreakables[v] = true
        end
    end
end

if Breakables then
    rescanAreaBreakables()
    Breakables.ChildAdded:Connect(trackBreakable)
    Breakables.ChildRemoved:Connect(function(v) areaBreakables[v] = nil end)
end

----------------------------------------------------------------
-- 7. ROLLING GEMS OBTAINED PER MINUTE WINDOW
----------------------------------------------------------------
local samples = {}

local function recordSample()
    if not hasBaseline then return end
    local now = os.clock()
    samples[#samples + 1] = { t = now, gained = diamondsGained }
    local windowStart = now - Config.RateWindowMin * 60
    while samples[2] and samples[2].t <= windowStart do
        table.remove(samples, 1)
    end
end

local function windowDiamondRate()
    local first = samples[1]
    if not first then return 0 end
    local span = math.max(os.clock() - first.t, 1)
    return math.max(0, (diamondsGained - first.gained) / span * 60)
end

----------------------------------------------------------------
-- 8. SLOW-JOB SCHEDULER (ALWAYS-ON KAITUN ROUTINES)
----------------------------------------------------------------
local jobs = {}
local function every(interval, fn, firstDelay)
    jobs[#jobs + 1] = {
        interval = interval,
        fn = fn,
        nextRun = os.clock() + (firstDelay or 0),
        running = false,
    }
end

task.spawn(function()
    while true do
        local now = os.clock()
        for _, job in ipairs(jobs) do
            if not job.running and now >= job.nextRun then
                job.running = true
                job.nextRun = now + job.interval
                task.spawn(function()
                    pcall(job.fn)
                    job.running = false
                end)
            end
        end
        task.wait(0.25)
    end
end)

every(Config.InventoryInterval, refreshInventory)

if Config.StripMap then
    every(Config.StripEverySec, stripWorkspace, Config.StripEverySec)
end

every(15, recordSample)

-- Stay in Configured Area & Rescan Breakables on Arrival
every(1, function()
    local hrp = getHRP()
    if not hrp then return end
    local part = getAreaPart()
    if not part then
        local cleanZone = getCleanZoneName()
        if cleanZone ~= "" then
            pcall(Network.Invoke, "Teleports_RequestTeleport", cleanZone)
        end
        return
    end
    if (hrp.Position - part.Position).Magnitude > 20 then
        hrp.CFrame = part.CFrame
        task.wait(0.2)
        rescanAreaBreakables()
    elseif not next(areaBreakables) then
        rescanAreaBreakables()
    end
end)

-- Always-On Infinite Pet Speed
every(0.5, function()
    local petsFolder = things and things:FindFirstChild("Pets")
    if not petsFolder then return end

    local myId = tostring(LocalPlayer.UserId)
    local myName = LocalPlayer.Name

    for _, pet in ipairs(petsFolder:GetChildren()) do
        local owner = tostring(pet:GetAttribute("Owner") or pet:GetAttribute("UserId") or "")
        if owner == "" or owner == myId or owner == myName then
            for _, desc in ipairs(pet:GetDescendants()) do
                if desc:IsA("AlignPosition") then
                    desc.MaxVelocity = math.huge
                    desc.Responsiveness = 200
                elseif desc:IsA("Humanoid") then
                    desc.WalkSpeed = 9999
                end
            end
        end
    end
end)

-- Always-On Auto Use Ultimate
every(0.5, function()
    local ultId = nil
    if UltimateCmds and type(UltimateCmds.GetEquippedItem) == "function" then
        local ok, eq = pcall(UltimateCmds.GetEquippedItem)
        if ok and type(eq) == "table" and eq.id then
            ultId = eq.id
        end
    end
    if not ultId and cachedSaveData and type(cachedSaveData.EquippedUltimate) == "string" then
        ultId = cachedSaveData.EquippedUltimate
    end
    if not ultId or ultId == "" then return end

    local charged = false
    if UltimateCmds and type(UltimateCmds.IsCharged) == "function" then
        local ok, res = pcall(UltimateCmds.IsCharged, ultId)
        if ok and res then charged = true end
    end
    if not charged and cachedSaveData and (tonumber(cachedSaveData.UltimateCharge) or 0) >= 100 then
        charged = true
    end

    if charged then
        local ok = false
        if UltimateCmds and type(UltimateCmds.Activate) == "function" then
            ok = pcall(UltimateCmds.Activate, ultId)
        end
        if not ok then
            pcall(Network.Invoke, "Ultimates: Activate", ultId)
            pcall(Network.Fire, "Ultimates: Activate", ultId)
        end
    end
end, 1)

-- Always-On Auto Consume All Fruits (up to 20 max stacks each)
every(2, function()
    local fruits = cachedSaveData and cachedSaveData.Inventory and cachedSaveData.Inventory.Fruit
    if type(fruits) ~= "table" then return end

    local activeCounts = {}
    if FruitCmds and type(FruitCmds.GetActiveFruits) == "function" then
        local ok, act = pcall(FruitCmds.GetActiveFruits)
        if ok and type(act) == "table" then
            for fId, list in pairs(act) do
                activeCounts[tostring(fId)] = type(list) == "table" and #list or (tonumber(list) or 0)
            end
        end
    elseif cachedSaveData and type(cachedSaveData.Fruits) == "table" then
        for fId, list in pairs(cachedSaveData.Fruits) do
            activeCounts[tostring(fId)] = type(list) == "table" and #list or (tonumber(list) or 0)
        end
    end

    for fruitUID, itemData in pairs(fruits) do
        if type(itemData) == "table" and type(itemData.id) == "string" then
            local fId = itemData.id
            local cur = activeCounts[fId] or 0
            local needed = 20 - cur
            local avail = tonumber(itemData._am) or 1
            if needed > 0 and avail > 0 then
                local toEat = math.min(needed, avail)
                pcall(Network.Fire, "Fruits: Consume", fruitUID, toEat)
                activeCounts[fId] = cur + toEat
                task.wait(0.25)
            end
        end
    end
end, 2)

-- Always-On Auto Use Highest Tier Potions (for all potion types in inventory)
every(3, function()
    local potionInv = cachedSaveData and cachedSaveData.Inventory and cachedSaveData.Inventory.Potion
    if type(potionInv) ~= "table" then return end

    local activePotions = {}
    if PotionCmds and type(PotionCmds.GetActivePotions) == "function" then
        local ok, act = pcall(PotionCmds.GetActivePotions)
        if ok and type(act) == "table" then
            for pId, info in pairs(act) do
                if type(info) == "table" then
                    if (tonumber(info.Time) or tonumber(info.time) or 10) > 2 then
                        activePotions[tostring(pId):lower()] = true
                    end
                elseif info then
                    activePotions[tostring(pId):lower()] = true
                end
            end
        end
    elseif cachedSaveData and type(cachedSaveData.Potions) == "table" then
        for pId, info in pairs(cachedSaveData.Potions) do
            if info then activePotions[tostring(pId):lower()] = true end
        end
    end

    local bestByPotionId = {}
    for uid, item in pairs(potionInv) do
        if type(item) == "table" and type(item.id) == "string" then
            local amt = tonumber(item._am) or 1
            if amt > 0 then
                local normId = item.id:lower()
                local tier = tonumber(item.tn) or 1
                local curBest = bestByPotionId[normId]
                if not curBest or tier > curBest.tier then
                    bestByPotionId[normId] = { uid = uid, tier = tier }
                end
            end
        end
    end

    for normId, best in pairs(bestByPotionId) do
        if not activePotions[normId] then
            local ok = false
            if PotionCmds and type(PotionCmds.Consume) == "function" then
                ok = pcall(PotionCmds.Consume, best.uid, 1)
            end
            if not ok then
                pcall(Network.Fire, "Potions: Consume", best.uid, 1)
            end
            activePotions[normId] = true
            task.wait(0.25)
        end
    end
end, 3)

-- Always-On Auto Use Fortune Flag
local function isFlagInMyArea()
    local flags = things and things:FindFirstChild("Flags")
    local hrp = getHRP()
    if not flags or not hrp then return false end
    local pos = hrp.Position
    for _, flag in ipairs(flags:GetChildren()) do
        if flag:IsA("Model") then
            local flagPos = flag.PrimaryPart and flag.PrimaryPart.Position or flag:GetPivot().Position
            if (flagPos - pos).Magnitude < 150 then
                return true
            end
        end
    end
    return false
end

every(5, function()
    if inventory.flagUid and not isFlagInMyArea() then
        local ok = pcall(Network.Invoke, "FlexibleFlags_Consume", "Fortune Flag", inventory.flagUid, nil)
        if ok then task.wait(2) end
    end
end, 6)

-- Always-On Auto Claim Mail
every(5, function()
    pcall(Network.Invoke, "Mailbox: Claim All")
end, 4)

-- Redeem Free Gifts
every(30, function()
    for i = 1, 12 do
        pcall(Network.Invoke, "Redeem Free Gift", i)
        task.wait(0.2)
    end
end, 5)

-- Anti-AFK
every(120, function()
    VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
    task.wait(0.1)
    VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)

    local hrp = getHRP()
    if hrp then
        hrp.CFrame = hrp.CFrame * CFrame.new(0, 0, 0.05)
        task.wait(0.1)
        hrp.CFrame = hrp.CFrame * CFrame.new(0, 0, -0.05)
    end
    lastInput = tick()
end, 120)

----------------------------------------------------------------
-- 9. KAITUN AREA FARM CARD UI (GEMS/MIN ONLY)
----------------------------------------------------------------
if CG:FindFirstChild("AFK_Saver_UI") then CG.AFK_Saver_UI:Destroy() end
if CG:FindFirstChild("AFK_Toggle_Btn") then CG.AFK_Toggle_Btn:Destroy() end

local sf = Instance.new("ScreenGui")
sf.Name = "AFK_Saver_UI"
sf.ResetOnSpawn = false
sf.IgnoreGuiInset = true
sf.DisplayOrder = 100
sf.Parent = CG

local bg = Instance.new("Frame")
bg.Size = UDim2.new(1, 0, 1, 0)
bg.BackgroundColor3 = Color3.fromRGB(16, 19, 23)
bg.BorderSizePixel = 0
bg.Parent = sf

local container = Instance.new("Frame")
container.AnchorPoint = Vector2.new(0.5, 0.5)
container.Position = UDim2.new(0.5, 0, 0.48, 0)
container.Size = UDim2.new(0.92, 0, 0.86, 0)
container.BackgroundTransparency = 1
container.Parent = bg

local sizeConstraint = Instance.new("UISizeConstraint")
sizeConstraint.MaxSize = Vector2.new(540, 620)
sizeConstraint.Parent = container

local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.Padding = UDim.new(0, 8)
layout.Parent = container

local orderCounter = 0
local function nextOrder()
    orderCounter += 1
    return orderCounter
end

local titleLabel = Instance.new("TextLabel")
titleLabel.LayoutOrder = nextOrder()
titleLabel.Size = UDim2.new(1, 0, 0, 38)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Text = "Kaitun Area Farm"
titleLabel.TextColor3 = Color3.fromRGB(62, 224, 165)
titleLabel.TextScaled = true
titleLabel.Parent = container

local titleConstraint = Instance.new("UITextSizeConstraint")
titleConstraint.MaxTextSize = 24
titleConstraint.MinTextSize = 15
titleConstraint.Parent = titleLabel

local function createDivider()
    local spacerTop = Instance.new("Frame")
    spacerTop.LayoutOrder = nextOrder()
    spacerTop.Size = UDim2.new(1, 0, 0, 2)
    spacerTop.BackgroundTransparency = 1
    spacerTop.Parent = container

    local line = Instance.new("Frame")
    line.LayoutOrder = nextOrder()
    line.Size = UDim2.new(1, 0, 0, 2)
    line.BorderSizePixel = 0
    line.BackgroundColor3 = Color3.fromRGB(62, 224, 165)
    line.Parent = container

    local grad = Instance.new("UIGradient")
    grad.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0.0, 1.0),
        NumberSequenceKeypoint.new(0.18, 0.2),
        NumberSequenceKeypoint.new(0.5, 0.0),
        NumberSequenceKeypoint.new(0.82, 0.2),
        NumberSequenceKeypoint.new(1.0, 1.0),
    })
    grad.Parent = line

    local spacerBottom = Instance.new("Frame")
    spacerBottom.LayoutOrder = nextOrder()
    spacerBottom.Size = UDim2.new(1, 0, 0, 2)
    spacerBottom.BackgroundTransparency = 1
    spacerBottom.Parent = container
end

local function createStatRow(labelText)
    local row = Instance.new("Frame")
    row.LayoutOrder = nextOrder()
    row.Size = UDim2.new(1, 0, 0, 42)
    row.BackgroundColor3 = Color3.fromRGB(26, 31, 37)
    row.BorderSizePixel = 0
    row.Parent = container

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = row

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(38, 45, 54)
    stroke.Thickness = 1
    stroke.Parent = row

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.52, 0, 1, 0)
    lbl.Position = UDim2.new(0, 14, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamMedium
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(205, 212, 220)
    lbl.TextSize = 15
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local val = Instance.new("TextLabel")
    val.Size = UDim2.new(0.48, -14, 1, 0)
    val.Position = UDim2.new(0.52, 0, 0, 0)
    val.BackgroundTransparency = 1
    val.Font = Enum.Font.GothamBold
    val.Text = "0/min"
    val.TextColor3 = Color3.fromRGB(56, 232, 185)
    val.TextSize = 16
    val.TextTruncate = Enum.TextTruncate.AtEnd
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Parent = row

    return val
end

createDivider()
local valRateDiamonds = createStatRow("Gems Rate")

local miniGui = Instance.new("ScreenGui")
miniGui.Name = "AFK_Toggle_Btn"
miniGui.ResetOnSpawn = false
miniGui.IgnoreGuiInset = true
miniGui.DisplayOrder = 105
miniGui.Parent = CG

local toggleBtn = Instance.new("TextButton")
toggleBtn.AnchorPoint = Vector2.new(1, 1)
toggleBtn.Position = UDim2.new(1, -16, 1, -16)
toggleBtn.Size = UDim2.new(0, 112, 0, 38)
toggleBtn.BackgroundColor3 = Color3.fromRGB(26, 31, 37)
toggleBtn.TextColor3 = Color3.fromRGB(62, 224, 165)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 13
toggleBtn.Text = "Show Game"
toggleBtn.Parent = miniGui

local btnCorner = Instance.new("UICorner")
btnCorner.CornerRadius = UDim.new(0, 19)
btnCorner.Parent = toggleBtn

local btnStroke = Instance.new("UIStroke")
btnStroke.Color = Color3.fromRGB(62, 224, 165)
btnStroke.Thickness = 1.5
btnStroke.Parent = toggleBtn

local overlayShown = true
local hiddenGuis = {}

local function setGameUiVisible(visible)
    if not Config.HideGameUI then return end
    pcall(function()
        StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, visible)
        if visible then StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false) end
    end)
    if visible then
        for gui in pairs(hiddenGuis) do
            if gui.Parent then gui.Enabled = true end
        end
        table.clear(hiddenGuis)
    else
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return end
        for _, gui in ipairs(pg:GetChildren()) do
            if gui:IsA("ScreenGui") and gui.Enabled and gui ~= sf and gui ~= miniGui then
                hiddenGuis[gui] = true
                gui.Enabled = false
            end
        end
    end
end

LocalPlayer:WaitForChild("PlayerGui").ChildAdded:Connect(function(gui)
    if overlayShown and Config.HideGameUI and gui:IsA("ScreenGui") and gui ~= sf and gui ~= miniGui then
        task.defer(function()
            if overlayShown and gui.Parent and gui.Enabled then
                hiddenGuis[gui] = true
                gui.Enabled = false
            end
        end)
    end
end)

toggleBtn.MouseButton1Click:Connect(function()
    overlayShown = not overlayShown
    bg.Visible = overlayShown
    if overlayShown then
        toggleBtn.Text = "Show Game"
        toggleBtn.TextColor3 = Color3.fromRGB(62, 224, 165)
        setGameUiVisible(false)
        setRendering(false)
        if setfpscap then setfpscap(Config.HideFps) end
    else
        toggleBtn.Text = "Hide Game"
        toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        setGameUiVisible(true)
        setRendering(true)
        if setfpscap then setfpscap(Config.ShowFps) end
    end
end)

setGameUiVisible(false)

local function formatNumber(n)
    n = math.floor(n or 0)
    if n >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if n >= 1e5 then return string.format("%.2fK", n / 1e3) end
    local formatted = tostring(n)
    while true do
        local k
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return formatted
end

every(1, function()
    if not (bg.Visible and sf.Parent) then return end
    valRateDiamonds.Text = formatNumber(windowDiamondRate()) .. "/min"
end)

----------------------------------------------------------------
-- 10. LOOTBAGS / ORBS
----------------------------------------------------------------
local lootbags = things and things:FindFirstChild("Lootbags")
if lootbags then
    lootbags.ChildAdded:Connect(function(lootbag)
        task.wait()
        if lootbag then
            pcall(Network.Fire, "Lootbags_Claim", { lootbag.Name })
        end
    end)
end

pcall(function()
    Network.Fired("Orbs: Create"):Connect(function(infoTable)
        local orbs = table.create(#infoTable)
        for _, v in ipairs(infoTable) do orbs[#orbs + 1] = v.id end
        Network.Fire("Orbs: Collect", orbs)
    end)
end)

----------------------------------------------------------------
-- 11. AREA FARM LOOP: ALWAYS-ON AUTO-TAP BREAKABLES
----------------------------------------------------------------
local lastDamage = os.clock()
task.spawn(function()
    while true do
        task.wait()

        local hrp = getHRP()
        if hrp then
            local now = os.clock()
            local hits = math.floor((now - lastDamage) / Config.DamageInterval)
            if hits > Config.MaxHitsPerFrame then
                hits = Config.MaxHitsPerFrame
                lastDamage = now
            else
                lastDamage += hits * Config.DamageInterval
            end

            if hits > 0 then
                local refPos = (areaPart and areaPart:IsDescendantOf(Workspace)) and areaPart.Position or hrp.Position
                local closestUid = nil
                local closestDist = math.huge

                for v in pairs(areaBreakables) do
                    if v.Parent then
                        local pos = v:IsA("Model") and v:GetPivot().Position or v.Position
                        local dist = (pos - refPos).Magnitude
                        if dist <= 135 and dist < closestDist then
                            closestDist = dist
                            closestUid = v.Name
                        end
                    else
                        areaBreakables[v] = nil
                    end
                end

                if closestUid then
                    for _ = 1, hits do
                        pcall(Network.UnreliableFire, "Breakables_PlayerDealDamage", closestUid)
                    end
                end
            end
        end
    end
end)

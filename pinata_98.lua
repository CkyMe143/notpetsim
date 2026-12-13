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
local HttpService = game:GetService("HttpService")
local Terrain = Workspace:FindFirstChildOfClass("Terrain")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(1) until LocalPlayer and LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

----------------------------------------------------------------
-- CONFIG
----------------------------------------------------------------
getgenv().Config = {
    AreaName = "7 | Farm",
    GoogleSheetUrl = "https://script.google.com/macros/s/AKfycbx9RMKZr0y2aID96kUlPam9jRPLRduzMp9E97QV7QQ5aQmoZa8SnXcB8Pgx4jV0Q_2dcg/exec",

    TargetFlag = "Fortune Flag",

    mainUser = "Ps99_dias", -- everything is mailed here: Huges, Titanics and gift bags
    autoClaimMail = true,
    autoSendMail = true,
    largeGiftThreshold = 20000,
    giftBagThreshold = 200000,

    -- One-Time Startup Cleanup & Enchants
    autoDeletePets = true,
    KeepPet = "Cat",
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
    RateWindowMin = 10,     -- minutes used for the rolling rate (UI + Google Sheet)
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
-- 2. CORE MODULES & ONE-TIME STARTUP CLEANUP
----------------------------------------------------------------
local CG = CoreGui or LocalPlayer:WaitForChild("PlayerGui")
local Library = ReplicatedStorage:WaitForChild("Library", 15)
local Client = Library and Library:WaitForChild("Client", 15)
if not Client then
    warn("Failed to locate Client Library!")
    return
end

local Network, Save
for _ = 1, 10 do
    pcall(function()
        Network = require(Client:WaitForChild("Network", 5))
        Save = require(Client:WaitForChild("Save", 5))
    end)
    if Network and Save then break end
    task.wait(1)
end
if not (Network and Save) then
    warn("Failed to load Network/Save modules!")
    return
end

-- One-time startup enchant clear (slots 1-6) then equip configured highest-tier enchants
task.spawn(function()
    local NetworkFolder = ReplicatedStorage:WaitForChild("Network")

    if Config.clearEnchants then
        local ClearEvent = NetworkFolder:WaitForChild("Enchants_ClearSlot")
        for i = 1, 6 do
            pcall(function()
                ClearEvent:FireServer(i)
            end)
            task.wait(0.2)
        end
        task.wait(0.5)
    end

    if Config.autoEquipEnchants and type(Config.Enchants) == "table" then
        local ok, data = pcall(Save.Get)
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

        local EquipEvent = NetworkFolder:WaitForChild("Enchants_Equip")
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
end)

-- One-time startup pet deletion (deletes non-Cat pets once and stops)
if Config.autoDeletePets then
    task.spawn(function()
        local ok, data = pcall(Save.Get)
        local pets = ok and type(data) == "table" and type(data.Inventory) == "table" and data.Inventory.Pet
        if type(pets) ~= "table" then return end

        local toDelete = {}
        for uid, pet in pairs(pets) do
            if type(pet) == "table" and pet.id then
                local name = tostring(pet.id)
                if name ~= Config.KeepPet and not name:find("^Huge ") and not name:find("^Titanic ") then
                    toDelete[uid] = pet._am or 1
                end
            end
        end

        if next(toDelete) then
            local Event = ReplicatedStorage:WaitForChild("Network"):WaitForChild("DT_Dispose")
            pcall(function()
                Event:InvokeServer(toDelete)
            end)
        end
    end)
end

local things = Workspace:WaitForChild("__THINGS", 10)
local Breakables = things and things:WaitForChild("Breakables", 10)

local function getHRP()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

----------------------------------------------------------------
-- 3. STATE / TRACKING
----------------------------------------------------------------
local startTime = os.time()
local lastInput = tick()
local pinatasSpawned = 0
local giftBagsGained = 0
local largeGiftBagsGained = 0

local inventory = {
    pinataCount = 0,
    diamonds = 0,
    giftBagCount = 0,
    largeGiftBagCount = 0,
    pinataUid = nil,
    flagUid = nil,
    giftSends = {},
}

local hasBaseline = false
local lastGift, lastLarge = 0, 0
local mailed = { gift = 0, large = 0 }
local cachedSaveData = nil

UIS.InputBegan:Connect(function(_, gp) if not gp then lastInput = tick() end end)

----------------------------------------------------------------
-- 4. ONE-PASS INVENTORY SCAN
----------------------------------------------------------------
local FLAG_CATEGORIES = { "Misc", "Consumables", "Flag" }

local function refreshInventory()
    local ok, data = pcall(Save.Get)
    if not ok or type(data) ~= "table" or type(data.Inventory) ~= "table" then return end
    cachedSaveData = data
    local inv = data.Inventory

    local pinataUid, flagUid
    local pinatas, gift, large = 0, 0, 0
    local giftSends = {}

    for _, catName in ipairs(FLAG_CATEGORIES) do
        local cat = inv[catName]
        if type(cat) == "table" then
            for uid, item in pairs(cat) do
                if type(item) == "table" and item.id then
                    local id = item.id
                    if not flagUid and id == Config.TargetFlag then
                        flagUid = uid
                    end
                    if catName == "Misc" then
                        local amt = tonumber(item._am) or 1
                        local idLower = tostring(id):lower()
                        if idLower == "large gift bag" or idLower == "giant gift bag" then
                            large += amt
                            if amt >= Config.largeGiftThreshold then
                                giftSends[#giftSends + 1] = { uid = uid, amt = amt, name = id }
                            end
                        elseif idLower == "gift bag" then
                            gift += amt
                            if amt >= Config.giftBagThreshold then
                                giftSends[#giftSends + 1] = { uid = uid, amt = amt, name = id }
                            end
                        elseif idLower == "mini pinata" then
                            pinatas += amt
                            pinataUid = pinataUid or uid
                        end
                    end
                end
            end
        end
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

    if hasBaseline then
        if gift > lastGift then giftBagsGained += gift - lastGift end
        if large > lastLarge then largeGiftBagsGained += large - lastLarge end
    end
    hasBaseline = true
    lastGift, lastLarge = gift, large

    inventory.pinataCount = pinatas
    inventory.diamonds = diamonds
    inventory.giftBagCount = gift
    inventory.largeGiftBagCount = large
    inventory.pinataUid = pinataUid
    inventory.flagUid = flagUid
    inventory.giftSends = giftSends
end

local function findBigPets()
    local list = {}
    local pets = cachedSaveData and type(cachedSaveData.Inventory) == "table" and cachedSaveData.Inventory.Pet
    if type(pets) ~= "table" then return list end
    for uid, pet in pairs(pets) do
        if type(pet) == "table" and pet.id then
            local name = tostring(pet.id)
            if name:find("^Huge ") or name:find("^Titanic ") then
                list[#list + 1] = { uid = uid, name = name }
            end
        end
    end
    return list
end

----------------------------------------------------------------
-- 5. EVENT-DRIVEN PINATA TRACKING
----------------------------------------------------------------
local activePinatas = {}

local function trackBreakable(v)
    if not v:IsA("Model") then return end
    if v:GetAttribute("BreakableID") == "Pinata" then
        activePinatas[v] = true
    else
        local conn
        conn = v:GetAttributeChangedSignal("BreakableID"):Connect(function()
            if v:GetAttribute("BreakableID") == "Pinata" then
                activePinatas[v] = true
            end
            conn:Disconnect()
        end)
    end
end

if Breakables then
    for _, v in ipairs(Breakables:GetChildren()) do trackBreakable(v) end
    Breakables.ChildAdded:Connect(trackBreakable)
    Breakables.ChildRemoved:Connect(function(v) activePinatas[v] = nil end)
end

----------------------------------------------------------------
-- 6. FARM ZONE (cached)
----------------------------------------------------------------
local areaPart, areaKind
local MAP_FOLDERS = { "Map", "Map2", "Map3" }

local function findArea()
    for _, name in ipairs(MAP_FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        local area = folder and folder:FindFirstChild(Config.AreaName)
        if area then return area end
    end
    return nil
end

local function getAreaPart()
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

    local persistent = area:FindFirstChild("PERSISTENT")
    local tp = persistent and persistent:FindFirstChild("Teleport")
    if tp then
        areaPart, areaKind = tp,

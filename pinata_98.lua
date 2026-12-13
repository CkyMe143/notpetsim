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
    AreaName = "98 | Colorful Clouds",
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
        areaPart, areaKind = tp, "TELEPORT"
        return areaPart
    end
    return nil
end

----------------------------------------------------------------
-- 7. ROLLING WINDOW & GOOGLE SHEETS
----------------------------------------------------------------
local httpRequest = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request
local samples = {}

local function bagTotals()
    return inventory.giftBagCount + mailed.gift, inventory.largeGiftBagCount + mailed.large
end

local function recordSample()
    if not hasBaseline then return end
    local gift, large = bagTotals()
    local now = os.clock()
    samples[#samples + 1] = { t = now, gift = gift, large = large }
    local windowStart = now - Config.RateWindowMin * 60
    while samples[2] and samples[2].t <= windowStart do
        table.remove(samples, 1)
    end
end

local function windowRates()
    local first = samples[1]
    if not first then return 0, 0 end
    local span = math.max(os.clock() - first.t, 1)
    local gift, large = bagTotals()
    return (gift - first.gift) / span * 60,
           (large - first.large) / span * 60
end

local function sendToGoogleSheets()
    local url = Config.GoogleSheetUrl
    if not httpRequest or not url or url == "" or url:find("YOUR_") then return end
    local elapsed = math.max(os.time() - startTime, 1)
    local giftRate, largeRate = windowRates()
    local function round1(n) return math.floor(n * 10 + 0.5) / 10 end

    pcall(httpRequest, {
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = HttpService:JSONEncode({
            account = LocalPlayer.Name,
            pinatas = inventory.pinataCount,
            largeBags = inventory.largeGiftBagCount,
            giftBags = inventory.giftBagCount,
            diamonds = inventory.diamonds,
            largeRate = round1(largeRate),
            giftRate = round1(giftRate),
            uptime = math.floor(elapsed / 60),
        }),
    })
end

----------------------------------------------------------------
-- 8. SLOW-JOB SCHEDULER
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
        task.wait(0.5)
    end
end)

every(Config.InventoryInterval, refreshInventory)

if Config.StripMap then
    every(Config.StripEverySec, stripWorkspace, Config.StripEverySec)
end

every(15, recordSample)
every(180, sendToGoogleSheets, 8)

every(1, function()
    local hrp = getHRP()
    local part = getAreaPart()
    if hrp and part and (hrp.Position - part.Position).Magnitude > 20 then
        hrp.CFrame = part.CFrame
    end
end)

every(30, function()
    for i = 1, 12 do
        pcall(Network.Invoke, "Redeem Free Gift", i)
        task.wait(0.2)
    end
end, 5)

every(2, function()
    local fruits = cachedSaveData and cachedSaveData.Inventory and cachedSaveData.Inventory.Fruit
    if type(fruits) ~= "table" then return end
    for fruitUID, itemData in pairs(fruits) do
        if type(itemData) == "table" and (itemData.id == "Pineapple" or itemData.id == "Rainbow") then
            local amount = tonumber(itemData._am) or 1
            pcall(Network.Fire, "Fruits: Consume", fruitUID, amount)
            task.wait(0.5)
        end
    end
end, 3)

local function isFlagInMyArea()
    local flags = things and things:FindFirstChild("Flags")
    local hrp = getHRP()
    if not flags or not hrp then return false end
    local pos = hrp.Position
    for _, flag in ipairs(flags:GetChildren()) do
        if flag:IsA("Model") and flag.PrimaryPart and (flag.PrimaryPart.Position - pos).Magnitude < 150 then
            return true
        end
    end
    return false
end

every(5, function()
    if inventory.flagUid and not isFlagInMyArea() then
        local ok = pcall(Network.Invoke, "FlexibleFlags_Consume", Config.TargetFlag, inventory.flagUid, nil)
        if ok then task.wait(2) end
    end
end, 6)

every(5, function()
    if Config.autoClaimMail then
        pcall(Network.Invoke, "Mailbox: Claim All")
    end
end, 4)

every(10, function()
    if not Config.autoSendMail then return end

    for _, entry in ipairs(inventory.giftSends) do
        local ok, sent = pcall(Network.Invoke, "Mailbox: Send", Config.mainUser, "", "Misc", entry.uid, entry.amt)
        if ok and sent then
            if entry.name:lower():find("large") or entry.name:lower():find("giant") then
                mailed.large += entry.amt
            else
                mailed.gift += entry.amt
            end
        end
        task.wait(1)
    end

    for _, pet in ipairs(findBigPets()) do
        pcall(Network.Invoke, "Locking_SetLocked", pet.uid, false)
        task.wait(1.2)
        pcall(Network.Invoke, "Mailbox: Send", Config.mainUser, "Auto-Mailed Pet", "Pet", pet.uid, 1)
        task.wait(1)
    end
end, 12)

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
-- 9. LUCKY PIÑATA FARM CARD UI
----------------------------------------------------------------
if CG:FindFirstChild("AFK_Saver_UI") then CG.AFK_Saver_UI:Destroy() end
if CG:FindFirstChild("AFK_Toggle_Btn") then CG.AFK_Toggle_Btn:Destroy() end

local sf = Instance.new("ScreenGui")
sf.Name = "AFK_Saver_UI"
sf.ResetOnSpawn = false
sf.IgnoreGuiInset = true
sf.DisplayOrder = 100
sf.Parent = CG

-- Full-screen dark backdrop
local bg = Instance.new("Frame")
bg.Size = UDim2.new(1, 0, 1, 0)
bg.BackgroundColor3 = Color3.fromRGB(16, 19, 23)
bg.BorderSizePixel = 0
bg.Parent = sf

-- Centered responsive card container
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

-- Title: Lucky Piñata Farm
local titleLabel = Instance.new("TextLabel")
titleLabel.LayoutOrder = nextOrder()
titleLabel.Size = UDim2.new(1, 0, 0, 38)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Text = "Lucky Piñata Farm"
titleLabel.TextColor3 = Color3.fromRGB(62, 224, 165)
titleLabel.TextScaled = true
titleLabel.Parent = container

local titleConstraint = Instance.new("UITextSizeConstraint")
titleConstraint.MaxTextSize = 24
titleConstraint.MinTextSize = 15
titleConstraint.Parent = titleLabel

-- Glowing horizontal mint divider line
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

-- Rounded dark stat bar with left label & right cyan value
local function createStatRow(labelText)
    local row = Instance.new("Frame")
    row.LayoutOrder = nextOrder()
    row.Size = UDim2.new(1, 0, 0, 36)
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
    lbl.Size = UDim2.new(0.58, 0, 1, 0)
    lbl.Position = UDim2.new(0, 14, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamMedium
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(205, 212, 220)
    lbl.TextSize = 14
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local val = Instance.new("TextLabel")
    val.Size = UDim2.new(0.42, -14, 1, 0)
    val.Position = UDim2.new(0.58, 0, 0, 0)
    val.BackgroundTransparency = 1
    val.Font = Enum.Font.GothamBold
    val.Text = "0"
    val.TextColor3 = Color3.fromRGB(56, 232, 185)
    val.TextSize = 15
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Parent = row

    return val
end

-- 1st Group: Inventory counts
local valInvPinata = createStatRow("Piñatas (Inv)")
local valInvLarge = createStatRow("Large Gift Bags (Inv)")
local valInvGift = createStatRow("Gift Bags (Inv)")

createDivider()

-- 2nd Group: Per-minute obtained rates (last 10 minutes)
local valRateLarge = createStatRow("Large Gift Bag Rate")
local valRateGift = createStatRow("Gift Bag Rate")

createDivider()

-- 3rd Group: Total obtained in session
local valTotLarge = createStatRow("Total Large Gift Bags")
local valTotGift = createStatRow("Total Gift Bags")

createDivider()

-- 4th Group: Session time
local valTimeSession = createStatRow("Time Session")

-- Corner Toggle Button (always visible on top)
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

-- Update UI values every second while overlay is shown
every(1, function()
    if not (bg.Visible and sf.Parent) then return end

    local el = os.time() - startTime
    local h, m, s = math.floor(el / 3600), math.floor((el % 3600) / 60), el % 60
    local giftRate, largeRate = windowRates()

    -- 1st Group: Inventory
    valInvPinata.Text = formatNumber(inventory.pinataCount)
    valInvLarge.Text = formatNumber(inventory.largeGiftBagCount)
    valInvGift.Text = formatNumber(inventory.giftBagCount)

    -- 2nd Group: Obtained per minute (last 10 minutes)
    valRateLarge.Text = string.format("%.1f/min", largeRate)
    valRateGift.Text = string.format("%.1f/min", giftRate)

    -- 3rd Group: Total obtained in session
    valTotLarge.Text = formatNumber(largeGiftBagsGained)
    valTotGift.Text = formatNumber(giftBagsGained)

    -- 4th Group: Session time
    valTimeSession.Text = string.format("%02d:%02d:%02d", h, m, s)
end)

----------------------------------------------------------------
-- 10. BUFFERED LOOTBAGS / ORBS
----------------------------------------------------------------
local orbQueue = {}
local queuedOrbIds = {}
local lootbagQueue = {}

local NetworkFolder = ReplicatedStorage:WaitForChild("Network")
local OrbCollectEvent = NetworkFolder:WaitForChild("Orbs: Collect")
local LootbagClaimEvent = NetworkFolder:WaitForChild("Lootbags_Claim")

local lootbags = things and things:FindFirstChild("Lootbags")
if lootbags then
    for _, bag in ipairs(lootbags:GetChildren()) do
        lootbagQueue[#lootbagQueue + 1] = bag.Name
    end
    lootbags.ChildAdded:Connect(function(bag)
        lootbagQueue[#lootbagQueue + 1] = bag.Name
    end)
end

local function addOrbId(rawId)
    local id = tonumber(rawId)
    if id and not queuedOrbIds[id] then
        queuedOrbIds[id] = true
        orbQueue[#orbQueue + 1] = id
    end
end

local orbsFolder = things and things:FindFirstChild("Orbs")
if orbsFolder then
    for _, orb in ipairs(orbsFolder:GetChildren()) do
        addOrbId(orb.Name)
    end
    orbsFolder.ChildAdded:Connect(function(orb)
        addOrbId(orb.Name)
    end)
end

local orbsCreate = NetworkFolder:FindFirstChild("Orbs: Create")
if orbsCreate then
    pcall(function()
        orbsCreate.OnClientEvent:Connect(function(infoTable)
            if type(infoTable) ~= "table" then return end
            for _, v in ipairs(infoTable) do
                addOrbId(type(v) == "table" and v.id or v)
            end
        end)
    end)
end

every(0.3, function()
    if #orbQueue > 0 then
        local batch = orbQueue
        orbQueue = {}
        queuedOrbIds = {}
        pcall(function()
            OrbCollectEvent:FireServer(batch)
        end)
    end
    if #lootbagQueue > 0 then
        local batch = lootbagQueue
        lootbagQueue = {}
        pcall(function()
            LootbagClaimEvent:FireServer(batch)
        end)
    end
end)

----------------------------------------------------------------
-- 11. FARM LOOP: damage + spawn
----------------------------------------------------------------
local lastSpawn = 0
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

            local pos = hrp.Position
            local nearbyActive = false

            for v in pairs(activePinatas) do
                if v.Parent then
                    if (v:GetPivot().Position - pos).Magnitude <= 250 then
                        nearbyActive = true
                        local name = v.Name
                        for _ = 1, hits do
                            pcall(Network.UnreliableFire, "Breakables_PlayerDealDamage", name)
                        end
                    end
                else
                    activePinatas[v] = nil
                end
            end

            local uid = inventory.pinataUid
            if uid and not nearbyActive and os.clock() - lastSpawn > 0.5 then
                local success = false
                pcall(function()
                    success = Network.Invoke("MiniPinata_Consume", uid)
                end)
                if success then
                    pinatasSpawned += 1
                    lastSpawn = os.clock()
                end
            end
        end
    end
end)

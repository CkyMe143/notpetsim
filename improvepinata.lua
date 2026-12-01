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

    mainUser = "ps99_dias", -- Huges, Titanics & gems target
    autoClaimMail = true,
    autoSendMail = true,
    minGemsToSend = 1000000000, -- minimum 1 billion gems to mail
    autoOpenLargeBags = true,   -- open Large Gift Bags, 100 at a time

    -- Tuning
    DamageInterval = 0.02,  -- seconds between damage hits (several hits are sent per frame when FPS is low)
    MaxHitsPerFrame = 10,   -- safety cap on hits sent in a single frame
    InventoryInterval = 3,  -- seconds between save-data scans
    HideFps = 8,            -- FPS cap while the black overlay is showing
    ShowFps = 30,           -- FPS cap while the game is shown
    RateWindowMin = 10,     -- minutes used for the rolling rate sent to the sheet
    StripMap = true,        -- pass at start (and on a timer) that hides/strips map objects
    StripMemory = true,     -- also clear texture, mesh, sound and clothing references to free RAM (needs StripMap)
    StripEverySec = 300,    -- re-run the strip this often (seconds) to catch newly loaded objects
    HideGameUI = true,      -- disable the game's own GUI while the black overlay is up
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

-- Per-class handler lookup: IsA chain runs once per ClassName, then it's a table hit.
-- StripMemory clears texture / mesh / sound references but keeps the instances, so game
-- scripts that index them don't error, and the engine can release the assets from RAM.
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
local function clearEmitter(v) -- ParticleEmitter, Trail, Beam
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

-- Chunked pass over the world, lighting and sound service. Runs once at start and again
-- on a timer (section 8) instead of a DescendantAdded listener, which would run Lua for
-- every object that spawns in the farm zone.
local function stripWorkspace()
    local n = 0
    for _, root in ipairs({ Workspace, Lighting, SoundService }) do
        for _, v in ipairs(root:GetDescendants()) do
            optimizeObject(v)
            n += 1
            if n % 500 == 0 then task.wait() end -- don't freeze the client on big maps
        end
    end
end

if Config.StripMap then
    task.spawn(stripWorkspace)
end
if Config.StripMemory then
    pcall(function() settings().Rendering.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01 end)
end

setRendering(false) -- overlay is up by default, no point rendering the world
if setfpscap then setfpscap(Config.HideFps) end
print("[Optimization] Low Map + Low CPU loaded")

----------------------------------------------------------------
-- 2. CORE MODULES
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
    openableLarge = 0, -- Large Gift Bag count (id exactly "Large Gift Bag")
}

local hasBaseline = false
local lastGift, lastLarge = 0, 0
local mailed = { gift = 0, large = 0 } -- bags this script mailed away (added back into the rate)
local cachedSaveData = nil -- raw save table for the fruit loop

UIS.InputBegan:Connect(function(_, gp) if not gp then lastInput = tick() end end)

----------------------------------------------------------------
-- 4. ONE-PASS INVENTORY SCAN
----------------------------------------------------------------
local FLAG_CATEGORIES = { "Misc", "Consumables", "Flag" }

local function refreshInventory()
    local ok, data = pcall(Save.Get)
    if not ok or type(data) ~= "table" or type(data.Inventory) ~= "table" then return end
    local inv = data.Inventory

    local pinataUid, flagUid
    local pinatas, gift, large = 0, 0, 0
    local openable = 0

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
                        elseif idLower == "gift bag" then
                            gift += amt
                        elseif idLower == "mini pinata" then
                            pinatas += amt
                            pinataUid = pinataUid or uid
                        end
                        if id == "Large Gift Bag" then
                            openable += amt
                        end
                    end
                end
            end
        end
    end

    -- Diamonds live in Currency (fall back to id "Currency" only if no "Diamonds" entry exists)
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

    -- Gained = sum of increases, so mailing bags out doesn't freeze the counter.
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
    inventory.openableLarge = openable
end

-- Pets are the biggest table in the save, so scan them only when the mail job needs them
local function findBigPets()
    local list = {}
    local ok, data = pcall(Save.Get)
    local pets = ok and type(data) == "table" and type(data.Inventory) == "table" and data.Inventory.Pet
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

-- Gems live in Currency; only scanned when the mail job runs
local function findGems()
    local list = {}
    local ok, data = pcall(Save.Get)
    local cur = ok and type(data) == "table" and type(data.Inventory) == "table" and data.Inventory.Currency
    if type(cur) ~= "table" then return list end
    for uid, item in pairs(cur) do
        if type(item) == "table" and (item.id == "Diamonds" or item.id == "Currency") then
            local amount = tonumber(item._am) or 0
            if amount >= Config.minGemsToSend then
                list[#list + 1] = { uid = uid, amount = amount }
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
        -- attribute may be set after parenting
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

-- Look in every map folder for the area (the original only looked in the first one that exists)
local function findArea()
    for _, name in ipairs(MAP_FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        local area = folder and folder:FindFirstChild(Config.AreaName)
        if area then return area end
    end
    return nil
end

local function getAreaPart()
    -- Keep the break zone once found. While only the teleport pad is known, look again
    -- every call so the break zone is picked up as soon as it streams in.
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

-- Text for the overlay, so you can see what the script found without opening Dex
local function zoneStatus()
    if areaKind == "BREAK_ZONE" then return "break zone found" end
    if areaKind then return "teleport pad only" end
    local similar = {}
    for _, name in ipairs(MAP_FOLDERS) do
        local folder = Workspace:FindFirstChild(name)
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                if #similar < 3 and child.Name:find("98", 1, true) then
                    similar[#similar + 1] = child.Name
                end
            end
        end
    end
    if #similar > 0 then return "NOT FOUND, similar: " .. table.concat(similar, ", ") end
    return "NOT FOUND"
end

----------------------------------------------------------------
-- 7. GOOGLE SHEETS
----------------------------------------------------------------
local httpRequest = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request

-- Rolling NET rate over RateWindowMin minutes, from the bag counts in the inventory.
-- It goes negative when bags leave faster than they arrive (e.g. being opened).
-- Bags this script mails away are added back, so mailing doesn't count as a drop.
local samples = {}

local function bagTotals()
    return inventory.giftBagCount + mailed.gift, inventory.largeGiftBagCount + mailed.large
end

local function recordSample()
    if not hasBaseline then return end -- wait for the first inventory scan
    local gift, large = bagTotals()
    local now = os.clock()
    samples[#samples + 1] = { t = now, gift = gift, large = large }
    local windowStart = now - Config.RateWindowMin * 60
    -- drop old samples but keep the newest one at or before the window start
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

-- Item counts for the Inventory tab. Scanned only when the sheet upload runs (every 3 min).
-- Names are matched with spaces and symbols removed, so "Crystal Key (Lower Half)" and
-- "Crystal Key: Lower Half" both match.
local FRUIT_SET = { Rainbow = true, Apple = true, Banana = true, Orange = true, Pineapple = true, Watermelon = true }
local ITEM_FIELDS = {
    luckyblock = "LuckyBlock",
    tntcrate = "TntCrate",
    exotictreasureflag = "ExoticTreasureFlag",
    crystalkeylowerhalf = "CrystalKeyLower",
    crystalkeyupperhalf = "CrystalKeyUpper",
    spinnywheelticket = "SpinnyWheelTicket",
}

local function collectItems()
    local ok, data = pcall(Save.Get)
    local inv = ok and type(data) == "table" and data.Inventory
    if type(inv) ~= "table" then return nil end

    local out = {
        Rainbow = 0, Apple = 0, Banana = 0, Orange = 0, Pineapple = 0, Watermelon = 0,
        LuckyBlock = 0, TntCrate = 0, ExoticTreasureFlag = 0,
        CrystalKeyLower = 0, CrystalKeyUpper = 0, SpinnyWheelTicket = 0,
        BundleTotal = 0, BundleDetails = "",
    }
    local bundles = {}

    for catName, cat in pairs(inv) do
        if catName ~= "Pet" and type(cat) == "table" then -- pets are not tracked, skip the big table
            for _, item in pairs(cat) do
                if type(item) == "table" and item.id then
                    local amt = tonumber(item._am) or 1
                    if catName == "Fruit" and FRUIT_SET[item.id] then
                        out[item.id] += amt
                    else
                        local key = tostring(item.id):lower():gsub("[^%w]", "")
                        local field = ITEM_FIELDS[key]
                        if field then
                            out[field] += amt
                        elseif key:find("bundle", 1, true) then
                            out.BundleTotal += amt
                            local name = tostring(item.id)
                            bundles[name] = (bundles[name] or 0) + amt
                        end
                    end
                end
            end
        end
    end

    local names = {}
    for name in pairs(bundles) do names[#names + 1] = name end
    table.sort(names)
    local parts = {}
    for _, name in ipairs(names) do parts[#parts + 1] = name .. " x" .. bundles[name] end
    out.BundleDetails = table.concat(parts, ", ")
    return out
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
            items = collectItems(), -- for the Inventory tab
            largeRate = round1(largeRate), -- per minute, last RateWindowMin minutes
            giftRate = round1(giftRate),   -- per minute, last RateWindowMin minutes
            uptime = math.floor(elapsed / 60),       -- minutes since script start
        }),
    })
end

----------------------------------------------------------------
-- 8. SLOW-JOB SCHEDULER (one loop instead of ~12)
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

-- Inventory scan
every(Config.InventoryInterval, refreshInventory)

-- Re-run the strip now and then so newly streamed-in objects get cleaned too
if Config.StripMap then
    every(Config.StripEverySec, stripWorkspace, Config.StripEverySec)
end

-- Sheets sync
every(15, recordSample)
every(180, sendToGoogleSheets, 8)

-- Keep player in farm zone
every(1, function()
    local hrp = getHRP()
    local part = getAreaPart()
    if hrp and part and (hrp.Position - part.Position).Magnitude > 20 then
        hrp.CFrame = part.CFrame
    end
end)

-- Free gifts 1..12
every(30, function()
    local remote = ReplicatedStorage.Network["Redeem Free Gift"]
    for i = 1, 12 do
        remote:InvokeServer(i)
        task.wait(0.2)
    end
end, 5)

-- Raw save-data cache, refreshed every second (the fruit loop below reads this, same as your original)
every(1, function() cachedSaveData = Save.Get() end)

-- Rainbow fruit & pineapple (your original loop, unchanged)
task.spawn(function()
    while task.wait(2) do
        pcall(function()
            if cachedSaveData and cachedSaveData.Inventory and cachedSaveData.Inventory.Fruit then
                for fruitUID, itemData in pairs(cachedSaveData.Inventory.Fruit) do
                    if type(itemData) == "table" and itemData.id then
                        local fruitName = itemData.id
                        
                        if fruitName == "Pineapple" or fruitName == "Rainbow" then
                            local amount = tonumber(itemData._am) or 1
                            local Event = ReplicatedStorage:FindFirstChild("Network") and ReplicatedStorage.Network:FindFirstChild("Fruits: Consume")
                            if Event then
                                Event:FireServer(fruitUID, amount)
                            end
                            task.wait(1)
                        end
                    end
                end
            end
        end)
    end
end)

-- Auto place flag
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
        local net = ReplicatedStorage:FindFirstChild("Network")
        local event = net and net:FindFirstChild("FlexibleFlags_Consume")
        if event then
            event:InvokeServer(Config.TargetFlag, inventory.flagUid, nil)
            task.wait(2)
        end
    end
end, 6)

-- Auto claim mail
every(5, function()
    if Config.autoClaimMail then
        Network.Invoke("Mailbox: Claim All")
    end
end, 4)

-- Auto open Large Gift Bags (100 at a time), only while the inventory shows some
every(0.5, function()
    if Config.autoOpenLargeBags and inventory.openableLarge > 0 then
        ReplicatedStorage.Network.GiftBag_Open:InvokeServer("Large Gift Bag", 100)
    end
end, 6)

-- Auto send mail: Huges, Titanics and gems all go to mainUser
every(10, function()
    if not Config.autoSendMail then return end

    for _, pet in ipairs(findBigPets()) do
        pcall(function()
            ReplicatedStorage.Network.Locking_SetLocked:InvokeServer(pet.uid, false)
        end)
        task.wait(1.5)

        local success = false
        pcall(function()
            success = Network.Invoke("Mailbox: Send", Config.mainUser, "Auto-Mailed Pet", "Pet", pet.uid, 1)
        end)
        if success then
            print("[Mailbox] Unlocked and sent " .. pet.name .. " to " .. Config.mainUser)
        end
        task.wait(1)
    end

    for _, gem in ipairs(findGems()) do
        local net = ReplicatedStorage:FindFirstChild("Network")
        local remote = net and net:FindFirstChild("Mailbox: Send")
        if remote then
            pcall(function()
                remote:InvokeServer(Config.mainUser, "hi", "Currency", gem.uid, gem.amount)
            end)
            print("[Mailbox] Sent " .. tostring(gem.amount) .. " Gems to " .. Config.mainUser)
            task.wait(2)
        end
    end
end, 12)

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
-- 9. UI
----------------------------------------------------------------
if CG:FindFirstChild("AFK_Saver_UI") then CG.AFK_Saver_UI:Destroy() end
if CG:FindFirstChild("AFK_Toggle_Btn") then CG.AFK_Toggle_Btn:Destroy() end

local sf = Instance.new("ScreenGui", CG)
sf.Name = "AFK_Saver_UI"
sf.ResetOnSpawn = false

local bg = Instance.new("Frame", sf)
bg.Size = UDim2.new(1, 0, 1, 0)
bg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
bg.BorderSizePixel = 0

local txt = Instance.new("TextLabel", bg)
txt.Size = UDim2.new(1, 0, 0.75, 0)
txt.Position = UDim2.new(0, 0, 0.03, 0)
txt.BackgroundTransparency = 1
txt.TextColor3 = Color3.fromRGB(0, 255, 120)
txt.Font = Enum.Font.Code
txt.TextSize = 13
txt.Text = "Starting Session Tracker..."

local btn = Instance.new("TextButton", bg)
btn.Size = UDim2.new(0, 140, 0, 45)
btn.Position = UDim2.new(0.5, -70, 0.82, 0)
btn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
btn.TextColor3 = Color3.fromRGB(255, 255, 255)
btn.Font = Enum.Font.Code
btn.TextSize = 16
btn.Text = "Show Game"
Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

local miniGui = Instance.new("ScreenGui", CG)
miniGui.Name = "AFK_Toggle_Btn"
miniGui.ResetOnSpawn = false

local miniBtn = Instance.new("TextButton", miniGui)
miniBtn.Size = UDim2.new(0, 120, 0, 45)
miniBtn.Position = UDim2.new(0.5, -60, 0.05, 0)
miniBtn.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
miniBtn.TextColor3 = Color3.fromRGB(0, 255, 100)
miniBtn.Font = Enum.Font.Code
miniBtn.TextSize = 14
miniBtn.Text = "[ Hide Game ]"
miniBtn.Visible = false
Instance.new("UICorner", miniBtn).CornerRadius = UDim.new(0, 6)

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

-- GUIs the game adds while the overlay is up get disabled too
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

btn.MouseButton1Click:Connect(function()
    bg.Visible = false
    miniBtn.Visible = true
    overlayShown = false
    setGameUiVisible(true)
    setRendering(true)
    if setfpscap then setfpscap(Config.ShowFps) end
end)

miniBtn.MouseButton1Click:Connect(function()
    bg.Visible = true
    miniBtn.Visible = false
    overlayShown = true
    setGameUiVisible(false)
    setRendering(false)
    if setfpscap then setfpscap(Config.HideFps) end
end)

setGameUiVisible(false) -- overlay starts visible

local function abbreviate(n)
    local units = { {1e15, "Qa"}, {1e12, "T"}, {1e9, "B"}, {1e6, "M"}, {1e3, "K"} }
    for _, u in ipairs(units) do
        if n >= u[1] then return string.format("%.2f%s", n / u[1], u[2]) end
    end
    return string.format("%d", math.floor(n))
end

-- Stats text only updates while the overlay is visible
every(1, function()
    if not (bg.Visible and sf.Parent) then return end

    local el = os.time() - startTime
    local se = el > 0 and el or 1
    local h, m, s = math.floor(el / 3600), math.floor((el % 3600) / 60), el % 60

    txt.Text = string.format(
        "%s Farming\n" ..
        "Uptime: [%02d:%02d:%02d]  |  Idle Time: %ds\n" ..
        "Diamonds: %s\n" ..
        "Zone: %s\n\n" ..
        "Mini Piñatas:\n" ..
        "├ In Inv: %d\n" ..
        "├ Spawned: %d\n" ..
        "└ Rate: %.1f/min\n\n" ..
        "Gift Bags:\n" ..
        "├ In Inv: %d\n" ..
        "├ Gained: +%d\n" ..
        "└ Rate: %.1f/min\n\n" ..
        "Large Gift Bags:\n" ..
        "├ In Inv: %d\n" ..
        "├ Gained: +%d\n" ..
        "└ Rate: %.1f/min",
        LocalPlayer.Name,
        h, m, s, math.floor(tick() - lastInput),
        abbreviate(inventory.diamonds),
        zoneStatus(),
        inventory.pinataCount, pinatasSpawned, (pinatasSpawned / se) * 60,
        inventory.giftBagCount, giftBagsGained, (giftBagsGained / se) * 60,
        inventory.largeGiftBagCount, largeGiftBagsGained, (largeGiftBagsGained / se) * 60
    )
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
-- 11. FARM LOOP: damage + spawn (only fast loop in the script)
----------------------------------------------------------------
local lastSpawn = 0
local lastDamage = os.clock()
task.spawn(function()
    while true do
        task.wait() -- one frame; hits are batched below so a low FPS cap doesn't limit the hit rate

        local hrp = getHRP()
        if hrp then
            -- How many DamageInterval steps passed since the last frame = hits to send now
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

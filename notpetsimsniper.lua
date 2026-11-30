if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(1) until LocalPlayer and LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

----------------------------------------------------------------
-- CONFIG
----------------------------------------------------------------
getgenv().SniperConfig = {
    TargetItemId = "Mini Pinata",
    MaxPriceEach = 125000,    -- buy any Mini Pinata listed at <= 125k gems each
    WebhookUrl = "https://discord.com/api/webhooks/1506534806706716733/ot9WzgelVeAlkulrG3SqD6rOJWDqqX4-LEGocgNt1q-YDgCdcXECBOGpq86gNNZN9sVT",

    -- Balance Protection (Safeguard 1)
    AutoStopWhenBroke = true, -- stop server hopping when diamonds < MaxPriceEach

    -- Timing & Server Hopping (Safeguards 2 & 3)
    AutoServerHop = true,
    JoinLoadDelaySec = 6,     -- extra wait after loading screen so all booths replicate
    ScanTimeSec = 8,          -- seconds to scan booths after load delay before hopping
    HopRetrySec = 3,          -- retry delay if a teleport fails
    HopTimeoutSec = 15,       -- force retry if a teleport hangs silently for >15s
    PreferLowPop = false,     -- true = join smaller plazas, false = join active plazas (more booths)
    ServerCooldownSec = 180,  -- ignore a visited server for 3 minutes (180s)
}

local Config = getgenv().SniperConfig
local PLAZA_PLACE_ID = 15502339080 -- Normal Trading Plaza (Pro Plaza is 15588442388)

----------------------------------------------------------------
-- 1. CORE MODULES
----------------------------------------------------------------
local Library = ReplicatedStorage:WaitForChild("Library", 15)
local Client = Library and Library:WaitForChild("Client", 15)
if not Client then
    warn("[Sniper] Failed to locate Client Library!")
    return
end

local Network, Save, BoothCmds
for _ = 1, 10 do
    pcall(function()
        Network = require(Client:WaitForChild("Network", 5))
        Save = require(Client:WaitForChild("Save", 5))
        BoothCmds = require(Client:WaitForChild("BoothCmds", 5))
    end)
    if Network and Save and BoothCmds then break end
    task.wait(1)
end

if not (Network and Save and BoothCmds) then
    warn("[Sniper] Failed to load Network/Save/BoothCmds modules!")
    return
end

----------------------------------------------------------------
-- 2. INVENTORY & DISCORD WEBHOOK
----------------------------------------------------------------
local httpRequest = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request

local function formatNumber(n)
    local formatted = tostring(math.floor(n))
    while true do
        local k
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return formatted
end

local function getDiamondsAndPinatas()
    local ok, data = pcall(Save.Get)
    if not ok or type(data) ~= "table" or type(data.Inventory) ~= "table" then
        return nil, nil -- nil indicates save data hasn't finished loading yet
    end
    local inv = data.Inventory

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

    local pinatas = 0
    if type(inv.Misc) == "table" then
        for _, item in pairs(inv.Misc) do
            if type(item) == "table" and item.id == Config.TargetItemId then
                pinatas += tonumber(item._am) or 1
            end
        end
    end

    return diamonds, pinatas
end

local function postWebhookPayload(payload)
    local url = Config.WebhookUrl
    if not httpRequest or not url or url == "" or url:find("YOUR_") then return end
    task.spawn(function()
        pcall(httpRequest, {
            Url = url,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload),
        })
    end)
end

local function sendSnipeWebhook(qty, priceEach, totalCost, remainingGems, totalPinatas)
    postWebhookPayload({
        username = "PS99 Piñata Sniper",
        embeds = {{
            title = "🎉 Sniped Mini Piñatas!",
            color = 5763719, -- Green
            fields = {
                { name = "Account", value = LocalPlayer.Name, inline = true },
                { name = "Quantity Bought", value = formatNumber(qty) .. "x", inline = true },
                { name = "Price Each", value = formatNumber(priceEach) .. " 💎", inline = true },
                { name = "Total Spent", value = formatNumber(totalCost) .. " 💎", inline = true },
                { name = "Remaining Gems", value = formatNumber(remainingGems) .. " 💎", inline = true },
                { name = "Piñatas in Inv", value = formatNumber(totalPinatas), inline = true },
            },
            footer = { text = "Server ID: " .. game.JobId },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }}
    })
end

local function sendOutOfGemsWebhook(remainingGems, totalPinatas)
    postWebhookPayload({
        username = "PS99 Piñata Sniper",
        embeds = {{
            title = "🛑 Sniper Paused — Out of Diamonds",
            description = "Diamond balance dropped below **" .. formatNumber(Config.MaxPriceEach) .. " 💎**. Server hopping paused until balance increases.",
            color = 15548997, -- Red
            fields = {
                { name = "Account", value = LocalPlayer.Name, inline = true },
                { name = "Remaining Gems", value = formatNumber(remainingGems) .. " 💎", inline = true },
                { name = "Piñatas in Inv", value = formatNumber(totalPinatas), inline = true },
            },
            footer = { text = "Server ID: " .. game.JobId },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }}
    })
end

----------------------------------------------------------------
-- 3. BOOTH SCANNING & SNIPING ENGINE
----------------------------------------------------------------
local attemptedListings = {}
local isBuying = false
local lastActivity = os.clock()

local function getAllBoothStates()
    local ok, state = pcall(function()
        return BoothCmds.getState()
    end)
    if ok and type(state) == "table" then
        return state
    end
    return {}
end

local function tryPurchaseListing(ownerUserId, listingUid, listing)
    if attemptedListings[listingUid] then return false end
    local itemData = listing.Item and listing.Item._data
    if type(itemData) ~= "table" or itemData.id ~= Config.TargetItemId then
        return false
    end

    local priceEach = tonumber(listing.DiamondCost)
    if not priceEach or priceEach <= 0 or priceEach > Config.MaxPriceEach then
        return false
    end

    local availableQty = tonumber(itemData._am) or 1
    local currentGems = getDiamondsAndPinatas() or 0
    local maxAffordable = math.floor(currentGems / priceEach)
    if maxAffordable <= 0 then
        return false
    end

    local buyQty = math.min(availableQty, maxAffordable)
    attemptedListings[listingUid] = true
    lastActivity = os.clock()

    -- PS99 enforces a 3-second cooldown on newly listed booth items
    local listedAt = tonumber(listing.Timestamp) or 0
    if listedAt > 0 then
        local elapsedSinceList = Workspace:GetServerTimeNow() - listedAt
        if elapsedSinceList < 3.05 then
            print(string.format("[Sniper] Waiting %.1fs for booth lock...", 3.05 - elapsedSinceList))
            task.wait(3.05 - elapsedSinceList)
        end
    end

    print(string.format("[Sniper] Attempting to buy %dx %s @ %d each...", buyQty, Config.TargetItemId, priceEach))

    local ok, success, err = pcall(function()
        return Network.Invoke("Booths_Buy", ownerUserId, { [listingUid] = buyQty })
    end)

    if ok and success then
        local totalCost = buyQty * priceEach
        task.wait(0.35) -- brief pause so Save.Get reflects updated balance
        local remainingGems, totalPinatas = getDiamondsAndPinatas()
        remainingGems = remainingGems or math.max(0, currentGems - totalCost)
        totalPinatas = totalPinatas or 0
        print(string.format("[Sniper] SUCCESS! Bought %dx for %s gems.", buyQty, formatNumber(totalCost)))
        sendSnipeWebhook(buyQty, priceEach, totalCost, remainingGems, totalPinatas)
        return true
    else
        warn("[Sniper] Purchase failed / already sold: " .. tostring(err or "unknown"))
        return false
    end
end

local function scanAllBooths()
    if isBuying then return false end
    isBuying = true
    local foundAny = false

    local booths = getAllBoothStates()
    for ownerId, boothData in pairs(booths) do
        local numericOwner = tonumber(ownerId)
        if numericOwner and numericOwner ~= LocalPlayer.UserId and type(boothData) == "table" and type(boothData.Listings) == "table" then
            for listingUid, listing in pairs(boothData.Listings) do
                if type(listing) == "table" then
                    if tryPurchaseListing(numericOwner, listingUid, listing) then
                        foundAny = true
                        task.wait(0.25)
                    end
                end
            end
        end
    end

    isBuying = false
    return foundAny
end

-- Real-time listener for new listings while in the server
pcall(function()
    Network.Fired("Booths_Broadcast"):Connect(function()
        task.defer(scanAllBooths)
    end)
end)

----------------------------------------------------------------
-- 4. SERVER HOPPER (Persistent File + Triple-Layer Recovery)
----------------------------------------------------------------
local HISTORY_FILE = "ps99_visited_plazas.json"
local isTeleporting = false
local teleportStartedAt = 0

local function loadVisitedServers()
    local now = os.time()
    local valid = {}
    if readfile and isfile and isfile(HISTORY_FILE) then

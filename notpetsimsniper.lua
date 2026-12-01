if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(0.5) until LocalPlayer

----------------------------------------------------------------
-- CONFIG
----------------------------------------------------------------
getgenv().SniperConfig = {
    TargetItemId = "Mini Pinata",
    MaxPriceEach = 125000,
    WebhookUrl = "https://discord.com/api/webhooks/1506534806706716733/ot9WzgelVeAlkulrG3SqD6rOJWDqqX4-LEGocgNt1q-YDgCdcXECBOGpq86gNNZN9sVT",

    -- Balance Protection
    AutoStopWhenBroke = true,

    -- Timing & Server Hopping (Set AutoServerHop = true once alt test buys!)
    AutoServerHop = false,
    JoinLoadDelaySec = 6,
    ScanTimeSec = 8,
    HopRetrySec = 3,
    HopTimeoutSec = 15,
    PreferLowPop = false,
    ServerCooldownSec = 180,
}

local Config = getgenv().SniperConfig
local PLAZA_PLACE_ID = 15502339080

if game.PlaceId ~= PLAZA_PLACE_ID and game.PlaceId ~= 15588442388 then
    task.wait(3)
    pcall(function()
        local net = ReplicatedStorage:WaitForChild("Network", 10)
        local travel = net and net:FindFirstChild("Travel to Trading Plaza")
        if travel then travel:InvokeServer() end
    end)
    task.wait(4)
    pcall(function()
        TeleportService:Teleport(PLAZA_PLACE_ID, LocalPlayer)
    end)
    return
end

repeat task.wait(0.5) until LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

----------------------------------------------------------------
-- 1. DIRECT REMOTES (Delta-Safe: No ModuleScript require)
----------------------------------------------------------------
local NetworkFolder = ReplicatedStorage:WaitForChild("Network", 20)
local RequestPurchaseRemote = NetworkFolder and NetworkFolder:WaitForChild("Booths_RequestPurchase", 20)
if not RequestPurchaseRemote then return end

local BoothsBroadcastRemote = NetworkFolder:FindFirstChild("Booths_Broadcast")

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

-- Find PS99's live Save/Inventory table via getgc(true)
local cachedSaveTable = nil
local function findSaveTable()
    if cachedSaveTable and type(cachedSaveTable.Inventory) == "table" then
        return cachedSaveTable
    end
    if type(getgc) == "function" then
        for _, obj in ipairs(getgc(true)) do
            if type(obj) == "table" and type(rawget(obj, "Inventory")) == "table" then
                local inv = rawget(obj, "Inventory")
                if type(rawget(inv, "Currency")) == "table" or type(rawget(inv, "Misc")) == "table" then
                    cachedSaveTable = obj
                    return obj
                end
            end
        end
    end
    return nil
end

local function getDiamondsAndPinatas()
    local data = findSaveTable()
    if type(data) == "table" and type(data.Inventory) == "table" then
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

    local ls = LocalPlayer:FindFirstChild("leaderstats")
    local diaStat = ls and (ls:FindFirstChild("Diamonds") or ls:FindFirstChild("💎 Diamonds"))
    if diaStat then
        return tonumber(diaStat.Value) or 0, 0
    end

    return 999999999, 0
end

local function postWebhookPayload(payload)
    local url = Config.WebhookUrl
    if not url or url == "" or url:find("YOUR_") then return end
    task.spawn(function()
        local body = HttpService:JSONEncode(payload)
        local sent = false
        if httpRequest then
            local ok = pcall(httpRequest, {
                Url = url,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = body,
            })
            sent = ok
        end
        if not sent then
            pcall(function()
                game:HttpPost(url, body, Enum.HttpContentType.ApplicationJson)
            end)
        end
    end)
end

local function sendSnipeWebhook(qty, priceEach, totalCost, remainingGems, totalPinatas)
    postWebhookPayload({
        username = "PS99 Piñata Sniper",
        embeds = {{
            title = "🎉 Sniped Mini Piñatas!",
            color = 5763719,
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
            description = "Diamond balance dropped below **" .. formatNumber(Config.MaxPriceEach) .. " 💎**.",
            color = 15548997,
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
-- 3. GETGC(TRUE) BOOTH SCANNER + BROADCAST CACHE
----------------------------------------------------------------
local cachedBroadcastBooths = {}
local attemptedListings = {}
local isBuying = false
local lastActivity = os.clock()

local function extractItemInfo(listing)
    local itemObj = rawget(listing, "Item") or rawget(listing, "item") or rawget(listing, "Data") or rawget(listing, "data")
    if type(itemObj) ~= "table" then
        if type(rawget(listing, "id")) == "string" then
            return rawget(listing, "id"), tonumber(rawget(listing, "_am")) or 1
        end
        return nil, 1
    end

    local id, amount
    local dataTbl = rawget(itemObj, "_data")
    if type(dataTbl) == "table" then
        id = rawget(dataTbl, "id")
        amount = rawget(dataTbl, "_am")
    end
    if not id then
        id = rawget(itemObj, "id")
        amount = rawget(itemObj, "_am")
    end
    if not id and type(itemObj.GetId) == "function" then
        pcall(function() id = itemObj:GetId() end)
    end
    if not amount and type(itemObj.GetAmount) == "function" then
        pcall(function() amount = itemObj:GetAmount() end)
    end

    return id, tonumber(amount) or 1
end

local function extractPrice(listing)
    return tonumber(
        rawget(listing, "DiamondCost")
        or rawget(listing, "diamondCost")
        or rawget(listing, "Cost")
        or rawget(listing, "cost")
        or rawget(listing, "Price")
        or rawget(listing, "price")
    )
end

local function resolveOwnerUserId(ownerKey, boothData)
    if type(boothData) == "table" then
        local candidate = rawget(boothData, "Owner")
            or rawget(boothData, "owner")
            or rawget(boothData, "Player")
            or rawget(boothData, "player")
            or rawget(boothData, "UserId")
            or rawget(boothData, "userId")
        if typeof(candidate) == "Instance" and candidate:IsA("Player") then
            return candidate.UserId
        end
        local num = tonumber(candidate)
        if num and num > 0 then return num end
    end
    return tonumber(ownerKey) or ownerKey
end

local function tryPurchaseListing(ownerUserId, listingUid, listing)
    local uidStr = tostring(listingUid)
    if attemptedListings[uidStr] then return false end

    local itemId, availableQty = extractItemInfo(listing)
    if itemId ~= Config.TargetItemId then
        return false
    end

    local priceEach = extractPrice(listing)
    if not priceEach or priceEach <= 0 or priceEach > Config.MaxPriceEach then
        return false
    end

    local currentGems = getDiamondsAndPinatas() or 0
    local maxAffordable = math.floor(currentGems / priceEach)
    if maxAffordable <= 0 then
        return false
    end

    local buyQty = math.min(availableQty, maxAffordable)
    attemptedListings[uidStr] = true
    lastActivity = os.clock()

    local listedAt = tonumber(rawget(listing, "Timestamp") or rawget(listing, "timestamp")) or 0
    if listedAt > 0 then
        local elapsedSinceList = Workspace:GetServerTimeNow() - listedAt
        if elapsedSinceList < 3.05 then
            task.wait(3.05 - elapsedSinceList)
        end
    end

    local ok, success = pcall(function()
        return RequestPurchaseRemote:InvokeServer(tonumber(ownerUserId) or ownerUserId, { [uidStr] = buyQty })
    end)

    if ok and success then
        local totalCost = buyQty * priceEach
        task.wait(0.35)
        local remainingGems, totalPinatas = getDiamondsAndPinatas()
        remainingGems = remainingGems or math.max(0, currentGems - totalCost)
        totalPinatas = totalPinatas or 0
        sendSnipeWebhook(buyQty, priceEach, totalCost, remainingGems, totalPinatas)
        return true
    end

    return false
end

-- Pull all live booth tables from memory via getgc(true) + broadcast cache
local function collectAllBoothsFromGC()
    local foundBooths = {}

    for k, v in pairs(cachedBroadcastBooths) do
        foundBooths[k] = v
    end

    if type(getgc) == "function" then
        for _, obj in ipairs(getgc(true)) do
            if type(obj) == "table" then
                local listings = rawget(obj, "Listings") or rawget(obj, "listings")
                local owner = rawget(obj, "Owner") or rawget(obj, "owner") or rawget(obj, "Player") or rawget(obj, "UserId")
                if type(listings) == "table" and owner ~= nil then
                    local key = tostring(owner)
                    foundBooths[key] = obj
                end
            end
        end
    end

    return foundBooths
end

local function scanAllBooths()
    if isBuying then return false end
    isBuying = true
    local foundAny = false

    local booths = collectAllBoothsFromGC()
    for ownerKey, boothData in pairs(booths) do
        if type(boothData) == "table" then
            local listings = rawget(boothData, "Listings") or rawget(boothData, "listings")
            if type(listings) == "table" then
                local ownerUserId = resolveOwnerUserId(ownerKey, boothData)
                if ownerUserId ~= LocalPlayer.UserId then
                    for listingUid, listing in pairs(listings) do
                        if type(listing) == "table" then
                            if tryPurchaseListing(ownerUserId, listingUid, listing) then
                                foundAny = true
                                task.wait(0.25)
                            end
                        end
                    end
                end
            end
        end
    end

    isBuying = false
    return foundAny
end

if BoothsBroadcastRemote and BoothsBroadcastRemote:IsA("RemoteEvent") then
    BoothsBroadcastRemote.OnClientEvent:Connect(function(payload)
        if type(payload) == "table" then
            for k, v in pairs(payload) do
                if v == nil or v == false then
                    cachedBroadcastBooths[k] = nil
                elseif type(v) == "table" then
                    cachedBroadcastBooths[k] = v
                end
            end
        end
        task.defer(scanAllBooths)
    end)
end

----------------------------------------------------------------
-- 4. SERVER HOPPER
----------------------------------------------------------------
local HISTORY_FILE = "ps99_visited_plazas.json"
local isTeleporting = false
local teleportStartedAt = 0

local function loadVisitedServers()
    local now = os.time()
    local valid = {}
    if readfile and isfile and isfile(HISTORY_FILE) then
        local ok, raw = pcall(readfile, HISTORY_FILE)
        if ok and raw then
            local decOk, data = pcall(HttpService.JSONDecode, HttpService, raw)
            if decOk and type(data) == "table" then
                for jobId, timestamp in pairs(data) do
                    if type(timestamp) == "number" and (now - timestamp) < Config.ServerCooldownSec then
                        valid[jobId] = timestamp
                    end
                end
            end
        end
    end
    valid[game.JobId] = now
    return valid
end

local function saveVisitedServers(visited)
    if writefile then
        pcall(function()
            writefile(HISTORY_FILE, HttpService:JSONEncode(visited))
        end)
    end
end

local visitedServers = loadVisitedServers()
saveVisitedServers(visitedServers)

local function serverHop()
    if not Config.AutoServerHop or isTeleporting then return end
    isTeleporting = true
    teleportStartedAt = os.clock()

    visitedServers = loadVisitedServers()
    local sortOrder = Config.PreferLowPop and "Asc" or "Desc"
    local cursor = ""
    local candidates = {}

    for _ = 1, 5 do
        local apiUrl = string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&excludeFullGames=true&limit=50&cursor=%s",
            PLAZA_PLACE_ID,
            sortOrder,
            cursor
        )

        local ok, res = pcall(function()
            if httpRequest then
                return httpRequest({ Url = apiUrl, Method = "GET" })
            else
                return { Body = game:HttpGet(apiUrl) }
            end
        end)

        if ok and res and res.Body then
            local decodedOk, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
            if decodedOk and type(data) == "table" and type(data.data) == "table" then
                for _, srv in ipairs(data.data) do
                    if srv.id and not visitedServers[srv.id] and (srv.playing or 0) < (srv.maxPlayers or 50) - 2 then
                        candidates[#candidates + 1] = srv.id
                    end
                end
                if not data.nextPageCursor or data.nextPageCursor == "" then
                    break
                end
                cursor = data.nextPageCursor
            else
                break
            end
        else
            break
        end
        task.wait(0.25)
    end

    if #candidates > 0 then
        local chosenJobId = candidates[math.random(1, #candidates)]
        visitedServers[chosenJobId] = os.time()
        saveVisitedServers(visitedServers)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(PLAZA_PLACE_ID, chosenJobId, LocalPlayer)
        end)
    else
        saveVisitedServers({ [game.JobId] = os.time() })
        pcall(function()
            TeleportService:Teleport(PLAZA_PLACE_ID, LocalPlayer)
        end)
    end
end

TeleportService.TeleportInitFailed:Connect(function()
    isTeleporting = false
    task.wait(Config.HopRetrySec)
    serverHop()
end)

LocalPlayer.OnTeleport:Connect(function(teleportState)
    if teleportState == Enum.TeleportState.Failed then
        isTeleporting = false
        task.wait(Config.HopRetrySec)
        serverHop()
    end
end)

----------------------------------------------------------------
-- 5. MAIN LOOP
----------------------------------------------------------------
task.spawn(function()
    task.wait(Config.JoinLoadDelaySec)

    lastActivity = os.clock()
    local brokeAlertSent = false

    while true do
        local currentGems, currentPinatas = getDiamondsAndPinatas()
        currentGems = currentGems or 0
        currentPinatas = currentPinatas or 0

        if Config.AutoStopWhenBroke and currentGems < Config.MaxPriceEach then
            if not brokeAlertSent then
                sendOutOfGemsWebhook(currentGems, currentPinatas)
                brokeAlertSent = true
            end
            lastActivity = os.clock()
            task.wait(5)
        else
            if brokeAlertSent then
                brokeAlertSent = false
                lastActivity = os.clock()
            end

            local boughtSomething = scanAllBooths()

            if isTeleporting and (os.clock() - teleportStartedAt >= Config.HopTimeoutSec) then
                isTeleporting = false
                serverHop()
            elseif not boughtSomething and not isTeleporting and Config.AutoServerHop then
                if os.clock() - lastActivity >= Config.ScanTimeSec then
                    serverHop()
                end
            end
        end

        if os.clock() - lastActivity > 90 then
            VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
            task.wait(0.1)
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
        end

        task.wait(0.75)
    end
end)

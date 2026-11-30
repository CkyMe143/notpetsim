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
    MaxPriceEach = 125000,    -- buy any Mini Pinata listed at <= 125k gems each
    WebhookUrl = "https://discord.com/api/webhooks/1506534806706716733/ot9WzgelVeAlkulrG3SqD6rOJWDqqX4-LEGocgNt1q-YDgCdcXECBOGpq86gNNZN9sVT",

    -- Balance Protection
    AutoStopWhenBroke = true, -- stop server hopping when diamonds < MaxPriceEach

    -- Timing & Server Hopping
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

-- If executed in World 1 / 2 / 3 instead of Trading Plaza, travel there immediately
if game.PlaceId ~= PLAZA_PLACE_ID and game.PlaceId ~= 15588442388 then
    print("[Sniper] In normal world — traveling to Trading Plaza...")
    task.wait(3)
    pcall(function()
        local net = ReplicatedStorage:WaitForChild("Network", 10)
        local travel = net and net:FindFirstChild("Travel to Trading Plaza")
        if travel then
            travel:InvokeServer()
        end
    end)
    task.wait(4)
    pcall(function()
        TeleportService:Teleport(PLAZA_PLACE_ID, LocalPlayer)
    end)
    return
end

repeat task.wait(1) until LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")

----------------------------------------------------------------
-- 1. CORE MODULES
----------------------------------------------------------------
local Library = ReplicatedStorage:WaitForChild("Library", 20)
local Client = Library and Library:WaitForChild("Client", 20)
if not Client then
    warn("[Sniper] Failed to locate Client Library!")
    return
end

local Network, Save, BoothCmds
for _ = 1, 15 do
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
        return nil, nil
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
            description = "Diamond balance dropped below **" .. formatNumber(Config.MaxPriceEach) .. " 💎**. Server hopping paused until balance increases.",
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

local debugAlertSent = false
local function sendDebugWebhook(msg)
    if debugAlertSent then return end
    debugAlertSent = true
    postWebhookPayload({
        username = "PS99 Piñata Sniper",
        embeds = {{
            title = "⚠️ Sniper Diagnostic Note",
            description = msg,
            color = 16776960,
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

local function extractItemInfo(listing)
    local itemObj = listing.Item
    if type(itemObj) ~= "table" then return nil, 1 end

    local id, amount
    if type(itemObj._data) == "table" then
        id = itemObj._data.id
        amount = itemObj._data._am
    end
    if not id and itemObj.id then
        id = itemObj.id
        amount = itemObj._am
    end
    if not id and type(itemObj.GetId) == "function" then
        pcall(function() id = itemObj:GetId() end)
    end
    if not amount and type(itemObj.GetAmount) == "function" then
        pcall(function() amount = itemObj:GetAmount() end)
    end

    return id, tonumber(amount) or 1
end

local function tryPurchaseListing(ownerUserId, listingUid, listing)
    if attemptedListings[listingUid] then return false end

    local itemId, availableQty = extractItemInfo(listing)
    if itemId ~= Config.TargetItemId then
        return false
    end

    local priceEach = tonumber(listing.DiamondCost)
    if not priceEach or priceEach <= 0 or priceEach > Config.MaxPriceEach then
        return false
    end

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
            task.wait(3.05 - elapsedSinceList)
        end
    end

    -- Try primary Booths_Buy format: (ownerUserId, { [listingUid] = buyQty })
    local ok, success, err = pcall(function()
        return Network.Invoke("Booths_Buy", ownerUserId, { [listingUid] = buyQty })
    end)

    -- Fallback format if PS99 expects (ownerUserId, listingUid, buyQty)
    if not (ok and success) then
        local ok2, success2, err2 = pcall(function()
            return Network.Invoke("Booths_Buy", ownerUserId, listingUid, buyQty)
        end)
        if ok2 and success2 then
            ok, success, err = ok2, success2, err2
        else
            err = tostring(err) .. " | fallback: " .. tostring(err2)
        end
    end

    if ok and success then
        local totalCost = buyQty * priceEach
        task.wait(0.35)
        local remainingGems, totalPinatas = getDiamondsAndPinatas()
        remainingGems = remainingGems or math.max(0, currentGems - totalCost)
        totalPinatas = totalPinatas or 0
        print(string.format("[Sniper] SUCCESS! Bought %dx for %s gems.", buyQty, formatNumber(totalCost)))
        sendSnipeWebhook(buyQty, priceEach, totalCost, remainingGems, totalPinatas)
        return true
    else
        local failMsg = string.format(
            "Saw `%dx %s` @ `%s` gems (Owner: `%s`, UID: `%s`) but `Booths_Buy` failed: `%s`",
            buyQty, tostring(itemId), formatNumber(priceEach), tostring(ownerUserId), tostring(listingUid), tostring(err)
        )
        warn("[Sniper] " .. failMsg)
        sendDebugWebhook(failMsg)
        return false
    end
end

local function scanAllBooths()
    if isBuying then return false end
    isBuying = true
    local foundAny = false

    local booths = getAllBoothStates()
    for ownerKey, boothData in pairs(booths) do
        if type(boothData) == "table" and type(boothData.Listings) == "table" then
            -- Resolve actual player UserId (boothData.Owner if present, otherwise numeric key)
            local ownerUserId = tonumber(boothData.Owner) or tonumber(ownerKey) or ownerKey
            if ownerUserId ~= LocalPlayer.UserId then
                for listingUid, listing in pairs(boothData.Listings) do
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

    isBuying = false
    return foundAny
end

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
    print("[Sniper] Searching for an unvisited Trading Plaza server...")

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

        print(string.format("[Sniper] Hopping to %s (%d unvisited servers found)", chosenJobId, #candidates))
        pcall(function()
            TeleportService:TeleportToPlaceInstance(PLAZA_PLACE_ID, chosenJobId, LocalPlayer)
        end)
    else
        print("[Sniper] All listed servers visited recently — resetting history and hopping...")
        saveVisitedServers({ [game.JobId] = os.time() })
        pcall(function()
            TeleportService:Teleport(PLAZA_PLACE_ID, LocalPlayer)
        end)
    end
end

TeleportService.TeleportInitFailed:Connect(function(_, teleportResult, errorMessage)
    warn(string.format("[Sniper] TeleportInitFailed (%s: %s) — retrying...", tostring(teleportResult), tostring(errorMessage)))
    isTeleporting = false
    task.wait(Config.HopRetrySec)
    serverHop()
end)

LocalPlayer.OnTeleport:Connect(function(teleportState)
    if teleportState == Enum.TeleportState.Failed then
        warn("[Sniper] OnTeleport Failed mid-transfer — retrying...")
        isTeleporting = false
        task.wait(Config.HopRetrySec)
        serverHop()
    end
end)

----------------------------------------------------------------
-- 5. MAIN LOOP
----------------------------------------------------------------
task.spawn(function()
    print("[Sniper] Waiting for save data & plaza booths to load...")
    local diamonds, pinatas = nil, nil
    for _ = 1, 25 do
        diamonds, pinatas = getDiamondsAndPinatas()
        if diamonds ~= nil then break end
        task.wait(0.5)
    end

    for _ = 1, 16 do
        if next(getAllBoothStates()) ~= nil then break end
        task.wait(0.5)
    end
    task.wait(Config.JoinLoadDelaySec)

    local boothCount = 0
    for _ in pairs(getAllBoothStates()) do boothCount += 1 end

    print(string.format(
        "[Sniper] Ready! Booths loaded: %d | Gems: %s | Piñatas: %s | Scanning for <= %s",
        boothCount,
        formatNumber(diamonds or 0),
        formatNumber(pinatas or 0),
        formatNumber(Config.MaxPriceEach)
    ))

    lastActivity = os.clock()
    local brokeAlertSent = false

    while true do
        local currentGems, currentPinatas = getDiamondsAndPinatas()
        currentGems = currentGems or 0
        currentPinatas = currentPinatas or 0

        if Config.AutoStopWhenBroke and currentGems < Config.MaxPriceEach then
            if not brokeAlertSent then
                warn(string.format("[Sniper] Out of Diamonds (%s < %s). Pausing server hops.", formatNumber(currentGems), formatNumber(Config.MaxPriceEach)))
                sendOutOfGemsWebhook(currentGems, currentPinatas)
                brokeAlertSent = true
            end
            lastActivity = os.clock()
            task.wait(5)
        else
            if brokeAlertSent then
                print("[Sniper] Diamonds replenished! Resuming sniper...")
                brokeAlertSent = false
                lastActivity = os.clock()
            end

            local boughtSomething = scanAllBooths()

            if isTeleporting and (os.clock() - teleportStartedAt >= Config.HopTimeoutSec) then
                warn("[Sniper] Teleport timed out / hung silently — forcing retry...")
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

        task.wait(0.5)
    end
end)

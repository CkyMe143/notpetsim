if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local UIS = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(0.5) until LocalPlayer

----------------------------------------------------------------
-- 1. PS99 MODULES & BOOTH REMOTES
----------------------------------------------------------------
local NetworkFolder = ReplicatedStorage:WaitForChild("Network", 15)
local CreateListingRemote = NetworkFolder and NetworkFolder:WaitForChild("Booths_CreateListing", 15)
if not CreateListingRemote then
    warn("[Booth Auto-Lister] Failed to locate ReplicatedStorage.Network.Booths_CreateListing")
    return
end

local RemoveListingRemote = NetworkFolder and (
    NetworkFolder:FindFirstChild("Booths_RemoveListing")
    or NetworkFolder:FindFirstChild("Booths_CancelListing")
    or NetworkFolder:FindFirstChild("Booths_DeleteListing")
)

local Library = ReplicatedStorage:WaitForChild("Library", 15)
local Client = Library and Library:WaitForChild("Client", 15)

local Save, BoothCmds
if Client then
    for _ = 1, 10 do
        pcall(function()
            Save = require(Client:WaitForChild("Save", 5))
        end)
        pcall(function()
            local mod = Client:FindFirstChild("BoothCmds") or Client:FindFirstChild("Booths")
            if mod then
                BoothCmds = require(mod)
            end
        end)
        if Save then break end
        task.wait(1)
    end
end

if not Save then
    warn("[Booth Auto-Lister] Failed to load Client.Save module.")
    return
end

----------------------------------------------------------------
-- 2. CONSTANTS & HELPERS
----------------------------------------------------------------
local MAX_PER_SLOT = 50000
local DEFAULT_MAX_SLOTS = 50
local LIST_DELAY_SECONDS = 5
local EXCLUDED_CATEGORIES = {
    Currency = true,
}

local cachedInventory = {}

local function isExcludedCategory(catName)
    return EXCLUDED_CATEGORIES[catName] == true or tostring(catName):lower() == "currency"
end

local function connectTap(btn, callback)
    local lastFire = 0
    btn.Activated:Connect(function()
        local now = os.clock()
        if now - lastFire < 0.15 then return end
        lastFire = now
        callback()
    end)
end

local function formatNumber(n)
    local formatted = tostring(math.floor(n or 0))
    while true do
        local k
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return formatted
end

local function parsePrice(raw)
    local str = tostring(raw or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub(",", ""):lower()
    if str == "" then return 0 end

    local mult = 1
    local suffix = str:sub(-1)
    if suffix == "k" then
        mult = 1e3
        str = str:sub(1, -2)
    elseif suffix == "m" then
        mult = 1e6
        str = str:sub(1, -2)
    elseif suffix == "b" then
        mult = 1e9
        str = str:sub(1, -2)
    end

    local num = tonumber(str)
    if not num or num <= 0 then return 0 end
    return math.floor(num * mult)
end

local function normalizeText(str)
    return tostring(str or "")
        :gsub("^%s+", "")
        :gsub("%s+$", "")
        :gsub("ñ", "n")
        :gsub("Ñ", "n")
        :lower()
end

local function getSearchNeedles(rawQuery)
    local base = normalizeText(rawQuery)
    if base == "" then return {} end

    local needles = { base }
    local seen = { [base] = true }

    local function addNeedle(s)
        if #s >= 2 and not seen[s] then
            seen[s] = true
            needles[#needles + 1] = s
        end
    end

    if base:sub(-3) == "ies" and #base > 4 then
        addNeedle(base:sub(1, -4) .. "y")
    end
    if base:sub(-2) == "es" and #base > 3 then
        addNeedle(base:sub(1, -3))
    end
    if base:sub(-1) == "s" and #base > 2 then
        addNeedle(base:sub(1, -2))
    end

    return needles
end

local function getInventoryTable()
    local ok, data = pcall(Save.Get)
    if not ok or type(data) ~= "table" or type(data.Inventory) ~= "table" then
        ok, data = pcall(Save.Get, LocalPlayer)
    end
    if ok and type(data) == "table" and type(data.Inventory) == "table" then
        return data.Inventory
    end
    return nil
end

-- Scans inventory on startup/refresh (excluding Currency) and caches IDs, totals, and UIDs
local function scanAndCacheInventory()
    local inv = getInventoryTable()
    if not inv then
        return false, 0
    end

    local grouped = {}

    for catName, cat in pairs(inv) do
        if type(cat) == "table" and not isExcludedCategory(catName) then
            for uid, item in pairs(cat) do
                if type(item) == "table" and type(item.id) == "string" and item.id ~= "" then
                    local amt = tonumber(item._am) or 1
                    if amt > 0 then
                        local rawId = item.id
                        local tier = tonumber(item.tn)
                        local displayName = tier and (rawId .. " (T" .. tostring(tier) .. ")") or rawId
                        local key = catName .. "\0" .. rawId .. "\0" .. tostring(tier or "")

                        local entry = grouped[key]
                        if not entry then
                            local normDisp = normalizeText(displayName)
                            entry = {
                                id = rawId,
                                displayName = displayName,
                                tier = tier,
                                category = catName,
                                total = 0,
                                uids = {},
                                normId = normDisp,
                                compactId = normDisp:gsub("%s+", ""),
                            }
                            grouped[key] = entry
                        end
                        entry.total += amt
                        entry.uids[#entry.uids + 1] = { uid = tostring(uid), amt = amt }
                    end
                end
            end
        end
    end

    local list = {}
    for _, entry in pairs(grouped) do
        table.sort(entry.uids, function(a, b) return a.amt > b.amt end)
        list[#list + 1] = entry
    end

    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.displayName < b.displayName
    end)

    cachedInventory = list
    return true, #list
end

local function filterCachedOptions(query, maxResults)
    local needles = getSearchNeedles(query)
    if #needles == 0 then
        local top = {}
        local limit = math.min(#cachedInventory, maxResults or 6)
        for i = 1, limit do
            top[i] = cachedInventory[i]
        end
        return top
    end

    local scored = {}
    for _, item in ipairs(cachedInventory) do
        local bestScore
        for _, needle in ipairs(needles) do
            local needleCompact = needle:gsub("%s+", "")
            local s
            if item.normId == needle or item.compactId == needleCompact then
                s = 1
            elseif item.normId:sub(1, #needle) == needle or item.compactId:sub(1, #needleCompact) == needleCompact then
                s = 2
            elseif item.normId:find(needle, 1, true) or item.compactId:find(needleCompact, 1, true) then
                s = 3
            end
            if s and (not bestScore or s < bestScore) then
                bestScore = s
            end
        end

        if bestScore then
            scored[#scored + 1] = { item = item, score = bestScore }
        end
    end

    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        if a.item.total ~= b.item.total then return a.item.total > b.item.total end
        return a.item.displayName < b.item.displayName
    end)

    local results = {}
    local limit = math.min(#scored, maxResults or 8)
    for i = 1, limit do
        results[i] = scored[i].item
    end
    return results
end

-- Live UID + stack lookup for a specific item
local function getLiveItemStacks(category, itemId, tier)
    if isExcludedCategory(category) then return {}, 0 end

    local inv = getInventoryTable()
    local cat = inv and inv[category]
    if type(cat) ~= "table" then return {}, 0 end

    local stacks = {}
    local total = 0
    for uid, item in pairs(cat) do
        if type(item) == "table" and tostring(item.id) == itemId then
            if tonumber(item.tn) == tier then
                local amt = tonumber(item._am) or 1
                if amt > 0 then
                    total += amt
                    stacks[#stacks + 1] = { uid = tostring(uid), amt = amt }
                end
            end
        end
    end

    table.sort(stacks, function(a, b) return a.amt > b.amt end)
    return stacks, total
end

-- Detects current booth slot usage, slot cap, listed quantities (via _uid), and active listing IDs
local function getBoothStatus()
    local usedSlots = 0
    local maxSlots = DEFAULT_MAX_SLOTS
    local listedByUid = {}
    local activeListingIds = {}
    local seenListing = {}
    local detected = false

    local function extractItemUidAndAmt(listing)
        local itemObj = listing.Item
        local itemUid
        local itemAmt

        if type(itemObj) == "table" then
            itemUid = itemObj._uid or itemObj.uid or itemObj.UID
            if not itemUid and type(itemObj.GetUID) == "function" then
                pcall(function() itemUid = itemObj:GetUID() end)
            end

            if type(itemObj._data) == "table" and tonumber(itemObj._data._am) then
                itemAmt = tonumber(itemObj._data._am)
            elseif tonumber(itemObj._am) then
                itemAmt = tonumber(itemObj._am)
            elseif type(itemObj.GetAmount) == "function" then
                pcall(function() itemAmt = tonumber(itemObj:GetAmount()) end)
            end
        end

        itemUid = itemUid or listing._uid or listing.UID or listing.uid
        itemAmt = itemAmt or tonumber(listing.Amount) or tonumber(listing._am) or 1
        return itemUid and tostring(itemUid) or nil, itemAmt
    end

    local function recordListing(k, listing)
        usedSlots += 1
        local itemUid, amt = extractItemUidAndAmt(listing)

        local removeId = (k ~= nil and tostring(k) ~= "" and tostring(k)) or itemUid or ""
        if removeId ~= "" and not seenListing[removeId] then
            seenListing[removeId] = true
            activeListingIds[#activeListingIds + 1] = removeId
        end

        if itemUid and itemUid ~= "" then
            listedByUid[itemUid] = (listedByUid[itemUid] or 0) + amt
        end
    end

    if type(BoothCmds) == "table" then
        pcall(function()
            local state
            if type(BoothCmds.GetState) == "function" then
                state = BoothCmds.GetState(LocalPlayer)
                if type(state) ~= "table" or not (state.Listings or state.Items) then
                    local allStates = BoothCmds.GetState()
                    if type(allStates) == "table" then
                        state = allStates[LocalPlayer] or allStates[tostring(LocalPlayer.UserId)] or allStates
                    end
                end
            elseif type(BoothCmds.GetPlayerState) == "function" then
                state = BoothCmds.GetPlayerState(LocalPlayer)
            end

            if type(state) == "table" then
                if tonumber(state.MaxListings) then
                    maxSlots = tonumber(state.MaxListings)
                elseif tonumber(state.MaxSlots) then
                    maxSlots = tonumber(state.MaxSlots)
                end

                local listings = state.Listings or state.Items
                if type(listings) == "table" then
                    detected = true
                    for k, listing in pairs(listings) do
                        if type(listing) == "table" then
                            recordListing(k, listing)
                        end
                    end
                end
            end
        end)

        pcall(function()
            local capFn = BoothCmds.GetMaxListings or BoothCmds.ComputeMaxListings or BoothCmds.GetMaxSlots
            if type(capFn) == "function" then
                local cap = tonumber(capFn(LocalPlayer) or capFn())
                if cap and cap > 0 then maxSlots = cap end
            end
        end)
    end

    if not detected then
        pcall(function()
            local ok, data = pcall(Save.Get)
            if ok and type(data) == "table" then
                local b = data.Booth or data.BoothListings
                if type(b) == "table" then
                    if tonumber(b.MaxSlots) then maxSlots = tonumber(b.MaxSlots) end
                    local list = b.Listings or b
                    for k, listing in pairs(list) do
                        if type(listing) == "table" and (listing._uid or listing.uid or listing.UID or listing.id or listing.DiamondCost) then
                            recordListing(k, listing)
                        end
                    end
                end
            end
        end)
    end

    return usedSlots, maxSlots, listedByUid, activeListingIds
end

----------------------------------------------------------------
-- 3. THEME & COMPACT CENTERED WINDOW
----------------------------------------------------------------
local Theme = {
    WindowBg   = Color3.fromRGB(16, 17, 21),
    TopbarBg   = Color3.fromRGB(20, 22, 27),
    CardBg     = Color3.fromRGB(25, 28, 35),
    ChipBg     = Color3.fromRGB(33, 38, 49),
    ResultBg   = Color3.fromRGB(22, 26, 34),
    InputBg    = Color3.fromRGB(18, 20, 25),
    DangerBg   = Color3.fromRGB(52, 26, 32),
    SwitchOff  = Color3.fromRGB(46, 52, 66),
    SwitchOn   = Color3.fromRGB(34, 197, 94),
    Border     = Color3.fromRGB(44, 49, 60),
    Accent     = Color3.fromRGB(59, 130, 246),
    Success    = Color3.fromRGB(52, 211, 153),
    Warning    = Color3.fromRGB(251, 191, 36),
    Danger     = Color3.fromRGB(248, 113, 113),
    TextMain   = Color3.fromRGB(238, 241, 246),
    TextSub    = Color3.fromRGB(145, 153, 168),
}

local UI_NAME = "PS99_BoothAutoLister_UI"
local guiParent = (gethui and gethui()) or CoreGui or LocalPlayer:WaitForChild("PlayerGui")
if guiParent:FindFirstChild(UI_NAME) then
    guiParent[UI_NAME]:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = UI_NAME
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 120
gui.Parent = guiParent

local TOPBAR_H = 32
local FOOTER_H = 62
local currentWinWidth = 450

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.Position = UDim2.new(0.5, 0, 0.5, 0)
window.Size = UDim2.new(0, 450, 0, 295)
window.BackgroundColor3 = Theme.WindowBg
window.BorderSizePixel = 0
window.ClipsDescendants = true
window.Parent = gui
Instance.new("UICorner", window).CornerRadius = UDim.new(0, 10)
local winStroke = Instance.new("UIStroke", window)
winStroke.Color = Theme.Border
winStroke.Thickness = 1

-- Draggable minimized pill
local reopenBtn = Instance.new("TextButton")
reopenBtn.AnchorPoint = Vector2.new(0.5, 0)
reopenBtn.Position = UDim2.new(0.5, 0, 0, 12)
reopenBtn.Size = UDim2.new(0, 132, 0, 28)
reopenBtn.BackgroundColor3 = Theme.TopbarBg
reopenBtn.Font = Enum.Font.GothamBold
reopenBtn.Text = "Booth Lister"
reopenBtn.TextColor3 = Theme.TextMain
reopenBtn.TextSize = 12
reopenBtn.Visible = false
reopenBtn.Parent = gui
Instance.new("UICorner", reopenBtn).CornerRadius = UDim.new(0, 14)
local reopenStroke = Instance.new("UIStroke", reopenBtn)
reopenStroke.Color = Theme.Accent
reopenStroke.Thickness = 1.2

-- Topbar
local topbar = Instance.new("Frame")
topbar.Size = UDim2.new(1, 0, 0, TOPBAR_H)
topbar.BackgroundColor3 = Theme.TopbarBg
topbar.BorderSizePixel = 0
topbar.Parent = window

local topLine = Instance.new("Frame")
topLine.Position = UDim2.new(0, 0, 1, -1)
topLine.Size = UDim2.new(1, 0, 0, 1)
topLine.BackgroundColor3 = Theme.Border
topLine.BorderSizePixel = 0
topLine.Parent = topbar

local titleLbl = Instance.new("TextLabel")
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.Size = UDim2.new(1, -72, 1, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Font = Enum.Font.GothamBold
titleLbl.Text = "PS99 Booth Auto-Lister"
titleLbl.TextColor3 = Theme.TextMain
titleLbl.TextSize = 13
titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topbar

local function makeTopBtn(offsetX, label)
    local b = Instance.new("TextButton")
    b.Position = UDim2.new(1, offsetX, 0.5, -10)
    b.Size = UDim2.new(0, 22, 0, 20)
    b.BackgroundColor3 = Theme.CardBg
    b.Font = Enum.Font.GothamBold
    b.Text = label
    b.TextColor3 = Theme.TextSub
    b.TextSize = 12
    b.Parent = topbar
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
    return b
end

local minBtn = makeTopBtn(-52, "-")
local closeBtn = makeTopBtn(-26, "X")

-- Sliding toggle switch builder
local function createToggleSwitch(parent, width, height, initialState, onColor)
    local track = Instance.new("TextButton")
    track.Size = UDim2.new(0, width, 0, height)
    track.BackgroundColor3 = initialState and (onColor or Theme.SwitchOn) or Theme.SwitchOff
    track.BorderSizePixel = 0
    track.Text = ""
    track.AutoButtonColor = false
    track.Parent = parent
    Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

    local knobSize = height - 4
    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, knobSize, 0, knobSize)
    knob.Position = initialState
        and UDim2.new(1, -(knobSize + 2), 0.5, -math.floor(knobSize / 2))
        or UDim2.new(0, 2, 0.5, -math.floor(knobSize / 2))
    knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    knob.BorderSizePixel = 0
    knob.Parent = track
    Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

    local function setState(state)
        local targetColor = state and (onColor or Theme.SwitchOn) or Theme.SwitchOff
        local targetPos = state
            and UDim2.new(1, -(knobSize + 2), 0.5, -math.floor(knobSize / 2))
            or UDim2.new(0, 2, 0.5, -math.floor(knobSize / 2))
        TweenService:Create(track, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            BackgroundColor3 = targetColor
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Position = targetPos
        }):Play()
    end

    return track, setState
end

-- Viewport & Dragging Helpers
local function getViewportSize()
    local abs = gui.AbsoluteSize
    if abs.X > 0 and abs.Y > 0 then return abs end
    local cam = Workspace.CurrentCamera
    if cam and cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0 then
        return cam.ViewportSize
    end
    return Vector2.new(800, 600)
end

local function clampWindowPosition()
    local vp = getViewportSize()
    local w = window.AbsoluteSize.X
    local h = window.AbsoluteSize.Y
    local maxOffsetX = math.max(0, (vp.X - w) * 0.5 - 4)
    local maxOffsetY = math.max(0, (vp.Y - h) * 0.5 - 4)
    local cur = window.Position
    window.Position = UDim2.new(
        0.5, math.clamp(cur.X.Offset, -maxOffsetX, maxOffsetX),
        0.5, math.clamp(cur.Y.Offset, -maxOffsetY, maxOffsetY)
    )
end

local function clampPillPosition()
    local vp = getViewportSize()
    local pw = reopenBtn.AbsoluteSize.X
    local ph = reopenBtn.AbsoluteSize.Y
    local maxOffsetX = math.max(0, (vp.X - pw) * 0.5 - 6)
    local maxY = math.max(6, vp.Y - ph - 6)
    local cur = reopenBtn.Position
    reopenBtn.Position = UDim2.new(
        0.5, math.clamp(cur.X.Offset, -maxOffsetX, maxOffsetX),
        0, math.clamp(cur.Y.Offset, 6, maxY)
    )
end

do
    local dragging, dragStart, startPos
    topbar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = window.Position
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            window.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
            clampWindowPosition()
        end
    end)
    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

do
    local activeInput = nil
    local moved = false
    local dragStart, startPos

    reopenBtn.InputBegan:Connect(function(input)
        if not activeInput and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            activeInput = input
            moved = false
            dragStart = input.Position
            startPos = reopenBtn.Position
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if activeInput and (input == activeInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local delta = input.Position - dragStart
            if delta.Magnitude > 6 then moved = true end
            if moved then
                reopenBtn.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + delta.X,
                    startPos.Y.Scale, startPos.Y.Offset + delta.Y
                )
                clampPillPosition()
            end
        end
    end)

    UIS.InputEnded:Connect(function(input)
        if input == activeInput then
            activeInput = nil
            if not moved then
                reopenBtn.Visible = false
                window.Visible = true
            end
        end
    end)
end

----------------------------------------------------------------
-- 4. SCROLLABLE BODY + PROFESSIONAL MASTER SWITCH FOOTER
----------------------------------------------------------------
local scrollBody = Instance.new("ScrollingFrame")
scrollBody.Position = UDim2.new(0, 0, 0, TOPBAR_H)
scrollBody.Size = UDim2.new(1, 0, 1, -(TOPBAR_H + FOOTER_H))
scrollBody.BackgroundTransparency = 1
scrollBody.BorderSizePixel = 0
scrollBody.ScrollBarThickness = 4
scrollBody.ScrollBarImageColor3 = Theme.Accent
scrollBody.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollBody.Parent = window

local bodyPad = Instance.new("UIPadding", scrollBody)
bodyPad.PaddingTop = UDim.new(0, 8)
bodyPad.PaddingBottom = UDim.new(0, 10)
bodyPad.PaddingLeft = UDim.new(0, 10)
bodyPad.PaddingRight = UDim.new(0, 10)

local bodyLayout = Instance.new("UIListLayout", scrollBody)
bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
bodyLayout.Padding = UDim.new(0, 6)

local function syncCanvasSize()
    local totalH = 18
    local visibleCount = 0
    for _, child in ipairs(scrollBody:GetChildren()) do
        if child:IsA("GuiObject") and child.Visible then
            totalH += child.Size.Y.Offset
            visibleCount += 1
        end
    end
    if visibleCount > 1 then
        totalH += (visibleCount - 1) * 6
    end
    local layoutH = bodyLayout.AbsoluteContentSize.Y + 20
    scrollBody.CanvasSize = UDim2.new(0, 0, 0, math.max(totalH, layoutH))
end
bodyLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(syncCanvasSize)

-- Pinned Footer with Status + Master ON/OFF Switch
local footer = Instance.new("Frame")
footer.Position = UDim2.new(0, 0, 1, -FOOTER_H)
footer.Size = UDim2.new(1, 0, 0, FOOTER_H)
footer.BackgroundColor3 = Theme.TopbarBg
footer.BorderSizePixel = 0
footer.Parent = window

local footLine = Instance.new("Frame")
footLine.Size = UDim2.new(1, 0, 0, 1)
footLine.BackgroundColor3 = Theme.Border
footLine.BorderSizePixel = 0
footLine.Parent = footer

local statusLbl = Instance.new("TextLabel")
statusLbl.Position = UDim2.new(0, 10, 0, 3)
statusLbl.Size = UDim2.new(1, -20, 0, 15)
statusLbl.BackgroundTransparency = 1
statusLbl.Font = Enum.Font.GothamMedium
statusLbl.Text = "Status: Scanning inventory..."
statusLbl.TextColor3 = Theme.TextSub
statusLbl.TextSize = 11
statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Parent = footer

local masterCard = Instance.new("Frame")
masterCard.Position = UDim2.new(0, 10, 0, 21)
masterCard.Size = UDim2.new(1, -20, 0, 32)
masterCard.BackgroundColor3 = Theme.CardBg
masterCard.BorderSizePixel = 0
masterCard.Parent = footer
Instance.new("UICorner", masterCard).CornerRadius = UDim.new(0, 7)
local masterStroke = Instance.new("UIStroke", masterCard)
masterStroke.Color = Theme.Border
masterStroke.Thickness = 1

local masterDot = Instance.new("Frame")
masterDot.Position = UDim2.new(0, 10, 0.5, -4)
masterDot.Size = UDim2.new(0, 8, 0, 8)
masterDot.BackgroundColor3 = Theme.Danger
masterDot.BorderSizePixel = 0
masterDot.Parent = masterCard
Instance.new("UICorner", masterDot).CornerRadius = UDim.new(1, 0)

local masterTitle = Instance.new("TextLabel")
masterTitle.Position = UDim2.new(0, 24, 0, 0)
masterTitle.Size = UDim2.new(1, -86, 1, 0)
masterTitle.BackgroundTransparency = 1
masterTitle.Font = Enum.Font.GothamBold
masterTitle.Text = "AUTO LIST: OFF"
masterTitle.TextColor3 = Theme.TextMain
masterTitle.TextSize = 12
masterTitle.TextXAlignment = Enum.TextXAlignment.Left
masterTitle.Parent = masterCard

local masterSwitchBtn, setMasterSwitchVisual = createToggleSwitch(masterCard, 46, 22, false, Theme.SwitchOn)
masterSwitchBtn.Position = UDim2.new(1, -54, 0.5, -11)

----------------------------------------------------------------
-- 5. INVENTORY SEARCH, CLEAR BOOTH & MODE SWITCH SECTION
----------------------------------------------------------------
local invHeaderRow = Instance.new("Frame")
invHeaderRow.LayoutOrder = 1
invHeaderRow.Size = UDim2.new(1, 0, 0, 20)
invHeaderRow.BackgroundTransparency = 1
invHeaderRow.Parent = scrollBody

local invHeader = Instance.new("TextLabel")
invHeader.Size = UDim2.new(0, 82, 1, 0)
invHeader.BackgroundTransparency = 1
invHeader.Font = Enum.Font.GothamBold
invHeader.Text = "Inventory"
invHeader.TextColor3 = Theme.TextMain
invHeader.TextSize = 12
invHeader.TextXAlignment = Enum.TextXAlignment.Left
invHeader.Parent = invHeaderRow

local clearBoothBtn = Instance.new("TextButton")
clearBoothBtn.Position = UDim2.new(1, -74, 0.5, -9)
clearBoothBtn.Size = UDim2.new(0, 74, 0, 18)
clearBoothBtn.BackgroundColor3 = Theme.DangerBg
clearBoothBtn.Font = Enum.Font.GothamBold
clearBoothBtn.Text = "Clear Booth"
clearBoothBtn.TextColor3 = Theme.Danger
clearBoothBtn.TextSize = 10
clearBoothBtn.Parent = invHeaderRow
Instance.new("UICorner", clearBoothBtn).CornerRadius = UDim.new(0, 5)
local clearStroke = Instance.new("UIStroke", clearBoothBtn)
clearStroke.Color = Theme.Danger
clearStroke.Transparency = 0.55
clearStroke.Thickness = 1

local boothCapLbl = Instance.new("TextLabel")
boothCapLbl.Position = UDim2.new(0, 82, 0, 0)
boothCapLbl.Size = UDim2.new(1, -162, 1, 0)
boothCapLbl.BackgroundTransparency = 1
boothCapLbl.Font = Enum.Font.GothamMedium
boothCapLbl.Text = "0/50 slots"
boothCapLbl.TextColor3 = Theme.Accent
boothCapLbl.TextSize = 10
boothCapLbl.TextTruncate = Enum.TextTruncate.AtEnd
boothCapLbl.TextXAlignment = Enum.TextXAlignment.Right
boothCapLbl.Parent = invHeaderRow

-- Search Input Bar
local searchRow = Instance.new("Frame")
searchRow.LayoutOrder = 2
searchRow.Size = UDim2.new(1, 0, 0, 30)
searchRow.BackgroundColor3 = Theme.CardBg
searchRow.BorderSizePixel = 0
searchRow.Parent = scrollBody
Instance.new("UICorner", searchRow).CornerRadius = UDim.new(0, 7)
local sRowStroke = Instance.new("UIStroke", searchRow)
sRowStroke.Color = Theme.Border
sRowStroke.Thickness = 1

local searchBox = Instance.new("TextBox")
searchBox.Position = UDim2.new(0, 8, 0, 0)
searchBox.Size = UDim2.new(1, -86, 1, 0)
searchBox.BackgroundTransparency = 1
searchBox.ClearTextOnFocus = false
searchBox.Font = Enum.Font.GothamMedium
searchBox.PlaceholderText = "Search item name to add & save UID..."
searchBox.PlaceholderColor3 = Theme.TextSub
searchBox.Text = ""
searchBox.TextColor3 = Theme.TextMain
searchBox.TextSize = 12
searchBox.TextXAlignment = Enum.TextXAlignment.Left
searchBox.Parent = searchRow

local rescanBtn = Instance.new("TextButton")
rescanBtn.Position = UDim2.new(1, -74, 0.5, -11)
rescanBtn.Size = UDim2.new(0, 24, 0, 22)
rescanBtn.BackgroundColor3 = Theme.ChipBg
rescanBtn.Font = Enum.Font.GothamBold
rescanBtn.Text = "↻"
rescanBtn.TextColor3 = Theme.TextMain
rescanBtn.TextSize = 13
rescanBtn.ZIndex = 2
rescanBtn.Parent = searchRow
Instance.new("UICorner", rescanBtn).CornerRadius = UDim.new(0, 5)

local searchBtn = Instance.new("TextButton")
searchBtn.Position = UDim2.new(1, -46, 0.5, -11)
searchBtn.Size = UDim2.new(0, 40, 0, 22)
searchBtn.BackgroundColor3 = Theme.Accent
searchBtn.Font = Enum.Font.GothamBold
searchBtn.Text = "Add"
searchBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
searchBtn.TextSize = 11
searchBtn.ZIndex = 2
searchBtn.Parent = searchRow
Instance.new("UICorner", searchBtn).CornerRadius = UDim.new(0, 5)

-- Live Dropdown Options
local resultsHolder = Instance.new("Frame")
resultsHolder.LayoutOrder = 3
resultsHolder.Size = UDim2.new(1, 0, 0, 0)
resultsHolder.Visible = false
resultsHolder.BackgroundTransparency = 1
resultsHolder.Parent = scrollBody

local resultsLayout = Instance.new("UIListLayout", resultsHolder)
resultsLayout.SortOrder = Enum.SortOrder.LayoutOrder
resultsLayout.Padding = UDim.new(0, 4)

-- Priority vs Alternate Mode Switch Card
local modeCard = Instance.new("Frame")
modeCard.LayoutOrder = 4
modeCard.Size = UDim2.new(1, 0, 0, 34)
modeCard.BackgroundColor3 = Theme.CardBg
modeCard.BorderSizePixel = 0
modeCard.Parent = scrollBody
Instance.new("UICorner", modeCard).CornerRadius = UDim.new(0, 7)
local modeStroke = Instance.new("UIStroke", modeCard)
modeStroke.Color = Theme.Border
modeStroke.Thickness = 1

local modeTitleLbl = Instance.new("TextLabel")
modeTitleLbl.Position = UDim2.new(0, 10, 0, 3)
modeTitleLbl.Size = UDim2.new(1, -66, 0, 15)
modeTitleLbl.BackgroundTransparency = 1
modeTitleLbl.Font = Enum.Font.GothamBold
modeTitleLbl.Text = "Order Mode: Priority (Top → Down)"
modeTitleLbl.TextColor3 = Theme.TextMain
modeTitleLbl.TextSize = 11
modeTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
modeTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
modeTitleLbl.Parent = modeCard

local modeDescLbl = Instance.new("TextLabel")
modeDescLbl.Position = UDim2.new(0, 10, 0, 17)
modeDescLbl.Size = UDim2.new(1, -66, 0, 13)
modeDescLbl.BackgroundTransparency = 1
modeDescLbl.Font = Enum.Font.Gotham
modeDescLbl.Text = "Lists #1 item completely before moving down"
modeDescLbl.TextColor3 = Theme.TextSub
modeDescLbl.TextSize = 9
modeDescLbl.TextTruncate = Enum.TextTruncate.AtEnd
modeDescLbl.TextXAlignment = Enum.TextXAlignment.Left
modeDescLbl.Parent = modeCard

local modeSwitchBtn, setModeSwitchVisual = createToggleSwitch(modeCard, 42, 20, true, Theme.Accent)
modeSwitchBtn.Position = UDim2.new(1, -50, 0.5, -10)

-- Queued Items Header
local queueHeader = Instance.new("TextLabel")
queueHeader.LayoutOrder = 5
queueHeader.Size = UDim2.new(1, 0, 0, 15)
queueHeader.BackgroundTransparency = 1
queueHeader.Font = Enum.Font.GothamBold
queueHeader.Text = "Booth Queue (Arrange Order • Set Price • Toggle ON)"
queueHeader.TextColor3 = Theme.TextSub
queueHeader.TextSize = 10
queueHeader.TextTruncate = Enum.TextTruncate.AtEnd
queueHeader.TextXAlignment = Enum.TextXAlignment.Left
queueHeader.Parent = scrollBody

-- Queued Item Cards Container
local itemsHolder = Instance.new("Frame")
itemsHolder.LayoutOrder = 6
itemsHolder.Size = UDim2.new(1, 0, 0, 0)
itemsHolder.Visible = false
itemsHolder.BackgroundTransparency = 1
itemsHolder.Parent = scrollBody

local itemsLayout = Instance.new("UIListLayout", itemsHolder)
itemsLayout.SortOrder = Enum.SortOrder.LayoutOrder
itemsLayout.Padding = UDim.new(0, 6)

----------------------------------------------------------------
-- 6. DIRECT HEIGHT SYNC & RESPONSIVE SIZING ENGINE
----------------------------------------------------------------
local queuedItems = {}
local isPriorityMode = true
local isAutoListing = false
local isClearingBooth = false

local function syncResultsHeight(rowCount, rowHeight)
    if not rowCount or rowCount <= 0 then
        resultsHolder.Size = UDim2.new(1, 0, 0, 0)
        resultsHolder.Visible = false
    else
        local h = rowCount * rowHeight + math.max(0, rowCount - 1) * 4
        resultsHolder.Size = UDim2.new(1, 0, 0, h)
        resultsHolder.Visible = true
    end
    syncCanvasSize()
end

local function syncItemsHeight()
    local count = #queuedItems
    if count == 0 then
        itemsHolder.Size = UDim2.new(1, 0, 0, 0)
        itemsHolder.Visible = false
    else
        local h = count * 48 + math.max(0, count - 1) * 6
        itemsHolder.Size = UDim2.new(1, 0, 0, h)
        itemsHolder.Visible = true
    end
    syncCanvasSize()
end

local function applyItemRowResponsiveness(entry, winWidth)
    local compact = winWidth < 380
    local priceW = compact and 64 or 86
    local switchW = 36
    local removeW = 20
    local rightBlock = priceW + switchW + removeW + 20
    local leftBlock = 38

    entry.nameLbl.Position = UDim2.new(0, leftBlock, 0, 5)
    entry.nameLbl.Size = UDim2.new(1, -(leftBlock + rightBlock), 0, 16)

    entry.invLbl.Position = UDim2.new(0, leftBlock, 0, 23)
    entry.invLbl.Size = UDim2.new(1, -(leftBlock + rightBlock), 0, 16)

    entry.priceBox.Position = UDim2.new(1, -(priceW + switchW + removeW + 14), 0.5, -12)
    entry.priceBox.Size = UDim2.new(0, priceW, 0, 24)
    entry.priceBox.TextSize = compact and 10 or 11

    entry.includeSwitch.Position = UDim2.new(1, -(switchW + removeW + 10), 0.5, -9)
    entry.removeBtn.Position = UDim2.new(1, -(removeW + 6), 0.5, -10)
end

local function updateResponsiveLayout()
    local vp = getViewportSize()
    local targetW = math.clamp(math.floor(vp.X * 0.70), 250, 470)
    local targetH = math.clamp(math.floor(vp.Y * 0.66), 205, 315)
    currentWinWidth = targetW
    window.Size = UDim2.new(0, targetW, 0, targetH)

    for _, entry in ipairs(queuedItems) do
        applyItemRowResponsiveness(entry, targetW)
    end

    syncItemsHeight()
    clampWindowPosition()
    clampPillPosition()
end

gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateResponsiveLayout)

local camConn
local function bindCameraViewport()
    if camConn then camConn:Disconnect() end
    local cam = Workspace.CurrentCamera
    if cam then
        camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveLayout)
    end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    bindCameraViewport()
    updateResponsiveLayout()
end)
bindCameraViewport()
updateResponsiveLayout()
window.Position = UDim2.new(0.5, 0, 0.5, 0)

----------------------------------------------------------------
-- 7. QUEUE ORDERING, AUTO-PRUNE ON 0 INV & UI INTERACTIONS
----------------------------------------------------------------
local function setStatus(msg, color)
    statusLbl.Text = "Status: " .. msg
    statusLbl.TextColor3 = color or Theme.TextSub
end

local function refreshQueueOrderVisuals()
    for idx, entry in ipairs(queuedItems) do
        entry.rowFrame.LayoutOrder = idx
        entry.rankLbl.Text = "#" .. tostring(idx)
        entry.invLbl.Text = string.format("In Inv: %s • %d UID", formatNumber(entry.total), #entry.uids)
    end
    syncItemsHeight()
end

local function clearSearchResults()
    for _, child in ipairs(resultsHolder:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end
    syncResultsHeight(0, 25)
end

local renderMatchingOptions
local lastRenderedQuery = nil

-- Automatically removes any queued item whose inventory count reaches 0
local function pruneZeroInventoryItems()
    local removedNames = {}
    for i = #queuedItems, 1, -1 do
        local entry = queuedItems[i]
        local stacks, liveTotal = getLiveItemStacks(entry.category, entry.id, entry.tier)
        entry.total = liveTotal
        entry.uids = stacks
        if liveTotal <= 0 then
            removedNames[#removedNames + 1] = entry.displayName
            entry.rowFrame:Destroy()
            table.remove(queuedItems, i)
        end
    end

    if #removedNames > 0 then
        refreshQueueOrderVisuals()
        renderMatchingOptions(true)
        setStatus("Auto-removed (0 in inv): " .. table.concat(removedNames, ", "), Theme.Warning)
    end
    return #removedNames
end

local function addQueuedItem(found)
    if not found or isExcludedCategory(found.category) then return end

    searchBox.Text = ""
    lastRenderedQuery = nil

    for _, existing in ipairs(queuedItems) do
        if existing.id == found.id and existing.category == found.category and existing.tier == found.tier then
            existing.total = found.total
            existing.uids = found.uids
            refreshQueueOrderVisuals()
            renderMatchingOptions(true)
            setStatus("Refreshed " .. found.displayName .. " (" .. formatNumber(found.total) .. " in inv).", Theme.Success)
            return
        end
    end

    local row = Instance.new("Frame")
    row.LayoutOrder = #queuedItems + 1
    row.Size = UDim2.new(1, 0, 0, 48)
    row.BackgroundColor3 = Theme.CardBg
    row.BorderSizePixel = 0
    row.Parent = itemsHolder
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 7)
    local rStroke = Instance.new("UIStroke", row)
    rStroke.Color = Theme.Border
    rStroke.Thickness = 1

    local upBtn = Instance.new("TextButton")
    upBtn.Position = UDim2.new(0, 4, 0, 4)
    upBtn.Size = UDim2.new(0, 18, 0, 18)
    upBtn.BackgroundColor3 = Theme.ChipBg
    upBtn.Font = Enum.Font.GothamBold
    upBtn.Text = "▲"
    upBtn.TextColor3 = Theme.TextMain
    upBtn.TextSize = 9
    upBtn.Parent = row
    Instance.new("UICorner", upBtn).CornerRadius = UDim.new(0, 4)

    local downBtn = Instance.new("TextButton")
    downBtn.Position = UDim2.new(0, 4, 0, 26)
    downBtn.Size = UDim2.new(0, 18, 0, 18)
    downBtn.BackgroundColor3 = Theme.ChipBg
    downBtn.Font = Enum.Font.GothamBold
    downBtn.Text = "▼"
    downBtn.TextColor3 = Theme.TextMain
    downBtn.TextSize = 9
    downBtn.Parent = row
    Instance.new("UICorner", downBtn).CornerRadius = UDim.new(0, 4)

    local rankLbl = Instance.new("TextLabel")
    rankLbl.Position = UDim2.new(0, 23, 0, 0)
    rankLbl.Size = UDim2.new(0, 15, 1, 0)
    rankLbl.BackgroundTransparency = 1
    rankLbl.Font = Enum.Font.GothamBold
    rankLbl.Text = "#" .. tostring(#queuedItems + 1)
    rankLbl.TextColor3 = Theme.Accent
    rankLbl.TextSize = 9
    rankLbl.Parent = row

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Position = UDim2.new(0, 38, 0, 5)
    nameLbl.Size = UDim2.new(1, -180, 0, 16)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.Text = found.displayName
    nameLbl.TextColor3 = Theme.TextMain
    nameLbl.TextSize = 12
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.Parent = row

    local invLbl = Instance.new("TextLabel")
    invLbl.Position = UDim2.new(0, 38, 0, 23)
    invLbl.Size = UDim2.new(1, -180, 0, 16)
    invLbl.BackgroundTransparency = 1
    invLbl.Font = Enum.Font.GothamMedium
    invLbl.Text = string.format("In Inv: %s • %d UID", formatNumber(found.total), #found.uids)
    invLbl.TextColor3 = Theme.Success
    invLbl.TextSize = 10
    invLbl.TextTruncate = Enum.TextTruncate.AtEnd
    invLbl.TextXAlignment = Enum.TextXAlignment.Left
    invLbl.Parent = row

    local priceBox = Instance.new("TextBox")
    priceBox.Position = UDim2.new(1, -156, 0.5, -12)
    priceBox.Size = UDim2.new(0, 86, 0, 24)
    priceBox.BackgroundColor3 = Theme.InputBg
    priceBox.BorderSizePixel = 0
    priceBox.ClearTextOnFocus = false
    priceBox.Font = Enum.Font.GothamBold
    priceBox.PlaceholderText = "Price (e.g. 50)"
    priceBox.PlaceholderColor3 = Theme.TextSub
    priceBox.Text = ""
    priceBox.TextColor3 = Theme.Warning
    priceBox.TextSize = 11
    priceBox.Parent = row
    Instance.new("UICorner", priceBox).CornerRadius = UDim.new(0, 5)
    local pStroke = Instance.new("UIStroke", priceBox)
    pStroke.Color = Theme.Border
    pStroke.Thickness = 1

    priceBox:GetPropertyChangedSignal("Text"):Connect(function()
        local p = parsePrice(priceBox.Text)
        pStroke.Color = p > 0 and Theme.Success or Theme.Border
    end)

    local includeSwitch, setIncludeSwitchVisual = createToggleSwitch(row, 36, 18, true, Theme.SwitchOn)
    includeSwitch.Position = UDim2.new(1, -66, 0.5, -9)

    local removeBtn = Instance.new("TextButton")
    removeBtn.Position = UDim2.new(1, -26, 0.5, -10)
    removeBtn.Size = UDim2.new(0, 20, 0, 20)
    removeBtn.BackgroundColor3 = Theme.ChipBg
    removeBtn.Font = Enum.Font.GothamBold
    removeBtn.Text = "X"
    removeBtn.TextColor3 = Theme.Danger
    removeBtn.TextSize = 11
    removeBtn.Parent = row
    Instance.new("UICorner", removeBtn).CornerRadius = UDim.new(0, 5)

    local entry = {
        id = found.id,
        displayName = found.displayName,
        tier = found.tier,
        category = found.category,
        total = found.total,
        uids = found.uids,
        enabled = true,
        rowFrame = row,
        rankLbl = rankLbl,
        nameLbl = nameLbl,
        invLbl = invLbl,
        priceBox = priceBox,
        includeSwitch = includeSwitch,
        removeBtn = removeBtn,
    }
    queuedItems[#queuedItems + 1] = entry
    applyItemRowResponsiveness(entry, currentWinWidth)

    connectTap(includeSwitch, function()
        entry.enabled = not entry.enabled
        setIncludeSwitchVisual(entry.enabled)
        rStroke.Color = entry.enabled and Theme.Border or Color3.fromRGB(32, 35, 44)
        nameLbl.TextColor3 = entry.enabled and Theme.TextMain or Theme.TextSub
        setStatus(
            string.format("%s %s in auto-list.", entry.displayName, entry.enabled and "ENABLED" or "DISABLED"),
            entry.enabled and Theme.Success or Theme.TextSub
        )
    end)

    connectTap(upBtn, function()
        for i, item in ipairs(queuedItems) do
            if item == entry and i > 1 then
                queuedItems[i], queuedItems[i - 1] = queuedItems[i - 1], queuedItems[i]
                refreshQueueOrderVisuals()
                break
            end
        end
    end)

    connectTap(downBtn, function()
        for i, item in ipairs(queuedItems) do
            if item == entry and i < #queuedItems then
                queuedItems[i], queuedItems[i + 1] = queuedItems[i + 1], queuedItems[i]
                refreshQueueOrderVisuals()
                break
            end
        end
    end)

    connectTap(removeBtn, function()
        for i, item in ipairs(queuedItems) do
            if item == entry then
                table.remove(queuedItems, i)
                break
            end
        end
        row:Destroy()
        refreshQueueOrderVisuals()
        renderMatchingOptions(true)
    end)

    refreshQueueOrderVisuals()
    renderMatchingOptions(true)
    setStatus(
        string.format("Added %s (In Inv: %s, UID saved).", found.displayName, formatNumber(found.total)),
        Theme.Success
    )
end

renderMatchingOptions = function(force)
    local rawText = searchBox.Text
    if not force and rawText == lastRenderedQuery then return end
    lastRenderedQuery = rawText

    clearSearchResults()

    if #cachedInventory == 0 then
        local emptyLbl = Instance.new("TextLabel")
        emptyLbl.LayoutOrder = 1
        emptyLbl.Size = UDim2.new(1, 0, 0, 22)
        emptyLbl.BackgroundColor3 = Theme.ResultBg
        emptyLbl.Font = Enum.Font.Gotham
        emptyLbl.Text = "  No cached inventory IDs (tap ↻ to rescan)"
        emptyLbl.TextColor3 = Theme.TextSub
        emptyLbl.TextSize = 11
        emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
        emptyLbl.Parent = resultsHolder
        Instance.new("UICorner", emptyLbl).CornerRadius = UDim.new(0, 5)
        syncResultsHeight(1, 22)
        return
    end

    local isEmptyQuery = normalizeText(rawText) == ""
    local options = filterCachedOptions(rawText, isEmptyQuery and 5 or 8)

    if #options == 0 then
        local emptyLbl = Instance.new("TextLabel")
        emptyLbl.LayoutOrder = 1
        emptyLbl.Size = UDim2.new(1, 0, 0, 22)
        emptyLbl.BackgroundColor3 = Theme.ResultBg
        emptyLbl.Font = Enum.Font.Gotham
        emptyLbl.Text = "  No matching IDs for \"" .. rawText .. "\""
        emptyLbl.TextColor3 = Theme.TextSub
        emptyLbl.TextSize = 11
        emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
        emptyLbl.Parent = resultsHolder
        Instance.new("UICorner", emptyLbl).CornerRadius = UDim.new(0, 5)
        syncResultsHeight(1, 22)
        return
    end

    for idx, match in ipairs(options) do
        local btn = Instance.new("TextButton")
        btn.LayoutOrder = idx
        btn.Size = UDim2.new(1, 0, 0, 24)
        btn.BackgroundColor3 = Theme.ResultBg
        btn.Font = Enum.Font.GothamMedium
        btn.Text = string.format("  + %s  [%s]  (In Inv: %s)", match.displayName, match.category, formatNumber(match.total))
        btn.TextColor3 = Theme.TextMain
        btn.TextSize = 11
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.TextXAlignment = Enum.TextXAlignment.Left
        btn.Parent = resultsHolder
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
        local stroke = Instance.new("UIStroke", btn)
        stroke.Color = Theme.Accent
        stroke.Transparency = 0.6
        stroke.Thickness = 1

        connectTap(btn, function()
            addQueuedItem(match)
        end)
    end

    syncResultsHeight(#options, 24)
end

local function addTopFilteredMatch()
    local options = filterCachedOptions(searchBox.Text, 1)
    if #options == 0 then
        setStatus("No matching item ID in cache.", Theme.Danger)
        return
    end
    addQueuedItem(options[1])
end

----------------------------------------------------------------
-- 8. BOOTH AUTO-LIST & CLEAR BOOTH ENGINES
----------------------------------------------------------------
local function setAutoListState(enabled)
    isAutoListing = enabled
    setMasterSwitchVisual(enabled)
    if enabled then
        masterDot.BackgroundColor3 = Theme.Success
        masterTitle.Text = "AUTO LIST: ON"
        masterTitle.TextColor3 = Theme.Success
        masterStroke.Color = Theme.Success
    else
        masterDot.BackgroundColor3 = Theme.Danger
        masterTitle.Text = "AUTO LIST: OFF"
        masterTitle.TextColor3 = Theme.TextMain
        masterStroke.Color = Theme.Border
    end
end

local function waitWithCancel(seconds)
    local elapsed = 0
    while isAutoListing and gui.Parent and elapsed < seconds do
        local step = math.min(0.2, seconds - elapsed)
        task.wait(step)
        elapsed += step
    end
    return isAutoListing and gui.Parent ~= nil
end

local function findNextChunkForEntry(entry, listedByUid, failedUids)
    local stacks, liveTotal = getLiveItemStacks(entry.category, entry.id, entry.tier)
    entry.total = liveTotal
    entry.uids = stacks

    for _, stack in ipairs(stacks) do
        if not failedUids[stack.uid] then
            local alreadyListed = listedByUid[stack.uid] or 0
            local available = stack.amt - alreadyListed
            if available > 0 then
                local chunk = math.min(available, MAX_PER_SLOT)
                return stack.uid, chunk
            end
        end
    end

    return nil, 0
end

local function runAutoListLoop()
    local roundRobinIndex = 1

    while isAutoListing and gui.Parent do
        pruneZeroInventoryItems()

        local usedSlots, maxSlots, listedByUid = getBoothStatus()
        boothCapLbl.Text = string.format("%d/%d slots", usedSlots, maxSlots)

        local activeEntries = {}
        for _, entry in ipairs(queuedItems) do
            local price = parsePrice(entry.priceBox.Text)
            if entry.enabled and price > 0 and entry.total > 0 then
                activeEntries[#activeEntries + 1] = { entry = entry, price = price }
            end
        end

        refreshQueueOrderVisuals()

        if #activeEntries == 0 then
            setStatus("Turn ON at least 1 item & set a valid price (> 0)...", Theme.Warning)
            if not waitWithCancel(LIST_DELAY_SECONDS) then break end
            continue
        end

        if usedSlots >= maxSlots then
            setStatus(string.format("Booth full (%d/%d slots). Checking again in 5s...", usedSlots, maxSlots), Theme.Warning)
            if not waitWithCancel(LIST_DELAY_SECONDS) then break end
            continue
        end

        local failedUids = {}
        local chosenItem, chosenPrice, chosenUid, chosenAmt

        if isPriorityMode then
            for _, candidate in ipairs(activeEntries) do
                local uid, chunk = findNextChunkForEntry(candidate.entry, listedByUid, failedUids)
                if uid and chunk > 0 then
                    chosenItem = candidate.entry
                    chosenPrice = candidate.price
                    chosenUid = uid
                    chosenAmt = chunk
                    break
                end
            end
        else
            local count = #activeEntries
            if roundRobinIndex > count then roundRobinIndex = 1 end

            for offset = 0, count - 1 do
                local idx = ((roundRobinIndex - 1 + offset) % count) + 1
                local candidate = activeEntries[idx]
                local uid, chunk = findNextChunkForEntry(candidate.entry, listedByUid, failedUids)
                if uid and chunk > 0 then
                    chosenItem = candidate.entry
                    chosenPrice = candidate.price
                    chosenUid = uid
                    chosenAmt = chunk
                    roundRobinIndex = (idx % count) + 1
                    break
                end
            end
        end

        pruneZeroInventoryItems()

        if not chosenUid or chosenAmt <= 0 then
            setStatus("All enabled items are listed! Rechecking in 5s...", Theme.Success)
            if not waitWithCancel(LIST_DELAY_SECONDS) then break end
            continue
        end

        setStatus(
            string.format("Listing %s %s @ %s...", formatNumber(chosenAmt), chosenItem.displayName, formatNumber(chosenPrice)),
            Theme.Warning
        )

        -- Exact Cobalt remote call: game:GetService("ReplicatedStorage").Network.Booths_CreateListing:InvokeServer(uid, price, amount)
        local ok, result, serverMsg = pcall(function()
            return game:GetService("ReplicatedStorage").Network.Booths_CreateListing:InvokeServer(
                tostring(chosenUid),
                tonumber(chosenPrice),
                tonumber(chosenAmt)
            )
        end)

        if ok and result ~= false then
            listedByUid[chosenUid] = (listedByUid[chosenUid] or 0) + chosenAmt
            pruneZeroInventoryItems()
            local newUsed, newMax = getBoothStatus()
            boothCapLbl.Text = string.format("%d/%d slots", newUsed, newMax)
            setStatus(
                string.format("Listed %s %s @ %s • Waiting 5s...", formatNumber(chosenAmt), chosenItem.displayName, formatNumber(chosenPrice)),
                Theme.Success
            )
        else
            local reason = tostring(serverMsg or result or "Unknown error")
            warn(string.format(
                "[Booth Auto-Lister] Booths_CreateListing failed | UID=%s | Price=%s | Amt=%s | Reason=%s",
                tostring(chosenUid), tostring(chosenPrice), tostring(chosenAmt), reason
            ))
            setStatus("Rejected: " .. reason .. " • Retrying in 5s...", Theme.Danger)
        end

        if not waitWithCancel(LIST_DELAY_SECONDS) then break end
    end
end

local function clearAllBoothListings()
    if isClearingBooth then return end

    if not RemoveListingRemote and not (type(BoothCmds) == "table" and type(BoothCmds.RemoveListing) == "function") then
        setStatus("Could not find Booths_RemoveListing remote.", Theme.Danger)
        return
    end

    if isAutoListing then
        setAutoListState(false)
    end

    local _, maxSlots, _, activeListingIds = getBoothStatus()
    if #activeListingIds == 0 then
        boothCapLbl.Text = string.format("0/%d slots", maxSlots)
        setStatus("Booth has no active listings to clear.", Theme.TextSub)
        return
    end

    isClearingBooth = true
    clearBoothBtn.Text = "Clearing..."

    local cleared = 0
    local failed = 0

    for idx, listingId in ipairs(activeListingIds) do
        setStatus(string.format("Removing booth listing %d/%d...", idx, #activeListingIds), Theme.Warning)

        local ok, res = pcall(function()
            if RemoveListingRemote then
                return RemoveListingRemote:InvokeServer(listingId)
            else
                return BoothCmds.RemoveListing(listingId)
            end
        end)

        if ok and res ~= false then
            cleared += 1
        else
            failed += 1
        end

        if idx < #activeListingIds then
            task.wait(0.25)
        end
    end

    scanAndCacheInventory()
    pruneZeroInventoryItems()
    refreshQueueOrderVisuals()
    renderMatchingOptions(true)

    local newUsed, newMax = getBoothStatus()
    boothCapLbl.Text = string.format("%d/%d slots", newUsed, newMax)

    if failed == 0 then
        setStatus(string.format("Cleared %d booth listing(s).", cleared), Theme.Success)
    else
        setStatus(string.format("Cleared %d listing(s), %d failed.", cleared, failed), Theme.Warning)
    end

    clearBoothBtn.Text = "Clear Booth"
    isClearingBooth = false
end

----------------------------------------------------------------
-- 9. WIRE UP SWITCHES, SEARCH & INITIAL SCAN
----------------------------------------------------------------
connectTap(modeSwitchBtn, function()
    isPriorityMode = not isPriorityMode
    setModeSwitchVisual(isPriorityMode)
    if isPriorityMode then
        modeTitleLbl.Text = "Order Mode: Priority (Top → Down)"
        modeDescLbl.Text = "Lists #1 item completely before moving down"
    else
        modeTitleLbl.Text = "Order Mode: Alternate (Top → Bottom)"
        modeDescLbl.Text = "Alternates 1 slot (up to 50k) per item in order"
    end
end)

connectTap(masterSwitchBtn, function()
    local nextState = not isAutoListing
    setAutoListState(nextState)
    if nextState then
        task.spawn(runAutoListLoop)
    else
        setStatus("Auto-list stopped.", Theme.TextSub)
    end
end)

connectTap(clearBoothBtn, function()
    task.spawn(clearAllBoothListings)
end)

searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    renderMatchingOptions(false)
end)

searchBox.FocusLost:Connect(function()
    renderMatchingOptions(true)
end)

task.spawn(function()
    while gui.Parent do
        if searchBox:IsFocused() then
            renderMatchingOptions(false)
        end
        task.wait(0.15)
    end
end)

connectTap(rescanBtn, function()
    local ok, count = scanAndCacheInventory()
    pruneZeroInventoryItems()
    local used, maxSlots = getBoothStatus()
    boothCapLbl.Text = string.format("%d/%d slots", used, maxSlots)
    renderMatchingOptions(true)
    if ok then
        setStatus(string.format("Rescanned %d unique item IDs.", count), Theme.Success)
    else
        setStatus("Could not read Save.Get().Inventory", Theme.Danger)
    end
end)

connectTap(searchBtn, addTopFilteredMatch)

connectTap(minBtn, function()
    window.Visible = false
    reopenBtn.Visible = true
    clampPillPosition()
end)

connectTap(closeBtn, function()
    isAutoListing = false
    gui:Destroy()
end)

-- Initial inventory ID + UID scan & booth slot cap check on execution
task.spawn(function()
    local ok, count = false, 0
    for _ = 1, 5 do
        ok, count = scanAndCacheInventory()
        if ok and count > 0 then break end
        task.wait(0.5)
    end

    local used, maxSlots = getBoothStatus()
    boothCapLbl.Text = string.format("%d/%d slots", used, maxSlots)
    renderMatchingOptions(true)

    if ok then
        setStatus(string.format("Ready • Scanned %d item IDs (Cap: %d slots).", count, maxSlots), Theme.Success)
    else
        setStatus("Failed to read Save.Get().Inventory", Theme.Danger)
    end
end)

if not game:IsLoaded() then game.Loaded:Wait() end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
repeat task.wait(0.5) until LocalPlayer

local PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 15)
if not PlayerGui then
    warn("[Mail Splitter] Failed to locate PlayerGui.")
    return
end

----------------------------------------------------------------
-- 0. CLEAN UP ANY PREVIOUS UI INSTANCE
----------------------------------------------------------------
local UI_NAME = "PS99_MailSplitter_UI"
local function destroyOldUI(parent)
    if not parent then return end
    pcall(function()
        for _, child in ipairs(parent:GetChildren()) do
            if child.Name == UI_NAME then
                child:Destroy()
            end
        end
    end)
end

destroyOldUI(PlayerGui)
destroyOldUI(gethui and gethui())
pcall(function() destroyOldUI(game:GetService("CoreGui")) end)

----------------------------------------------------------------
-- 1. PS99 SAVE MODULE
----------------------------------------------------------------
local Library = ReplicatedStorage:WaitForChild("Library", 15)
local Client = Library and Library:WaitForChild("Client", 15)
if not Client then
    warn("[Mail Splitter] Failed to locate Client Library.")
    return
end

local Save
for _ = 1, 10 do
    pcall(function()
        Save = require(Client:WaitForChild("Save", 5))
    end)
    if Save then break end
    task.wait(1)
end

if not Save then
    warn("[Mail Splitter] Failed to load Save module.")
    return
end

----------------------------------------------------------------
-- 2. HELPERS & INVENTORY ID CACHE
----------------------------------------------------------------
local cachedInventory = {} -- { id, displayName, tier, category, total, normId, compactId }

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

local function normalizeText(str)
    return tostring(str or "")
        :gsub("^%s+", "")
        :gsub("%s+$", "")
        :gsub("ñ", "n")
        :gsub("Ñ", "n")
        :lower()
end

-- In Currency category, allow Diamonds only (exclude Coins and other currencies)
local function isAllowedInventoryItem(catName, itemId)
    local normCat = normalizeText(catName)
    if normCat == "currency" or normCat == "currencies" then
        local normId = normalizeText(itemId)
        return normId == "diamonds" or normId == "diamond"
    end
    return true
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

local function scanAndCacheInventory()
    local inv = getInventoryTable()
    if not inv then
        return false, 0
    end

    local grouped = {}

    for catName, cat in pairs(inv) do
        if type(cat) == "table" then
            for _, item in pairs(cat) do
                if type(item) == "table" and type(item.id) == "string" and item.id ~= "" then
                    local rawId = item.id
                    if isAllowedInventoryItem(catName, rawId) then
                        local amt = tonumber(item._am) or 1
                        if amt > 0 then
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
                                    normId = normDisp,
                                    compactId = normDisp:gsub("%s+", ""),
                                }
                                grouped[key] = entry
                            end
                            entry.total += amt
                        end
                    end
                end
            end
        end
    end

    local list = {}
    for _, entry in pairs(grouped) do
        list[#list + 1] = entry
    end

    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.displayName < b.displayName
    end)

    cachedInventory = list
    return true, #list
end

-- Returns matches ONLY when a non-empty search query is entered
local function filterCachedOptions(query, maxResults)
    local needles = getSearchNeedles(query)
    if #needles == 0 then
        return {}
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
    local limit = math.min(#scored, maxResults or 10)
    for i = 1, limit do
        results[i] = scored[i].item
    end
    return results
end

local function getLiveStacks(category, itemId, tier)
    if not isAllowedInventoryItem(category, itemId) then
        return {}, 0
    end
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

----------------------------------------------------------------
-- 3. THEME & COMPACT CENTERED WINDOW (IN PLAYERGUI)
----------------------------------------------------------------
local Theme = {
    WindowBg  = Color3.fromRGB(16, 17, 21),
    TopbarBg  = Color3.fromRGB(20, 22, 27),
    CardBg    = Color3.fromRGB(25, 28, 35),
    ChipBg    = Color3.fromRGB(32, 37, 47),
    ResultBg  = Color3.fromRGB(22, 26, 34),
    InputBg   = Color3.fromRGB(18, 20, 25),
    Border    = Color3.fromRGB(44, 49, 60),
    Accent    = Color3.fromRGB(59, 130, 246),
    Success   = Color3.fromRGB(52, 211, 153),
    Warning   = Color3.fromRGB(251, 191, 36),
    Danger    = Color3.fromRGB(248, 113, 113),
    TextMain  = Color3.fromRGB(238, 241, 246),
    TextSub   = Color3.fromRGB(145, 153, 168),
}

local gui = Instance.new("ScreenGui")
gui.Name = UI_NAME
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 120
gui.Parent = PlayerGui

local TOPBAR_H = 32
local FOOTER_H = 56
local currentWinWidth = 440
local currentCols = 2

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.Position = UDim2.new(0.5, 0, 0.5, 0)
window.Size = UDim2.new(0, 440, 0, 290)
window.BackgroundColor3 = Theme.WindowBg
window.BorderSizePixel = 0
window.ClipsDescendants = true
window.Parent = gui
Instance.new("UICorner", window).CornerRadius = UDim.new(0, 10)
local winStroke = Instance.new("UIStroke", window)
winStroke.Color = Theme.Border
winStroke.Thickness = 1

local reopenBtn = Instance.new("TextButton")
reopenBtn.AnchorPoint = Vector2.new(0.5, 0)
reopenBtn.Position = UDim2.new(0.5, 0, 0, 12)
reopenBtn.Size = UDim2.new(0, 126, 0, 28)
reopenBtn.BackgroundColor3 = Theme.TopbarBg
reopenBtn.Font = Enum.Font.GothamBold
reopenBtn.Text = "Mail Splitter"
reopenBtn.TextColor3 = Theme.TextMain
reopenBtn.TextSize = 12
reopenBtn.Visible = false
reopenBtn.Parent = gui
Instance.new("UICorner", reopenBtn).CornerRadius = UDim.new(0, 14)
local reopenStroke = Instance.new("UIStroke", reopenBtn)
reopenStroke.Color = Theme.Accent
reopenStroke.Thickness = 1.2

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
titleLbl.Text = "PS99 Mail Splitter"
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
            if delta.Magnitude > 6 then
                moved = true
            end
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
-- 4. SCROLLABLE BODY + FIXED BOTTOM MAIL FOOTER
----------------------------------------------------------------
local scrollBody = Instance.new("ScrollingFrame")
scrollBody.Position = UDim2.new(0, 0, 0, TOPBAR_H)
scrollBody.Size = UDim2.new(1, 0, 1, -(TOPBAR_H + FOOTER_H))
scrollBody.BackgroundTransparency = 1
scrollBody.BorderSizePixel = 0
scrollBody.ScrollBarThickness = 4
scrollBody.ScrollBarImageColor3 = Theme.Accent
scrollBody.ScrollingDirection = Enum.ScrollingDirection.Y
scrollBody.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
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

-- Never overwrites CanvasPosition; only updates CanvasSize when height actually changes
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
    local newCanvasH = math.max(totalH, layoutH)

    if math.abs(scrollBody.CanvasSize.Y.Offset - newCanvasH) > 1 then
        scrollBody.CanvasSize = UDim2.new(0, 0, 0, newCanvasH)
    end
end
bodyLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(syncCanvasSize)

local function scrollToBottom()
    syncCanvasSize()
    local viewH = scrollBody.AbsoluteWindowSize.Y
    local canvasH = scrollBody.CanvasSize.Y.Offset
    if canvasH > viewH and viewH > 0 then
        scrollBody.CanvasPosition = Vector2.new(0, canvasH - viewH)
    end
end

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
statusLbl.Size = UDim2.new(1, -20, 0, 14)
statusLbl.BackgroundTransparency = 1
statusLbl.Font = Enum.Font.GothamMedium
statusLbl.Text = "Status: Scanning inventory..."
statusLbl.TextColor3 = Theme.TextSub
statusLbl.TextSize = 10
statusLbl.TextTruncate = Enum.TextTruncate.AtEnd
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Parent = footer

local mailBtn = Instance.new("TextButton")
mailBtn.Position = UDim2.new(0, 10, 0, 20)
mailBtn.Size = UDim2.new(1, -20, 0, 30)
mailBtn.BackgroundColor3 = Theme.ChipBg
mailBtn.BackgroundTransparency = 0.35
mailBtn.Font = Enum.Font.GothamBold
mailBtn.Text = "MAIL (Add User)"
mailBtn.TextColor3 = Theme.TextSub
mailBtn.TextSize = 12
mailBtn.Active = true
mailBtn.AutoButtonColor = false
mailBtn.Parent = footer
Instance.new("UICorner", mailBtn).CornerRadius = UDim.new(0, 7)

----------------------------------------------------------------
-- 5. USERNAMES SECTION
----------------------------------------------------------------
local userHeader = Instance.new("TextLabel")
userHeader.LayoutOrder = 1
userHeader.Size = UDim2.new(1, 0, 0, 16)
userHeader.BackgroundTransparency = 1
userHeader.Font = Enum.Font.GothamBold
userHeader.Text = "Usernames"
userHeader.TextColor3 = Theme.TextMain
userHeader.TextSize = 12
userHeader.TextXAlignment = Enum.TextXAlignment.Left
userHeader.Parent = scrollBody

local userInputRow = Instance.new("Frame")
userInputRow.LayoutOrder = 2
userInputRow.Size = UDim2.new(1, 0, 0, 30)
userInputRow.BackgroundColor3 = Theme.CardBg
userInputRow.BorderSizePixel = 0
userInputRow.Parent = scrollBody
Instance.new("UICorner", userInputRow).CornerRadius = UDim.new(0, 7)
local uRowStroke = Instance.new("UIStroke", userInputRow)
uRowStroke.Color = Theme.Border
uRowStroke.Thickness = 1

local userBox = Instance.new("TextBox")
userBox.Position = UDim2.new(0, 8, 0, 0)
userBox.Size = UDim2.new(1, -54, 1, 0)
userBox.BackgroundTransparency = 1
userBox.ClearTextOnFocus = false
userBox.Font = Enum.Font.GothamMedium
userBox.PlaceholderText = "Enter username..."
userBox.PlaceholderColor3 = Theme.TextSub
userBox.Text = ""
userBox.TextColor3 = Theme.TextMain
userBox.TextSize = 12
userBox.TextXAlignment = Enum.TextXAlignment.Left
userBox.Parent = userInputRow

local addUserBtn = Instance.new("TextButton")
addUserBtn.Position = UDim2.new(1, -42, 0.5, -11)
addUserBtn.Size = UDim2.new(0, 36, 0, 22)
addUserBtn.BackgroundColor3 = Theme.Accent
addUserBtn.Font = Enum.Font.GothamBold
addUserBtn.Text = "Add"
addUserBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
addUserBtn.TextSize = 11
addUserBtn.ZIndex = 2
addUserBtn.Parent = userInputRow
Instance.new("UICorner", addUserBtn).CornerRadius = UDim.new(0, 5)

local recipientsHolder = Instance.new("Frame")
recipientsHolder.LayoutOrder = 3
recipientsHolder.Size = UDim2.new(1, 0, 0, 0)
recipientsHolder.Visible = false
recipientsHolder.BackgroundTransparency = 1
recipientsHolder.Parent = scrollBody

local recipientGrid = Instance.new("UIGridLayout", recipientsHolder)
recipientGrid.SortOrder = Enum.SortOrder.LayoutOrder
recipientGrid.CellSize = UDim2.new(0.485, 0, 0, 26)
recipientGrid.CellPadding = UDim2.new(0.03, 0, 0, 5)

----------------------------------------------------------------
-- 6. INVENTORY SECTION (Cached ID Autocomplete + Queued Items)
----------------------------------------------------------------
local divider = Instance.new("Frame")
divider.LayoutOrder = 4
divider.Size = UDim2.new(1, 0, 0, 1)
divider.BackgroundColor3 = Theme.Border
divider.BorderSizePixel = 0
divider.Parent = scrollBody

local invHeader = Instance.new("TextLabel")
invHeader.LayoutOrder = 5
invHeader.Size = UDim2.new(1, 0, 0, 16)
invHeader.BackgroundTransparency = 1
invHeader.Font = Enum.Font.GothamBold
invHeader.Text = "Inventory"
invHeader.TextColor3 = Theme.TextMain
invHeader.TextSize = 12
invHeader.TextXAlignment = Enum.TextXAlignment.Left
invHeader.Parent = scrollBody

local searchRow = Instance.new("Frame")
searchRow.LayoutOrder = 6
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
searchBox.PlaceholderText = "Type item name to search..."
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

local resultsHolder = Instance.new("Frame")
resultsHolder.LayoutOrder = 7
resultsHolder.Size = UDim2.new(1, 0, 0, 0)
resultsHolder.Visible = false
resultsHolder.BackgroundTransparency = 1
resultsHolder.Parent = scrollBody

local resultsLayout = Instance.new("UIListLayout", resultsHolder)
resultsLayout.SortOrder = Enum.SortOrder.LayoutOrder
resultsLayout.Padding = UDim.new(0, 4)

local hintLbl = Instance.new("TextLabel")
hintLbl.LayoutOrder = 8
hintLbl.Size = UDim2.new(1, 0, 0, 14)
hintLbl.BackgroundTransparency = 1
hintLbl.Font = Enum.Font.Gotham
hintLbl.Text = "Auto-scans every 1s • Type ALL to mail all • Remainder stays"
hintLbl.TextColor3 = Theme.TextSub
hintLbl.TextSize = 10
hintLbl.TextTruncate = Enum.TextTruncate.AtEnd
hintLbl.TextXAlignment = Enum.TextXAlignment.Left
hintLbl.Parent = scrollBody

local itemsHolder = Instance.new("Frame")
itemsHolder.LayoutOrder = 9
itemsHolder.Size = UDim2.new(1, 0, 0, 0)
itemsHolder.Visible = false
itemsHolder.BackgroundTransparency = 1
itemsHolder.Parent = scrollBody

local itemsLayout = Instance.new("UIListLayout", itemsHolder)
itemsLayout.SortOrder = Enum.SortOrder.LayoutOrder
itemsLayout.Padding = UDim.new(0, 6)

----------------------------------------------------------------
-- 7. DIRECT HEIGHT SYNC & RESPONSIVE SIZING ENGINE
----------------------------------------------------------------
local recipients = {}
local queuedItems = {}
local isMailing = false

local function isAnyTextBoxFocused()
    if userBox:IsFocused() or searchBox:IsFocused() then
        return true
    end
    for _, entry in ipairs(queuedItems) do
        if entry.amtBox and entry.amtBox:IsFocused() then
            return true
        end
    end
    return false
end

local function syncRecipientsHeight()
    local count = #recipients
    if count == 0 then
        recipientsHolder.Size = UDim2.new(1, 0, 0, 0)
        recipientsHolder.Visible = false
    else
        local rows = math.ceil(count / currentCols)
        local h = rows * 26 + math.max(0, rows - 1) * 5
        recipientsHolder.Size = UDim2.new(1, 0, 0, h)
        recipientsHolder.Visible = true
    end
    syncCanvasSize()
end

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
        local h = count * 46 + math.max(0, count - 1) * 6
        itemsHolder.Size = UDim2.new(1, 0, 0, h)
        itemsHolder.Visible = true
    end
    syncCanvasSize()
end

local function applyItemRowResponsiveness(entry, winWidth)
    local compact = winWidth < 380
    local boxW = compact and 78 or 104
    local rightReserved = boxW + 40

    entry.nameLbl.Size = UDim2.new(1, -rightReserved, 0, 15)
    entry.totalLbl.Size = UDim2.new(1, -rightReserved, 0, 13)
    entry.splitLbl.Size = UDim2.new(1, -rightReserved, 0, 12)

    entry.amtBox.Position = UDim2.new(1, -(boxW + 32), 0.5, -12)
    entry.amtBox.Size = UDim2.new(0, boxW, 0, 24)
    entry.amtBox.TextSize = compact and 10 or 11
end

local function updateResponsiveLayout()
    -- Skip resizing while mobile soft keyboard is open so ScrollingFrame doesn't squish & scroll up
    if isAnyTextBoxFocused() then
        return
    end

    local vp = getViewportSize()

    local targetW = math.clamp(math.floor(vp.X * 0.68), 235, 460)
    local targetH = math.clamp(math.floor(vp.Y * 0.64), 195, 300)
    currentWinWidth = targetW
    window.Size = UDim2.new(0, targetW, 0, targetH)

    if targetW >= 420 then
        currentCols = 3
        recipientGrid.CellSize = UDim2.new(0.32, 0, 0, 26)
        recipientGrid.CellPadding = UDim2.new(0.02, 0, 0, 5)
    elseif targetW >= 290 then
        currentCols = 2
        recipientGrid.CellSize = UDim2.new(0.485, 0, 0, 26)
        recipientGrid.CellPadding = UDim2.new(0.03, 0, 0, 5)
    else
        currentCols = 1
        recipientGrid.CellSize = UDim2.new(1, 0, 0, 26)
        recipientGrid.CellPadding = UDim2.new(0, 0, 0, 5)
    end

    for _, entry in ipairs(queuedItems) do
        applyItemRowResponsiveness(entry, targetW)
    end

    syncRecipientsHeight()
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
-- 8. STATE MANAGEMENT & MAIL LOCK
----------------------------------------------------------------
local function setStatus(msg, color)
    statusLbl.Text = "Status: " .. msg
    statusLbl.TextColor3 = color or Theme.TextSub
end

local function resolveMailAmount(rawText, totalInInv)
    local trimmed = tostring(rawText or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub(",", "")
    if trimmed:lower() == "all" then
        return totalInInv
    end
    local num = math.floor(tonumber(trimmed) or 0)
    if num <= 0 then return 0 end
    return math.min(num, totalInInv)
end

-- Returns nil ONLY when ready to mail; otherwise returns lock label
local function getMailLockReason()
    if isMailing then
        return "MAILING..."
    end
    local userCount = #recipients
    if userCount == 0 then
        return "MAIL (Add User)"
    end
    if #queuedItems == 0 then
        return "MAIL (Add Item)"
    end
    for _, entry in ipairs(queuedItems) do
        local toMail = resolveMailAmount(entry.amtBox.Text, entry.total)
        if toMail <= 0 then
            return "MAIL (Enter Qty)"
        end
        if math.floor(toMail / userCount) <= 0 then
            return "MAIL (Qty Too Low)"
        end
    end
    return nil
end

local function updateMailButtonState()
    local lockReason = getMailLockReason()
    local ready = (lockReason == nil)

    mailBtn.Active = true
    mailBtn.AutoButtonColor = ready

    if ready then
        mailBtn.Text = "MAIL"
        mailBtn.TextSize = 13
        mailBtn.BackgroundColor3 = Theme.Accent
        mailBtn.BackgroundTransparency = 0
        mailBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    else
        mailBtn.Text = lockReason
        mailBtn.TextSize = 12
        mailBtn.BackgroundColor3 = Theme.ChipBg
        mailBtn.BackgroundTransparency = 0.35
        mailBtn.TextColor3 = Theme.TextSub
    end
end

local function refreshAllSplitPreviews()
    local userCount = #recipients
    for _, entry in ipairs(queuedItems) do
        entry.totalLbl.Text = string.format("In Inv: %s (%s)", formatNumber(entry.total), entry.category)
        local toMail = resolveMailAmount(entry.amtBox.Text, entry.total)

        if userCount == 0 then
            entry.splitLbl.Text = string.format("To Mail: %s • Add users above", formatNumber(toMail))
            entry.splitLbl.TextColor3 = Theme.TextSub
        elseif toMail <= 0 then
            entry.splitLbl.Text = "Enter amount or ALL"
            entry.splitLbl.TextColor3 = Theme.Warning
        else
            local perUser = math.floor(toMail / userCount)
            local kept = entry.total - (perUser * userCount)
            if perUser <= 0 then
                entry.splitLbl.Text = string.format("Too low for %d users (Kept: %s)", userCount, formatNumber(entry.total))
                entry.splitLbl.TextColor3 = Theme.Danger
            else
                entry.splitLbl.Text = string.format(
                    "%d users -> %s each | Kept: %s",
                    userCount, formatNumber(perUser), formatNumber(kept)
                )
                entry.splitLbl.TextColor3 = Theme.Success
            end
        end
    end
    updateMailButtonState()
end

local function rebuildRecipientChips()
    for _, child in ipairs(recipientsHolder:GetChildren()) do
        if child:IsA("GuiObject") then
            child:Destroy()
        end
    end

    for idx, username in ipairs(recipients) do
        local chip = Instance.new("TextButton")
        chip.LayoutOrder = idx
        chip.BackgroundColor3 = Theme.ChipBg
        chip.Font = Enum.Font.GothamMedium
        chip.Text = username .. "  X"
        chip.TextColor3 = Theme.TextMain
        chip.TextSize = 11
        chip.TextTruncate = Enum.TextTruncate.AtEnd
        chip.Parent = recipientsHolder
        Instance.new("UICorner", chip).CornerRadius = UDim.new(0, 5)
        local cStroke = Instance.new("UIStroke", chip)
        cStroke.Color = Theme.Border
        cStroke.Thickness = 1

        connectTap(chip, function()
            if isMailing then return end
            table.remove(recipients, idx)
            rebuildRecipientChips()
            refreshAllSplitPreviews()
            setStatus("Removed " .. username, Theme.TextSub)
        end)
    end

    syncRecipientsHeight()
    refreshAllSplitPreviews()
end

local function addRecipient(rawName)
    if isMailing then return end
    local clean = tostring(rawName or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if clean == "" then return end

    local key = clean:lower()
    if key == LocalPlayer.Name:lower() then
        setStatus("Cannot add your own username.", Theme.Warning)
        return
    end

    for _, existing in ipairs(recipients) do
        if existing:lower() == key then
            setStatus(clean .. " is already in the list.", Theme.Warning)
            userBox.Text = ""
            return
        end
    end

    recipients[#recipients + 1] = clean
    userBox.Text = ""
    rebuildRecipientChips()
    setStatus("Added recipient: " .. clean, Theme.Success)
end

local renderMatchingOptions
local lastRenderedQuery = nil
local lastRenderedFingerprint = nil

local function addQueuedItem(found)
    if isMailing or not found then return end
    if not isAllowedInventoryItem(found.category, found.id) then return end

    searchBox.Text = ""
    lastRenderedQuery = nil
    lastRenderedFingerprint = nil

    for _, existing in ipairs(queuedItems) do
        if existing.id == found.id and existing.category == found.category and existing.tier == found.tier then
            existing.total = found.total
            refreshAllSplitPreviews()
            renderMatchingOptions(true)
            setStatus("Updated " .. found.displayName .. " (" .. formatNumber(found.total) .. " in inv).", Theme.Success)
            scrollToBottom()
            return
        end
    end

    local row = Instance.new("Frame")
    row.LayoutOrder = #queuedItems + 1
    row.Size = UDim2.new(1, 0, 0, 46)
    row.BackgroundColor3 = Theme.CardBg
    row.BorderSizePixel = 0
    row.Parent = itemsHolder
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 7)
    local rStroke = Instance.new("UIStroke", row)
    rStroke.Color = Theme.Border
    rStroke.Thickness = 1

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Position = UDim2.new(0, 8, 0, 4)
    nameLbl.Size = UDim2.new(1, -144, 0, 15)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.Text = found.displayName
    nameLbl.TextColor3 = Theme.TextMain
    nameLbl.TextSize = 12
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.Parent = row

    local totalLbl = Instance.new("TextLabel")
    totalLbl.Position = UDim2.new(0, 8, 0, 19)
    totalLbl.Size = UDim2.new(1, -144, 0, 13)
    totalLbl.BackgroundTransparency = 1
    totalLbl.Font = Enum.Font.GothamMedium
    totalLbl.Text = string.format("In Inv: %s (%s)", formatNumber(found.total), found.category)
    totalLbl.TextColor3 = Theme.Accent
    totalLbl.TextSize = 10
    totalLbl.TextTruncate = Enum.TextTruncate.AtEnd
    totalLbl.TextXAlignment = Enum.TextXAlignment.Left
    totalLbl.Parent = row

    local splitLbl = Instance.new("TextLabel")
    splitLbl.Position = UDim2.new(0, 8, 0, 31)
    splitLbl.Size = UDim2.new(1, -144, 0, 12)
    splitLbl.BackgroundTransparency = 1
    splitLbl.Font = Enum.Font.Gotham
    splitLbl.Text = ""
    splitLbl.TextColor3 = Theme.TextSub
    splitLbl.TextSize = 9
    splitLbl.TextTruncate = Enum.TextTruncate.AtEnd
    splitLbl.TextXAlignment = Enum.TextXAlignment.Left
    splitLbl.Parent = row

    local amtBox = Instance.new("TextBox")
    amtBox.Position = UDim2.new(1, -136, 0.5, -12)
    amtBox.Size = UDim2.new(0, 104, 0, 24)
    amtBox.BackgroundColor3 = Theme.InputBg
    amtBox.BorderSizePixel = 0
    amtBox.ClearTextOnFocus = false
    amtBox.Font = Enum.Font.GothamBold
    amtBox.PlaceholderText = "Amount / ALL"
    amtBox.PlaceholderColor3 = Theme.TextSub
    amtBox.Text = ""
    amtBox.TextColor3 = Theme.TextMain
    amtBox.TextSize = 11
    amtBox.Parent = row
    Instance.new("UICorner", amtBox).CornerRadius = UDim.new(0, 5)
    local aStroke = Instance.new("UIStroke", amtBox)
    aStroke.Color = Theme.Border
    aStroke.Thickness = 1

    local removeBtn = Instance.new("TextButton")
    removeBtn.Position = UDim2.new(1, -28, 0.5, -10)
    removeBtn.Size = UDim2.new(0, 22, 0, 20)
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
        rowFrame = row,
        nameLbl = nameLbl,
        totalLbl = totalLbl,
        splitLbl = splitLbl,
        amtBox = amtBox,
        lastAmtText = "",
        isAllMode = false,
    }
    queuedItems[#queuedItems + 1] = entry
    applyItemRowResponsiveness(entry, currentWinWidth)

    amtBox.FocusLost:Connect(function()
        local raw = amtBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):gsub(",", "")
        if raw:lower() == "all" then
            entry.isAllMode = true
            amtBox.Text = tostring(entry.total)
        elseif raw ~= "" then
            entry.isAllMode = false
            local n = math.floor(tonumber(raw) or 0)
            if n > entry.total then
                amtBox.Text = tostring(entry.total)
            elseif n > 0 then
                amtBox.Text = tostring(n)
            end
        else
            entry.isAllMode = false
        end
        entry.lastAmtText = amtBox.Text
        refreshAllSplitPreviews()
    end)

    amtBox:GetPropertyChangedSignal("Text"):Connect(function()
        local trimmed = amtBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if trimmed == "all" then
            entry.isAllMode = true
        elseif trimmed == "" then
            entry.isAllMode = false
        end
        entry.lastAmtText = amtBox.Text
        refreshAllSplitPreviews()
    end)

    connectTap(removeBtn, function()
        if isMailing then return end
        for i, item in ipairs(queuedItems) do
            if item == entry then
                table.remove(queuedItems, i)
                break
            end
        end
        row:Destroy()
        syncItemsHeight()
        refreshAllSplitPreviews()
        renderMatchingOptions(true)
    end)

    syncItemsHeight()
    refreshAllSplitPreviews()
    renderMatchingOptions(true)
    setStatus("Added " .. found.displayName .. " (" .. formatNumber(found.total) .. " in inv).", Theme.Success)
    scrollToBottom()
end

renderMatchingOptions = function(force)
    local rawText = searchBox.Text
    local normQuery = normalizeText(rawText)

    -- Hide suggestions completely when nothing is typed
    if normQuery == "" then
        if not force and lastRenderedQuery == "" and not resultsHolder.Visible then
            return
        end
        lastRenderedQuery = ""
        lastRenderedFingerprint = ""

        for _, child in ipairs(resultsHolder:GetChildren()) do
            if child:IsA("GuiObject") then
                child:Destroy()
            end
        end
        syncResultsHeight(0, 25)
        return
    end

    local options = filterCachedOptions(rawText, 10)
    local fpParts = { normQuery, tostring(#cachedInventory) }
    for _, opt in ipairs(options) do
        fpParts[#fpParts + 1] = opt.category .. ":" .. opt.displayName .. ":" .. tostring(opt.total)
    end
    local fingerprint = table.concat(fpParts, "|")

    if not force and normQuery == lastRenderedQuery and fingerprint == lastRenderedFingerprint then
        return
    end
    lastRenderedQuery = normQuery
    lastRenderedFingerprint = fingerprint

    local oldChildren = {}
    for _, child in ipairs(resultsHolder:GetChildren()) do
        if child:IsA("GuiObject") then
            oldChildren[#oldChildren + 1] = child
        end
    end

    local newRowCount = 0
    local newRowHeight = 25

    if #cachedInventory == 0 then
        local emptyLbl = Instance.new("TextLabel")
        emptyLbl.LayoutOrder = 1
        emptyLbl.Size = UDim2.new(1, 0, 0, 22)
        emptyLbl.BackgroundColor3 = Theme.ResultBg
        emptyLbl.Font = Enum.Font.Gotham
        emptyLbl.Text = "  No cached inventory IDs (auto-scanning every 1s...)"
        emptyLbl.TextColor3 = Theme.TextSub
        emptyLbl.TextSize = 11
        emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
        emptyLbl.Parent = resultsHolder
        Instance.new("UICorner", emptyLbl).CornerRadius = UDim.new(0, 5)
        newRowCount = 1
        newRowHeight = 22
    elseif #options == 0 then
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
        newRowCount = 1
        newRowHeight = 22
    else
        for idx, match in ipairs(options) do
            local btn = Instance.new("TextButton")
            btn.LayoutOrder = idx
            btn.Size = UDim2.new(1, 0, 0, 25)
            btn.BackgroundColor3 = Theme.ResultBg
            btn.Font = Enum.Font.GothamMedium
            btn.Text = string.format("  + %s  [%s] (%s)", match.displayName, match.category, formatNumber(match.total))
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
        newRowCount = #options
        newRowHeight = 25
    end

    for _, old in ipairs(oldChildren) do
        old:Destroy()
    end

    syncResultsHeight(newRowCount, newRowHeight)
end

local function addTopFilteredMatch()
    if isMailing then return end
    if normalizeText(searchBox.Text) == "" then
        setStatus("Type an item name first.", Theme.Warning)
        return
    end
    local options = filterCachedOptions(searchBox.Text, 1)
    if #options == 0 then
        setStatus("No matching item ID in cache.", Theme.Danger)
        return
    end
    addQueuedItem(options[1])
end

local function syncQueuedItemsWithCache()
    if #queuedItems == 0 then return end
    local lookup = {}
    for _, item in ipairs(cachedInventory) do
        local key = item.category .. "\0" .. item.id .. "\0" .. tostring(item.tier or "")
        lookup[key] = item.total
    end

    local changed = false
    for _, entry in ipairs(queuedItems) do
        local key = entry.category .. "\0" .. entry.id .. "\0" .. tostring(entry.tier or "")
        local liveTotal = lookup[key] or 0
        if entry.total ~= liveTotal then
            entry.total = liveTotal
            if entry.isAllMode and not entry.amtBox:IsFocused() then
                entry.amtBox.Text = tostring(liveTotal)
                entry.lastAmtText = entry.amtBox.Text
            end
            changed = true
        end
    end

    if changed then
        refreshAllSplitPreviews()
    end
end

----------------------------------------------------------------
-- 9. MAIL EXECUTION (EXACT COBALT CODE)
----------------------------------------------------------------
local function executeMail()
    if userBox.Text:gsub("%s+", "") ~= "" then
        addRecipient(userBox.Text)
    end
    for _, entry in ipairs(queuedItems) do
        local raw = entry.amtBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):gsub(",", "")
        if raw:lower() == "all" then
            entry.isAllMode = true
            entry.amtBox.Text = tostring(entry.total)
        end
    end
    refreshAllSplitPreviews()

    local lockReason = getMailLockReason()
    if lockReason ~= nil then
        setStatus("Cannot mail yet: " .. lockReason, Theme.Warning)
        return
    end

    isMailing = true
    updateMailButtonState()

    local Event = game:GetService("ReplicatedStorage").Network.EF_Relay
    local totalPackagesSent = 0
    local failedPackages = 0
    local lastFailReason = nil

    for _, entry in ipairs(queuedItems) do
        local stacks, liveTotal = getLiveStacks(entry.category, entry.id, entry.tier)
        entry.total = liveTotal

        if entry.isAllMode or entry.amtBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):lower() == "all" then
            entry.amtBox.Text = tostring(liveTotal)
        end

        local requestedTotal = resolveMailAmount(entry.amtBox.Text, liveTotal)
        local perUser = math.floor(requestedTotal / #recipients)

        if perUser > 0 then
            for idx, username in ipairs(recipients) do
                local needed = perUser
                local userOk = true

                setStatus(
                    string.format("Mailing %s %s to %s (%d/%d)...", formatNumber(perUser), entry.displayName, username, idx, #recipients),
                    Theme.Warning
                )

                for _, stack in ipairs(stacks) do
                    if needed <= 0 then break end
                    if stack.amt > 0 then
                        local chunk = math.min(needed, stack.amt)

                        -- Exact Cobalt code:
                        local ok, sent, err = pcall(function()
                            return Event:InvokeServer(
                                username,
                                "",
                                entry.category,
                                stack.uid,
                                chunk
                            )
                        end)

                        if ok and sent ~= false and not (type(sent) == "table" and sent[1] == false) then
                            stack.amt -= chunk
                            needed -= chunk
                            task.wait(0.5)
                        else
                            userOk = false
                            if type(sent) == "table" then
                                lastFailReason = tostring(sent[2] or err or "Rejected by server")
                            else
                                lastFailReason = tostring(err or sent or "Rejected by server")
                            end
                            warn(string.format("[Mail Splitter] Failed sending %s to %s: %s", entry.displayName, username, lastFailReason))
                            break
                        end
                    end
                end

                if userOk and needed == 0 then
                    totalPackagesSent += 1
                else
                    failedPackages += 1
                end

                if idx < #recipients then
                    task.wait(0.5)
                end
            end
        end

        local _, afterTotal = getLiveStacks(entry.category, entry.id, entry.tier)
        entry.total = afterTotal
    end

    scanAndCacheInventory()
    syncQueuedItemsWithCache()
    renderMatchingOptions(true)

    if totalPackagesSent == 0 and failedPackages == 0 then
        setStatus("Nothing mailed - check item amounts or recipient count.", Theme.Warning)
    elseif failedPackages == 0 then
        setStatus(
            string.format("Success! Mailed %d deliveries equally across %d users.", totalPackagesSent, #recipients),
            Theme.Success
        )
    else
        setStatus(
            string.format("Sent %d, Failed %d (%s)", totalPackagesSent, failedPackages, lastFailReason or "Unknown"),
            Theme.Danger
        )
    end

    isMailing = false
    refreshAllSplitPreviews()
end

----------------------------------------------------------------
-- 10. WIRE UP BUTTONS, LIVE TYPING & 1-SECOND INVENTORY LOOP
----------------------------------------------------------------
connectTap(addUserBtn, function()
    addRecipient(userBox.Text)
end)

userBox.FocusLost:Connect(function(enterPressed)
    if enterPressed then
        addRecipient(userBox.Text)
    end
end)

searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    renderMatchingOptions(false)
end)

searchBox.FocusLost:Connect(function()
    renderMatchingOptions(true)
end)

-- Fast 0.15s UI input sync for mobile/cloud-phone keyboards
task.spawn(function()
    while gui.Parent do
        if searchBox:IsFocused() then
            renderMatchingOptions(false)
        end
        for _, entry in ipairs(queuedItems) do
            if entry.amtBox.Text ~= entry.lastAmtText then
                entry.lastAmtText = entry.amtBox.Text
                local trimmed = entry.amtBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
                if trimmed == "all" then
                    entry.isAllMode = true
                elseif trimmed == "" then
                    entry.isAllMode = false
                end
                refreshAllSplitPreviews()
            end
        end
        task.wait(0.15)
    end
end)

-- Continuous 1-second inventory scanner
task.spawn(function()
    while gui.Parent do
        if not isMailing then
            local ok, count = scanAndCacheInventory()
            if ok then
                syncQueuedItemsWithCache()
                if normalizeText(searchBox.Text) ~= "" then
                    renderMatchingOptions(false)
                end
                if statusLbl.Text:find("^Status: Scanning") or statusLbl.Text:find("^Status: Live inventory") or statusLbl.Text:find("^Status: Failed to read") then
                    setStatus(string.format("Live inventory: %d unique IDs (1s sync)", count), Theme.Success)
                end
            else
                if statusLbl.Text:find("^Status: Scanning") then
                    setStatus("Waiting for Save.Get().Inventory...", Theme.Warning)
                end
            end
        end
        task.wait(1)
    end
end)

connectTap(rescanBtn, function()
    if isMailing then return end
    local ok, count = scanAndCacheInventory()
    syncQueuedItemsWithCache()
    renderMatchingOptions(true)
    refreshAllSplitPreviews()
    if ok then
        setStatus(string.format("Rescanned %d unique item IDs.", count), Theme.Success)
    else
        setStatus("Could not read Save.Get().Inventory", Theme.Danger)
    end
end)

connectTap(searchBtn, addTopFilteredMatch)

connectTap(mailBtn, function()
    task.spawn(executeMail)
end)

connectTap(minBtn, function()
    window.Visible = false
    reopenBtn.Visible = true
    clampPillPosition()
end)

closeBtn.Activated:Connect(function()
    gui:Destroy()
end)

updateMailButtonState()

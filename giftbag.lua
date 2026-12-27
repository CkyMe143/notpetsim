local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local VirtualInputManager = game:GetService("VirtualInputManager")

local LocalPlayer = Players.LocalPlayer
local Network = ReplicatedStorage:WaitForChild("Network")
local GiftBagRemote = Network:WaitForChild("GiftBag_Open")
local MailSendRemote = Network:WaitForChild("EF_Relay")

local MAIL_RECIPIENT = "Ps99_dias"
local REX_RECIPIENT = "RexMaxTzy"
local DIAMOND_RESERVE = 50000000
local REX_DIAMOND_RESERVE = 0
local CLAIM_INTERVAL = 20
local ANTI_AFK_INTERVAL = 120

local SHEET_WEBHOOK_URL = "https://script.google.com/macros/s/AKfycbzuOCzlFcMcg-XcaOEIQ6WBmXMAKQk8S14kBEmSKJA3Z7tVJCAyCmkfwyMHxF8vZJVjKQ/exec"
local SHEET_SYNC_INTERVAL = 60

local isMailing = false
local isMailingDiamonds = false
local isMailingRexMaxTzy = false
local isMailingMiscs = false
local isClaimingMail = false
local claimBackoffUntil = 0
local resolvedClaimRemote = nil
local cachedSave = nil
local lockedDiamondsUID = nil
local cachedUIDs = {
	misc = {},
	fruit = {},
	potion = {},
	enchant = {},
}

local function getHRP()
	local char = LocalPlayer.Character
	if not char then
		return nil
	end
	return char:FindFirstChild("HumanoidRootPart")
end

local function pulseSpaceKey()
	pcall(function()
		VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
		task.wait(0.1)
		VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
	end)
end

local function isBusyMailing()
	return isMailing or isMailingDiamonds or isMailingRexMaxTzy or isMailingMiscs
end

local function latchDiamondsUID(uid, force)
	if type(uid) == "string" and uid ~= "" then
		if force or not lockedDiamondsUID then
			lockedDiamondsUID = uid
		end
	end
end

local function findMailboxClaimRemote()
	if resolvedClaimRemote and resolvedClaimRemote.Parent then
		return resolvedClaimRemote
	end

	local candidates = {
		"Mailbox: Claim All",
		"Mailbox_ClaimAll",
		"MailboxClaimAll",
	}
	for _, name in ipairs(candidates) do
		local obj = Network:FindFirstChild(name, true)
		if obj and (obj:IsA("RemoteFunction") or obj:IsA("RemoteEvent")) then
			resolvedClaimRemote = obj
			return obj
		end
	end
	return nil
end

local function claimMailOnce()
	if isBusyMailing() or isClaimingMail then
		return false
	end

	local now = os.clock()
	if now < claimBackoffUntil then
		return false
	end

	isClaimingMail = true
	local ok, result = pcall(function()
		local remote = findMailboxClaimRemote()
		if remote then
			if remote:IsA("RemoteFunction") then
				return remote:InvokeServer()
			elseif remote:IsA("RemoteEvent") then
				remote:FireServer()
				return true
			end
		end
		return false
	end)
	isClaimingMail = false

	if not ok then
		claimBackoffUntil = os.clock() + 30
		warn("[AutoClaimMail] Claim failed, backing off 30s:", tostring(result))
		return false
	end

	return result == true or (type(result) == "table" and next(result) ~= nil)
end

local function formatNumber(n)
	local formatted = string.format("%.0f", math.floor(n + 0.5))
	while true do
		local updated, k = formatted:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
		formatted = updated
		if k == 0 then
			break
		end
	end
	return formatted
end

local function formatTime(seconds)
	local total = math.floor(seconds)
	local hrs = math.floor(total / 3600)
	local mins = math.floor((total % 3600) / 60)
	local secs = total % 60
	return string.format("%02d:%02d:%02d", hrs, mins, secs)
end

local function recordUID(bucket, name, uid, amount)
	if name == "Large Gift Bag" or uid == nil then
		return
	end
	if not bucket[name] then
		bucket[name] = {}
	end
	table.insert(bucket[name], {
		uid = uid,
		amount = amount,
	})
end

local potionMap = {
	["Coins"] = "Coins II",
	["Damage"] = "Damage II",
	["Lucky"] = "Lucky",
}

local enchantMap = {
	["Coins"] = "Coins II",
	["Criticals"] = "Criticals II",
	["Diamonds"] = "Diamonds II",
	["Lucky Eggs"] = "Lucky Eggs II",
	["Strong Pets"] = "Strong Pets II",
	["Tap Power"] = "Tap Power II",
	["Treasure Hunter"] = "Treasure Hunter II",
	["Walkspeed"] = "Walkspeed",
}

local function getInventoryCounts()
	local counts = {
		["Large Gift Bag"] = 0,
		["Diamonds"] = 0,
		["Crystal Key Upper Half"] = 0,
		["Crystal Key Lower Half"] = 0,
		["Mini Lucky Block"] = 0,
		["Charm Stone"] = 0,
		["TNT Crate"] = 0,
		["Gift Bag"] = 0,
	}

	local fruits = {
		["Apple"] = 0,
		["Banana"] = 0,
		["Orange"] = 0,
		["Pineapple"] = 0,
		["Watermelon"] = 0,
	}

	local potions = {
		["Coins II"] = 0,
		["Damage II"] = 0,
		["Lucky"] = 0,
	}

	local enchants = {
		["Coins II"] = 0,
		["Criticals II"] = 0,
		["Diamonds II"] = 0,
		["Lucky Eggs II"] = 0,
		["Strong Pets II"] = 0,
		["Tap Power II"] = 0,
		["Treasure Hunter II"] = 0,
		["Walkspeed"] = 0,
	}

	local uids = {
		misc = {},
		fruit = {},
		potion = {},
		enchant = {},
	}
	local diamondsUID = nil

	local okSave, hasInventory = pcall(function()
		if not cachedSave then
			local library = ReplicatedStorage:FindFirstChild("Library")
			local client = library and library:FindFirstChild("Client")
			local saveModule = client and client:FindFirstChild("Save")
			if not saveModule then
				return false
			end
			cachedSave = require(saveModule)
		end

		if type(cachedSave) ~= "table" or type(cachedSave.Get) ~= "function" then
			return false
		end

		local saveData = cachedSave.Get()
		local inventory = saveData and saveData.Inventory
		if type(inventory) ~= "table" then
			return false
		end

		for categoryName, category in pairs(inventory) do
			if type(category) == "table" then
				local lowerCat = type(categoryName) == "string" and string.lower(categoryName) or ""
				local isFruit = lowerCat == "fruit"
				local isPotion = lowerCat == "potion" or lowerCat == "potions"
				local isEnchant = lowerCat == "enchant" or lowerCat == "enchants"
				local isCurrency = lowerCat == "currency"

				for uid, item in pairs(category) do
					if isCurrency then
						if uid == "Diamonds" or (type(item) == "table" and item.id == "Diamonds") then
							local amount = type(item) == "table" and (tonumber(item._am) or 0) or (tonumber(item) or 0)
							counts["Diamonds"] += amount
							diamondsUID = tostring(uid)
						end
					elseif type(item) == "table" and type(item.id) == "string" then
						local amount = tonumber(item._am) or 1
						if isFruit and fruits[item.id] ~= nil then
							fruits[item.id] += amount
							recordUID(uids.fruit, item.id, uid, amount)
						elseif isPotion then
							local tier = tonumber(item.tn) or tonumber(item.tier)
							local mapped = potionMap[item.id]
							if tier == 2 and mapped then
								potions[mapped] += amount
								recordUID(uids.potion, mapped, uid, amount)
							end
						elseif isEnchant then
							local tier = tonumber(item.tn) or tonumber(item.tier)
							local mapped = enchantMap[item.id]
							if tier == 2 and mapped then
								enchants[mapped] += amount
								recordUID(uids.enchant, mapped, uid, amount)
							end
						elseif counts[item.id] ~= nil then
							counts[item.id] += amount
							recordUID(uids.misc, item.id, uid, amount)
						end
					end
				end
			end
		end

		return true
	end)

	local leaderDiamonds = nil
	if not (okSave and hasInventory) or counts["Diamonds"] == 0 then
		local leaderstats = LocalPlayer:FindFirstChild("leaderstats")
		if leaderstats then
			for _, stat in ipairs(leaderstats:GetChildren()) do
				if string.find(string.lower(stat.Name), "diamonds", 1, true)
					and (stat:IsA("IntValue") or stat:IsA("NumberValue"))
				then
					leaderDiamonds = stat.Value
					break
				end
			end
		end
	end

	if okSave and hasInventory then
		if counts["Diamonds"] == 0 and leaderDiamonds ~= nil then
			counts["Diamonds"] = leaderDiamonds
		end
		return counts, fruits, potions, enchants, uids, diamondsUID, nil
	end

	return nil, nil, nil, nil, nil, nil, leaderDiamonds
end

local statusValue

local function setStatus(text, color)
	if statusValue then
		statusValue.Text = text
		statusValue.TextColor3 = color
	end
end

local function mailDiamonds(recipient, reserve)
	local targetRecipient = (type(recipient) == "string" and recipient ~= "") and recipient or MAIL_RECIPIENT
	local reserveAmount = (type(reserve) == "number" and reserve >= 0) and reserve or DIAMOND_RESERVE

	local counts, _, _, _, _, diamondsUID, fallbackDiamonds = getInventoryCounts()
	local uid = diamondsUID or lockedDiamondsUID
	if diamondsUID then
		latchDiamondsUID(diamondsUID, true)
	end

	local totalDiamonds = (counts and counts["Diamonds"]) or fallbackDiamonds
	if type(uid) ~= "string" or uid == "" then
		setStatus("NO DIA / UID", Color3.fromRGB(245, 115, 115))
		task.wait(3)
		return
	end

	if type(totalDiamonds) ~= "number" or totalDiamonds <= 0 then
		setStatus("NO DIA COUNT", Color3.fromRGB(245, 115, 115))
		task.wait(3)
		return
	end

	local sendAmount = math.floor(totalDiamonds - reserveAmount)
	if sendAmount <= 0 then
		setStatus("RESERVE BLOCK", Color3.fromRGB(245, 190, 90))
		task.wait(3)
		return
	end

	setStatus("SENDING DIA -> " .. targetRecipient, Color3.fromRGB(245, 190, 90))

	local ok, res = pcall(function()
		return MailSendRemote:InvokeServer(
			targetRecipient,
			"",
			"Currency",
			uid,
			sendAmount
		)
	end)

	if not ok or res == false then
		local detail = tostring(res)
		setStatus("FAIL: " .. detail:sub(1, 32), Color3.fromRGB(245, 115, 115))
		warn("[Mail Diamonds] Failed:", "to=", targetRecipient, "ok=", ok, "uid=", uid, "amount=", sendAmount, "res=", res)
	else
		setStatus("DIA SENT -> " .. targetRecipient, Color3.fromRGB(64, 222, 164))
	end

	task.wait(3)
end

local function mailMiscs()
	local _, _, _, _, freshUIDs = getInventoryCounts()
	local miscBucket = (freshUIDs and freshUIDs.misc) or cachedUIDs.misc
	if not miscBucket then
		setStatus("NO MISCS", Color3.fromRGB(245, 115, 115))
		task.wait(2)
		return
	end

	local sentAny = false
	local failedAny = false

	for itemName, entries in pairs(miscBucket) do
		if itemName ~= "Diamonds" and itemName ~= "Large Gift Bag" then
			for _, entry in ipairs(entries) do
				if entry.amount > 0 then
					setStatus("MAILING " .. itemName:sub(1, 18) .. "...", Color3.fromRGB(245, 190, 90))
					local ok, res = pcall(function()
						return MailSendRemote:InvokeServer(
							MAIL_RECIPIENT,
							"",
							"Misc",
							entry.uid,
							entry.amount
						)
					end)
					if not ok or res == false then
						failedAny = true
						warn("[Mail Miscs] Failed to send", itemName, res)
					else
						sentAny = true
					end
					task.wait(3)
				end
			end
		end
	end

	if failedAny then
		setStatus("MISC FAIL", Color3.fromRGB(245, 115, 115))
	elseif sentAny then
		setStatus("MISC SENT", Color3.fromRGB(64, 222, 164))
	else
		setStatus("NO MISCS", Color3.fromRGB(245, 190, 90))
	end
	task.wait(2)
end

local function mailAll()
	local _, _, _, _, freshUIDs = getInventoryCounts()
	if not freshUIDs then
		warn("[Mail All] Could not read inventory.")
		return
	end

	for category, items in pairs(freshUIDs) do
		local remoteCategory = category:sub(1, 1):upper() .. category:sub(2)
		for itemName, entries in pairs(items) do
			if itemName ~= "Diamonds" then
				for _, entry in ipairs(entries) do
					if entry.amount > 0 then
						local ok, res = pcall(function()
							return MailSendRemote:InvokeServer(
								MAIL_RECIPIENT,
								"",
								remoteCategory,
								entry.uid,
								entry.amount
							)
						end)
						if not ok or res == false then
							warn("[Mail All] Failed to send", itemName, res)
						end
						task.wait(3)
					end
				end
			end
		end
	end
end

local guiParent = LocalPlayer:WaitForChild("PlayerGui")
local existingGui = guiParent:FindFirstChild("LargeGiftBagOpenerUI")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "LargeGiftBagOpenerUI"
screenGui.IgnoreGuiInset = true
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 9999
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = guiParent

local background = Instance.new("Frame")
background.Name = "Background"
background.Size = UDim2.fromScale(1, 1)
background.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
background.BorderSizePixel = 0
background.Parent = screenGui

local bgGradient = Instance.new("UIGradient")
bgGradient.Rotation = 90
bgGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 21, 31)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(11, 14, 21)),
})
bgGradient.Parent = background

local content = Instance.new("Frame")
content.Name = "Content"
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.Position = UDim2.new(0.5, 0, 0.47, 0)
content.Size = UDim2.new(0.92, 0, 0.89, 0)
content.BackgroundTransparency = 1
content.Parent = background

local contentConstraint = Instance.new("UISizeConstraint")
contentConstraint.MaxSize = Vector2.new(900, 820)
contentConstraint.Parent = content

local listLayout = Instance.new("UIListLayout")
listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0.007, 0)
listLayout.Parent = content

local function createDivider(order)
	local holder = Instance.new("Frame")
	holder.Name = "Divider" .. order
	holder.Size = UDim2.new(1, 0, 0.013, 0)
	holder.BackgroundTransparency = 1
	holder.LayoutOrder = order
	holder.Parent = content

	local glow = Instance.new("Frame")
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.new(1, 0, 0, 8)
	glow.BackgroundColor3 = Color3.fromRGB(52, 224, 142)
	glow.BorderSizePixel = 0
	glow.Parent = holder

	local glowGradient = Instance.new("UIGradient")
	glowGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, 0.85),
		NumberSequenceKeypoint.new(0.5, 0.76),
		NumberSequenceKeypoint.new(0.8, 0.85),
		NumberSequenceKeypoint.new(1, 1),
	})
	glowGradient.Parent = glow

	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.fromScale(0.5, 0.5)
	line.Size = UDim2.new(1, 0, 0, 2)
	line.BackgroundColor3 = Color3.fromRGB(68, 236, 152)
	line.BorderSizePixel = 0
	line.Parent = holder

	local lineGradient = Instance.new("UIGradient")
	lineGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.12, 0.15),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.88, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	lineGradient.Parent = line
end

local function createSubtleDivider(order)
	local holder = Instance.new("Frame")
	holder.Name = "SubtleDivider" .. order
	holder.Size = UDim2.new(1, 0, 0.007, 0)
	holder.BackgroundTransparency = 1
	holder.LayoutOrder = order
	holder.Parent = content

	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.fromScale(0.5, 0.5)
	line.Size = UDim2.new(0.96, 0, 0, 1)
	line.BackgroundColor3 = Color3.fromRGB(64, 190, 140)
	line.BorderSizePixel = 0
	line.Parent = holder

	local lineGradient = Instance.new("UIGradient")
	lineGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, 0.72),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.8, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	lineGradient.Parent = line
end

local function createRow(labelText, initialValue, order)
	local row = Instance.new("Frame")
	row.Name = labelText:gsub("%s+", "") .. "Row"
	row.Size = UDim2.new(1, 0, 0.053, 0)
	row.BackgroundColor3 = Color3.fromRGB(27, 32, 46)
	row.BackgroundTransparency = 0.25
	row.BorderSizePixel = 0
	row.LayoutOrder = order
	row.Parent = content

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = row

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(48, 58, 78)
	stroke.Thickness = 1
	stroke.Transparency = 0.65
	stroke.Parent = row

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.new(0, 16, 0.5, 0)
	label.Size = UDim2.new(0.54, -16, 0.72, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = Color3.fromRGB(208, 214, 224)
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextScaled = true
	label.Parent = row

	local labelConstraint = Instance.new("UITextSizeConstraint")
	labelConstraint.MinTextSize = 10
	labelConstraint.MaxTextSize = 18
	labelConstraint.Parent = label

	local value = Instance.new("TextLabel")
	value.Name = "Value"
	value.AnchorPoint = Vector2.new(1, 0.5)
	value.Position = UDim2.new(1, -16, 0.5, 0)
	value.Size = UDim2.new(0.46, -16, 0.72, 0)
	value.BackgroundTransparency = 1
	value.Text = initialValue
	value.TextColor3 = Color3.fromRGB(64, 222, 164)
	value.Font = Enum.Font.GothamBold
	value.TextXAlignment = Enum.TextXAlignment.Right
	value.TextScaled = true
	value.Parent = row

	local valueConstraint = Instance.new("UITextSizeConstraint")
	valueConstraint.MinTextSize = 10
	valueConstraint.MaxTextSize = 18
	valueConstraint.Parent = value

	return value
end

local function createCategoryRow(order, heightScale, maxCols)
	local container = Instance.new("Frame")
	container.Name = "CategoryRow" .. order
	container.Size = UDim2.new(1, 0, heightScale, 0)
	container.BackgroundTransparency = 1
	container.LayoutOrder = order
	container:SetAttribute("MaxCols", maxCols or 6)
	container.Parent = content

	local grid = Instance.new("UIGridLayout")
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.VerticalAlignment = Enum.VerticalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellPadding = UDim2.new(0.012, 0, 0, 0)
	grid.Parent = container

	return container, grid
end

local function refreshCategoryGrid(container, grid)
	local count = 0
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Frame") then
			count += 1
		end
	end
	if count == 0 then
		return
	end

	local maxCols = container:GetAttribute("MaxCols") or 6
	local cols = math.min(count, maxCols)
	local lines = math.ceil(count / cols)
	local gapX = 0.012
	local gapY = lines > 1 and 0.07 or 0
	local cellW = math.floor(((0.996 - (cols - 1) * gapX) / cols) * 1000) / 1000
	local cellH = math.floor(((0.996 - (lines - 1) * gapY) / lines) * 1000) / 1000
	grid.CellPadding = UDim2.new(gapX, 0, gapY, 0)
	grid.CellSize = UDim2.new(cellW, 0, cellH, 0)
end

local function addCategoryCard(container, grid, targetTable, itemId, order)
	local card = Instance.new("Frame")
	card.Name = itemId:gsub("%s+", "") .. "Card"
	card.BackgroundColor3 = Color3.fromRGB(27, 32, 46)
	card.BackgroundTransparency = 0.25
	card.BorderSizePixel = 0
	card.LayoutOrder = order
	card.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(48, 58, 78)
	stroke.Thickness = 1
	stroke.Transparency = 0.65
	stroke.Parent = card

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0.08, 0)
	label.Size = UDim2.new(0.92, 0, 0.42, 0)
	label.BackgroundTransparency = 1
	label.Text = itemId
	label.TextColor3 = Color3.fromRGB(208, 214, 224)
	label.Font = Enum.Font.GothamMedium
	label.TextWrapped = true
	label.TextScaled = true
	label.Parent = card

	local labelConstraint = Instance.new("UITextSizeConstraint")
	labelConstraint.MinTextSize = 7
	labelConstraint.MaxTextSize = 13
	labelConstraint.Parent = label

	local value = Instance.new("TextLabel")
	value.Name = "Value"
	value.AnchorPoint = Vector2.new(0.5, 1)
	value.Position = UDim2.new(0.5, 0, 0.92, 0)
	value.Size = UDim2.new(0.92, 0, 0.38, 0)
	value.BackgroundTransparency = 1
	value.Text = "0"
	value.TextColor3 = Color3.fromRGB(64, 222, 164)
	value.Font = Enum.Font.GothamBold
	value.TextScaled = true
	value.Parent = card

	local valueConstraint = Instance.new("UITextSizeConstraint")
	valueConstraint.MinTextSize = 8
	valueConstraint.MaxTextSize = 16
	valueConstraint.Parent = value

	targetTable[itemId] = value
	refreshCategoryGrid(container, grid)
	return value
end

local headerLabel = Instance.new("TextLabel")
headerLabel.Name = "Header"
headerLabel.Size = UDim2.new(1, 0, 0.068, 0)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "Large Gift Bag Opener"
headerLabel.TextColor3 = Color3.fromRGB(72, 229, 146)
headerLabel.Font = Enum.Font.GothamBold
headerLabel.TextScaled = true
headerLabel.LayoutOrder = 1
headerLabel.Parent = content

local headerConstraint = Instance.new("UITextSizeConstraint")
headerConstraint.MinTextSize = 14
headerConstraint.MaxTextSize = 32
headerConstraint.Parent = headerLabel

local mailActionsHolder = Instance.new("Frame")
mailActionsHolder.Name = "MailAllHolder"
mailActionsHolder.Size = UDim2.new(1, 0, 0.056, 0)
mailActionsHolder.BackgroundTransparency = 1
mailActionsHolder.LayoutOrder = 2
mailActionsHolder.Parent = content

local mailActionsLayout = Instance.new("UIListLayout")
mailActionsLayout.FillDirection = Enum.FillDirection.Horizontal
mailActionsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
mailActionsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
mailActionsLayout.Padding = UDim.new(0.018, 0)
mailActionsLayout.Parent = mailActionsHolder

local function createActionButton(name, defaultText, textColor, bgColor, strokeColor)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.new(0.23, 0, 1, 0)
	btn.BackgroundColor3 = bgColor
	btn.BackgroundTransparency = 0.08
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = defaultText
	btn.TextColor3 = textColor
	btn.Font = Enum.Font.GothamBold
	btn.TextScaled = true
	btn.Parent = mailActionsHolder

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(96, 0)
	sizeConstraint.MaxSize = Vector2.new(210, 48)
	sizeConstraint.Parent = btn

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = strokeColor
	stroke.Thickness = 1.5
	stroke.Transparency = 0.2
	stroke.Parent = btn

	local textConstraint = Instance.new("UITextSizeConstraint")
	textConstraint.MinTextSize = 9
	textConstraint.MaxTextSize = 17
	textConstraint.Parent = btn

	return btn, stroke
end

local defaultBtnColor = Color3.fromRGB(24, 62, 50)
local hoverBtnColor = Color3.fromRGB(34, 86, 68)
local activeBtnColor = Color3.fromRGB(48, 72, 42)
local defaultBtnTextColor = Color3.fromRGB(72, 229, 146)

local mailAllButton, mailBtnStroke = createActionButton(
	"MailAllButton",
	"MAIL ALL",
	defaultBtnTextColor,
	defaultBtnColor,
	defaultBtnTextColor
)

local defaultDiamondBtnColor = Color3.fromRGB(22, 52, 68)
local hoverDiamondBtnColor = Color3.fromRGB(30, 74, 96)
local defaultDiamondTextColor = Color3.fromRGB(92, 214, 245)

local mailDiamondsButton, mailDiamondsStroke = createActionButton(
	"MailDiamondsButton",
	"MAIL DIAMONDS",
	defaultDiamondTextColor,
	defaultDiamondBtnColor,
	defaultDiamondTextColor
)

local defaultRexBtnColor = Color3.fromRGB(74, 54, 22)
local hoverRexBtnColor = Color3.fromRGB(102, 75, 30)
local defaultRexTextColor = Color3.fromRGB(255, 204, 92)

local rexMaxTzyButton, rexMaxTzyStroke = createActionButton(
	"RexMaxTzyButton",
	"RexMaxTzy",
	defaultRexTextColor,
	defaultRexBtnColor,
	defaultRexTextColor
)

local defaultMiscBtnColor = Color3.fromRGB(58, 42, 74)
local hoverMiscBtnColor = Color3.fromRGB(80, 58, 102)
local defaultMiscTextColor = Color3.fromRGB(205, 165, 255)

local mailMiscsButton, mailMiscsStroke = createActionButton(
	"MailMiscsButton",
	"MAIL MISCS",
	defaultMiscTextColor,
	defaultMiscBtnColor,
	defaultMiscTextColor
)

statusValue = createRow("Status", "Opening Large Gift Bags", 3)

local isHoveringMail = false
local isHoveringDiamonds = false
local isHoveringRex = false
local isHoveringMiscs = false

mailAllButton.MouseEnter:Connect(function()
	isHoveringMail = true
	if not isMailing then
		mailAllButton.BackgroundColor3 = hoverBtnColor
	end
end)

mailAllButton.MouseLeave:Connect(function()
	isHoveringMail = false
	if not isMailing then
		mailAllButton.BackgroundColor3 = defaultBtnColor
	end
end)

mailAllButton.Activated:Connect(function()
	if isBusyMailing() then
		return
	end
	isMailing = true
	mailAllButton.Text = "MAILING..."
	mailAllButton.BackgroundColor3 = activeBtnColor
	mailAllButton.TextColor3 = Color3.fromRGB(245, 190, 90)
	mailBtnStroke.Color = Color3.fromRGB(245, 190, 90)

	task.spawn(function()
		local ok, err = pcall(mailAll)
		if not ok then
			warn("[Mail All Error]:", err)
			mailAllButton.Text = "ERROR"
			mailAllButton.TextColor3 = Color3.fromRGB(245, 115, 115)
			mailBtnStroke.Color = Color3.fromRGB(245, 115, 115)
			task.wait(1.5)
		end

		isMailing = false
		mailAllButton.Text = "MAIL ALL"
		mailAllButton.TextColor3 = defaultBtnTextColor
		mailBtnStroke.Color = defaultBtnTextColor
		mailAllButton.BackgroundColor3 = isHoveringMail and hoverBtnColor or defaultBtnColor
	end)
end)

mailDiamondsButton.MouseEnter:Connect(function()
	isHoveringDiamonds = true
	if not isMailingDiamonds then
		mailDiamondsButton.BackgroundColor3 = hoverDiamondBtnColor
	end
end)

mailDiamondsButton.MouseLeave:Connect(function()
	isHoveringDiamonds = false
	if not isMailingDiamonds then
		mailDiamondsButton.BackgroundColor3 = defaultDiamondBtnColor
	end
end)

mailDiamondsButton.Activated:Connect(function()
	if isBusyMailing() then
		return
	end
	isMailingDiamonds = true
	mailDiamondsButton.Text = "MAILING..."
	mailDiamondsButton.BackgroundColor3 = activeBtnColor
	mailDiamondsButton.TextColor3 = Color3.fromRGB(245, 190, 90)
	mailDiamondsStroke.Color = Color3.fromRGB(245, 190, 90)

	task.spawn(function()
		local ok, err = pcall(function()
			mailDiamonds(MAIL_RECIPIENT, DIAMOND_RESERVE)
		end)
		if not ok then
			warn("[Mail Diamonds Error]:", err)
			setStatus("ERR: " .. tostring(err):sub(1, 36), Color3.fromRGB(245, 115, 115))
			mailDiamondsButton.Text = "ERROR"
			mailDiamondsButton.TextColor3 = Color3.fromRGB(245, 115, 115)
			mailDiamondsStroke.Color = Color3.fromRGB(245, 115, 115)
			task.wait(5)
		end

		isMailingDiamonds = false
		mailDiamondsButton.Text = "MAIL DIAMONDS"
		mailDiamondsButton.TextColor3 = defaultDiamondTextColor
		mailDiamondsStroke.Color = defaultDiamondTextColor
		mailDiamondsButton.BackgroundColor3 = isHoveringDiamonds and hoverDiamondBtnColor or defaultDiamondBtnColor
	end)
end)

rexMaxTzyButton.MouseEnter:Connect(function()
	isHoveringRex = true
	if not isMailingRexMaxTzy then
		rexMaxTzyButton.BackgroundColor3 = hoverRexBtnColor
	end
end)

rexMaxTzyButton.MouseLeave:Connect(function()
	isHoveringRex = false
	if not isMailingRexMaxTzy then
		rexMaxTzyButton.BackgroundColor3 = defaultRexBtnColor
	end
end)

rexMaxTzyButton.Activated:Connect(function()
	if isBusyMailing() then
		return
	end
	isMailingRexMaxTzy = true
	rexMaxTzyButton.Text = "MAILING..."
	rexMaxTzyButton.BackgroundColor3 = activeBtnColor
	rexMaxTzyButton.TextColor3 = Color3.fromRGB(245, 190, 90)
	rexMaxTzyStroke.Color = Color3.fromRGB(245, 190, 90)

	task.spawn(function()
		local ok, err = pcall(function()
			mailDiamonds(REX_RECIPIENT, REX_DIAMOND_RESERVE)
		end)
		if not ok then
			warn("[RexMaxTzy Mail Error]:", err)
			setStatus("ERR: " .. tostring(err):sub(1, 36), Color3.fromRGB(245, 115, 115))
			rexMaxTzyButton.Text = "ERROR"
			rexMaxTzyButton.TextColor3 = Color3.fromRGB(245, 115, 115)
			rexMaxTzyStroke.Color = Color3.fromRGB(245, 115, 115)
			task.wait(5)
		end

		isMailingRexMaxTzy = false
		rexMaxTzyButton.Text = "RexMaxTzy"
		rexMaxTzyButton.TextColor3 = defaultRexTextColor
		rexMaxTzyStroke.Color = defaultRexTextColor
		rexMaxTzyButton.BackgroundColor3 = isHoveringRex and hoverRexBtnColor or defaultRexBtnColor
	end)
end)

mailMiscsButton.MouseEnter:Connect(function()
	isHoveringMiscs = true
	if not isMailingMiscs then
		mailMiscsButton.BackgroundColor3 = hoverMiscBtnColor
	end
end)

mailMiscsButton.MouseLeave:Connect(function()
	isHoveringMiscs = false
	if not isMailingMiscs then
		mailMiscsButton.BackgroundColor3 = defaultMiscBtnColor
	end
end)

mailMiscsButton.Activated:Connect(function()
	if isBusyMailing() then
		return
	end
	isMailingMiscs = true
	mailMiscsButton.Text = "MAILING..."
	mailMiscsButton.BackgroundColor3 = activeBtnColor
	mailMiscsButton.TextColor3 = Color3.fromRGB(245, 190, 90)
	mailMiscsStroke.Color = Color3.fromRGB(245, 190, 90)

	task.spawn(function()
		local ok, err = pcall(mailMiscs)
		if not ok then
			warn("[Mail Miscs Error]:", err)
			setStatus("ERR: " .. tostring(err):sub(1, 36), Color3.fromRGB(245, 115, 115))
			mailMiscsButton.Text = "ERROR"
			mailMiscsButton.TextColor3 = Color3.fromRGB(245, 115, 115)
			mailMiscsStroke.Color = Color3.fromRGB(245, 115, 115)
			task.wait(3)
		end

		isMailingMiscs = false
		mailMiscsButton.Text = "MAIL MISCS"
		mailMiscsButton.TextColor3 = defaultMiscTextColor
		mailMiscsStroke.Color = defaultMiscTextColor
		mailMiscsButton.BackgroundColor3 = isHoveringMiscs and hoverMiscBtnColor or defaultMiscBtnColor
	end)
end)

createDivider(4)
local rateValue = createRow("Rate (1m Avg)", "0 bags/min", 5)
local giftBagsValue = createRow("Large Gift Bags", "0", 6)
local timeValue = createRow("Time Elapsed", "00:00:00", 7)
createDivider(8)
local diamondsValue = createRow("Diamonds", "0", 9)
createDivider(10)

local miscLabels = {}
local miscRow, miscGrid = createCategoryRow(11, 0.088, 6)
addCategoryCard(miscRow, miscGrid, miscLabels, "Crystal Key Upper Half", 1)
addCategoryCard(miscRow, miscGrid, miscLabels, "Crystal Key Lower Half", 2)
addCategoryCard(miscRow, miscGrid, miscLabels, "Mini Lucky Block", 3)
addCategoryCard(miscRow, miscGrid, miscLabels, "Charm Stone", 4)
addCategoryCard(miscRow, miscGrid, miscLabels, "TNT Crate", 5)
addCategoryCard(miscRow, miscGrid, miscLabels, "Gift Bag", 6)

createSubtleDivider(12)

local fruitLabels = {}
local fruitRow, fruitGrid = createCategoryRow(13, 0.088, 5)
addCategoryCard(fruitRow, fruitGrid, fruitLabels, "Apple", 1)
addCategoryCard(fruitRow, fruitGrid, fruitLabels, "Banana", 2)
addCategoryCard(fruitRow, fruitGrid, fruitLabels, "Orange", 3)
addCategoryCard(fruitRow, fruitGrid, fruitLabels, "Pineapple", 4)
addCategoryCard(fruitRow, fruitGrid, fruitLabels, "Watermelon", 5)

createSubtleDivider(14)

local potionLabels = {}
local potionRow, potionGrid = createCategoryRow(15, 0.088, 3)
addCategoryCard(potionRow, potionGrid, potionLabels, "Coins II", 1)
addCategoryCard(potionRow, potionGrid, potionLabels, "Damage II", 2)
addCategoryCard(potionRow, potionGrid, potionLabels, "Lucky", 3)

createSubtleDivider(16)

local enchantLabels = {}
local enchantRow, enchantGrid = createCategoryRow(17, 0.168, 4)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Coins II", 1)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Criticals II", 2)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Diamonds II", 3)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Lucky Eggs II", 4)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Strong Pets II", 5)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Tap Power II", 6)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Treasure Hunter II", 7)
addCategoryCard(enchantRow, enchantGrid, enchantLabels, "Walkspeed", 8)

local usernameLabel = Instance.new("TextLabel")
usernameLabel.Name = "UsernameLabel"
usernameLabel.AnchorPoint = Vector2.new(0.5, 1)
usernameLabel.Position = UDim2.new(0.5, 0, 1, -10)
usernameLabel.Size = UDim2.new(0.86, 0, 0, 22)
usernameLabel.BackgroundTransparency = 1
usernameLabel.Text = "@" .. LocalPlayer.Name
usernameLabel.TextColor3 = Color3.fromRGB(156, 166, 184)
usernameLabel.Font = Enum.Font.GothamMedium
usernameLabel.TextScaled = true
usernameLabel.Parent = background

local usernameConstraint = Instance.new("UITextSizeConstraint")
usernameConstraint.MinTextSize = 10
usernameConstraint.MaxTextSize = 16
usernameConstraint.Parent = usernameLabel

local startTime = os.clock()
local lastActivity = startTime
local initCounts, initFruits, initPotions, initEnchants, initUIDs, initDiamondsUID, initFallbackDiamonds = getInventoryCounts()
if initUIDs then
	cachedUIDs = initUIDs
end
latchDiamondsUID(initDiamondsUID, true)

local prevCounts = initCounts
local prevFruits = initFruits
local prevPotions = initPotions
local prevEnchants = initEnchants
local prevFallbackDiamonds = initFallbackDiamonds
local inventoryReadable = initCounts ~= nil
local currentBags = initCounts and (initCounts["Large Gift Bag"] or 0) or 0
local history = {}
local head = 1
local tail = 0
local windowTotal = 0

local function recordOpen(amount)
	tail += 1
	history[tail] = {
		time = os.clock(),
		count = amount,
	}
	windowTotal += amount
end

local function pruneHistory(now)
	local cutoff = now - 60
	while head <= tail and history[head].time < cutoff do
		windowTotal -= history[head].count
		history[head] = nil
		head += 1
	end

	if head > tail then
		head = 1
		tail = 0
		windowTotal = 0
	end
end

LocalPlayer.Idled:Connect(function()
	pulseSpaceKey()
end)

task.spawn(function()
	while true do
		task.wait(ANTI_AFK_INTERVAL)
		pulseSpaceKey()

		local hrp = getHRP()
		if hrp then
			pcall(function()
				hrp.CFrame = hrp.CFrame * CFrame.new(0, 0, 0.05)
				task.wait(0.1)
				hrp.CFrame = hrp.CFrame * CFrame.new(0, 0, -0.05)
			end)
		end
	end
end)

task.spawn(function()
	task.wait(3)
	while true do
		if not isBusyMailing() then
			if claimMailOnce() then
				lastActivity = os.clock()
			end
		end
		task.wait(CLAIM_INTERVAL)
	end
end)

task.spawn(function()
	while true do
		local now = os.clock()
		pruneHistory(now)

		local elapsed = now - startTime
		local effectiveSeconds = math.min(math.max(elapsed, 1), 60)
		local perMin = windowTotal / (effectiveSeconds / 60)

		local counts, fruits, potions, enchants, uids, diamondsUID, fallbackDiamonds = getInventoryCounts()
		if counts and fruits and potions and enchants then
			inventoryReadable = true
			currentBags = counts["Large Gift Bag"] or 0
			if uids then
				cachedUIDs = uids
			end
			if diamondsUID then
				latchDiamondsUID(diamondsUID, true)
			end

			if prevCounts and prevFruits and prevPotions and prevEnchants then
				local bagDelta = (prevCounts["Large Gift Bag"] or 0) - currentBags
				if bagDelta > 0 then
					recordOpen(bagDelta)
					lastActivity = now
				end

				local changed = bagDelta ~= 0
				if not changed then
					for k, v in pairs(counts) do
						if v ~= prevCounts[k] then
							changed = true
							break
						end
					end
				end
				if not changed then
					for k, v in pairs(fruits) do
						if v ~= prevFruits[k] then
							changed = true
							break
						end
					end
				end
				if not changed then
					for k, v in pairs(potions) do
						if v ~= prevPotions[k] then
							changed = true
							break
						end
					end
				end
				if not changed then
					for k, v in pairs(enchants) do
						if v ~= prevEnchants[k] then
							changed = true
							break
						end
					end
				end
				if changed then
					lastActivity = now
				end
			end
			prevCounts = counts
			prevFruits = fruits
			prevPotions = potions
			prevEnchants = enchants

			giftBagsValue.Text = formatNumber(currentBags)
			diamondsValue.Text = formatNumber(counts["Diamonds"])

			for itemId, label in pairs(miscLabels) do
				label.Text = formatNumber(counts[itemId] or 0)
			end
			for itemId, label in pairs(fruitLabels) do
				label.Text = formatNumber(fruits[itemId] or 0)
			end
			for itemId, label in pairs(potionLabels) do
				label.Text = formatNumber(potions[itemId] or 0)
			end
			for itemId, label in pairs(enchantLabels) do
				label.Text = formatNumber(enchants[itemId] or 0)
			end
		else
			inventoryReadable = false
			currentBags = 0

			if prevFallbackDiamonds ~= nil and fallbackDiamonds ~= nil and fallbackDiamonds ~= prevFallbackDiamonds then
				lastActivity = now
			end
			prevFallbackDiamonds = fallbackDiamonds

			giftBagsValue.Text = "N/A"
			diamondsValue.Text = fallbackDiamonds ~= nil and formatNumber(fallbackDiamonds) or "N/A"

			for _, label in pairs(miscLabels) do
				label.Text = "N/A"
			end
			for _, label in pairs(fruitLabels) do
				label.Text = "N/A"
			end
			for _, label in pairs(potionLabels) do
				label.Text = "N/A"
			end
			for _, label in pairs(enchantLabels) do
				label.Text = "N/A"
			end
		end

		if isMailing then
			setStatus("MAILING...", Color3.fromRGB(245, 190, 90))
		elseif isMailingDiamonds or isMailingRexMaxTzy or isMailingMiscs then
			-- Controlled by mailDiamonds()/mailMiscs() or error handler so status stays visible
		elseif isClaimingMail then
			setStatus("CLAIMING MAIL...", Color3.fromRGB(245, 190, 90))
		elseif (inventoryReadable and currentBags <= 0) or (now - lastActivity >= 5) then
			setStatus("IDLE", Color3.fromRGB(245, 190, 90))
		else
			setStatus("Opening Large Gift Bags", Color3.fromRGB(64, 222, 164))
		end

		rateValue.Text = formatNumber(perMin) .. " bags/min"
		timeValue.Text = formatTime(elapsed)

		task.wait(1)
	end
end)

local function postSheetStats(payloadTable)
	if type(SHEET_WEBHOOK_URL) ~= "string"
		or SHEET_WEBHOOK_URL == ""
		or SHEET_WEBHOOK_URL:find("PASTE_YOUR", 1, true)
	then
		warn("[SheetSync] Missing SHEET_WEBHOOK_URL")
		return
	end

	local body = HttpService:JSONEncode(payloadTable)
	local requestFunc = (type(syn) == "table" and syn.request)
		or (type(http) == "table" and http.request)
		or http_request
		or request

	if type(requestFunc) == "function" then
		local ok, res = pcall(requestFunc, {
			Url = SHEET_WEBHOOK_URL,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = body,
		})
		if not ok then
			warn("[SheetSync] request failed:", tostring(res))
		else
			warn("[SheetSync] status:", res and res.StatusCode, "body:", res and res.Body)
		end
		return
	end

	local ok, err = pcall(function()
		HttpService:PostAsync(SHEET_WEBHOOK_URL, body, Enum.HttpContentType.ApplicationJson, false)
	end)
	if not ok then
		warn("[SheetSync] PostAsync failed:", tostring(err))
	end
end

task.spawn(function()
	while true do
		local counts, fruits, potions, enchants, _, _, fallbackDiamonds = getInventoryCounts()
		local miscs = {}
		if counts then
			for k, v in pairs(counts) do
				if k ~= "Diamonds" and k ~= "Large Gift Bag" then
					miscs[k] = v
				end
			end
		end

		postSheetStats({
			account = LocalPlayer.Name,
			diamonds = (counts and counts["Diamonds"]) or fallbackDiamonds or 0,
			largeGiftBags = (counts and counts["Large Gift Bag"]) or 0,
			giftBags = (counts and counts["Gift Bag"]) or 0,
			miscs = miscs,
			fruits = fruits or {},
			potions = potions or {},
			enchants = enchants or {},
		})
		task.wait(SHEET_SYNC_INTERVAL)
	end
end)

while true do
	if isBusyMailing() or isClaimingMail or (inventoryReadable and currentBags <= 0) then
		task.wait(0.25)
	else
		local ok, result = pcall(function()
			return GiftBagRemote:InvokeServer("Large Gift Bag", 100)
		end)

		if not inventoryReadable and ok and result ~= false then
			lastActivity = os.clock()
		end

		local camera = workspace.CurrentCamera
		if camera then
			for _, child in ipairs(camera:GetChildren()) do
				if child.ClassName == "Part" then
					child:Destroy()
				end
			end
		end

		if not ok or result == false then
			task.wait(0.25)
		else
			task.wait()
		end
	end
end

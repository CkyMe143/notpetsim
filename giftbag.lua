local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local Network = ReplicatedStorage:WaitForChild("Network")
local GiftBagRemote = Network:WaitForChild("GiftBag_Open")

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

local cachedSave = nil

local function getDiamonds()
	local okSave, hasTable, found, amount = pcall(function()
		if not cachedSave then
			local library = ReplicatedStorage:FindFirstChild("Library")
			local client = library and library:FindFirstChild("Client")
			local saveModule = client and client:FindFirstChild("Save")
			if not saveModule then
				return false, false, nil
			end
			cachedSave = require(saveModule)
		end

		if type(cachedSave) ~= "table" or type(cachedSave.Get) ~= "function" then
			return false, false, nil
		end

		local saveData = cachedSave.Get()
		local inventory = saveData and saveData.Inventory
		local currency = inventory and inventory.Currency
		if type(currency) ~= "table" then
			return false, false, nil
		end

		local total = 0
		local matched = false
		for _, item in pairs(currency) do
			if type(item) == "table" and item.id == "Diamonds" then
				total += tonumber(item._am) or 1
				matched = true
			end
		end

		return true, matched, total
	end)

	if okSave and found then
		return amount
	end

	-- Fallback: check leaderstats for any numeric value containing "Diamonds"
	local leaderstats = LocalPlayer:FindFirstChild("leaderstats")
	if leaderstats then
		for _, stat in ipairs(leaderstats:GetChildren()) do
			if string.find(string.lower(stat.Name), "diamonds", 1, true)
				and (stat:IsA("IntValue") or stat:IsA("NumberValue"))
			then
				return stat.Value
			end
		end
	end

	if okSave and hasTable then
		return 0
	end

	return nil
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

-- Full-screen dark navy-slate background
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

-- Responsive centered panel container
local content = Instance.new("Frame")
content.Name = "Content"
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.Position = UDim2.new(0.5, 0, 0.47, 0)
content.Size = UDim2.new(0.86, 0, 0.82, 0)
content.BackgroundTransparency = 1
content.Parent = background

local contentConstraint = Instance.new("UISizeConstraint")
contentConstraint.MaxSize = Vector2.new(760, 600)
contentConstraint.Parent = content

local listLayout = Instance.new("UIListLayout")
listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0.018, 0)
listLayout.Parent = content

-- Emerald glowing horizontal divider
local function createDivider(order)
	local holder = Instance.new("Frame")
	holder.Name = "Divider" .. order
	holder.Size = UDim2.new(1, 0, 0.025, 0)
	holder.BackgroundTransparency = 1
	holder.LayoutOrder = order
	holder.Parent = content

	local glow = Instance.new("Frame")
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.new(1, 0, 0, 8)
	glow.BackgroundColor3 = Color3.fromRGB(52, 224, 142)
	glow.BackgroundTransparency = 0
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
	line.BackgroundTransparency = 0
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

-- Rounded stat bar row (gray label on left, teal-green value on right)
local function createRow(labelText, initialValue, order)
	local row = Instance.new("Frame")
	row.Name = labelText:gsub("%s+", "") .. "Row"
	row.Size = UDim2.new(1, 0, 0.1, 0)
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
	label.Size = UDim2.new(0.5, -20, 0.7, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = Color3.fromRGB(208, 214, 224)
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextScaled = true
	label.Parent = row

	local labelConstraint = Instance.new("UITextSizeConstraint")
	labelConstraint.MinTextSize = 11
	labelConstraint.MaxTextSize = 20
	labelConstraint.Parent = label

	local value = Instance.new("TextLabel")
	value.Name = "Value"
	value.AnchorPoint = Vector2.new(1, 0.5)
	value.Position = UDim2.new(1, -16, 0.5, 0)
	value.Size = UDim2.new(0.5, -20, 0.7, 0)
	value.BackgroundTransparency = 1
	value.Text = initialValue
	value.TextColor3 = Color3.fromRGB(64, 222, 164)
	value.Font = Enum.Font.GothamBold
	value.TextXAlignment = Enum.TextXAlignment.Right
	value.TextScaled = true
	value.Parent = row

	local valueConstraint = Instance.new("UITextSizeConstraint")
	valueConstraint.MinTextSize = 11
	valueConstraint.MaxTextSize = 20
	valueConstraint.Parent = value

	return value
end

-- Header
local headerLabel = Instance.new("TextLabel")
headerLabel.Name = "Header"
headerLabel.Size = UDim2.new(1, 0, 0.115, 0)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "Large Gift Bag Opener"
headerLabel.TextColor3 = Color3.fromRGB(72, 229, 146)
headerLabel.Font = Enum.Font.GothamBold
headerLabel.TextScaled = true
headerLabel.LayoutOrder = 1
headerLabel.Parent = content

local headerConstraint = Instance.new("UITextSizeConstraint")
headerConstraint.MinTextSize = 16
headerConstraint.MaxTextSize = 36
headerConstraint.Parent = headerLabel

-- Grouped stat rows and glowing dividers
local statusValue = createRow("Status", "Opening Large Gift Bags", 2)
createDivider(3)
local rateValue = createRow("Rate (10m Avg)", "0 bags/min", 4)
local windowValue = createRow("Last 10m Opened", "0", 5)
createDivider(6)
local totalValue = createRow("Total Opened", "0", 7)
local timeValue = createRow("Time Elapsed", "00:00:00", 8)
createDivider(9)
local diamondsValue = createRow("Diamonds", "0", 10)

-- Bottom username footer
local usernameLabel = Instance.new("TextLabel")
usernameLabel.Name = "UsernameLabel"
usernameLabel.AnchorPoint = Vector2.new(0.5, 1)
usernameLabel.Position = UDim2.new(0.5, 0, 1, -14)
usernameLabel.Size = UDim2.new(0.86, 0, 0, 26)
usernameLabel.BackgroundTransparency = 1
usernameLabel.Text = "@" .. LocalPlayer.Name
usernameLabel.TextColor3 = Color3.fromRGB(156, 166, 184)
usernameLabel.Font = Enum.Font.GothamMedium
usernameLabel.TextScaled = true
usernameLabel.Parent = background

local usernameConstraint = Instance.new("UITextSizeConstraint")
usernameConstraint.MinTextSize = 11
usernameConstraint.MaxTextSize = 18
usernameConstraint.Parent = usernameLabel

-- Rolling 10-minute tracking state
local startTime = os.clock()
local totalOpened = 0
local history = {}
local head = 1
local tail = 0
local windowTotal = 0
local currentStatus = "Opening Large Gift Bags"
local statusColor = Color3.fromRGB(64, 222, 164)

local function recordOpen(amount)
	tail += 1
	history[tail] = {
		time = os.clock(),
		count = amount,
	}
	windowTotal += amount
	totalOpened += amount
end

local function pruneHistory(now)
	local cutoff = now - 600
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

-- Separate UI refresh loop
task.spawn(function()
	while true do
		local now = os.clock()
		pruneHistory(now)

		local elapsed = now - startTime
		local effectiveSeconds = math.min(math.max(elapsed, 1), 600)
		local perMin = windowTotal / (effectiveSeconds / 60)

		statusValue.Text = currentStatus
		statusValue.TextColor3 = statusColor
		rateValue.Text = formatNumber(perMin) .. " bags/min"
		windowValue.Text = formatNumber(windowTotal)
		totalValue.Text = formatNumber(totalOpened)
		timeValue.Text = formatTime(elapsed)

		local diamonds = getDiamonds()
		if diamonds ~= nil then
			diamondsValue.Text = formatNumber(diamonds)
		else
			diamondsValue.Text = "N/A"
		end

		task.wait(0.5)
	end
end)

-- Main opener and camera cleanup loop
while true do
	local ok, result = pcall(function()
		return GiftBagRemote:InvokeServer("Large Gift Bag", 100)
	end)

	if ok and result ~= false then
		recordOpen(100)
		currentStatus = "Opening Large Gift Bags"
		statusColor = Color3.fromRGB(64, 222, 164)
	elseif ok then
		currentStatus = "Waiting (Rejected)"
		statusColor = Color3.fromRGB(245, 190, 90)
	else
		currentStatus = "Error - Retrying"
		statusColor = Color3.fromRGB(245, 115, 115)
	end

	local camera = workspace.CurrentCamera
	if camera then
		for _, child in ipairs(camera:GetChildren()) do
			if child.ClassName == "Part" then
				child:Destroy()
			end
		end
	end

	task.wait()
end

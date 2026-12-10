-- LocalScript -> StarterPlayer > StarterPlayerScripts
-- ВСЁ В ОДНОМ: ESP по ролям, наводка с фокусом на одной цели,
-- авто-стрельба, ускорение машины, меню

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer

local CONFIG = {
	-- функции (меняются в меню)
	ESP = true,
	ShowNames = true,
	ShowDistance = true,
	Aim = false,
	LockTarget = true,      -- держаться на одном игроке, пока он не умер/не вышел
	AutoFire = false,       -- false = стреляешь сам, true = стреляет само
	WallCheck = true,
	FriendsAsParty = true,  -- друзья из Roblox считаются "своими"
	SpeedBoost = false,

	-- цвета ролей
	ColorPolice = Color3.fromRGB(60, 130, 255),     -- синий
	ColorMasked = Color3.fromRGB(255, 50, 50),      -- красный
	ColorCivilian = Color3.fromRGB(255, 255, 255),  -- белый

	FillTransparency = 0.6,
	OutlineTransparency = 0,
	MaxDistance = 1000,

	-- наводка
	FOV = 170,
	Smoothness = 0.5,       -- 0.05 медленно ... 1 мгновенно
	TargetPart = "Head",
	SwitchKey = Enum.KeyCode.T, -- сменить цель

	-- стрельба
	FireRadius = 35,
	FireDelay = 0.12,

	-- ускорение машины
	BoostAccel = 70,        -- прибавка скорости, студов/сек в секунду
	BoostMaxSpeed = 140,    -- потолок скорости, студов/сек

	MenuKey = Enum.KeyCode.M,
}

----------------------------------------------------------------
-- РОЛИ / PARTY
----------------------------------------------------------------
local function nameHas(name, words)
	local lower = string.lower(name)
	for _, w in ipairs(words) do
		if string.find(lower, w, 1, true) or string.find(name, w, 1, true) then
			return true
		end
	end
	return false
end

local POLICE_WORDS = { "police", "полиц", "Полиц", "ПОЛИЦ", "cop" }
local MASK_WORDS = { "mask", "маск", "Маск", "МАСК" }

local function isPolice(player)
	if player:GetAttribute("IsPolice") == true then return true end
	if player:GetAttribute("Role") == "Police" then return true end
	if player.Team and nameHas(player.Team.Name, POLICE_WORDS) then return true end
	return false
end

local function isMasked(player)
	if player:GetAttribute("Masked") == true or player:GetAttribute("Mask") == true then
		return true
	end
	local character = player.Character
	if not character then return false end

	if character:GetAttribute("Masked") == true then return true end

	for _, child in ipairs(character:GetChildren()) do
		if nameHas(child.Name, MASK_WORDS) then return true end
	end
	local head = character:FindFirstChild("Head")
	if head then
		for _, child in ipairs(head:GetChildren()) do
			if nameHas(child.Name, MASK_WORDS) then return true end
		end
	end
	return false
end

local friendCache = {}

local function isSafe(player)
	-- party
	local mine = localPlayer:GetAttribute("PartyId") or localPlayer:GetAttribute("Party")
	if mine ~= nil and mine ~= "" then
		local theirs = player:GetAttribute("PartyId") or player:GetAttribute("Party")
		if theirs == mine then return true end
	end
	-- друзья
	if CONFIG.FriendsAsParty and friendCache[player.UserId] then
		return true
	end
	return false
end

local roles = {} -- [Player] = "police" | "masked" | "civilian"
local roleTimer = 0

local function updateRoles()
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			if isPolice(player) then
				roles[player] = "police"
			elseif isMasked(player) then
				roles[player] = "masked"
			else
				roles[player] = "civilian"
			end
		end
	end
end

local function getColor(player)
	local role = roles[player]
	if role == "police" then return CONFIG.ColorPolice end
	if role == "masked" then return CONFIG.ColorMasked end
	return CONFIG.ColorCivilian
end

----------------------------------------------------------------
-- УСКОРЕНИЕ МАШИНЫ
----------------------------------------------------------------
local currentSeat = nil

local function hookCharacter(character)
	local humanoid = character:WaitForChild("Humanoid")
	humanoid.Seated:Connect(function(active, seatPart)
		if active and seatPart and (seatPart:IsA("VehicleSeat") or seatPart:IsA("Seat")) then
			currentSeat = seatPart
		else
			currentSeat = nil
		end
	end)
end

localPlayer.CharacterAdded:Connect(hookCharacter)
if localPlayer.Character then
	task.spawn(hookCharacter, localPlayer.Character)
end

RunService.Heartbeat:Connect(function(dt)
	if not CONFIG.SpeedBoost then return end
	local seat = currentSeat
	if not (seat and seat.Parent) then return end

	local gas
	if seat:IsA("VehicleSeat") then
		gas = seat.ThrottleFloat > 0
	else
		gas = UserInputService:IsKeyDown(Enum.KeyCode.W)
	end
	if not gas then return end

	local root = seat.AssemblyRootPart
	if not root then return end

	local v = root.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	local speed = flat.Magnitude

	if speed > 3 and speed < CONFIG.BoostMaxSpeed then
		local newSpeed = math.min(speed + CONFIG.BoostAccel * dt, CONFIG.BoostMaxSpeed)
		local dir = flat.Unit
		root.AssemblyLinearVelocity = Vector3.new(dir.X * newSpeed, v.Y, dir.Z * newSpeed)
	end
end)

----------------------------------------------------------------
-- ESP
----------------------------------------------------------------
local tracked = {}
local lockedPlayer = nil

local function clear(player)
	local data = tracked[player]
	if not data then return end
	if data.highlight then data.highlight:Destroy() end
	if data.gui then data.gui:Destroy() end
	tracked[player] = nil
end

local function setup(player, character)
	clear(player)

	local head = character:WaitForChild("Head", 5)
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if not head or not root then return end

	local highlight = Instance.new("Highlight")
	highlight.Name = "ESP_Highlight"
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillTransparency = CONFIG.FillTransparency
	highlight.OutlineTransparency = CONFIG.OutlineTransparency
	highlight.Adornee = character
	highlight.Parent = character

	local gui = Instance.new("BillboardGui")
	gui.Name = "ESP_Label"
	gui.Size = UDim2.new(0, 200, 0, 50)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.AlwaysOnTop = true
	gui.Adornee = head
	gui.Parent = head

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextStrokeTransparency = 0.3
	label.Text = player.DisplayName
	label.Parent = gui

	tracked[player] = {
		highlight = highlight,
		gui = gui,
		label = label,
		root = root,
	}
end

local function track(player)
	if player == localPlayer then return end

	-- кэш друзей (запрос асинхронный, поэтому не в цикле)
	task.spawn(function()
		local ok, result = pcall(function()
			return localPlayer:IsFriendsWith(player.UserId)
		end)
		friendCache[player.UserId] = ok and result or false
	end)

	player.CharacterAdded:Connect(function(character)
		setup(player, character)
	end)
	player.CharacterRemoving:Connect(function()
		clear(player)
	end)

	if player.Character then
		task.spawn(setup, player, player.Character)
	end
end

for _, player in ipairs(Players:GetPlayers()) do
	track(player)
end
Players.PlayerAdded:Connect(track)
Players.PlayerRemoving:Connect(function(player)
	clear(player)
	roles[player] = nil
	if lockedPlayer == player then lockedPlayer = nil end
end)

----------------------------------------------------------------
-- МЕНЮ
----------------------------------------------------------------
local COLOR_BG = Color3.fromRGB(22, 22, 28)
local COLOR_ROW = Color3.fromRGB(36, 36, 44)
local COLOR_ON = Color3.fromRGB(70, 160, 255)
local COLOR_OFF = Color3.fromRGB(80, 80, 92)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ESPMenu"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.Parent = localPlayer:WaitForChild("PlayerGui")

-- круг зоны захвата
local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.Position = UDim2.fromScale(0.5, 0.5)
fovCircle.Size = UDim2.fromOffset(CONFIG.FOV * 2, CONFIG.FOV * 2)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = false
fovCircle.Parent = screenGui
Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)
local fovStroke = Instance.new("UIStroke", fovCircle)
fovStroke.Color = Color3.new(1, 1, 1)
fovStroke.Thickness = 1
fovStroke.Transparency = 0.6

local menu = Instance.new("Frame")
menu.Name = "Menu"
menu.Position = UDim2.new(0, 12, 0, 60)
menu.Size = UDim2.new(0, 240, 0, 0)
menu.AutomaticSize = Enum.AutomaticSize.Y
menu.BackgroundColor3 = COLOR_BG
menu.BackgroundTransparency = 0.05
menu.BorderSizePixel = 0
menu.Active = true
menu.Draggable = true
menu.Parent = screenGui
Instance.new("UICorner", menu).CornerRadius = UDim.new(0, 14)
local menuStroke = Instance.new("UIStroke", menu)
menuStroke.Color = Color3.fromRGB(70, 70, 90)
menuStroke.Thickness = 1

local menuPadding = Instance.new("UIPadding", menu)
menuPadding.PaddingTop = UDim.new(0, 10)
menuPadding.PaddingBottom = UDim.new(0, 10)
menuPadding.PaddingLeft = UDim.new(0, 10)
menuPadding.PaddingRight = UDim.new(0, 10)

local menuLayout = Instance.new("UIListLayout", menu)
menuLayout.Padding = UDim.new(0, 8)
menuLayout.SortOrder = Enum.SortOrder.LayoutOrder

-- шапка
local header = Instance.new("Frame")
header.LayoutOrder = 0
header.BackgroundTransparency = 1
header.Size = UDim2.new(1, 0, 0, 28)
header.Parent = menu

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Size = UDim2.new(1, -36, 1, 0)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.new(1, 1, 1)
title.Text = "Меню"
title.Parent = header

local collapse = Instance.new("TextButton")
collapse.AnchorPoint = Vector2.new(1, 0.5)
collapse.Position = UDim2.new(1, 0, 0.5, 0)
collapse.Size = UDim2.fromOffset(28, 28)
collapse.BackgroundColor3 = COLOR_ROW
collapse.BorderSizePixel = 0
collapse.AutoButtonColor = true
collapse.Font = Enum.Font.GothamBold
collapse.TextSize = 16
collapse.TextColor3 = Color3.new(1, 1, 1)
collapse.Text = "-"
collapse.Parent = header
Instance.new("UICorner", collapse).CornerRadius = UDim.new(0, 8)

-- контент
local content = Instance.new("Frame")
content.LayoutOrder = 1
content.BackgroundTransparency = 1
content.Size = UDim2.new(1, 0, 0, 0)
content.AutomaticSize = Enum.AutomaticSize.Y
content.Parent = menu

local contentLayout = Instance.new("UIListLayout", content)
contentLayout.Padding = UDim.new(0, 6)
contentLayout.SortOrder = Enum.SortOrder.LayoutOrder

collapse.Activated:Connect(function()
	content.Visible = not content.Visible
	collapse.Text = content.Visible and "-" or "+"
end)

local order = 0

local function addToggle(text, key, onChange)
	order = order + 1

	local row = Instance.new("TextButton")
	row.LayoutOrder = order
	row.AutoButtonColor = false
	row.Text = ""
	row.Size = UDim2.new(1, 0, 0, 38)
	row.BackgroundColor3 = COLOR_ROW
	row.BorderSizePixel = 0
	row.Parent = content
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(12, 0)
	label.Size = UDim2.new(1, -70, 1, 0)
	label.Font = Enum.Font.Gotham
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = text
	label.Parent = row

	local switch = Instance.new("Frame")
	switch.AnchorPoint = Vector2.new(1, 0.5)
	switch.Position = UDim2.new(1, -10, 0.5, 0)
	switch.Size = UDim2.fromOffset(40, 22)
	switch.BorderSizePixel = 0
	switch.Parent = row
	Instance.new("UICorner", switch).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Size = UDim2.fromOffset(18, 18)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BorderSizePixel = 0
	knob.Parent = switch
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local function refresh()
		local on = CONFIG[key]
		switch.BackgroundColor3 = on and COLOR_ON or COLOR_OFF
		knob.Position = UDim2.new(0, on and 20 or 2, 0.5, 0)
	end

	row.Activated:Connect(function()
		CONFIG[key] = not CONFIG[key]
		refresh()
		if onChange then onChange(CONFIG[key]) end
	end)
	refresh()
end

local function addButton(text, callback)
	order = order + 1

	local button = Instance.new("TextButton")
	button.LayoutOrder = order
	button.Size = UDim2.new(1, 0, 0, 38)
	button.BackgroundColor3 = COLOR_ON
	button.BorderSizePixel = 0
	button.Font = Enum.Font.GothamBold
	button.TextSize = 14
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Text = text
	button.Parent = content
	Instance.new("UICorner", button).CornerRadius = UDim.new(0, 10)

	button.Activated:Connect(callback)
end

addToggle("ESP", "ESP")
addToggle("Ники", "ShowNames")
addToggle("Дистанция", "ShowDistance")
addToggle("Авто-наводка", "Aim", function(on)
	if not on then lockedPlayer = nil end
end)
addToggle("Фокус на одном игроке", "LockTarget", function()
	lockedPlayer = nil
end)
addToggle("Авто-стрельба", "AutoFire")
addToggle("Проверка стен", "WallCheck")
addToggle("Друзья = свои", "FriendsAsParty")
addButton("Сменить цель", function()
	lockedPlayer = nil
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == CONFIG.MenuKey then
		menu.Visible = not menu.Visible
	elseif input.KeyCode == CONFIG.SwitchKey then
		lockedPlayer = nil
	end
end)

----------------------------------------------------------------
-- ЦЕЛЬ И НАВОДКА
----------------------------------------------------------------
local function getValidPart(player)
	if player == localPlayer or isSafe(player) then return nil end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local part = character and character:FindFirstChild(CONFIG.TargetPart)
	if humanoid and part and humanoid.Health > 0 then
		return part
	end
	return nil
end

local function isVisible(camera, part)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { localPlayer.Character }

	local origin = camera.CFrame.Position
	local result = workspace:Raycast(origin, part.Position - origin, params)
	return result == nil or result.Instance:IsDescendantOf(part.Parent)
end

local function screenDistance(camera, part)
	local pos, onScreen = camera:WorldToViewportPoint(part.Position)
	if not onScreen then return math.huge end
	local viewport = camera.ViewportSize
	return (Vector2.new(pos.X, pos.Y) - Vector2.new(viewport.X / 2, viewport.Y / 2)).Magnitude
end

local function pickTarget(camera)
	local bestPlayer, bestPart, bestDist = nil, nil, CONFIG.FOV
	for _, player in ipairs(Players:GetPlayers()) do
		local part = getValidPart(player)
		if part then
			local dist = screenDistance(camera, part)
			if dist < bestDist then
				if (not CONFIG.WallCheck) or isVisible(camera, part) then
					bestPlayer, bestPart, bestDist = player, part, dist
				end
			end
		end
	end
	return bestPlayer, bestPart
end

----------------------------------------------------------------
-- ГЛАВНЫЙ ЦИКЛ
----------------------------------------------------------------
local lastShot = 0

RunService.RenderStepped:Connect(function(dt)
	local camera = workspace.CurrentCamera
	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")

	roleTimer = roleTimer + dt
	if roleTimer >= 0.25 then
		roleTimer = 0
		updateRoles()
	end

	-- ESP
	for player, data in pairs(tracked) do
		local root = data.root
		if (not (root and root.Parent)) or isSafe(player) then
			data.highlight.Enabled = false
			data.gui.Enabled = false
		else
			local distance = myRoot and (myRoot.Position - root.Position).Magnitude or 0
			local visible = CONFIG.ESP and distance <= CONFIG.MaxDistance

			local color = getColor(player)
			data.highlight.Enabled = visible
			data.highlight.FillColor = color
			data.highlight.OutlineColor = color

			data.gui.Enabled = visible and (CONFIG.ShowNames or CONFIG.ShowDistance)
			data.label.TextColor3 = color

			local text = ""
			if CONFIG.ShowNames then
				text = player.DisplayName
				if player == lockedPlayer then
					text = "> " .. text .. " <"
				end
			end
			if CONFIG.ShowDistance then
				if text ~= "" then text = text .. "\n" end
				text = text .. string.format("[%d м]", math.floor(distance))
			end
			data.label.Text = text
		end
	end

	-- круг зоны захвата (наводка вынесена в блок "наводка" ниже)
	fovCircle.Visible = CONFIG.Aim
end)

----------------------------------------------------------------
-- ДОПОЛНЕНИЯ (поверх V3). Каждая функция в pcall:
-- если одна сломается, меню и остальное продолжат работать.
-- Ошибки видны красным текстом внизу меню.
----------------------------------------------------------------
local extraErrors = {}
local errorLabel = nil

local function reportError(name, err)
	warn("[ESP] ошибка в " .. name .. ": " .. tostring(err))
	table.insert(extraErrors, name .. ": " .. tostring(err))
	if errorLabel then
		errorLabel.Text = "Ошибки:\n" .. table.concat(extraErrors, "\n")
		errorLabel.Visible = true
	end
end

local function safe(name, fn)
	local ok, err = pcall(fn)
	if not ok then
		reportError(name, err)
	end
end

CONFIG.CarSpeed = 0
CONFIG.Fly = false
CONFIG.FlySpeed = 80
CONFIG.Noclip = false
CONFIG.PoliceWord = ""
CONFIG.MaskWord = ""
CONFIG.SameTeamSafe = false
CONFIG.ItemDetect = false  -- искать полицию по предметам (значок, наручники)
CONFIG.MaskDeep = false    -- глубокий поиск маски по всему телу
CONFIG.SpeedBoost = false -- старая скорость V3 отключена, работает новый ползунок
CONFIG.LootESP = false
CONFIG.FireRadius = 60     -- насколько близко к центру должна быть цель для выстрела (пиксели)
CONFIG.FireByClick = true  -- кроме tool:Activate() ещё и имитировать клик
CONFIG.LockRange = 600     -- дальше этого расстояния цель сбрасывается
CONFIG.Smoothness = 0.6

local restoreNoclip = function() end
local flyUpHeld = false
local flyDownHeld = false
local upButton = nil
local downButton = nil

local lowerCache = {}
local function lowered(w)
	local l = lowerCache[w]
	if not l then
		l = string.lower(w)
		lowerCache[w] = l
	end
	return l
end

local function hasWord(name, list, custom)
	if type(name) ~= "string" then return false end
	local lower = string.lower(name)
	for _, w in ipairs(list) do
		if string.find(lower, lowered(w), 1, true) or string.find(name, w, 1, true) then
			return true
		end
	end
	if custom ~= nil and custom ~= "" then
		if string.find(lower, lowered(custom), 1, true) or string.find(name, custom, 1, true) then
			return true
		end
	end
	return false
end

local describePlayer = function(player)
	return player.Name
end

----------------------------------------------------------------
-- 1. Роли: полицейский / маска (более широкий поиск) + party
----------------------------------------------------------------
safe("роли", function()
	local policeTeamWords = { "police", "полиц", "Полиц", "ПОЛИЦ" }
	local policeItemWords = { "police", "полиц", "Полиц", "ПОЛИЦ", "badge", "handcuff", "наручн", "Наручн" }
	local maskWordList = { "mask", "маск", "Маск", "МАСК", "balaclava", "балаклав", "Балаклав" }
	local partyWords = { "party", "пати", "Пати" }

	local function valueMatches(player, list, custom)
		for _, v in pairs(player:GetAttributes()) do
			if type(v) == "string" and hasWord(v, list, custom) then return true end
		end
		for _, c in ipairs(player:GetChildren()) do
			if c:IsA("StringValue") and hasWord(c.Value, list, custom) then return true end
			if c:IsA("Folder") then
				for _, c2 in ipairs(c:GetChildren()) do
					if c2:IsA("StringValue") and hasWord(c2.Value, list, custom) then return true end
				end
			end
		end
		return false
	end

	local reasons = {} -- [Player] = { police = "...", mask = "..." }

	local function setReason(player, kind, text)
		local r = reasons[player]
		if not r then
			r = {}
			reasons[player] = r
		end
		r[kind] = text
	end

	-- слово "cop" считаем только как отдельное слово (не внутри "scope", "copper")
	local function hasWholeCop(text)
		local cleaned = string.gsub(string.lower(text), "[^%a]", " ")
		cleaned = " " .. cleaned .. " "
		return string.find(cleaned, " cop ", 1, true) ~= nil
			or string.find(cleaned, " cops ", 1, true) ~= nil
	end

	local function policeText(text)
		if type(text) ~= "string" then return false end
		if hasWord(text, policeTeamWords, CONFIG.PoliceWord) then return true end
		return hasWholeCop(text)
	end

	-- смотрим только значения с "ролевыми" названиями (Team, Role, Job...)
	local ROLE_KEYS = { "team", "role", "job", "class", "side", "faction", "group", "status", "команд", "роль", "проф" }
	local function isRoleKey(name)
		local lower = string.lower(name)
		for _, k in ipairs(ROLE_KEYS) do
			if string.find(lower, k, 1, true) then return true end
		end
		return false
	end

	isPolice = function(player)
		if player:GetAttribute("IsPolice") == true or player:GetAttribute("Police") == true then
			setReason(player, "police", "атрибут IsPolice/Police")
			return true
		end
		if player.Team and policeText(player.Team.Name) then
			setReason(player, "police", "команда: " .. player.Team.Name)
			return true
		end
		for k, v in pairs(player:GetAttributes()) do
			if type(v) == "string" and isRoleKey(k) and policeText(v) then
				setReason(player, "police", "атрибут " .. k .. " = " .. v)
				return true
			end
		end
		for _, c in ipairs(player:GetChildren()) do
			if c:IsA("StringValue") and isRoleKey(c.Name) and policeText(c.Value) then
				setReason(player, "police", "значение " .. c.Name .. " = " .. c.Value)
				return true
			end
			if c:IsA("Folder") then
				for _, c2 in ipairs(c:GetChildren()) do
					if c2:IsA("StringValue") and isRoleKey(c2.Name) and policeText(c2.Value) then
						setReason(player, "police", "значение " .. c.Name .. "/" .. c2.Name .. " = " .. c2.Value)
						return true
					end
				end
			end
		end
		-- по предметам только если включено в меню (может давать ложные срабатывания)
		if CONFIG.ItemDetect then
			local character = player.Character
			if character then
				for _, child in ipairs(character:GetChildren()) do
					if hasWord(child.Name, policeItemWords, CONFIG.PoliceWord) then
						setReason(player, "police", "предмет на персонаже: " .. child.Name)
						return true
					end
				end
			end
			local backpack = player:FindFirstChildOfClass("Backpack")
			if backpack then
				for _, tool in ipairs(backpack:GetChildren()) do
					if hasWord(tool.Name, policeItemWords, CONFIG.PoliceWord) then
						setReason(player, "police", "предмет в рюкзаке: " .. tool.Name)
						return true
					end
				end
			end
		end
		setReason(player, "police", nil)
		return false
	end

	local maskScan = {}

	isMasked = function(player)
		if player:GetAttribute("Masked") == true or player:GetAttribute("Mask") == true then
			setReason(player, "mask", "атрибут Masked/Mask игрока")
			return true
		end
		local character = player.Character
		if not character then
			setReason(player, "mask", nil)
			return false
		end
		if character:GetAttribute("Masked") == true or character:GetAttribute("Mask") == true then
			setReason(player, "mask", "атрибут Masked/Mask персонажа")
			return true
		end

		-- обычный поиск: прямые дети персонажа и головы (быстро)
		for _, child in ipairs(character:GetChildren()) do
			if hasWord(child.Name, maskWordList, CONFIG.MaskWord) then
				setReason(player, "mask", "на персонаже: " .. child.Name)
				return true
			end
		end
		local head = character:FindFirstChild("Head")
		if head then
			for _, child in ipairs(head:GetChildren()) do
				if hasWord(child.Name, maskWordList, CONFIG.MaskWord) then
					setReason(player, "mask", "на голове: " .. child.Name)
					return true
				end
			end
		end

		-- глубокий поиск по всему телу (включается в меню, кэш 1.5 сек)
		if CONFIG.MaskDeep then
			local now = os.clock()
			local entry = maskScan[player]
			if entry and entry.char == character and entry.word == CONFIG.MaskWord and now - entry.t < 1.5 then
				if entry.reason then setReason(player, "mask", entry.reason) end
				return entry.value
			end
			local found = false
			local reason = nil
			for _, d in ipairs(character:GetDescendants()) do
				if hasWord(d.Name, maskWordList, CONFIG.MaskWord) then
					found = true
					reason = "глубокий поиск: " .. d:GetFullName()
					break
				end
			end
			maskScan[player] = { t = now, char = character, word = CONFIG.MaskWord, value = found, reason = reason }
			if found then
				setReason(player, "mask", reason)
				return true
			end
		end

		setReason(player, "mask", nil)
		return false
	end

	-- party: любые атрибуты/значения с "party" в названии, одинаковые у вас и у игрока
	local partyCache = {}
	local myParty = {}

	local function collectParty(player)
		local set = {}
		local function consider(name, value)
			if hasWord(name, partyWords, nil) then
				local t = type(value)
				if (t == "string" and value ~= "") or (t == "number" and value ~= 0) then
					set[tostring(value)] = true
				end
			end
		end
		for k, v in pairs(player:GetAttributes()) do
			consider(k, v)
		end
		for _, c in ipairs(player:GetChildren()) do
			if c:IsA("StringValue") or c:IsA("IntValue") or c:IsA("NumberValue") then
				consider(c.Name, c.Value)
			elseif c:IsA("Folder") then
				for _, c2 in ipairs(c:GetChildren()) do
					if c2:IsA("StringValue") or c2:IsA("IntValue") or c2:IsA("NumberValue") then
						consider(c2.Name, c2.Value)
					end
				end
			end
		end
		return set
	end

	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		timer = timer + dt
		if timer < 0.5 then return end
		timer = 0
		myParty = collectParty(localPlayer)
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= localPlayer then
				partyCache[p] = collectParty(p)
			end
		end
	end)

	isSafe = function(player)
		if CONFIG.SameTeamSafe and player.Team ~= nil and player.Team == localPlayer.Team then
			return true
		end
		if CONFIG.FriendsAsParty and friendCache[player.UserId] then
			return true
		end
		local theirs = partyCache[player]
		if theirs then
			for value in pairs(theirs) do
				if myParty[value] then return true end
			end
		end
		return false
	end

	-- диагностика
	describePlayer = function(player)
		local lines = {}
		table.insert(lines, "Игрок: " .. player.Name)
		table.insert(lines, "Роль: " .. tostring(roles[player]))
		table.insert(lines, "Team: " .. (player.Team and player.Team.Name or "нет"))
		local r = reasons[player]
		table.insert(lines, "Полиция: " .. ((r and r.police) or "не найдено"))
		table.insert(lines, "Маска: " .. ((r and r.mask) or "не найдено"))
		for k, v in pairs(player:GetAttributes()) do
			table.insert(lines, "attr " .. k .. " = " .. tostring(v))
		end
		for _, c in ipairs(player:GetChildren()) do
			if c:IsA("ValueBase") then
				table.insert(lines, "val " .. c.Name .. " = " .. tostring(c.Value))
			elseif c:IsA("Folder") then
				for _, c2 in ipairs(c:GetChildren()) do
					if c2:IsA("ValueBase") then
						table.insert(lines, "val " .. c.Name .. "/" .. c2.Name .. " = " .. tostring(c2.Value))
					end
				end
			end
		end
		local character = player.Character
		if character then
			local names = {}
			for i, child in ipairs(character:GetChildren()) do
				if i > 25 then break end
				table.insert(names, child.Name)
			end
			table.insert(lines, "Персонаж: " .. table.concat(names, ", "))
		end
		return table.concat(lines, "\n")
	end
end)

----------------------------------------------------------------
-- 2. Скорость машины (ползунок), полёт, ноуклип
----------------------------------------------------------------
safe("движение", function()
	RunService.Heartbeat:Connect(function(dt)
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local seat = (humanoid and humanoid.SeatPart) or currentSeat
		local seated = seat ~= nil and seat.Parent ~= nil

		if upButton then upButton.Visible = CONFIG.Fly end
		if downButton then downButton.Visible = CONFIG.Fly end

		-- полёт
		if CONFIG.Fly and humanoid and root then
			local camera = workspace.CurrentCamera
			local body = root
			if seated and seat.AssemblyRootPart then
				body = seat.AssemblyRootPart
			end

			local move = camera.CFrame:VectorToObjectSpace(humanoid.MoveDirection)
			local x = move.X
			local z = -move.Z
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then z = z + 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then z = z - 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then x = x + 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then x = x - 1 end
			if seated and seat:IsA("VehicleSeat") then
				z = z + seat.ThrottleFloat
				x = x + seat.SteerFloat
			end

			local up = 0
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) or flyUpHeld then up = up + 1 end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
				or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or flyDownHeld then
				up = up - 1
			end

			local dir = camera.CFrame.RightVector * x + camera.CFrame.LookVector * z + Vector3.new(0, up, 0)
			if dir.Magnitude > 1 then dir = dir.Unit end

			body.AssemblyLinearVelocity = dir * CONFIG.FlySpeed
			body.AssemblyAngularVelocity = Vector3.new(0, 0, 0)

			if not seated then
				humanoid.PlatformStand = true
				local look = camera.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0.01 then
					root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
				end
			end
			return
		elseif humanoid and humanoid.PlatformStand and not seated then
			humanoid.PlatformStand = false
		end

		-- ускорение машины (0 = стандарт)
		if CONFIG.CarSpeed > 0 and seated then
			local gas = false
			if seat:IsA("VehicleSeat") then
				gas = seat.ThrottleFloat > 0
			end
			if not gas then
				gas = UserInputService:IsKeyDown(Enum.KeyCode.W)
			end
			if not gas and humanoid then
				gas = humanoid.MoveDirection.Magnitude > 0.1
			end

			if gas then
				local carRoot = seat.AssemblyRootPart
				if carRoot then
					local v = carRoot.AssemblyLinearVelocity
					local flat = Vector3.new(v.X, 0, v.Z)
					local speed = flat.Magnitude
					local accel = math.max(70, CONFIG.CarSpeed * 0.8)
					if speed > 3 and speed < CONFIG.CarSpeed then
						local newSpeed = math.min(speed + accel * dt, CONFIG.CarSpeed)
						local d = flat.Unit
						carRoot.AssemblyLinearVelocity = Vector3.new(d.X * newSpeed, v.Y, d.Z * newSpeed)
					end
				end
			end
		end
	end)

	-- ноуклип
	local noclipOriginal = {}

	restoreNoclip = function()
		for part, original in pairs(noclipOriginal) do
			if part.Parent then
				part.CanCollide = original
			end
		end
		noclipOriginal = {}
	end

	RunService.Stepped:Connect(function()
		if not CONFIG.Noclip then return end

		local parts = {}
		local character = localPlayer.Character
		if character then
			for _, d in ipairs(character:GetDescendants()) do
				if d:IsA("BasePart") then table.insert(parts, d) end
			end
		end
		local seat = currentSeat
		local stepHumanoid = character and character:FindFirstChildOfClass("Humanoid")
		if stepHumanoid and stepHumanoid.SeatPart then
			seat = stepHumanoid.SeatPart
		end
		if seat and seat.Parent and seat.AssemblyRootPart then
			for _, p in ipairs(seat.AssemblyRootPart:GetConnectedParts(true)) do
				table.insert(parts, p)
			end
		end

		for _, part in ipairs(parts) do
			if noclipOriginal[part] == nil then
				noclipOriginal[part] = part.CanCollide
			end
			part.CanCollide = false
		end
	end)
end)

----------------------------------------------------------------
-- Наводка, фокус на цели, авто-стрельба (исправленная)
-- Работает ПОСЛЕ стандартной камеры Roblox, поэтому не дёргается.
----------------------------------------------------------------
safe("наводка", function()
	local VirtualUser = nil
	pcall(function()
		VirtualUser = game:GetService("VirtualUser")
	end)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true
	rayParams.RespectCanCollide = true -- невидимые детали без коллизии не считаются стеной

	local function lineClear(camera, part, character)
		local origin = camera.CFrame.Position
		local result = workspace:Raycast(origin, part.Position - origin, rayParams)
		return result == nil or result.Instance:IsDescendantOf(character)
	end

	-- голова, а если её не видно, то торс
	local function getAimPart(camera, character)
		local names = { CONFIG.TargetPart, "HumanoidRootPart" }
		for _, name in ipairs(names) do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				if (not CONFIG.WallCheck) or lineClear(camera, part, character) then
					return part
				end
			end
		end
		return nil
	end

	local function getAliveCharacter(player)
		if player == localPlayer or isSafe(player) then return nil end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") then
			return character
		end
		return nil
	end

	local function screenDist(camera, position)
		local p, onScreen = camera:WorldToViewportPoint(position)
		if (not onScreen) or p.Z < 0 then return math.huge end
		local vp = camera.ViewportSize
		return (Vector2.new(p.X, p.Y) - Vector2.new(vp.X / 2, vp.Y / 2)).Magnitude
	end

	local unseenTime = 0
	local lastShotTime = 0
	local aimLook = nil

	local function fire(character)
		local tool = character:FindFirstChildOfClass("Tool")
		if tool then
			pcall(function() tool:Activate() end)
		end
		if CONFIG.FireByClick and VirtualUser then
			pcall(function()
				local cf = workspace.CurrentCamera.CFrame
				VirtualUser:Button1Down(Vector2.new(0, 0), cf)
				VirtualUser:Button1Up(Vector2.new(0, 0), cf)
			end)
		end
	end

	local function aimStep(dt)
		if not CONFIG.Aim then
			lockedPlayer = nil
			unseenTime = 0
			aimLook = nil
			return
		end

		local camera = workspace.CurrentCamera
		local myChar = localPlayer.Character
		if not camera or not myChar then return end
		rayParams.FilterDescendantsInstances = { myChar }

		local targetPart = nil

		-- 1) держим уже выбранную цель
		if CONFIG.LockTarget and lockedPlayer then
			local character = getAliveCharacter(lockedPlayer)
			if character then
				local root = character:FindFirstChild("HumanoidRootPart")
				if (root.Position - camera.CFrame.Position).Magnitude > CONFIG.LockRange then
					lockedPlayer = nil
				else
					targetPart = getAimPart(camera, character)
					if targetPart then
						unseenTime = 0
					else
						unseenTime = unseenTime + dt
						if unseenTime > 1.5 then
							lockedPlayer = nil
							unseenTime = 0
						end
					end
				end
			else
				lockedPlayer = nil
				unseenTime = 0
			end
		end

		-- 2) ищем новую: ближайшую к центру экрана в круге
		if not lockedPlayer then
			local bestPlayer, bestPart, bestDist = nil, nil, CONFIG.FOV
			for _, player in ipairs(Players:GetPlayers()) do
				local character = getAliveCharacter(player)
				if character then
					local part = getAimPart(camera, character)
					if part then
						local d = screenDist(camera, part.Position)
						if d < bestDist then
							bestPlayer, bestPart, bestDist = player, part, d
						end
					end
				end
			end
			targetPart = bestPart
			if CONFIG.LockTarget then
				lockedPlayer = bestPlayer
			end
		end

		if not targetPart then
			aimLook = nil
			return
		end

		-- наведение: сглаживаем от СВОЕГО прошлого направления, а не от
		-- направления стандартной камеры (из-за этого раньше всё тряслось)
		local camPos = camera.CFrame.Position
		local toTarget = targetPart.Position - camPos
		if toTarget.Magnitude < 1.5 then return end
		local goalDir = toTarget.Unit

		if not aimLook then
			aimLook = camera.CFrame.LookVector
		end
		local smooth = math.clamp(CONFIG.Smoothness, 0.01, 1)
		local alpha = 1 - (1 - smooth) ^ (dt * 60)
		local newLook = aimLook:Lerp(goalDir, alpha)
		if newLook.Magnitude < 0.05 then
			newLook = goalDir
		end
		aimLook = newLook.Unit
		camera.CFrame = CFrame.lookAt(camPos, camPos + aimLook)

		-- авто-стрельба
		if CONFIG.AutoFire then
			local now = os.clock()
			if screenDist(camera, targetPart.Position) <= CONFIG.FireRadius
				and now - lastShotTime >= CONFIG.FireDelay then
				lastShotTime = now
				fire(myChar)
			end
		end
	end

	RunService:BindToRenderStep("ESPAimAssist", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local ok, err = pcall(aimStep, dt)
		if not ok then
			reportError("наводка (цикл)", err)
			RunService:UnbindFromRenderStep("ESPAimAssist")
		end
	end)
end)

----------------------------------------------------------------
-- 4. Новые строки в меню (оформление как в V3)
----------------------------------------------------------------
safe("меню: кнопки полёта", function()
	local function makeHoldButton(text, yOffset, setter)
		local button = Instance.new("TextButton")
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -20, 0.5, yOffset)
		button.Size = UDim2.fromOffset(56, 56)
		button.BackgroundColor3 = COLOR_BG
		button.BackgroundTransparency = 0.2
		button.BorderSizePixel = 0
		button.AutoButtonColor = false
		button.Font = Enum.Font.GothamBold
		button.TextSize = 22
		button.TextColor3 = Color3.new(1, 1, 1)
		button.Text = text
		button.Visible = false
		button.Parent = screenGui
		Instance.new("UICorner", button).CornerRadius = UDim.new(1, 0)
		local stroke = Instance.new("UIStroke", button)
		stroke.Color = COLOR_ON
		stroke.Thickness = 2

		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch then
				setter(true)
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						setter(false)
					end
				end)
			end
		end)
		return button
	end

	upButton = makeHoldButton("^", -36, function(v) flyUpHeld = v end)
	downButton = makeHoldButton("v", 36, function(v) flyDownHeld = v end)
end)

-- красный текст с ошибками (виден только если что-то сломалось)
safe("меню: ошибки", function()
	order = order + 1
	errorLabel = Instance.new("TextLabel")
	errorLabel.LayoutOrder = order + 1000
	errorLabel.BackgroundTransparency = 1
	errorLabel.Size = UDim2.new(1, 0, 0, 0)
	errorLabel.AutomaticSize = Enum.AutomaticSize.Y
	errorLabel.Font = Enum.Font.Code
	errorLabel.TextSize = 11
	errorLabel.TextColor3 = Color3.fromRGB(255, 90, 90)
	errorLabel.TextWrapped = true
	errorLabel.TextXAlignment = Enum.TextXAlignment.Left
	errorLabel.Visible = #extraErrors > 0
	errorLabel.Text = "Ошибки:\n" .. table.concat(extraErrors, "\n")
	errorLabel.Parent = content
end)

----------------------------------------------------------------
-- 5. Новое меню: квадратное, вкладки ESP | Аим | Транспорт | Остальное.
-- Свёрнутое меню превращается в круглую кнопку.
-- Старое меню удаляется ТОЛЬКО если новое построилось без ошибок.
----------------------------------------------------------------
safe("новое меню", function()
	local MENU_W, MENU_H = 310, 340
	local TAB_NAMES = { "ESP", "Аим", "Транспорт", "Остальное" }

	local gui = Instance.new("ScreenGui")
	gui.Name = "ESPMenuTabs"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	local built, buildErr = pcall(function()
		local win = Instance.new("Frame")
		win.Name = "Window"
		win.Position = UDim2.new(0, 12, 0, 70)
		win.Size = UDim2.fromOffset(MENU_W, MENU_H)
		win.BackgroundColor3 = COLOR_BG
		win.BackgroundTransparency = 0.05
		win.BorderSizePixel = 0
		win.Parent = gui
		Instance.new("UICorner", win).CornerRadius = UDim.new(0, 14)
		local winStroke = Instance.new("UIStroke", win)
		winStroke.Color = Color3.fromRGB(70, 70, 90)
		winStroke.Thickness = 1

		local bubble = Instance.new("TextButton")
		bubble.Name = "Bubble"
		bubble.Size = UDim2.fromOffset(52, 52)
		bubble.Position = win.Position
		bubble.BackgroundColor3 = COLOR_ON
		bubble.BorderSizePixel = 0
		bubble.AutoButtonColor = false
		bubble.Active = true
		bubble.Font = Enum.Font.GothamBold
		bubble.TextSize = 13
		bubble.TextColor3 = Color3.new(1, 1, 1)
		bubble.Text = "Меню"
		bubble.Visible = false
		bubble.Parent = gui
		Instance.new("UICorner", bubble).CornerRadius = UDim.new(1, 0)
		local bubbleStroke = Instance.new("UIStroke", bubble)
		bubbleStroke.Color = Color3.new(1, 1, 1)
		bubbleStroke.Transparency = 0.6

		local function viewport()
			local cam = workspace.CurrentCamera
			local v = cam and cam.ViewportSize or Vector2.new(800, 600)
			if v.X < 100 or v.Y < 100 then v = Vector2.new(800, 600) end
			return v
		end

		local function fitWindow()
			local vp = viewport()
			local w = math.max(220, math.min(MENU_W, vp.X - 20))
			local h = math.max(240, math.min(MENU_H, vp.Y - 20))
			win.Size = UDim2.fromOffset(w, h)
			local x = math.clamp(win.Position.X.Offset, 0, math.max(0, vp.X - w))
			local y = math.clamp(win.Position.Y.Offset, 0, math.max(0, vp.Y - h))
			win.Position = UDim2.fromOffset(x, y)
		end

		local function setOpen(open)
			if open then
				win.Position = bubble.Position
				fitWindow()
				win.Visible = true
				bubble.Visible = false
			else
				bubble.Position = win.Position
				win.Visible = false
				bubble.Visible = true
			end
		end

		-- перетаскивание (нажатие обрабатывается отдельно через Activated)
		local function makeDraggable(handle, target)
			local state = { moved = false }
			local dragging = false
			local dragStart = Vector2.new(0, 0)
			local startPos = target.Position

			handle.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch then
					dragging = true
					state.moved = false
					dragStart = Vector2.new(input.Position.X, input.Position.Y)
					startPos = target.Position
				end
			end)
			UserInputService.InputChanged:Connect(function(input)
				if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
					or input.UserInputType == Enum.UserInputType.Touch) then
					local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
					if delta.Magnitude > 8 then state.moved = true end
					if state.moved then
						target.Position = UDim2.new(
							startPos.X.Scale, startPos.X.Offset + delta.X,
							startPos.Y.Scale, startPos.Y.Offset + delta.Y
						)
					end
				end
			end)
			UserInputService.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch then
					dragging = false
				end
			end)
			return state
		end

		-- шапка
		local header = Instance.new("Frame")
		header.BackgroundTransparency = 1
		header.Active = true
		header.Position = UDim2.fromOffset(10, 8)
		header.Size = UDim2.new(1, -20, 0, 30)
		header.Parent = win

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Size = UDim2.new(1, -40, 1, 0)
		title.Font = Enum.Font.GothamBold
		title.TextSize = 16
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = Color3.new(1, 1, 1)
		title.Text = "Меню"
		title.Parent = header

		local closeButton = Instance.new("TextButton")
		closeButton.AnchorPoint = Vector2.new(1, 0.5)
		closeButton.Position = UDim2.new(1, 0, 0.5, 0)
		closeButton.Size = UDim2.fromOffset(30, 30)
		closeButton.BackgroundColor3 = COLOR_ROW
		closeButton.BorderSizePixel = 0
		closeButton.Font = Enum.Font.GothamBold
		closeButton.TextSize = 16
		closeButton.TextColor3 = Color3.new(1, 1, 1)
		closeButton.Text = "-"
		closeButton.Parent = header
		Instance.new("UICorner", closeButton).CornerRadius = UDim.new(1, 0)
		closeButton.Activated:Connect(function()
			setOpen(false)
		end)

		makeDraggable(header, win)
		local bubbleDrag = makeDraggable(bubble, bubble)
		bubble.Activated:Connect(function()
			if not bubbleDrag.moved then
				setOpen(true)
			end
		end)

		-- вкладки
		local tabBar = Instance.new("Frame")
		tabBar.BackgroundTransparency = 1
		tabBar.Position = UDim2.fromOffset(10, 44)
		tabBar.Size = UDim2.new(1, -20, 0, 40)
		tabBar.Parent = win

		local pages = {}
		local tabButtons = {}

		local function selectTab(name)
			for n, p in pairs(pages) do
				p.frame.Visible = (n == name)
			end
			for n, b in pairs(tabButtons) do
				b.BackgroundColor3 = (n == name) and COLOR_ON or COLOR_ROW
			end
		end

		for i, name in ipairs(TAB_NAMES) do
			local button = Instance.new("TextButton")
			button.Size = UDim2.new(0.25, -6, 1, 0)
			button.Position = UDim2.new((i - 1) * 0.25, 3, 0, 0)
			button.BackgroundColor3 = COLOR_ROW
			button.BorderSizePixel = 0
			button.Font = Enum.Font.GothamBold
			button.TextSize = 11
			button.TextColor3 = Color3.new(1, 1, 1)
			button.Text = name
			button.Parent = tabBar
			Instance.new("UICorner", button).CornerRadius = UDim.new(0, 8)
			tabButtons[name] = button
			button.Activated:Connect(function()
				selectTab(name)
			end)

			local frame = Instance.new("ScrollingFrame")
			frame.BackgroundTransparency = 1
			frame.BorderSizePixel = 0
			frame.Position = UDim2.fromOffset(10, 92)
			frame.Size = UDim2.new(1, -20, 1, -102)
			frame.ScrollBarThickness = 4
			frame.CanvasSize = UDim2.new(0, 0, 0, 0)
			frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
			frame.Visible = false
			frame.Parent = win

			local layout = Instance.new("UIListLayout", frame)
			layout.Padding = UDim.new(0, 6)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			local pad = Instance.new("UIPadding", frame)
			pad.PaddingRight = UDim.new(0, 6)

			pages[name] = { frame = frame, order = 0 }
		end

		local function nextOrder(page)
			page.order = page.order + 1
			return page.order
		end

		local function rowToggle(pageName, text, key, onChange)
			local page = pages[pageName]

			local row = Instance.new("TextButton")
			row.LayoutOrder = nextOrder(page)
			row.AutoButtonColor = false
			row.Text = ""
			row.Size = UDim2.new(1, 0, 0, 38)
			row.BackgroundColor3 = COLOR_ROW
			row.BorderSizePixel = 0
			row.Parent = page.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 0)
			label.Size = UDim2.new(1, -70, 1, 0)
			label.Font = Enum.Font.Gotham
			label.TextSize = 14
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = Color3.new(1, 1, 1)
			label.Text = text
			label.Parent = row

			local switch = Instance.new("Frame")
			switch.AnchorPoint = Vector2.new(1, 0.5)
			switch.Position = UDim2.new(1, -10, 0.5, 0)
			switch.Size = UDim2.fromOffset(40, 22)
			switch.BorderSizePixel = 0
			switch.Parent = row
			Instance.new("UICorner", switch).CornerRadius = UDim.new(1, 0)

			local knob = Instance.new("Frame")
			knob.AnchorPoint = Vector2.new(0, 0.5)
			knob.Size = UDim2.fromOffset(18, 18)
			knob.BackgroundColor3 = Color3.new(1, 1, 1)
			knob.BorderSizePixel = 0
			knob.Parent = switch
			Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

			local function refresh()
				local on = CONFIG[key]
				switch.BackgroundColor3 = on and COLOR_ON or COLOR_OFF
				knob.Position = UDim2.new(0, on and 20 or 2, 0.5, 0)
			end

			row.Activated:Connect(function()
				CONFIG[key] = not CONFIG[key]
				refresh()
				if onChange then onChange(CONFIG[key]) end
			end)
			refresh()
		end

		local function rowButton(pageName, text, callback)
			local page = pages[pageName]

			local button = Instance.new("TextButton")
			button.LayoutOrder = nextOrder(page)
			button.Size = UDim2.new(1, 0, 0, 38)
			button.BackgroundColor3 = COLOR_ON
			button.BorderSizePixel = 0
			button.Font = Enum.Font.GothamBold
			button.TextSize = 14
			button.TextColor3 = Color3.new(1, 1, 1)
			button.Text = text
			button.Parent = page.frame
			Instance.new("UICorner", button).CornerRadius = UDim.new(0, 10)
			button.Activated:Connect(callback)
		end

		local function rowSlider(pageName, text, key, minV, maxV, step, formatFn, onChange)
			local page = pages[pageName]

			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(page)
			row.Size = UDim2.new(1, 0, 0, 58)
			row.BackgroundColor3 = COLOR_ROW
			row.BorderSizePixel = 0
			row.Parent = page.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 4)
			label.Size = UDim2.new(1, -24, 0, 22)
			label.Font = Enum.Font.Gotham
			label.TextSize = 14
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = Color3.new(1, 1, 1)
			label.Parent = row

			local track = Instance.new("Frame")
			track.Position = UDim2.new(0, 14, 0, 38)
			track.Size = UDim2.new(1, -28, 0, 8)
			track.BackgroundColor3 = COLOR_OFF
			track.BorderSizePixel = 0
			track.Parent = row
			Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

			local fill = Instance.new("Frame")
			fill.BackgroundColor3 = COLOR_ON
			fill.BorderSizePixel = 0
			fill.Parent = track
			Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

			local knob = Instance.new("Frame")
			knob.AnchorPoint = Vector2.new(0.5, 0.5)
			knob.Size = UDim2.fromOffset(18, 18)
			knob.BackgroundColor3 = Color3.new(1, 1, 1)
			knob.BorderSizePixel = 0
			knob.Parent = track
			Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

			local function refresh()
				local alpha = math.clamp((CONFIG[key] - minV) / (maxV - minV), 0, 1)
				fill.Size = UDim2.new(alpha, 0, 1, 0)
				knob.Position = UDim2.new(alpha, 0, 0.5, 0)
				label.Text = text .. ": " .. formatFn(CONFIG[key])
			end

			local hit = Instance.new("TextButton")
			hit.BackgroundTransparency = 1
			hit.Text = ""
			hit.Position = UDim2.new(0, 0, 0, 26)
			hit.Size = UDim2.new(1, 0, 0, 32)
			hit.Parent = row

			local dragging = false

			local function setFromX(x)
				local alpha = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
				local value = minV + alpha * (maxV - minV)
				value = math.floor(value / step + 0.5) * step
				value = math.clamp(value, minV, maxV)
				CONFIG[key] = value
				refresh()
				if onChange then onChange(value) end
			end

			hit.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch then
					dragging = true
					page.frame.ScrollingEnabled = false
					setFromX(input.Position.X)
				end
			end)
			UserInputService.InputChanged:Connect(function(input)
				if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
					or input.UserInputType == Enum.UserInputType.Touch) then
					setFromX(input.Position.X)
				end
			end)
			UserInputService.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1
					or input.UserInputType == Enum.UserInputType.Touch then
					dragging = false
					page.frame.ScrollingEnabled = true
				end
			end)

			refresh()
		end

		local function rowTextBox(pageName, text, key)
			local page = pages[pageName]

			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(page)
			row.Size = UDim2.new(1, 0, 0, 62)
			row.BackgroundColor3 = COLOR_ROW
			row.BorderSizePixel = 0
			row.Parent = page.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 4)
			label.Size = UDim2.new(1, -24, 0, 20)
			label.Font = Enum.Font.Gotham
			label.TextSize = 13
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = Color3.new(1, 1, 1)
			label.Text = text
			label.Parent = row

			local box = Instance.new("TextBox")
			box.Position = UDim2.new(0, 10, 0, 28)
			box.Size = UDim2.new(1, -20, 0, 28)
			box.BackgroundColor3 = COLOR_BG
			box.BorderSizePixel = 0
			box.Font = Enum.Font.Gotham
			box.TextSize = 13
			box.TextColor3 = Color3.new(1, 1, 1)
			box.PlaceholderText = "слово из названия..."
			box.PlaceholderColor3 = Color3.fromRGB(140, 140, 150)
			box.ClearTextOnFocus = false
			box.Text = CONFIG[key]
			box.Parent = row
			Instance.new("UICorner", box).CornerRadius = UDim.new(0, 8)

			box.FocusLost:Connect(function()
				CONFIG[key] = box.Text
			end)
		end

		local function rowText(pageName, text, color, size, mono)
			local page = pages[pageName]
			local label = Instance.new("TextLabel")
			label.LayoutOrder = nextOrder(page)
			label.BackgroundTransparency = 1
			label.Size = UDim2.new(1, 0, 0, 0)
			label.AutomaticSize = Enum.AutomaticSize.Y
			label.Font = mono and Enum.Font.Code or Enum.Font.Gotham
			label.TextSize = size
			label.TextColor3 = color
			label.TextWrapped = true
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextYAlignment = Enum.TextYAlignment.Top
			label.Text = text
			label.Parent = page.frame
			return label
		end

		----- вкладка ESP -----
		rowToggle("ESP", "ESP", "ESP")
		rowToggle("ESP", "Ники", "ShowNames")
		rowToggle("ESP", "Дистанция", "ShowDistance")
		rowToggle("ESP", "Лут в зданиях", "LootESP")
		rowToggle("ESP", "Друзья = свои", "FriendsAsParty")
		rowToggle("ESP", "Своя команда = свои", "SameTeamSafe")

		----- вкладка Аим -----
		rowToggle("Аим", "Авто-наводка", "Aim", function(on)
			if not on then lockedPlayer = nil end
		end)
		rowToggle("Аим", "Фокус на одном", "LockTarget", function()
			lockedPlayer = nil
		end)
		rowToggle("Аим", "Авто-стрельба", "AutoFire")
		rowToggle("Аим", "Авто-клик при стрельбе", "FireByClick")
		rowToggle("Аим", "Проверка стен", "WallCheck")
		rowSlider("Аим", "Скорость наводки", "Smoothness", 0.05, 1, 0.05, function(v)
			return string.format("%d%%", math.floor(v * 100 + 0.5))
		end)
		rowSlider("Аим", "Размер круга", "FOV", 50, 400, 10, function(v)
			return tostring(v)
		end, function(v)
			fovCircle.Size = UDim2.fromOffset(v * 2, v * 2)
		end)
		rowButton("Аим", "Сменить цель", function()
			lockedPlayer = nil
		end)

		----- вкладка Транспорт -----
		rowSlider("Транспорт", "Скорость машины", "CarSpeed", 0, 1000, 10, function(v)
			if v == 0 then return "стандарт" end
			return tostring(v)
		end)
		rowToggle("Транспорт", "Полёт", "Fly")
		rowSlider("Транспорт", "Скорость полёта", "FlySpeed", 10, 500, 10, function(v)
			return tostring(v)
		end)
		rowToggle("Транспорт", "Ноуклип (сквозь стены)", "Noclip", function(on)
			if not on then restoreNoclip() end
		end)

		----- вкладка Остальное -----
		rowToggle("Остальное", "Полиция: искать по предметам", "ItemDetect")
		rowToggle("Остальное", "Маска: глубокий поиск", "MaskDeep")
		rowTextBox("Остальное", "Слово для полиции (если ник не синий)", "PoliceWord")
		rowTextBox("Остальное", "Слово для маски (если ник не красный)", "MaskWord")

		local diagIndex = 0
		local diagLabel = nil
		rowButton("Остальное", "Диагностика игрока", function()
			local list = {}
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= localPlayer then table.insert(list, p) end
			end
			if #list == 0 then
				diagLabel.Text = "Других игроков нет"
				return
			end
			diagIndex = diagIndex % #list + 1
			updateRoles()
			diagLabel.Text = describePlayer(list[diagIndex])
		end)
		diagLabel = rowText("Остальное", "Нажми кнопку: покажет, что скрипт видит у игрока.",
			Color3.fromRGB(200, 220, 255), 12, true)
		local function describeVehicle()
			local character = localPlayer.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local seat = humanoid and humanoid.SeatPart
			if not seat then
				return "Ты не сидишь в машине (SeatPart пуст). Сядь в машину и нажми снова."
			end
			local lines = {}
			table.insert(lines, "Сиденье: " .. seat.ClassName .. "\n" .. seat:GetFullName())
			if seat:IsA("VehicleSeat") then
				table.insert(lines, string.format("MaxSpeed=%s Torque=%s Throttle=%s",
					tostring(seat.MaxSpeed), tostring(seat.Torque), tostring(seat.ThrottleFloat)))
			end
			local root = seat.AssemblyRootPart
			if root then
				table.insert(lines, "Корень машины: " .. root:GetFullName())
				table.insert(lines, string.format("Масса=%.0f  скорость=%.1f  Anchored=%s",
					root.AssemblyMass, root.AssemblyLinearVelocity.Magnitude, tostring(root.Anchored)))
				local ok, owner = pcall(function()
					return root:GetNetworkOwner()
				end)
				table.insert(lines, "Сетевой владелец: " .. (ok and tostring(owner) or "недоступно"))
			else
				table.insert(lines, "AssemblyRootPart нет")
			end
			for k, v in pairs(seat:GetAttributes()) do
				table.insert(lines, "attr " .. k .. " = " .. tostring(v))
			end
			return table.concat(lines, "\n")
		end

		local vehicleLabel = nil
		rowButton("Остальное", "Диагностика машины", function()
			vehicleLabel.Text = describeVehicle()
		end)
		vehicleLabel = rowText("Остальное", "Сядь в машину и нажми кнопку выше.",
			Color3.fromRGB(255, 220, 160), 12, true)

		rowText("Остальное", "Доп. функции загружены", Color3.fromRGB(90, 220, 120), 12, false)

		local newErrors = rowText("Остальное", "", Color3.fromRGB(255, 90, 90), 11, true)
		if #extraErrors > 0 then
			newErrors.Text = "Ошибки:\n" .. table.concat(extraErrors, "\n")
		end
		errorLabel = newErrors

		UserInputService.InputBegan:Connect(function(input, processed)
			if processed then return end
			if input.KeyCode == CONFIG.MenuKey then
				setOpen(not win.Visible)
			end
		end)

		selectTab("ESP")
		fitWindow()
	end)

	if not built then
		gui:Destroy()
		error(buildErr, 0)
	end

	-- новое меню готово: старое (длинное) убираем
	menu:Destroy()
end)

print("[ESP] дополнения загружены")

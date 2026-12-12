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
			data.highlight.Enabled = visible and (CONFIG.Highlight ~= false)
			data.highlight.FillColor = color
			data.highlight.OutlineColor = color

			data.gui.Enabled = visible and (CONFIG.ShowNames or CONFIG.ShowDistance)
			data.label.TextColor3 = color
			data.label.TextSize = CONFIG.NameSize or 14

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
	fovCircle.Visible = CONFIG.Aim and (CONFIG.ShowFov ~= false)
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

CONFIG.Highlight = true
CONFIG.Boxes = true
CONFIG.HealthBar = true
CONFIG.WeaponInfo = true
CONFIG.NameSize = 12
CONFIG.ShowFov = true
CONFIG.MaxAimDistance = 500
CONFIG.AimGroups = { Head = true, Body = false, Arms = false, Legs = false }
CONFIG.AimBind = ""         -- "K:E" (клавиша) или "M:MouseButton2" (кнопка мыши)
CONFIG.AimBindHold = true   -- true = держать, false = переключатель
CONFIG.AimButton = false    -- круглая кнопка AIM на экране (для телефона)
CONFIG.PlayerList = false
CONFIG.LootWords = "loot,steal,rob,grab,take,collect,ограб,укра,взя,забр,собр,лут"
CONFIG.AutoLoadConfig = true

-- по умолчанию всё выключено: включаешь сам в меню
CONFIG.ESP = false
CONFIG.ShowNames = false
CONFIG.ShowDistance = false
CONFIG.Highlight = false
CONFIG.Boxes = false
CONFIG.HealthBar = false
CONFIG.WeaponInfo = false
CONFIG.InventoryLoot = false   -- деньги / лут в инвентаре игроков
CONFIG.PartySafe = true        -- party из игры = свои
CONFIG.FriendsAsParty = false  -- друзья Roblox = свои
CONFIG.SameTeamSafe = false    -- игроки той же Team = свои
CONFIG.AimBindHold = false     -- наводка включается нажатием (переключатель)
CONFIG.LootRange = 3000        -- радиус лута, 3000 = вся карта
CONFIG.LootExclude = "ammo,патрон,reload,перезаряд"

local lootDiag = function() return "" end
local playerMoney = function() return nil end

local function moneyShort(n)
	if n >= 1000000 then
		local v = n / 1000000
		return ((v == math.floor(v)) and tostring(v) or string.format("%.1f", v)) .. "M$"
	elseif n >= 1000 then
		local v = n / 1000
		return ((v == math.floor(v)) and tostring(v) or string.format("%.1f", v)) .. "K$"
	end
	return tostring(math.floor(n)) .. "$"
end


local aimGate = function() return true end
local bindApi = {
	startCapture = function() end,
	label = function() return "не задан" end,
}
local configApi = {
	save = function() return false, "не готово" end,
	load = function() return false, "не готово" end,
}
local refreshers = {}
local lootInfo = function() return "Лут: не запускался" end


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
		local theirs = CONFIG.PartySafe and partyCache[player] or nil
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
		local tool = character and character:FindFirstChildOfClass("Tool")
		if tool then
			table.insert(lines, "Оружие: " .. tool.Name)
			for k, v in pairs(tool:GetAttributes()) do
				table.insert(lines, "  tool attr " .. k .. " = " .. tostring(v))
			end
			for _, d in ipairs(tool:GetDescendants()) do
				if d:IsA("ValueBase") then
					table.insert(lines, "  tool val " .. d.Name .. " = " .. tostring(d.Value))
				end
			end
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

		-- ускорение машины (0 = стандарт): только ВПЕРЁД и только пока держишь газ
		if CONFIG.CarSpeed > 0 and seated then
			local carRoot = seat.AssemblyRootPart
			if carRoot then
				local look = seat.CFrame.LookVector
				local forward = Vector3.new(look.X, 0, look.Z)
				if forward.Magnitude > 0.1 then
					forward = forward.Unit
					local gas = false
					if seat:IsA("VehicleSeat") then
						gas = seat.ThrottleFloat > 0.1
					else
						gas = UserInputService:IsKeyDown(Enum.KeyCode.W)
						if not gas and humanoid then
							gas = humanoid.MoveDirection:Dot(forward) > 0.5
						end
					end

					if gas then
						local v = carRoot.AssemblyLinearVelocity
						local flat = Vector3.new(v.X, 0, v.Z)
						local forwardSpeed = flat:Dot(forward)
						local accel = math.max(70, CONFIG.CarSpeed * 0.8)
						if forwardSpeed > 5 and forwardSpeed < CONFIG.CarSpeed then
							local newForward = math.min(forwardSpeed + accel * dt, CONFIG.CarSpeed)
							local lateral = flat - forward * forwardSpeed
							local newFlat = lateral + forward * newForward
							carRoot.AssemblyLinearVelocity = Vector3.new(newFlat.X, v.Y, newFlat.Z)
						end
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
	local GROUP_ORDER = { "Head", "Body", "Arms", "Legs" }
	local GROUP_PARTS = {
		Head = { "Head" },
		Body = { "UpperTorso", "Torso", "LowerTorso", "HumanoidRootPart" },
		Arms = { "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand", "Left Arm", "Right Arm" },
		Legs = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot", "Left Leg", "Right Leg" },
	}

	-- выбранные в меню части тела по приоритету: голова, тело, руки, ноги
	local function getAimPart(camera, character)
		local anySelected = false
		for _, group in ipairs(GROUP_ORDER) do
			if CONFIG.AimGroups[group] then
				anySelected = true
				for _, name in ipairs(GROUP_PARTS[group]) do
					local part = character:FindFirstChild(name)
					if part and part:IsA("BasePart") then
						if (not CONFIG.WallCheck) or lineClear(camera, part, character) then
							return part
						end
					end
				end
			end
		end
		if not anySelected then
			local head = character:FindFirstChild("Head")
			if head and ((not CONFIG.WallCheck) or lineClear(camera, head, character)) then
				return head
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
		if not (CONFIG.Aim and aimGate()) then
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
				if (root.Position - camera.CFrame.Position).Magnitude > CONFIG.MaxAimDistance then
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
				if character and (character.HumanoidRootPart.Position - camera.CFrame.Position).Magnitude <= CONFIG.MaxAimDistance then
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
-- 6. Оверлей игроков: боксы, здоровье, оружие, патроны, деньги в инвентаре
----------------------------------------------------------------
safe("оверлей игроков", function()
	local overlays = {}
	local AMMO_KEYS = { "ammo", "currentammo", "clip", "mag", "magazine", "bullets", "rounds", "ammoinclip", "clipammo" }
	local RESERVE_KEYS = { "reserve", "reserveammo", "totalammo", "storedammo", "maxammo", "spareammo" }
	local RELOAD_KEYS = { "reloading", "isreloading", "reload" }
	local MONEY_KEYS = { "money", "cash", "coins", "stolen", "loot", "bag", "bagmoney", "carrying", "wallet", "dollars", "balance" }
	local ITEM_VALUE_KEYS = { "value", "price", "money", "cash", "amount", "worth", "reward" }

	local function keyIn(list, name)
		return table.find(list, string.lower(name)) ~= nil
	end

	local function readNumber(holder, keys, deep)
		for k, v in pairs(holder:GetAttributes()) do
			if type(v) == "number" and keyIn(keys, k) then return v end
		end
		if deep then
			for _, d in ipairs(holder:GetDescendants()) do
				if (d:IsA("NumberValue") or d:IsA("IntValue")) and keyIn(keys, d.Name) then
					return d.Value
				end
			end
		end
		return nil
	end

	local function readReloading(holder)
		for k, v in pairs(holder:GetAttributes()) do
			if v == true and keyIn(RELOAD_KEYS, k) then return true end
		end
		for _, d in ipairs(holder:GetDescendants()) do
			if d:IsA("BoolValue") and d.Value and keyIn(RELOAD_KEYS, d.Name) then return true end
		end
		return false
	end

	-- сколько денег / лута у игрока в инвентаре (nil, если ничего не нашли)
	local function scanMoney(player)
		local holders = { player }
		if player.Character then table.insert(holders, player.Character) end
		for _, holder in ipairs(holders) do
			local v = readNumber(holder, MONEY_KEYS, false)
			if v then return v end
		end
		for _, c in ipairs(player:GetChildren()) do
			if (c:IsA("IntValue") or c:IsA("NumberValue")) and keyIn(MONEY_KEYS, c.Name) then
				return c.Value
			end
			if c:IsA("Folder") then
				for _, c2 in ipairs(c:GetChildren()) do
					if (c2:IsA("IntValue") or c2:IsA("NumberValue")) and keyIn(MONEY_KEYS, c2.Name) then
						return c2.Value
					end
				end
			end
		end
		local total, found = 0, false
		local containers = { player:FindFirstChildOfClass("Backpack"), player.Character }
		for _, container in pairs(containers) do
			for _, tool in ipairs(container:GetChildren()) do
				if tool:IsA("Tool") then
					local v = readNumber(tool, ITEM_VALUE_KEYS, true)
					if v then
						total = total + v
						found = true
					end
				end
			end
		end
		if found then return total end
		return nil
	end

	local moneyCache = {}
	playerMoney = function(player)
		local entry = moneyCache[player]
		local now = os.clock()
		if entry and now - entry.t < 0.5 then return entry.v end
		local ok, v = pcall(scanMoney, player)
		if not ok then v = nil end
		moneyCache[player] = { t = now, v = v }
		return v
	end

	-- размеры в студах: весь оверлей и бокс внутри него
	local GW, GH = 7, 8.5
	local BW, BH = 3.4, 5.8

	local function createOverlay(root)
		local gui = Instance.new("BillboardGui")
		gui.Name = "ESP_Overlay"
		gui.Adornee = root
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.ClipsDescendants = false
		gui.Size = UDim2.new(GW, 0, GH, 0)
		gui.StudsOffset = Vector3.new(0, 0.2, 0)
		gui.Parent = root

		local box = Instance.new("Frame")
		box.AnchorPoint = Vector2.new(0.5, 0.5)
		box.Position = UDim2.new(0.5, 0, 0.5, 0)
		box.Size = UDim2.new(BW / GW, 0, BH / GH, 0)
		box.BackgroundTransparency = 1
		box.Parent = gui
		local stroke = Instance.new("UIStroke", box)
		stroke.Thickness = 1.5
		stroke.Color = Color3.new(1, 1, 1)

		local hpBack = Instance.new("Frame")
		hpBack.Position = UDim2.new(0.5 - BW / GW / 2, -6, 0.5 - BH / GH / 2, 0)
		hpBack.Size = UDim2.new(0, 3, BH / GH, 0)
		hpBack.BackgroundColor3 = Color3.fromRGB(10, 10, 10)
		hpBack.BackgroundTransparency = 0.3
		hpBack.BorderSizePixel = 0
		hpBack.Parent = gui

		local hpFill = Instance.new("Frame")
		hpFill.AnchorPoint = Vector2.new(0, 1)
		hpFill.Position = UDim2.new(0, 0, 1, 0)
		hpFill.Size = UDim2.new(1, 0, 1, 0)
		hpFill.BackgroundColor3 = Color3.fromRGB(80, 220, 90)
		hpFill.BorderSizePixel = 0
		hpFill.Parent = hpBack

		local info = Instance.new("TextLabel")
		info.AnchorPoint = Vector2.new(0.5, 0)
		info.Position = UDim2.new(0.5, 0, 0.5 + BH / GH / 2, 2)
		info.Size = UDim2.new(0, 220, 0, 16)
		info.BackgroundTransparency = 1
		info.Font = Enum.Font.GothamBold
		info.TextSize = 11
		info.TextStrokeTransparency = 0.4
		info.TextColor3 = Color3.new(1, 1, 1)
		info.Text = ""
		info.Parent = gui

		return { gui = gui, box = box, stroke = stroke, hpBack = hpBack, hpFill = hpFill, info = info }
	end

	local function buildInfo(player, character, hp)
		local parts = {}
		local reloading = false
		if CONFIG.HealthBar and hp then
			table.insert(parts, string.format("%d HP", math.floor(hp)))
		end
		if CONFIG.WeaponInfo then
			local tool = character:FindFirstChildOfClass("Tool")
			if tool then
				local line = tool.Name
				local ammo = readNumber(tool, AMMO_KEYS, true) or readNumber(character, AMMO_KEYS, false)
				local reserve = readNumber(tool, RESERVE_KEYS, true) or readNumber(character, RESERVE_KEYS, false)
				if ammo then
					line = line .. " " .. tostring(math.floor(ammo))
					if reserve then line = line .. "/" .. tostring(math.floor(reserve)) end
				end
				reloading = readReloading(tool)
				if reloading then line = line .. " [ПЕРЕЗАРЯДКА]" end
				table.insert(parts, line)
			else
				table.insert(parts, "без оружия")
			end
		end
		if CONFIG.InventoryLoot then
			local money = playerMoney(player)
			table.insert(parts, money and moneyShort(money) or "0$")
		end
		return table.concat(parts, " | "), reloading
	end

	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		timer = timer + dt
		if timer < 0.1 then return end
		timer = 0

		for p, o in pairs(overlays) do
			if not o.gui.Parent then overlays[p] = nil end
		end

		local myChar = localPlayer.Character
		local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
		local wanted = CONFIG.ESP and (CONFIG.Boxes or CONFIG.HealthBar or CONFIG.WeaponInfo or CONFIG.InventoryLoot)

		for player, data in pairs(tracked) do
			local root = data.root
			local character = player.Character
			local o = overlays[player]
			local show = false
			if wanted and root and root.Parent and character and not isSafe(player) then
				local distance = myRoot and (myRoot.Position - root.Position).Magnitude or 0
				show = distance <= CONFIG.MaxDistance
			end

			if show then
				if not o or not o.gui.Parent then
					o = createOverlay(root)
					overlays[player] = o
				end
				local color = getColor(player)
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				local hp, ratio = nil, 1
				if humanoid and humanoid.MaxHealth > 0 then
					hp = humanoid.Health
					ratio = math.clamp(hp / humanoid.MaxHealth, 0, 1)
				end

				o.gui.Enabled = true
				o.box.Visible = CONFIG.Boxes
				o.stroke.Color = color
				o.hpBack.Visible = CONFIG.HealthBar
				o.hpFill.Size = UDim2.new(1, 0, ratio, 0)
				o.hpFill.BackgroundColor3 = Color3.fromHSV(ratio * 0.33, 0.9, 1)

				local text, reloading = buildInfo(player, character, hp)
				o.info.Visible = text ~= ""
				o.info.Text = text
				o.info.TextColor3 = reloading and Color3.fromRGB(255, 170, 60) or Color3.new(1, 1, 1)
			elseif o and o.gui.Parent then
				o.gui.Enabled = false
			end
		end
	end)
end)

----------------------------------------------------------------
-- 6b. Восстановление ESP: если игрок не подхватился (стриминг карты,
-- медленная загрузка персонажа), подключаем его заново.
----------------------------------------------------------------
safe("восстановление ESP", function()
	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		timer = timer + dt
		if timer < 2 then return end
		timer = 0
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= localPlayer then
				local character = player.Character
				if character and character.Parent then
					local data = tracked[player]
					local ok = data and data.root and data.root.Parent == character
					if not ok
						and character:FindFirstChild("Head")
						and character:FindFirstChild("HumanoidRootPart") then
						task.spawn(setup, player, character)
					end
				end
			end
		end
	end)
end)

----------------------------------------------------------------
-- 7. Лут в зданиях: сумма денег по зданиям
-- Ищет: предметы с тегом "Loot" и ProximityPrompt с подходящим текстом.
-- Деньги берёт из текста ("Steal $500", "5K$") или из атрибутов/значений
-- Value, Price, Money, Cash, Amount, Reward у предмета или его родителей.
-- Игнорирует всё, что лежит на персонажах, и подсказки про патроны.
----------------------------------------------------------------
safe("лут", function()
	local CollectionService = game:GetService("CollectionService")

	local items = {}
	local markers = {}
	local scanned = false
	local scanning = false
	local lastText = "Лут: выключено"
	local CLUSTER = 70

	local folder = Instance.new("Folder")
	folder.Name = "LootESP"
	folder.Parent = workspace

	local VALUE_KEYS = { "value", "price", "money", "cash", "amount", "reward", "worth" }

	local function parseList(str)
		local list = {}
		for w in string.gmatch(str or "", "[^,]+") do
			w = string.gsub(w, "^%s+", "")
			w = string.gsub(w, "%s+$", "")
			if w ~= "" then table.insert(list, w) end
		end
		return list
	end

	local function promptText(prompt)
		return (prompt.ActionText or "") .. " " .. (prompt.ObjectText or "")
	end

	local function parseMoneyText(text)
		if type(text) ~= "string" then return nil end
		local s = string.gsub(text, ",", "")
		local num, suffix = string.match(s, "%$%s*(%d+%.?%d*)%s*([kKmM]?)")
		if not num then
			num, suffix = string.match(s, "(%d+%.?%d*)%s*([kKmM]?)%s*%$")
		end
		if not num then return nil end
		local n = tonumber(num)
		if not n then return nil end
		suffix = string.lower(suffix or "")
		if suffix == "k" then
			n = n * 1000
		elseif suffix == "m" then
			n = n * 1000000
		end
		return n
	end

	local function getPos(inst)
		if inst:IsA("ProximityPrompt") then
			local p = inst.Parent
			if not p then return nil end
			if p:IsA("BasePart") then return p.Position end
			if p:IsA("Attachment") then return p.WorldPosition end
			if p:IsA("Model") then return p:GetPivot().Position end
			return nil
		end
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then return inst:GetPivot().Position end
		return nil
	end

	local function numberFrom(inst)
		for k, v in pairs(inst:GetAttributes()) do
			if type(v) == "number" and table.find(VALUE_KEYS, string.lower(k)) then return v end
		end
		for _, c in ipairs(inst:GetChildren()) do
			if (c:IsA("NumberValue") or c:IsA("IntValue")) and table.find(VALUE_KEYS, string.lower(c.Name)) then
				return c.Value
			end
		end
		return nil
	end

	local function getValue(inst)
		if inst:IsA("ProximityPrompt") then
			local fromText = parseMoneyText(promptText(inst))
			if fromText then return fromText end
		end
		local cur = inst
		for _ = 1, 3 do
			if not cur or cur == workspace then break end
			local v = numberFrom(cur)
			if v then return v end
			cur = cur.Parent
		end
		return nil
	end

	local function ownerName(inst)
		local b = inst:GetAttribute("Building")
		if type(b) == "string" and b ~= "" then return b end
		local cur = inst.Parent
		while cur and cur ~= workspace do
			if cur:IsA("Model") then return cur.Name end
			cur = cur.Parent
		end
		return nil
	end

	local function excluded(inst)
		local cur = inst
		while cur and cur ~= workspace do
			if cur:IsA("Model") and cur:FindFirstChildOfClass("Humanoid") then
				return true
			end
			cur = cur.Parent
		end
		if inst:IsA("ProximityPrompt") then
			if hasWord(promptText(inst), parseList(CONFIG.LootExclude), nil) then
				return true
			end
		end
		return false
	end

	local function consider(inst)
		if inst:IsA("ProximityPrompt") then
			if hasWord(promptText(inst), parseList(CONFIG.LootWords), nil) then
				items[inst] = true
			end
		elseif CollectionService:HasTag(inst, "Loot") then
			items[inst] = true
		end
	end

	for _, inst in ipairs(CollectionService:GetTagged("Loot")) do
		items[inst] = true
	end
	CollectionService:GetInstanceAddedSignal("Loot"):Connect(function(inst)
		items[inst] = true
	end)
	CollectionService:GetInstanceRemovedSignal("Loot"):Connect(function(inst)
		items[inst] = nil
	end)
	workspace.DescendantAdded:Connect(function(inst)
		if scanned and inst:IsA("ProximityPrompt") then
			consider(inst)
		end
	end)

	local function startScan()
		if scanned or scanning then return end
		scanning = true
		task.spawn(function()
			local n = 0
			for _, d in ipairs(workspace:GetDescendants()) do
				if d:IsA("ProximityPrompt") then consider(d) end
				n = n + 1
				if n % 3000 == 0 then task.wait() end
			end
			scanned = true
			scanning = false
		end)
	end

	local function clearMarkers()
		for key, m in pairs(markers) do
			m.part:Destroy()
			markers[key] = nil
		end
	end

	local function myPosition()
		local char = localPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		return root and root.Position or nil
	end

	local function refresh()
		if not CONFIG.LootESP then
			clearMarkers()
			lastText = "Лут: выключено"
			return
		end
		startScan()

		local myPos = myPosition()
		local limited = CONFIG.LootRange < 3000 and myPos ~= nil
		local clusters = {}
		local total = 0

		for inst in pairs(items) do
			if inst.Parent and inst:IsDescendantOf(workspace) then
				if not excluded(inst) then
					local pos = getPos(inst)
					if pos and ((not limited) or (pos - myPos).Magnitude <= CONFIG.LootRange) then
						total = total + 1
						local key = math.floor(pos.X / CLUSTER) .. ":" .. math.floor(pos.Z / CLUSTER)
						local c = clusters[key]
						if not c then
							c = { count = 0, sum = Vector3.new(0, 0, 0), value = 0, valued = 0, name = nil, mixed = false }
							clusters[key] = c
						end
						c.count = c.count + 1
						c.sum = c.sum + pos
						local v = getValue(inst)
						if v then
							c.value = c.value + v
							c.valued = c.valued + 1
						end
						local nm = ownerName(inst)
						if nm then
							if c.name and c.name ~= nm then c.mixed = true end
							c.name = c.name or nm
						end
					end
				end
			else
				items[inst] = nil
			end
		end

		for key, m in pairs(markers) do
			if not clusters[key] then
				m.part:Destroy()
				markers[key] = nil
			end
		end

		local groups = 0
		local grand = 0
		for key, c in pairs(clusters) do
			groups = groups + 1
			grand = grand + c.value
			local m = markers[key]
			if not m then
				local part = Instance.new("Part")
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.Transparency = 1
				part.Size = Vector3.new(1, 1, 1)
				part.Parent = folder

				local gui = Instance.new("BillboardGui")
				gui.Size = UDim2.new(0, 200, 0, 44)
				gui.AlwaysOnTop = true
				gui.MaxDistance = 3500
				gui.Adornee = part
				gui.Parent = part

				local label = Instance.new("TextLabel")
				label.BackgroundTransparency = 1
				label.Size = UDim2.fromScale(1, 1)
				label.Font = Enum.Font.GothamBold
				label.TextSize = 14
				label.TextColor3 = Color3.fromRGB(255, 215, 80)
				label.TextStrokeTransparency = 0.3
				label.Parent = gui

				m = { part = part, label = label }
				markers[key] = m
			end
			m.part.Position = c.sum / c.count + Vector3.new(0, 6, 0)
			local name = (c.name and not c.mixed) and c.name or "Здание"
			local money = (c.valued > 0) and moneyShort(c.value) or "?$"
			m.label.Text = name .. "\n" .. money
		end

		if scanning then
			lastText = string.format("Лут: идёт поиск... найдено %d", total)
		else
			lastText = string.format("Лут: зданий %d, предметов %d, всего %s", groups, total, moneyShort(grand))
		end
	end

	lootInfo = function() return lastText end

	lootDiag = function()
		local myPos = myPosition()
		local list = {}
		for inst in pairs(items) do
			if inst.Parent and inst:IsDescendantOf(workspace) then
				local pos = getPos(inst)
				if pos then
					local d = myPos and (pos - myPos).Magnitude or 0
					table.insert(list, { inst = inst, d = d })
				end
			end
		end
		table.sort(list, function(a, b) return a.d < b.d end)
		local lines = { "Найдено предметов: " .. #list }
		for i = 1, math.min(8, #list) do
			local inst = list[i].inst
			local text = ""
			if inst:IsA("ProximityPrompt") then
				text = "'" .. promptText(inst) .. "' "
			end
			local v = getValue(inst)
			table.insert(lines, string.format("%dм %s%s | цена=%s%s",
				math.floor(list[i].d), text, inst.ClassName, tostring(v),
				excluded(inst) and " | ИСКЛЮЧЕНО" or ""))
			table.insert(lines, "   " .. inst:GetFullName())
		end
		return table.concat(lines, "\n")
	end

	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		timer = timer + dt
		if timer < 1.5 then return end
		timer = 0
		local ok, err = pcall(refresh)
		if not ok then
			lastText = "Лут: ошибка " .. tostring(err)
		end
	end)
end)

----------------------------------------------------------------
-- 8. Наводка включается нажатием: бинд или кнопка AIM на экране
-- (нажал: наводится, нажал ещё раз: выключилась). Кнопку можно двигать.
----------------------------------------------------------------
safe("бинд наводки", function()
	local ACCENT = Color3.fromRGB(122, 84, 255)
	local toggled = false
	local capturing = nil

	local function bindName(input)
		if input.UserInputType == Enum.UserInputType.Keyboard then
			return "K:" .. input.KeyCode.Name
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2
			or input.UserInputType == Enum.UserInputType.MouseButton3 then
			return "M:" .. input.UserInputType.Name
		end
		return nil
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if capturing then
			local name = bindName(input)
			if name then
				if name == "K:Escape" then name = "" end
				CONFIG.AimBind = name
				toggled = false
				local cb = capturing
				capturing = nil
				cb()
			end
			return
		end
		if processed then return end
		if CONFIG.AimBind ~= "" and bindName(input) == CONFIG.AimBind then
			toggled = not toggled
		end
	end)

	aimGate = function()
		if CONFIG.AimBind == "" and not CONFIG.AimButton then return true end
		return toggled
	end

	bindApi.startCapture = function(callback)
		capturing = callback
	end

	bindApi.label = function()
		local b = CONFIG.AimBind
		if b == "" then return "не задан" end
		if b == "M:MouseButton2" then return "ПКМ" end
		if b == "M:MouseButton3" then return "СКМ" end
		return string.sub(b, 3)
	end

	-- круглая кнопка AIM
	local aimButton = Instance.new("TextButton")
	aimButton.Name = "AimButton"
	aimButton.AnchorPoint = Vector2.new(0.5, 0.5)
	aimButton.Position = UDim2.new(1, -60, 0.5, 110)
	aimButton.Size = UDim2.fromOffset(60, 60)
	aimButton.BackgroundColor3 = COLOR_BG
	aimButton.BackgroundTransparency = 0.1
	aimButton.BorderSizePixel = 0
	aimButton.AutoButtonColor = false
	aimButton.Active = true
	aimButton.Font = Enum.Font.GothamBold
	aimButton.TextSize = 14
	aimButton.TextColor3 = Color3.new(1, 1, 1)
	aimButton.Text = "AIM"
	aimButton.Visible = false
	aimButton.Parent = screenGui
	Instance.new("UICorner", aimButton).CornerRadius = UDim.new(1, 0)
	local stroke = Instance.new("UIStroke", aimButton)
	stroke.Color = ACCENT
	stroke.Thickness = 2

	-- перетаскивание кнопки; короткое нажатие = включить/выключить
	local dragging = false
	local moved = false
	local dragStart = Vector2.new(0, 0)
	local startPos = aimButton.Position

	aimButton.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = aimButton.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			if delta.Magnitude > 8 then moved = true end
			if moved then
				aimButton.Position = UDim2.new(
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
	aimButton.Activated:Connect(function()
		if not moved then
			toggled = not toggled
		end
	end)

	RunService.Heartbeat:Connect(function()
		aimButton.Visible = CONFIG.AimButton and CONFIG.Aim
		if not CONFIG.Aim then toggled = false end
		aimButton.BackgroundColor3 = toggled and ACCENT or COLOR_BG
		aimButton.Text = toggled and "AIM\nВКЛ" or "AIM"
	end)
end)

----------------------------------------------------------------
-- 9. Список игроков: компактная закруглённая панель-сетка
-- (ник + дистанция + деньги), цвет по роли. Сворачивается и закрывается.
----------------------------------------------------------------
safe("список игроков", function()
	local MAX_CELLS = 12
	local C_BG2 = Color3.fromRGB(14, 14, 20)
	local C_CELL = Color3.fromRGB(28, 28, 40)
	local ACCENT = Color3.fromRGB(122, 84, 255)

	local panel = Instance.new("Frame")
	panel.Name = "PlayerList"
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -12, 0, 90)
	panel.Size = UDim2.new(0, 336, 0, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = C_BG2
	panel.BackgroundTransparency = 0.08
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Draggable = true
	panel.Visible = false
	panel.Parent = screenGui
	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 14)
	local stroke = Instance.new("UIStroke", panel)
	stroke.Color = ACCENT
	stroke.Transparency = 0.35

	local pad = Instance.new("UIPadding", panel)
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)

	local layout = Instance.new("UIListLayout", panel)
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder

	local header = Instance.new("Frame")
	header.LayoutOrder = 0
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, 24)
	header.Parent = panel

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, -60, 1, 0)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(236, 236, 246)
	title.Text = "Игроки"
	title.Parent = header

	local function headerButton(text, offset)
		local b = Instance.new("TextButton")
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.new(1, offset, 0.5, 0)
		b.Size = UDim2.fromOffset(24, 24)
		b.BackgroundColor3 = C_CELL
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamBold
		b.TextSize = 13
		b.TextColor3 = Color3.fromRGB(236, 236, 246)
		b.Text = text
		b.Parent = header
		Instance.new("UICorner", b).CornerRadius = UDim.new(1, 0)
		return b
	end
	local closeBtn = headerButton("x", 0)
	local foldBtn = headerButton("-", -30)

	local body = Instance.new("Frame")
	body.LayoutOrder = 1
	body.BackgroundTransparency = 1
	body.Size = UDim2.new(1, 0, 0, 0)
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.Parent = panel

	local grid = Instance.new("UIGridLayout", body)
	grid.CellSize = UDim2.new(0, 104, 0, 40)
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.SortOrder = Enum.SortOrder.LayoutOrder

	local cells = {}
	for i = 1, MAX_CELLS do
		local cell = Instance.new("Frame")
		cell.LayoutOrder = i
		cell.BackgroundColor3 = C_CELL
		cell.BorderSizePixel = 0
		cell.Visible = false
		cell.Parent = body
		Instance.new("UICorner", cell).CornerRadius = UDim.new(0, 9)

		local nameLabel = Instance.new("TextLabel")
		nameLabel.BackgroundTransparency = 1
		nameLabel.Position = UDim2.fromOffset(6, 3)
		nameLabel.Size = UDim2.new(1, -12, 0, 17)
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextSize = 12
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.Parent = cell

		local infoLabel = Instance.new("TextLabel")
		infoLabel.BackgroundTransparency = 1
		infoLabel.Position = UDim2.fromOffset(6, 20)
		infoLabel.Size = UDim2.new(1, -12, 0, 16)
		infoLabel.Font = Enum.Font.GothamMedium
		infoLabel.TextSize = 11
		infoLabel.TextXAlignment = Enum.TextXAlignment.Left
		infoLabel.TextTruncate = Enum.TextTruncate.AtEnd
		infoLabel.TextColor3 = Color3.fromRGB(170, 170, 190)
		infoLabel.Parent = cell

		cells[i] = { frame = cell, name = nameLabel, info = infoLabel }
	end

	foldBtn.Activated:Connect(function()
		body.Visible = not body.Visible
		foldBtn.Text = body.Visible and "-" or "+"
	end)
	closeBtn.Activated:Connect(function()
		CONFIG.PlayerList = false
		for _, f in ipairs(refreshers) do
			pcall(f)
		end
	end)

	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		panel.Visible = CONFIG.PlayerList
		if not CONFIG.PlayerList then return end
		timer = timer + dt
		if timer < 0.4 then return end
		timer = 0

		local myChar = localPlayer.Character
		local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
		local list = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= localPlayer then
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				local distance = 99999
				if root and myRoot then
					distance = (root.Position - myRoot.Position).Magnitude
				end
				table.insert(list, { player = player, distance = distance })
			end
		end
		table.sort(list, function(a, b) return a.distance < b.distance end)

		title.Text = "Игроки: " .. #list
		for i = 1, MAX_CELLS do
			local entry = list[i]
			local cell = cells[i]
			if entry then
				cell.frame.Visible = true
				local safeMark = isSafe(entry.player)
				cell.name.Text = entry.player.DisplayName
				cell.name.TextColor3 = safeMark and Color3.fromRGB(120, 120, 135) or getColor(entry.player)
				local dist = entry.distance < 99999 and (math.floor(entry.distance) .. "м") or "-"
				local text = dist
				if CONFIG.InventoryLoot then
					local money = playerMoney(entry.player)
					text = text .. "  " .. (money and moneyShort(money) or "0$")
				end
				if safeMark then text = text .. " свой" end
				cell.info.Text = text
			else
				cell.frame.Visible = false
			end
		end
	end)
end)

----------------------------------------------------------------
-- 10. Сохранение настроек
-- Порядок: writefile (если есть) -> серверный Script (DataStore) -> только на время игры.
----------------------------------------------------------------
safe("конфиг", function()
	local HttpService = game:GetService("HttpService")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local SAVE_KEYS = {
		"ESP", "ShowNames", "ShowDistance", "Highlight", "Boxes", "HealthBar", "WeaponInfo",
		"NameSize", "MaxDistance", "FriendsAsParty", "SameTeamSafe",
		"Aim", "LockTarget", "AutoFire", "FireByClick", "WallCheck", "FOV", "Smoothness",
		"MaxAimDistance", "ShowFov", "AimBind", "AimBindHold", "AimButton",
		"CarSpeed", "FlySpeed", "PlayerList", "LootESP", "LootWords",
		"PoliceWord", "MaskWord", "ItemDetect", "MaskDeep",
		"PartySafe", "InventoryLoot", "LootRange",
	}

	local memory = nil
	local fileName = "ESPAim_" .. tostring(localPlayer.UserId) .. ".json"

	local function snapshot()
		local data = {}
		for _, k in ipairs(SAVE_KEYS) do
			data[k] = CONFIG[k]
		end
		data.AimGroups = CONFIG.AimGroups
		return HttpService:JSONEncode(data)
	end

	local function applySnapshot(json)
		local ok, data = pcall(function()
			return HttpService:JSONDecode(json)
		end)
		if not ok or type(data) ~= "table" then return false end
		for _, k in ipairs(SAVE_KEYS) do
			local v = data[k]
			if v ~= nil and type(v) == type(CONFIG[k]) then
				CONFIG[k] = v
			end
		end
		if type(data.AimGroups) == "table" then
			for group in pairs(CONFIG.AimGroups) do
				if type(data.AimGroups[group]) == "boolean" then
					CONFIG.AimGroups[group] = data.AimGroups[group]
				end
			end
		end
		fovCircle.Size = UDim2.fromOffset(CONFIG.FOV * 2, CONFIG.FOV * 2)
		for _, f in ipairs(refreshers) do
			pcall(f)
		end
		return true
	end

	local function hasFiles()
		return type(writefile) == "function" and type(readfile) == "function"
	end

	configApi.save = function()
		local json = snapshot()
		memory = json
		if hasFiles() then
			local ok, err = pcall(function()
				writefile(fileName, json)
			end)
			if ok then return true, "Сохранено в файл" end
			return false, "Ошибка файла: " .. tostring(err)
		end
		local remote = ReplicatedStorage:FindFirstChild("ESPConfigRemote")
		if remote and remote:IsA("RemoteFunction") then
			local ok, a, b = pcall(function()
				return remote:InvokeServer("save", json)
			end)
			if ok and a then return true, "Сохранено на сервере (DataStore)" end
			return false, "Сервер не сохранил: " .. tostring(ok and b or a)
		end
		return true, "Сохранено только до конца игры (нужен серверный скрипт ESPConfigServer)"
	end

	configApi.load = function()
		if hasFiles() then
			local ok, json = pcall(function()
				return readfile(fileName)
			end)
			if ok and json and applySnapshot(json) then return true, "Загружено из файла" end
		end
		local remote = ReplicatedStorage:FindFirstChild("ESPConfigRemote")
		if remote and remote:IsA("RemoteFunction") then
			local ok, a, b = pcall(function()
				return remote:InvokeServer("load", nil)
			end)
			if ok and a and type(b) == "string" and applySnapshot(b) then
				return true, "Загружено с сервера"
			end
			if ok and a and b == nil then
				return false, "На сервере пока нет сохранения"
			end
		end
		if memory and applySnapshot(memory) then
			return true, "Загружено из памяти (текущая игра)"
		end
		return false, "Сохранённых настроек нет"
	end
end)

----------------------------------------------------------------
-- 11. Новое меню в стиле скриншота: боковые вкладки, фиолетовый акцент,
-- окно выбора костей с твоим скином. Свёрнутое меню = круглая кнопка.
-- Старое меню удаляется ТОЛЬКО если новое построилось без ошибок.
----------------------------------------------------------------
safe("новое меню", function()
	local W, H = 540, 380
	local ACCENT = Color3.fromRGB(122, 84, 255)
	local C_BG = Color3.fromRGB(13, 13, 19)
	local C_SIDE = Color3.fromRGB(17, 17, 25)
	local C_PANEL = Color3.fromRGB(21, 21, 31)
	local C_ROW = Color3.fromRGB(28, 28, 40)
	local C_OFF = Color3.fromRGB(58, 58, 76)
	local C_TEXT = Color3.fromRGB(236, 236, 246)
	local C_DIM = Color3.fromRGB(140, 140, 165)
	local TAB_NAMES = { "Аим", "Визуал", "Транспорт", "Остальное" }
	local TAB_SUBTITLE = {
		["Аим"] = "Помощь в наведении цели",
		["Визуал"] = "Отображение игроков и лута",
		["Транспорт"] = "Скорость, полёт, ноуклип",
		["Остальное"] = "Список игроков, настройки, диагностика",
	}

	local gui = Instance.new("ScreenGui")
	gui.Name = "ESPMenuTabs"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	local built, buildErr = pcall(function()
		----------------------------------------------------------
		-- окно
		----------------------------------------------------------
		local win = Instance.new("Frame")
		win.Name = "Window"
		win.BackgroundTransparency = 1
		win.Position = UDim2.new(0, 12, 0, 60)
		win.Size = UDim2.fromOffset(W, H)
		win.Parent = gui

		local canvas = Instance.new("Frame")
		canvas.Size = UDim2.fromOffset(W, H)
		canvas.BackgroundColor3 = C_BG
		canvas.BorderSizePixel = 0
		canvas.Parent = win
		Instance.new("UICorner", canvas).CornerRadius = UDim.new(0, 14)
		local canvasStroke = Instance.new("UIStroke", canvas)
		canvasStroke.Color = Color3.fromRGB(45, 45, 64)
		canvasStroke.Thickness = 1
		local scaleObj = Instance.new("UIScale", canvas)

		local bubble = Instance.new("TextButton")
		bubble.Name = "Bubble"
		bubble.Size = UDim2.fromOffset(52, 52)
		bubble.Position = win.Position
		bubble.BackgroundColor3 = ACCENT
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
			local sc = math.clamp(math.min((vp.X - 16) / W, (vp.Y - 16) / H), 0.45, 1)
			scaleObj.Scale = sc
			win.Size = UDim2.fromOffset(W * sc, H * sc)
			local x = math.clamp(win.Position.X.Offset, 0, math.max(0, vp.X - W * sc))
			local y = math.clamp(win.Position.Y.Offset, 0, math.max(0, vp.Y - H * sc))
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

		----------------------------------------------------------
		-- боковая панель
		----------------------------------------------------------
		local sidebar = Instance.new("Frame")
		sidebar.Size = UDim2.new(0, 100, 1, 0)
		sidebar.BackgroundColor3 = C_SIDE
		sidebar.BorderSizePixel = 0
		sidebar.Parent = canvas
		Instance.new("UICorner", sidebar).CornerRadius = UDim.new(0, 14)

		local sideCover = Instance.new("Frame") -- прячем скругление справа
		sideCover.AnchorPoint = Vector2.new(1, 0)
		sideCover.Position = UDim2.new(1, 0, 0, 0)
		sideCover.Size = UDim2.new(0, 16, 1, 0)
		sideCover.BackgroundColor3 = C_SIDE
		sideCover.BorderSizePixel = 0
		sideCover.Parent = sidebar

		local logo = Instance.new("TextLabel")
		logo.BackgroundTransparency = 1
		logo.Position = UDim2.fromOffset(0, 14)
		logo.Size = UDim2.new(1, 0, 0, 36)
		logo.Font = Enum.Font.GothamBlack
		logo.TextSize = 22
		logo.TextColor3 = ACCENT
		logo.Text = "ESP"
		logo.Parent = sidebar

		local pageFrames = {}
		local tabButtons = {}
		local titleLabel, subtitleLabel
		local figureDirty = true
		local buildFigure -- объявлено ниже

		local function selectTab(name)
			for n, f in pairs(pageFrames) do
				f.Visible = (n == name)
			end
			for n, t in pairs(tabButtons) do
				local on = (n == name)
				t.button.TextColor3 = on and C_TEXT or C_DIM
				t.bar.Visible = on
			end
			titleLabel.Text = name
			subtitleLabel.Text = TAB_SUBTITLE[name] or ""
			if name == "Визуал" and figureDirty and buildFigure then
				figureDirty = false
				local ok, err = pcall(buildFigure)
				if not ok then reportError("силуэт", err) end
			end
		end

		for i, name in ipairs(TAB_NAMES) do
			local btn = Instance.new("TextButton")
			btn.Size = UDim2.new(1, 0, 0, 52)
			btn.Position = UDim2.new(0, 0, 0, 64 + (i - 1) * 56)
			btn.BackgroundTransparency = 1
			btn.AutoButtonColor = false
			btn.Font = Enum.Font.GothamBold
			btn.TextSize = 13
			btn.TextColor3 = C_DIM
			btn.Text = name
			btn.Parent = sidebar

			local bar = Instance.new("Frame")
			bar.AnchorPoint = Vector2.new(0.5, 1)
			bar.Position = UDim2.new(0.5, 0, 1, -4)
			bar.Size = UDim2.new(0.6, 0, 0, 2)
			bar.BackgroundColor3 = ACCENT
			bar.BorderSizePixel = 0
			bar.Visible = false
			bar.Parent = btn

			tabButtons[name] = { button = btn, bar = bar }
			btn.Activated:Connect(function()
				selectTab(name)
			end)
		end

		----------------------------------------------------------
		-- шапка
		----------------------------------------------------------
		local header = Instance.new("Frame")
		header.BackgroundTransparency = 1
		header.Active = true
		header.Position = UDim2.fromOffset(112, 8)
		header.Size = UDim2.new(1, -124, 0, 40)
		header.Parent = canvas

		titleLabel = Instance.new("TextLabel")
		titleLabel.BackgroundTransparency = 1
		titleLabel.Position = UDim2.fromOffset(0, 0)
		titleLabel.Size = UDim2.new(1, -44, 0, 22)
		titleLabel.Font = Enum.Font.GothamBold
		titleLabel.TextSize = 16
		titleLabel.TextXAlignment = Enum.TextXAlignment.Left
		titleLabel.TextColor3 = C_TEXT
		titleLabel.Text = ""
		titleLabel.Parent = header

		subtitleLabel = Instance.new("TextLabel")
		subtitleLabel.BackgroundTransparency = 1
		subtitleLabel.Position = UDim2.fromOffset(0, 22)
		subtitleLabel.Size = UDim2.new(1, -44, 0, 16)
		subtitleLabel.Font = Enum.Font.Gotham
		subtitleLabel.TextSize = 12
		subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
		subtitleLabel.TextColor3 = C_DIM
		subtitleLabel.Text = ""
		subtitleLabel.Parent = header

		local closeButton = Instance.new("TextButton")
		closeButton.AnchorPoint = Vector2.new(1, 0)
		closeButton.Position = UDim2.new(1, 0, 0, 2)
		closeButton.Size = UDim2.fromOffset(32, 32)
		closeButton.BackgroundColor3 = C_ROW
		closeButton.BorderSizePixel = 0
		closeButton.Font = Enum.Font.GothamBold
		closeButton.TextSize = 18
		closeButton.TextColor3 = C_TEXT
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

		----------------------------------------------------------
		-- область страниц
		----------------------------------------------------------
		local content = Instance.new("Frame")
		content.BackgroundTransparency = 1
		content.Position = UDim2.fromOffset(112, 56)
		content.Size = UDim2.new(1, -124, 1, -68)
		content.Parent = canvas

		local function newColumn(parent, position, size)
			local frame = Instance.new("ScrollingFrame")
			frame.BackgroundTransparency = 1
			frame.BorderSizePixel = 0
			frame.Position = position
			frame.Size = size
			frame.ScrollBarThickness = 3
			frame.ScrollBarImageColor3 = ACCENT
			frame.CanvasSize = UDim2.new(0, 0, 0, 0)
			frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
			frame.Parent = parent
			local layout = Instance.new("UIListLayout", frame)
			layout.Padding = UDim.new(0, 6)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			local pad = Instance.new("UIPadding", frame)
			pad.PaddingRight = UDim.new(0, 6)
			return { frame = frame, order = 0 }
		end

		local function newPage(name)
			local f = Instance.new("Frame")
			f.BackgroundTransparency = 1
			f.Size = UDim2.new(1, 0, 1, 0)
			f.Visible = false
			f.Parent = content
			pageFrames[name] = f
			return f
		end

		local function nextOrder(col)
			col.order = col.order + 1
			return col.order
		end

		----------------------------------------------------------
		-- строки
		----------------------------------------------------------
		local function rowToggle(col, text, key, onChange)
			local row = Instance.new("TextButton")
			row.LayoutOrder = nextOrder(col)
			row.AutoButtonColor = false
			row.Text = ""
			row.Size = UDim2.new(1, 0, 0, 36)
			row.BackgroundColor3 = C_ROW
			row.BorderSizePixel = 0
			row.Parent = col.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 0)
			label.Size = UDim2.new(1, -66, 1, 0)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 13
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = C_TEXT
			label.Text = text
			label.Parent = row

			local switch = Instance.new("Frame")
			switch.AnchorPoint = Vector2.new(1, 0.5)
			switch.Position = UDim2.new(1, -10, 0.5, 0)
			switch.Size = UDim2.fromOffset(40, 20)
			switch.BorderSizePixel = 0
			switch.Parent = row
			Instance.new("UICorner", switch).CornerRadius = UDim.new(1, 0)

			local knob = Instance.new("Frame")
			knob.AnchorPoint = Vector2.new(0, 0.5)
			knob.Size = UDim2.fromOffset(16, 16)
			knob.BackgroundColor3 = Color3.new(1, 1, 1)
			knob.BorderSizePixel = 0
			knob.Parent = switch
			Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

			local function refresh()
				local on = CONFIG[key]
				switch.BackgroundColor3 = on and ACCENT or C_OFF
				knob.Position = UDim2.new(0, on and 22 or 2, 0.5, 0)
				label.TextColor3 = on and C_TEXT or C_DIM
			end

			row.Activated:Connect(function()
				CONFIG[key] = not CONFIG[key]
				refresh()
				if onChange then onChange(CONFIG[key]) end
			end)
			table.insert(refreshers, refresh)
			refresh()
		end

		local function rowButton(col, text, callback)
			local button = Instance.new("TextButton")
			button.LayoutOrder = nextOrder(col)
			button.Size = UDim2.new(1, 0, 0, 36)
			button.BackgroundColor3 = ACCENT
			button.BorderSizePixel = 0
			button.Font = Enum.Font.GothamBold
			button.TextSize = 13
			button.TextColor3 = Color3.new(1, 1, 1)
			button.Text = text
			button.Parent = col.frame
			Instance.new("UICorner", button).CornerRadius = UDim.new(0, 9)
			button.Activated:Connect(callback)
			return button
		end

		local function rowSlider(col, text, key, minV, maxV, step, formatFn, onChange)
			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(col)
			row.Size = UDim2.new(1, 0, 0, 54)
			row.BackgroundColor3 = C_ROW
			row.BorderSizePixel = 0
			row.Parent = col.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 4)
			label.Size = UDim2.new(1, -24, 0, 20)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 13
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = C_TEXT
			label.Parent = row

			local track = Instance.new("Frame")
			track.Position = UDim2.new(0, 14, 0, 36)
			track.Size = UDim2.new(1, -28, 0, 6)
			track.BackgroundColor3 = C_OFF
			track.BorderSizePixel = 0
			track.Parent = row
			Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

			local fill = Instance.new("Frame")
			fill.BackgroundColor3 = ACCENT
			fill.BorderSizePixel = 0
			fill.Parent = track
			Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

			local knob = Instance.new("Frame")
			knob.AnchorPoint = Vector2.new(0.5, 0.5)
			knob.Size = UDim2.fromOffset(16, 16)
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
			hit.Position = UDim2.new(0, 0, 0, 24)
			hit.Size = UDim2.new(1, 0, 0, 30)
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
					col.frame.ScrollingEnabled = false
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
					col.frame.ScrollingEnabled = true
				end
			end)

			table.insert(refreshers, refresh)
			refresh()
		end

		local function rowTextBox(col, text, key, placeholder)
			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(col)
			row.Size = UDim2.new(1, 0, 0, 60)
			row.BackgroundColor3 = C_ROW
			row.BorderSizePixel = 0
			row.Parent = col.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 4)
			label.Size = UDim2.new(1, -24, 0, 18)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 12
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = C_TEXT
			label.Text = text
			label.Parent = row

			local box = Instance.new("TextBox")
			box.Position = UDim2.new(0, 10, 0, 26)
			box.Size = UDim2.new(1, -20, 0, 28)
			box.BackgroundColor3 = C_BG
			box.BorderSizePixel = 0
			box.Font = Enum.Font.Gotham
			box.TextSize = 12
			box.TextColor3 = C_TEXT
			box.PlaceholderText = placeholder or "слово из названия..."
			box.PlaceholderColor3 = C_DIM
			box.ClearTextOnFocus = false
			box.Text = CONFIG[key]
			box.Parent = row
			Instance.new("UICorner", box).CornerRadius = UDim.new(0, 7)

			box.FocusLost:Connect(function()
				CONFIG[key] = box.Text
			end)
			table.insert(refreshers, function()
				box.Text = CONFIG[key]
			end)
		end

		local function rowText(col, text, color, size, mono)
			local label = Instance.new("TextLabel")
			label.LayoutOrder = nextOrder(col)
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
			label.Parent = col.frame
			return label
		end

		local function rowBind(col)
			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(col)
			row.Size = UDim2.new(1, 0, 0, 36)
			row.BackgroundColor3 = C_ROW
			row.BorderSizePixel = 0
			row.Parent = col.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)

			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(12, 0)
			label.Size = UDim2.new(1, -120, 1, 0)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 13
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = C_TEXT
			label.Text = "Бинд наводки"
			label.Parent = row

			local button = Instance.new("TextButton")
			button.AnchorPoint = Vector2.new(1, 0.5)
			button.Position = UDim2.new(1, -8, 0.5, 0)
			button.Size = UDim2.fromOffset(98, 24)
			button.BackgroundColor3 = C_BG
			button.BorderSizePixel = 0
			button.Font = Enum.Font.GothamBold
			button.TextSize = 12
			button.TextColor3 = ACCENT
			button.Parent = row
			Instance.new("UICorner", button).CornerRadius = UDim.new(0, 7)

			local function refresh()
				button.Text = bindApi.label()
			end
			button.Activated:Connect(function()
				button.Text = "нажми..."
				bindApi.startCapture(refresh)
			end)
			table.insert(refreshers, refresh)
			refresh()
		end

		----------------------------------------------------------
		-- вкладка: Аим
		----------------------------------------------------------
		local aimPage = newPage("Аим")
		local aimCol = newColumn(aimPage, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0))

		rowToggle(aimCol, "Включить", "Aim", function(on)
			if not on then lockedPlayer = nil end
		end)
		rowText(aimCol, "Нажми бинд или кнопку AIM: наводка включится. Нажми ещё раз: выключится. Если ни бинда, ни кнопки нет, наводка работает всегда.",
			C_DIM, 11, false)
		rowBind(aimCol)
		rowToggle(aimCol, "Кнопка AIM на экране", "AimButton")
		rowToggle(aimCol, "Фокус на одном игроке", "LockTarget", function()
			lockedPlayer = nil
		end)
		rowToggle(aimCol, "Авто-стрельба", "AutoFire")
		rowToggle(aimCol, "Авто-клик при стрельбе", "FireByClick")
		rowToggle(aimCol, "Проверка на видимость", "WallCheck")
		rowSlider(aimCol, "Скорость наводки", "Smoothness", 0.05, 1, 0.05, function(v)
			return string.format("%d%%", math.floor(v * 100 + 0.5))
		end)
		rowSlider(aimCol, "Радиус аима (FOV)", "FOV", 50, 400, 10, function(v)
			return tostring(v)
		end, function(v)
			fovCircle.Size = UDim2.fromOffset(v * 2, v * 2)
		end)
		rowSlider(aimCol, "Максимальная дистанция", "MaxAimDistance", 50, 1500, 10, function(v)
			return v .. "м"
		end)
		rowToggle(aimCol, "Отображать радиус", "ShowFov")
		rowButton(aimCol, "Сменить цель", function()
			lockedPlayer = nil
		end)

		----------------------------------------------------------
		-- вкладка: Визуал
		----------------------------------------------------------
		local visPage = newPage("Визуал")
		local visCol = newColumn(visPage, UDim2.new(0, 0, 0, 0), UDim2.new(0.56, -4, 1, 0))

		rowToggle(visCol, "ESP (включить)", "ESP")
		rowToggle(visCol, "Подсветка силуэта", "Highlight")
		rowToggle(visCol, "Боксы", "Boxes")
		rowToggle(visCol, "Здоровье", "HealthBar")
		rowToggle(visCol, "Оружие, патроны, перезарядка", "WeaponInfo")
		rowToggle(visCol, "Деньги в инвентаре игроков", "InventoryLoot")
		rowToggle(visCol, "Ники", "ShowNames")
		rowToggle(visCol, "Дистанция", "ShowDistance")
		rowSlider(visCol, "Размер ников", "NameSize", 8, 20, 1, function(v)
			return tostring(v)
		end)
		rowSlider(visCol, "Дистанция ESP", "MaxDistance", 100, 2000, 50, function(v)
			return v .. "м"
		end)

		rowText(visCol, "СВОИ: на них не работают ESP и наводка. Выключено = работают на всех.",
			C_TEXT, 12, false)
		rowToggle(visCol, "Party из игры", "PartySafe")
		rowToggle(visCol, "Друзья в Roblox", "FriendsAsParty")
		rowToggle(visCol, "Та же Team (команда)", "SameTeamSafe")
		rowText(visCol, "Party из игры: люди из твоей party (система самой игры). Друзья в Roblox: те, кто у тебя в друзьях на сайте. Team: игроки в одной команде Roblox, например все полицейские.",
			C_DIM, 11, false)

		rowToggle(visCol, "Лут в зданиях (сумма денег)", "LootESP")
		rowSlider(visCol, "Радиус лута", "LootRange", 100, 3000, 100, function(v)
			if v >= 3000 then return "вся карта" end
			return v .. "м"
		end)

		-- правая панель: предпросмотр со скином
		local previewPanel = Instance.new("Frame")
		previewPanel.Position = UDim2.new(0.56, 4, 0, 0)
		previewPanel.Size = UDim2.new(0.44, -4, 1, 0)
		previewPanel.BackgroundColor3 = C_PANEL
		previewPanel.BorderSizePixel = 0
		previewPanel.Parent = visPage
		Instance.new("UICorner", previewPanel).CornerRadius = UDim.new(0, 12)

		local previewTitle = Instance.new("TextLabel")
		previewTitle.BackgroundTransparency = 1
		previewTitle.Position = UDim2.fromOffset(12, 8)
		previewTitle.Size = UDim2.new(1, -24, 0, 18)
		previewTitle.Font = Enum.Font.GothamBold
		previewTitle.TextSize = 13
		previewTitle.TextXAlignment = Enum.TextXAlignment.Left
		previewTitle.TextColor3 = C_TEXT
		previewTitle.Text = "Предпросмотр ESP"
		previewTitle.Parent = previewPanel

		local figureHolder = Instance.new("ViewportFrame")
		figureHolder.BackgroundTransparency = 1
		figureHolder.Position = UDim2.new(0, 6, 0, 30)
		figureHolder.Size = UDim2.new(1, -12, 1, -58)
		figureHolder.Active = true
		figureHolder.Parent = previewPanel

		local worldModel = Instance.new("WorldModel")
		worldModel.Parent = figureHolder
		local figureCam = Instance.new("Camera")
		figureCam.FieldOfView = 40
		figureCam.Parent = figureHolder
		figureHolder.CurrentCamera = figureCam

		local figureNote = Instance.new("TextLabel")
		figureNote.BackgroundTransparency = 1
		figureNote.Size = UDim2.new(1, 0, 1, 0)
		figureNote.Font = Enum.Font.Gotham
		figureNote.TextSize = 12
		figureNote.TextColor3 = C_DIM
		figureNote.TextWrapped = true
		figureNote.Text = ""
		figureNote.Parent = figureHolder

		local previewHint = Instance.new("TextLabel")
		previewHint.BackgroundTransparency = 1
		previewHint.AnchorPoint = Vector2.new(0, 1)
		previewHint.Position = UDim2.new(0, 10, 1, -6)
		previewHint.Size = UDim2.new(1, -20, 0, 18)
		previewHint.Font = Enum.Font.Gotham
		previewHint.TextSize = 11
		previewHint.TextXAlignment = Enum.TextXAlignment.Left
		previewHint.TextColor3 = C_DIM
		previewHint.Text = ""
		previewHint.Parent = previewPanel

		-- 2D-слой поверх силуэта: показывает, как будет выглядеть ESP
		local layer = Instance.new("Frame")
		layer.BackgroundTransparency = 1
		layer.Position = figureHolder.Position
		layer.Size = figureHolder.Size
		layer.ZIndex = 5
		layer.Parent = previewPanel

		local BX, BY = 0.22, 0.39 -- половина ширины и высоты бокса (доли слоя)

		local pvFill = Instance.new("Frame")
		pvFill.AnchorPoint = Vector2.new(0.5, 0.5)
		pvFill.Position = UDim2.new(0.5, 0, 0.5, 0)
		pvFill.Size = UDim2.new(BX * 2, 0, BY * 2, 0)
		pvFill.BackgroundTransparency = 0.86
		pvFill.BorderSizePixel = 0
		pvFill.ZIndex = 5
		pvFill.Parent = layer

		local pvBox = Instance.new("Frame")
		pvBox.AnchorPoint = Vector2.new(0.5, 0.5)
		pvBox.Position = UDim2.new(0.5, 0, 0.5, 0)
		pvBox.Size = UDim2.new(BX * 2, 0, BY * 2, 0)
		pvBox.BackgroundTransparency = 1
		pvBox.ZIndex = 6
		pvBox.Parent = layer
		local pvStroke = Instance.new("UIStroke", pvBox)
		pvStroke.Thickness = 2

		local pvHpBack = Instance.new("Frame")
		pvHpBack.Position = UDim2.new(0.5 - BX, -8, 0.5 - BY, 0)
		pvHpBack.Size = UDim2.new(0, 4, BY * 2, 0)
		pvHpBack.BackgroundColor3 = Color3.fromRGB(10, 10, 10)
		pvHpBack.BorderSizePixel = 0
		pvHpBack.ZIndex = 6
		pvHpBack.Parent = layer
		local pvHpFill = Instance.new("Frame")
		pvHpFill.AnchorPoint = Vector2.new(0, 1)
		pvHpFill.Position = UDim2.new(0, 0, 1, 0)
		pvHpFill.Size = UDim2.new(1, 0, 0.85, 0)
		pvHpFill.BackgroundColor3 = Color3.fromHSV(0.28, 0.9, 1)
		pvHpFill.BorderSizePixel = 0
		pvHpFill.ZIndex = 7
		pvHpFill.Parent = pvHpBack

		local pvName = Instance.new("TextLabel")
		pvName.AnchorPoint = Vector2.new(0.5, 1)
		pvName.Position = UDim2.new(0.5, 0, 0.5 - BY, -2)
		pvName.Size = UDim2.new(1, 0, 0, 18)
		pvName.BackgroundTransparency = 1
		pvName.Font = Enum.Font.GothamBold
		pvName.TextStrokeTransparency = 0.4
		pvName.ZIndex = 7
		pvName.Parent = layer

		local pvInfo = Instance.new("TextLabel")
		pvInfo.AnchorPoint = Vector2.new(0.5, 0)
		pvInfo.Position = UDim2.new(0.5, 0, 0.5 + BY, 2)
		pvInfo.Size = UDim2.new(1, 0, 0, 30)
		pvInfo.BackgroundTransparency = 1
		pvInfo.Font = Enum.Font.GothamBold
		pvInfo.TextSize = 11
		pvInfo.TextWrapped = true
		pvInfo.TextYAlignment = Enum.TextYAlignment.Top
		pvInfo.TextStrokeTransparency = 0.4
		pvInfo.ZIndex = 7
		pvInfo.Parent = layer

		local previewRole = 1 -- 1 = обычный, 2 = полицейский, 3 = в маске
		local ROLE_NAMES = { "обычный игрок", "полицейский", "игрок в маске" }

		local function updatePreview()
			local colors = { CONFIG.ColorCivilian, CONFIG.ColorPolice, CONFIG.ColorMasked }
			local color = colors[previewRole]
			layer.Visible = CONFIG.ESP
			previewHint.Text = CONFIG.ESP and ("Роль: " .. ROLE_NAMES[previewRole] .. " (нажми на силуэт)") or "Включи ESP, чтобы увидеть"

			pvFill.Visible = CONFIG.Highlight
			pvFill.BackgroundColor3 = color
			pvBox.Visible = CONFIG.Boxes
			pvStroke.Color = color
			pvHpBack.Visible = CONFIG.HealthBar

			pvName.Visible = CONFIG.ShowNames
			pvName.Text = localPlayer.DisplayName
			pvName.TextColor3 = color
			pvName.TextSize = math.clamp((CONFIG.NameSize or 12) + 1, 9, 22)

			local parts = {}
			local reloading = (math.floor(os.clock() / 3) % 2) == 1
			if CONFIG.ShowDistance then table.insert(parts, "125м") end
			if CONFIG.HealthBar then table.insert(parts, "85 HP") end
			if CONFIG.WeaponInfo then
				table.insert(parts, reloading and "AK-47 0/30 [ПЕРЕЗАРЯДКА]" or "AK-47 24/30")
			end
			if CONFIG.InventoryLoot then table.insert(parts, moneyShort(5400)) end
			pvInfo.Visible = #parts > 0
			pvInfo.Text = table.concat(parts, " | ")
			pvInfo.TextColor3 = (CONFIG.WeaponInfo and reloading) and Color3.fromRGB(255, 170, 60) or Color3.new(1, 1, 1)
		end

		local function pvLoop()
			while gui.Parent do
				if pageFrames["Визуал"].Visible and win.Visible then
					pcall(updatePreview)
				end
				task.wait(0.2)
			end
		end
		task.spawn(pvLoop)
		table.insert(refreshers, function()
			pcall(updatePreview)
		end)

		-- скин игрока: стоящая модель из аватара (с одеждой)
		buildFigure = function()
			worldModel:ClearAllChildren()
			figureNote.Text = "Загрузка скина..."

			local ok, model = pcall(function()
				return Players:CreateHumanoidModelFromUserId(localPlayer.UserId)
			end)
			if not ok or not model then
				figureNote.Text = "Не удалось загрузить скин"
				return
			end

			for _, d in ipairs(model:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
				elseif d:IsA("BaseScript") or d:IsA("Sound") then
					d:Destroy()
				end
			end
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
			model:PivotTo(CFrame.new(0, 0, 0))
			model.Parent = worldModel

			local boxCF, boxSize = model:GetBoundingBox()
			local center = boxCF.Position
			local dist = (boxSize.Y * 0.62) / math.tan(math.rad(figureCam.FieldOfView / 2)) + 2
			figureCam.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, -dist), center)
			figureNote.Text = ""
		end

		-- нажатие на силуэт меняет роль в предпросмотре
		figureHolder.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch then
				previewRole = previewRole % 3 + 1
				pcall(updatePreview)
			end
		end)

		localPlayer.CharacterAdded:Connect(function()
			figureDirty = true
		end)

		----------------------------------------------------------
		-- вкладка: Транспорт
		----------------------------------------------------------
		local carPage = newPage("Транспорт")
		local carCol = newColumn(carPage, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0))

		rowSlider(carCol, "Скорость машины", "CarSpeed", 0, 1000, 10, function(v)
			if v == 0 then return "стандарт" end
			return tostring(v)
		end)
		rowToggle(carCol, "Полёт", "Fly")
		rowSlider(carCol, "Скорость полёта", "FlySpeed", 10, 500, 10, function(v)
			return tostring(v)
		end)
		rowToggle(carCol, "Ноуклип (сквозь стены)", "Noclip", function(on)
			if not on then restoreNoclip() end
		end)
		rowText(carCol, "Если при ноуклипе тебя возвращает назад, это серверная защита игры (проверка позиции). Клиентский скрипт её не обходит.",
			C_DIM, 11, false)

		----------------------------------------------------------
		-- вкладка: Остальное
		----------------------------------------------------------
		local miscPage = newPage("Остальное")
		local miscCol = newColumn(miscPage, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0))

		rowToggle(miscCol, "Список игроков (ник и дистанция)", "PlayerList")

		local cfgStatus = nil
		rowButton(miscCol, "Сохранить настройки", function()
			task.spawn(function()
				local _, msg = configApi.save()
				cfgStatus.Text = msg
			end)
		end)
		rowButton(miscCol, "Загрузить настройки", function()
			task.spawn(function()
				local _, msg = configApi.load()
				cfgStatus.Text = msg
			end)
		end)
		cfgStatus = rowText(miscCol, "Настройки: не сохранялись", C_DIM, 11, false)

		rowToggle(miscCol, "Полиция: искать по предметам", "ItemDetect")
		rowToggle(miscCol, "Маска: глубокий поиск", "MaskDeep")
		rowTextBox(miscCol, "Слово для полиции (если ник не синий)", "PoliceWord")
		rowTextBox(miscCol, "Слово для маски (если ник не красный)", "MaskWord")

		local diagIndex = 0
		local diagLabel = nil
		rowButton(miscCol, "Диагностика игрока", function()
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
		diagLabel = rowText(miscCol, "Нажми кнопку: покажет, что скрипт видит у игрока (роль, оружие, патроны).",
			Color3.fromRGB(200, 220, 255), 11, true)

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
		rowButton(miscCol, "Диагностика машины", function()
			vehicleLabel.Text = describeVehicle()
		end)
		vehicleLabel = rowText(miscCol, "Сядь в машину и нажми кнопку выше.",
			Color3.fromRGB(255, 220, 160), 11, true)

		local lootDiagLabel = nil
		rowButton(miscCol, "Диагностика лута", function()
			lootDiagLabel.Text = lootDiag()
		end)
		lootDiagLabel = rowText(miscCol, "Покажет ближайшие предметы лута: текст подсказки, найденную цену и путь.",
			Color3.fromRGB(255, 230, 150), 11, true)

		local lootLabel = rowText(miscCol, lootInfo(), Color3.fromRGB(255, 215, 80), 11, false)
		task.spawn(function()
			while gui.Parent do
				lootLabel.Text = lootInfo()
				task.wait(1)
			end
		end)

		rowText(miscCol, "Доп. функции загружены", Color3.fromRGB(90, 220, 120), 11, false)
		local newErrors = rowText(miscCol, "", Color3.fromRGB(255, 90, 90), 11, true)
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

		selectTab("Аим")
		fitWindow()

		if CONFIG.AutoLoadConfig then
			task.spawn(function()
				task.wait(0.5)
				local ok, msg = configApi.load()
				if ok then cfgStatus.Text = msg end
			end)
		end
	end)

	if not built then
		gui:Destroy()
		error(buildErr, 0)
	end

	-- новое меню готово: старое (длинное) убираем
	menu:Destroy()
end)

print("[ESP] дополнения загружены")

-- ESP_Aim_V22 | LocalScript -> StarterPlayer > StarterPlayerScripts
-- ВСЁ В ОДНОМ: ESP по ролям, наводка с фокусом на одной цели,
-- авто-стрельба, ускорение машины, меню

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer

local CONFIG = {
	-- функции (меняются в меню)
	ESP = false,
	ShowNames = true,
	ShowDistance = true,
	Aim = false,
	LockTarget = true,      -- держаться на одном игроке, пока он не умер/не вышел
	AutoFire = false,       -- false = стреляешь сам, true = стреляет само
	WallCheck = true,
	FriendsAsParty = true, -- друзья Roblox считаются своими
	PartyMembersSafe = true,
	LegacyBoxes = false, -- дополнительно показывать старые 2D-боксы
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

	local gas = false
	if seat:IsA("VehicleSeat") then
		gas = seat.ThrottleFloat > 0 -- только газ вперёд; задний ход не усиливаем
	else
		gas = UserInputService:IsKeyDown(Enum.KeyCode.W)
	end
	if not gas then return end

	local root = seat.AssemblyRootPart
	if not root then return end

	local v = root.AssemblyLinearVelocity
	local forward = seat.CFrame.LookVector
	local forwardFlat = Vector3.new(forward.X, 0, forward.Z)
	if forwardFlat.Magnitude < 0.001 then return end
	forwardFlat = forwardFlat.Unit
	local forwardSpeed = Vector3.new(v.X, 0, v.Z):Dot(forwardFlat)
	if forwardSpeed < CONFIG.BoostMaxSpeed then
		local newSpeed = math.min(math.max(0, forwardSpeed) + CONFIG.BoostAccel * dt, CONFIG.BoostMaxSpeed)
		local lateral = Vector3.new(v.X, 0, v.Z) - forwardFlat * forwardSpeed
		local newFlat = forwardFlat * newSpeed + lateral
		root.AssemblyLinearVelocity = Vector3.new(newFlat.X, v.Y, newFlat.Z)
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
			data.highlight.Enabled = visible and (CONFIG.Highlight == true or CONFIG.Chams == true)
			data.highlight.FillColor = CONFIG.Chams and CONFIG.ChamsColor or color
			data.highlight.OutlineColor = CONFIG.Chams and CONFIG.ChamsColor or color
			data.highlight.FillTransparency = CONFIG.Chams and 0.48 or 0.85
			data.highlight.OutlineTransparency = CONFIG.Chams and 0.05 or 0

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
CONFIG.ItemDetect = false  -- искать полицию по предметам (значок, наручники)
CONFIG.MaskDeep = false    -- глубокий поиск маски по всему телу
CONFIG.SpeedBoost = false -- ускорение управляется ползунком CarSpeed
CONFIG.LootESP = false
CONFIG.LootRadius = 500
CONFIG.LootWholeMap = false
CONFIG.FireRadius = 60     -- насколько близко к центру должна быть цель для выстрела (пиксели)
CONFIG.FireByClick = true  -- кроме tool:Activate() ещё и имитировать клик
CONFIG.LockRange = 600     -- дальше этого расстояния цель сбрасывается
CONFIG.Smoothness = 0.6

local restoreNoclip = function() end
local flyUpHeld = false
local flyDownHeld = false
local upButton = nil
local downButton = nil

CONFIG.Highlight = false
CONFIG.Boxes = true

-- V21: дополнительные локальные настройки персонажа и освещения.
CONFIG.WalkSpeedEnabled = false
CONFIG.WalkSpeedValue = 16
CONFIG.JumpBoostEnabled = false
CONFIG.JumpBoostValue = 50
CONFIG.Fullbright = false

local baselineCharacter = nil
local baselineWalkSpeed = nil
local baselineJumpPower = nil
local baselineJumpHeight = nil
local function captureMovementBaseline(character)
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    baselineCharacter = character
    baselineWalkSpeed = humanoid.WalkSpeed
    baselineJumpPower = humanoid.JumpPower
    baselineJumpHeight = humanoid.JumpHeight
end

localPlayer.CharacterAdded:Connect(function(character)
    task.wait(0.25)
    captureMovementBaseline(character)
end)
if localPlayer.Character then captureMovementBaseline(localPlayer.Character) end

local Lighting = game:GetService("Lighting")
local originalLighting = {
    Brightness = Lighting.Brightness,
    ClockTime = Lighting.ClockTime,
    FogEnd = Lighting.FogEnd,
    GlobalShadows = Lighting.GlobalShadows,
}
local function applyFullbright(enabled)
    if enabled then
        Lighting.Brightness = 2
        Lighting.ClockTime = 14
        Lighting.FogEnd = 100000
        Lighting.GlobalShadows = false
    else
        Lighting.Brightness = originalLighting.Brightness
        Lighting.ClockTime = originalLighting.ClockTime
        Lighting.FogEnd = originalLighting.FogEnd
        Lighting.GlobalShadows = originalLighting.GlobalShadows
    end
end

local function applyLocalMovement()
    local character = localPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    if baselineCharacter ~= character then captureMovementBaseline(character) end
    if CONFIG.WalkSpeedEnabled then
        humanoid.WalkSpeed = CONFIG.WalkSpeedValue
    elseif baselineWalkSpeed then
        humanoid.WalkSpeed = baselineWalkSpeed
    end
    if CONFIG.JumpBoostEnabled then
        if humanoid.UseJumpPower then
            humanoid.JumpPower = CONFIG.JumpBoostValue
        else
            humanoid.JumpHeight = CONFIG.JumpBoostValue
        end
    else
        if humanoid.UseJumpPower and baselineJumpPower then
            humanoid.JumpPower = baselineJumpPower
        elseif baselineJumpHeight then
            humanoid.JumpHeight = baselineJumpHeight
        end
    end
end

-- Автопоиск только инвентаризирует объекты. Не вызывает неизвестные RemoteEvents
-- и не пытается угадывать сетевые протоколы игры.
local discoveryReport = "Автопоиск ещё не запускался."
local function runDiscovery()
    local counts = {Tools = 0, VehicleSeats = 0, Prompts = 0, Modules = 0, RemoteEvents = 0, RemoteFunctions = 0, TaggedLoot = 0}
    local samples = {}
    local roots = {workspace, game:GetService("ReplicatedStorage"), localPlayer:FindFirstChildOfClass("PlayerGui")}
    local seen = {}
    for _, root in ipairs(roots) do
        if root then
            for _, obj in ipairs(root:GetDescendants()) do
                if not seen[obj] then
                    seen[obj] = true
                    if obj:IsA("Tool") then counts.Tools += 1
                    elseif obj:IsA("VehicleSeat") then counts.VehicleSeats += 1
                    elseif obj:IsA("ProximityPrompt") then counts.Prompts += 1
                    elseif obj:IsA("ModuleScript") then counts.Modules += 1
                    elseif obj:IsA("RemoteEvent") then counts.RemoteEvents += 1
                    elseif obj:IsA("RemoteFunction") then counts.RemoteFunctions += 1 end
                    if (#samples < 18) and (obj:IsA("Tool") or obj:IsA("VehicleSeat") or obj:IsA("ProximityPrompt") or obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction")) then
                        table.insert(samples, obj.ClassName .. ": " .. obj:GetFullName())
                    end
                end
            end
        end
    end
    local CollectionService = game:GetService("CollectionService")
    counts.TaggedLoot = #CollectionService:GetTagged("Loot")
    discoveryReport = string.format(
        "Найдено: Tools %d | VehicleSeats %d | Prompts %d | Modules %d | RemoteEvents %d | RemoteFunctions %d | Loot tags %d\nПримеры:\n%s",
        counts.Tools, counts.VehicleSeats, counts.Prompts, counts.Modules, counts.RemoteEvents, counts.RemoteFunctions, counts.TaggedLoot,
        (#samples > 0 and table.concat(samples, "\n") or "Подходящих объектов не найдено")
    )
    print("[ESP_Aim_V22 discovery]\n" .. discoveryReport)
    return discoveryReport
end
CONFIG.Skeleton = false
CONFIG.Chams = false
CONFIG.BoxColor = Color3.fromRGB(122, 84, 255)
CONFIG.SkeletonColor = Color3.fromRGB(80, 220, 255)
CONFIG.ChamsColor = Color3.fromRGB(122, 84, 255)
CONFIG.HealthBar = true
CONFIG.WeaponInfo = true
CONFIG.NameSize = 12
CONFIG.ShowFov = true
CONFIG.MaxAimDistance = 500
CONFIG.AimGroups = { Head = true, Body = false, Arms = false, Legs = false }
CONFIG.AimBind = ""         -- "K:E" (клавиша) или "M:MouseButton2" (кнопка мыши)
CONFIG.AimBindHold = false  -- по умолчанию: нажал = включил/выключил
CONFIG.AimBindHold = false -- принудительно отключаем режим удержания
CONFIG.AimButton = false    -- круглая кнопка AIM на экране (для телефона)
CONFIG.PlayerList = false
CONFIG.LootWords = "loot,steal,rob,grab,take,collect,ограб,укра,взя,забр,собр,лут"
CONFIG.AutoLoadConfig = true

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
		if CONFIG.FriendsAsParty and friendCache[player.UserId] == true then return true end
		if not CONFIG.PartyMembersSafe then return false end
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

		-- Ускорение машины: добавляем скорость только при положительном газе.
		-- Задний ход и боковое движение не усиливаем и не меняем направление сами.
		if CONFIG.CarSpeed > 0 and seated and seat:IsA("VehicleSeat") then
			local throttle = seat.ThrottleFloat
			if throttle > 0.05 then
				local carRoot = seat.AssemblyRootPart
				if carRoot then
					local v = carRoot.AssemblyLinearVelocity
					local look = seat.CFrame.LookVector
					local forward = Vector3.new(look.X, 0, look.Z)
					if forward.Magnitude > 0.001 then
						forward = forward.Unit
						local flat = Vector3.new(v.X, 0, v.Z)
						local along = flat:Dot(forward)
						if along >= -0.5 and along < CONFIG.CarSpeed then
							local accel = math.max(70, CONFIG.CarSpeed * 0.8) * throttle
							local target = math.min(math.max(0, along) + accel * dt, CONFIG.CarSpeed)
							local lateral = flat - forward * along
							local result = forward * target + lateral
							carRoot.AssemblyLinearVelocity = Vector3.new(result.X, v.Y, result.Z)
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
        if CONFIG.ExcludeFriends and friendCache[player.UserId] == true then return nil end
        if CONFIG.TargetTeams and localPlayer.Team ~= nil and player.Team ~= localPlayer.Team then return nil end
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
				and now - lastShotTime >= CONFIG.FireDelay
                and math.random(1, 100) <= math.clamp(CONFIG.HitChance or 100, 1, 100) then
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
-- 6. Оверлей игроков: боксы, здоровье, оружие / патроны / перезарядка
----------------------------------------------------------------
safe("оверлей игроков", function()
	local overlays = {}
	local AMMO_KEYS = { "ammo", "currentammo", "clip", "mag", "magazine", "bullets", "rounds", "ammoinclip", "clipammo", "magammo", "loadedammo", "currentmagazine", "ammocount", "currentclip", "magazineammo", "ammoingun", "loadedrounds" }
	local RESERVE_KEYS = { "reserve", "reserveammo", "totalammo", "storedammo", "spareammo", "ammoreserve", "reservecount", "backpackammo", "reservecount", "ammoinreserve", "extraammo" }
	local RELOAD_KEYS = { "reloading", "isreloading", "reload", "isreload", "reloadactive", "currentlyreloading", "reloadinprogress", "isloading" }

	local function normalizeKey(name)
		return string.lower(tostring(name)):gsub("[_%-%s]", "")
	end
	local function keyIn(list, name)
		local normalized = normalizeKey(name)
		for _, key in ipairs(list) do
			if normalized == normalizeKey(key) then return true end
		end
		return false
	end

	local function readNumber(holder, keys, deep)
		for k, v in pairs(holder:GetAttributes()) do
			if type(v) == "number" and keyIn(keys, k) then return v end
		end
		if deep then
			for _, d in ipairs(holder:GetDescendants()) do
				for k, v in pairs(d:GetAttributes()) do
					if type(v) == "number" and keyIn(keys, k) then return v end
				end
				if (d:IsA("NumberValue") or d:IsA("IntValue")) and keyIn(keys, d.Name) then
					return d.Value
				elseif d:IsA("StringValue") and keyIn(keys, d.Name) then
					local n = tonumber(d.Value)
					if n then return n end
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
			for k, v in pairs(d:GetAttributes()) do
				if v == true and keyIn(RELOAD_KEYS, k) then return true end
			end
			if d:IsA("BoolValue") and d.Value and keyIn(RELOAD_KEYS, d.Name) then return true end
		end
		return false
	end

	local SKELETON_LINKS = {
		{"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
		{"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"}, {"LeftLowerArm", "LeftHand"},
		{"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"}, {"RightLowerArm", "RightHand"},
		{"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"}, {"LeftLowerLeg", "LeftFoot"},
		{"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"}, {"RightLowerLeg", "RightFoot"},
		{"Head", "Torso"}, {"Torso", "Left Arm"}, {"Torso", "Right Arm"},
		{"Torso", "Left Leg"}, {"Torso", "Right Leg"},
	}
	local function makeSkeleton(character, color)
		local folder = Instance.new("Folder")
		folder.Name = "ESP_SkeletonBeams"
		folder.Parent = character
		local madeAttachments = {}
		local function makeAttachment(part, name, position)
			if not part or not part:IsA("BasePart") then return nil end
			local a = Instance.new("Attachment")
			a.Name = name
			a.Position = position or Vector3.zero
			a.Parent = part
			table.insert(madeAttachments, a)
			return a
		end
		local made = 0
		-- Motor6D joints are more reliable than hard-coded body-part names across R6/R15/custom rigs.
		for _, joint in ipairs(character:GetDescendants()) do
			if joint:IsA("Motor6D") and joint.Part0 and joint.Part1 then
				local a0 = makeAttachment(joint.Part0, "ESP_SkeletonA0", joint.C0.Position)
				local a1 = makeAttachment(joint.Part1, "ESP_SkeletonA1", joint.C1.Position)
				if a0 and a1 then
					local beam = Instance.new("Beam")
					beam.Name = "ESP_SkeletonLine"
					beam.Attachment0 = a0
					beam.Attachment1 = a1
					beam.FaceCamera = true
					beam.Width0 = 0.045
					beam.Width1 = 0.045
					beam.Color = ColorSequence.new(color)
					beam.LightEmission = 0.65
					beam.Parent = folder
					made += 1
				end
			end
		end
		return folder, madeAttachments
	end

	local function removeSkeleton(o)
		if not o then return end
		if o.skeletonFolder then o.skeletonFolder:Destroy() end
		for _, a in ipairs(o.skeletonAttachments or {}) do
			if a and a.Parent then a:Destroy() end
		end
		o.skeletonFolder = nil
		o.skeletonAttachments = nil
	end

	local function createOverlay(root, character)
		local box = Instance.new("BoxHandleAdornment")
		box.Name = "ESP_3D_Box"
		box.Adornee = root
		box.AlwaysOnTop = true
		box.ZIndex = 10
		box.Transparency = 0.08
		box.Color3 = CONFIG.BoxColor
		box.Parent = root
		local boxCF, boxSize = character:GetBoundingBox()
		box.Size = boxSize + Vector3.new(0.12, 0.12, 0.12)
		box.CFrame = root.CFrame:ToObjectSpace(boxCF)

		local legacyGui = Instance.new("BillboardGui")
		legacyGui.Name = "ESP_Legacy2DBox"
		legacyGui.Adornee = root
		legacyGui.AlwaysOnTop = true
		legacyGui.LightInfluence = 0
		legacyGui.Size = UDim2.new(3.4, 0, 5.8, 0)
		legacyGui.StudsOffset = Vector3.new(0, 0.2, 0)
		legacyGui.Parent = root
		local legacyFrame = Instance.new("Frame")
		legacyFrame.Name = "Outline"
		legacyFrame.BackgroundTransparency = 1
		legacyFrame.Size = UDim2.fromScale(1, 1)
		legacyFrame.Parent = legacyGui
		local legacyStroke = Instance.new("UIStroke")
		legacyStroke.Thickness = 1.5
		legacyStroke.Color = CONFIG.BoxColor
		legacyStroke.Parent = legacyFrame
		legacyGui.Enabled = CONFIG.LegacyBoxes

		local gui = Instance.new("BillboardGui")
		gui.Name = "ESP_OverlayInfo"
		gui.Adornee = root
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.Size = UDim2.fromOffset(260, 58)
		gui.StudsOffset = Vector3.new(0, 3.4, 0)
		gui.Parent = root

		local hpBack = Instance.new("Frame")
		hpBack.Position = UDim2.new(0, -7, 0, 0)
		hpBack.Size = UDim2.new(0, 4, 0, 54)
		hpBack.BackgroundColor3 = Color3.fromRGB(10, 10, 10)
		hpBack.BackgroundTransparency = 0.2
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
		info.BackgroundTransparency = 1
		info.Size = UDim2.new(1, 0, 1, 0)
		info.Font = Enum.Font.GothamBold
		info.TextSize = 11
		info.TextStrokeTransparency = 0.25
		info.TextColor3 = Color3.new(1, 1, 1)
		info.TextWrapped = true
		info.Text = ""
		info.Parent = gui
		return { gui = gui, box = box, legacyGui = legacyGui, legacyStroke = legacyStroke, hpBack = hpBack, hpFill = hpFill, info = info }
	end

	local function buildInfo(character, hp, maxHp)
		local parts = {}
		local reloading = false
		if CONFIG.HealthBar and hp ~= nil then
			table.insert(parts, string.format("HP %d/%d", math.floor(hp), math.floor(maxHp or hp)))
		end
		if CONFIG.WeaponInfo then
			local tool = character:FindFirstChildOfClass("Tool")
			if tool then
				local ammo = readNumber(tool, AMMO_KEYS, true) or readNumber(character, AMMO_KEYS, true)
				local reserve = readNumber(tool, RESERVE_KEYS, true) or readNumber(character, RESERVE_KEYS, true)
				reloading = readReloading(tool) or readReloading(character)
				local ammoText = ammo and (tostring(math.floor(ammo)) .. (reserve and ("/" .. tostring(math.floor(reserve))) or "")) or "патроны: нет данных"
				table.insert(parts, tool.Name .. " • " .. ammoText .. (reloading and " • ПЕРЕЗАРЯДКА" or ""))
			else
				table.insert(parts, "оружие не экипировано")
			end
		end
		return table.concat(parts, " | "), reloading
	end

	local timer = 0
	RunService.Heartbeat:Connect(function(dt)
		timer = timer + dt
		if timer < 0.1 then return end
		timer = 0

		for p, o in pairs(overlays) do
			if not o.gui.Parent or not o.box.Parent then
				if o.gui then o.gui:Destroy() end
				if o.box then o.box:Destroy() end
				if o.legacyGui then o.legacyGui:Destroy() end
				removeSkeleton(o)
				overlays[p] = nil
			end
		end

		local myChar = localPlayer.Character
		local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
		local wanted = CONFIG.ESP and (CONFIG.Boxes or CONFIG.HealthBar or CONFIG.WeaponInfo or CONFIG.Skeleton or CONFIG.Chams or CONFIG.Highlight)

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
				if not o or not o.gui.Parent or not o.box.Parent or o.box.Adornee ~= root then
					if o then
						if o.gui then o.gui:Destroy() end
						if o.box then o.box:Destroy() end
						if o.legacyGui then o.legacyGui:Destroy() end
						removeSkeleton(o)
					end
					o = createOverlay(root, character)
					overlays[player] = o
				end
				local color = getColor(player)
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				local hp, maxHp, ratio = nil, nil, 1
				if humanoid and humanoid.MaxHealth > 0 then
					hp, maxHp = humanoid.Health, humanoid.MaxHealth
					ratio = math.clamp(hp / maxHp, 0, 1)
				end

				o.gui.Enabled = true
				o.box.Visible = CONFIG.Boxes
				o.box.Color3 = CONFIG.BoxColor
				o.legacyGui.Enabled = CONFIG.Boxes and CONFIG.LegacyBoxes
				o.legacyStroke.Color = CONFIG.BoxColor
				local boxCF, boxSize = character:GetBoundingBox()
				o.box.Size = boxSize + Vector3.new(0.12, 0.12, 0.12)
				o.box.CFrame = root.CFrame:ToObjectSpace(boxCF)
				o.hpBack.Visible = CONFIG.HealthBar
				if CONFIG.Skeleton then
					if not o.skeletonFolder or not o.skeletonFolder.Parent then
						o.skeletonFolder, o.skeletonAttachments = makeSkeleton(character, CONFIG.SkeletonColor)
					end
					for _, beam in ipairs(o.skeletonFolder:GetChildren()) do
						if beam:IsA("Beam") then beam.Color = ColorSequence.new(CONFIG.SkeletonColor) end
					end
				else
					removeSkeleton(o)
				end
				local baseHighlight = tracked[player] and tracked[player].highlight
				if baseHighlight then
					baseHighlight.Enabled = CONFIG.Chams or CONFIG.Highlight
					baseHighlight.FillColor = CONFIG.Chams and CONFIG.ChamsColor or color
					baseHighlight.OutlineColor = CONFIG.Chams and CONFIG.ChamsColor or color
					baseHighlight.FillTransparency = CONFIG.Chams and 0.48 or 0.85
				end
				o.hpFill.Size = UDim2.new(1, 0, ratio, 0)
				o.hpFill.BackgroundColor3 = Color3.fromHSV(ratio * 0.33, 0.9, 1)

				local text, reloading = buildInfo(character, hp, maxHp)
				o.info.Visible = text ~= ""
				o.info.Text = text
				o.info.TextColor3 = reloading and Color3.fromRGB(255, 170, 60) or Color3.new(1, 1, 1)
			elseif o and o.gui.Parent then
				o.gui.Enabled = false
				o.box.Visible = false
				if o.legacyGui then o.legacyGui.Enabled = false end
				removeSkeleton(o)
			end
		end
	end)
end)

----------------------------------------------------------------
-- 7. Лут в зданиях
-- Находит: (1) предметы с тегом "Loot", (2) ProximityPrompt с подходящим
-- текстом действия (слова задаются в меню). Группирует по зданиям и
-- показывает над ними количество и сумму (если у предмета есть цена).
-- Цена: ищется по атрибутам/Value-объектам с ключами Price/Value/Cost/Cash/Reward и похожими именами.
-- Название здания: атрибут Building или имя ближайшей модели.
----------------------------------------------------------------
safe("лут", function()
	local CollectionService = game:GetService("CollectionService")

	local items = {}
	local markers = {}
	local scanned = false
	local scanning = false
	local lastText = "Лут: выключено"

	local folder = Instance.new("Folder")
	folder.Name = "LootESP"
	folder.Parent = workspace

	local VALUE_KEYS = { "price", "value", "worth", "sellprice", "cashvalue", "rewardvalue", "estimatedvalue", "cost", "money", "amount", "itemvalue", "marketvalue", "lootvalue", "baseprice", "resalevalue" }
	local DEFAULT_LOOT_WORDS = { "loot", "steal", "rob", "grab", "take", "collect", "ограб", "укра", "взя", "забр", "собр", "лут", "обыск", "search" }
	local function isPlayerCharacter(inst)
		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			if character and inst:IsDescendantOf(character) then return true end
		end
		return false
	end
	local function promptIsLoot(prompt)
		if not prompt:IsA("ProximityPrompt") or isPlayerCharacter(prompt) then return false end
		local text = string.lower((prompt.ActionText or "") .. " " .. (prompt.ObjectText or ""))
		for _, word in ipairs(DEFAULT_LOOT_WORDS) do
			if string.find(text, word, 1, true) then return true end
		end
		return false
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
		local function keyLooksLikePrice(key)
			local k = string.lower(tostring(key)):gsub("[_%-%s]", "")
			for _, word in ipairs(VALUE_KEYS) do
				local w = string.lower(word):gsub("[_%-%s]", "")
				if k == w or string.find(k, w, 1, true) then return true end
			end
			return false
		end
		for k, v in pairs(inst:GetAttributes()) do
			if keyLooksLikePrice(k) then
				if type(v) == "number" then return v end
				if type(v) == "string" then
					local n = tonumber((v:gsub("[^%d%.%-]", "")))
					if n then return n end
				end
			end
		end
		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("ValueBase") and keyLooksLikePrice(d.Name) then
				local v = d.Value
				if type(v) == "number" then return v end
				if type(v) == "string" then
					local n = tonumber((v:gsub("[^%d%.%-]", "")))
					if n then return n end
				end
			end
		end
		return nil
	end

	local function getValue(inst)
		local cur = inst
		local depth = 0
		while cur and cur ~= workspace and depth < 12 do
			local v = numberFrom(cur)
			if v ~= nil then return v end
			cur = cur.Parent
			depth += 1
		end
		return nil
	end

	local function ownerName(inst)
		local cur = inst
		local fallback = nil
		while cur and cur ~= workspace do
			local b = cur:GetAttribute("BuildingName") or cur:GetAttribute("Building") or cur:GetAttribute("BuildingId")
			if type(b) == "string" and b ~= "" then return b end
			if cur:IsA("Model") then
				local n = string.lower(cur.Name)
				if string.find(n, "building", 1, true) or string.find(n, "house", 1, true) or string.find(n, "jewelry", 1, true) or string.find(n, "store", 1, true) or string.find(n, "bank", 1, true) or string.find(n, "shop", 1, true) or string.find(n, "interior", 1, true) then return cur.Name end
				fallback = cur.Name
			end
			cur = cur.Parent
		end
		return fallback
	end

	local function consider(inst)
		if isPlayerCharacter(inst) then return end
		local n = string.lower(inst.Name):gsub("[_%-%s]", "")
		local nameCandidate = string.find(n, "lootnode", 1, true) or string.find(n, "container", 1, true)
			or string.find(n, "cupboard", 1, true) or string.find(n, "trashcan", 1, true)
			or string.find(n, "cashregister", 1, true) or string.find(n, "displaycase", 1, true)
		if CollectionService:HasTag(inst, "Loot") or promptIsLoot(inst) or (nameCandidate and (inst:IsA("Model") or inst:IsA("BasePart"))) then
			local root = inst
			if inst:IsA("ProximityPrompt") then
				local cur = inst.Parent
				while cur and cur ~= workspace and not cur:IsA("Model") do cur = cur.Parent end
				if cur and cur:IsA("Model") then root = cur end
			elseif not inst:IsA("Model") and not CollectionService:HasTag(inst, "Loot") then
				local cur = inst.Parent
				while cur and cur ~= workspace do
					if cur:IsA("Model") and (string.find(string.lower(cur.Name), "lootnode", 1, true) or string.find(string.lower(cur.Name), "container", 1, true) or string.find(string.lower(cur.Name), "cupboard", 1, true) or string.find(string.lower(cur.Name), "trashcan", 1, true)) then root = cur break end
					cur = cur.Parent
				end
			end
			items[root] = true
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
		if scanned then consider(inst) end
	end)

	local function startScan()
		if scanned or scanning then return end
		scanning = true
		task.spawn(function()
			local n = 0
			for _, d in ipairs(workspace:GetDescendants()) do
				consider(d)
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

	local function money(n)
		local s = tostring(math.floor(n + 0.5))
		while true do
			local replaced, count = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
			s = replaced
			if count == 0 then break end
		end
		return s
	end

	local function refresh()
		if not CONFIG.LootESP then
			clearMarkers()
			lastText = "Лут: выключено"
			return
		end
		startScan()

		local clusters = {}
		local total = 0
		local myCharacter = localPlayer.Character
		local myRoot = myCharacter and myCharacter:FindFirstChild("HumanoidRootPart")
		for inst in pairs(items) do
			if inst.Parent and inst:IsDescendantOf(workspace) then
				local pos = getPos(inst)
				if pos and (CONFIG.LootWholeMap or not myRoot or (pos - myRoot.Position).Magnitude <= (CONFIG.LootRadius or 500)) then
					total = total + 1
					local building = ownerName(inst)
					if not building then
						-- Без явной модели/атрибута здания предмет не показываем.
						continue
					end
					local key = building
					local c = clusters[key]
					if not c then
						c = { count = 0, sum = Vector3.new(0, 0, 0), value = 0, valued = 0, unpriced = 0, name = building, mixed = false }
						clusters[key] = c
					end
					c.count = c.count + 1
					c.sum = c.sum + pos
					local v = getValue(inst)
					if v ~= nil then
						c.value = c.value + v
						c.valued = c.valued + 1
					else
						c.unpriced = c.unpriced + 1
					end
					local nm = ownerName(inst)
					if nm then
						if c.name and c.name ~= nm then c.mixed = true end
						c.name = c.name or nm
					end
				end
			else
				items[inst] = nil
			end
		end

		local groups = 0
		for key, m in pairs(markers) do
			if not clusters[key] then
				m.part:Destroy()
				markers[key] = nil
			end
		end
		for key, c in pairs(clusters) do
			groups = groups + 1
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
				gui.MaxDistance = 2500
				gui.Adornee = part
				gui.Parent = part

				local label = Instance.new("TextLabel")
				label.BackgroundTransparency = 1
				label.Size = UDim2.fromScale(1, 1)
				label.Font = Enum.Font.GothamBold
				label.TextSize = 13
				label.TextColor3 = Color3.fromRGB(255, 215, 80)
				label.TextStrokeTransparency = 0.3
				label.Parent = gui

				m = { part = part, label = label }
				markers[key] = m
			end
			m.part.Position = c.sum / c.count + Vector3.new(0, 6, 0)
			local name = c.name or "Здание"
			if c.valued > 0 and c.unpriced == 0 then
				m.label.Text = string.format("%s • %d предмета\n%s$ вынести", name, c.count, money(c.value))
			elseif c.valued > 0 then
				m.label.Text = string.format("%s • %d предмета\n%s$ + %d без цены", name, c.count, money(c.value), c.unpriced)
			else
				m.label.Text = string.format("%s • %d предмета\nстоимость не передана игрой", name, c.count)
			end
		end

		if scanning then
			lastText = string.format("Лут: идёт поиск... найдено %d", total)
		else
			lastText = string.format("Лут: предметов %d, зданий/групп %d", total, groups)
		end
	end

	lootInfo = function() return lastText end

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
-- 8. Бинд наводки + кнопка AIM на экране
----------------------------------------------------------------
safe("бинд наводки", function()
	local held = false
	local toggled = false
	local buttonHeld = false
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

	local function matches(input)
		if CONFIG.AimBind == "" then return false end
		return bindName(input) == CONFIG.AimBind
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if capturing then
			local name = bindName(input)
			if name then
				if name == "K:Escape" then name = "" end
				CONFIG.AimBind = name
				held = false
				toggled = false
				local cb = capturing
				capturing = nil
				cb()
			end
			return
		end
		if processed then return end
		if matches(input) then
			if CONFIG.AimBindHold then
				held = true
			else
				toggled = not toggled
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if CONFIG.AimBindHold and matches(input) then
			held = false
		end
	end)

	aimGate = function()
		local usesBind = CONFIG.AimBind ~= ""
		if not usesBind and not CONFIG.AimButton then return true end
		local active = false
		if usesBind then
			if CONFIG.AimBindHold then active = held else active = toggled end
		end
		if CONFIG.AimButton and buttonHeld then active = true end
		return active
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

	-- Кнопка AIM: нажатие переключает состояние; положение можно перетаскивать.
	local aimButton = Instance.new("TextButton")
	aimButton.Name = "AimButton"
	aimButton.AnchorPoint = Vector2.new(1, 0.5)
	aimButton.Position = UDim2.new(1, -20, 0.5, 110)
	aimButton.Size = UDim2.fromOffset(60, 60)
	aimButton.BackgroundColor3 = COLOR_BG
	aimButton.BackgroundTransparency = 0.15
	aimButton.BorderSizePixel = 0
	aimButton.AutoButtonColor = false
	aimButton.Font = Enum.Font.GothamBold
	aimButton.TextSize = 14
	aimButton.TextColor3 = Color3.new(1, 1, 1)
	aimButton.Text = "AIM"
	aimButton.Visible = false
	aimButton.Parent = screenGui
	Instance.new("UICorner", aimButton).CornerRadius = UDim.new(1, 0)
	local stroke = Instance.new("UIStroke", aimButton)
	stroke.Color = Color3.fromRGB(122, 84, 255)
	stroke.Thickness = 2

	local dragging = false
	local dragStart, startPos
	local moved = false
	aimButton.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = aimButton.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					if not moved then buttonHeld = not buttonHeld end
				end
			end)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local delta = input.Position - dragStart
		if math.abs(delta.X) + math.abs(delta.Y) > 6 then moved = true end
		if moved then
			aimButton.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end)

	RunService.Heartbeat:Connect(function()
		aimButton.Visible = CONFIG.AimButton and CONFIG.Aim
		if not CONFIG.AimButton then buttonHeld = false end
		aimButton.Text = buttonHeld and "AIM ON" or "AIM"
	end)
end)

----------------------------------------------------------------
-- 9. Список игроков: "ник 500м", цвет по роли
----------------------------------------------------------------
safe("список игроков", function()
	local MAX_ROWS = 14

	local panel = Instance.new("Frame")
	panel.Name = "PlayerList"
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -12, 0, 90)
	panel.Size = UDim2.new(0, 292, 0, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = Color3.fromRGB(14, 14, 20)
	panel.BackgroundTransparency = 0.12
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Draggable = true
	panel.Visible = false
	panel.Parent = screenGui
	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)
	local stroke = Instance.new("UIStroke", panel)
	stroke.Color = Color3.fromRGB(122, 84, 255)
	stroke.Transparency = 0.4

	local pad = Instance.new("UIPadding", panel)
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)

	local layout = Instance.new("UIListLayout", panel)
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder

	local header = Instance.new("Frame")
	header.LayoutOrder = 0
	header.Size = UDim2.new(1, 0, 0, 22)
	header.BackgroundTransparency = 1
	header.Parent = panel

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, -54, 1, 0)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(236, 236, 246)
	title.Text = "Игроки"
	title.Parent = header

	local collapsed = false
	local collapseButton = Instance.new("TextButton")
	collapseButton.Size = UDim2.fromOffset(24, 22)
	collapseButton.Position = UDim2.new(1, -24, 0, 0)
	collapseButton.BackgroundColor3 = Color3.fromRGB(36, 36, 48)
	collapseButton.TextColor3 = Color3.new(1, 1, 1)
	collapseButton.Font = Enum.Font.GothamBold
	collapseButton.TextSize = 13
	collapseButton.Text = "−"
	collapseButton.Parent = header
	Instance.new("UICorner", collapseButton).CornerRadius = UDim.new(0, 6)

	local rowsHolder = Instance.new("Frame")
	rowsHolder.LayoutOrder = 1
	rowsHolder.Size = UDim2.new(1, 0, 0, 0)
	rowsHolder.AutomaticSize = Enum.AutomaticSize.Y
	rowsHolder.BackgroundTransparency = 1
	rowsHolder.Parent = panel
	local grid = Instance.new("UIGridLayout", rowsHolder)
	grid.CellSize = UDim2.new(0.5, -3, 0, 18)
	grid.CellPadding = UDim2.fromOffset(6, 3)
	grid.SortOrder = Enum.SortOrder.LayoutOrder

	collapseButton.Activated:Connect(function()
		collapsed = not collapsed
		rowsHolder.Visible = not collapsed
		collapseButton.Text = collapsed and "+" or "−"
	end)

	local rows = {}
	for i = 1, MAX_ROWS + 1 do
		local row = Instance.new("Frame")
		row.LayoutOrder = i
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 20)
		row.Visible = false
		row.Parent = rowsHolder
		local nameLabel = Instance.new("TextLabel")
		nameLabel.Name = "PlayerName"
		nameLabel.BackgroundTransparency = 1
		nameLabel.Position = UDim2.fromOffset(0, 0)
		nameLabel.Size = UDim2.new(1, -58, 1, 0)
		nameLabel.Font = Enum.Font.GothamMedium
		nameLabel.TextSize = 12
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.Parent = row
		local distanceLabel = Instance.new("TextLabel")
		distanceLabel.Name = "Distance"
		distanceLabel.AnchorPoint = Vector2.new(1, 0)
		distanceLabel.Position = UDim2.new(1, 0, 0, 0)
		distanceLabel.Size = UDim2.fromOffset(54, 20)
		distanceLabel.BackgroundTransparency = 1
		distanceLabel.Font = Enum.Font.GothamBold
		distanceLabel.TextSize = 11
		distanceLabel.TextXAlignment = Enum.TextXAlignment.Right
		distanceLabel.TextColor3 = Color3.fromRGB(190, 190, 205)
		distanceLabel.Parent = row
		rows[i] = row
	end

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
		for i = 1, MAX_ROWS do
			local entry = list[i]
			local row = rows[i]
			if entry then
				row.Visible = true
				local dist = entry.distance < 99999 and (math.floor(entry.distance) .. "м") or "—"
				local nameLabel = row:FindFirstChild("PlayerName")
				local distanceLabel = row:FindFirstChild("Distance")
				if isSafe(entry.player) then
					nameLabel.TextColor3 = Color3.fromRGB(120, 120, 135)
					nameLabel.Text = entry.player.DisplayName .. "  • Party"
				else
					nameLabel.TextColor3 = getColor(entry.player)
					nameLabel.Text = entry.player.DisplayName
				end
				distanceLabel.Text = dist
			else
				row.Visible = false
			end
		end
		local extra = rows[MAX_ROWS + 1]
		if #list > MAX_ROWS then
			extra.Visible = true
			extra:FindFirstChild("PlayerName").TextColor3 = Color3.fromRGB(120, 120, 135)
			extra:FindFirstChild("PlayerName").Text = "... ещё " .. (#list - MAX_ROWS)
			extra:FindFirstChild("Distance").Text = ""
		else
			extra.Visible = false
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
		"ESP", "ShowNames", "ShowDistance", "Highlight", "Boxes", "Skeleton", "Chams", "HealthBar", "WeaponInfo",
		"NameSize", "MaxDistance", "FriendsAsParty", "PartyMembersSafe", "LegacyBoxes",
		"Aim", "LockTarget", "AutoFire", "FireByClick", "WallCheck", "FOV", "Smoothness",
		"MaxAimDistance", "ShowFov", "AimBind", "AimBindHold", "AimButton",
		"CarSpeed", "FlySpeed", "PlayerList", "LootESP", "LootRadius", "LootWholeMap", "LootWords",
		"PoliceWord", "MaskWord", "ItemDetect", "MaskDeep",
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
			if k == "AimBindHold" then v = false end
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
	local touchDevice = UserInputService.TouchEnabled
	local initialViewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(900, 600)
	local W, H
	if touchDevice then
		if initialViewport.X < initialViewport.Y then
			W, H = 420, 760 -- телефон вертикально: компактнее, с прокруткой
		else
			W, H = 820, 450 -- телефон горизонтально: не растягиваем на весь экран
		end
	else
		W, H = 540, 380 -- ПК: компактное окно
	end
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
			local maxScale = touchDevice and 0.78 or 1
			local sc = math.clamp(math.min((vp.X - 24) / W, (vp.Y - 24) / H), 0.30, maxScale)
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
		local previewRefresh = function() end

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

		local function rowColor(col, text, key, defaultHex)
			local row = Instance.new("Frame")
			row.LayoutOrder = nextOrder(col)
			row.Size = UDim2.new(1, 0, 0, 62)
			row.BackgroundColor3 = C_ROW
			row.BorderSizePixel = 0
			row.Parent = col.frame
			Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromOffset(10, 3)
			label.Size = UDim2.new(1, -20, 0, 20)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 12
			label.TextXAlignment = Enum.TextXAlignment.Left
			label.TextColor3 = C_TEXT
			label.Text = text
			label.Parent = row
			local palette = {
				Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 155, 55),
				Color3.fromRGB(255, 225, 75), Color3.fromRGB(75, 220, 120),
				Color3.fromRGB(65, 190, 255), Color3.fromRGB(122, 84, 255),
				Color3.fromRGB(225, 100, 255), Color3.fromRGB(245, 245, 250),
			}
			local holder = Instance.new("Frame")
			holder.BackgroundTransparency = 1
			holder.Position = UDim2.fromOffset(8, 28)
			holder.Size = UDim2.new(1, -16, 0, 26)
			holder.Parent = row
			local layout = Instance.new("UIListLayout")
			layout.FillDirection = Enum.FillDirection.Horizontal
			layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
			layout.VerticalAlignment = Enum.VerticalAlignment.Center
			layout.Padding = UDim.new(0, 7)
			layout.Parent = holder
			local buttons = {}
			local function refreshPalette()
				for _, entry in ipairs(buttons) do
					local selected = CONFIG[key] == entry.color
					entry.stroke.Thickness = selected and 3 or 1
					entry.stroke.Transparency = selected and 0 or 0.65
				end
			end
			for _, color in ipairs(palette) do
				local button = Instance.new("TextButton")
				button.Size = UDim2.fromOffset(22, 22)
				button.BackgroundColor3 = color
				button.BorderSizePixel = 0
				button.Text = ""
				button.Parent = holder
				Instance.new("UICorner", button).CornerRadius = UDim.new(1, 0)
				local stroke = Instance.new("UIStroke", button)
				stroke.Color = Color3.new(1, 1, 1)
				local entry = { color = color, stroke = stroke }
				table.insert(buttons, entry)
				button.Activated:Connect(function()
					CONFIG[key] = color
					refreshPalette()
					for _, f in ipairs(refreshers) do pcall(f) end
				end)
			end
			table.insert(refreshers, refreshPalette)
			refreshPalette()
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

		-- правая панель: выбор костей
		local bonesPanel = Instance.new("Frame")
		bonesPanel.Position = UDim2.new(0.56, 4, 0, 0)
		bonesPanel.Size = UDim2.new(0.44, -4, 1, 0)
		bonesPanel.BackgroundColor3 = C_PANEL
		bonesPanel.BorderSizePixel = 0
		bonesPanel.Parent = aimPage
		Instance.new("UICorner", bonesPanel).CornerRadius = UDim.new(0, 12)

		local figureHolder = Instance.new("ViewportFrame")
		figureHolder.BackgroundTransparency = 1
		figureHolder.Position = UDim2.new(0, 6, 0, 6)
		figureHolder.Size = UDim2.new(1, -12, 1, -12)
		figureHolder.Active = true
		figureHolder.Parent = bonesPanel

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

		local GROUP_LABELS = { Head = "Голова", Body = "Тело", Arms = "Руки", Legs = "Ноги" }
		local GROUP_ORDER = { "Head", "Body", "Arms", "Legs" }

		local function groupOfPart(name)
			if name == "Head" then return "Head" end
			if name == "UpperTorso" or name == "LowerTorso" or name == "Torso" or name == "HumanoidRootPart" then
				return "Body"
			end
			if string.find(name, "Arm", 1, true) or string.find(name, "Hand", 1, true) then return "Arms" end
			if string.find(name, "Leg", 1, true) or string.find(name, "Foot", 1, true) then return "Legs" end
			return nil
		end

		local figureParts = {}   -- [BasePart] = group
		local figureOriginal = {} -- [BasePart] = {Color, Material}
		local chipRefreshers = {}

		local function tintFigure()
			for part, group in pairs(figureParts) do
				if part.Parent then
					local orig = figureOriginal[part]
					if CONFIG.AimGroups[group] then
						part.Color = ACCENT
						part.Material = Enum.Material.Neon
					elseif orig then
						part.Color = orig[1]
						part.Material = orig[2]
					end
				end
			end
		end

		local function refreshChips()
			for _, f in ipairs(chipRefreshers) do f() end
			tintFigure()
		end

		local function toggleGroup(group)
			CONFIG.AimGroups[group] = not CONFIG.AimGroups[group]
			refreshChips()
		end

		buildFigure = function()
			worldModel:ClearAllChildren()
			local oldPreviewInfo = figureHolder:FindFirstChild("PreviewWeaponInfo")
			if oldPreviewInfo then oldPreviewInfo:Destroy() end
			figureParts = {}
			figureOriginal = {}
			figureNote.Text = ""

			local character = localPlayer.Character
			if not character then
				figureNote.Text = "Аватар появится после загрузки персонажа"
				return
			end

			-- Загружаем настоящий AvatarDescription аккаунта: так в превью
			-- сохраняются Shirt/Pants, аксессуары и layered clothing.
			local clone = nil
			-- Сначала копируем фактический игровой аватар: он уже содержит одежду,
			-- аксессуары и облики, назначенные самой игрой.
			local wasArchivable = character.Archivable
			character.Archivable = true
			local cloneOk, cloneResult = pcall(function() return character:Clone() end)
			character.Archivable = wasArchivable
			if cloneOk then clone = cloneResult end
			if not clone then
				local avatarOk, avatarResult = pcall(function()
					local description = Players:GetHumanoidDescriptionFromUserId(localPlayer.UserId)
					return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
				end)
				if avatarOk then clone = avatarResult end
			end
			if not clone then
				figureNote.Text = "Не удалось загрузить аватар"
				return
			end

			for _, d in ipairs(clone:GetDescendants()) do
				if d:IsA("BaseScript") or d:IsA("BillboardGui") or d:IsA("Highlight") or d:IsA("Sound") then
					d:Destroy()
				end
			end
			-- Останавливаем анимационные смещения и оставляем Humanoid,
			-- чтобы одежда и аксессуары корректно отображались в ViewportFrame.
			for _, d in ipairs(clone:GetDescendants()) do
				if d:IsA("Motor6D") then d.Transform = CFrame.new() end
				if d:IsA("BasePart") then d.Anchored = true; d.CanCollide = false end
			end
			local previewHumanoid = clone:FindFirstChildOfClass("Humanoid")
			if previewHumanoid then
				previewHumanoid.Sit = false
				previewHumanoid.PlatformStand = false
				previewHumanoid.AutoRotate = true
			end
			clone:PivotTo(CFrame.new(0, 0, 0))

			for _, d in ipairs(clone:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					local group = groupOfPart(d.Name)
					if group then
						figureParts[d] = group
						figureOriginal[d] = { d.Color, d.Material }
					end
				end
			end
			clone.Parent = worldModel

			-- Живое превью ESP: бокс, скелет, чамсы и пример статуса оружия.
			local previewRoot = clone:FindFirstChild("HumanoidRootPart") or clone.PrimaryPart
			local previewHighlight = Instance.new("Highlight")
			previewHighlight.Name = "PreviewChams"
			previewHighlight.Adornee = clone
			previewHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			previewHighlight.FillColor = CONFIG.ChamsColor
			previewHighlight.OutlineColor = CONFIG.ChamsColor
			previewHighlight.FillTransparency = 0.48
			previewHighlight.Enabled = CONFIG.Chams
			previewHighlight.Parent = worldModel

			local previewBox = nil
			local previewLegacyBox = nil
			if previewRoot then
				previewBox = Instance.new("BoxHandleAdornment")
				previewBox.Name = "PreviewBox"
				previewBox.Adornee = previewRoot
				previewBox.Color3 = CONFIG.BoxColor
				previewBox.Transparency = 0.08
				previewBox.AlwaysOnTop = true
				previewBox.ZIndex = 8
				previewBox.Visible = CONFIG.Boxes
				previewBox.Parent = worldModel
				previewLegacyBox = Instance.new("BoxHandleAdornment")
				previewLegacyBox.Name = "PreviewLegacyBox"
				previewLegacyBox.Adornee = previewRoot
				previewLegacyBox.Color3 = CONFIG.BoxColor
				previewLegacyBox.Transparency = 0.25
				previewLegacyBox.AlwaysOnTop = true
				previewLegacyBox.ZIndex = 7
				previewLegacyBox.Visible = CONFIG.Boxes and CONFIG.LegacyBoxes
				previewLegacyBox.Parent = worldModel
			end
			-- Preview skeleton uses slim neon parts between joints; this is local to the viewport.
			local previewLines = Instance.new("Folder")
			previewLines.Name = "PreviewSkeleton"
			previewLines.Parent = worldModel
			local function addPreviewLine(aName, bName)
				local a, b = clone:FindFirstChild(aName), clone:FindFirstChild(bName)
				if not (a and b and a:IsA("BasePart") and b:IsA("BasePart")) then return end
				local delta = b.Position - a.Position
				if delta.Magnitude < 0.01 then return end
				local line = Instance.new("Part")
				line.Name = "SkeletonSegment"
				line.Anchored = true
				line.CanCollide = false
				line.CanQuery = false
				line.Material = Enum.Material.Neon
				line.Color = CONFIG.SkeletonColor
				line.Size = Vector3.new(0.035, 0.035, delta.Magnitude)
				line.CFrame = CFrame.lookAt((a.Position+b.Position)/2, b.Position)
				line.Parent = previewLines
			end
			local previewLinks = {
				{"Head","UpperTorso"},{"UpperTorso","LowerTorso"},
				{"UpperTorso","LeftUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"LeftLowerArm","LeftHand"},
				{"UpperTorso","RightUpperArm"},{"RightUpperArm","RightLowerArm"},{"RightLowerArm","RightHand"},
				{"LowerTorso","LeftUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"LeftLowerLeg","LeftFoot"},
				{"LowerTorso","RightUpperLeg"},{"RightUpperLeg","RightLowerLeg"},{"RightLowerLeg","RightFoot"},
				{"Head","Torso"},{"Torso","Left Arm"},{"Torso","Right Arm"},{"Torso","Left Leg"},{"Torso","Right Leg"},
			}
			for _, pair in ipairs(previewLinks) do addPreviewLine(pair[1], pair[2]) end
			for _, line in ipairs(previewLines:GetChildren()) do line.Transparency = CONFIG.Skeleton and 0.05 or 1 end

			local previewInfo = Instance.new("TextLabel")
			previewInfo.Name = "PreviewWeaponInfo"
			previewInfo.AnchorPoint = Vector2.new(0.5, 1)
			previewInfo.Position = UDim2.new(0.5, 0, 1, -4)
			previewInfo.Size = UDim2.new(1, -12, 0, 38)
			previewInfo.BackgroundColor3 = C_BG
			previewInfo.BackgroundTransparency = 0.2
			previewInfo.Font = Enum.Font.GothamBold
			previewInfo.TextSize = 11
			previewInfo.TextColor3 = C_TEXT
			previewInfo.TextWrapped = true
			local previewHp = previewHumanoid and math.floor(previewHumanoid.Health) or 0
			local previewMaxHp = previewHumanoid and math.floor(previewHumanoid.MaxHealth) or 0
			local previewTool = clone:FindFirstChildOfClass("Tool")
			if previewTool then
				previewInfo.Text = string.format("HP %d/%d  •  %s", previewHp, previewMaxHp, previewTool.Name)
			else
				previewInfo.Text = string.format("HP %d/%d  •  оружие не экипировано", previewHp, previewMaxHp)
			end
			previewInfo.Visible = CONFIG.WeaponInfo
			previewInfo.Parent = figureHolder
			local function refreshPreviewVisuals()
				if previewBox then previewBox.Visible = CONFIG.Boxes; previewBox.Color3 = CONFIG.BoxColor end
				if previewLegacyBox then previewLegacyBox.Visible = CONFIG.Boxes and CONFIG.LegacyBoxes; previewLegacyBox.Color3 = CONFIG.BoxColor end
				previewHighlight.Enabled = CONFIG.Chams
				previewHighlight.FillColor = CONFIG.ChamsColor
				previewHighlight.OutlineColor = CONFIG.ChamsColor
				for _, line in ipairs(previewLines:GetChildren()) do line.Transparency = CONFIG.Skeleton and 0.05 or 1 end
				for _, line in ipairs(previewLines:GetChildren()) do line.Color = CONFIG.SkeletonColor end
				previewInfo.Visible = CONFIG.WeaponInfo
			end
			previewRefresh = refreshPreviewVisuals
			table.insert(refreshers, refreshPreviewVisuals)

			local boxCF, boxSize = clone:GetBoundingBox()
			if previewBox and previewRoot then
				previewBox.Size = boxSize + Vector3.new(0.12, 0.12, 0.12)
				previewBox.CFrame = previewRoot.CFrame:ToObjectSpace(boxCF)
			end
			local center = boxCF.Position
			local dist = (boxSize.Y * 0.62) / math.tan(math.rad(figureCam.FieldOfView / 2)) + 2
			figureCam.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, -dist), center)
			tintFigure()
		end

		-- клик по силуэту выбирает кость
		figureHolder.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1
				and input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			local ok, err = pcall(function()
				local rx = input.Position.X - figureHolder.AbsolutePosition.X
				local ry = input.Position.Y - figureHolder.AbsolutePosition.Y
				local ray = figureCam:ViewportPointToRay(rx, ry)
				local result = worldModel:Raycast(ray.Origin, ray.Direction * 200)
				if result then
					local group = figureParts[result.Instance]
					if group then toggleGroup(group) end
				end
			end)
			if not ok then reportError("клик по силуэту", err) end
		end)

		-- Выбор частей тела выполняется нажатием непосредственно по модели.
		table.insert(refreshers, refreshChips)

		localPlayer.CharacterAdded:Connect(function()
			figureDirty = true
			if pageFrames["Визуал"].Visible and win.Visible then
				task.delay(1.5, function()
					figureDirty = false
					local ok, err = pcall(buildFigure)
					if not ok then reportError("силуэт", err) end
				end)
			end
		end)

		----------------------------------------------------------
		-- вкладка: Визуал
		----------------------------------------------------------
		local visPage = newPage("Визуал")
		local visCol = newColumn(visPage, UDim2.new(0, 0, 0, 0), UDim2.new(0.56, -4, 1, 0))
		bonesPanel.Position = UDim2.new(0.56, 4, 0, 0)
		bonesPanel.Size = UDim2.new(0.44, -4, 1, 0)
		bonesPanel.Parent = visPage

		rowToggle(visCol, "ESP (включить всё)", "ESP", function() previewRefresh() end)
		rowToggle(visCol, "Подсветка силуэта", "Highlight", function() previewRefresh() end)
		rowToggle(visCol, "Боксы", "Boxes", function() previewRefresh() end)
		rowToggle(visCol, "Скелет", "Skeleton", function() previewRefresh() end)
		rowToggle(visCol, "Чамсы", "Chams", function() previewRefresh() end)
		rowColor(visCol, "Цвет боксов", "BoxColor", "#7A54FF")
		rowColor(visCol, "Цвет скелета", "SkeletonColor", "#50DCFF")
		rowColor(visCol, "Цвет чамсов", "ChamsColor", "#7A54FF")
		rowToggle(visCol, "Здоровье", "HealthBar", function() previewRefresh() end)
		rowToggle(visCol, "Оружие, патроны, перезарядка", "WeaponInfo", function() previewRefresh() end)
		rowToggle(visCol, "Ники", "ShowNames", function() previewRefresh() end)
		rowToggle(visCol, "Дистанция", "ShowDistance", function() previewRefresh() end)
		rowSlider(visCol, "Размер ников", "NameSize", 8, 20, 1, function(v)
			return tostring(v)
		end)
		rowSlider(visCol, "Дистанция ESP", "MaxDistance", 100, 2000, 50, function(v)
			return v .. "м"
		end)
		rowToggle(visCol, "Друзья = свои (не ESP / не цель)", "FriendsAsParty")
		rowToggle(visCol, "Участники Party = свои (не ESP / не цель)", "PartyMembersSafe")
		rowToggle(visCol, "Старые 2D-боксы вместе с 3D", "LegacyBoxes", function() if previewRefresh then previewRefresh() end end)
		rowToggle(visCol, "Лут в зданиях", "LootESP")
		rowSlider(visCol, "Радиус поиска лута", "LootRadius", 500, 1000, 100, function(v)
			return v .. "м"
		end)
		rowToggle(visCol, "Искать по всей карте", "LootWholeMap")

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
		local friendsLabel = rowText(miscCol, "Друзья в этом сервере: проверка...", C_DIM, 11, false)
		task.spawn(function()
			while gui.Parent do
				local names = {}
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= localPlayer and friendCache[p.UserId] == true then
						table.insert(names, p.DisplayName .. " (@" .. p.Name .. ")")
					end
				end
				table.sort(names)
				friendsLabel.Text = #names > 0 and ("Друзья в этом сервере (" .. #names .. "):\n" .. table.concat(names, "\n")) or "Друзья в этом сервере: нет онлайн / проверка недоступна"
				task.wait(2)
			end
		end)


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
		-- Пересчитываем размер при повороте телефона и изменении области экрана.
		local cameraForResize = workspace.CurrentCamera
		if cameraForResize then
			cameraForResize:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				task.defer(fitWindow)
			end)
		end
		workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			local cam = workspace.CurrentCamera
			if cam then
				task.defer(fitWindow)
				cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
						task.defer(fitWindow)
				end)
			end
		end)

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

print("[ESP_Aim_V22] базовые системы загружены")

-- V22: дополнительные игровые настройки (локальные клиентские эффекты)
CONFIG.Spinbot = false
CONFIG.SpinSpeed = 18
CONFIG.NoRagdoll = false
CONFIG.CarGrip = 1
CONFIG.CarBrake = 1
CONFIG.RainbowCar = false
CONFIG.InstantEnterExit = false
CONFIG.HitChance = 100
CONFIG.VisibleOnly = true
CONFIG.ExcludeFriends = true
CONFIG.TargetTeams = false
CONFIG.RapidFire = false
CONFIG.RapidFireDelay = 0.06
CONFIG.AutoEquip = false
CONFIG.OffscreenArrows = false
CONFIG.BulletTracers = false
CONFIG.Hitmarkers = false
CONFIG.HitNotifications = false
CONFIG.GunSkins = false
CONFIG.LootMinValue = 0
CONFIG.AutoLoot = false
CONFIG.AutoDeposit = false
CONFIG.AutoTransfer = false

local v22OriginalPhysical = setmetatable({}, {__mode = "k"})
local v22RainbowHue = 0
local v22SpinConnection
local v22EffectsConnection
local v22LastCharacter
local v22LastVehicleModel

local function v22GetVehicleRoot()
    local char = localPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    return seat, seat and seat.AssemblyRootPart
end

local function v22SetVehicleGrip(multiplier)
    local seat, root = v22GetVehicleRoot()
    if not root then return false end
    local model = seat:FindFirstAncestorOfClass("Model") or root:FindFirstAncestorOfClass("Model")
    if not model then return false end
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then
            if not v22OriginalPhysical[part] then v22OriginalPhysical[part] = part.CustomPhysicalProperties end
            local old = v22OriginalPhysical[part]
            local density = old and old.Density or 1
            local friction = old and old.Friction or 0.3
            local elasticity = old and old.Elasticity or 0.1
            local fw = old and old.FrictionWeight or 1
            local ew = old and old.ElasticityWeight or 1
            part.CustomPhysicalProperties = PhysicalProperties.new(density, math.clamp(friction * multiplier, 0, 2), elasticity, fw, ew)
        end
    end
    return true
end

local function v22RestoreVehicleGrip()
    for part, props in pairs(v22OriginalPhysical) do
        if part and part.Parent then part.CustomPhysicalProperties = props end
        v22OriginalPhysical[part] = nil
    end
end

local function v22ApplyRagdollGuard()
    local char = localPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or not CONFIG.NoRagdoll then return end
    if hum.Health > 0 and (hum:GetState() == Enum.HumanoidStateType.Physics or hum:GetState() == Enum.HumanoidStateType.Ragdoll) then
        hum:ChangeState(Enum.HumanoidStateType.GettingUp)
    end
end

local function v22SetRainbow(model, dt)
    if not CONFIG.RainbowCar or not model then return end
    v22RainbowHue = (v22RainbowHue + dt * 0.12) % 1
    local color = Color3.fromHSV(v22RainbowHue, 0.9, 1)
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") and not part:GetAttribute("V22_OriginalColorSaved") then
            part:SetAttribute("V22_OriginalColorSaved", true)
            part:SetAttribute("V22_OriginalColor", part.Color)
        end
        if part:IsA("BasePart") then part.Color = color end
    end
end

local function v22RestoreRainbow(model)
    if not model then return end
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") and part:GetAttribute("V22_OriginalColorSaved") then
            local saved = part:GetAttribute("V22_OriginalColor")
            if typeof(saved) == "Color3" then part.Color = saved end
            part:SetAttribute("V22_OriginalColorSaved", nil)
            part:SetAttribute("V22_OriginalColor", nil)
        end
    end
end

local function v22EnterExitVehicle()
    local char = localPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    if hum.SeatPart then
        hum.Sit = false
        hum:ChangeState(Enum.HumanoidStateType.GettingUp)
        return
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local nearest, nearestDist = nil, 12
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("VehicleSeat") and obj.Occupant == nil then
            local dist = (obj.Position - root.Position).Magnitude
            if dist < nearestDist then nearest, nearestDist = obj, dist end
        end
    end
    if nearest then nearest:Sit(hum) end
end

local function v22FindEquippedTool()
    local char = localPlayer.Character
    return char and char:FindFirstChildOfClass("Tool")
end

local v22ToolConnections = {}
local function v22BindTool(tool)
    if not tool or not tool:IsA("Tool") or v22ToolConnections[tool] then return end
    v22ToolConnections[tool] = tool.Activated:Connect(function()
        -- Hook point for the game's own weapon controller. No unknown RemoteEvents are invoked.
    end)
end

local function v22AutoEquip()
    if not CONFIG.AutoEquip then return end
    local char = localPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local backpack = localPlayer:FindFirstChildOfClass("Backpack")
    if not hum or not backpack or char:FindFirstChildOfClass("Tool") then return end
    local tool = backpack:FindFirstChildOfClass("Tool")
    if tool then hum:EquipTool(tool) end
end

local v22Heartbeat = RunService.Heartbeat:Connect(function(dt)
    local char = localPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if char ~= v22LastCharacter then v22LastCharacter = char end
    if CONFIG.Spinbot and root and not (hum and hum.SeatPart) then
        root.AssemblyAngularVelocity = Vector3.new(0, CONFIG.SpinSpeed, 0)
    end
    v22ApplyRagdollGuard()
    v22AutoEquip()
    local seat, vehicleRoot = v22GetVehicleRoot()
    if seat and vehicleRoot then
        if CONFIG.CarSpeed and CONFIG.CarSpeed > 0 and seat:IsA("VehicleSeat") and seat.ThrottleFloat > 0 then
            local forward = seat.CFrame.LookVector
            local flat = Vector3.new(forward.X, 0, forward.Z)
            if flat.Magnitude > 0.01 then
                flat = flat.Unit
                local vel = vehicleRoot.AssemblyLinearVelocity
                local speed = Vector3.new(vel.X, 0, vel.Z):Dot(flat)
                if speed < CONFIG.CarSpeed then
                    local lateral = Vector3.new(vel.X, 0, vel.Z) - flat * speed
                    local nextSpeed = math.min(CONFIG.CarSpeed, speed + (CONFIG.BoostAccel or 70) * dt)
                    vehicleRoot.AssemblyLinearVelocity = Vector3.new((flat * nextSpeed + lateral).X, vel.Y, (flat * nextSpeed + lateral).Z)
                end
            end
        end
        if CONFIG.CarGrip and CONFIG.CarGrip ~= 1 then v22SetVehicleGrip(CONFIG.CarGrip) end
        local model = seat:FindFirstAncestorOfClass("Model")
        if CONFIG.RainbowCar then
            v22LastVehicleModel = model
            v22SetRainbow(model, dt)
        elseif v22LastVehicleModel then
            v22RestoreRainbow(v22LastVehicleModel)
            v22LastVehicleModel = nil
        end
    else
        if v22LastVehicleModel then v22RestoreRainbow(v22LastVehicleModel); v22LastVehicleModel = nil end
        if next(v22OriginalPhysical) then v22RestoreVehicleGrip() end
    end
end)

local v22CharacterAdded = localPlayer.CharacterAdded:Connect(function(character)
    task.wait(0.5)
    local hum = character:FindFirstChildOfClass("Humanoid")
    if hum then
        hum.StateChanged:Connect(function(_, newState)
            if CONFIG.NoRagdoll and (newState == Enum.HumanoidStateType.Ragdoll or newState == Enum.HumanoidStateType.Physics) then
                task.defer(v22ApplyRagdollGuard)
            end
        end)
    end
end)

----------------------------------------------------------------
-- V20: MACLIB UI (вкладки из согласованного списка)
-- Игровые параметры подключены к существующим системам V19.
----------------------------------------------------------------
task.wait(1.5)

local oldPlayerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
if oldPlayerGui then
    local oldTabs = oldPlayerGui:FindFirstChild("ESPMenuTabs")
    if oldTabs then oldTabs:Destroy() end
    local oldMenuGui = oldPlayerGui:FindFirstChild("ESPMenu")
    local oldMenu = oldMenuGui and oldMenuGui:FindFirstChild("Menu")
    if oldMenu then oldMenu.Visible = false end
end

local MacLib = loadstring(game:HttpGet("https://github.com/biggaboy212/Maclib/releases/latest/download/maclib.txt"))()
local Window = MacLib:Window({
    Title = "ESP_Aim_V22",
    Subtitle = "RPG Game Systems",
    Size = UserInputService.TouchEnabled and UDim2.fromOffset(620, 470) or UDim2.fromOffset(760, 560),
    DragStyle = 1,
    DisabledWindowControls = {},
    ShowUserInfo = true,
    Keybind = Enum.KeyCode.RightControl,
    AcrylicBlur = true,
})

local group = Window:TabGroup()
local tabs = {
    AimBot = group:Tab({Name = "AimBot", Image = "rbxassetid://10734950309"}),
    Visual = group:Tab({Name = "Visual", Image = "rbxassetid://10734950309"}),
    Player = group:Tab({Name = "Player", Image = "rbxassetid://10734950309"}),
    Cars = group:Tab({Name = "Cars", Image = "rbxassetid://10734950309"}),
    Other = group:Tab({Name = "Other", Image = "rbxassetid://10734950309"}),
}

local function section(tab, side, heading)
    local s = tab:Section({Side = side})
    s:Header({Name = heading})
    return s
end
local function toggle(s, label, key, callback)
    s:Toggle({Name = label, Default = CONFIG[key] == true, Callback = function(value)
        CONFIG[key] = value
        if callback then callback(value) end
    end}, "V22_" .. key)
end
local function slider(s, label, key, min, max, default, precision, onChange)
    s:Slider({Name = label, Minimum = min, Maximum = max, Default = CONFIG[key] or default,
        Precision = precision or 0, DisplayMethod = "Value", Callback = function(value)
            CONFIG[key] = value
            if onChange then onChange(value) end
        end}, "V22_" .. key)
end
local function button(s, label, callback)
    s:Button({Name = label, Callback = callback})
end

-- AIMBOT: переключатели управляют уже существующими aimStep / aimGate системами.
do
    local a = section(tabs.AimBot, "Left", "Targeting")
    toggle(a, "Aim Assist", "Aim", function(on) if not on then lockedPlayer = nil end end)
    toggle(a, "Lock Target", "LockTarget", function() lockedPlayer = nil end)
    toggle(a, "Auto Fire", "AutoFire")
    toggle(a, "Wall Check", "WallCheck")
    toggle(a, "Show FOV Circle", "ShowFov")
    slider(a, "FOV Radius", "FOV", 20, 500, 170, 0)
    slider(a, "Aim Smoothness", "Smoothness", 0.01, 1, 0.6, 2)
    slider(a, "Max Aim Distance", "MaxAimDistance", 50, 2000, 500, 0)
    slider(a, "Fire Radius", "FireRadius", 5, 250, 60, 0)
    local b = section(tabs.AimBot, "Right", "Target Parts")
    local partOptions = {"Head", "HumanoidRootPart", "UpperTorso", "Torso"}
    b:Dropdown({Name = "Target Part", Search = false, Multi = false, Required = true,
        Options = partOptions, Default = 1, Callback = function(value)
            if table.find(partOptions, value) then CONFIG.TargetPart = value end
        end}, "V22_TargetPart")
    b:Toggle({Name = "Target Head", Default = CONFIG.AimGroups.Head, Callback = function(value) CONFIG.AimGroups.Head = value end}, "V22_AimHead")
    b:Toggle({Name = "Target Body", Default = CONFIG.AimGroups.Body, Callback = function(value) CONFIG.AimGroups.Body = value end}, "V22_AimBody")
    b:Toggle({Name = "Target Arms", Default = CONFIG.AimGroups.Arms, Callback = function(value) CONFIG.AimGroups.Arms = value end}, "V22_AimArms")
    b:Toggle({Name = "Target Legs", Default = CONFIG.AimGroups.Legs, Callback = function(value) CONFIG.AimGroups.Legs = value end}, "V22_AimLegs")
    button(b, "Clear / Switch Target", function() lockedPlayer = nil end)
end

-- VISUAL: существующие ESP overlay, chams, skeleton и loot markers.
do
    local v = section(tabs.Visual, "Left", "Player ESP")
    toggle(v, "ESP Enabled", "ESP")
    toggle(v, "Names", "ShowNames")
    toggle(v, "Distance", "ShowDistance")
    toggle(v, "3D Boxes", "Boxes")
    toggle(v, "Highlight", "Highlight")
    toggle(v, "Chams", "Chams")
    toggle(v, "Skeleton", "Skeleton")
    toggle(v, "Health Bar", "HealthBar")
    toggle(v, "Weapon Info", "WeaponInfo")
    toggle(v, "Legacy 2D Boxes", "LegacyBoxes")
    local r = section(tabs.Visual, "Right", "Loot & Range")
    toggle(r, "Loot ESP", "LootESP")
    toggle(r, "Loot Whole Map", "LootWholeMap")
    toggle(r, "Fullbright", "Fullbright", function(value) applyFullbright(value) end)
    slider(r, "ESP Max Distance", "MaxDistance", 50, 3000, 1000, 0)
    slider(r, "Loot Scan Radius", "LootRadius", 50, 3000, 500, 0)
end

-- PLAYER: local movement controls already implemented in V19.
do
    local p = section(tabs.Player, "Left", "Movement")
    toggle(p, "Fly", "Fly")
    slider(p, "Fly Speed", "FlySpeed", 10, 250, 80, 0)
    toggle(p, "Noclip", "Noclip")
    toggle(p, "Custom WalkSpeed", "WalkSpeedEnabled")
    slider(p, "WalkSpeed", "WalkSpeedValue", 8, 100, 16, 0)
    toggle(p, "Jump Boost", "JumpBoostEnabled")
    slider(p, "Jump Power / Height", "JumpBoostValue", 10, 150, 50, 0)
    local q = section(tabs.Player, "Right", "Party & Roles")
    toggle(q, "Friends Are Safe", "FriendsAsParty")
    toggle(q, "Party Members Are Safe", "PartyMembersSafe")
    toggle(q, "Detect Police By Items", "ItemDetect")
    toggle(q, "Deep Mask Detection", "MaskDeep")
    toggle(q, "Player List", "PlayerList")
end

-- CARS: boost uses the current VehicleSeat and existing acceleration loop.
do
    local c = section(tabs.Cars, "Left", "Vehicle Handling")
    slider(c, "Vehicle Top Speed", "CarSpeed", 0, 300, 0, 0)
    slider(c, "Boost Acceleration", "BoostAccel", 10, 250, 70, 0)
    slider(c, "Boost Max Speed", "BoostMaxSpeed", 20, 350, 140, 0)
    local d = section(tabs.Cars, "Right", "Vehicle Status")
    button(d, "Reset Vehicle Speed", function() CONFIG.CarSpeed = 0 end)
    d:Paragraph({Header = "How it works", Body = "The speed control applies while seated in a VehicleSeat. Vehicle physics and ownership remain controlled by the game."})
end

-- OTHER: role filters and configuration helpers.
do
    local o = section(tabs.Other, "Left", "Role Filters")
    o:Input({Name = "Police Keywords", Placeholder = "police, cop...", AcceptedCharacters = "All",
        Callback = function(value) CONFIG.PoliceWord = value end}, "V22_PoliceWords")
    o:Input({Name = "Mask Keywords", Placeholder = "mask...", AcceptedCharacters = "All",
        Callback = function(value) CONFIG.MaskWord = value end}, "V22_MaskWords")
    o:Input({Name = "Loot Keywords", Placeholder = "loot, collect...", AcceptedCharacters = "All",
        Callback = function(value) CONFIG.LootWords = value end}, "V22_LootWords")
    local z = section(tabs.Other, "Right", "Utilities & Auto Discovery")
    button(z, "Scan Game Objects", function()
        local report = runDiscovery()
        Window:Notify({Title = "V21 Auto Discovery", Description = "Сканирование завершено. Подробности в Output.", Lifetime = 6})
    end)
    z:Paragraph({Header = "Discovery", Body = "Сканер перечисляет инструменты, сиденья машин, ProximityPrompt, модули и RemoteEvents. Он не вызывает неизвестные RemoteEvents."})
    button(z, "Switch Aim Target", function() lockedPlayer = nil end)
    button(z, "Restore Noclip / Collisions", function()
        CONFIG.Noclip = false
        pcall(restoreNoclip)
    end)
    toggle(z, "UI Blur", "UIBlur", function(value) Window:SetAcrylicBlurState(value) end)
end

-- V22: дополнительные элементы управления. Каждый переключатель подключён к обработчику.
do
    local p = section(tabs.Player, "Right", "Extra Player")
    toggle(p, "Spinbot", "Spinbot")
    slider(p, "Spin Speed", "SpinSpeed", 1, 60, 18, 0)
    toggle(p, "Anti-Ragdoll", "NoRagdoll")
    toggle(p, "Auto Equip Tool", "AutoEquip")
    local c = section(tabs.Cars, "Right", "Advanced Vehicle")
    slider(c, "Grip Multiplier", "CarGrip", 0.2, 2, 1, 2, function(value) CONFIG.CarGrip = value; if value == 1 then v22RestoreVehicleGrip() end end)
    toggle(c, "Rainbow Vehicle", "RainbowCar")
    button(c, "Enter / Exit Nearest Vehicle", v22EnterExitVehicle)
    button(c, "Restore Vehicle Grip", v22RestoreVehicleGrip)
    local a = section(tabs.AimBot, "Right", "Weapon Controls")
    toggle(a, "Rapid Fire Mode", "RapidFire", function(value) if value then CONFIG.AutoFire = true; CONFIG.FireDelay = CONFIG.RapidFireDelay else CONFIG.AutoFire = false end end)
    slider(a, "Rapid Fire Delay", "RapidFireDelay", 0.04, 0.5, 0.06, 2, function(value) CONFIG.RapidFireDelay = value; if CONFIG.RapidFire then CONFIG.FireDelay = value end end)
    slider(a, "Hit Chance", "HitChance", 1, 100, 100, 0)
    toggle(a, "Visible Targets Only", "VisibleOnly", function(value) CONFIG.WallCheck = value end)
    toggle(a, "Exclude Friends", "ExcludeFriends")
    toggle(a, "Target Same Team Only", "TargetTeams")
    local v = section(tabs.Visual, "Right", "Additional Visuals")
    v:Paragraph({Header = "Дополнительные визуалы", Body = "Постоянные ESP-метки, имена, дистанция, боксы, Highlight, Chams, Skeleton, Health Bar, Weapon Info и Loot ESP подключены. Трассеры пуль и подтверждения попаданий требуют событий от оружейной системы игры."})
    local o = section(tabs.Other, "Left", "Loot Options")
    button(o, "Scan Game Objects", function()
        local report = runDiscovery()
        Window:Notify({Title = "V22 Scan", Description = "Сканирование завершено. Результат в Output.", Lifetime = 5})
    end)
    o:Paragraph({Header = "Integration status", Body = "Aim assist, ESP, movement, vehicle boost/grip, rainbow vehicle, anti-ragdoll and auto-equip have local implementations. Weapon spread/recoil, server-side firing, hit confirmation, skins, loot collection, deposits and transfers require the corresponding game-owned weapon/economy APIs; this client does not call unknown RemoteEvents or pretend those systems are connected."})
end

Window.onUnloaded(function()
    CONFIG.Aim = false
    CONFIG.AutoFire = false
    CONFIG.Fly = false
    CONFIG.Noclip = false
    CONFIG.WalkSpeedEnabled = false
    CONFIG.JumpBoostEnabled = false
    CONFIG.Fullbright = false
    pcall(restoreNoclip)
    pcall(applyLocalMovement)
    pcall(applyFullbright, false)
    CONFIG.Spinbot = false
    CONFIG.NoRagdoll = false
    CONFIG.RainbowCar = false
    v22Heartbeat:Disconnect()
    v22CharacterAdded:Disconnect()
    v22RestoreVehicleGrip()
    if v21MovementConnection then v21MovementConnection:Disconnect() end
end)

-- Поддерживаем локальные параметры включёнными, даже если другой LocalScript их периодически сбрасывает.
local v21MovementConnection = RunService.Heartbeat:Connect(function()
    pcall(applyLocalMovement)
end)

tabs.AimBot:Select()
MacLib:SetFolder("ESP_Aim_V22")
MacLib:LoadAutoLoadConfig()
print("[ESP_Aim_V22] MacLib menu loaded")

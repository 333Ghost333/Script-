--// MENU - Roblox LuaU
--// Visual UI recreation inspired by the supplied reference.
--// Place this LocalScript in StarterPlayer > StarterPlayerScripts.
--// This is a visual settings menu only; it does not automate targeting.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS = {
    background = Color3.fromRGB(25, 26, 33),
    sidebar = Color3.fromRGB(30, 32, 42),
    panel = Color3.fromRGB(9, 10, 14),
    row = Color3.fromRGB(18, 19, 25),
    line = Color3.fromRGB(43, 44, 55),
    purple = Color3.fromRGB(165, 105, 255),
    text = Color3.fromRGB(230, 230, 240),
    muted = Color3.fromRGB(125, 130, 157),
    teal = Color3.fromRGB(54, 224, 190),
}

local function create(className, properties, parent)
    local object = Instance.new(className)
    for property, value in pairs(properties) do
        object[property] = value
    end
    object.Parent = parent
    return object
end

local function corner(object, radius)
    create("UICorner", {
        CornerRadius = UDim.new(0, radius)
    }, object)
end

local function label(parent, text, size, position, color, font)
    return create("TextLabel", {
        BackgroundTransparency = 1,
        Text = text,
        TextSize = size,
        Position = position,
        Size = UDim2.new(1, 0, 0, 30),
        Font = font or Enum.Font.GothamMedium,
        TextColor3 = color or COLORS.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, parent)
end

local gui = create("ScreenGui", {
    Name = "Menu",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local main = create("Frame", {
    Name = "Main",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.new(0.94, 0, 0.92, 0),
    BackgroundColor3 = COLORS.background,
    BorderSizePixel = 0,
}, gui)
corner(main, 18)

local sizeConstraint = create("UISizeConstraint", {
    MinSize = Vector2.new(720, 520),
    MaxSize = Vector2.new(1450, 950),
}, main)

-- Header
local header = create("Frame", {
    Name = "Header",
    Size = UDim2.new(1, 0, 0, 105),
    BackgroundTransparency = 1,
}, main)

label(header, "▰", 58, UDim2.fromOffset(25, 17), COLORS.purple, Enum.Font.GothamBlack).Size =
    UDim2.fromOffset(90, 75)

label(header, "☻", 25, UDim2.fromOffset(175, 22), COLORS.muted)
label(header, "Aim assistance", 21, UDim2.fromOffset(220, 17), COLORS.text, Enum.Font.GothamBold)
label(header, "Assisting in targeting the enemy", 15, UDim2.fromOffset(220, 48), COLORS.muted)
local language = label(header, "⚑   EN  RU", 16, UDim2.new(1, -130, 0, 28), COLORS.muted)
language.Size = UDim2.fromOffset(115, 35)

-- Sidebar
local sidebar = create("Frame", {
    Name = "Sidebar",
    Position = UDim2.fromOffset(0, 105),
    Size = UDim2.new(0, 130, 1, -105),
    BackgroundColor3 = COLORS.sidebar,
    BorderSizePixel = 0,
}, main)

local content = create("Frame", {
    Name = "Content",
    Position = UDim2.fromOffset(130, 105),
    Size = UDim2.new(1, -130, 1, -105),
    BackgroundColor3 = COLORS.panel,
    BorderSizePixel = 0,
}, main)
corner(content, 16)

local pages = {
    {"☻", "Aimbot"},
    {"◈", "Visuals"},
    {"▦", "Players"},
    {"⊖", "Misc"},
    {"♧", "World"},
    {"▤", "Settings"},
}

local pageButtons = {}
local activePage = "Aimbot"

for index, item in ipairs(pages) do
    local button = create("TextButton", {
        Name = item[2],
        Position = UDim2.fromOffset(8, 24 + (index - 1) * 105),
        Size = UDim2.new(1, -16, 0, 82),
        BackgroundColor3 = COLORS.sidebar,
        Text = item[1] .. "\n" .. item[2],
        TextColor3 = index == 1 and COLORS.text or COLORS.muted,
        TextSize = 16,
        Font = Enum.Font.GothamBold,
        AutoButtonColor = false,
    }, sidebar)
    corner(button, 8)

    local underline = create("Frame", {
        Name = "ActiveLine",
        Position = UDim2.new(0, 0, 1, -4),
        Size = UDim2.new(1, 0, 0, 4),
        BackgroundColor3 = COLORS.purple,
        BorderSizePixel = 0,
        Visible = index == 1,
    }, button)
    corner(underline, 4)

    pageButtons[item[2]] = {button = button, line = underline}
    button.MouseButton1Click:Connect(function()
        activePage = item[2]
        for name, data in pairs(pageButtons) do
            data.line.Visible = name == activePage
            data.button.TextColor3 = name == activePage and COLORS.text or COLORS.muted
        end
    end)
end

-- Two-column content layout
local left = create("Frame", {
    Name = "SettingsPanel",
    Position = UDim2.new(0, 28, 0, 28),
    Size = UDim2.new(0.49, -35, 1, -55),
    BackgroundTransparency = 1,
}, content)

local right = create("Frame", {
    Name = "PreviewPanel",
    Position = UDim2.new(0.51, 0, 0, 28),
    Size = UDim2.new(0.49, -25, 1, -55),
    BackgroundTransparency = 1,
}, content)

label(left, "⚙  Основное", 20, UDim2.fromOffset(18, 0), COLORS.text, Enum.Font.GothamBold)
create("Frame", {
    Position = UDim2.fromOffset(18, 48),
    Size = UDim2.new(1, -30, 0, 1),
    BackgroundColor3 = COLORS.line,
    BorderSizePixel = 0,
}, left)

label(right, "✦  Выбор костей", 20, UDim2.fromOffset(18, 0), COLORS.text, Enum.Font.GothamBold)
create("Frame", {
    Position = UDim2.fromOffset(18, 48),
    Size = UDim2.new(1, -30, 0, 1),
    BackgroundColor3 = COLORS.line,
    BorderSizePixel = 0,
}, right)

local function makeToggle(parent, text, y, defaultValue)
    local row = create("Frame", {
        Position = UDim2.fromOffset(18, y),
        Size = UDim2.new(1, -30, 0, 54),
        BackgroundTransparency = 1,
    }, parent)

    label(row, text, 16, UDim2.fromOffset(0, 7), COLORS.text)
    local switch = create("TextButton", {
        Position = UDim2.new(1, -58, 0, 11),
        Size = UDim2.fromOffset(58, 30),
        BackgroundColor3 = defaultValue and COLORS.purple or Color3.fromRGB(42, 45, 56),
        Text = "",
        AutoButtonColor = false,
    }, row)
    corner(switch, 18)

    local knob = create("Frame", {
        Position = defaultValue and UDim2.new(1, -25, 0, 4) or UDim2.fromOffset(4, 4),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = Color3.fromRGB(238, 238, 245),
    }, switch)
    corner(knob, 20)

    local enabled = defaultValue
    switch.MouseButton1Click:Connect(function()
        enabled = not enabled
        TweenService:Create(switch, TweenInfo.new(0.16), {
            BackgroundColor3 = enabled and COLORS.purple or Color3.fromRGB(42, 45, 56)
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.16), {
            Position = enabled and UDim2.new(1, -25, 0, 4) or UDim2.fromOffset(4, 4)
        }):Play()
    end)

    return function()
        return enabled
    end
end

local function makeSlider(parent, text, y, minimum, maximum, initial, suffix)
    local row = create("Frame", {
        Position = UDim2.fromOffset(18, y),
        Size = UDim2.new(1, -30, 0, 78),
        BackgroundTransparency = 1,
    }, parent)

    label(row, text, 16, UDim2.fromOffset(0, 0), COLORS.text)
    local valueLabel = label(row, tostring(initial) .. (suffix or ""), 15,
        UDim2.new(1, -78, 0, 0), COLORS.muted, Enum.Font.GothamBold)
    valueLabel.TextXAlignment = Enum.TextXAlignment.Right
    valueLabel.Size = UDim2.fromOffset(78, 30)

    local bar = create("TextButton", {
        Position = UDim2.fromOffset(0, 49),
        Size = UDim2.new(1, -5, 0, 6),
        BackgroundColor3 = Color3.fromRGB(39, 41, 51),
        Text = "",
        AutoButtonColor = false,
    }, row)
    corner(bar, 6)

    local percent = (initial - minimum) / (maximum - minimum)
    local fill = create("Frame", {
        Size = UDim2.new(percent, 0, 1, 0),
        BackgroundColor3 = COLORS.purple,
        BorderSizePixel = 0,
    }, bar)
    corner(fill, 6)

    local knob = create("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(percent, 0, 0.5, 0),
        Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Color3.fromRGB(245, 245, 250),
    }, bar)
    corner(knob, 12)

    local value = initial
    local dragging = false

    local function update(mouseX)
        local alpha = math.clamp((mouseX - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
        value = math.floor(minimum + (maximum - minimum) * alpha + 0.5)
        fill.Size = UDim2.new(alpha, 0, 1, 0)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
        valueLabel.Text = tostring(value) .. (suffix or "")
    end

    bar.MouseButton1Down:Connect(function()
        dragging = true
        update(UserInputService:GetMouseLocation().X)
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            update(input.Position.X)
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)

    return function()
        return value
    end
end

makeToggle(left, "Включить", 68, true)
makeToggle(left, "Автоматическая смена цели", 126, true)
makeToggle(left, "Сайлент", 184, false)
makeToggle(left, "Проверка на видимость", 242, false)

local getFov = makeSlider(left, "Радиус зоны (FOV)", 305, 1, 180, 29, "°")
local getDistance = makeSlider(left, "Максимальная дистанция", 390, 10, 500, 211, "M")

local function makeDisplayRow(text, y, swatchColor, defaultValue)
    local row = create("Frame", {
        Position = UDim2.fromOffset(18, y),
        Size = UDim2.new(1, -30, 0, 54),
        BackgroundTransparency = 1,
    }, left)

    label(row, text, 15, UDim2.fromOffset(0, 7), COLORS.text)
    label(row, "⚙", 18, UDim2.new(1, -145, 0, 7), COLORS.muted)

    local swatch = create("Frame", {
        Position = UDim2.new(1, -105, 0, 11),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = swatchColor,
    }, row)
    corner(swatch, 5)

    local switch = create("TextButton", {
        Position = UDim2.new(1, -65, 0, 8),
        Size = UDim2.fromOffset(58, 30),
        BackgroundColor3 = defaultValue and COLORS.purple or Color3.fromRGB(42, 45, 56),
        Text = "",
        AutoButtonColor = false,
    }, row)
    corner(switch, 18)

    local knob = create("Frame", {
        Position = defaultValue and UDim2.new(1, -25, 0, 4) or UDim2.fromOffset(4, 4),
        Size = UDim2.fromOffset(22, 22),
        BackgroundColor3 = Color3.fromRGB(238, 238, 245),
    }, switch)
    corner(knob, 20)

    local enabled = defaultValue
    switch.MouseButton1Click:Connect(function()
        enabled = not enabled
        TweenService:Create(switch, TweenInfo.new(0.16), {
            BackgroundColor3 = enabled and COLORS.purple or Color3.fromRGB(42, 45, 56)
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.16), {
            Position = enabled and UDim2.new(1, -25, 0, 4) or UDim2.fromOffset(4, 4)
        }):Play()
    end)
end

makeDisplayRow("Отображать радиус", 475, COLORS.purple, true)
makeDisplayRow("Отображать кость", 533, COLORS.teal, false)
makeDisplayRow("Отображать линию", 591, COLORS.purple, false)

-- Viewport preview mannequin
local viewport = create("ViewportFrame", {
    Name = "CharacterPreview",
    Position = UDim2.fromOffset(12, 75),
    Size = UDim2.new(1, -24, 0.72, 0),
    BackgroundTransparency = 1,
    Ambient = Color3.fromRGB(155, 150, 170),
    LightColor = Color3.fromRGB(255, 255, 255),
    LightDirection = Vector3.new(-1, -1, -1),
}, right)

local world = Instance.new("WorldModel")
world.Parent = viewport

local camera = Instance.new("Camera")
camera.Parent = viewport
viewport.CurrentCamera = camera

local mannequin = Instance.new("Model")
mannequin.Name = "PreviewDummy"
mannequin.Parent = world

local function addPart(name, size, position, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Position = position
    part.Color = color
    part.Anchored = true
    part.CanCollide = false
    part.Material = Enum.Material.SmoothPlastic
    part.Parent = mannequin
    return part
end

local gray = Color3.fromRGB(125, 130, 125)
local purple = Color3.fromRGB(160, 105, 245)

addPart("Torso", Vector3.new(1.5, 2, 0.7), Vector3.new(0, 2.7, 0), purple)
addPart("Head", Vector3.new(0.85, 0.95, 0.8), Vector3.new(0, 4.25, 0), purple)
addPart("LeftArm", Vector3.new(0.45, 1.8, 0.5), Vector3.new(-1.05, 2.8, 0), gray)
addPart("RightArm", Vector3.new(0.45, 1.8, 0.5), Vector3.new(1.05, 2.8, 0), gray)
addPart("LeftLeg", Vector3.new(0.55, 2, 0.6), Vector3.new(-0.42, 0.7, 0), gray)
addPart("RightLeg", Vector3.new(0.55, 2, 0.6), Vector3.new(0.42, 0.7, 0), gray)

camera.CFrame = CFrame.lookAt(Vector3.new(0, 2.5, 10), Vector3.new(0, 2.5, 0))

-- Bone selection dropdown
local dropdown = create("TextButton", {
    Position = UDim2.new(0, 18, 1, -65),
    Size = UDim2.new(1, -36, 0, 48),
    BackgroundColor3 = Color3.fromRGB(30, 33, 43),
    Text = "Head, Neck, Body                         ▾",
    TextColor3 = COLORS.muted,
    TextSize = 16,
    Font = Enum.Font.GothamMedium,
    AutoButtonColor = false,
}, right)
corner(dropdown, 10)

local options = {"Head, Neck, Body", "Head", "Neck", "Body", "Arms", "Legs"}
local selected = 1
dropdown.MouseButton1Click:Connect(function()
    selected = selected % #options + 1
    dropdown.Text = options[selected] .. "                         ▾"
end)

-- Drag window by header
local dragging = false
local dragStart
local startPosition

header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPosition = main.Position
    end
end)

header.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        -- Movement is handled by the global InputChanged connection below.
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        main.Position = UDim2.new(
            startPosition.X.Scale, startPosition.X.Offset + delta.X,
            startPosition.Y.Scale, startPosition.Y.Offset + delta.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = false
    end
end)

print("Menu loaded.")

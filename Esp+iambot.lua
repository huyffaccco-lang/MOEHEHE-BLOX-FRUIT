local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Workspace  = game:GetService("Workspace")
local CoreGui    = game:GetService("CoreGui")

if not game:IsLoaded() then game.Loaded:Wait() end

local LP     = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local env = (getgenv and getgenv()) or _G
if env.MoeCleanup then pcall(env.MoeCleanup) end
pcall(function() RunService:UnbindFromRenderStep("MoeAim") end)

local MOBILE = UIS.TouchEnabled and not UIS.KeyboardEnabled
local ROW_H  = MOBILE and 40 or 32
local ACCENT = Color3.fromRGB(255, 120, 190)
local BG     = Color3.fromRGB(28, 24, 36)
local ROW    = Color3.fromRGB(44, 38, 56)
local OFF    = Color3.fromRGB(80, 74, 96)
local WHITE  = Color3.new(1, 1, 1)
local MENU_W, MENU_H = (MOBILE and 280 or 260), (MOBILE and 290 or 330)
local FIRE_DELAY = 0.1
local AIM_DOT    = 0.996
local LOCK_SNAP_THRESHOLD = 0.85

local S = {
    ESP       = false,
    ESPTeam   = true,
    Aimbot    = false,
    AutoFire  = true,
    TeamCheck = true,
    WallCheck = true,
    FOV       = 150,
    Strength  = 1,
}

local conns = {}
local function track(c) conns[#conns + 1] = c; return c end

local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do inst[k] = v end
    inst.Parent = parent
    return inst
end

local function corner(inst, r) return make("UICorner", { CornerRadius = r }, inst) end
local function isPointer(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end
local function isMove(i)
    return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType.Touch
end

local function guiRoots()
    local list = {}
    local ok, hui = pcall(function() return gethui and gethui() end)
    if ok and hui then list[#list + 1] = hui end
    list[#list + 1] = CoreGui
    list[#list + 1] = LP:WaitForChild("PlayerGui")
    return list
end

for _, r in ipairs(guiRoots()) do
    local old = r:FindFirstChild("MoeHeHe")
    if old then pcall(function() old:Destroy() end) end
end

local Gui = make("ScreenGui", {
    Name = "MoeHeHe", ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, nil)
pcall(function() if syn and syn.protect_gui then syn.protect_gui(Gui) end end)
for _, r in ipairs(guiRoots()) do
    pcall(function() Gui.Parent = r end)
    if Gui.Parent == r then break end
end

local function makeDraggable(handle, target, onClick)
    local dragging, moved, d0, p0 = false, false, nil, nil
    track(handle.InputBegan:Connect(function(input)
        if isPointer(input) then
            dragging, moved = true, false
            d0, p0 = input.Position, target.Position
            local c; c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    c:Disconnect()
                    dragging = false
                    if not moved and onClick then onClick() end
                end
            end)
        end
    end))
    track(UIS.InputChanged:Connect(function(input)
        if dragging and isMove(input) then
            local d = input.Position - d0
            if d.Magnitude > 6 then moved = true end
            if moved then
                target.Position = UDim2.new(p0.X.Scale, p0.X.Offset + d.X, p0.Y.Scale, p0.Y.Offset + d.Y)
            end
        end
    end))
end

-- Trả về true nếu plr là địch (hoặc bỏ qua check team khi TeamCheck = false)
local function isEnemy(plr)
    if not plr or plr == LP then return false end
    if not S.TeamCheck then return true end
    -- Nếu cả hai đều có Team và cùng Team -> đồng đội -> loại bỏ
    if LP.Team ~= nil and plr.Team ~= nil then
        return plr.Team ~= LP.Team
    end
    -- Nếu dùng TeamColor thay vì Team instance
    if LP.TeamColor and plr.TeamColor and LP.TeamColor ~= plr.TeamColor then
        return true
    end
    -- Nếu không có Team gán rõ ràng, coi là địch để không bỏ sót target
    return plr.Team == nil or plr.Team ~= LP.Team
end

local function getHeadPart(char)
    if not char then return nil end
    local head = char:FindFirstChild("Head")
    if head and head:IsA("BasePart") then
        return head
    end
    return nil
end

local espFolder = make("Folder", { Name = "ESP" }, Gui)
local esp = {}

local function removeESP(plr)
    local e = esp[plr]
    if e then
        pcall(function() e.hl:Destroy() end)
        pcall(function() e.bb:Destroy() end)
        esp[plr] = nil
    end
end

local function createESP(plr)
    local hl = make("Highlight", {
        FillTransparency = 0.6, OutlineTransparency = 0,
        DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
    }, espFolder)
    local bb = make("BillboardGui", {
        Size = UDim2.fromOffset(160, 36), StudsOffset = Vector3.new(0, 3, 0), AlwaysOnTop = true,
    }, espFolder)
    local label = make("TextLabel", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamBold,
        TextSize = MOBILE and 12 or 13, TextColor3 = WHITE, TextStrokeTransparency = 0.3,
    }, bb)
    esp[plr] = { hl = hl, bb = bb, label = label }
    return esp[plr]
end

local function teamColor(plr)
    if S.ESPTeam and plr.Team then
        return plr.TeamColor.Color
    end
    return Color3.fromRGB(255, 70, 110)
end

local function updateESP()
    if not S.ESP then return end
    local myChar = LP.Character
    local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar.PrimaryPart)

    -- Dọn dẹp những player không còn là địch
    for plr in pairs(esp) do
        if not isEnemy(plr) then
            removeESP(plr)
        end
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemy(plr) then
            local char = plr.Character
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            local head = getHeadPart(char) or (char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart))
            if char and head and (hum == nil or hum.Health > 0) then
                local e = esp[plr] or createESP(plr)
                local color = teamColor(plr)
                e.hl.Adornee = char
                e.hl.FillColor, e.hl.OutlineColor = color, color
                e.bb.Adornee = head
                e.label.TextColor3 = color
                local dist = myRoot and math.floor((myRoot.Position - head.Position).Magnitude) or 0
                local hp = hum and tostring(math.floor(hum.Health)) or "?"
                e.label.Text = ("%s\n[%d studs | %s HP]"):format(plr.DisplayName, dist, hp)
            else
                removeESP(plr)
            end
        end
    end
end

local function setESP(on)
    S.ESP = on
    if not on then
        for plr in pairs(esp) do removeESP(plr) end
    end
end

track(Players.PlayerRemoving:Connect(removeESP))
track(RunService.RenderStepped:Connect(updateESP))

local fov = make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Visible = false, ZIndex = 0,
}, Gui)
corner(fov, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 1.5, Transparency = 0.3 }, fov)

local function isVisible(part, char)
    if not Camera then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { LP.Character, char }
    local origin = Camera.CFrame.Position
    local dir = part.Position - origin
    local hit = Workspace:Raycast(origin, dir, params)
    return hit == nil or hit:IsDescendantOf(char)
end

-- Chỉ chọn địch và ưu tiên tuyệt đối phần Head
local function getTarget(center)
    if not Camera then return nil end
    local bestPart, bestDist = nil, S.FOV
    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemy(plr) then
            local char = plr.Character
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            local head = getHeadPart(char)
            if head and (hum == nil or hum.Health > 0) then
                local pos, onScreen = Camera:WorldToViewportPoint(head.Position)
                if onScreen and pos.Z > 0 then
                    local d = (Vector2.new(pos.X, pos.Y) - center).Magnitude
                    if d <= bestDist and (not S.WallCheck or isVisible(head, char)) then
                        bestPart, bestDist = head, d
                    end
                end
            end
        end
    end
    return bestPart
end

local lastShot = 0
local function fire()
    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
    elseif mouse1click then
        pcall(mouse1click)
    end
end

RunService:BindToRenderStep("MoeAim", Enum.RenderPriority.Camera.Value + 1, function()
    Camera = Workspace.CurrentCamera
    if not Camera then return end
    fov.Visible = S.Aimbot
    if not S.Aimbot then return end

    local center = MOBILE and (Camera.ViewportSize / 2) or UIS:GetMouseLocation()
    fov.Position = UDim2.fromOffset(center.X, center.Y)
    fov.Size = UDim2.fromOffset(S.FOV * 2, S.FOV * 2)

    local headPart = getTarget(center)
    if not headPart then return end

    local origin = Camera.CFrame.Position
    local targetPos = headPart.Position
    local lockedCFrame = CFrame.lookAt(origin, targetPos)

    -- Ghim chặt vào đầu: khi Strength >= LOCK_SNAP_THRESHOLD thì khóa cứng vào đầu
    if S.Strength >= LOCK_SNAP_THRESHOLD then
        Camera.CFrame = lockedCFrame
    else
        Camera.CFrame = Camera.CFrame:Lerp(lockedCFrame, S.Strength)
    end

    if S.AutoFire and UIS:GetFocusedTextBox() == nil then
        local dir = (targetPos - Camera.CFrame.Position).Unit
        local now = os.clock()
        if Camera.CFrame.LookVector:Dot(dir) >= AIM_DOT and now - lastShot >= FIRE_DELAY then
            lastShot = now
            fire()
        end
    end
end)

local Main = make("Frame", {
    Size = UDim2.fromOffset(MENU_W, MENU_H), Position = UDim2.fromOffset(40, 212),
    BackgroundColor3 = BG, BorderSizePixel = 0, Active = true, Visible = false,
}, Gui)
corner(Main, UDim.new(0, 12))
make("UIStroke", { Color = ACCENT, Thickness = 1.5 }, Main)

local Title = make("TextLabel", {
    Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, Text = "  MoeHeHe",
    TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.GothamBold,
    TextSize = 15, TextColor3 = ACCENT,
}, Main)

local function headBtn(text, x, color)
    local b = make("TextButton", {
        Size = UDim2.fromOffset(32, 26), Position = UDim2.new(1, x, 0, 5),
        BackgroundColor3 = color, Text = text, Font = Enum.Font.GothamBold,
        TextSize = 14, TextColor3 = WHITE, AutoButtonColor = true,
    }, Main)
    corner(b, UDim.new(0, 6))
    return b
end
local MinBtn   = headBtn("-", -72, ROW)
local CloseBtn = headBtn("X", -36, Color3.fromRGB(150, 50, 80))

local Content = make("ScrollingFrame", {
    Position = UDim2.fromOffset(8, 42), Size = UDim2.new(1, -16, 1, -50),
    BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
    CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, Main)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, Content)

local order = 0
local function nextOrder() order = order + 1; return order end

local function addSection(text)
    make("TextLabel", {
        Size = UDim2.new(1, -6, 0, 18), BackgroundTransparency = 1, Text = text,
        TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.GothamBold,
        TextSize = 12, TextColor3 = ACCENT, LayoutOrder = nextOrder(),
    }, Content)
end

local function addToggle(text, default, callback)
    local btn = make("TextButton", {
        Size = UDim2.new(1, -6, 0, ROW_H), BackgroundColor3 = ROW, AutoButtonColor = false,
        Text = "", LayoutOrder = nextOrder(),
    }, Content)
    corner(btn, UDim.new(0, 8))
    make("TextLabel", {
        Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(10, 0),
        BackgroundTransparency = 1, Text = text, TextXAlignment = Enum.TextXAlignment.Left,
        Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = WHITE,
    }, btn)
    local pill = make("Frame", {
        Size = UDim2.fromOffset(36, 18), Position = UDim2.new(1, -46, 0.5, -9), BackgroundColor3 = OFF,
    }, btn)
    corner(pill, UDim.new(1, 0))
    local knob = make("Frame", {
        Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(2, 2), BackgroundColor3 = WHITE,
    }, pill)
    corner(knob, UDim.new(1, 0))
    local state = default
    local function render()
        pill.BackgroundColor3 = state and ACCENT or OFF
        knob.Position = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
    end
    render()
    btn.Activated:Connect(function()
        state = not state
        render()
        callback(state)
    end)
end

local function addSlider(text, min, max, default, fmt, callback)
    local holder = make("Frame", {
        Size = UDim2.new(1, -6, 0, ROW_H + 12), BackgroundColor3 = ROW, LayoutOrder = nextOrder(),
    }, Content)
    corner(holder, UDim.new(0, 8))
    local label = make("TextLabel", {
        Size = UDim2.new(1, -20, 0, 20), Position = UDim2.fromOffset(10, 3),
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = WHITE,
    }, holder)
    local bar = make("Frame", {
        Size = UDim2.new(1, -20, 0, 8), Position = UDim2.new(0, 10, 1, -16), BackgroundColor3 = OFF,
    }, holder)
    corner(bar, UDim.new(1, 0))
    local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = ACCENT }, bar)
    corner(fill, UDim.new(1, 0))
    local function setValue(v)
        v = math.clamp(v, min, max)
        fill.Size = UDim2.fromScale((v - min) / (max - min), 1)
        label.Text = text .. ": " .. fmt(v)
        callback(v)
    end
    setValue(default)
    local sliding = false
    local function fromInput(input)
        local rel = (input.Position.X - bar.AbsolutePosition.X) / bar.AbsoluteSize.X
        setValue(min + math.clamp(rel, 0, 1) * (max - min))
    end
    holder.InputBegan:Connect(function(input)
        if isPointer(input) then sliding = true; fromInput(input) end
    end)
    track(UIS.InputEnded:Connect(function(input)
        if isPointer(input) then sliding = false end
    end))
    track(UIS.InputChanged:Connect(function(input)
        if sliding and isMove(input) then fromInput(input) end
    end))
end

addSection("ESP Địch")
addToggle("Bật ESP Địch", false, setESP)
addToggle("Màu theo team địch", true, function(v) S.ESPTeam = v end)

addSection("Aimbot (ghim đầu địch)")
addToggle("Bật Aimbot", false, function(v) S.Aimbot = v end)
addToggle("Tự bắn", true, function(v) S.AutoFire = v end)
addToggle("Team Check (bỏ đồng đội)", true, function(v) S.TeamCheck = v end)
addToggle("Wall Check", true, function(v) S.WallCheck = v end)
addSlider("FOV", 30, 500, S.FOV, function(v) return ("%d px"):format(v) end,
    function(v) S.FOV = math.floor(v) end)
addSlider("Lực aim (1.00 = khóa chặt)", 0.05, 1, S.Strength, function(v) return ("%.2f"):format(v) end,
    function(v) S.Strength = v end)

local Launcher = make("Frame", {
    Size = UDim2.fromOffset(96, 86), Position = UDim2.fromOffset(40, 120), BackgroundTransparency = 1,
}, Gui)
local LaunchBtn = make("TextButton", {
    Size = UDim2.fromOffset(64, 64), Position = UDim2.fromOffset(16, 0),
    BackgroundColor3 = ACCENT, Text = "MoeHeHe", Font = Enum.Font.GothamBold,
    TextSize = 11, TextColor3 = WHITE, AutoButtonColor = false,
}, Launcher)
corner(LaunchBtn, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 2, Transparency = 0.4 }, LaunchBtn)
make("TextLabel", {
    Size = UDim2.new(1, 0, 0, 16), Position = UDim2.fromOffset(0, 68), BackgroundTransparency = 1,
    Text = "@moe.he.he32", Font = Enum.Font.Gotham, TextSize = 11,
    TextColor3 = ACCENT, TextStrokeTransparency = 0.5,
}, Launcher)

local function toggleMenu()
    if Main.Visible then Main.Visible = false; return end
    local vp = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(800, 600)
    local p = Launcher.Position
    local x = math.clamp(p.X.Offset, 0, math.max(0, vp.X - MENU_W))
    local y = p.Y.Offset + 92
    if y + MENU_H > vp.Y then y = math.max(0, p.Y.Offset - MENU_H - 6) end
    Main.Position = UDim2.fromOffset(x, y)
    Main.Visible = true
end

MinBtn.Activated:Connect(function() Main.Visible = false end)
makeDraggable(Title, Main)
makeDraggable(LaunchBtn, Launcher, toggleMenu)

local function destroyAll()
    setESP(false)
    pcall(function() RunService:UnbindFromRenderStep("MoeAim") end)
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    Gui:Destroy()
end
CloseBtn.Activated:Connect(destroyAll)
env.MoeCleanup = destroyAll

print("[MoeHeHe] loaded, parent = " .. tostring(Gui.Parent))

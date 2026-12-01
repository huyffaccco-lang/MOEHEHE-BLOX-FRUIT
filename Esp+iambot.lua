local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local VIM        = game:GetService("VirtualInputManager")
local Workspace  = game:GetService("Workspace")
local CoreGui    = game:GetService("CoreGui")

if not game:IsLoaded() then game.Loaded:Wait() end

local LP = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.RR_Cleanup then pcall(env.RR_Cleanup) end

local MOBILE = UIS.TouchEnabled and not UIS.KeyboardEnabled
local ROW_H  = MOBILE and 38 or 32
local ACCENT = Color3.fromRGB(255, 120, 190)
local BG     = Color3.fromRGB(26, 22, 34)
local ROW    = Color3.fromRGB(42, 36, 54)
local OFF    = Color3.fromRGB(78, 72, 94)
local WHITE  = Color3.new(1, 1, 1)

local Config = {
    AutoHit       = false, -- Đánh trúng khi cầu vào tầm (không ép di chuyển)
    FastLowSpam   = true,  -- Đánh cầu nhanh và thấp liên tục khi vào tầm
    FaceShuttle   = true,  -- Xoay hướng nhân vật về phía cầu khi đánh
    HitRadius     = 18,    -- Tầm bắt cầu quanh nhân vật / vợt (studs)
    LowMaxOffset  = 8.5,   -- Ngưỡng chiều cao tương đối để ưu tiên đánh cầu thấp (studs)
    NormalDelay   = 0.14,  -- Giãn cách đánh thường (giây)
    FastLowDelay  = 0.055, -- Giãn cách đánh nhanh & thấp liên tục (giây)
}

local conns = {}
local function track(c) conns[#conns + 1] = c; return c end

local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do inst[k] = v end
    inst.Parent = parent
    return inst
end

local function corner(inst, r)
    return make("UICorner", { CornerRadius = r }, inst)
end

local function isPointer(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function isMove(i)
    return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch
end

local function makeDraggable(handle, target, onTap)
    handle.Active = true
    target.Active = true
    local dragging = false
    local moved = false
    local startInput = Vector2.zero
    local startPos = target.Position

    track(handle.InputBegan:Connect(function(input)
        if isPointer(input) then
            dragging = true
            moved = false
            startInput = Vector2.new(input.Position.X, input.Position.Y)
            startPos = target.Position

            local endedConn
            endedConn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    if endedConn then endedConn:Disconnect() end
                    local wasMoved = moved
                    dragging = false
                    moved = false
                    if not wasMoved and onTap then
                        onTap()
                    end
                end
            end)
        end
    end))

    track(UIS.InputChanged:Connect(function(input)
        if dragging and isMove(input) then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - startInput
            if delta.Magnitude > 6 then
                moved = true
            end
            if moved then
                target.Position = UDim2.new(
                    startPos.X.Scale,
                    startPos.X.Offset + delta.X,
                    startPos.Y.Scale,
                    startPos.Y.Offset + delta.Y
                )
            end
        end
    end))
end

local function getCharacterParts()
    local char = LP.Character
    if not char or not char.Parent then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
    if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
        return nil, nil, nil
    end
    return char, hum, root
end

local SHUTTLE_KEYWORDS = {
    "shuttle", "birdie", "ball", "puck", "disc", "cầu", "cau"
}

local function looksLikeShuttle(inst)
    if not inst or not inst.Parent then return false end
    local n = string.lower(inst.Name)
    for _, kw in ipairs(SHUTTLE_KEYWORDS) do
        if string.find(n, kw, 1, true) then
            return true
        end
    end
    if inst:GetAttribute("IsShuttle") or inst:GetAttribute("Ball") or inst:GetAttribute("Shuttlecock") then
        return true
    end
    return false
end

local function findNearestShuttle(myRoot, maxDist)
    local bestPart = nil
    local bestDist = maxDist

    local function checkInst(inst)
        if not looksLikeShuttle(inst) then return end
        local part = nil
        if inst:IsA("BasePart") then
            part = inst
        elseif inst:IsA("Model") then
            part = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
        end
        if part and part:IsA("BasePart") then
            local d = (part.Position - myRoot.Position).Magnitude
            if d <= bestDist then
                bestDist = d
                bestPart = part
            end
        end
    end

    for _, obj in ipairs(Workspace:GetChildren()) do
        checkInst(obj)
        for _, desc in ipairs(obj:GetDescendants()) do
            if desc:IsA("BasePart") or desc:IsA("Model") then
                checkInst(desc)
            end
        end
    end

    return bestPart, bestDist
end

local function faceTowardFlat(root, targetPos)
    local flatTarget = Vector3.new(targetPos.X, root.Position.Y, targetPos.Z)
    if (flatTarget - root.Position).Magnitude > 0.05 then
        pcall(function()
            root.CFrame = CFrame.lookAt(root.Position, flatTarget)
        end)
    end
end

local lastSwing = 0
local function doSwing(lowShot)
    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
    end

    pcall(function()
        if VIM then
            VIM:SendMouseButtonEvent(0, 0, 0, true, game, 0)
            local hold = lowShot and 0.02 or 0.05
            task.delay(hold, function()
                pcall(function()
                    VIM:SendMouseButtonEvent(0, 0, 0, false, game, 0)
                end)
            end)
        elseif mouse1click then
            mouse1click()
        end
    end)
end

track(RunService.Heartbeat:Connect(function()
    if not Config.AutoHit then return end

    local char, hum, root = getCharacterParts()
    if not char or not hum or not root then return end

    local shuttle, dist = findNearestShuttle(root, Config.HitRadius)
    if not shuttle then return end

    local heightDiff = shuttle.Position.Y - root.Position.Y
    local isLowBall = heightDiff <= Config.LowMaxOffset

    if dist > Config.HitRadius then return end

    if Config.FaceShuttle then
        faceTowardFlat(root, shuttle.Position)
    end

    local delaySec = Config.FastLowSpam and Config.FastLowDelay or Config.NormalDelay
    if Config.FastLowSpam and not isLowBall then
        if shuttle.AssemblyLinearVelocity.Y > 4 then
            return
        end
    end

    local now = os.clock()
    if now - lastSwing >= delaySec then
        lastSwing = now
        doSwing(Config.FastLowSpam and isLowBall)
    end
end))

local guiParent = CoreGui
local pgui = LP:FindFirstChildOfClass("PlayerGui")
if pgui then
    guiParent = pgui
end

local oldGui = guiParent:FindFirstChild("RR_AutoGui")
if oldGui then pcall(function() oldGui:Destroy() end) end

local Gui = make("ScreenGui", {
    Name = "RR_AutoGui",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 999999,
}, guiParent)

local MENU_W = MOBILE and 260 or 245
local MENU_H = MOBILE and 220 or 205

local Main = make("Frame", {
    Size = UDim2.fromOffset(MENU_W, MENU_H),
    Position = UDim2.fromOffset(30, 195),
    BackgroundColor3 = BG,
    BorderSizePixel = 0,
    Active = true,
    Visible = false,
}, Gui)
corner(Main, UDim.new(0, 10))
make("UIStroke", { Color = ACCENT, Thickness = 1.5 }, Main)

local Title = make("TextLabel", {
    Size = UDim2.new(1, -68, 0, 34),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = "Racket Rivals Hit",
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = ACCENT,
}, Main)

local MinBtn = make("TextButton", {
    Size = UDim2.fromOffset(26, 24),
    Position = UDim2.new(1, -62, 0, 5),
    BackgroundColor3 = ROW,
    Text = "-",
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = WHITE,
}, Main)
corner(MinBtn, UDim.new(0, 6))

local CloseBtn = make("TextButton", {
    Size = UDim2.fromOffset(26, 24),
    Position = UDim2.new(1, -32, 0, 5),
    BackgroundColor3 = Color3.fromRGB(150, 50, 80),
    Text = "X",
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    TextColor3 = WHITE,
}, Main)
corner(CloseBtn, UDim.new(0, 6))

local List = make("ScrollingFrame", {
    Position = UDim2.fromOffset(8, 38),
    Size = UDim2.new(1, -16, 1, -46),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    CanvasSize = UDim2.new(),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, Main)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, List)

local order = 0
local function addToggle(labelText, initial, onChanged)
    order = order + 1
    local btn = make("TextButton", {
        Size = UDim2.new(1, -4, 0, ROW_H),
        BackgroundColor3 = ROW,
        AutoButtonColor = false,
        Text = "",
        LayoutOrder = order,
    }, List)
    corner(btn, UDim.new(0, 8))

    make("TextLabel", {
        Size = UDim2.new(1, -56, 1, 0),
        Position = UDim2.fromOffset(10, 0),
        BackgroundTransparency = 1,
        Text = labelText,
        TextXAlignment = Enum.TextXAlignment.Left,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = WHITE,
    }, btn)

    local pill = make("Frame", {
        Size = UDim2.fromOffset(36, 18),
        Position = UDim2.new(1, -44, 0.5, -9),
        BackgroundColor3 = initial and ACCENT or OFF,
    }, btn)
    corner(pill, UDim.new(1, 0))

    local knob = make("Frame", {
        Size = UDim2.fromOffset(14, 14),
        Position = initial and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2),
        BackgroundColor3 = WHITE,
    }, pill)
    corner(knob, UDim.new(1, 0))

    local state = initial
    btn.Activated:Connect(function()
        state = not state
        pill.BackgroundColor3 = state and ACCENT or OFF
        knob.Position = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
        onChanged(state)
    end)
end

addToggle("Auto đánh trúng cầu", false, function(v) Config.AutoHit = v end)
addToggle("Đánh nhanh & thấp liên tục", true, function(v) Config.FastLowSpam = v end)
addToggle("Tự xoay mặt theo cầu", true, function(v) Config.FaceShuttle = v end)

-- Logo vòng tròn nhỏ di chuyển được, chạm để bật/tắt menu
local LogoBtn = make("TextButton", {
    Size = UDim2.fromOffset(60, 60),
    Position = UDim2.fromOffset(30, 125),
    BackgroundColor3 = ACCENT,
    Text = "RR",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = WHITE,
    AutoButtonColor = false,
    ZIndex = 10,
}, Gui)
corner(LogoBtn, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 2, Transparency = 0.25 }, LogoBtn)

local function toggleMenu()
    if Main.Visible then
        Main.Visible = false
        return
    end
    local cam = Workspace.CurrentCamera
    local vp = (cam and cam.ViewportSize) or Vector2.new(800, 600)
    local p = LogoBtn.Position
    local x = math.clamp(p.X.Offset, 8, math.max(8, vp.X - MENU_W - 8))
    local y = p.Y.Offset + 68
    if y + MENU_H > vp.Y - 8 then
        y = math.max(8, p.Y.Offset - MENU_H - 8)
    end
    Main.Position = UDim2.fromOffset(x, y)
    Main.Visible = true
end

makeDraggable(LogoBtn, LogoBtn, toggleMenu)
makeDraggable(Title, Main)

MinBtn.Activated:Connect(function()
    Main.Visible = false
end)

local function cleanup()
    Config.AutoHit = false
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() Gui:Destroy() end)
end

CloseBtn.Activated:Connect(cleanup)
env.RR_Cleanup = cleanup

print("[RacketRivals_Auto] v3 loaded")

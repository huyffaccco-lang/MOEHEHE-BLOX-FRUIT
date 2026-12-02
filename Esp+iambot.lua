local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local VIM        = game:GetService("VirtualInputManager")
local Workspace  = game:GetService("Workspace")
local Lighting   = game:GetService("Lighting")
local CoreGui    = game:GetService("CoreGui")

if not game:IsLoaded() then game.Loaded:Wait() end
local LP = Players.LocalPlayer
local pgui = LP:WaitForChild("PlayerGui", 10)

local env = (getgenv and getgenv()) or _G
if env.RR_Cleanup then pcall(env.RR_Cleanup) end

local ACCENT = Color3.fromRGB(255, 120, 190)
local BG     = Color3.fromRGB(26, 22, 34)
local ROW    = Color3.fromRGB(42, 36, 54)
local OFF    = Color3.fromRGB(78, 72, 94)
local WHITE  = Color3.new(1, 1, 1)

local Config = {
    HomeTeleHit    = false,
    LightMode      = false,
    HomeRadius     = 36,
    HitTriggerDist = 13.5,
    StandOffset    = 2.4,
    TeleCooldown   = 0.07,
    SwingCooldown  = 0.08,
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

local function isTouchOrMouse(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end

local function isPointerMove(i)
    return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType.Touch
end

local function clampPos(x, y, w, h)
    local cam = Workspace.CurrentCamera
    local vp = (cam and cam.ViewportSize) or Vector2.new(800, 600)
    local maxX = math.max(4, vp.X - w - 4)
    local maxY = math.max(4, vp.Y - h - 4)
    return math.clamp(x, 4, maxX), math.clamp(y, 4, maxY)
end

-- Giảm lag nhẹ 1 lần (không quét map liên tục)
local oldShadows = nil
local oldQuality = nil
local lightApplied = false

local function applyLightMode(enable)
    if enable then
        if lightApplied then return end
        lightApplied = true
        pcall(function()
            oldShadows = Lighting.GlobalShadows
            Lighting.GlobalShadows = false
        end)
        pcall(function()
            if settings then
                local rs = settings():FindFirstChildOfClass("RenderSettings")
                if rs then
                    oldQuality = rs.QualityLevel
                    rs.QualityLevel = Enum.QualityLevel.QualityLevel01
                end
            end
        end)
    else
        if not lightApplied then return end
        lightApplied = false
        pcall(function()
            if oldShadows ~= nil then
                Lighting.GlobalShadows = oldShadows
            end
        end)
        pcall(function()
            if settings and oldQuality then
                local rs = settings():FindFirstChildOfClass("RenderSettings")
                if rs then
                    rs.QualityLevel = oldQuality
                end
            end
        end)
    end
end

local function getCharParts()
    local char = LP.Character
    if not char or not char.Parent then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
    if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
        return nil, nil, nil
    end
    return char, hum, root
end

local KEYWORDS = { "shuttle", "birdie", "ball", "puck", "disc", "cầu", "cau" }

local function isShuttleInst(inst)
    if not inst or not inst.Parent then return false end
    local n = string.lower(inst.Name)
    for _, kw in ipairs(KEYWORDS) do
        if string.find(n, kw, 1, true) then
            return true
        end
    end
    if inst:GetAttribute("IsShuttle") or inst:GetAttribute("Ball") then
        return true
    end
    return false
end

local cachedShuttles = {}
local lastScan = 0

local function refreshShuttleCache()
    table.clear(cachedShuttles)
    for _, obj in ipairs(Workspace:GetChildren()) do
        if isShuttleInst(obj) then
            if obj:IsA("BasePart") then
                cachedShuttles[#cachedShuttles + 1] = obj
            elseif obj:IsA("Model") then
                local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
                if p then cachedShuttles[#cachedShuttles + 1] = p end
            end
        end
        for _, desc in ipairs(obj:GetDescendants()) do
            if (desc:IsA("BasePart") or desc:IsA("Model")) and isShuttleInst(desc) then
                if desc:IsA("BasePart") then
                    cachedShuttles[#cachedShuttles + 1] = desc
                else
                    local p = desc.PrimaryPart or desc:FindFirstChildWhichIsA("BasePart", true)
                    if p then cachedShuttles[#cachedShuttles + 1] = p end
                end
            end
        end
    end
end

local homeAnchor = nil
local netDir     = nil

local function ensureHomeReference(root)
    if not homeAnchor then
        homeAnchor = root.Position
        local lv = root.CFrame.LookVector
        local flat = Vector3.new(lv.X, 0, lv.Z)
        netDir = flat.Magnitude > 0.05 and flat.Unit or Vector3.new(0, 0, -1)
    end
end

local function isInHomeSide(pos)
    if not homeAnchor then return true end
    local flat = Vector3.new(pos.X - homeAnchor.X, 0, pos.Z - homeAnchor.Z)
    if flat.Magnitude > Config.HomeRadius then
        return false
    end
    if netDir and flat:Dot(netDir) > (Config.HomeRadius * 0.55) then
        return false
    end
    return true
end

local function clampHomeStandPos(pos, yPos)
    if not homeAnchor then
        return Vector3.new(pos.X, yPos, pos.Z)
    end
    local flat = Vector3.new(pos.X - homeAnchor.X, 0, pos.Z - homeAnchor.Z)
    if flat.Magnitude > Config.HomeRadius then
        flat = flat.Unit * Config.HomeRadius
    end
    if netDir then
        local maxNet = Config.HomeRadius * 0.5
        local proj = flat:Dot(netDir)
        if proj > maxNet then
            flat = flat - netDir * (proj - maxNet)
        end
    end
    return Vector3.new(homeAnchor.X + flat.X, yPos, homeAnchor.Z + flat.Z)
end

local function getTargetShuttle(root)
    local now = os.clock()
    if now - lastScan >= 0.15 or #cachedShuttles == 0 then
        lastScan = now
        refreshShuttleCache()
    end

    local best = nil
    local bestScore = math.huge
    local ref = homeAnchor or root.Position

    for i = #cachedShuttles, 1, -1 do
        local p = cachedShuttles[i]
        if p and p.Parent then
            if isInHomeSide(p.Position) then
                local dMe = (p.Position - root.Position).Magnitude
                local dHome = (p.Position - ref).Magnitude
                local score = dMe * 0.7 + dHome * 0.3
                if score < bestScore then
                    bestScore = score
                    best = p
                end
            end
        else
            table.remove(cachedShuttles, i)
        end
    end
    return best
end

local lastSwing = 0
local lastTele  = 0

local function swingRacket()
    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
    end
    pcall(function()
        if VIM then
            VIM:SendMouseButtonEvent(0, 0, 0, true, game, 0)
            task.delay(0.025, function()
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
    if not Config.HomeTeleHit then
        homeAnchor = nil
        netDir = nil
        return
    end

    local char, hum, root = getCharParts()
    if not char or not hum or not root then return end

    ensureHomeReference(root)

    local shuttle = getTargetShuttle(root)
    if not shuttle then return end

    local now = os.clock()
    local aimDir = netDir or Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
    if aimDir.Magnitude < 0.05 then
        aimDir = Vector3.new(0, 0, -1)
    else
        aimDir = aimDir.Unit
    end

    if now - lastTele >= Config.TeleCooldown then
        lastTele = now
        local standRaw = shuttle.Position - aimDir * Config.StandOffset
        local standPos = clampHomeStandPos(standRaw, root.Position.Y)
        local facePoint = standPos + aimDir * 10
        pcall(function()
            char:PivotTo(CFrame.lookAt(standPos, Vector3.new(facePoint.X, standPos.Y, facePoint.Z)))
        end)
    end

    local distToBall = (shuttle.Position - root.Position).Magnitude
    if distToBall <= Config.HitTriggerDist and (now - lastSwing >= Config.SwingCooldown) then
        lastSwing = now
        swingRacket()
    end
end))

local function resolveGuiParent()
    local ok, target = pcall(function()
        local testGui = Instance.new("ScreenGui")
        testGui.Name = "RR_ProbeGui"
        testGui.Parent = CoreGui
        testGui:Destroy()
        return CoreGui
    end)
    if ok and target then return target end
    return pgui
end

local guiParent = resolveGuiParent()
for _, name in ipairs({ "RR_V8_Gui", "RR_QuickGui", "RR_FullGui", "RR_FixedGui" }) do
    local old = guiParent:FindFirstChild(name)
    if old then pcall(function() old:Destroy() end) end
    if pgui then
        local oldP = pgui:FindFirstChild(name)
        if oldP then pcall(function() oldP:Destroy() end) end
    end
end

local Gui = make("ScreenGui", {
    Name = "RR_FixedGui",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 2147483647,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, guiParent)

local MENU_W = 265
local MENU_H = 195

local Main = make("Frame", {
    Size = UDim2.fromOffset(MENU_W, MENU_H),
    Position = UDim2.fromOffset(105, 120),
    BackgroundColor3 = BG,
    BorderSizePixel = 0,
    Active = true,
    Visible = false,
    ZIndex = 10,
}, Gui)
corner(Main, UDim.new(0, 10))
make("UIStroke", { Color = ACCENT, Thickness = 1.5 }, Main)

local Title = make("TextLabel", {
    Size = UDim2.new(1, -68, 0, 34),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = "Racket Rivals V8",
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = ACCENT,
    ZIndex = 11,
}, Main)

local MinBtn = make("TextButton", {
    Size = UDim2.fromOffset(26, 24),
    Position = UDim2.new(1, -62, 0, 5),
    BackgroundColor3 = ROW,
    Text = "-",
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = WHITE,
    ZIndex = 12,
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
    ZIndex = 12,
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
    ZIndex = 11,
}, Main)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, List)

local order = 0
local function addToggle(labelText, initial, onChanged)
    order = order + 1
    local btn = make("TextButton", {
        Size = UDim2.new(1, -4, 0, 42),
        BackgroundColor3 = ROW,
        AutoButtonColor = false,
        Text = "",
        LayoutOrder = order,
        ZIndex = 12,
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
        ZIndex = 13,
    }, btn)

    local pill = make("Frame", {
        Size = UDim2.fromOffset(36, 18),
        Position = UDim2.new(1, -44, 0.5, -9),
        BackgroundColor3 = initial and ACCENT or OFF,
        ZIndex = 13,
    }, btn)
    corner(pill, UDim.new(1, 0))

    local knob = make("Frame", {
        Size = UDim2.fromOffset(14, 14),
        Position = initial and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2),
        BackgroundColor3 = WHITE,
        ZIndex = 14,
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

addToggle("Tele sân nhà & đánh qua", false, function(v)
    Config.HomeTeleHit = v
    if not v then
        homeAnchor = nil
        netDir = nil
    end
end)

addToggle("Giảm lag nhẹ (FPS)", false, function(v)
    Config.LightMode = v
    applyLightMode(v)
end)

-- Vòng tròn RR kéo thả được + chạm để bật/tắt menu
local LOGO_SIZE = 60
local LogoBtn = make("TextButton", {
    Size = UDim2.fromOffset(LOGO_SIZE, LOGO_SIZE),
    Position = UDim2.fromOffset(30, 125),
    BackgroundColor3 = ACCENT,
    Text = "RR",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = WHITE,
    AutoButtonColor = false,
    Active = true,
    ZIndex = 50,
}, Gui)
corner(LogoBtn, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 2, Transparency = 0.25 }, LogoBtn)

local function toggleMenu()
    if Main.Visible then
        Main.Visible = false
        return
    end
    local x, y = clampPos(LogoBtn.Position.X.Offset, LogoBtn.Position.Y.Offset + 68, MENU_W, MENU_H)
    Main.Position = UDim2.fromOffset(x, y)
    Main.Visible = true
end

local logoDragging = false
local logoMoved = false
local logoStartInput = Vector2.zero
local logoStartPos = Vector2.zero

track(LogoBtn.InputBegan:Connect(function(input)
    if isTouchOrMouse(input) then
        logoDragging = true
        logoMoved = false
        logoStartInput = Vector2.new(input.Position.X, input.Position.Y)
        logoStartPos = Vector2.new(LogoBtn.Position.X.Offset, LogoBtn.Position.Y.Offset)
    end
end))

track(UIS.InputChanged:Connect(function(input)
    if logoDragging and isPointerMove(input) then
        local delta = Vector2.new(input.Position.X, input.Position.Y) - logoStartInput
        if delta.Magnitude > 8 then
            logoMoved = true
        end
        if logoMoved then
            local nx, ny = clampPos(logoStartPos.X + delta.X, logoStartPos.Y + delta.Y, LOGO_SIZE, LOGO_SIZE)
            LogoBtn.Position = UDim2.fromOffset(nx, ny)
        end
    end
end))

track(UIS.InputEnded:Connect(function(input)
    if logoDragging and isTouchOrMouse(input) then
        local wasMoved = logoMoved
        logoDragging = false
        logoMoved = false
        if not wasMoved then
            toggleMenu()
        end
    end
end))

-- Kéo bảng Main bằng thanh tiêu đề
local mainDragging = false
local mainStartInput = Vector2.zero
local mainStartPos = Vector2.zero

track(Title.InputBegan:Connect(function(input)
    if isTouchOrMouse(input) then
        mainDragging = true
        mainStartInput = Vector2.new(input.Position.X, input.Position.Y)
        mainStartPos = Vector2.new(Main.Position.X.Offset, Main.Position.Y.Offset)
    end
end))

track(UIS.InputChanged:Connect(function(input)
    if mainDragging and isPointerMove(input) then
        local delta = Vector2.new(input.Position.X, input.Position.Y) - mainStartInput
        local nx, ny = clampPos(mainStartPos.X + delta.X, mainStartPos.Y + delta.Y, MENU_W, MENU_H)
        Main.Position = UDim2.fromOffset(nx, ny)
    end
end))

track(UIS.InputEnded:Connect(function(input)
    if mainDragging and isTouchOrMouse(input) then
        mainDragging = false
    end
end))

MinBtn.Activated:Connect(function()
    Main.Visible = false
end)

local function cleanup()
    Config.HomeTeleHit = false
    Config.LightMode = false
    homeAnchor = nil
    netDir = nil
    applyLightMode(false)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() Gui:Destroy() end)
end

CloseBtn.Activated:Connect(cleanup)
env.RR_Cleanup = cleanup

print("[RacketRivals_V8_FixedUI] loaded")

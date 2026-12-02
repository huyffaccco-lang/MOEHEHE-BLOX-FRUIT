local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")

if not game:IsLoaded() then game.Loaded:Wait() end
local LP = Players.LocalPlayer
local pgui = LP:WaitForChild("PlayerGui", 10)

local env = (getgenv and getgenv()) or _G
if env.RR_Cleanup then pcall(env.RR_Cleanup) end

local ACCENT = Color3.fromRGB(255, 120, 190)
local BG = Color3.fromRGB(26, 22, 34)
local ROW = Color3.fromRGB(42, 36, 54)
local OFF = Color3.fromRGB(78, 72, 94)
local WHITE = Color3.new(1, 1, 1)

local Config = {
    HomeTeleHit = false,
    TrickShots = true,
    JumpSmash = true,
    LightMode = false,
    HomeRadius = 36,
    HitTriggerDist = 13.5,
    StandOffset = 2.35,
    MinSmashHeight = 5.5,
    TeleCooldown = 0.16,
    SwingCooldown = 0.16,
    ScanInterval = 0.45,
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

local function isPointerDown(i)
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

local oldShadows = nil
local oldFogEnd = nil
local lightApplied = false
local disabledEffects = {}
local lastSweep = 0

local function applyLightMode(enable)
    if enable then
        if not lightApplied then
            lightApplied = true
            pcall(function()
                oldShadows = Lighting.GlobalShadows
                oldFogEnd = Lighting.FogEnd
                Lighting.GlobalShadows = false
                Lighting.FogEnd = 100000
            end)
        end
        local now = os.clock()
        if now - lastSweep >= 8 then
            lastSweep = now
            local count = 0
            for _, obj in ipairs(Workspace:GetChildren()) do
                if obj ~= LP.Character then
                    for _, desc in ipairs(obj:GetDescendants()) do
                        count = count + 1
                        if count > 450 then break end
                        if (desc:IsA("ParticleEmitter") or desc:IsA("Trail")) and desc.Enabled then
                            desc.Enabled = false
                            disabledEffects[#disabledEffects + 1] = desc
                        end
                    end
                end
                if count > 450 then break end
            end
        end
    else
        if not lightApplied then return end
        lightApplied = false
        pcall(function()
            if oldShadows ~= nil then Lighting.GlobalShadows = oldShadows end
            if oldFogEnd ~= nil then Lighting.FogEnd = oldFogEnd end
        end)
        for i = #disabledEffects, 1, -1 do
            local eff = disabledEffects[i]
            if eff and eff.Parent then
                pcall(function() eff.Enabled = true end)
            end
            disabledEffects[i] = nil
        end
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
        if obj ~= LP.Character then
            if isShuttleInst(obj) then
                if obj:IsA("BasePart") then
                    cachedShuttles[#cachedShuttles + 1] = obj
                elseif obj:IsA("Model") then
                    local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
                    if p then cachedShuttles[#cachedShuttles + 1] = p end
                end
            else
                for _, child in ipairs(obj:GetChildren()) do
                    if (child:IsA("BasePart") or child:IsA("Model")) and isShuttleInst(child) then
                        if child:IsA("BasePart") then
                            cachedShuttles[#cachedShuttles + 1] = child
                        else
                            local p = child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart", true)
                            if p then cachedShuttles[#cachedShuttles + 1] = p end
                        end
                    end
                end
            end
        end
    end
end

local homeAnchor = nil
local netDir = nil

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
    if now - lastScan >= Config.ScanInterval or #cachedShuttles == 0 then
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
                local score = dMe * 0.75 + dHome * 0.25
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

local TRICK_ANGLES = { -0.52, 0.52, -0.34, 0.34, -0.65, 0.65 }
local trickStep = 0
local lastSwing = 0
local lastTele = 0
local lastJump = 0
local lastTick = 0

local function triggerJump(hum)
    local now = os.clock()
    if now - lastJump < 0.42 then return end
    lastJump = now
    pcall(function()
        hum.Jump = true
        if hum:GetState() ~= Enum.HumanoidStateType.Jumping and hum:GetState() ~= Enum.HumanoidStateType.Freefall then
            hum:ChangeState(Enum.HumanoidStateType.Jumping)
        end
    end)
end

local function swingRacket()
    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    local activatedTool = false
    if tool then
        activatedTool = pcall(function() tool:Activate() end)
    end
    if not activatedTool and VIM then
        pcall(function()
            VIM:SendMouseButtonEvent(0, 0, 0, true, game, 0)
            task.delay(0.02, function()
                pcall(function()
                    VIM:SendMouseButtonEvent(0, 0, 0, false, game, 0)
                end)
            end)
        end)
    end
end

track(RunService.Heartbeat:Connect(function()
    local now = os.clock()
    if now - lastTick < 0.05 then return end
    lastTick = now

    if Config.LightMode then
        applyLightMode(true)
    elseif lightApplied then
        applyLightMode(false)
    end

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

    local baseDir = netDir or Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
    if baseDir.Magnitude < 0.05 then
        baseDir = Vector3.new(0, 0, -1)
    else
        baseDir = baseDir.Unit
    end

    local aimDir = baseDir
    local isLowTrick = false
    if Config.TrickShots then
        trickStep = (trickStep % #TRICK_ANGLES) + 1
        local ang = TRICK_ANGLES[trickStep]
        aimDir = CFrame.fromAxisAngle(Vector3.yAxis, ang):VectorToWorldSpace(baseDir).Unit
        isLowTrick = (trickStep % 3 == 0)
    end

    local ballHeightAboveMe = shuttle.Position.Y - root.Position.Y
    if Config.JumpSmash and ballHeightAboveMe >= Config.MinSmashHeight then
        triggerJump(hum)
    end

    if now - lastTele >= Config.TeleCooldown then
        lastTele = now
        local offset = isLowTrick and (Config.StandOffset + 0.65) or Config.StandOffset
        local standRaw = shuttle.Position - aimDir * offset
        local standPos = clampHomeStandPos(standRaw, root.Position.Y)
        local facePoint = standPos + aimDir * 10 + Vector3.new(0, isLowTrick and -1.5 or 1.5, 0)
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
for _, name in ipairs({ "RR_V8_Gui", "RR_QuickGui", "RR_FullGui", "RR_FixedGui", "RR_V9_Gui", "RR_V10_Gui", "RR_V10_1_Gui" }) do
    local old = guiParent:FindFirstChild(name)
    if old then pcall(function() old:Destroy() end) end
    if pgui then
        local oldP = pgui:FindFirstChild(name)
        if oldP then pcall(function() oldP:Destroy() end) end
    end
end

local Gui = make("ScreenGui", {
    Name = "RR_V10_1_Gui",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 2147483647,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, guiParent)

local MENU_W = 270
local MENU_H = 250

local Main = make("Frame", {
    Size = UDim2.fromOffset(MENU_W, MENU_H),
    Position = UDim2.fromOffset(105, 110),
    BackgroundColor3 = BG,
    BorderSizePixel = 0,
    Active = true,
    Visible = false,
    ZIndex = 20,
}, Gui)
corner(Main, UDim.new(0, 10))
make("UIStroke", { Color = ACCENT, Thickness = 1.5 }, Main)

local Title = make("TextLabel", {
    Size = UDim2.new(1, -68, 0, 34),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = "Racket Rivals V10.1",
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = ACCENT,
    ZIndex = 21,
}, Main)

local MinBtn = make("TextButton", {
    Size = UDim2.fromOffset(26, 24),
    Position = UDim2.new(1, -62, 0, 5),
    BackgroundColor3 = ROW,
    Text = "-",
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = WHITE,
    ZIndex = 22,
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
    ZIndex = 22,
}, Main)
corner(CloseBtn, UDim.new(0, 6))

local List = make("Frame", {
    Position = UDim2.fromOffset(8, 38),
    Size = UDim2.new(1, -16, 1, -46),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 21,
}, Main)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, List)

local order = 0
local function addToggle(labelText, initial, onChanged)
    order = order + 1
    local btn = make("TextButton", {
        Size = UDim2.new(1, 0, 0, 42),
        BackgroundColor3 = ROW,
        AutoButtonColor = false,
        Active = true,
        Text = "",
        LayoutOrder = order,
        ZIndex = 22,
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
        ZIndex = 23,
    }, btn)

    local pill = make("Frame", {
        Size = UDim2.fromOffset(36, 18),
        Position = UDim2.new(1, -44, 0.5, -9),
        BackgroundColor3 = initial and ACCENT or OFF,
        ZIndex = 23,
    }, btn)
    corner(pill, UDim.new(1, 0))

    local knob = make("Frame", {
        Size = UDim2.fromOffset(14, 14),
        Position = initial and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2),
        BackgroundColor3 = WHITE,
        ZIndex = 24,
    }, pill)
    corner(knob, UDim.new(1, 0))

    local state = initial
    local lastFire = 0
    local function flip()
        local now = os.clock()
        if now - lastFire < 0.14 then return end
        lastFire = now
        state = not state
        pill.BackgroundColor3 = state and ACCENT or OFF
        knob.Position = state and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
        pcall(onChanged, state)
    end

    track(btn.Activated:Connect(flip))
    track(btn.MouseButton1Click:Connect(flip))
end

addToggle("Tele sân nhà & đánh", false, function(v)
    Config.HomeTeleHit = v
    if not v then
        homeAnchor = nil
        netDir = nil
    end
end)

addToggle("Đánh ảo & cầu thấp/cao", true, function(v)
    Config.TrickShots = v
end)

addToggle("Nhảy đập khi cầu cao", true, function(v)
    Config.JumpSmash = v
end)

addToggle("Giảm lag nhẹ (FPS)", false, function(v)
    Config.LightMode = v
    applyLightMode(v)
end)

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
    ZIndex = 60,
}, Gui)
corner(LogoBtn, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 2, Transparency = 0.25 }, LogoBtn)

local function toggleMenu()
    if Main.Visible then
        Main.Visible = false
        return
    end
    local x, y = clampPos(LogoBtn.Position.X.Offset + 68, LogoBtn.Position.Y.Offset, MENU_W, MENU_H)
    Main.Position = UDim2.fromOffset(x, y)
    Main.Visible = true
end

local logoDragging = false
local logoMoved = false
local logoStartInput = Vector2.zero
local logoStartPos = Vector2.zero
local lastToggle = 0

local function safeToggleMenu()
    local now = os.clock()
    if now - lastToggle < 0.15 then return end
    lastToggle = now
    toggleMenu()
end

track(LogoBtn.InputBegan:Connect(function(input)
    if isPointerDown(input) then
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
    if logoDragging and isPointerDown(input) then
        local wasMoved = logoMoved
        logoDragging = false
        logoMoved = false
        if not wasMoved then
            safeToggleMenu()
        end
    end
end))

track(LogoBtn.MouseButton1Click:Connect(function()
    if not logoMoved then
        safeToggleMenu()
    end
end))

local mainDragging = false
local mainStartInput = Vector2.zero
local mainStartPos = Vector2.zero

track(Title.InputBegan:Connect(function(input)
    if isPointerDown(input) then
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
    if mainDragging and isPointerDown(input) then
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

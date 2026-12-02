local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local GuiService = game:GetService("GuiService")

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
    -- bật/tắt (hai chức năng độc lập nhau)
    HomeTeleHit = false,
    FlySmash = false,
    TrickShots = true,
    LightMode = false,

    -- tele & đánh
    HomeRadius = 36,
    HitTriggerDist = 9,
    StandOffset = 2.35,
    TeleCooldown = 0.08,
    SwingCooldown = 0.16,
    SwingDelay = 0.03,
    ScanInterval = 0.25,
    Lead = 0.08,          -- đoán trước vị trí cầu (giây)
    AimDistance = 45,
    UseMouseAim = true,   -- chỉ dùng khi không cầm Tool
    AimCamera = true,     -- xoay camera về hướng đánh ngay trước khi swing

    -- bay đập (chỉ bên sân mình)
    FlyMinHeight = 5.5,   -- cầu cao hơn mặt sân bao nhiêu studs thì bay lên đập
    FlyMaxHeight = 14,    -- bay tối đa cao hơn mặt sân bao nhiêu studs
    FlyOffsetY = 0.5,     -- đứng cao hơn cầu bao nhiêu studs để đập chúi xuống
    FlyReach = 22,        -- cầu cách mình tối đa bao nhiêu studs (ngang) thì mới bay
    FlyNetLimit = 10,     -- tối đa bao nhiêu studs phía trước điểm gốc (không qua lưới). Chỉnh theo sân
    FlyLerp = 0.45,       -- 0..1, càng lớn bay càng nhanh/cứng
    SmashLandDist = 34,   -- điểm rơi nhắm cách điểm gốc bao nhiêu studs về phía đối thủ
    ForceDrive = true,    -- ép cầu lao xuống điểm rơi sau khi đập (chỉ có tác dụng nếu máy mình giữ quyền vật lý của cầu)
    DriveSpeed = 95,
    DriveDelay = 0.06,
    DriveTime = 0.35,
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

local function isTouch(i)
    return i.UserInputType == Enum.UserInputType.Touch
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

local homeAnchor = nil   -- vị trí gốc lúc bật chức năng
local netDir = nil       -- hướng nhìn lúc bật = hướng về lưới/đối thủ (nhớ quay mặt về lưới khi bật)
local homeGroundY = nil  -- độ cao root khi đứng trên sân
local homeFloorY = nil   -- độ cao mặt sân

local function ensureHomeReference(root)
    if not homeAnchor then
        homeAnchor = root.Position
        local lv = root.CFrame.LookVector
        local flat = Vector3.new(lv.X, 0, lv.Z)
        netDir = flat.Magnitude > 0.05 and flat.Unit or Vector3.new(0, 0, -1)
    end
end

local function computeGround(char, hum, root)
    local ok, floorY, rootY = pcall(function()
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { char }
        local res = Workspace:Raycast(root.Position, Vector3.new(0, -60, 0), params)
        if res then
            return res.Position.Y, res.Position.Y + hum.HipHeight + root.Size.Y / 2
        end
        return nil
    end)
    if ok and floorY then return floorY, rootY end
    return root.Position.Y - 3, root.Position.Y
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

local function clampHomeStandPos(pos, yPos, netLimit)
    if not homeAnchor then
        return Vector3.new(pos.X, yPos, pos.Z)
    end
    local flat = Vector3.new(pos.X - homeAnchor.X, 0, pos.Z - homeAnchor.Z)
    if flat.Magnitude > Config.HomeRadius then
        flat = flat.Unit * Config.HomeRadius
    end
    if netDir then
        local maxNet = netLimit or (Config.HomeRadius * 0.5)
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
local lastLight = 0
local lastStatus = 0
local plan = nil -- { dir, low, created }
local wasFlying = false
local flyStart = 0
local driveToken = 0
local statusText = "tắt"
local lastErr = nil
local lastErrTime = 0
local statusLabel = nil

local function worldToMouse(worldPoint)
    local cam = Workspace.CurrentCamera
    if not cam then return nil end
    local v = cam:WorldToViewportPoint(worldPoint)
    if v.Z <= 0 then return nil end
    local inset = GuiService:GetGuiInset()
    return v.X + inset.X, v.Y + inset.Y
end

local function swingRacket(aimWorld)
    local cam = Workspace.CurrentCamera
    if Config.AimCamera and cam and aimWorld then
        pcall(function()
            cam.CFrame = CFrame.lookAt(cam.CFrame.Position, aimWorld)
        end)
    end

    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
        return
    end

    if VIM then
        local x, y
        if Config.UseMouseAim and aimWorld then x, y = worldToMouse(aimWorld) end
        if not x then x, y = 0, 0 end
        pcall(function()
            if Config.UseMouseAim then VIM:SendMouseMoveEvent(x, y, game) end
            VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
            task.delay(0.03, function()
                pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 0) end)
            end)
        end)
    end
end

-- ép cầu lao xuống điểm rơi (chỉ ăn nếu client mình có quyền vật lý của cầu)
local function driveBall(part, target)
    driveToken = driveToken + 1
    local token = driveToken
    task.spawn(function()
        task.wait(Config.DriveDelay)
        local t0 = os.clock()
        while token == driveToken and (os.clock() - t0) < Config.DriveTime and part and part.Parent do
            local d = target - part.Position
            if d.Magnitude < 2 then break end
            pcall(function() part.AssemblyLinearVelocity = d.Unit * Config.DriveSpeed end)
            RunService.Heartbeat:Wait()
        end
    end)
end

local function resetState()
    homeAnchor = nil
    netDir = nil
    homeGroundY = nil
    homeFloorY = nil
    plan = nil
    wasFlying = false
end

local function step(now)
    if not (Config.HomeTeleHit or Config.FlySmash) then
        if homeAnchor then resetState() end
        statusText = "tắt"
        return
    end

    local char, hum, root = getCharParts()
    if not char then
        plan = nil
        statusText = "chưa có nhân vật"
        return
    end

    ensureHomeReference(root)
    if not homeGroundY then
        homeFloorY, homeGroundY = computeGround(char, hum, root)
    end

    local shuttle = getTargetShuttle(root)
    if not shuttle then
        plan = nil
        wasFlying = false
        statusText = "không thấy cầu bên sân nhà"
        return
    end

    local ballPos = shuttle.Position + shuttle.AssemblyLinearVelocity * Config.Lead
    local ballH = ballPos.Y - homeGroundY
    local rootPos = root.Position
    local horizD = Vector3.new(ballPos.X - rootPos.X, 0, ballPos.Z - rootPos.Z).Magnitude

    -- chọn góc đúng 1 lần cho mỗi cú đánh
    if not plan then
        local baseDir = netDir or Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
        baseDir = baseDir.Magnitude < 0.05 and Vector3.new(0, 0, -1) or baseDir.Unit
        local dir, low = baseDir, false
        if Config.TrickShots then
            trickStep = (trickStep % #TRICK_ANGLES) + 1
            dir = CFrame.fromAxisAngle(Vector3.yAxis, TRICK_ANGLES[trickStep]):VectorToWorldSpace(baseDir).Unit
            low = (trickStep % 3 == 0)
        end
        plan = { dir = dir, low = low, created = now }
    end

    local flying = Config.FlySmash and ballH >= Config.FlyMinHeight and horizD <= Config.FlyReach
    local offset = plan.low and (Config.StandOffset + 0.65) or Config.StandOffset
    local faceDir = Vector3.new(plan.dir.X, 0, plan.dir.Z)
    if faceDir.Magnitude < 0.01 then faceDir = Vector3.new(0, 0, -1) end

    -- điểm rơi bên sân đối thủ (dùng khi bay đập)
    local landing = Vector3.new(homeAnchor.X, homeFloorY, homeAnchor.Z) + plan.dir * Config.SmashLandDist

    if flying then
        if not wasFlying then
            flyStart = now
            pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
        end
        local ty = math.clamp(ballPos.Y + Config.FlyOffsetY, homeGroundY, homeGroundY + Config.FlyMaxHeight)
        local target = clampHomeStandPos(ballPos - plan.dir * offset, ty, Config.FlyNetLimit)
        local newPos = rootPos:Lerp(target, Config.FlyLerp)
        pcall(function()
            char:PivotTo(CFrame.lookAt(newPos, newPos + faceDir))
            local v = root.AssemblyLinearVelocity
            root.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z)
        end)
        statusText = string.format("BAY | cao %.1f", ballH)
    elseif Config.HomeTeleHit then
        if now - lastTele >= Config.TeleCooldown then
            lastTele = now
            local target = clampHomeStandPos(ballPos - plan.dir * offset, rootPos.Y)
            pcall(function()
                char:PivotTo(CFrame.lookAt(target, target + faceDir))
            end)
        end
        statusText = string.format("TELE | cao %.1f", ballH)
    else
        statusText = string.format("chờ cầu cao | cao %.1f", ballH)
    end
    wasFlying = flying

    local canSwing = false
    local dist = (ballPos - root.Position).Magnitude
    if flying then
        canSwing = (now - flyStart) >= Config.SwingDelay and dist <= Config.HitTriggerDist
    elseif Config.HomeTeleHit then
        canSwing = (now - lastTele) >= Config.SwingDelay and dist <= Config.HitTriggerDist
    end

    if canSwing and (now - lastSwing >= Config.SwingCooldown) then
        lastSwing = now
        local aimWorld
        if flying then
            aimWorld = landing                                                      -- đập cắm xuống sân đối thủ
        elseif plan.low then
            aimWorld = ballPos + plan.dir * 14 + Vector3.new(0, -3, 0)              -- bỏ nhỏ sát lưới
        else
            aimWorld = ballPos + plan.dir * Config.AimDistance + Vector3.new(0, 4, 0) -- đánh phẳng
        end
        swingRacket(aimWorld)
        if flying and Config.ForceDrive then driveBall(shuttle, landing) end
        plan = nil
    end
end

track(RunService.Heartbeat:Connect(function()
    local now = os.clock()

    if now - lastLight >= 0.25 then
        lastLight = now
        pcall(function()
            if Config.LightMode then
                applyLightMode(true)
            elseif lightApplied then
                applyLightMode(false)
            end
        end)
    end

    local ok, err = pcall(step, now)
    if not ok then
        lastErr = tostring(err)
        lastErrTime = now
    end

    if statusLabel and now - lastStatus >= 0.2 then
        lastStatus = now
        if lastErr and now - lastErrTime < 4 then
            statusLabel.Text = "LỖI: " .. string.sub(lastErr, 1, 90)
        else
            statusLabel.Text = statusText
        end
    end
end))

local function onFeatureToggled()
    lastScan = 0
    lastTele = 0
    lastSwing = 0
    plan = nil
    wasFlying = false
end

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
for _, name in ipairs({ "RR_V8_Gui", "RR_QuickGui", "RR_FullGui", "RR_FixedGui", "RR_V9_Gui", "RR_V10_Gui", "RR_V10_1_Gui", "RR_V11_Gui", "RR_V12_Gui" }) do
    local old = guiParent:FindFirstChild(name)
    if old then pcall(function() old:Destroy() end) end
    if pgui then
        local oldP = pgui:FindFirstChild(name)
        if oldP then pcall(function() oldP:Destroy() end) end
    end
end

local Gui = make("ScreenGui", {
    Name = "RR_V12_Gui",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 2147483647,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, guiParent)

local MENU_W = 270
local MENU_H = 272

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
    Text = "Racket Rivals V12",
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
end

addToggle("Tele sân nhà & đánh", false, function(v)
    Config.HomeTeleHit = v
    onFeatureToggled()
end)

addToggle("Bay đập xuống (sân nhà)", false, function(v)
    Config.FlySmash = v
    onFeatureToggled()
end)

addToggle("Đánh ảo & cầu thấp/cao", true, function(v)
    Config.TrickShots = v
end)

addToggle("Giảm lag nhẹ (FPS)", false, function(v)
    Config.LightMode = v
    applyLightMode(v)
end)

statusLabel = make("TextLabel", {
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
    Text = "tắt",
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
    Font = Enum.Font.Gotham,
    TextSize = 11,
    TextColor3 = Color3.fromRGB(200, 190, 220),
    LayoutOrder = 99,
    ZIndex = 22,
}, List)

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

local function makeDraggable(handle, target, onClick, w, h)
    local dragging, moved, dragStart, startPos = false, false, nil, nil
    track(handle.InputBegan:Connect(function(input)
        if isTouch(input) then
            dragging, moved = true, false
            dragStart = Vector2.new(input.Position.X, input.Position.Y)
            startPos = Vector2.new(target.Position.X.Offset, target.Position.Y.Offset)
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
        if dragging and isTouch(input) then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
            if delta.Magnitude > 8 then moved = true end
            if moved then
                local nx, ny = clampPos(startPos.X + delta.X, startPos.Y + delta.Y, w, h)
                target.Position = UDim2.fromOffset(nx, ny)
            end
        end
    end))
end

local lastToggle = 0
local function safeToggleMenu()
    local now = os.clock()
    if now - lastToggle < 0.15 then return end
    lastToggle = now
    toggleMenu()
end

makeDraggable(LogoBtn, LogoBtn, safeToggleMenu, LOGO_SIZE, LOGO_SIZE)
makeDraggable(Title, Main, nil, MENU_W, MENU_H)

MinBtn.Activated:Connect(function()
    Main.Visible = false
end)

local function cleanup()
    Config.HomeTeleHit = false
    Config.FlySmash = false
    Config.LightMode = false
    driveToken = driveToken + 1
    resetState()
    applyLightMode(false)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() Gui:Destroy() end)
end

CloseBtn.Activated:Connect(cleanup)
env.RR_Cleanup = cleanup

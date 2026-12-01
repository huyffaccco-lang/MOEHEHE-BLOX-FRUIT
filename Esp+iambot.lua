local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local VIM        = game:GetService("VirtualInputManager")
local Workspace  = game:GetService("Workspace")
local CoreGui    = game:GetService("CoreGui")

if not game:IsLoaded() then game.Loaded:Wait() end

local LP     = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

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
    AutoPlay      = false,
    AutoDash      = true,   -- Phím Q khi chạy tới cầu xa
    AutoSmash     = true,   -- Nhảy + giữ đánh khi cầu trên cao
    AutoSkill     = true,   -- Tự dùng kỹ năng (phím 1 / 2)
    SkinMod       = false,  -- Mod skin tạm thời cho vợt hiện tại
    SwingReach    = 14,     -- Khoảng cách bắt đầu vung vợt (studs)
    DashDistance  = 18,     -- Khoảng cách kích chạy nhanh Q (studs)
    SmashHeight   = 11,     -- Độ cao cầu (Y) để nhảy đập
    PowerHoldTime = 0.22,   -- Thời gian giữ đánh (power swing)
    SkillCooldown = 1.2,    -- Giãn cách bấm skill (giây)
    SkinColor     = Color3.fromRGB(255, 90, 175),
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
    return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType.Touch
end

local function pressKey(keyCode, holdSec)
    pcall(function()
        if VIM then
            VIM:SendKeyEvent(true, keyCode, false, game)
            if holdSec and holdSec > 0 then
                task.delay(holdSec, function()
                    pcall(function()
                        VIM:SendKeyEvent(false, keyCode, false, game)
                    end)
                end)
            else
                task.delay(0.05, function()
                    pcall(function()
                        VIM:SendKeyEvent(false, keyCode, false, game)
                    end)
                end)
            end
        end
    end)
end

local lastSwing = 0
local lastDash  = 0
local lastSkill = 0
local isHoldingSwing = false

local function triggerSwing(power)
    local now = os.clock()
    if now - lastSwing < 0.14 then return end
    lastSwing = now

    local char = LP.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if tool then
        pcall(function() tool:Activate() end)
    end

    pcall(function()
        if VIM then
            VIM:SendMouseButtonEvent(0, 0, 0, true, game, 0)
            isHoldingSwing = true
            local dur = power and Config.PowerHoldTime or 0.04
            task.delay(dur, function()
                isHoldingSwing = false
                pcall(function()
                    VIM:SendMouseButtonEvent(0, 0, 0, false, game, 0)
                end)
            end)
        elseif mouse1press and mouse1release then
            mouse1press()
            local dur = power and Config.PowerHoldTime or 0.04
            task.delay(dur, function()
                pcall(mouse1release)
            end)
        elseif mouse1click then
            mouse1click()
        end
    end)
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

-- Dò cầu / bóng trong Workspace theo tên hoặc thuộc tính phổ biến (cần xác minh tên thật trên build)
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

local function findActiveShuttle(myRoot)
    local bestPart = nil
    local bestScore = math.huge

    local function inspectNode(node)
        if looksLikeShuttle(node) then
            if node:IsA("BasePart") then
                local d = (node.Position - myRoot.Position).Magnitude
                local score = d + (node.AssemblyLinearVelocity.Magnitude * 0.15)
                if score < bestScore then
                    bestScore = score
                    bestPart = node
                end
            elseif node:IsA("Model") then
                local p = node.PrimaryPart or node:FindFirstChildWhichIsA("BasePart", true)
                if p then
                    local d = (p.Position - myRoot.Position).Magnitude
                    local score = d + (p.AssemblyLinearVelocity.Magnitude * 0.15)
                    if score < bestScore then
                        bestScore = score
                        bestPart = p
                    end
                end
            end
        end
    end

    for _, child in ipairs(Workspace:GetChildren()) do
        inspectNode(child)
        for _, desc in ipairs(child:GetDescendants()) do
            if desc:IsA("BasePart") or desc:IsA("Model") then
                inspectNode(desc)
            end
        end
    end

    return bestPart
end

-- Ước lượng điểm rơi khi cầu bay tới khu vực sân/nhân vật
local function predictLandingPos(shuttlePart, myRoot)
    local pos = shuttlePart.Position
    local vel = shuttlePart.AssemblyLinearVelocity
    if vel.Magnitude < 1 then
        return pos
    end

    -- Tính thời gian chạm gần mặt phẳng ngang của nhân vật (hoặc rơi xuống)
    local dy = myRoot.Position.Y - pos.Y
    local vy = vel.Y
    local g = Workspace.Gravity > 0 and Workspace.Gravity or 196.2
    local t = 0.15

    if vy < 0 or dy < 0 then
        -- Giải phương trình rơi tự do đơn giản: pos.Y + vy*t - 0.5*g*t^2 = myRoot.Position.Y
        local a = 0.5 * g
        local b = -vy
        local c = pos.Y - myRoot.Position.Y
        local disc = b * b - 4 * a * c
        if disc >= 0 then
            local t1 = (b + math.sqrt(disc)) / (2 * a)
            local t2 = (b - math.sqrt(disc)) / (2 * a)
            local cand = math.max(t1, t2)
            if cand > 0 and cand < 2.0 then
                t = cand
            end
        end
    else
        t = math.clamp(vel.Magnitude > 5 and 0.25 or 0.1, 0.05, 0.8)
    end

    local predX = pos.X + vel.X * t
    local predZ = pos.Z + vel.Z * t
    return Vector3.new(predX, pos.Y, predZ)
end

-- Mod skin tạm thời cho vợt hiện tại (chưa có tên part/mesh riêng của RACKET RIVALS)
local modifiedParts = {}
local function applyRacketSkin(enable)
    local char = LP.Character
    if not enable then
        for part, old in pairs(modifiedParts) do
            if part and part.Parent then
                pcall(function()
                    part.Color = old.Color
                    part.Material = old.Material
                end)
            end
        end
        table.clear(modifiedParts)
        return
    end

    if not char then return end
    for _, inst in ipairs(char:GetDescendants()) do
        if inst:IsA("BasePart") and inst.Name ~= "HumanoidRootPart" then
            local n = string.lower(inst.Name)
            local parentName = inst.Parent and string.lower(inst.Parent.Name) or ""
            if string.find(n, "racket", 1, true)
                or string.find(n, "bat", 1, true)
                or string.find(n, "blade", 1, true)
                or string.find(n, "handle", 1, true)
                or string.find(parentName, "racket", 1, true)
                or inst.Parent:IsA("Tool")
            then
                if not modifiedParts[inst] then
                    modifiedParts[inst] = {
                        Color = inst.Color,
                        Material = inst.Material,
                    }
                end
                pcall(function()
                    inst.Color = Config.SkinColor
                    inst.Material = Enum.Material.Neon
                end)
            end
        end
    end
end

-- Vòng lặp tự chơi cầu (chạy nhanh, nhảy đập khi cầu cao, dùng skill chủ động)
track(RunService.Heartbeat:Connect(function()
    if Config.SkinMod then
        applyRacketSkin(true)
    elseif next(modifiedParts) ~= nil then
        applyRacketSkin(false)
    end

    if not Config.AutoPlay then return end

    local char, hum, root = getCharacterParts()
    if not char or not hum or not root then return end

    local shuttle = findActiveShuttle(root)
    if not shuttle then return end

    local targetPos = predictLandingPos(shuttle, root)
    local flatDelta = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
    local dist = flatDelta.Magnitude

    -- Tự dùng kỹ năng chủ động (phím 1 / 2) khi có mục tiêu và hết cooldown
    local now = os.clock()
    if Config.AutoSkill and dist < 45 and (now - lastSkill >= Config.SkillCooldown) then
        lastSkill = now
        pressKey(Enum.KeyCode.One)
        task.delay(0.15, function()
            if Config.AutoPlay and Config.AutoSkill then
                pressKey(Enum.KeyCode.Two)
            end
        end)
    end

    -- Chạy nhanh (Q) nếu cầu ở xa
    if Config.AutoDash and dist > Config.DashDistance and (now - lastDash >= 0.75) then
        lastDash = now
        pressKey(Enum.KeyCode.Q)
    end

    -- Điều hướng nhân vật chạy tới vị trí cầu
    if dist > 2.2 then
        hum:MoveTo(Vector3.new(targetPos.X, root.Position.Y, targetPos.Z))
    end

    -- Nhảy đập nếu cầu ở trên cao
    local isHigh = shuttle.Position.Y > (root.Position.Y + Config.SmashHeight)
    if Config.AutoSmash and isHigh and dist <= Config.SwingReach + 4 then
        if hum.FloorMaterial ~= Enum.Material.Air then
            hum.Jump = true
        end
    end

    -- Đánh cầu khi vào tầm vợt
    local actualDist = (shuttle.Position - root.Position).Magnitude
    if actualDist <= Config.SwingReach then
        triggerSwing(Config.AutoSmash and isHigh)
    end
end))

-- UI điều khiển gọn trên cả PC và điện thoại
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

local Main = make("Frame", {
    Size = UDim2.fromOffset(MOBILE and 265 or 250, MOBILE and 315 or 300),
    Position = UDim2.fromOffset(30, 130),
    BackgroundColor3 = BG,
    BorderSizePixel = 0,
    Active = true,
}, Gui)
corner(Main, UDim.new(0, 10))
make("UIStroke", { Color = ACCENT, Thickness = 1.5 }, Main)

local Title = make("TextLabel", {
    Size = UDim2.new(1, -36, 0, 34),
    Position = UDim2.fromOffset(8, 0),
    BackgroundTransparency = 1,
    Text = "Racket Rivals Auto",
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = ACCENT,
}, Main)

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

addToggle("Tự chơi cầu (Auto)", false, function(v) Config.AutoPlay = v end)
addToggle("Tự chạy nhanh (Q)", true, function(v) Config.AutoDash = v end)
addToggle("Nhảy đập khi cầu cao", true, function(v) Config.AutoSmash = v end)
addToggle("Tự dùng Skill (1/2)", true, function(v) Config.AutoSkill = v end)
addToggle("Mod Skin Vợt (Test)", false, function(v)
    Config.SkinMod = v
    applyRacketSkin(v)
end)

-- Kéo thả khung menu
do
    local dragging = false
    local startInput = Vector2.zero
    local startPos = Main.Position
    Title.Active = true

    Title.InputBegan:Connect(function(input)
        if isPointer(input) then
            dragging = true
            startInput = Vector2.new(input.Position.X, input.Position.Y)
            startPos = Main.Position
            local c
            c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    c:Disconnect()
                    dragging = false
                end
            end)
        end
    end)

    track(UIS.InputChanged:Connect(function(input)
        if dragging and isMove(input) then
            local delta = Vector2.new(input.Position.X, input.Position.Y) - startInput
            Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
end

local function cleanup()
    Config.AutoPlay = false
    Config.SkinMod = false
    applyRacketSkin(false)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() Gui:Destroy() end)
end

CloseBtn.Activated:Connect(cleanup)
env.RR_Cleanup = cleanup

print("[RacketRivals_Auto] loaded")

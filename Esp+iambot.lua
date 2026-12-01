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
local MENU_W, MENU_H = (MOBILE and 285 or 270), (MOBILE and 345 or 410)
local FIRE_DELAY = 0.08
local AIM_DOT    = 0.990
local TELE_BACK_DIST = 4

local S = {
    ESP          = false,
    ESPHighlight = true,
    ESPTeam      = true,
    Aimbot       = false,
    AutoFire     = false,
    TeamCheck    = true,
    WallCheck    = false,
    FOV          = 160,
    Strength     = 1,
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
    local pgui = LP:FindFirstChildOfClass("PlayerGui") or LP:WaitForChild("PlayerGui", 5)
    if pgui then list[#list + 1] = pgui end
    local ok, hui = pcall(function() return gethui and gethui() end)
    if ok and hui then list[#list + 1] = hui end
    list[#list + 1] = CoreGui
    return list
end

for _, r in ipairs(guiRoots()) do
    local old = r:FindFirstChild("MoeHeHe")
    if old then pcall(function() old:Destroy() end) end
end

local Gui = make("ScreenGui", {
    Name = "MoeHeHe",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 999999,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, nil)
pcall(function() if syn and syn.protect_gui then syn.protect_gui(Gui) end end)
for _, r in ipairs(guiRoots()) do
    local ok = pcall(function() Gui.Parent = r end)
    if ok and Gui.Parent == r then break end
end

local function makeDraggable(handle, target, onClick)
    handle.Active = true
    target.Active = true
    local dragging = false
    local moved = false
    local startInputPos = Vector2.zero
    local startTargetPos = target.Position

    track(handle.InputBegan:Connect(function(input)
        if isPointer(input) then
            dragging = true
            moved = false
            startInputPos = Vector2.new(input.Position.X, input.Position.Y)
            startTargetPos = target.Position

            local endedConn
            endedConn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    if endedConn then endedConn:Disconnect() end
                    local wasMoved = moved
                    dragging = false
                    moved = false
                    if not wasMoved and onClick then
                        onClick()
                    end
                end
            end)
        end
    end))

    track(UIS.InputChanged:Connect(function(input)
        if dragging and isMove(input) then
            local curPos = Vector2.new(input.Position.X, input.Position.Y)
            local delta = curPos - startInputPos
            if delta.Magnitude > 5 then
                moved = true
            end
            if moved then
                target.Position = UDim2.new(
                    startTargetPos.X.Scale,
                    startTargetPos.X.Offset + delta.X,
                    startTargetPos.Y.Scale,
                    startTargetPos.Y.Offset + delta.Y
                )
            end
        end
    end))
end

local function isTeammate(plr)
    if not plr or plr == LP then return true end

    if LP.Team ~= nil and plr.Team ~= nil then
        return LP.Team == plr.Team
    end

    if LP.TeamColor and plr.TeamColor then
        local myCol = tostring(LP.TeamColor)
        local theirCol = tostring(plr.TeamColor)
        if myCol ~= "Medium stone grey" and theirCol ~= "Medium stone grey" then
            return LP.TeamColor == plr.TeamColor
        end
    end

    local myTeamAttr = LP:GetAttribute("Team") or (LP.Character and LP.Character:GetAttribute("Team"))
    local theirTeamAttr = plr:GetAttribute("Team") or (plr.Character and plr.Character:GetAttribute("Team"))
    if myTeamAttr ~= nil and theirTeamAttr ~= nil then
        return myTeamAttr == theirTeamAttr
    end

    return false
end

local function isEnemy(plr)
    if not plr or plr == LP then return false end
    if not S.TeamCheck then return true end
    return not isTeammate(plr)
end

local function getRootPart(char)
    if not char then return nil end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then return hrp end
    if char.PrimaryPart and char.PrimaryPart:IsA("BasePart") then return char.PrimaryPart end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") and (d.Name == "UpperTorso" or d.Name == "Torso") then
            return d
        end
    end
    return nil
end

local function getHeadPart(char)
    if not char then return nil end
    local head = char:FindFirstChild("Head")
    if head and head:IsA("BasePart") then
        return head
    end
    return nil
end

local function getAimPart(char)
    if not char then return nil end
    return getHeadPart(char) or getRootPart(char)
end

local function isAlive(char)
    if not char or not char.Parent then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        return hum.Health > 0 and hum:GetState() ~= Enum.HumanoidStateType.Dead
    end
    return true
end

local function hpColor(ratio)
    ratio = math.clamp(ratio, 0, 1)
    if ratio > 0.5 then
        return Color3.fromRGB(80, 220, 120):Lerp(Color3.fromRGB(255, 210, 60), (1 - ratio) * 2)
    else
        return Color3.fromRGB(255, 210, 60):Lerp(Color3.fromRGB(255, 65, 85), (0.5 - ratio) * 2)
    end
end

local espFolder = make("Folder", { Name = "ESP" }, Gui)
local esp = {}

local function removeESP(plr)
    local e = esp[plr]
    if e then
        pcall(function() if e.hl then e.hl:Destroy() end end)
        pcall(function() if e.bb then e.bb:Destroy() end end)
        esp[plr] = nil
    end
end

local function clearAllESP()
    for plr in pairs(esp) do
        removeESP(plr)
    end
end

local function createESP(plr)
    local hl = make("Highlight", {
        FillTransparency = 0.65,
        OutlineTransparency = 0.05,
        DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
        Enabled = S.ESPHighlight,
    }, espFolder)

    local bb = make("BillboardGui", {
        Size = UDim2.fromOffset(170, 48),
        StudsOffset = Vector3.new(0, 3.2, 0),
        AlwaysOnTop = true,
        MaxDistance = 10000,
        Active = false,
    }, espFolder)

    local nameLabel = make("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        Position = UDim2.fromOffset(0, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = MOBILE and 12 or 13,
        TextColor3 = WHITE,
        TextStrokeTransparency = 0.2,
    }, bb)

    local infoLabel = make("TextLabel", {
        Size = UDim2.new(1, 0, 0, 14),
        Position = UDim2.fromOffset(0, 16),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = MOBILE and 11 or 12,
        TextColor3 = Color3.fromRGB(235, 235, 245),
        TextStrokeTransparency = 0.2,
    }, bb)

    local barBg = make("Frame", {
        Size = UDim2.new(0.75, 0, 0, 6),
        Position = UDim2.new(0.125, 0, 0, 33),
        BackgroundColor3 = Color3.fromRGB(20, 20, 28),
        BorderSizePixel = 0,
    }, bb)
    corner(barBg, UDim.new(1, 0))
    make("UIStroke", { Color = Color3.fromRGB(0, 0, 0), Thickness = 1, Transparency = 0.3 }, barBg)

    local barFill = make("Frame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.fromRGB(80, 220, 120),
        BorderSizePixel = 0,
    }, barBg)
    corner(barFill, UDim.new(1, 0))

    esp[plr] = {
        hl = hl,
        bb = bb,
        nameLabel = nameLabel,
        infoLabel = infoLabel,
        barFill = barFill,
    }
    return esp[plr]
end

local function teamColor(plr)
    if S.ESPTeam and plr.Team then
        return plr.TeamColor.Color
    end
    return Color3.fromRGB(255, 70, 110)
end

local function updateESP()
    if not S.ESP then
        if next(esp) ~= nil then clearAllESP() end
        return
    end

    if not Gui.Parent then
        for _, r in ipairs(guiRoots()) do
            if pcall(function() Gui.Parent = r end) and Gui.Parent == r then break end
        end
    end

    local myChar = LP.Character
    local myRoot = getRootPart(myChar)

    for plr in pairs(esp) do
        local c = plr.Character
        if not plr.Parent or not isEnemy(plr) or not isAlive(c) then
            removeESP(plr)
        end
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemy(plr) then
            local char = plr.Character
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            local anchor = getRootPart(char) or getAimPart(char)
            if char and anchor and isAlive(char) then
                local e = esp[plr] or createESP(plr)
                local color = teamColor(plr)

                if e.hl.Parent ~= espFolder then e.hl.Parent = espFolder end
                e.hl.Enabled = S.ESPHighlight
                e.hl.Adornee = S.ESPHighlight and char or nil
                e.hl.FillColor = color
                e.hl.OutlineColor = color

                if e.bb.Parent ~= espFolder then e.bb.Parent = espFolder end
                e.bb.Enabled = true
                e.bb.Adornee = anchor
                e.nameLabel.TextColor3 = color
                e.nameLabel.Text = plr.DisplayName

                local dist = myRoot and math.floor((myRoot.Position - anchor.Position).Magnitude) or 0
                if hum and hum.MaxHealth > 0 then
                    local ratio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
                    e.infoLabel.Text = ("%d HP | %d studs"):format(math.floor(hum.Health), dist)
                    e.barFill.Size = UDim2.fromScale(ratio, 1)
                    e.barFill.BackgroundColor3 = hpColor(ratio)
                else
                    e.infoLabel.Text = ("? HP | %d studs"):format(dist)
                    e.barFill.Size = UDim2.fromScale(1, 1)
                    e.barFill.BackgroundColor3 = color
                end
            else
                removeESP(plr)
            end
        else
            removeESP(plr)
        end
    end
end

local function setESP(on)
    S.ESP = on
    if not on then
        clearAllESP()
    else
        pcall(updateESP)
    end
end

track(Players.PlayerRemoving:Connect(removeESP))
track(RunService.RenderStepped:Connect(function()
    pcall(updateESP)
end))

local fov = make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundTransparency = 1,
    Visible = false,
    ZIndex = 0,
}, Gui)
corner(fov, UDim.new(1, 0))
make("UIStroke", { Color = WHITE, Thickness = 1.5, Transparency = 0.25 }, fov)

local function isVisible(part, char)
    if not S.WallCheck then return true end
    if not Camera then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { LP.Character, char, Camera }
    local origin = Camera.CFrame.Position
    local dir = part.Position - origin
    local hit = Workspace:Raycast(origin, dir, params)
    if hit == nil then return true end
    if char and hit:IsDescendantOf(char) then return true end
    if hit:IsA("BasePart") and (not hit.CanCollide or hit.Transparency >= 0.7) then
        return true
    end
    return false
end

local function getTarget(center)
    if not Camera then return nil end
    local bestPart, bestScore = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemy(plr) then
            local char = plr.Character
            if isAlive(char) then
                local part = getAimPart(char)
                if part then
                    local pos, onScreen = Camera:WorldToViewportPoint(part.Position)
                    if onScreen and pos.Z > 0 then
                        local screenDist = (Vector2.new(pos.X, pos.Y) - center).Magnitude
                        if screenDist <= S.FOV and isVisible(part, char) then
                            local score = screenDist + pos.Z * 0.05
                            if score < bestScore then
                                bestScore = score
                                bestPart = part
                            end
                        end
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

local function teleportBehindEnemy()
    local myChar = LP.Character
    local myRoot = getRootPart(myChar)
    if not myRoot then return false end

    local bestRoot = nil
    local bestDist = math.huge

    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemy(plr) then
            local char = plr.Character
            if isAlive(char) then
                local targetRoot = getRootPart(char)
                if targetRoot then
                    local d = (targetRoot.Position - myRoot.Position).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestRoot = targetRoot
                    end
                end
            end
        end
    end

    if not bestRoot then return false end

    local backPos = bestRoot.Position - (bestRoot.CFrame.LookVector * TELE_BACK_DIST) + Vector3.new(0, 0.5, 0)
    local lookAtEnemy = CFrame.lookAt(backPos, Vector3.new(bestRoot.Position.X, backPos.Y, bestRoot.Position.Z))

    myChar:PivotTo(lookAtEnemy)
    if Camera then
        local camOrigin = Camera.CFrame.Position
        local aimTarget = getAimPart(bestRoot.Parent)
        if aimTarget then
            Camera.CFrame = CFrame.lookAt(camOrigin, aimTarget.Position)
        end
    end
    return true
end

local function applyAimStep()
    Camera = Workspace.CurrentCamera
    if not Camera then return end

    local center = Camera.ViewportSize / 2
    fov.Position = UDim2.fromOffset(center.X, center.Y)
    fov.Size = UDim2.fromOffset(S.FOV * 2, S.FOV * 2)
    fov.Visible = S.Aimbot

    if not S.Aimbot then return end

    local aimPart = getTarget(center)
    if not aimPart then return end

    local origin = Camera.CFrame.Position
    local targetPos = aimPart.Position
    local lockedCFrame = CFrame.lookAt(origin, targetPos)

    if S.Strength >= 0.95 then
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
end

RunService:BindToRenderStep("MoeAim", Enum.RenderPriority.Last.Value - 1, function()
    pcall(applyAimStep)
end)

track(UIS.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.T then
        teleportBehindEnemy()
    end
end))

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

local function addButton(text, callback)
    local btn = make("TextButton", {
        Size = UDim2.new(1, -6, 0, ROW_H),
        BackgroundColor3 = Color3.fromRGB(75, 42, 92),
        AutoButtonColor = true,
        Text = text,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        LayoutOrder = nextOrder(),
    }, Content)
    corner(btn, UDim.new(0, 8))
    make("UIStroke", { Color = ACCENT, Thickness = 1, Transparency = 0.35 }, btn)
    btn.Activated:Connect(callback)
        btn.Activated:Connect(callback)
    return btn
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
addToggle("Khung Highlight", true, function(v) S.ESPHighlight = v end)
addToggle("Màu theo team địch", true, function(v) S.ESPTeam = v end)

addSection("Aimbot (ghim chặt đầu địch)")
addToggle("Bật Aimbot", false, function(v) S.Aimbot = v end)
addToggle("Tự bắn", false, function(v) S.AutoFire = v end)
addToggle("Team Check (bỏ đồng đội)", true, function(v) S.TeamCheck = v end)
addToggle("Wall Check", false, function(v) S.WallCheck = v end)
addSlider("FOV", 30, 500, S.FOV, function(v) return ("%d px"):format(v) end,
    function(v) S.FOV = math.floor(v) end)
addSlider("Lực aim (1.00 = ghim chặt)", 0.05, 1, S.Strength, function(v) return ("%.2f"):format(v) end,
    function(v) S.Strength = v end)

addSection("Dịch chuyển")
addButton("Tele ra sau địch [Phím T]", function()
    teleportBehindEnemy()
end)

local TeleQuickBtn = make("TextButton", {
    Size = UDim2.fromOffset(MOBILE and 68 or 60, MOBILE and 42 or 34),
    Position = UDim2.new(1, -90, 0.5, 40),
    BackgroundColor3 = Color3.fromRGB(165, 55, 130),
    Text = "TELE",
    Font = Enum.Font.GothamBold,
    TextSize = MOBILE and 13 or 12,
    TextColor3 = WHITE,
    AutoButtonColor = true,
}, Gui)
corner(TeleQuickBtn, UDim.new(0, 10))
make("UIStroke", { Color = WHITE, Thickness = 1.5, Transparency = 0.25 }, TeleQuickBtn)
makeDraggable(TeleQuickBtn, TeleQuickBtn, function()
    teleportBehindEnemy()
end)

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

print("[MoeHeHe] v5 loaded, parent = " .. tostring(Gui.Parent))

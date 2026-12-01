-- Blox Fruits Lua Hub (Luau / Roblox Executor)
-- Tính năng:
-- 1. Menu GUI có thể kéo thả, thu nhỏ (Minimize / Toggle Key), chia tab (Main, Teleport, Fruit, Fix Lag, Misc).
-- 2. Auto Farm: bay lơ lửng phía trên mục tiêu (mặc định +14 studs), nhìn xuống mục tiêu, giữ vị trí ổn định, tự trang bị vũ khí.
-- 3. Island Teleport Menu: chọn đảo theo danh sách + ô tìm kiếm, ưu tiên tọa độ quét từ Workspace, fallback cấu hình (đánh dấu chưa xác minh).
-- 4. Fix Lag: giảm đồ họa, tắt shadows/particles/trails/decals/post-effects, tùy chọn tắt 3D rendering khi cần tiết kiệm GPU.
-- 5. Auto Collect Fruit: quét trái ác quỷ rơi trong map, bay tới và kích hoạt nhặt (Touch / ClickDetector / ProximityPrompt).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")

local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

-- ============================================================================
-- 1. CẤU HÌNH TẬP TRUNG (TÁCH RÕ DỮ LIỆU CHƯA XÁC MINH TRÊN BUILD HIỆN TẠI)
-- ============================================================================
local Config = {
    BuildTag = "UNVERIFIED_LIVE_BUILD", -- Đổi theo bản build/update bạn đã xác nhận
    Farm = {
        Enabled = false,
        HeightAboveTarget = 14,       -- Độ cao bay phía trên mục tiêu (studs)
        TweenSpeed = 240,             -- Tốc độ bay (studs/s)
        TargetNameFilter = "",        -- Lọc tên quái (để trống = quái gần nhất có Humanoid sống)
        AutoEquipWeapon = true,
        AutoClick = true,
        ClickInterval = 0.14,
        -- CHƯA XÁC MINH TRÊN BUILD HIỆN TẠI: điền hàm/remote của bạn nếu muốn tự nhận quest/attack riêng
        CustomAttackCallback = nil,
    },
    Fruit = {
        AutoCollect = false,
        TweenSpeed = 260,
        HoldOffsetY = 2,
    },
    FixLag = {
        Applied = false,
        Disable3DRendering = false,
        SavedLighting = nil,
        HiddenObjects = {},
    },
    Misc = {
        WalkOnWater = false,
        AntiAFK = true,
        ToggleKey = Enum.KeyCode.RightControl,
    },
    -- Tọa độ đảo mẫu (CHƯA XÁC MINH trên bản game hiện tại - script ưu tiên quét tự động từ Workspace)
    FallbackIslands = {
        { Name = "Starter Island (Unverified)", CFrame = CFrame.new(1050, 16, 1545), Verified = false },
        { Name = "Jungle (Unverified)", CFrame = CFrame.new(-1612, 37, 146), Verified = false },
        { Name = "Pirate Village (Unverified)", CFrame = CFrame.new(-1181, 4, 3803), Verified = false },
        { Name = "Desert (Unverified)", CFrame = CFrame.new(944, 7, 4373), Verified = false },
        { Name = "Frozen Village (Unverified)", CFrame = CFrame.new(1348, 87, -1329), Verified = false },
        { Name = "Marine Fortress (Unverified)", CFrame = CFrame.new(-4505, 21, 4260), Verified = false },
    }
}

-- ============================================================================
-- 2. HÀM TIỆN ÍCH & KIỂM TRA AN TOÀN (VALIDATION)
-- ============================================================================
local function getCharacterParts(char)
    if not char or not char.Parent then
        return nil, nil, nil
    end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not humanoid or not hrp or humanoid.Health <= 0 then
        return nil, nil, nil
    end
    return char, humanoid, hrp
end

local function isValidPart(part)
    return typeof(part) == "Instance" and part:IsA("BasePart") and part.Parent ~= nil
end

local function ensureBodyMover(hrp)
    if not isValidPart(hrp) then return nil end
    local bv = hrp:FindFirstChild("ZZP_HoverVelocity")
    if not bv then
        bv = Instance.new("BodyVelocity")
        bv.Name = "ZZP_HoverVelocity"
        bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
        bv.Velocity = Vector3.zero
        bv.Parent = hrp
    end
    return bv
end

local function clearBodyMover(hrp)
    if isValidPart(hrp) then
        local bv = hrp:FindFirstChild("ZZP_HoverVelocity")
        if bv then bv:Destroy() end
    end
end

local function setNoclip(char, enabled)
    if not char then return end
    for _, desc in ipairs(char:GetDescendants()) do
        if desc:IsA("BasePart") then
            desc.CanCollide = not enabled
        end
    end
end

-- Di chuyển mượt theo tốc độ cố định (studs/s), trả về true nếu tới đích
local ActiveTween = nil
local function flyToCFrame(targetCFrame, speed, stopCondition)
    local _, humanoid, hrp = getCharacterParts(LocalPlayer.Character)
    if not humanoid or not hrp then return false end

    if ActiveTween then
        ActiveTween:Cancel()
        ActiveTween = nil
    end

    local bv = ensureBodyMover(hrp)
    if bv then bv.Velocity = Vector3.zero end

    local distance = (hrp.Position - targetCFrame.Position).Magnitude
    if distance <= 3 then
        hrp.CFrame = targetCFrame
        return true
    end

    local duration = math.clamp(distance / math.max(speed, 20), 0.05, 12)
    local tweenInfo = TweenInfo.new(duration, Enum.EasingStyle.Linear)
    local tween = TweenService:Create(hrp, tweenInfo, { CFrame = targetCFrame })
    ActiveTween = tween

    local completed = false
    local conn
    conn = tween.Completed:Connect(function()
        completed = true
    end)

    tween:Play()
    while not completed do
        if stopCondition and stopCondition() then
            tween:Cancel()
            conn:Disconnect()
            ActiveTween = nil
            return false
        end
        local _, curHum, curHrp = getCharacterParts(LocalPlayer.Character)
        if not curHum or not curHrp then
            tween:Cancel()
            conn:Disconnect()
            ActiveTween = nil
            return false
        end
        setNoclip(LocalPlayer.Character, true)
        RunService.Heartbeat:Wait()
    end

    conn:Disconnect()
    ActiveTween = nil
    return true
end

-- ============================================================================
-- 3. HỆ THỐNG AUTO FARM TRÊN ĐẦU QUÁI (TRÁNH ĐÁNH CẬN CHIẾN / TẦM THẤP)
-- ============================================================================
local function findBestEnemy(nameFilter)
    local _, _, myHrp = getCharacterParts(LocalPlayer.Character)
    if not myHrp then return nil, nil end

    local enemiesFolder = workspace:FindFirstChild("Enemies")
    local searchRoots = enemiesFolder and { enemiesFolder } or { workspace }

    local bestModel = nil
    local bestRoot = nil
    local bestDist = math.huge
    local filterLower = string.lower(nameFilter or "")

    for _, root in ipairs(searchRoots) do
        for _, obj in ipairs(root:GetChildren()) do
            if obj:IsA("Model") and obj ~= LocalPlayer.Character then
                local hum = obj:FindFirstChildOfClass("Humanoid")
                local hrp = obj:FindFirstChild("HumanoidRootPart") or obj:FindFirstChild("Head")
                if hum and hrp and hum.Health > 0 then
                    local nameMatch = (filterLower == "") or string.find(string.lower(obj.Name), filterLower, 1, true) ~= nil
                    if nameMatch then
                        local dist = (hrp.Position - myHrp.Position).Magnitude
                        if dist < bestDist then
                            bestDist = dist
                            bestModel = obj
                            bestRoot = hrp
                        end
                    end
                end
            end
        end
    end

    return bestModel, bestRoot
end

local function equipBestWeapon(char)
    if not Config.Farm.AutoEquipWeapon or not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local backpack = LocalPlayer:FindFirstChild("Backpack")
    if not hum or not backpack then return end

    -- Nếu đã cầm Tool rồi thì giữ nguyên
    if char:FindFirstChildOfClass("Tool") then return end

    for _, item in ipairs(backpack:GetChildren()) do
        if item:IsA("Tool") then
            hum:EquipTool(item)
            break
        end
    end
end

local lastClickTime = 0
local function performAttack(enemyModel, enemyRoot)
    if typeof(Config.Farm.CustomAttackCallback) == "function" then
        pcall(Config.Farm.CustomAttackCallback, enemyModel, enemyRoot)
    end
    if Config.Farm.AutoClick and (os.clock() - lastClickTime) >= Config.Farm.ClickInterval then
        lastClickTime = os.clock()
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 1)
            VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 1)
        end)
    end
end

-- Vòng lặp Auto Farm: bay lên trên đầu quái (+HeightAboveTarget) và hướng mặt xuống
RunService.Heartbeat:Connect(function()
    local char, hum, hrp = getCharacterParts(LocalPlayer.Character)
    if not Config.Farm.Enabled then
        if hrp then clearBodyMover(hrp) end
        return
    end
    if not char or not hum or not hrp then return end

    equipBestWeapon(char)
    setNoclip(char, true)
    local bv = ensureBodyMover(hrp)
    if bv then bv.Velocity = Vector3.zero end

    local enemyModel, enemyRoot = findBestEnemy(Config.Farm.TargetNameFilter)
    if not enemyModel or not isValidPart(enemyRoot) then
        return
    end

    -- Vị trí mục tiêu nằm ngay phía trên đầu quái theo trục Y
    local hoverPos = enemyRoot.Position + Vector3.new(0, math.max(Config.Farm.HeightAboveTarget, 6), 0)
    -- CFrame đặt tại hoverPos và nhìn thẳng xuống enemyRoot.Position
    local lookDownCFrame = CFrame.lookAt(hoverPos, enemyRoot.Position)

    local dist = (hrp.Position - hoverPos).Magnitude
    if dist > 4 then
        local stepAlpha = math.clamp((Config.Farm.TweenSpeed * RunService.Heartbeat:Wait()) / math.max(dist, 0.001), 0, 1)
        hrp.CFrame = hrp.CFrame:Lerp(lookDownCFrame, stepAlpha)
    else
        hrp.CFrame = lookDownCFrame
    end

    performAttack(enemyModel, enemyRoot)
end)

-- ============================================================================
-- 4. MENU CHỌN ĐẢO & BAY ĐẾN ĐẢO (ƯU TIÊN QUÉT TỪ WORKSPACE)
-- ============================================================================
local function collectIslandEntries()
    local entries = {}
    local seenNames = {}

    -- Thử lấy vị trí thật từ workspace._WorldOrigin.Locations nếu có
    local worldOrigin = workspace:FindFirstChild("_WorldOrigin")
    local locations = worldOrigin and worldOrigin:FindFirstChild("Locations")
    if locations then
        for _, loc in ipairs(locations:GetChildren()) do
            local cf = nil
            if loc:IsA("BasePart") then
                cf = loc.CFrame + Vector3.new(0, 15, 0)
            elseif loc:IsA("Model") then
                cf = loc:GetPivot() + Vector3.new(0, 15, 0)
            elseif loc:IsA("Attachment") then
                cf = loc.WorldCFrame + Vector3.new(0, 15, 0)
            end
            if cf and not seenNames[loc.Name] then
                seenNames[loc.Name] = true
                table.insert(entries, {
                    Name = loc.Name,
                    CFrame = cf,
                    Verified = true,
                    Source = "Workspace._WorldOrigin.Locations"
                })
            end
        end
    end

    -- Bổ sung danh sách fallback chưa xác minh nếu chưa có
    for _, item in ipairs(Config.FallbackIslands) do
        if not seenNames[item.Name] then
            seenNames[item.Name] = true
            table.insert(entries, {
                Name = item.Name,
                CFrame = item.CFrame,
                Verified = item.Verified or false,
                Source = "Config.FallbackIslands (Unverified)"
            })
        end
    end

    return entries
end

-- ============================================================================
-- 5. BAY NHẶT TRÁI ÁC QUỶ (AUTO COLLECT FRUIT)
-- ============================================================================
local function findSpawnedFruits()
    local fruits = {}

    local function inspectNode(obj)
        if not obj or not obj.Parent then return end
        local lowerName = string.lower(obj.Name)
        if string.find(lowerName, "fruit", 1, true) and obj:IsA("Tool") then
            local handle = obj:FindFirstChild("Handle")
            if isValidPart(handle) then
                table.insert(fruits, { Tool = obj, Part = handle })
            end
        elseif obj:IsA("BasePart") and string.find(lowerName, "fruit", 1, true) then
            table.insert(fruits, { Tool = obj.Parent, Part = obj })
        end
    end

    for _, child in ipairs(workspace:GetChildren()) do
        inspectNode(child)
    end

    local fruitsFolder = workspace:FindFirstChild("Fruits")
    if fruitsFolder then
        for _, child in ipairs(fruitsFolder:GetChildren()) do
            inspectNode(child)
        end
    end

    return fruits
end

local function triggerPickup(part, char, hrp)
    if not isValidPart(part) or not isValidPart(hrp) then return end

    -- Thử TouchInterest nếu có
    for _, desc in ipairs(part:GetDescendants()) do
        if desc:IsA("TouchTransmitter") and typeof(firetouchinterest) == "function" then
            pcall(firetouchinterest, hrp, part, 0)
            pcall(firetouchinterest, hrp, part, 1)
        elseif desc:IsA("ClickDetector") and typeof(fireclickdetector) == "function" then
            pcall(fireclickdetector, desc)
        elseif desc:IsA("ProximityPrompt") and typeof(fireproximityprompt) == "function" then
            pcall(fireproximityprompt, desc)
        end
    end
end

task.spawn(function()
    while true do
        task.wait(0.35)
        if Config.Fruit.AutoCollect then
            local char, hum, hrp = getCharacterParts(LocalPlayer.Character)
            if char and hum and hrp then
                local fruits = findSpawnedFruits()
                if #fruits > 0 then
                    local nearest = fruits[1]
                    local bestDist = (nearest.Part.Position - hrp.Position).Magnitude
                    for i = 2, #fruits do
                        local d = (fruits[i].Part.Position - hrp.Position).Magnitude
                        if d < bestDist then
                            bestDist = d
                            nearest = fruits[i]
                        end
                    end

                    if isValidPart(nearest.Part) then
                        local dest = CFrame.new(nearest.Part.Position + Vector3.new(0, Config.Fruit.HoldOffsetY, 0))
                        local arrived = flyToCFrame(dest, Config.Fruit.TweenSpeed, function()
                            return (not Config.Fruit.AutoCollect) or (not nearest.Part.Parent)
                        end)
                        if arrived and isValidPart(nearest.Part) then
                            hrp.CFrame = dest
                            triggerPickup(nearest.Part, char, hrp)
                        end
                    end
                end
            end
        end
    end
end)

-- ============================================================================
-- 6. FIX LAG SIÊU MẠNH
-- ============================================================================
local function applyUltraFixLag(enabled)
    Config.FixLag.Applied = enabled
    if enabled then
        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)

        if not Config.FixLag.SavedLighting then
            Config.FixLag.SavedLighting = {
                GlobalShadows = Lighting.GlobalShadows,
                FogEnd = Lighting.FogEnd,
                Brightness = Lighting.Brightness,
            }
        end
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 1e9

        for _, eff in ipairs(Lighting:GetChildren()) do
            if eff:IsA("PostEffect") or eff:IsA("Atmosphere") then
                eff.Enabled = false
            end
        end

        for _, obj in ipairs(workspace:GetDescendants()) do
            if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam") or obj:IsA("Fire") or obj:IsA("Smoke") or obj:IsA("Sparkles") then
                if obj.Enabled then
                    obj.Enabled = false
                    table.insert(Config.FixLag.HiddenObjects, obj)
                end
            elseif obj:IsA("Decal") or obj:IsA("Texture") then
                if obj.Transparency < 1 then
                    Config.FixLag.HiddenObjects[obj] = obj.Transparency
                    obj.Transparency = 1
                end
            elseif obj:IsA("BasePart") then
                obj.CastShadow = false
            end
        end

        if Config.FixLag.Disable3DRendering and typeof(RunService.Set3dRenderingEnabled) == "function" then
            pcall(RunService.Set3dRenderingEnabled, RunService, false)
        end
    else
        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic
        end)
        if Config.FixLag.SavedLighting then
            Lighting.GlobalShadows = Config.FixLag.SavedLighting.GlobalShadows
            Lighting.FogEnd = Config.FixLag.SavedLighting.FogEnd
            Lighting.Brightness = Config.FixLag.SavedLighting.Brightness
        end
        for _, eff in ipairs(Lighting:GetChildren()) do
            if eff:IsA("PostEffect") or eff:IsA("Atmosphere") then
                eff.Enabled = true
            end
        end
        for k, v in pairs(Config.FixLag.HiddenObjects) do
            if typeof(k) == "Instance" and k.Parent then
                if k:IsA("ParticleEmitter") or k:IsA("Trail") or k:IsA("Beam") or k:IsA("Fire") or k:IsA("Smoke") or k:IsA("Sparkles") then
                    k.Enabled = true
                elseif typeof(v) == "number" and (k:IsA("Decal") or k:IsA("Texture")) then
                    k.Transparency = v
                end
            end
        end
        table.clear(Config.FixLag.HiddenObjects)

        if typeof(RunService.Set3dRenderingEnabled) == "function" then
            pcall(RunService.Set3dRenderingEnabled, RunService, true)
        end
    end
end

-- ============================================================================
-- 7. TIỆN ÍCH BỔ SUNG (WALK ON WATER, ANTI-AFK, SERVER HOP)
-- ============================================================================
local WaterPart = Instance.new("Part")
WaterPart.Name = "ZZP_WalkOnWater"
WaterPart.Size = Vector3.new(120, 1, 120)
WaterPart.Anchored = true
WaterPart.Transparency = 1
WaterPart.CanCollide = false
WaterPart.Parent = workspace

RunService.Heartbeat:Connect(function()
    if Config.Misc.WalkOnWater then
        local _, _, hrp = getCharacterParts(LocalPlayer.Character)
        if hrp then
            WaterPart.CanCollide = true
            WaterPart.Position = Vector3.new(hrp.Position.X, -0.5, hrp.Position.Z)
        end
    else
        WaterPart.CanCollide = false
    end
end)

LocalPlayer.Idled:Connect(function()
    if Config.Misc.AntiAFK then
        local VirtualUser = game:GetService("VirtualUser")
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end)

-- ============================================================================
-- 8. GIAO DIỆN MENU CÓ THỂ THU NHỎ & KÉO THẢ
-- ============================================================================
local existingGui = LocalPlayer:FindFirstChild("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("ZZP_BloxFruitsHub")
if existingGui then existingGui:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "ZZP_BloxFruitsHub"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.

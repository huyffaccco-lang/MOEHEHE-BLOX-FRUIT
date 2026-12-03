local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local LP = Players.LocalPlayer
local Cam = Workspace.CurrentCamera
local Mouse = LP:GetMouse()

local State = { Lag = false, NoAnim = false, NoSkin = false, ESP = false, Aim = false, Fly = false }
local Target = nil -- Player được chỉ định
local conns = {}

-- ========== Helpers ==========
local function getRoot(p)
	local c = p and p.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function getLevel(p)
	local ok, v = pcall(function() return p.Data.Level.Value end)
	return ok and v or "?"
end

local function others()
	local t = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LP then table.insert(t, p) end
	end
	return t
end

-- ========== Siêu fix lag ==========
-- Xoá hẳn hiệu ứng (không chỉ tắt), bỏ texture/mesh texture, hạ vật liệu,
-- xử lý theo lô 400 object/lần để không đơ game lúc chạy.
local function lightenObject(o)
	if o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam") or o:IsA("Smoke")
		or o:IsA("Fire") or o:IsA("Sparkles") or o:IsA("Explosion")
		or o:IsA("PointLight") or o:IsA("SpotLight") or o:IsA("SurfaceLight")
		or o:IsA("Decal") or o:IsA("Texture") or o:IsA("SurfaceAppearance")
		or o:IsA("PostEffect") then
		o:Destroy()
	elseif o:IsA("MeshPart") then
		o.TextureID = ""
		o.RenderFidelity = Enum.RenderFidelity.Performance
		o.Material = Enum.Material.SmoothPlastic
		o.CastShadow = false
		o.Reflectance = 0
	elseif o:IsA("SpecialMesh") then
		o.TextureId = ""
	elseif o:IsA("BasePart") then
		o.Material = Enum.Material.SmoothPlastic
		o.CastShadow = false
		o.Reflectance = 0
	end
end

local lagGen = 0
local function setLag(on)
	lagGen += 1
	local myGen = lagGen
	if conns.lag then conns.lag:Disconnect() conns.lag = nil end
	if not on then return end -- phần đã xoá không khôi phục được, rejoin để lấy lại

	pcall(function() settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
	pcall(function() sethiddenproperty(Lighting, "Technology", Enum.Technology.Compatibility) end)
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 9e9
	Lighting.Brightness = 2
	for _, e in ipairs(Lighting:GetChildren()) do
		if e:IsA("PostEffect") or e:IsA("Atmosphere") or e:IsA("Sky") or e:IsA("Clouds") then
			e:Destroy()
		end
	end

	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		terrain.WaterWaveSize = 0
		terrain.WaterWaveSpeed = 0
		terrain.WaterReflectance = 0
		pcall(function() sethiddenproperty(terrain, "Decoration", false) end)
	end

	-- hiệu ứng skill mới sinh ra cũng bị xoá ngay
	conns.lag = Workspace.DescendantAdded:Connect(function(o)
		pcall(lightenObject, o)
	end)

	task.spawn(function()
		local n = 0
		for _, o in ipairs(Workspace:GetDescendants()) do
			if lagGen ~= myGen then return end -- bị tắt giữa chừng
			pcall(lightenObject, o)
			n += 1
			if n % 400 == 0 then task.wait() end
		end
		collectgarbage()
	end)
end

-- ========== Xoá skin ==========
local function stripSkin(char)
	for _, o in ipairs(char:GetChildren()) do
		if o:IsA("Accessory") or o:IsA("Shirt") or o:IsA("Pants") or o:IsA("ShirtGraphic") or o:IsA("BodyColors") then
			o:Destroy()
		end
	end
end

local function hookSkin(p)
	if p.Character then stripSkin(p.Character) end
	conns["skin" .. p.UserId] = p.CharacterAdded:Connect(function(c)
		task.wait(1)
		stripSkin(c)
	end)
end

local function setNoSkin(on)
	for k, c in pairs(conns) do
		if tostring(k):sub(1, 4) == "skin" then c:Disconnect() conns[k] = nil end
	end
	if on then
		for _, p in ipairs(Players:GetPlayers()) do hookSkin(p) end
		conns.skinJoin = Players.PlayerAdded:Connect(hookSkin)
	end
end

-- ========== Xoá hoạt ảnh ==========
local function setNoAnim(on)
	if conns.anim then conns.anim:Disconnect() conns.anim = nil end
	if on then
		conns.anim = RunService.Heartbeat:Connect(function()
			for _, p in ipairs(Players:GetPlayers()) do
				local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				local animator = hum and hum:FindFirstChildOfClass("Animator")
				if animator then
					for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do tr:Stop(0) end
				end
			end
		end)
	end
end

-- ========== ESP (tên hiển thị + level + khoảng cách) ==========
local espFolder = Instance.new("Folder")
espFolder.Name = "CC_ESP"

local function updateESP()
	local alive = {}
	local myRoot = getRoot(LP)
	for _, p in ipairs(others()) do
		local root = getRoot(p)
		if root then
			alive[p.UserId] = true
			local tag = espFolder:FindFirstChild("tag" .. p.UserId)
			if not tag then
				tag = Instance.new("BillboardGui")
				tag.Name = "tag" .. p.UserId
				tag.AlwaysOnTop = true
				tag.Size = UDim2.new(0, 160, 0, 40)
				tag.StudsOffset = Vector3.new(0, 3, 0)
				local l = Instance.new("TextLabel", tag)
				l.Name = "L"
				l.Size = UDim2.new(1, 0, 1, 0)
				l.BackgroundTransparency = 1
				l.TextColor3 = Color3.new(1, 1, 1)
				l.TextStrokeTransparency = 0
				l.TextScaled = true
				l.Font = Enum.Font.GothamBold
				tag.Parent = espFolder
			end
			tag.Adornee = root
			local dist = myRoot and math.floor((myRoot.Position - root.Position).Magnitude) or 0
			tag.L.Text = string.format("%s\nLv.%s | %dm", p.DisplayName, tostring(getLevel(p)), dist)

			local hl = espFolder:FindFirstChild("hl" .. p.UserId)
			if not hl then
				hl = Instance.new("Highlight")
				hl.Name = "hl" .. p.UserId
				hl.FillTransparency = 0.7
				hl.FillColor = Color3.fromRGB(255, 60, 60)
				hl.Parent = espFolder
			end
			hl.Adornee = p.Character
		end
	end
	for _, o in ipairs(espFolder:GetChildren()) do
		local id = tonumber(o.Name:match("%d+$"))
		if not alive[id] then o:Destroy() end
	end
end

local function setESP(on)
	if conns.esp then conns.esp:Disconnect() conns.esp = nil end
	espFolder:ClearAllChildren()
	if on then
		espFolder.Parent = CoreGui
		local last = 0
		conns.esp = RunService.RenderStepped:Connect(function()
			if os.clock() - last >= 0.25 then -- 4 lần/giây
				last = os.clock()
				pcall(updateESP)
			end
		end)
	end
end

-- ========== Silent aim ==========
-- Camera KHÔNG bị xoay. Khi game đọc Mouse.Hit / Mouse.Target, nó nhận vị trí
-- của mục tiêu. Hoạt động với skill đọc vị trí từ Mouse; skill nào lấy hướng
-- theo cách khác (raycast riêng, hướng camera) thì có thể không dính.
local silentPart = nil -- tính sẵn mỗi frame, hook chỉ trả về giá trị này

local function validPart(p)
	local c = p and p.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local root = c and c:FindFirstChild("HumanoidRootPart")
	if hum and root and hum.Health > 0 then return root end
end

local function pickSilentPart()
	if Target then return validPart(Target) end -- đã chỉ định thì chỉ nhắm người đó
	local best, bestD = nil, math.huge
	local m = UIS:GetMouseLocation()
	for _, p in ipairs(others()) do
		local root = validPart(p)
		if root then
			local sp, vis = Cam:WorldToViewportPoint(root.Position)
			if vis then
				local d = (Vector2.new(sp.X, sp.Y) - m).Magnitude
				if d < bestD then best, bestD = root, d end
			end
		end
	end
	return best
end

local hookInstalled = false
local function installHook()
	if hookInstalled then return true end
	if not (hookmetamethod and newcclosure and checkcaller) then return false end
	local oldIndex
	oldIndex = hookmetamethod(game, "__index", newcclosure(function(self, key)
		if State.Aim and silentPart and self == Mouse and not checkcaller() then
			if key == "Hit" then
				return CFrame.new(silentPart.Position)
			elseif key == "Target" then
				return silentPart
			end
		end
		return oldIndex(self, key)
	end))
	hookInstalled = true
	return true
end

local function setAim(on)
	if conns.aim then conns.aim:Disconnect() conns.aim = nil end
	silentPart = nil
	if on then
		if not installHook() then
			warn("[Aimbot] executor không hỗ trợ hookmetamethod/newcclosure/checkcaller")
			return false
		end
		conns.aim = RunService.RenderStepped:Connect(function()
			silentPart = pickSilentPart()
		end)
	end
end

-- ========== Bay đến người chơi chỉ định ==========
local function setFly(on)
	if conns.fly then conns.fly:Disconnect() conns.fly = nil end
	if on then
		if not Target then return false end
		conns.fly = RunService.Heartbeat:Connect(function(dt)
			local myRoot, tRoot = getRoot(LP), getRoot(Target)
			if not (myRoot and tRoot) then return end
			local goal = tRoot.CFrame * CFrame.new(0, 0, 4)
			local delta = goal.Position - myRoot.Position
			local step = math.min(delta.Magnitude, 150 * dt) -- 150 studs/giây
			if delta.Magnitude > 0.1 then
				myRoot.CFrame = CFrame.new(myRoot.Position + delta.Unit * step, tRoot.Position)
			end
			myRoot.AssemblyLinearVelocity = Vector3.zero
		end)
	end
end

-- ========== UI ==========
local gui = Instance.new("ScreenGui")
gui.Name = "CC_Menu"
gui.ResetOnSpawn = false
gui.Parent = CoreGui

local round = Instance.new("TextButton", gui)
round.Size = UDim2.new(0, 50, 0, 50)
round.Position = UDim2.new(0, 20, 0.4, 0)
round.Text = "CC"
round.Font = Enum.Font.GothamBold
round.TextSize = 18
round.TextColor3 = Color3.new(1, 1, 1)
round.BackgroundColor3 = Color3.fromRGB(120, 60, 200)
Instance.new("UICorner", round).CornerRadius = UDim.new(1, 0)

local frame = Instance.new("Frame", gui)
frame.Size = UDim2.new(0, 230, 0, 330)
frame.Position = UDim2.new(0, 80, 0.4, 0)
frame.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
frame.Visible = false
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)
local layout = Instance.new("UIListLayout", frame)
layout.Padding = UDim.new(0, 6)
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
Instance.new("UIPadding", frame).PaddingTop = UDim.new(0, 8)

round.MouseButton1Click:Connect(function() frame.Visible = not frame.Visible end)

-- kéo nút tròn
do
	local dragging, startPos, startInput
	round.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, startPos, startInput = true, round.Position, i.Position
		end
	end)
	UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - startInput
			round.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			frame.Position = UDim2.new(round.Position.X.Scale, round.Position.X.Offset + 60, round.Position.Y.Scale, round.Position.Y.Offset)
		end
	end)
	UIS.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
	end)
end

local function makeButton(text)
	local b = Instance.new("TextButton", frame)
	b.Size = UDim2.new(1, -16, 0, 34)
	b.Text = text
	b.Font = Enum.Font.Gotham
	b.TextSize = 14
	b.TextColor3 = Color3.new(1, 1, 1)
	b.BackgroundColor3 = Color3.fromRGB(55, 55, 75)
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
	return b
end

-- fn trả về false (hoặc lỗi) thì nút giữ nguyên trạng thái OFF
local function makeToggle(label, key, fn)
	local b = makeButton(label .. ": OFF")
	b.MouseButton1Click:Connect(function()
		local want = not State[key]
		local ok, res = pcall(fn, want)
		if not ok then warn("[" .. label .. "] lỗi: " .. tostring(res)) return end
		if res == false then return end
		State[key] = want
		b.Text = label .. (want and ": ON" or ": OFF")
		b.BackgroundColor3 = want and Color3.fromRGB(60, 160, 90) or Color3.fromRGB(55, 55, 75)
	end)
end

makeToggle("Siêu fix lag", "Lag", setLag)
makeToggle("Xoá hoạt ảnh", "NoAnim", setNoAnim)
makeToggle("Xoá skin", "NoSkin", setNoSkin)
makeToggle("ESP", "ESP", setESP)
makeToggle("Aimbot (silent)", "Aim", setAim)

-- chọn người chơi: bấm để chuyển sang người kế tiếp
local pick = makeButton("Target: (không có)")
pick.MouseButton1Click:Connect(function()
	local list = others()
	if #list == 0 then Target = nil pick.Text = "Target: (không có)" return end
	local idx = 0
	for i, p in ipairs(list) do if p == Target then idx = i end end
	Target = list[(idx % #list) + 1]
	pick.Text = "Target: " .. Target.DisplayName .. " Lv." .. tostring(getLevel(Target))
end)

local clear = makeButton("Bỏ chọn target")
clear.MouseButton1Click:Connect(function() Target = nil pick.Text = "Target: (không có)" end)

makeToggle("Bay đến target", "Fly", setFly)

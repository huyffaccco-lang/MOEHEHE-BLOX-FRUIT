
-- MOEHEHE X BLOX FRUITS V1
-- UI hỗ trợ Roblox Studio

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "MoeHeHeMenu"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 260, 0, 300)
frame.Position = UDim2.new(0.5, -130, 0.5, -150)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 18)
frame.Active = true
frame.Draggable = true
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 45)
title.BackgroundColor3 = Color3.fromRGB(180, 0, 0)
title.Text = "MOEHEHE X BLOX FRUITS"
title.TextColor3 = Color3.new(1, 1, 1)
title.TextSize = 16
title.Parent = frame

local function makeButton(name, y, callback)
    local button = Instance.new("TextButton")
    button.Size = UDim2.new(0.88, 0, 0, 38)
    button.Position = UDim2.new(0.06, 0, 0, y)
    button.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
    button.TextColor3 = Color3.new(1, 1, 1)
    button.Text = name
    button.TextSize = 14
    button.Parent = frame

    button.MouseButton1Click:Connect(callback)
    return button
end

local lowGraphics = false

makeButton("FPS BOOST: OFF", 60, function()
    lowGraphics = not lowGraphics

    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            obj.CastShadow = not lowGraphics
        elseif obj:IsA("ParticleEmitter") then
            obj.Enabled = not lowGraphics
        end
    end
end)

makeButton("AUTO FARM: HỖ TRỢ", 105, function()
    print("MoeHeHe: Farm support selected")
end)

makeButton("TELEPORT: ĐẢO", 150, function()
    print("MoeHeHe: Island selection")
end)

makeButton("FRUIT ALERT", 195, function()
    print("MoeHeHe: Fruit alert selected")
end)

makeButton("CLOSE MENU", 240, function()
    gui:Destroy()
end)

print("MOEHEHE X BLOX FRUITS LOADED")

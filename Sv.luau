-- Stateview Prison | Aimlock + Silent Aim + Spoofer
-- Keybinds: RightShift menu | E aimlock (toggle or hold) | R silent aim
-- Safe to re-execute: old hooks, connections and drawings are cleaned up first.

if getgenv().SV_RESTORE then pcall(getgenv().SV_RESTORE) end
if getgenv().SV_CONNS then
    for _, c in ipairs(getgenv().SV_CONNS) do pcall(function() c:Disconnect() end) end
end
if getgenv().SV_DRAW then pcall(getgenv().SV_DRAW) end
if getgenv().SV_LOCK then pcall(function() getgenv().SV_LOCK:Destroy() end) end

local Players     = game:GetService("Players")
local RunService  = game:GetService("RunService")
local UIS         = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui     = game:GetService("CoreGui")

local lp     = Players.LocalPlayer
local camera = workspace.CurrentCamera
local mouse  = lp:GetMouse()

local cfg = {
    aim = {
        enabled = false, keybind = Enum.KeyCode.E, hold = false,
        fov = 120, smooth = 0.22, part = "Head", maxDist = 600,
        teamCheck = true, wallCheck = true, predict = 0.12, circle = true,
    },
    silent = {
        enabled = false, keybind = Enum.KeyCode.R,
        fov = 160, part = "Head", maxDist = 600,
        teamCheck = true, wallCheck = false, predict = 0.12,
        raycast = false, muzzle = true, circle = true,
    },
    spoof = {
        name  = { enabled = false, value = "Officer" },
        title = { enabled = false, value = "[Warden]" },
        speed = { enabled = false, fake = 16 },
        tool  = { enabled = false, value = "M4A1" },
    },
    misc = { antiAfk = true },
}

local drawingObjs = {}
local conns = {}
local refreshers = {}
local toolOrigins = {}
local tagGui
getgenv().SV_CONNS = conns

local function addConn(c)
    conns[#conns + 1] = c
    return c
end

local function getChar()
    local c = lp.Character
    if not c then return end
    local h = c:FindFirstChildOfClass("Humanoid")
    if h and h.Health > 0 then return c end
end

local function pickPart(char, mode)
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if mode == "HumanoidRootPart" then return hrp end
    if mode == "Head" then return char:FindFirstChild("Head") or hrp end
    if mode == "Torso" then
        return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or hrp
    end
    local best, bestD
    for _, v in ipairs(char:GetChildren()) do
        if v:IsA("BasePart") then
            local d = (v.Position - camera.CFrame.Position).Magnitude
            if not bestD or d < bestD then best, bestD = v, d end
        end
    end
    return best or hrp
end

local function rayParams(char)
    local p = RaycastParams.new()
    local ok = pcall(function() p.FilterType = Enum.RaycastFilterType.Exclude end)
    if not ok then pcall(function() p.FilterType = Enum.RaycastFilterType.Blacklist end) end
    p.FilterDescendantsInstances = { char }
    return p
end

local function isVisible(part)
    local char = getChar()
    if not char then return false end
    local hit = workspace:Raycast(camera.CFrame.Position, part.Position - camera.CFrame.Position, rayParams(char))
    return hit ~= nil and hit.Instance:IsDescendantOf(part.Parent)
end

local function resolve(set, origin)
    if not getChar() then return end
    local best, bestScore
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= lp then
            local char = plr.Character
            local teamOk = (not set.teamCheck) or plr.Team == nil or plr.Team ~= lp.Team
            local h = char and char:FindFirstChildOfClass("Humanoid")
            if teamOk and h and h.Health > 0 then
                local part = pickPart(char, set.part)
                local hrp = char:FindFirstChild("HumanoidRootPart")
                if part and hrp and (hrp.Position - camera.CFrame.Position).Magnitude <= set.maxDist then
                    local sp, onScreen = camera:WorldToViewportPoint(part.Position)
                    if onScreen and sp.Z > 0 then
                        local off = (Vector2.new(sp.X, sp.Y) - origin).Magnitude
                        if off <= set.fov and ((not set.wallCheck) or isVisible(part)) then
                            if not bestScore or off < bestScore then
                                best, bestScore = part, off
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function predictPos(part, amount)
    if amount <= 0 then return part.Position end
    local hrp = part.Parent and part.Parent:FindFirstChild("HumanoidRootPart")
    if not hrp then return part.Position end
    local ping = 0.05
    pcall(function() ping = Players:GetNetworkPing() end)
    return part.Position + hrp.AssemblyLinearVelocity * ((ping + 0.02) * amount * 4)
end

-- drawing
local function newCircle(color)
    local ok, c = pcall(function()
        local cir = Drawing.new("Circle")
        cir.Thickness = 1.5
        cir.NumSides = 72
        cir.Filled = false
        cir.Color = color
        cir.Transparency = 0.85
        return cir
    end)
    if ok then
        drawingObjs[#drawingObjs + 1] = c
        return c
    end
end

local aimCircle    = newCircle(Color3.fromRGB(90, 200, 255))
local silentCircle = newCircle(Color3.fromRGB(255, 110, 180))

getgenv().SV_DRAW = function()
    for _, c in ipairs(drawingObjs) do
        pcall(function() c:Remove() end)
    end
    table.clear(drawingObjs)
end

addConn(RunService.RenderStepped:Connect(function()
    if camera ~= workspace.CurrentCamera then camera = workspace.CurrentCamera end
    local vp = camera.ViewportSize

    if aimCircle then
        aimCircle.Visible = cfg.aim.enabled and cfg.aim.circle
        aimCircle.Position = Vector2.new(vp.X / 2, vp.Y / 2)
        aimCircle.Radius = cfg.aim.fov
    end
    if silentCircle then
        silentCircle.Visible = cfg.silent.enabled and cfg.silent.circle
        silentCircle.Position = Vector2.new(mouse.X, mouse.Y)
        silentCircle.Radius = cfg.silent.fov
    end

    if not cfg.aim.enabled or not getChar() then return end
    local target = resolve(cfg.aim, Vector2.new(vp.X / 2, vp.Y / 2))
    if not target then return end

    local goal = CFrame.lookAt(camera.CFrame.Position, predictPos(target, cfg.aim.predict))
    if cfg.aim.smooth >= 0.95 then
        camera.CFrame = goal
    else
        camera.CFrame = camera.CFrame:Lerp(goal, 1 - cfg.aim.smooth)
    end
end))

-- hooks
local mt = getrawmetatable(game)
local oldIndex, oldNamecall = mt.__index, mt.__namecall
setreadonly(mt, false)

mt.__index = newcclosure(function(self, key)
    if not checkcaller() then
        if self == mouse and cfg.silent.enabled
            and (key == "Hit" or key == "Target" or key == "UnitRay") then
            local t = resolve(cfg.silent, Vector2.new(mouse.X, mouse.Y))
            if t then
                local pos = predictPos(t, cfg.silent.predict)
                if key == "Hit" then return pos end
                if key == "Target" then return t end
                if key == "UnitRay" then
                    return Ray.new(camera.CFrame.Position, (pos - camera.CFrame.Position).Unit * 2000)
                end
            end
        end
        if key == "WalkSpeed" and cfg.spoof.speed.enabled then
            local char = getChar()
            local h = char and char:FindFirstChildOfClass("Humanoid")
            if h and self == h then return cfg.spoof.speed.fake end
        end
    end
    return oldIndex(self, key)
end)

mt.__namecall = newcclosure(function(self, ...)
    local method = getnamecallmethod()
    if not checkcaller() and cfg.silent.enabled
        and (method == "Raycast" or method == "FindPartOnRayWithIgnoreList") then
        local args = { ... }
        local origin
        if method == "Raycast" then
            origin = args[1]
        else
            local r = args[1]
            origin = typeof(r) == "Ray" and r.Origin or nil
        end
        local myChar = getChar()
        local near = false
        if origin and myChar then
            local head = myChar:FindFirstChild("Head")
            local anchors = { camera.CFrame.Position }
            if head then anchors[2] = head.Position end
            for _, a in ipairs(anchors) do
                if (origin - a).Magnitude <= 20 then near = true break end
            end
        end
        if cfg.silent.raycast or (cfg.silent.muzzle and near) then
            local t = resolve(cfg.silent, Vector2.new(mouse.X, mouse.Y))
            if t then
                local from = camera.CFrame.Position
                local dir = (predictPos(t, cfg.silent.predict) - from).Unit * 2000
                if method == "Raycast" then
                    args[1] = from
                    args[2] = dir
                else
                    args[1] = Ray.new(from, dir)
                end
                return oldNamecall(self, table.unpack(args))
            end
        end
    end
    return oldNamecall(self, ...)
end)

setreadonly(mt, true)

getgenv().SV_RESTORE = function()
    local m = getrawmetatable(game)
    setreadonly(m, false)
    m.__index = oldIndex
    m.__namecall = oldNamecall
    setreadonly(m, true)
end

-- spoofers
local function rebuildTag()
    if tagGui then tagGui:Destroy() tagGui = nil end
    local char = getChar()
    local head = char and char:FindFirstChild("Head")
    if not head then return end

    local bg = Instance.new("BillboardGui")
    bg.Name = "SV_Tag"
    bg.Size = UDim2.fromScale(6, 1.4)
    bg.StudsOffset = Vector3.new(0, 2.4, 0)
    bg.AlwaysOnTop = true
    bg.MaxDistance = 120
    bg.Adornee = head
    bg.Parent = head

    local name = Instance.new("TextLabel")
    name.Size = UDim2.fromScale(1, 0.55)
    name.BackgroundTransparency = 1
    name.Font = Enum.Font.GothamBold
    name.TextSize = 15
    name.TextColor3 = Color3.fromRGB(255, 255, 255)
    name.TextStrokeTransparency = 0.3
    name.Text = cfg.spoof.name.value
    name.Visible = cfg.spoof.name.enabled
    name.Parent = bg

    local title = Instance.new("TextLabel")
    title.Position = UDim2.fromScale(0, 0.55)
    title.Size = UDim2.fromScale(1, 0.45)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.Gotham
    title.TextSize = 12
    title.TextColor3 = Color3.fromRGB(140, 220, 255)
    title.TextStrokeTransparency = 0.3
    title.Text = cfg.spoof.title.value
    title.Visible = cfg.spoof.title.enabled
    title.Parent = bg

    for _, v in ipairs(head:GetChildren()) do
        if v:IsA("BillboardGui") and v ~= bg then v.Enabled = false end
    end
    tagGui = bg
end

local function restoreTag()
    local char = getChar()
    local head = char and char:FindFirstChild("Head")
    if head then
        for _, v in ipairs(head:GetChildren()) do
            if v:IsA("BillboardGui") and v.Name ~= "SV_Tag" then v.Enabled = true end
        end
    end
    if tagGui then tagGui:Destroy() tagGui = nil end
end

local function refreshTag()
    if cfg.spoof.name.enabled or cfg.spoof.title.enabled then
        rebuildTag()
    else
        restoreTag()
    end
end

local function applyToolSpoof()
    local char = getChar()
    if not char then return end
    for _, tool in ipairs(char:GetChildren()) do
        if tool:IsA("Tool") then
            toolOrigins[tool] = toolOrigins[tool] or tool.Name
            tool.Name = cfg.spoof.tool.enabled and cfg.spoof.tool.value or toolOrigins[tool]
        end
    end
end

addConn(lp.CharacterAdded:Connect(function()
    task.wait(0.6)
    refreshTag()
    applyToolSpoof()
end))

addConn(lp.ChildAdded:Connect(function(c)
    if c:IsA("Tool") then task.wait(0.1) applyToolSpoof() end
end))

addConn(lp.Idled:Connect(function()
    if cfg.misc.antiAfk then
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end
end))

-- ui
local gui = Instance.new("ScreenGui")
gui.Name = "SV_LOCK"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = CoreGui
getgenv().SV_LOCK = gui

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(260, 430)
main.Position = UDim2.fromOffset(40, 90)
main.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 8)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(60, 60, 70)
stroke.Parent = main

local bar = Instance.new("Frame")
bar.Size = UDim2.new(1, 0, 0, 32)
bar.BackgroundColor3 = Color3.fromRGB(26, 26, 32)
bar.Parent = main
Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 8)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.fromScale(1, 1)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "  stateview | aim"
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 13
titleLbl.TextColor3 = Color3.fromRGB(230, 230, 240)
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = bar

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -16, 1, -44)
scroll.Position = UDim2.fromOffset(8, 38)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 3
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.Parent = main

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 5)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = scroll

do
    local dragging, start, origin
    bar.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            start = i.Position
            origin = main.Position
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement
            or i.UserInputType == Enum.UserInputType.Touch) then
            main.Position = origin + (i.Position - start)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

local function header(text)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 0, 20)
    l.BackgroundTransparency = 1
    l.Font = Enum.Font.GothamBold
    l.TextSize = 12
    l.TextColor3 = Color3.fromRGB(120, 190, 255)
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Text = text
    l.Parent = scroll
end

local function toggle(text, tbl, field, onChange)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 26)
    b.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
    b.BorderSizePixel = 0
    b.Font = Enum.Font.Gotham
    b.TextSize = 12
    b.TextColor3 = Color3.fromRGB(200, 200, 210)
    b.Parent = scroll
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)

    local function refresh()
        local on = tbl[field]
        b.Text = "  " .. text .. ": " .. (on and "ON" or "OFF")
        b.BackgroundColor3 = on and Color3.fromRGB(40, 90, 130) or Color3.fromRGB(32, 32, 40)
    end

    b.MouseButton1Click:Connect(function()
        tbl[field] = not tbl[field]
        refresh()
        if onChange then onChange(tbl[field]) end
    end)

    refresh()
    refreshers[#refreshers + 1] = refresh
end

local function slider(text, tbl, field, min, max)
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, 0, 0, 34)
    holder.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
    holder.BorderSizePixel = 0
    holder.Parent = scroll
    Instance.new("UICorner", holder).CornerRadius = UDim.new(0, 5)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -10, 0, 16)
    lbl.Position = UDim2.fromOffset(8, 2)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = Color3.fromRGB(190, 190, 200)
    lbl.Parent = holder

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -16, 0, 5)
    track.Position = UDim2.fromOffset(8, 24)
    track.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
    track.BorderSizePixel = 0
    track.Parent = holder
    Instance.new("UICorner", track).CornerRadius = UDim.new(0, 3)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.fromScale(0, 1)
    fill.BackgroundColor3 = Color3.fromRGB(70, 160, 230)
    fill.BorderSizePixel = 0
    fill.Parent = track
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 3)

    local function apply(v)
        v = math.clamp(v, min, max)
        tbl[field] = v
        fill.Size = UDim2.fromScale((v - min) / (max - min), 1)
        lbl.Text = text .. ": " .. (v % 1 == 0 and tostring(v) or string.format("%.2f", v))
    end
    apply(tbl[field])

    local dragging
    local function move(input)
        local rel = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
        apply(min + (max - min) * rel)
    end
    track.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            move(i)
        end
    end)
    UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement
            or i.UserInputType == Enum.UserInputType.Touch) then
            move(i)
        end
    end)
    UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1
            or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

local function box(text, tbl, field, placeholder, onChange)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, 0, 0, 34)
    f.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
    f.BorderSizePixel = 0
    f.Parent = scroll
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 5)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -10, 0, 14)
    lbl.Position = UDim2.fromOffset(8, 2)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = Color3.fromRGB(190, 190, 200)
    lbl.Text = text
    lbl.Parent = f

    local tb = Instance.new("TextBox")
    tb.Size = UDim2.new(1, -16, 0, 16)
    tb.Position = UDim2.fromOffset(8, 16)
    tb.BackgroundTransparency = 1
    tb.Font = Enum.Font.Gotham
    tb.TextSize = 12
    tb.TextXAlignment = Enum.TextXAlignment.Left
    tb.TextColor3 = Color3.fromRGB(240, 240, 250)
    tb.PlaceholderText = placeholder
    tb.Text = tbl[field]
    tb.ClearTextOnFocus = false
    tb.Parent = f

    tb.FocusLost:Connect(function()
        tbl[field] = tb.Text
        if onChange then onChange(tb.Text) end
    end)
end

local function cycle(text, tbl, field, options)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 26)
    b.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
    b.BorderSizePixel = 0
    b.Font = Enum.Font.Gotham
    b.TextSize = 12
    b.TextColor3 = Color3.fromRGB(200, 200, 210)
    b.Parent = scroll
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)

    local function refresh()
        b.Text = "  " .. text .. ": " .. tostring(tbl[field])
    end
    b.MouseButton1Click:Connect(function()
        local idx = table.find(options, tbl[field]) or 1
        tbl[field] = options[(idx % #options) + 1]
        refresh()
    end)
    refresh()
    refreshers[#refreshers + 1] = refresh
end

header("AIMLOCK")
toggle("Enabled", cfg.aim, "enabled")
toggle("Hold mode", cfg.aim, "hold")
slider("FOV", cfg.aim, "fov", 20, 400)
slider("Smooth", cfg.aim, "smooth", 0, 0.95)
slider("Max dist", cfg.aim, "maxDist", 50, 2000)
slider("Prediction", cfg.aim, "predict", 0, 1)
cycle("Part", cfg.aim, "part", { "Head", "HumanoidRoot

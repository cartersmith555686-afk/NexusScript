--[[
	Stateview Hub  —  v1.0.0
	A single-file, dependency-free hub for Stateview Prison (Roblox).

	Load it from any executor:
		loadstring(game:HttpGet("https://raw.githubusercontent.com/<you>/<repo>/main/StateviewHub.lua"))()

	Features
		• Aim     : aimlock (FOV, smoothing, prediction, wall/team checks), silent aim
		• Visuals : ESP boxes / names / health / distance / tracers, FOV ring, crosshair,
		            fullbright, no fog, hitbox expander, watermark
		• Prison  : auto taze, auto arrest, auto tool click, auto respawn, tool auto-equip
		• Move    : speed, jump, fly, noclip, infinite jump, anti-void, anti-AFK
		• Spoofer : walk-speed spoofer, display-name spoofer, wide hitbox
		• Config  : built-in presets + unlimited custom presets, JSON save file,
		            share codes (base64), import / export
		• Misc    : rejoin, server hop, panic key, keybind list, clean unload

	Keys
		Q             aimlock (hold or toggle, configurable)
		RightShift    panic (turn every toggle off)
		RightControl  show / hide the UI

	Everything is client-side. Nothing is written to the game server.
]]

local Hub = {}
Hub.Name = "Stateview Hub"
Hub.Version = "1.0.0"
Hub.CONFIG_FILE = "StateviewHub/config.json"
Hub.CONFIG_DIR = "StateviewHub"

--=====================================================================
-- 0.  Runtime shims
--=====================================================================
local function typeOf(v)
	if typeof then return typeof(v) end
	return type(v)
end

local getgenv_ = getgenv or function() return _G end
local ENV = getgenv_()
local DrawLib = ENV.Drawing or Drawing
local hasClipboard = type(setclipboard) == "function"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")
local okVu, VirtualUser = pcall(function() return game:GetService("VirtualUser") end)
if not okVu then VirtualUser = nil end
local LP = Players.LocalPlayer
local PlayerGui = LP:WaitForChild("PlayerGui")
local Camera = workspace.CurrentCamera
local Mouse = LP:GetMouse()

local Heartbeat = RunService.Heartbeat
local RenderStep = RunService.RenderStepped

--=====================================================================
-- 1.  Small utilities
--=====================================================================
local function clamp(x, a, b)
	if x < a then return a end
	if x > b then return b end
	return x
end

local function round(x, dp)
	local m = 10 ^ (dp or 0)
	return math.floor(x * m + 0.5) / m
end

local function niceNum(n)
	if n >= 1000 then return string.format("%.1fk", n / 1000) end
	return tostring(round(n))
end

local function vec(x, y)
	return Vector2.new(x, y)
end

--=====================================================================
-- 2.  JSON (encode / decode, no HttpService needed)
--=====================================================================
local JSON = {}

do
	local escapes = {
		['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
		['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
	}
	local function esc(c)
		return escapes[c] or string.format("\\u%04x", c:byte())
	end

	function JSON.encode(v)
		local t = type(v)
		if t == "nil" then
			return "null"
		elseif t == "boolean" then
			return v and "true" or "false"
		elseif t == "number" then
			if v ~= v or v == math.huge or v == -math.huge then return "null" end
			return tostring(round(v, 6))
		elseif t == "string" then
			return '"' .. v:gsub('[%c"\\]', esc) .. '"'
		elseif t == "table" then
			local n = #v
			local count = 0
			local isArray = true
			for k in pairs(v) do
				count = count + 1
				if type(k) ~= "number" then isArray = false end
			end
			if isArray and count == n then
				local out = {}
				for i = 1, n do out[i] = JSON.encode(v[i]) end
				return "[" .. table.concat(out, ",") .. "]"
			end
			local out = {}
			for k, val in pairs(v) do
				if type(k) == "string" and val ~= nil then
					out[#out + 1] = JSON.encode(k) .. ":" .. JSON.encode(val)
				end
			end
			return "{" .. table.concat(out, ",") .. "}"
		end
		return "null"
	end

	local pos
	local function skipWs(s)
		while true do
			local c = s:sub(pos, pos)
			if c == " " or c == "\n" or c == "\t" or c == "\r" then
				pos = pos + 1
			else
				return
			end
		end
	end

	local parseValue

	local function parseString(s)
		pos = pos + 1
		local buf = {}
		while true do
			local c = s:sub(pos, pos)
			if c == "" then error("unterminated string") end
			if c == '"' then
				pos = pos + 1
				break
			end
			if c == "\\" then
				local n = s:sub(pos + 1, pos + 1)
				if n == "n" then buf[#buf + 1] = "\n"
				elseif n == "t" then buf[#buf + 1] = "\t"
				elseif n == "r" then buf[#buf + 1] = "\r"
				elseif n == "b" then buf[#buf + 1] = "\b"
				elseif n == "f" then buf[#buf + 1] = "\f"
				elseif n == "u" then
					local hex = s:sub(pos + 2, pos + 5)
					local code = tonumber(hex, 16)
					if code then buf[#buf + 1] = utf8.char(code) end
					pos = pos + 4
				else
					buf[#buf + 1] = n
				end
				pos = pos + 2
			else
				buf[#buf + 1] = c
				pos = pos + 1
			end
		end
		return table.concat(buf)
	end

	function parseValue(s)
		skipWs(s)
		local c = s:sub(pos, pos)
		if c == "{" then
			pos = pos + 1
			local obj = {}
			skipWs(s)
			if s:sub(pos, pos) == "}" then
				pos = pos + 1
				return obj
			end
			while true do
				skipWs(s)
				local key = parseString(s)
				skipWs(s)
				if s:sub(pos, pos) == ":" then pos = pos + 1 end
				obj[key] = parseValue(s)
				skipWs(s)
				local d = s:sub(pos, pos)
				pos = pos + 1
				if d == "}" then return obj end
				if d ~= "," then error("bad object at " .. tostring(pos)) end
			end
		elseif c == "[" then
			pos = pos + 1
			local arr = {}
			skipWs(s)
			if s:sub(pos, pos) == "]" then
				pos = pos + 1
				return arr
			end
			while true do
				arr[#arr + 1] = parseValue(s)
				skipWs(s)
				local d = s:sub(pos, pos)
				pos = pos + 1
				if d == "]" then return arr end
				if d ~= "," then error("bad array at " .. tostring(pos)) end
			end
		elseif c == '"' then
			return parseString(s)
		elseif s:sub(pos, pos + 3) == "true" then
			pos = pos + 4
			return true
		elseif s:sub(pos, pos + 4) == "false" then
			pos = pos + 5
			return false
		elseif s:sub(pos, pos + 3) == "null" then
			pos = pos + 4
			return nil
		else
			local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
			if not num or num == "" then error("bad value at " .. tostring(pos)) end
			pos = pos + #num
			return tonumber(num)
		end
	end

	function JSON.decode(s)
		pos = 1
		local ok, result = pcall(parseValue, s)
		if not ok then return nil end
		return result
	end
end

--=====================================================================
-- 3.  Base64 (share codes)
--=====================================================================
local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_LOOKUP = {}
for i = 1, #B64_CHARS do
	B64_LOOKUP[B64_CHARS:sub(i, i)] = i - 1
end

local function b64encode(s)
	local out, i = {}, 1
	while i <= #s do
		local a = s:byte(i)
		local b = s:byte(i + 1)
		local c = s:byte(i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local c1 = math.floor(n / 262144) % 64
		local c2 = math.floor(n / 4096) % 64
		local c3 = math.floor(n / 64) % 64
		local c4 = n % 64
		out[#out + 1] = B64_CHARS:sub(c1 + 1, c1 + 1) .. B64_CHARS:sub(c2 + 1, c2 + 1)
		out[#out + 1] = b and B64_CHARS:sub(c3 + 1, c3 + 1) or "="
		out[#out + 1] = c and B64_CHARS:sub(c4 + 1, c4 + 1) or "="
		i = i + 3
	end
	return table.concat(out)
end

local function b64decode(s)
	s = s:gsub("[^" .. B64_CHARS .. "=]", "")
	local out, i = {}, 1
	while i <= #s do
		local v = 0
		for j = 0, 3 do
			local ch = s:sub(i + j, i + j)
			local d = B64_LOOKUP[ch]
			v = v * 64 + (d or 0)
		end
		local b1 = math.floor(v / 65536) % 256
		local b2 = math.floor(v / 256) % 256
		local b3 = v % 256
		out[#out + 1] = string.char(b1)
		if s:sub(i + 2, i + 2) ~= "=" then out[#out + 1] = string.char(b2) end
		if s:sub(i + 3, i + 3) ~= "=" then out[#out + 1] = string.char(b3) end
		i = i + 4
	end
	return table.concat(out)
end

--=====================================================================
-- 4.  Hub core: state, elements, events, notifications
--=====================================================================
Hub.Flags = {}
Hub.Elements = {}
Hub.Events = {}
Hub.Capture = nil

function Hub:On(event, fn)
	self.Events[event] = self.Events[event] or {}
	table.insert(self.Events[event], fn)
end

function Hub:Emit(event, ...)
	for _, fn in ipairs(self.Events[event] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then warn("[SVH] event " .. event .. ": " .. tostring(err)) end
	end
end

function Hub:Get(id)
	local el = self.Elements[id]
	if el then return el.value end
	return self.Flags[id]
end

function Hub:Set(id, value)
	local el = self.Elements[id]
	if el then
		el:Set(value)
	else
		self.Flags[id] = value
	end
end

-- One element == one persisted setting (toggle / slider / select / textbox / keybind)
local function newElement(id, kind, apply, display)
	local el = { id = id, kind = kind, apply = apply, display = display }
	local hub = Hub

	function el:Set(value, quiet)
		self.value = value
		hub.Flags[self.id] = value
		if self.apply then
			local ok, err = pcall(self.apply, value)
			if not ok then warn("[SVH] apply " .. tostring(self.id) .. ": " .. tostring(err)) end
		end
		if self.display then
			local ok, err = pcall(self.display, value)
			if not ok then warn("[SVH] display " .. tostring(self.id) .. ": " .. tostring(err)) end
		end
		if not quiet then hub:Emit("changed", self.id, value) end
	end

	hub.Elements[id] = el
	return el
end

Hub.newElement = newElement

--=====================================================================
-- 5.  Theme + UI toolkit (settings-panel style)
--=====================================================================
local Theme = {
	bg = Color3.fromRGB(12, 18, 30),
	panel = Color3.fromRGB(17, 25, 40),
	header = Color3.fromRGB(15, 22, 36),
	row = Color3.fromRGB(26, 36, 56),
	rowSoft = Color3.fromRGB(21, 30, 47),
	off = Color3.fromRGB(32, 43, 63),
	stroke = Color3.fromRGB(52, 70, 100),
	text = Color3.fromRGB(233, 239, 249),
	dim = Color3.fromRGB(138, 154, 176),
	accent = Color3.fromRGB(56, 132, 245),
	accentDark = Color3.fromRGB(34, 88, 176),
	good = Color3.fromRGB(72, 204, 128),
	bad = Color3.fromRGB(226, 84, 84),
}

local Desc = {
	["aim.enabled"] = "Snap your camera to the closest valid target.",
	["aim.key"] = "Key that toggles or holds aimlock.",
	["aim.mode"] = "How aimlock activates.",
	["aim.fov"] = "Cone in which targets are picked.",
	["aim.smooth"] = "How fast the camera turns.",
	["aim.pred"] = "Lead moving targets.",
	["aim.part"] = "Body part to aim at.",
	["aim.wall"] = "Ignore targets behind walls.",
	["aim.team"] = "Never target teammates.",
	["aim.visible"] = "Only lock targets on your screen.",
	["aim.fovcircle"] = "Draw the aim cone on screen.",
	["aim.tracer"] = "Line from crosshair to target.",
	["aim.silent"] = "Redirect hits without moving the camera.",
	["aim.sfov"] = "Cone for silent aim.",
	["aim.spart"] = "Body part silent aim snaps to.",
	["aim.smethod"] = "Which hook to install.",
	["esp.enabled"] = "Draw players through walls.",
	["esp.boxes"] = "Box around each player.",
	["esp.names"] = "Player name above the box.",
	["esp.health"] = "Health bar beside the box.",
	["esp.dist"] = "Distance in metres.",
	["esp.tracers"] = "Line from screen bottom.",
	["esp.teamcolor"] = "Use team colour for ESP.",
	["esp.highlight"] = "Coloured fill on the model.",
	["esp.maxdist"] = "Hide players farther than this.",
	["vis.fullbright"] = "Bright world, no dark corners.",
	["vis.nofog"] = "Clear fog for long sightlines.",
	["vis.fovenabled"] = "Override the game camera FOV.",
	["vis.fov"] = "Camera field of view.",
	["vis.crosshair"] = "Small circle in the centre.",
	["vis.watermark"] = "FPS and ping readout.",
	["vis.hitbox"] = "Touchable box on other players.",
	["vis.hitboxsize"] = "Size of the added box.",
	["prison.taze"] = "Press the taser when a target is near.",
	["prison.tazerange"] = "Distance to start tasing.",
	["prison.arrest"] = "Press cuffs when a target is near.",
	["prison.arrestrange"] = "Distance to start arresting.",
	["prison.autoclick"] = "Spam the equipped tool.",
	["prison.clickdelay"] = "Delay between tool presses.",
	["prison.autoequip"] = "Pull the needed tool from the backpack.",
	["prison.autorespawn"] = "Reload your character when dead.",
	["move.speed"] = "Set your walking speed.",
	["move.speedval"] = "Walk speed value.",
	["move.jump"] = "Set jump power.",
	["move.jumpval"] = "Jump power value.",
	["move.infJump"] = "Jump again in mid-air.",
	["move.fly"] = "WASD flight, Space up, LeftCtrl down.",
	["move.flyspeed"] = "Flight speed.",
	["move.noclip"] = "Walk through walls.",
	["move.antivoid"] = "Teleport back if you fall out.",
	["move.antiafk"] = "Click when the game idles you.",
	["spoof.speed"] = "Move with velocity, report normal WalkSpeed.",
	["spoof.real"] = "True movement speed.",
	["spoof.shown"] = "WalkSpeed the game sees.",
	["spoof.name"] = "Rename your character locally.",
	["spoof.fakename"] = "Name shown to your client.",
	["spoof.hitbox"] = "Bigger touch box on yourself.",
	["spoof.hitboxsize"] = "Size of your box.",
	["cfg.preset"] = "Built-in and saved presets.",
	["cfg.name"] = "Name for a new custom preset.",
	["cfg.code"] = "SVH1 share code.",
}

local Glyphs = {
	aim = "◎", esp = "▣", vis = "◉", prison = "⚡", move = "➤", spoof = "◈", cfg = "⌘", misc = "•",
}

local function glyphFor(id)
	if id == "aim.key" then return "⌨" end
	if id == "vis.crosshair" then return "＋" end
	if id == "vis.fullbright" then return "☀" end
	if id == "vis.hitbox" or id == "spoof.hitbox" then return "▥" end
	if id == "move.fly" then return "✈" end
	if id == "move.jump" or id == "move.infJump" then return "⇧" end
	if id == "vis.watermark" then return "▤" end
	local prefix = id:match("^(%a+)%.")
	return Glyphs[prefix] or "•"
end

local UI = { pages = {}, tabs = {} }
Hub.UI = UI

local function new(class, props, parent)
	local inst = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			inst[k] = v
		end
	end
	if parent then inst.Parent = parent end
	return inst
end
UI.new = new

local function textLabel(props)
	props = props or {}
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or Enum.Font.Gotham
	props.TextColor3 = props.TextColor3 or Theme.text
	props.TextSize = props.TextSize or 14
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	return props
end

local function round(frame, radius)
	new("UICorner", { CornerRadius = UDim.new(0, radius or 8), Parent = frame }, frame)
	return frame
end

local function outline(frame, transparency)
	new("UIStroke", {
		Color = Theme.stroke,
		Transparency = transparency or 0.55,
		Thickness = 1,
		Parent = frame,
	}, frame)
	return frame
end

function UI:Notify(msg, color, life)
	if not self.notifyArea then return end
	local frame = new("Frame", {
		Size = UDim2.new(0, 260, 0, 36),
		Position = UDim2.new(1, -272, 1, -40 - 40 * (#self.notifyArea:GetChildren() + 1)),
		BackgroundColor3 = Theme.panel,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Parent = self.notifyArea,
	}, self.notifyArea)
	round(frame, 8)
	outline(frame)
	new("Frame", {
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = color or Theme.accent,
		BorderSizePixel = 0,
		Parent = frame,
	}, frame)
	new("TextLabel", textLabel({
		Text = msg,
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = frame,
	}))
	local tween = TweenService:Create(frame, info, { BackgroundTransparency = 1 })
	tween:Play()
	task.delay(life or 3, function()
		local fade = TweenService:Create(frame, TweenInfo.new(0.25), { BackgroundTransparency = 1 })
		fade:Play()
		task.delay(0.3, function()
			if frame and frame.Parent then frame:Destroy() end
		end)
	end)
end

function UI:Init()
	local gui = new("ScreenGui", {
		Name = "StateviewHub",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 999,
	}, PlayerGui)

	local notify = new("Frame", {
		Size = UDim2.new(0, 320, 1, -20),
		Position = UDim2.new(1, -332, 0, 10),
		BackgroundTransparency = 1,
		Parent = gui,
	}, gui)

	local root = new("Frame", {
		Name = "Root",
		Size = UDim2.new(0, 640, 0, 540),
		Position = UDim2.new(0, 350, 0, 120),
		BackgroundColor3 = Theme.bg,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Active = true,
		Parent = gui,
	}, gui)
	round(root, 14)
	outline(root, 0.35)

	local title = new("TextLabel", textLabel({
		Text = "STATEVIEW HUB",
		Size = UDim2.new(1, -120, 0, 30),
		Position = UDim2.new(0, 20, 0, 12),
		TextSize = 22,
		Font = Enum.Font.GothamBold,
		Parent = root,
	}))

	new("TextLabel", textLabel({
		Text = "AIM  •  VISUALS  •  PRISON  •  CONFIG",
		Size = UDim2.new(1, -120, 0, 16),
		Position = UDim2.new(0, 22, 0, 40),
		TextSize = 10,
		TextColor3 = Theme.dim,
		Parent = root,
	}))

	local close = new("TextButton", textLabel({
		Name = "Close",
		Text = "✕",
		Size = UDim2.new(0, 28, 0, 28),
		Position = UDim2.new(1, -40, 0, 12),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Theme.row,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = root,
	}))
	round(close, 7)
	close.MouseButton1Click:Connect(function()
		root.Visible = false
	end)

	local tabBar = new("Frame", {
		Name = "TabBar",
		Size = UDim2.new(1, -24, 0, 36),
		Position = UDim2.new(0, 12, 0, 64),
		BackgroundColor3 = Theme.rowSoft,
		BorderSizePixel = 0,
		Parent = root,
	}, root)
	round(tabBar, 9)
	outline(tabBar, 0.6)

	local pageArea = new("Frame", {
		Name = "Pages",
		Size = UDim2.new(1, -24, 1, -146),
		Position = UDim2.new(0, 12, 0, 106),
		BackgroundTransparency = 1,
		Parent = root,
	}, root)

	local footer = new("Frame", {
		Size = UDim2.new(1, -24, 0, 30),
		Position = UDim2.new(0, 12, 1, -40),
		BackgroundTransparency = 1,
		Parent = root,
	}, root)
	new("TextLabel", textLabel({
		Text = "AUTOSAVE ON",
		Size = UDim2.new(0, 150, 1, 0),
		Position = UDim2.new(0, 4, 0, 0),
		TextSize = 10,
		TextColor3 = Theme.dim,
		Parent = footer,
	}))
	new("TextLabel", textLabel({
		Text = "Q aimlock  •  RightShift panic  •  RightCtrl hide",
		Size = UDim2.new(0, 320, 1, 0),
		Position = UDim2.new(0, 130, 0, 0),
		TextSize = 10,
		TextColor3 = Theme.dim,
		Parent = footer,
	}))

	local reset = new("TextButton", textLabel({
		Name = "footer.reset",
		Text = "↻  RESET TO DEFAULT",
		Size = UDim2.new(0, 170, 0, 26),
		Position = UDim2.new(1, -174, 0.5, -13),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Theme.row,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = footer,
	}))
	round(reset, 7)
	outline(reset, 0.6)
	reset.MouseButton1Click:Connect(function()
		Hub:ResetDefaults()
		self:Notify("Defaults restored", Theme.accent)
	end)

	self.gui, self.root, self.tabBar, self.pageArea = gui, root, tabBar, pageArea
	self.notifyArea = notify
	self.notify = notify

	-- dragging
	local dragging, dragStart, startOffset = false, nil, nil
	local header = title
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			dragStart = UIS:GetMouseLocation()
			startOffset = root.Position
		end
	end)
	header.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)
	UIS.InputChanged:Connect(function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = UIS:GetMouseLocation() - dragStart
			root.Position = UDim2.new(0, startOffset.X.Offset + delta.X, 0, startOffset.Y.Offset + delta.Y)
		end
	end)

	-- segmented tabs
	local names = { "Aim", "Visuals", "Prison", "Movement", "Spoofer", "Config", "Misc" }
	for index, name in ipairs(names) do
		local page = new("ScrollingFrame", {
			Name = name,
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(0, 0, 0, 0),
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.accentDark,
			Visible = index == 1,
			Parent = pageArea,
		})
		page._y = 4
		local segment = new("TextButton", textLabel({
			Name = name .. "Tab",
			Text = name:upper(),
			Size = UDim2.new(1 / #names, -2, 1, -6),
			Position = UDim2.new((index - 1) / #names, 1, 0, 3),
			BackgroundColor3 = index == 1 and Theme.accent or Theme.rowSoft,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = tabBar,
		}))
		round(segment, 7)

		local function select()
			for _, p in pairs(self.pages) do p.Visible = false end
			for _, b in pairs(self.tabs) do b.BackgroundColor3 = Theme.rowSoft end
			page.Visible = true
			segment.BackgroundColor3 = Theme.accent
		end
		segment.MouseButton1Click:Connect(select)
		self.pages[name] = page
		self.tabs[name] = segment
	end
end

function UI:Page(name)
	return self.pages[name]
end

local function advance(page, height)
	page._y = page._y + height
	page.CanvasSize = UDim2.new(0, 0, 0, page._y + 8)
end

function UI:Section(page, titleText)
	local frame = new("Frame", {
		Size = UDim2.new(1, -12, 0, 24),
		Position = UDim2.new(0, 6, 0, page._y),
		BackgroundTransparency = 1,
		Parent = page,
	}, page)
	new("TextLabel", textLabel({
		Text = titleText:upper(),
		Size = UDim2.new(1, 0, 1, 0),
		TextSize = 10,
		TextColor3 = Theme.accent,
		Font = Enum.Font.GothamBold,
		Parent = frame,
	}))
	new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = Theme.stroke,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Parent = frame,
	})
	advance(page, 28)
end

function UI:Label(page, text, color)
	local label = new("TextLabel", textLabel({
		Text = text,
		Size = UDim2.new(1, -16, 0, 18),
		Position = UDim2.new(0, 8, 0, page._y),
		TextSize = 10,
		TextColor3 = color or Theme.dim,
		TextWrapped = true,
		Parent = page,
	}))
	advance(page, 20)
	return label
end

-- shared row: icon chip, bold title, dim description, control on the right
function UI:Row(page, id, titleText, height)
	local h = height or 58
	local frame = new("Frame", {
		Name = id,
		Size = UDim2.new(1, -12, 0, h),
		Position = UDim2.new(0, 6, 0, page._y),
		BackgroundColor3 = Theme.row,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		Parent = page,
	}, page)
	round(frame, 9)
	outline(frame, 0.6)

	local iconBox = new("Frame", {
		Size = UDim2.new(0, 30, 0, 30),
		Position = UDim2.new(0, 12, 0.5, -15),
		BackgroundColor3 = Theme.rowSoft,
		BorderSizePixel = 0,
		Parent = frame,
	}, frame)
	round(iconBox, 7)
	new("TextLabel", textLabel({
		Text = glyphFor(id),
		Size = UDim2.new(1, 0, 1, 0),
		TextSize = 14,
		TextColor3 = Theme.accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = iconBox,
	}))

	new("TextLabel", textLabel({
		Text = titleText:upper(),
		Size = UDim2.new(1, -220, 0, 16),
		Position = UDim2.new(0, 52, 0, 10),
		TextSize = 11,
		Font = Enum.Font.GothamBold,
		Parent = frame,
	}))
	new("TextLabel", textLabel({
		Text = Desc[id] or "",
		Size = UDim2.new(1, -230, 0, 14),
		Position = UDim2.new(0, 52, 0, 27),
		TextSize = 10,
		TextColor3 = Theme.dim,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = frame,
	}))

	advance(page, h + 6)
	return frame
end

-- OFF / ON segmented control
local function segmented(parent, width, options, onPick)
	local holder = new("Frame", {
		Size = UDim2.new(0, width, 0, 24),
		Position = UDim2.new(1, -width - 12, 0.5, -12),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Parent = parent,
	}, parent)
	round(holder, 6)
	outline(holder, 0.7)

	local segments = {}
	for i, option in ipairs(options) do
		local button = new("TextButton", textLabel({
			Text = option,
			Size = UDim2.new(1 / #options, -2, 1, -4),
			Position = UDim2.new((i - 1) / #options, 1, 0, 2),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundColor3 = Theme.off,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Parent = holder,
		}))
		round(button, 5)
		button.MouseButton1Click:Connect(function()
			onPick(option)
		end)
		segments[option] = button
	end

	local function paint(active)
		for option, button in pairs(segments) do
			local on = option == active
			button.BackgroundColor3 = on and Theme.accent or Theme.off
			button.TextColor3 = on and Theme.text or Theme.dim
		end
	end

	return paint, holder
end

function UI:Button(page, id, text, callback)
	local btn = new("TextButton", textLabel({
		Name = id,
		Text = text:upper(),
		Size = UDim2.new(1, -12, 0, 30),
		Position = UDim2.new(0, 6, 0, page._y),
		BackgroundColor3 = Theme.rowSoft,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = page,
	}))
	round(btn, 8)
	outline(btn, 0.65)
	btn.MouseButton1Click:Connect(function()
		if callback then
			local ok, err = pcall(callback)
			if not ok then self:Notify(tostring(err), Theme.bad) end
		end
	end)
	local el = newElement(id, "button", nil, nil)
	el.default = nil
	advance(page, 36)
	return el
end

function UI:Toggle(page, id, text, default, callback, key)
	local row = self:Row(page, id, text, 58)
	local el

	local function onChange(value)
		el:Set(value)
	end
	local paint = segmented(row, 92, { "OFF", "ON" }, onChange)
	el = newElement(id, "toggle", callback, function(value)
		paint(value and "ON" or "OFF")
	end)
	el.default = default

	if key then
		local keyBtn = new("TextButton", textLabel({
			Name = id .. ".keybtn",
			Text = key,
			Size = UDim2.new(0, 40, 0, 22),
			Position = UDim2.new(1, -148, 0.5, -11),
			TextSize = 9,
			TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundColor3 = Theme.off,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Parent = row,
		}))
		round(keyBtn, 5)
		outline(keyBtn, 0.7)
		local keyEl = newElement(id .. ".key", "keybind", nil, function(value)
			keyBtn.Text = value
		end)
		keyEl.default = key
		keyEl:Set(key, true)
		keyBtn.MouseButton1Click:Connect(function()
			Hub.Capture = keyEl
			keyBtn.Text = "..."
			self:Notify("Press a key to bind", Theme.accent)
		end)
		Hub.KeyActions[#Hub.KeyActions + 1] = {
			keyEl = keyEl,
			run = function()
				if Hub.Capture then return end
				el:Set(not el.value)
			end,
		}
	end

	el:Set(default, true)
	return el
end

function UI:Slider(page, id, text, min, max, default, decimals, suffix, callback)
	local row = self:Row(page, id, text, 68)
	local valueLabel = new("TextLabel", textLabel({
		Text = "",
		Size = UDim2.new(0, 90, 0, 22),
		Position = UDim2.new(1, -102, 0, 8),
		TextSize = 11,
		TextColor3 = Theme.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = row,
	}))

	local track = new("Frame", {
		Name = id .. ".track",
		Size = UDim2.new(1, -64, 0, 4),
		Position = UDim2.new(0, 52, 0, 46),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Parent = row,
	})
	round(track, 2)
	local fill = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Theme.accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	round(fill, 2)
	local knob = new("Frame", {
		Size = UDim2.new(0, 8, 0, 8),
		Position = UDim2.new(0, 0, 0.5, -4),
		BackgroundColor3 = Theme.text,
		BorderSizePixel = 0,
		Parent = track,
	})
	round(knob, 4)

	local el
	local function paint(value)
		local alpha = (value - min) / math.max(max - min, 0.0001)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		knob.Position = UDim2.new(alpha, -4, 0.5, -4)
		valueLabel.Text = tostring(round(value, decimals or 0)) .. (suffix or "")
	end

	el = newElement(id, "slider", callback, paint)
	el.default = default
	el.min, el.max, el.decimals = min, max, decimals or 0

	local dragging = false
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
		end
	end)
	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)
	UIS.InputChanged:Connect(function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = input.Delta and input.Delta.X or 0
			local span = math.max(max - min, 0.0001)
			local step = span / 180
			local v = clamp((el.value or default) + delta * step, min, max)
			el:Set(round(v, decimals or 0))
		end
	end)

	el:Set(default, true)
	return el
end

function UI:TextBox(page, id, text, default, callback)
	local row = self:Row(page, id, text, 70)
	local box = new("TextBox", textLabel({
		Name = id .. ".box",
		Text = default or "",
		Size = UDim2.new(1, -64, 0, 24),
		Position = UDim2.new(0, 52, 0, 40),
		TextSize = 10,
		BackgroundColor3 = Theme.off,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		Parent = row,
	}))
	round(box, 6)
	outline(box, 0.7)

	local el = newElement(id, "textbox", callback, function(value)
		if box.Text ~= value then box.Text = value end
	end)
	el.default = default or ""
	box.FocusLost:Connect(function()
		el:Set(box.Text)
	end)
	el:Set(default or "", true)
	return el
end

function UI:Select(page, id, text, options, default, callback)
	local row = self:Row(page, id, text, 58)
	local el

	if #options <= 3 then
		local paint = segmented(row, 150, options, function(option)
			el:Set(option)
		end)
		el = newElement(id, "select", callback, paint)
		el.default = default
		el.options = {}
		for _, option in ipairs(options) do el.options[#el.options + 1] = option end
		function el:SetOptions(list)
			self.options = {}
			for _, option in ipairs(list) do self.options[#self.options + 1] = option end
		end
	else
		local btn = new("TextButton", textLabel({
			Name = id .. ".btn",
			Text = default,
			Size = UDim2.new(0, 150, 0, 24),
			Position = UDim2.new(1, -162, 0.5, -12),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundColor3 = Theme.off,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Parent = row,
		}))
		round(btn, 6)
		outline(btn, 0.7)
		new("TextLabel", textLabel({
			Text = "▾",
			Size = UDim2.new(0, 14, 0, 24),
			Position = UDim2.new(1, -176, 0.5, -12),
			TextSize = 10,
			TextColor3 = Theme.dim,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = row,
		}))

		el = newElement(id, "select", callback, function(value)
			btn.Text = tostring(value)
		end)
		el.default = default
		el.options = {}
		for _, option in ipairs(options) do el.options[#el.options + 1] = option end

		function el:SetOptions(list)
			self.options = {}
			for _, option in ipairs(list) do self.options[#self.options + 1] = option end
		end

		btn.MouseButton1Click:Connect(function()
			local list = el.options
			if #list == 0 then return end
			local current = 0
			for i, option in ipairs(list) do
				if option == el.value then current = i end
			end
			current = current % #list + 1
			el:Set(list[current])
		end)
	end

	el:Set(default, true)
	return el
end

function UI:Keybind(page, id, text, default, callback)
	local row = self:Row(page, id, text, 58)
	local btn = new("TextButton", textLabel({
		Name = id .. ".btn",
		Text = default,
		Size = UDim2.new(0, 100, 0, 24),
		Position = UDim2.new(1, -112, 0.5, -12),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Theme.off,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = row,
	}))
	round(btn, 6)
	outline(btn, 0.7)
	local el = newElement(id, "keybind", callback, function(value)
		btn.Text = value
	end)
	el.default = default
	btn.MouseButton1Click:Connect(function()
		Hub.Capture = el
		btn.Text = "..."
		self:Notify("Press a key to bind", Theme.accent)
	end)
	el:Set(default, true)
	return el
end

--=====================================================================
-- 6.  World helpers
--=====================================================================
local function getChar(player)
	if not player then return nil end
	return player.Character
end

local function getHum(player)
	local char = getChar(player)
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

local function getRoot(player)
	local char = getChar(player)
	if not char then return nil end
	return char:FindFirstChild("HumanoidRootPart")
end

local function getHead(player)
	local char = getChar(player)
	if not char then return nil end
	return char:FindFirstChild("Head")
end

local function alive(player)
	local hum = getHum(player)
	return hum ~= nil and hum.Health > 0
end

local function notify(msg, color)
	Hub.UI:Notify(msg, color, 3)
end

--=====================================================================
-- 7.  Aimlock + silent aim
--=====================================================================
local Aim = {
	Enabled = false,
	Mode = "Toggle",
	FOV = 120,
	Smooth = 18,
	Prediction = 0.1,
	Part = "Head",
	WallCheck = true,
	TeamCheck = true,
	VisibleOnly = true,
	ShowFOV = true,
	Tracer = true,
	Silent = false,
	SilentFOV = 180,
	SilentPart = "Head",
	SilentMethod = "Both",
	Key = "Q",
	_holding = false,
	_toggled = false,
	_target = nil,
	_part = nil,
}
Hub.Aim = Aim

function Aim:IsEnemy(player)
	if player == LP then return false end
	if not self.TeamCheck then return true end
	local myTeam = LP.Team
	local theirTeam = player.Team
	if myTeam == nil or theirTeam == nil then return true end
	return myTeam ~= theirTeam
end

function Aim:PickPart(player, partName)
	local char = getChar(player)
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end

	if partName == "Nearest" then
		local head = char:FindFirstChild("Head")
		local root = char:FindFirstChild("HumanoidRootPart")
		local camPos = Camera.CFrame.Position
		local best, bestDist = nil, math.huge
		for _, part in ipairs({ head, root }) do
			if part then
				local d = (part.Position - camPos).Magnitude
				if d < bestDist then
					best, bestDist = part, d
				end
			end
		end
		return best
	end

	local part = char:FindFirstChild(partName) or char:FindFirstChild("HumanoidRootPart")
	return part
end

local rayParams = nil
local function canSeeThrough(part)
	if not Aim.WallCheck then return true end
	if not workspace.Raycast then return true end
	local origin = Camera.CFrame.Position
	local delta = part.Position - origin
	if not rayParams then
		if not RaycastParams then return true end
		rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
	end
	local filter = {}
	if LP.Character then filter[#filter + 1] = LP.Character end
	if part.Parent then filter[#filter + 1] = part.Parent end
	rayParams.FilterDescendantsInstances = filter
	local hit = workspace:Raycast(origin, delta, rayParams)
	return hit == nil or hit.Instance == part
end

function Aim:FindTarget(fovDegrees, partName)
	local best, bestPart, bestScore = nil, nil, math.huge
	local camPos = Camera.CFrame.Position
	local look = Camera.CFrame.LookVector

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP and self:IsEnemy(player) and alive(player) then
			local part = self:PickPart(player, partName or self.Part)
			if part then
				local delta = part.Position - camPos
				if delta.Magnitude > 0.01 then
					local angle = math.deg(math.acos(clamp(look:Dot(delta.Unit), -1, 1)))
					local inside = fovDegrees >= 360 or angle <= fovDegrees
					if inside and canSeeThrough(part) then
						if self.VisibleOnly then
							local _, onScreen = Camera:WorldToViewportPoint(part.Position)
							inside = onScreen
						end
						if inside then
							local score = angle + delta.Magnitude * 0.001
							if score < bestScore then
								best, bestPart, bestScore = player, part, score
							end
						end
					end
				end
			end
		end
	end
	return best, bestPart
end

function Aim:Active()
	if not self.Enabled then return false end
	if self.Mode == "Always" then return true end
	if self.Mode == "Hold" then return self._holding end
	return self._toggled
end

-- FOV ring + tracer drawings
local ring, tracerLine
local function ensureAimDrawings()
	if not DrawLib then return nil end
	if not ring then
		ring = DrawLib.new("Circle")
		ring.Thickness = 1
		ring.Color = Theme.accent
		ring.NumSides = 60
		ring.Transparency = 0.35
		ring.Filled = false
	end
	if not tracerLine then
		tracerLine = DrawLib.new("Line")
		tracerLine.Thickness = 1
		tracerLine.Color = Theme.accent
		tracerLine.Transparency = 0.3
	end
	return ring, tracerLine
end

function Aim:Step(dt)
	if workspace.CurrentCamera ~= Camera then Camera = workspace.CurrentCamera end
	local cam = Camera
	local ringObj, lineObj = ensureAimDrawings()

	local active = self:Active()
	local target, part = nil, nil

	if self.Enabled or self.Silent then
		target, part = self:FindTarget(active and self.FOV or self.SilentFOV, active and self.Part or self.SilentPart)
	end

	self._target, self._part = target, part

	-- aimlock rotation
	if active and part then
		local pos = part.Position
		if self.Prediction > 0 then
			local vel = part.AssemblyLinearVelocity or part.Velocity
			if vel then pos = pos + vel * self.Prediction end
		end
		local goal = CFrame.lookAt(cam.CFrame.Position, pos)
		local alpha = 1 - math.exp(-self.Smooth * dt)
		cam.CFrame = cam.CFrame:Lerp(goal, clamp(alpha, 0, 1))
	end

	-- FOV ring
	if ringObj then
		local showRing = self.Enabled and self.ShowFOV
		ringObj.Visible = showRing
		if showRing then
			local viewport = cam.ViewportSize
			local halfFov = math.rad(self.FOV) / 2
			local halfCam = math.rad(cam.FieldOfView) / 2
			local radius = math.tan(halfFov) / math.tan(halfCam) * (viewport.Y / 2)
			ringObj.Center = vec(viewport.X / 2, viewport.Y / 2)
			ringObj.Radius = clamp(radius, 4, 4000)
		end
	end

	-- tracer
	if lineObj then
		if self.Tracer and part then
			local point, onScreen = cam:WorldToViewportPoint(part.Position)
			if onScreen then
				local viewport = cam.ViewportSize
				lineObj.From = vec(viewport.X / 2, viewport.Y / 2)
				lineObj.To = vec(point.X, point.Y)
				lineObj.Visible = true
			else
				lineObj.Visible = false
			end
		else
			lineObj.Visible = false
		end
	end
end

-- Silent aim: intercept Mouse.Hit / Mouse.Target / UnitRay and
-- Camera:ScreenPointToRay.  Both paths are hooked because executators
-- differ in whether method calls go through __index or __namecall.
function Aim:InstallHooks()
	if self._hooked then return end
	local ok, mt = pcall(getrawmetatable, game)
	if not ok or not mt then return end
	pcall(setreadonly, mt, false)

	local oldIndex = mt.__index
	local oldNamecall = mt.__namecall
	self._oldIndex, self._oldNamecall = oldIndex, oldNamecall

	local function silentPart()
		if not Aim.Silent then return nil end
		local _, part = Aim:FindTarget(Aim.SilentFOV, Aim.SilentPart)
		return part
	end

	mt.__index = function(self, key)
		local value = oldIndex and oldIndex(self, key)
		if self == Mouse then
			if key == "Hit" and Aim.Silent and Aim.SilentMethod ~= "Ray" then
				local part = silentPart()
				if part then return CFrame.lookAt(Camera.CFrame.Position, part.Position) end
			elseif key == "Target" and Aim.Silent and Aim.SilentMethod ~= "Ray" then
				local part = silentPart()
				if part then return part end
			elseif key == "UnitRay" and Aim.Silent and Aim.SilentMethod ~= "Ray" then
				local part = silentPart()
				if part then
					local origin = Camera.CFrame.Position
					return Ray.new(origin, (part.Position - origin).Unit)
				end
			end
		elseif self == Camera and (key == "ScreenPointToRay" or key == "ViewportPointToRay") and type(value) == "function" then
			return function(cam, x, y)
				if Aim.Silent and Aim.SilentMethod ~= "Mouse" then
					local part = silentPart()
					if part then
						local origin = cam.CFrame.Position
						return Ray.new(origin, (part.Position - origin).Unit)
					end
				end
				return value(cam, x, y)
			end
		end
		return value
	end

	if oldNamecall then
		mt.__namecall = function(self, ...)
			local method = getnamecallmethod and getnamecallmethod()
			if self == Camera and (method == "ScreenPointToRay" or method == "ViewportPointToRay")
				and Aim.Silent and Aim.SilentMethod ~= "Mouse" then
				local part = silentPart()
				if part then
					local origin = self.CFrame.Position
					return Ray.new(origin, (part.Position - origin).Unit)
				end
			end
			return oldNamecall(self, ...)
		end
	end

	self._hooked = true
end

--=====================================================================
-- 8.  ESP
--=====================================================================
local ESP = {
	Enabled = false,
	Boxes = true,
	Names = true,
	Health = true,
	Distance = true,
	Tracers = false,
	TeamColor = true,
	Highlight = false,
	MaxDistance = 800,
	TextSize = 14,
	_objects = {},
	_highlights = {},
}
Hub.ESP = ESP

local function espColor(player)
	if ESP.TeamColor and player.Team and player.Team.TeamColor then
		local c = player.Team.TeamColor.Color
		if c then return c end
	end
	return Theme.accent
end

local function makeDraw(kind)
	if not DrawLib then return nil end
	return DrawLib.new(kind)
end

function ESP:ObjectsFor(player)
	local set = self._objects[player]
	if set then return set end
	set = {}
	self._objects[player] = set
	return set
end

function ESP:DrawPlayer(player, myPos)
	local char = getChar(player)
	local hum = getHum(player)
	local head = getHead(player)
	local root = getRoot(player)
	if not (char and hum and head and root and hum.Health > 0) then
		self:Hide(player)
		return
	end

	local topPos = head.Position + Vector3.new(0, 0.55, 0)
	local bottomPos = root.Position - Vector3.new(0, 2.8, 0)
	local topScreen, topOn = Camera:WorldToViewportPoint(topPos)
	local bottomScreen, bottomOn = Camera:WorldToViewportPoint(bottomPos)
	local distance = (root.Position - myPos).Magnitude
	local visible = topOn and bottomOn and topScreen.Z > 0 and bottomScreen.Z > 0
		and distance <= self.MaxDistance

	local set = self:ObjectsFor(player)
	local color = espColor(player)

	local height = math.abs(bottomScreen.Y - topScreen.Y)
	local width = math.max(height * 0.52, 2)
	local x = topScreen.X - width / 2
	local y = topScreen.Y

	if self.Boxes then
		set.box = set.box or makeDraw("Square")
		if set.box then
			set.box.From = vec(x, y)
			set.box.To = vec(x + width, y + height)
			set.box.Color = color
			set.box.Thickness = 1
			set.box.Visible = visible
		end
	end

	if self.Health then
		set.health = set.health or makeDraw("Square")
		if set.health then
			local ratio = clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
			local barWidth = 2
			set.health.From = vec(x - barWidth - 2, y + height * (1 - ratio))
			set.health.To = vec(x - 2, y + height)
			set.health.Color = Color3.fromRGB(60, 220, 120)
			set.health.Filled = true
			set.health.Visible = visible
		end
	end

	if self.Names then
		set.name = set.name or makeDraw("Text")
		if set.name then
			set.name.Text = player.Name
			set.name.Size = self.TextSize
			set.name.Center = true
			set.name.Outline = true
			set.name.Color = color
			set.name.Position = vec(topScreen.X, y - self.TextSize - 2)
			set.name.Visible = visible
		end
	end

	if self.Distance then
		set.dist = set.dist or makeDraw("Text")
		if set.dist then
			set.dist.Text = niceNum(distance) .. "m"
			set.dist.Size = self.TextSize - 2
			set.dist.Center = true
			set.dist.Outline = true
			set.dist.Color = Theme.text
			set.dist.Position = vec(topScreen.X, y + height + 2)
			set.dist.Visible = visible
		end
	end

	if self.Tracers then
		set.tracer = set.tracer or makeDraw("Line")
		if set.tracer then
			local viewport = Camera.ViewportSize
			set.tracer.From = vec(viewport.X / 2, viewport.Y)
			set.tracer.To = vec(topScreen.X, y + height / 2)
			set.tracer.Thickness = 1
			set.tracer.Color = color
			set.tracer.Visible = visible
		end
	end

	if self.Highlight then
		local hl = self._highlights[player]
		if not hl or hl.Parent == nil then
			hl = Instance.new("Highlight")
			hl.Name = "SVH_Highlight"
			hl.FillColor = color
			hl.OutlineColor = color
			hl.FillTransparency = 0.6
			hl.OutlineTransparency = 0.2
			hl.Adornee = char
			hl.Parent = char
			self._highlights[player] = hl
		end
		hl.Enabled = visible
	end
end

function ESP:Hide(player)
	local set = self._objects[player]
	if set then
		for _, obj in pairs(set) do
			if obj and obj.Remove then obj:Remove() end
		end
		self._objects[player] = nil
	end
	local hl = self._highlights[player]
	if hl then
		if hl.Parent then hl:Destroy() end
		self._highlights[player] = nil
	end
end

function ESP:Cleanup()
	for player in pairs(self._objects) do
		self:Hide(player)
	end
	for player, hl in pairs(self._highlights) do
		if hl and hl.Parent then hl:Destroy() end
	end
	self._objects = {}
	self._highlights = {}
end

function ESP:Step(dt)
	if not self.Enabled then
		if self._wasEnabled then
			self:Cleanup()
			self._wasEnabled = false
		end
		return
	end
	self._wasEnabled = true

	local myRoot = getRoot(LP)
	local myPos = myRoot and myRoot.Position or Camera.CFrame.Position

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP then
			local ok, err = pcall(self.DrawPlayer, self, player, myPos)
			if not ok then warn("[SVH] ESP: " .. tostring(err)) end
		end
	end
end

--=====================================================================
-- 9.  Spoofer (walk speed / name / hitbox)
--=====================================================================
local Spoofer = {
	SpeedSpoof = false,
	RealSpeed = 32,
	ShownSpeed = 16,
	NameSpoof = false,
	FakeName = "Stateview",
	WideHitbox = false,
	HitboxSize = 6,
	_bv = nil,
	_hitbox = nil,
	_savedName = nil,
	_savedSize = nil,
}
Hub.Spoofer = Spoofer

function Spoofer:DropVelocity()
	if self._bv then
		if self._bv.Parent then self._bv:Destroy() end
		self._bv = nil
	end
end

function Spoofer:Step(dt)
	local char = getChar(LP)
	local root = getRoot(LP)
	local hum = getHum(LP)

	-- walk speed spoof: anti-cheat keeps reading WalkSpeed, we move with velocity
	if self.SpeedSpoof and root and hum then
		local bv = self._bv
		if not bv or bv.Parent ~= root then
			if bv and bv.Parent then bv:Destroy() end
			bv = Instance.new("BodyVelocity")
			bv.Name = "SVH_SpeedSpoof"
			bv.MaxForce = Vector3.new(100000, 100000, 100000)
			bv.P = 2000
			bv.Parent = root
			self._bv = bv
		end
		local dir = hum.MoveDirection
		bv.Velocity = Vector3.new(dir.X, 0, dir.Z) * self.RealSpeed
		hum.WalkSpeed = self.ShownSpeed
	elseif not self.SpeedSpoof then
		self:DropVelocity()
	end

	-- display name spoof (client-side)
	if self.NameSpoof and hum then
		if not self._savedName then
			self._savedName = hum.DisplayName or LP.Name
		end
		local ok = pcall(function()
			hum.DisplayName = self.FakeName
			LP.DisplayName = self.FakeName
		end)
		if not ok then end
	elseif not self.NameSpoof and self._savedName and hum then
		pcall(function()
			hum.DisplayName = self._savedName
			LP.DisplayName = self._savedName
		end)
		self._savedName = nil
	end

	-- wide hitbox
	if self.WideHitbox and root and char then
		local box = self._hitbox
		if not box or box.Parent ~= char then
			if box and box.Parent then box:Destroy() end
			box = Instance.new("Part")
			box.Name = "SVH_Hitbox"
			box.Anchored = false
			box.CanCollide = false
			box.Massless = true
			box.Transparency = 0.75
			box.Size = Vector3.new(self.HitboxSize, self.HitboxSize, self.HitboxSize)
			box.CFrame = root.CFrame
			box.Parent = char
			local weld = Instance.new("Weld")
			weld.Name = "SVH_HitboxWeld"
			weld.Part0 = root
			weld.Part1 = box
			weld.Parent = root
			self._hitbox = box
		end
		box.Size = Vector3.new(self.HitboxSize, self.HitboxSize, self.HitboxSize)
		box.CFrame = root.CFrame
	elseif not self.WideHitbox and self._hitbox then
		if self._hitbox.Parent then self._hitbox:Destroy() end
		self._hitbox = nil
	end
end

--=====================================================================
-- 10. Movement
--=====================================================================
local Move = {
	Speed = false,
	SpeedValue = 24,
	Jump = false,
	JumpPower = 60,
	Fly = false,
	FlySpeed = 60,
	Noclip = false,
	InfJump = false,
	AntiVoid = false,
	AntiAfk = false,
	_flyBV = nil,
	_flyGyro = nil,
	_savedPos = nil,
	_afkHooked = false,
	_infJumpHooked = false,
}
Hub.Move = Move

function Move:CleanupFly()
	if self._flyBV and self._flyBV.Parent then self._flyBV:Destroy() end
	if self._flyGyro and self._flyGyro.Parent then self._flyGyro:Destroy() end
	self._flyBV, self._flyGyro = nil, nil
end

function Move:Step(dt)
	local char = getChar(LP)
	local root = getRoot(LP)
	local hum = getHum(LP)

	if hum then
		if self.Speed and not Spoofer.SpeedSpoof then
			hum.WalkSpeed = self.SpeedValue
		elseif not self.Speed and hum.WalkSpeed ~= 16 then
			hum.WalkSpeed = 16
		end
		if self.Jump then
			pcall(function() hum.JumpPower = self.JumpPower end)
		end
	end

	if self.Fly and root then
		local bv = self._flyBV
		if not bv or bv.Parent ~= root then
			self:CleanupFly()
			bv = Instance.new("BodyVelocity")
			bv.Name = "SVH_Fly"
			bv.MaxForce = Vector3.new(100000, 100000, 100000)
			bv.P = 2000
			bv.Velocity = Vector3.new()
			bv.Parent = root
			local gyro = Instance.new("BodyGyro")
			gyro.Name = "SVH_FlyGyro"
			gyro.MaxTorque = Vector3.new(100000, 100000, 100000)
			gyro.P = 2000
			gyro.D = 50
			gyro.CFrame = Camera.CFrame
			gyro.Parent = root
			self._flyBV, self._flyGyro = bv, gyro
		else
			local look = Camera.CFrame.LookVector
			local right = Camera.CFrame.RightVector
			local dir = Vector3.new()
			if UIS:IsKeyDown(Enum.KeyCode.W) then dir = dir + look end
			if UIS:IsKeyDown(Enum.KeyCode.S) then dir = dir - look end
			if UIS:IsKeyDown(Enum.KeyCode.D) then dir = dir + right end
			if UIS:IsKeyDown(Enum.KeyCode.A) then dir = dir - right end
			if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
			if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
			if dir.Magnitude > 0 then dir = dir.Unit end
			bv.Velocity = dir * self.FlySpeed
			self._flyGyro.CFrame = Camera.CFrame
		end
	elseif not self.Fly then
		self:CleanupFly()
	end

	if self.Noclip and char then
		for _, part in ipairs(char:GetDescendants()) do
			if part:IsA("BasePart") then part.CanCollide = false end
		end
	end

	if self.AntiVoid and root then
		if not self._savedPos then
			self._savedPos = root.Position + Vector3.new(0, 3, 0)
		end
		if root.Position.Y < -30 then
			root.CFrame = CFrame.new(self._savedPos)
			if hum then hum:ChangeState(Enum.HumanoidStateType.Landed) end
			notify("Anti-void rescued you", Theme.good)
		end
	elseif not self.AntiVoid then
		self._savedPos = nil
	end

	if self.AntiAfk and not self._afkHooked then
		self._afkHooked = true
		LP.Idled:Connect(function()
			if not Move.AntiAfk or not VirtualUser then return end
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end

function Move:InstallInfJump()
	if self._infJumpHooked then return end
	self._infJumpHooked = true
	UIS.JumpRequest:Connect(function()
		if not Move.InfJump then return end
		local hum = getHum(LP)
		if hum then
			pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
		end
	end)
end

--=====================================================================
-- 11. Prison automation
--=====================================================================
local Prison = {
	AutoTaze = false,
	TazeRange = 30,
	AutoArrest = false,
	ArrestRange = 18,
	AutoClick = false,
	ClickDelay = 0.15,
	AutoRespawn = false,
	AutoEquip = true,
	_cooldowns = {},
}
Hub.Prison = Prison

local TAZE_NAMES = { "taser", "taze", "stun", "shock" }
local CUFF_NAMES = { "handcuff", "cuff", "arrest", "restrain" }

local function matches(toolName, patterns)
	local lower = string.lower(toolName)
	for _, pattern in ipairs(patterns) do
		if string.find(lower, pattern, 1, true) then return true end
	end
	return false
end

function Prison:FindTool(patterns)
	local char = getChar(LP)
	local equipped = nil
	local backpack = LP:FindFirstChild("Backpack")

	if char then
		for _, item in ipairs(char:GetChildren()) do
			if item:IsA("Tool") and matches(item.Name, patterns) then equipped = item end
		end
	end
	if equipped then return equipped, true end
	if backpack then
		for _, item in ipairs(backpack:GetChildren()) do
			if item:IsA("Tool") and matches(item.Name, patterns) then return item, false end
		end
	end
	return nil, false
end

function Prison:UseTool(patterns, key, delay)
	local now = os.clock()
	if (self._cooldowns[key] or 0) > now then return false end

	local tool, isEquipped = self:FindTool(patterns)
	if not tool then return false end
	if not isEquipped then
		if not self.AutoEquip then return false end
		local hum = getHum(LP)
		if not hum then return false end
		pcall(function() hum:EquipTool(tool) end)
		isEquipped = true
	end
	if isEquipped then
		pcall(function() tool:Activate() end)
		self._cooldowns[key] = now + (delay or 0.25)
		return true
	end
	return false
end

function Prison:NearestTarget(maxRange)
	local myRoot = getRoot(LP)
	if not myRoot then return nil end
	local best, bestDist = nil, maxRange

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP and Aim:IsEnemy(player) and alive(player) then
			local root = getRoot(player)
			if root then
				local dist = (root.Position - myRoot.Position).Magnitude
				if dist <= bestDist then
					best, bestDist = player, dist
				end
			end
		end
	end
	return best
end

function Prison:Step(dt)
	if self.AutoTaze then
		if self:NearestTarget(self.TazeRange) then
			self:UseTool(TAZE_NAMES, "taze", 0.35)
		end
	end

	if self.AutoArrest then
		if self:NearestTarget(self.ArrestRange) then
			self:UseTool(CUFF_NAMES, "cuff", 0.6)
		end
	end

	if self.AutoClick then
		local tool = nil
		local char = getChar(LP)
		if char then
			for _, item in ipairs(char:GetChildren()) do
				if item:IsA("Tool") then tool = item end
			end
		end
		if tool then
			self:UseTool({ string.lower(tool.Name) }, "click", self.ClickDelay)
		end
	end

	if self.AutoRespawn then
		local hum = getHum(LP)
		if hum and hum.Health <= 0 then
			if (self._cooldowns.respawn or 0) < os.clock() then
				self._cooldowns.respawn = os.clock() + 4
				pcall(function() LP:LoadCharacter() end)
			end
		end
	end
end

--=====================================================================
-- 12. Visuals
--=====================================================================
local Vis = {
	Fullbright = false,
	NoFog = false,
	FOVEnabled = false,
	FOV = 70,
	Crosshair = false,
	Watermark = true,
	Hitbox = false,
	HitboxSize = 4,
	_savedLighting = nil,
	_crosshair = nil,
	_watermark = nil,
	_hitboxes = {},
}
Hub.Vis = Vis

function Vis:ApplyLighting()
	if self.Fullbright then
		if not self._savedLighting then
			self._savedLighting = {
				Brightness = Lighting.Brightness,
				Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
				ClockTime = Lighting.ClockTime,
				FogEnd = Lighting.FogEnd,
				FogStart = Lighting.FogStart,
			}
		end
		Lighting.Brightness = 3
		Lighting.Ambient = Color3.fromRGB(180, 180, 180)
		Lighting.OutdoorAmbient = Color3.fromRGB(180, 180, 180)
		Lighting.ClockTime = 14
	elseif self._savedLighting then
		for key, value in pairs(self._savedLighting) do
			pcall(function() Lighting[key] = value end)
		end
		self._savedLighting = nil
	end

	if self.NoFog then
		Lighting.FogEnd = 100000
		Lighting.FogStart = 100000
	end
end

function Vis:UpdateCrosshair()
	if not self.Crosshair then
		if self._crosshair then
			self._crosshair.Visible = false
		end
		return
	end
	if not DrawLib then return end
	if not self._crosshair then
		self._crosshair = DrawLib.new("Circle")
		self._crosshair.Thickness = 1.5
		self._crosshair.NumSides = 24
		self._crosshair.Filled = false
		self._crosshair.Color = Theme.text
	end
	local viewport = Camera.ViewportSize
	self._crosshair.Center = vec(viewport.X / 2, viewport.Y / 2)
	self._crosshair.Radius = 5
	self._crosshair.Visible = true
end

function Vis:StepWatermark(fps, ping)
	if not self._watermark and Hub.UI.gui then
		self._watermark = new("TextLabel", textLabel({
			Text = "",
			Size = UDim2.new(0, 260, 0, 20),
			Position = UDim2.new(0, 12, 0, 10),
			TextSize = 12,
			TextColor3 = Theme.dim,
			Parent = Hub.UI.gui,
		}))
	end
	if not self._watermark then return end
	self._watermark.Visible = self.Watermark
	if self.Watermark then
		self._watermark.Text = string.format("%s v%s  |  %d fps  |  %d ms", Hub.Name, Hub.Version,
			math.floor(fps), math.floor(ping))
	end
end

function Vis:UpdateHitboxes()
	for player in pairs(self._hitboxes) do
		local char = getChar(player)
		if not char then
			local box = self._hitboxes[player]
			if box and box.Parent then box:Destroy() end
			self._hitboxes[player] = nil
		end
	end
	if not self.Hitbox then
		for player, box in pairs(self._hitboxes) do
			if box and box.Parent then box:Destroy() end
			self._hitboxes[player] = nil
		end
		return
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LP and alive(player) then
			local char = getChar(player)
			local root = getRoot(player)
			if char and root then
				local box = self._hitboxes[player]
				if not box or box.Parent ~= char then
					if box and box.Parent then box:Destroy() end
					box = Instance.new("Part")
					box.Name = "SVH_Hitbox"
					box.Anchored = true
					box.CanCollide = false
					box.Massless = true
					box.Transparency = 0.85
					box.Size = Vector3.new(self.HitboxSize, self.HitboxSize, self.HitboxSize)
					box.CFrame = root.CFrame
					box.Parent = char
					self._hitboxes[player] = box
				else
					box.Size = Vector3.new(self.HitboxSize, self.HitboxSize, self.HitboxSize)
					box.CFrame = root.CFrame
				end
			end
		end
	end
end

function Vis:Step()
	if self.FOVEnabled then
		if not self._camFOV then self._camFOV = Camera.FieldOfView end
		Camera.FieldOfView = self.FOV
	elseif self._camFOV then
		Camera.FieldOfView = self._camFOV
		self._camFOV = nil
	end
	self:UpdateCrosshair()
	self:UpdateHitboxes()
end

--=====================================================================
-- 13. Config: built-in presets, custom presets, share codes
--=====================================================================
local Config = {
	custom = {},
	lastPreset = nil,
}
Hub.Config = Config

Hub.BuiltinPresets = {
	Legit = {
		["aim.enabled"] = true,
		["aim.mode"] = "Toggle",
		["aim.fov"] = 70,
		["aim.smooth"] = 10,
		["aim.pred"] = 0.05,
		["aim.silent"] = false,
		["aim.visible"] = true,
		["aim.tracer"] = false,
		["esp.enabled"] = false,
		["vis.hitbox"] = false,
		["move.speed"] = false,
		["spoof.speed"] = false,
	},
	Rage = {
		["aim.enabled"] = true,
		["aim.mode"] = "Always",
		["aim.fov"] = 360,
		["aim.smooth"] = 40,
		["aim.wall"] = false,
		["aim.visible"] = false,
		["aim.silent"] = true,
		["aim.sfov"] = 360,
		["aim.smethod"] = "Both",
		["esp.enabled"] = true,
		["esp.boxes"] = true,
		["esp.health"] = true,
		["vis.hitbox"] = true,
		["vis.hitboxsize"] = 6,
		["move.speed"] = true,
		["move.speedval"] = 34,
		["prison.taze"] = true,
	},
	Guard = {
		["aim.enabled"] = true,
		["aim.fov"] = 120,
		["aim.team"] = true,
		["aim.part"] = "Head",
		["aim.smooth"] = 16,
		["esp.enabled"] = true,
		["esp.dist"] = true,
		["esp.teamcolor"] = true,
		["prison.taze"] = true,
		["prison.arrest"] = true,
		["prison.autoequip"] = true,
	},
	Prisoner = {
		["move.speed"] = true,
		["move.speedval"] = 26,
		["move.infJump"] = true,
		["move.antivoid"] = true,
		["esp.enabled"] = true,
		["esp.names"] = true,
		["aim.silent"] = false,
		["vis.nofog"] = true,
		["vis.fullbright"] = true,
	},
	Silent = {
		["aim.enabled"] = false,
		["aim.silent"] = true,
		["aim.sfov"] = 180,
		["aim.smethod"] = "Both",
		["esp.enabled"] = true,
		["vis.crosshair"] = true,
	},
}

function Hub:ResetDefaults()
	for _, el in pairs(self.Elements) do
		if el.kind ~= "button" and el.default ~= nil then
			el:Set(el.default)
		end
	end
end

function Config:Capture()
	local values = {}
	for id, el in pairs(Hub.Elements) do
		if el.kind ~= "button" and el.value ~= nil then
			values[id] = el.value
		end
	end
	return values
end

function Config:Apply(values, resetToDefaults)
	if resetToDefaults then Hub:ResetDefaults() end
	for id, value in pairs(values or {}) do
		local el = Hub.Elements[id]
		if el and el.kind ~= "button" then
			el:Set(value)
		end
	end
end

function Config:Names()
	local names = {}
	for name in pairs(Hub.BuiltinPresets) do names[#names + 1] = name end
	table.sort(names)
	for name in pairs(self.custom) do names[#names + 1] = name end
	return names
end

function Config:Load(name)
	local builtin = Hub.BuiltinPresets[name]
	if builtin then
		self:Apply(builtin, true)
		self.lastPreset = name
		return true, "Loaded preset: " .. name
	end
	local custom = self.custom[name]
	if custom then
		self:Apply(custom, true)
		self.lastPreset = name
		return true, "Loaded custom preset: " .. name
	end
	return false, "Preset not found: " .. tostring(name)
end

function Config:Save(name)
	name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then return false, "Preset needs a name" end
	self.custom[name] = self:Capture()
	self.lastPreset = name
	self:SaveFile()
	self:Refresh()
	return true, "Saved custom preset: " .. name
end

function Config:Delete(name)
	if not self.custom[name] then return false, "No custom preset: " .. tostring(name) end
	self.custom[name] = nil
	if self.lastPreset == name then self.lastPreset = nil end
	self:SaveFile()
	self:Refresh()
	return true, "Deleted preset: " .. name
end

function Config:Export(name)
	local values
	if name and self.custom[name] then
		values = self.custom[name]
	elseif name and Hub.BuiltinPresets[name] then
		values = Hub.BuiltinPresets[name]
	else
		values = self:Capture()
		name = name or "current"
	end
	local payload = JSON.encode({ name = name, values = values })
	return "SVH1:" .. b64encode(payload)
end

function Config:Import(code)
	code = tostring(code or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if code:sub(1, 5) == "SVH1:" then code = code:sub(6) end
	local raw = b64decode(code)
	local data = JSON.decode(raw)
	if type(data) ~= "table" or type(data.values) ~= "table" then
		return false, "Invalid share code"
	end
	local name = tostring(data.name or "Imported")
	self.custom[name] = data.values
	self.lastPreset = name
	self:Apply(data.values, true)
	self:SaveFile()
	self:Refresh()
	return true, name
end

function Config:SaveFile()
	if not writefile then return false end
	local data = {
		version = Hub.Version,
		presets = self.custom,
		lastPreset = self.lastPreset,
	}
	local encoded = JSON.encode(data)
	local ok = pcall(function()
		if makefolder then pcall(makefolder, Hub.CONFIG_DIR) end
		writefile(Hub.CONFIG_FILE, encoded)
	end)
	return ok
end

function Config:LoadFile()
	if not (isfile and isfile and isfile(Hub.CONFIG_FILE)) then return false end
	local ok, content = pcall(readfile, Hub.CONFIG_FILE)
	if not ok or type(content) ~= "string" then return false end
	local data = JSON.decode(content)
	if type(data) ~= "table" then return false end
	if type(data.presets) == "table" then
		for name, values in pairs(data.presets) do
			if type(values) == "table" then self.custom[name] = values end
		end
	end
	self.lastPreset = data.lastPreset
	if self.lastPreset and (self.custom[self.lastPreset] or Hub.BuiltinPresets[self.lastPreset]) then
		self:Load(self.lastPreset)
	end
	self:Refresh()
	return true
end

function Config:Refresh()
	if self.presetSelect then
		self.presetSelect:SetOptions(self:Names())
	end
end

--=====================================================================
-- 14. Misc actions + keyboard
--=====================================================================
Hub.KeyActions = {}

function Hub:ToggleUI()
	if not self.UI.root then return end
	self.UI.root.Visible = not self.UI.root.Visible
end

function Hub:Panic()
	for _, el in pairs(self.Elements) do
		if el.kind == "toggle" and el.value then
			el:Set(false)
		end
	end
	notify("Panic: everything off", Theme.bad)
end

function Hub:Rejoin()
	local ok, err = pcall(function()
		TeleportService:Teleport(game.PlaceId, LP)
	end)
	if ok then
		notify("Rejoining...", Theme.accent)
	else
		notify("Rejoin failed: " .. tostring(err), Theme.bad)
	end
end

function Hub:CopyJobId()
	local id = tostring(game.JobId or "")
	if hasClipboard then
		pcall(setclipboard, id)
		notify("Job ID copied", Theme.good)
	else
		notify("Job ID: " .. id, Theme.accent)
	end
	return id
end

function Hub:ServerHop()
	local ok, err = pcall(function()
		local url = string.format(
			"https://games.roblox.com/v1/games/%s/servers/Public?sortOrder=Asc&limit=100",
			tostring(game.PlaceId)
		)
		local body = game:HttpGet(url)
		local data = JSON.decode(body)
		if type(data) ~= "table" or type(data.data) ~= "table" then
			error("bad server list")
		end
		for _, server in ipairs(data.data) do
			if server.id and server.playing and server.maxPlayers
				and server.playing < server.maxPlayers and server.id ~= game.JobId then
				TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, LP)
				return
			end
		end
		error("no open server found")
	end)
	if ok then
		notify("Hopping server...", Theme.accent)
	else
		notify("Server hop failed: " .. tostring(err), Theme.bad)
	end
end

function Hub:Unload()
	for _, conn in ipairs(self._connections or {}) do
		pcall(function() conn:Disconnect() end)
	end
	self._connections = {}
	if self.UI.gui then self.UI.gui:Destroy() end
	ESP:Cleanup()
	Spoofer:DropVelocity()
	Move:CleanupFly()
	ENV.StateviewHub = nil
end

function Hub:HandleKey(key, pressed)
	if key == "RightShift" and pressed then self:Panic() end
	if key == "RightControl" and pressed then self:ToggleUI() end

	for _, entry in ipairs(self.KeyActions) do
		if entry.keyEl and entry.keyEl.value == key then
			if pressed and entry.run then entry.run() end
			if not pressed and entry.release then entry.release() end
		end
	end
end

function Hub:InstallInput()
	UIS.InputBegan:Connect(function(input)
		if Hub.Capture then
			local key = input.KeyCode and input.KeyCode.Name
			if key and key ~= "Unknown" then
				Hub.Capture:Set(key)
				Hub.Capture = nil
				notify("Bound to " .. key, Theme.good)
			end
			return
		end
		if input.KeyCode then
			self:HandleKey(input.KeyCode.Name, true)
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.KeyCode then
			self:HandleKey(input.KeyCode.Name, false)
		end
	end)
end

--=====================================================================
-- 15. Build the UI
--=====================================================================
function Hub:BuildUI()
	UI.HubTitle = self.Name .. "   v" .. self.Version
	UI:Init()

	-- ---------------------------------------------------------------- Aim
	local page = UI:Page("Aim")
	UI:Section(page, "Aimlock")
	UI:Toggle(page, "aim.enabled", "Aimlock", false, function(v) Aim.Enabled = v end)
	local aimKey = UI:Keybind(page, "aim.key", "Aim key", "Q")
	Aim.Key = "Q"
	Hub.KeyActions[#Hub.KeyActions + 1] = {
		keyEl = aimKey,
		run = function()
			if Aim.Mode == "Hold" then
				Aim._holding = true
			else
				Hub:Set("aim.enabled", not Hub:Get("aim.enabled"))
			end
		end,
		release = function()
			if Aim.Mode == "Hold" then Aim._holding = false end
		end,
	}
	Hub:On("changed", function(id, value)
		if id == "aim.key" then Aim.Key = value end
	end)

	UI:Select(page, "aim.mode", "Activation", { "Toggle", "Hold", "Always" }, "Toggle", function(v)
		Aim.Mode = v
	end)
	UI:Slider(page, "aim.fov", "Field of view", 10, 360, 120, 0, "°", function(v) Aim.FOV = v end)
	UI:Slider(page, "aim.smooth", "Smoothing", 1, 40, 18, 0, "", function(v) Aim.Smooth = v end)
	UI:Slider(page, "aim.pred", "Prediction", 0, 0.5, 0.1, 2, "s", function(v) Aim.Prediction = v end)
	UI:Select(page, "aim.part", "Aim part", { "Head", "HumanoidRootPart", "Nearest" }, "Head", function(v)
		Aim.Part = v
	end)
	UI:Toggle(page, "aim.wall", "Wall check", true, function(v) Aim.WallCheck = v end)
	UI:Toggle(page, "aim.team", "Team check", true, function(v) Aim.TeamCheck = v end)
	UI:Toggle(page, "aim.visible", "On-screen only", true, function(v) Aim.VisibleOnly = v end)
	UI:Toggle(page, "aim.fovcircle", "Show FOV ring", true, function(v) Aim.ShowFOV = v end)
	UI:Toggle(page, "aim.tracer", "Aim tracer", true, function(v) Aim.Tracer = v end)

	UI:Section(page, "Silent aim")
	UI:Label(page, "Redirects mouse hits to the closest target inside the silent FOV without moving your camera.")
	UI:Toggle(page, "aim.silent", "Silent aim", false, function(v) Aim.Silent = v end)
	UI:Slider(page, "aim.sfov", "Silent FOV", 10, 360, 180, 0, "°", function(v) Aim.SilentFOV = v end)
	UI:Select(page, "aim.spart", "Silent part", { "Head", "HumanoidRootPart", "Nearest" }, "Head", function(v)
		Aim.SilentPart = v
	end)
	UI:Select(page, "aim.smethod", "Hook method", { "Both", "Mouse", "Ray" }, "Both", function(v)
		Aim.SilentMethod = v
	end)

	-- ------------------------------------------------------------ Visuals
	page = UI:Page("Visuals")
	UI:Section(page, "Player ESP")
	UI:Toggle(page, "esp.enabled", "ESP", false, function(v) ESP.Enabled = v end)
	UI:Toggle(page, "esp.boxes", "Boxes", true, function(v) ESP.Boxes = v end)
	UI:Toggle(page, "esp.names", "Names", true, function(v) ESP.Names = v end)
	UI:Toggle(page, "esp.health", "Health bar", true, function(v) ESP.Health = v end)
	UI:Toggle(page, "esp.dist", "Distance", true, function(v) ESP.Distance = v end)
	UI:Toggle(page, "esp.tracers", "Tracers", false, function(v) ESP.Tracers = v end)
	UI:Toggle(page, "esp.teamcolor", "Team colors", true, function(v) ESP.TeamColor = v end)
	UI:Toggle(page, "esp.highlight", "Highlight fill", false, function(v) ESP.Highlight = v end)
	UI:Slider(page, "esp.maxdist", "Max distance", 50, 2000, 800, 0, "m", function(v) ESP.MaxDistance = v end)

	UI:Section(page, "World")
	UI:Toggle(page, "vis.fullbright", "Fullbright", false, function(v)
		Vis.Fullbright = v
		Vis:ApplyLighting()
	end)
	UI:Toggle(page, "vis.nofog", "No fog", false, function(v)
		Vis.NoFog = v
		Vis:ApplyLighting()
	end)
	UI:Toggle(page, "vis.fovenabled", "Camera FOV override", false, function(v) Vis.FOVEnabled = v end)
	UI:Slider(page, "vis.fov", "Camera FOV", 40, 120, 70, 0, "", function(v) Vis.FOV = v end)
	UI:Toggle(page, "vis.crosshair", "Crosshair", false, function(v) Vis.Crosshair = v end)
	UI:Toggle(page, "vis.watermark", "Watermark", true, function(v) Vis.Watermark = v end)

	UI:Section(page, "Hitbox expander")
	UI:Label(page, "Adds a touchable box on other players (useful for cuffs and tag objectives).")
	UI:Toggle(page, "vis.hitbox", "Expand hitboxes", false, function(v) Vis.Hitbox = v end)
	UI:Slider(page, "vis.hitboxsize", "Hitbox size", 1, 15, 4, 0, "", function(v) Vis.HitboxSize = v end)

	-- ------------------------------------------------------------- Prison
	page = UI:Page("Prison")
	UI:Section(page, "Tool automation")
	UI:Toggle(page, "prison.taze", "Auto taze", false, function(v) Prison.AutoTaze = v end)
	UI:Slider(page, "prison.tazerange", "Taze range", 5, 80, 30, 0, "m", function(v) Prison.TazeRange = v end)
	UI:Toggle(page, "prison.arrest", "Auto arrest", false, function(v) Prison.AutoArrest = v end)
	UI:Slider(page, "prison.arrestrange", "Arrest range", 5, 60, 18, 0, "m", function(v) Prison.ArrestRange = v end)
	UI:Toggle(page, "prison.autoclick", "Auto tool click", false, function(v) Prison.AutoClick = v end)
	UI:Slider(page, "prison.clickdelay", "Click delay", 0.05, 1, 0.15, 2, "s", function(v) Prison.ClickDelay = v end)
	UI:Toggle(page, "prison.autoequip", "Auto equip tool", true, function(v) Prison.AutoEquip = v end)
	UI:Toggle(page, "prison.autorespawn", "Auto respawn", false, function(v) Prison.AutoRespawn = v end)
	UI:Label(page, "Auto taze looks for a tool named Taser / Stun, auto arrest for Handcuff / Cuffs.")

	-- ----------------------------------------------------------- Movement
	page = UI:Page("Movement")
	UI:Section(page, "Character")
	UI:Toggle(page, "move.speed", "Speed", false, function(v) Move.Speed = v end)
	UI:Slider(page, "move.speedval", "Walk speed", 16, 200, 24, 0, "", function(v) Move.SpeedValue = v end)
	UI:Toggle(page, "move.jump", "Jump power", false, function(v) Move.Jump = v end)
	UI:Slider(page, "move.jumpval", "Jump power", 50, 300, 60, 0, "", function(v) Move.JumpPower = v end)
	UI:Toggle(page, "move.infJump", "Infinite jump", false, function(v) Move.InfJump = v end)
	UI:Toggle(page, "move.fly", "Fly", false, function(v) Move.Fly = v end)
	UI:Slider(page, "move.flyspeed", "Fly speed", 20, 300, 60, 0, "", function(v) Move.FlySpeed = v end)
	UI:Toggle(page, "move.noclip", "Noclip", false, function(v) Move.Noclip = v end)
	UI:Toggle(page, "move.antivoid", "Anti-void", false, function(v) Move.AntiVoid = v end)
	UI:Toggle(page, "move.antiafk", "Anti-AFK", false, function(v) Move.AntiAfk = v end)

	-- ------------------------------------------------------------ Spoofer
	page = UI:Page("Spoofer")
	UI:Section(page, "Speed spoofer")
	UI:Label(page, "Moves you with velocity while Humanoid.WalkSpeed stays at the shown value.")
	UI:Toggle(page, "spoof.speed", "Speed spoofer", false, function(v) Spoofer.SpeedSpoof = v end)
	UI:Slider(page, "spoof.real", "Real speed", 16, 200, 32, 0, "", function(v) Spoofer.RealSpeed = v end)
	UI:Slider(page, "spoof.shown", "Shown WalkSpeed", 8, 32, 16, 0, "", function(v) Spoofer.ShownSpeed = v end)

	UI:Section(page, "Identity")
	UI:Toggle(page, "spoof.name", "Display name spoofer", false, function(v) Spoofer.NameSpoof = v end)
	UI:TextBox(page, "spoof.fakename", "Fake name", "Stateview", function(v)
		Spoofer.FakeName = v
	end)

	UI:Section(page, "Hitbox")
	UI:Toggle(page, "spoof.hitbox", "Wide hitbox", false, function(v) Spoofer.WideHitbox = v end)
	UI:Slider(page, "spoof.hitboxsize", "Hitbox size", 2, 15, 6, 0, "", function(v) Spoofer.HitboxSize = v end)

	-- ------------------------------------------------------------- Config
	page = UI:Page("Config")
	UI:Section(page, "Presets")
	UI:Label(page, "Built-in: Legit, Rage, Guard, Prisoner, Silent. Custom presets are written to StateviewHub/config.json.")
	local presetSelect = UI:Select(page, "cfg.preset", "Preset", Config:Names(), "Legit")
	Config.presetSelect = presetSelect

	UI:Button(page, "cfg.load", "Load selected preset", function()
		local ok, msg = Config:Load(presetSelect.value)
		notify(msg, ok and Theme.good or Theme.bad)
	end)
	local nameBox = UI:TextBox(page, "cfg.name", "Preset name", "MyPreset")
	UI:Button(page, "cfg.save", "Save current settings as preset", function()
		local ok, msg = Config:Save(nameBox.value)
		notify(msg, ok and Theme.good or Theme.bad)
		if ok then presetSelect:Set(nameBox.value) end
	end)
	UI:Button(page, "cfg.delete", "Delete selected custom preset", function()
		local ok, msg = Config:Delete(presetSelect.value)
		notify(msg, ok and Theme.good or Theme.bad)
	end)
	UI:Button(page, "cfg.reset", "Reset everything to defaults", function()
		Hub:ResetDefaults()
		notify("Defaults restored", Theme.accent)
	end)

	UI:Section(page, "Share codes")
	UI:Label(page, "Export writes an SVH1: code to the box below (and your clipboard). Import accepts the same code.")
	local codeBox = UI:TextBox(page, "cfg.code", "Share code", "")
	UI:Button(page, "cfg.export", "Export selected preset", function()
		local code = Config:Export(presetSelect.value)
		codeBox:Set(code)
		if hasClipboard then pcall(setclipboard, code) end
		notify("Share code ready (" .. #code .. " chars)", Theme.good)
	end)
	UI:Button(page, "cfg.import", "Import code", function()
		local ok, result = Config:Import(codeBox.value)
		notify(ok and ("Imported: " .. tostring(result)) or tostring(result), ok and Theme.good or Theme.bad)
		if ok then presetSelect:Set(result) end
	end)

	-- --------------------------------------------------------------- Misc
	page = UI:Page("Misc")
	UI:Section(page, "Session")
	UI:Button(page, "misc.rejoin", "Rejoin server", function() Hub:Rejoin() end)
	UI:Button(page, "misc.hop", "Server hop", function() Hub:ServerHop() end)
	UI:Button(page, "misc.jobid", "Copy Job ID", function() Hub:CopyJobId() end)
	UI:Button(page, "misc.ui", "Show / hide UI (RightCtrl)", function() Hub:ToggleUI() end)
	UI:Button(page, "misc.panic", "Panic - turn everything off", function() Hub:Panic() end)
	UI:Button(page, "misc.unload", "Unload hub", function() Hub:Unload() end)

	UI:Section(page, "Keybinds")
	UI:Label(page, "Q  aimlock (hold or toggle, see Aim tab)")
	UI:Label(page, "RightShift  panic")
	UI:Label(page, "RightControl  show / hide UI")

	UI:Section(page, "About")
	UI:Label(page, self.Name .. " v" .. self.Version .. "  -  client-side only")
	UI:Label(page, "Presets path: " .. self.CONFIG_FILE)
end

--=====================================================================
-- 16. Boot
--=====================================================================
function Hub:Boot()
	self:BuildUI()
	Aim:InstallHooks()
	Move:InstallInfJump()
	self:InstallInput()
	self._connections = self._connections or {}

	local function track(conn)
		if conn then self._connections[#self._connections + 1] = conn end
		return conn
	end

	local smoothDt = 1 / 60
	local fps = 60
	local ping = 0
	local lastPing = 0

	track(RenderStep:Connect(function(dt)
		dt = math.max(dt or 0.016, 0.001)
		smoothDt = smoothDt * 0.9 + dt * 0.1
		fps = round(1 / smoothDt)

		Aim:Step(dt)
		ESP:Step(dt)
		Spoofer:Step(dt)
		Move:Step(dt)
		Prison:Step(dt)
		Vis:Step()

		local now = os.clock()
		if now - lastPing > 1 then
			lastPing = now
			local ok, value = pcall(function() return LP:GetNetworkPing() end)
			if ok and type(value) == "number" then ping = round(value * 1000) end
		end
		Vis:StepWatermark(fps, ping)
	end))

	track(LP.CharacterAdded:Connect(function()
		ESP:Cleanup()
		Spoofer:DropVelocity()
		Move:CleanupFly()
		Vis:UpdateHitboxes()
	end))

	Config:LoadFile()
	self:Emit("ready")
	notify(self.Name .. " v" .. self.Version .. " loaded", Theme.accent, 4)
end

Hub:Boot()
ENV.StateviewHub = Hub
_G.StateviewHub = Hub
return Hub

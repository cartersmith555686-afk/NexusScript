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
-- 5.  Theme + UI toolkit
--=====================================================================
local Theme = {
	bg = Color3.fromRGB(15, 15, 19),
	panel = Color3.fromRGB(23, 23, 29),
	row = Color3.fromRGB(31, 31, 39),
	text = Color3.fromRGB(236, 236, 246),
	dim = Color3.fromRGB(146, 146, 162),
	accent = Color3.fromRGB(122, 92, 255),
	accentDark = Color3.fromRGB(74, 54, 160),
	off = Color3.fromRGB(48, 48, 58),
	good = Color3.fromRGB(72, 204, 128),
	bad = Color3.fromRGB(226, 84, 84),
}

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

function UI:Notify(msg, color, life)
	if not self.notifyArea then return end
	local frame = new("Frame", {
		Size = UDim2.new(0, 250, 0, 34),
		Position = UDim2.new(1, -260, 1, -40 - 38 * (#self.notifyArea:GetChildren() + 1)),
		BackgroundColor3 = Theme.panel,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Parent = self.notifyArea,
	}, self.notifyArea)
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
		TextSize = 13,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = frame,
	}))

	local info = TweenInfo.new(0.35)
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
		Size = UDim2.new(0, 300, 1, -20),
		Position = UDim2.new(1, -320, 0, 10),
		BackgroundTransparency = 1,
		Parent = gui,
	}, gui)

	local root = new("Frame", {
		Name = "Root",
		Size = UDim2.new(0, 560, 0, 460),
		Position = UDim2.new(0, 340, 0, 140),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		Active = true,
		Parent = gui,
	}, gui)

	local corner = new("UICorner", { CornerRadius = UDim.new(0, 10), Parent = root }, root)
	corner = nil

	local titleBar = new("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = Theme.panel,
		BorderSizePixel = 0,
		Parent = root,
	}, root)
	new("UICorner", { CornerRadius = UDim.new(0, 10), Parent = titleBar }, titleBar)
	new("TextLabel", textLabel({
		Text = self.HubTitle or "Stateview Hub",
		Size = UDim2.new(1, -90, 1, 0),
		Position = UDim2.new(0, 14, 0, 0),
		TextSize = 15,
		Font = Enum.Font.GothamBold,
		Parent = titleBar,
	}))

	local close = new("TextButton", textLabel({
		Text = "×",
		Size = UDim2.new(0, 30, 0, 24),
		Position = UDim2.new(1, -38, 0, 7),
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Theme.off,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = titleBar,
	}))
	close.MouseButton1Click:Connect(function()
		root.Visible = false
	end)

	local tabBar = new("Frame", {
		Name = "TabBar",
		Size = UDim2.new(0, 118, 1, -64),
		Position = UDim2.new(0, 0, 0, 38),
		BackgroundColor3 = Theme.panel,
		BorderSizePixel = 0,
		Parent = root,
	}, root)

	local pageArea = new("Frame", {
		Name = "Pages",
		Size = UDim2.new(1, -118, 1, -64),
		Position = UDim2.new(0, 118, 0, 38),
		BackgroundTransparency = 1,
		Parent = root,
	}, root)

	local footer = new("Frame", {
		Size = UDim2.new(1, 0, 0, 26),
		Position = UDim2.new(0, 0, 1, -26),
		BackgroundColor3 = Theme.panel,
		BorderSizePixel = 0,
		Parent = root,
	}, root)
	new("TextLabel", textLabel({
		Text = "Q = aimlock   •   RightShift = panic   •   RightCtrl = UI",
		Size = UDim2.new(1, -14, 1, 0),
		Position = UDim2.new(0, 12, 0, 0),
		TextSize = 11,
		TextColor3 = Theme.dim,
		Parent = footer,
	}))

	self.gui, self.root, self.tabBar, self.pageArea = gui, root, tabBar, pageArea
	self.notifyArea = notify
	self.notify = notify

	-- dragging
	local dragging, dragStart, startOffset = false, nil, nil
	titleBar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			dragStart = UIS:GetMouseLocation()
			startOffset = root.Position
		end
	end)
	titleBar.InputEnded:Connect(function(input)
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

	-- tabs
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
		page._y = 10
		local tabBtn = new("TextButton", textLabel({
			Text = name,
			Size = UDim2.new(1, -12, 0, 28),
			Position = UDim2.new(0, 6, 0, 8 + (index - 1) * 32),
			BackgroundColor3 = index == 1 and Theme.row or Theme.panel,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			TextSize = 13,
			Parent = tabBar,
		}))
		new("UICorner", { CornerRadius = UDim.new(0, 6), Parent = tabBtn }, tabBtn)

		local function select()
			for _, p in pairs(self.pages) do p.Visible = false end
			for _, b in pairs(self.tabs) do b.BackgroundColor3 = Theme.panel end
			page.Visible = true
			tabBtn.BackgroundColor3 = Theme.row
		end
		tabBtn.MouseButton1Click:Connect(select)
		self.pages[name] = page
		self.tabs[name] = tabBtn
	end
end

function UI:Page(name)
	return self.pages[name]
end

local function advance(page, height)
	page._y = page._y + height
	page.CanvasSize = UDim2.new(0, 0, 0, page._y + 10)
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
		TextSize = 11,
		TextColor3 = Theme.accent,
		Font = Enum.Font.GothamBold,
		Parent = frame,
	}))
	new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = Theme.row,
		BorderSizePixel = 0,
		Parent = frame,
	})
	advance(page, 30)
end

function UI:Label(page, text, color)
	local label = new("TextLabel", textLabel({
		Text = text,
		Size = UDim2.new(1, -12, 0, 20),
		Position = UDim2.new(0, 8, 0, page._y),
		TextSize = 12,
		TextColor3 = color or Theme.dim,
		TextWrapped = true,
		Parent = page,
	}))
	advance(page, 22)
	return label
end

function UI:Button(page, id, text, callback)
	local btn = new("TextButton", textLabel({
		Name = id,
		Text = text,
		Size = UDim2.new(1, -12, 0, 26),
		Position = UDim2.new(0, 6, 0, page._y),
		BackgroundColor3 = Theme.row,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = page,
	}))
	new("UICorner", { CornerRadius = UDim.new(0, 6), Parent = btn }, btn)
	btn.MouseButton1Click:Connect(function()
		if callback then
			local ok, err = pcall(callback)
			if not ok then self:Notify(tostring(err), Theme.bad) end
		end
	end)
	local el = newElement(id, "button", nil, nil)
	el.default = nil
	advance(page, 32)
	return el
end

function UI:Toggle(page, id, text, default, callback, key)
	local row = new("Frame", {
		Name = id,
		Size = UDim2.new(1, -12, 0, 32),
		Position = UDim2.new(0, 6, 0, page._y),
		BackgroundTransparency = 1,
		Parent = page,
	}, page)
	new("TextLabel", textLabel({
		Text = text,
		Size = UDim2.new(1, -130, 1, 0),
		Position = UDim2.new(0, 6, 0, 0),
		TextSize = 13,
		Parent = row,
	}))

	local btn = new("TextButton", textLabel({
		Name = id .. ".btn",
		Text = "OFF",
		Size = UDim2.new(0, 48, 0, 22),
		Position = UDim2.new(1, -54, 0.5, -11),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Theme.off,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Parent = row,
	}))
	new("UICorner", { CornerRadius = UDim.new(0, 5), Parent = btn }, btn)

	local el = newElement(id, "toggle", callback, function(value)
		btn.Text = value and "ON" or "OFF"
		btn.BackgroundColor3 = value and Theme.accent or Theme.off
	end)
	el.default = default

	btn.MouseButton1Click:Connect(function()
		el:Set(not el.value)
	end)

	if key then
		local keyBtn = new("TextButton", textLabel({
			Name = id .. ".keybtn",
			Text = key,
			Size = UDim2.new(0, 40, 0, 22),
			Position = UDim2.new(1, -102, 0.5, -11),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundColor3 = Theme.row,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Parent = row,
		}))
		new("UICorner", { CornerRadius = UDim.new(0, 5), Parent = keyBtn }, keyBtn)
		local keyEl = newElement(id .. ".key", "keybind", nil, function(value)
			keyBtn.Text = value
		end)
		keyEl.default = key
		keyEl:Set(key, true)
		keyBtn.MouseButton1Click:Connect(function()
			Hub.Capture = keyEl
			k

--[[
	========================================================================
	  M A T U S A L E N  •  Blade Ball Suite
	  Auto-Parry predictivo  +  Auto-Clicker  +  UI profesional
	------------------------------------------------------------------------
	  GATILLO PRINCIPAL :  escribe  matusalen  (con el chat CERRADO)
	  UI               :  RightShift  muestra / oculta la ventana
	  AUTO-CLICKER     :  tecla X (configurable desde la UI)
	------------------------------------------------------------------------
	  No requiere claves externas. Guarda tu configuración automáticamente.
	========================================================================
]]

--====================================================================
--  SERVICIOS
--====================================================================
local Players             = game:GetService("Players")
local RunService          = game:GetService("RunService")
local TweenService        = game:GetService("TweenService")
local UserInputService    = game:GetService("UserInputService")
local ReplicatedStorage   = game:GetService("ReplicatedStorage")
local VirtualInputManager = game:GetService("VirtualInputManager")
local StarterGui          = game:GetService("StarterGui")
local HttpService         = game:GetService("HttpService")
local Stats               = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer

--====================================================================
--  ANTI-DUPLICADO
--====================================================================
local ENV = _G
pcall(function()
	if type(getgenv) == "function" then
		ENV = getgenv()
	end
end)

if ENV.__MATUSALEN_LOADED and type(ENV.__MATUSALEN_DESTROY) == "function" then
	pcall(ENV.__MATUSALEN_DESTROY)
	task.wait(0.15)
end
ENV.__MATUSALEN_LOADED = true

--====================================================================
--  CONFIGURACIÓN
--====================================================================
local FILE = "Matusalen_BladeBall.json"

local DEFAULTS = {
	autoParry = true,
	mode      = "Híbrido",
	distance  = 24,
	hitRadius = 9,
	window    = 0.09,
	pingComp  = 0.9,
	cooldown  = 0.12,
	targeted  = false,
	autoClick = false,
	cps       = 9,
	antiAfk   = true,
	keyClick  = "X",
	keyUI     = "RightShift",
}

local Config = {}
for k, v in pairs(DEFAULTS) do
	Config[k] = v
end

local function loadConfig()
	pcall(function()
		if type(isfile) == "function" and type(readfile) == "function" and isfile(FILE) then
			local data = HttpService:JSONDecode(readfile(FILE))
			for k, v in pairs(data) do
				if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then
					Config[k] = v
				end
			end
		end
	end)
end

local saveQueued = false
local function saveConfig()
	if type(writefile) ~= "function" then
		return
	end
	if saveQueued then
		return
	end
	saveQueued = true
	task.delay(0.7, function()
		saveQueued = false
		pcall(function()
			writefile(FILE, HttpService:JSONEncode(Config))
		end)
	end)
end

loadConfig()

--====================================================================
--  TEMA
--====================================================================
local Theme = {
	bg     = Color3.fromRGB(11, 13, 19),
	card   = Color3.fromRGB(20, 24, 34),
	card2  = Color3.fromRGB(28, 33, 46),
	stroke = Color3.fromRGB(42, 49, 67),
	text   = Color3.fromRGB(236, 240, 248),
	muted  = Color3.fromRGB(140, 149, 170),
	dim    = Color3.fromRGB(95, 104, 124),
	a1     = Color3.fromRGB(139, 92, 246),
	a2     = Color3.fromRGB(34, 211, 238),
	good   = Color3.fromRGB(52, 211, 153),
	bad    = Color3.fromRGB(248, 113, 113),
	warn   = Color3.fromRGB(251, 191, 36),
}

--====================================================================
--  HELPERS
--====================================================================
local function inst(class, props, parent)
	local obj = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			if k ~= "Parent" then
				obj[k] = v
			end
		end
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

local function tw(obj, props, dur, style)
	local t = TweenService:Create(
		obj,
		TweenInfo.new(dur or 0.18, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

local function notify(title, text)
	pcall(function()
		StarterGui:SetCore("SendNotification", {
			Title = title,
			Text = text,
			Duration = 2.5,
		})
	end)
end

local function keyNameToEnum(name)
	local ok, key = pcall(function()
		return Enum.KeyCode[name]
	end)
	if ok then
		return key
	end
	return nil
end

--====================================================================
--  ESTADO RUNTIME
--====================================================================
local State = {
	ping     = 0,
	ballDist = 999,
	status   = "idle",
	armed    = false,
	parries  = 0,
	clicks   = 0,
	fps      = 60,
}

--====================================================================
--  PARRY  (auto-detección de remotos)
--====================================================================
local Parry = { callers = nil }

local function isParryInstance(d)
	if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
		if d.Name == "CommF_" then
			return true
		end
		local n = string.lower(d.Name)
		if string.find(n, "parry") or string.find(n, "deflect") then
			return true
		end
	end
	return false
end

local function discoverParry()
	local list = {}
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		for _, d in ipairs(remotes:GetDescendants()) do
			if isParryInstance(d) then
				table.insert(list, d)
			end
		end
	end
	if #list == 0 then
		for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
			if isParryInstance(d) then
				table.insert(list, d)
			end
		end
	end
	table.sort(list, function(a, b)
		local av = 1
		local bv = 1
		if a.Name == "CommF_" then av = 0 end
		if b.Name == "CommF_" then bv = 0 end
		return av < bv
	end)
	Parry.callers = list
	return list
end

local function fireParry()
	local list = Parry.callers
	if not list or #list == 0 or list[1].Parent == nil then
		list = discoverParry()
	end
	if #list == 0 then
		local char = LocalPlayer.Character
		local tool = char and char:FindFirstChildWhichIsA("Tool")
		if tool then
			pcall(function()
				tool:Activate()
			end)
		end
		return
	end
	for _, remote in ipairs(list) do
		if remote:IsA("RemoteFunction") then
			task.spawn(function()
				pcall(function()
					remote:InvokeServer("Parry")
				end)
			end)
		else
			task.spawn(function()
				pcall(function()
					remote:FireServer("Parry")
				end)
			end)
		end
	end
end

--====================================================================
--  DETECCIÓN DE LA PELOTA
--====================================================================
local samples = setmetatable({}, { __mode = "k" })
local balls = {}
local nextScan = 0

local function isMyPart(part)
	local char = LocalPlayer.Character
	if char and part:IsDescendantOf(char) then
		return true
	end
	return false
end

local function collectFrom(container, out)
	for _, d in ipairs(container:GetChildren()) do
		local part = nil
		if d:IsA("BasePart") and string.find(string.lower(d.Name), "ball") then
			part = d
		elseif d:IsA("Model") and string.find(string.lower(d.Name), "ball") then
			part = d.PrimaryPart or d:FindFirstChildWhichIsA("BasePart")
		end
		if part and not isMyPart(part) then
			table.insert(out, part)
		end
	end
end

local function scanBalls()
	local out = {}
	collectFrom(workspace, out)
	local folder = workspace:FindFirstChild("Balls")
	if folder and folder ~= workspace then
		collectFrom(folder, out)
	end
	return out
end

-- velocidad real medida frame a frame (más fiable que AssemblyLinearVelocity)
local function sampleBall(part)
	local now = os.clock()
	local pos = part.Position
	local vel = part.AssemblyLinearVelocity
	local prev = samples[part]
	if prev then
		local dt = now - prev.t
		if dt > 0.002 then
			local measured = (pos - prev.p) / dt
			local m = measured.Magnitude
			if m > 6 and m < 3000 then
				vel = measured
			end
		end
	end
	samples[part] = { p = pos, t = now }
	return pos, vel
end

local function evaluateThreat(part, rootPos)
	local pos, vel = sampleBall(part)
	local speed = vel.Magnitude
	local toMe = rootPos - pos
	local dist = toMe.Magnitude

	local threat = {
		part = part,
		dist = dist,
		speed = speed,
		eta = math.huge,
		miss = math.huge,
		approaching = false,
	}

	if speed > 5 then
		local t = toMe:Dot(vel) / (speed * speed)
		if t > 0 then
			threat.eta = t
			threat.miss = (pos + vel * t - rootPos).Magnitude
			threat.approaching = true
		end
	end

	return threat
end

-- best-effort: ¿la pelota me apunta a mí?
local function targetsMe(part)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("ObjectValue") and string.find(string.lower(child.Name), "target") then
			local v = child.Value
			if v then
				if v == LocalPlayer or v == LocalPlayer.Character then
					return true
				end
				return false
			end
		end
	end
	local ok, attrs = pcall(function()
		return part:GetAttributes()
	end)
	if ok and attrs then
		for name, value in pairs(attrs) do
			if string.find(string.lower(name), "target") and type(value) == "string" then
				return value == LocalPlayer.Name
			end
		end
	end
	return nil
end

--====================================================================
--  AUTO CLICKER
--====================================================================
local function doClick()
	if type(mouse1click) == "function" then
		pcall(mouse1click)
		return
	end
	if type(mouse1press) == "function" and type(mouse1release) == "function" then
		pcall(mouse1press)
		task.delay(0.012, function()
			pcall(mouse1release)
		end)
		return
	end
	local pos = UserInputService:GetMouseLocation()
	pcall(function()
		VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, true, game, 1)
	end)
	task.delay(0.012, function()
		pcall(function()
			VirtualInputManager:SendMouseButtonEvent(pos.X, pos.Y, 0, false, game, 1)
		end)
	end)
	State.clicks = State.clicks + 1
end

--====================================================================
--  UI
--====================================================================
local UI = {
	sync = {},
	statusText = nil,
	statusDot = nil,
	statParries = nil,
	statBall = nil,
	statPing = nil,
	footState = nil,
	clickState = nil,
	window = nil,
	pill = nil,
	open = true,
}

local capturing = false
local captureLock = 0
local connections = {}

-- referencias adelantadas
local enableAntiAfk, disableAntiAfk, unload

local function addConn(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function makeDraggable(frame, handle)
	local dragging = false
	local startPos = nil
	local startInput = nil

	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			startPos = frame.Position
			startInput = input.Position
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if not frame.Parent then
			dragging = false
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			local delta = input.Position - startInput
			frame.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y
			)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

local function makeCard(parent, height, order)
	local card = inst("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = Theme.card,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 12) }, card)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.25, Thickness = 1 }, card)
	inst("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, card)
	inst("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, card)
	return card
end

local function makeToggleRow(parent, order, title, desc, cfgKey, onChange)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 42),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -58, 0, 16),
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	}, row)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 18),
		Size = UDim2.new(1, -58, 0, 14),
		Font = Enum.Font.Gotham,
		TextSize = 9,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = desc,
	}, row)

	local track = inst("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(42, 22),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.3, Thickness = 1 }, track)

	local knob = inst("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.fromRGB(120, 130, 152),
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	local hit = inst("TextButton", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 6,
	}, row)

	local function apply(animate)
		local on = Config[cfgKey] and true or false
		local pos = UDim2.new(0, 3, 0.5, 0)
		local knobColor = Color3.fromRGB(120, 130, 152)
		local trackColor = Theme.card2
		if on then
			pos = UDim2.new(0, 23, 0.5, 0)
			knobColor = Color3.fromRGB(255, 255, 255)
			trackColor = Theme.a1
		end
		if animate then
			tw(knob, { Position = pos, BackgroundColor3 = knobColor }, 0.16)
			tw(track, { BackgroundColor3 = trackColor }, 0.16)
		else
			knob.Position = pos
			knob.BackgroundColor3 = knobColor
			track.BackgroundColor3 = trackColor
		end
	end

	apply(false)

	hit.Activated:Connect(function()
		Config[cfgKey] = not Config[cfgKey]
		apply(true)
		saveConfig()
		if onChange then
			onChange(Config[cfgKey])
		end
	end)

	table.insert(UI.sync, function()
		apply(true)
	end)

	return row
end

local function makeSlider(parent, order, title, cfgKey, min, max, step, fmt, onChange)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -70, 0, 14),
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	}, row)

	local valueLabel = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -70, 0, 0),
		Size = UDim2.fromOffset(70, 14),
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = Theme.a2,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
	}, row)

	local track = inst("Frame", {
		Position = UDim2.fromOffset(0, 27),
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, track)

	local fill = inst("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a1, Theme.a2) }, fill)

	local knob = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
	inst("UIStroke", { Color = Theme.a1, Transparency = 0.35, Thickness = 2 }, knob)

	local hitArea = inst("TextButton", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 17),
		Size = UDim2.new(1, 0, 0, 22),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 10,
	}, row)

	local function setValue(v, animate)
		v = math.clamp(v, min, max)
		local steps = math.floor(((v - min) / step) + 0.5)
		v = math.clamp(min + steps * step, min, max)
		Config[cfgKey] = v
		local alpha = (v - min) / (max - min)
		if animate then
			tw(fill, { Size = UDim2.new(alpha, 0, 1, 0) }, 0.1)
			tw(knob, { Position = UDim2.new(alpha, 0, 0.5, 0) }, 0.1)
		else
			fill.Size = UDim2.new(alpha, 0, 1, 0)
			knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		end
		if fmt then
			valueLabel.Text = fmt(v)
		else
			valueLabel.Text = tostring(v)
		end
	end

	local dragging = false

	local function fromX(x)
		if not track.Parent then
			return
		end
		local rel = (x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
		rel = math.clamp(rel, 0, 1)
		setValue(min + rel * (max - min), false)
		saveConfig()
		if onChange then
			onChange(Config[cfgKey])
		end
	end

	hitArea.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromX(input.Position.X)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			fromX(UserInputService:GetMouseLocation().X)
		elseif input.UserInputType == Enum.UserInputType.Touch then
			fromX(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	setValue(Config[cfgKey], false)

	table.insert(UI.sync, function()
		setValue(Config[cfgKey], true)
	end)

	return row
end

local function makeModes(parent, order)
	local wrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)
	inst("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, wrap)

	local modes = { "Preciso", "Híbrido", "Spam" }
	local buttons = {}

	for i, name in ipairs(modes) do
		local btn = inst("TextButton", {
			Size = UDim2.new(1 / 3, -4, 1, 0),
			BackgroundColor3 = Theme.card2,
			Text = name,
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextColor3 = Theme.muted,
			AutoButtonColor = false,
			BorderSizePixel = 0,
			LayoutOrder = i,
		}, wrap)
		inst("UICorner", { CornerRadius = UDim.new(0, 8) }, btn)
		buttons[name] = btn
	end

	local function apply()
		for name, btn in pairs(buttons) do
			local on = (Config.mode == name)
			tw(btn, {
				BackgroundColor3 = on and Theme.a1 or Theme.card2,
				TextColor3 = on and Color3.fromRGB(255, 255, 255) or Theme.muted,
			}, 0.16)
		end
	end

	for name, btn in pairs(buttons) do
		btn.Activated:Connect(function()
			Config.mode = name
			apply()
			saveConfig()
		end)
	end

	apply()
	table.insert(UI.sync, apply)

	return wrap
end

local function makeKeybindRow(parent, order, title, cfgKey)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -100, 1, 0),
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	}, row)

	local chip = inst("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(96, 26),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.text,
		Text = Config[cfgKey],
		AutoButtonColor = false,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(0, 7) }, chip)
	local stroke = inst("UIStroke", { Color = Theme.stroke, Transparency = 0.3, Thickness = 1 }, chip)

	chip.Activated:Connect(function()
		capturing = true
		chip.Text = "presiona..."
		chip.TextColor3 = Theme.a2
		stroke.Color = Theme.a2
		stroke.Transparency = 0.2
	end)

	addConn(UserInputService.InputBegan, function(input, processed)
		if not capturing then
			return
		end
		if processed then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end

		capturing = false
		captureLock = os.clock() + 0.25
		stroke.Color = Theme.stroke
		stroke.Transparency = 0.3
		chip.TextColor3 = Theme.text

		if input.KeyCode == Enum.KeyCode.Escape then
			chip.Text = Config[cfgKey]
			return
		end

		Config[cfgKey] = input.KeyCode.Name
		chip.Text = input.KeyCode.Name
		saveConfig()
		notify("MATUSALEN", "Tecla asignada: " .. input.KeyCode.Name)
	end)

	table.insert(UI.sync, function()
		if not capturing then
			chip.Text = Config[cfgKey]
		end
	end)

	return row
end

local function makeActionButton(parent, order, text, accent, onClick)
	local btn = inst("TextButton", {
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = accent and Theme.a1 or Theme.card2,
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		AutoButtonColor = false,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 9) }, btn)
	local stroke = inst("UIStroke", {
		Color = accent and Theme.a1 or Theme.stroke,
		Transparency = accent and 0.35 or 0.3,
		Thickness = 1,
	}, btn)

	btn.MouseEnter:Connect(function()
		tw(btn, {
			BackgroundColor3 = accent and Color3.fromRGB(158, 118, 255) or Color3.fromRGB(36, 42, 58),
		}, 0.14)
		stroke.Transparency = 0.15
	end)
	btn.MouseLeave:Connect(function()
		tw(btn, {
			BackgroundColor3 = accent and Theme.a1 or Theme.card2,
		}, 0.14)
		stroke.Transparency = accent and 0.35 or 0.3
	end)

	btn.Activated:Connect(function()
		if onClick then
			onClick()
		end
	end)

	return btn
end

--====================================================================
--  BUILD UI
--====================================================================
local function buildUI()
	local gui = inst("ScreenGui", {
		Name = "MatusalenBB",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9999,
	})

	local parent = nil
	if type(gethui) == "function" then
		pcall(function()
			parent = gethui()
		end)
	end
	if not parent then
		pcall(function()
			parent = game:GetService("CoreGui")
		end)
	end
	if not parent then
		parent = LocalPlayer:WaitForChild("PlayerGui")
	end

	local placed = pcall(function()
		gui.Parent = parent
	end)
	if not placed then
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end

	--============================ VENTANA ============================
	local win = inst("CanvasGroup", {
		Name = "Window",
		Size = UDim2.fromOffset(452, 578),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
	}, gui)
	inst("UICorner", { CornerRadius = UDim.new(0, 16) }, win)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.15, Thickness = 1 }, win)
	local scale = inst("UIScale", { Scale = 0.94 }, win)
	win.GroupTransparency = 1
	UI.window = win

	-- glow decorativo
	local glow = inst("Frame", {
		Size = UDim2.fromOffset(180, 180),
		Position = UDim2.fromOffset(-50, -70),
		BackgroundColor3 = Theme.a1,
		BackgroundTransparency = 0.95,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, win)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, glow)

	--============================ HEADER =============================
	local header = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 64),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, win)

	local logoGlow = inst("Frame", {
		Position = UDim2.fromOffset(16, 15),
		Size = UDim2.fromOffset(44, 34),
		BackgroundColor3 = Theme.a1,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 12) }, logoGlow)

	local logo = inst("Frame", {
		Position = UDim2.fromOffset(16, 15),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 10) }, logo)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a1, Theme.a2),
		Rotation = 30,
	}, logo)
	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBlack,
		TextSize = 17,
		TextColor3 = Color3.fromRGB(10, 12, 18),
		Text = "M",
		ZIndex = 3,
	}, logo)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(60, 13),
		Size = UDim2.fromOffset(220, 20),
		Font = Enum.Font.GothamBlack,
		TextSize = 15,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MATUSALEN",
	}, header)

	local sub = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(60, 32),
		Size = UDim2.fromOffset(220, 16),
		Font = Enum.Font.GothamMedium,
		TextSize = 9,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "BLADE BALL SUITE  •  v1.0",
	}, header)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a2, Theme.muted) }, sub)

	local minBtn = inst("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -44, 0, 17),
		Size = UDim2.fromOffset(26, 26),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Text = "–",
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Theme.muted,
		AutoButtonColor = false,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 7) }, minBtn)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.3, Thickness = 1 }, minBtn)

	local closeBtn = inst("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 17),
		Size = UDim2.fromOffset(26, 26),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Text = "×",
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = Theme.muted,
		AutoButtonColor = false,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 7) }, closeBtn)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.3, Thickness = 1 }, closeBtn)

	local divider = inst("Frame", {
		Position = UDim2.new(0, 14, 1, -1),
		Size = UDim2.new(1, -28, 0, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, header)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a1, Theme.a2),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.65),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, divider)

	makeDraggable(win, header)

	--============================ TABS ==============================
	local tabBar = inst("Frame", {
		Position = UDim2.fromOffset(0, 64),
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, win)
	inst("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, tabBar)

	local tabNames = { "PARRY", "CLICKER", "CONFIG" }
	local tabButtons = {}
	local pages = {}

	local function selectTab(index)
		for i, btn in ipairs(tabButtons) do
			local on = (i == index)
			tw(btn.frame, {
				BackgroundColor3 = on and Theme.card or Color3.fromRGB(16, 19, 27),
				TextColor3 = on and Theme.text or Theme.dim,
			}, 0.16)
			tw(btn.bar, { Size = UDim2.new(on and 0.5 or 0.15, 0, 0, 2) }, 0.2)
			btn.bar.BackgroundColor3 = on and Theme.a2 or Theme.stroke
			if pages[i] then
				pages[i].Visible = on
			end
		end
	end

	for i, name in ipairs(tabNames) do
		local btn = inst("TextButton", {
			Size = UDim2.new(1 / 3, -6, 1, 0),
			Position = UDim2.new((i - 1) / 3, 0, 0, 0),
			BackgroundColor3 = Color3.fromRGB(16, 19, 27),
			BorderSizePixel = 0,
			Text = name,
			Font = Enum.Font.GothamBold,
			TextSize = 10,
			TextColor3 = Theme.dim,
			AutoButtonColor = false,
		}, tabBar)
		inst("UICorner", { CornerRadius = UDim.new(0, 8) }, btn)
		local bar = inst("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -4),
			Size = UDim2.new(0.15, 0, 0, 2),
			BackgroundColor3 = Theme.stroke,
			BorderSizePixel = 0,
		}, btn)
		inst("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)
		tabButtons[i] = { frame = btn, bar = bar }
		btn.Activated:Connect(function()
			selectTab(i)
		end)
	end

	--=========================== CONTENIDO ===========================
	local content = inst("Frame", {
		Position = UDim2.fromOffset(0, 108),
		Size = UDim2.new(1, 0, 0, 424),
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, win)
	inst("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 12),
	}, content)

	--======================= PÁGINA 1 : PARRY =======================
	local pageParry = inst("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, content)
	inst("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, pageParry)
	pages[1] = pageParry

	local cardA = makeCard(pageParry, 84, 1)
	makeToggleRow(
		cardA,
		1,
		"AUTO PARRY",
		"Desvío automático con predicción de trayectoria",
		"autoParry",
		nil
	)

	local statusWrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, cardA)

	UI.statusDot = inst("Frame", {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Theme.muted,
		BorderSizePixel = 0,
	}, statusWrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, UI.statusDot)

	UI.statusText = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ESPERANDO",
	}, statusWrap)

	local cardB = makeCard(pageParry, 156, 2)
	makeSlider(cardB, 1, "Distancia de activación", "distance", 8, 60, 1, function(v)
		return string.format("%d studs", v)
	end)
	makeSlider(cardB, 2, "Ventana de parry", "window", 0.02, 0.30, 0.01, function(v)
		return string.format("%d ms", math.floor(v * 1000 + 0.5))
	end)
	makeSlider(cardB, 3, "Compensación de ping", "pingComp", 0, 2, 0.1, function(v)
		return string.format("x%.1f", v)
	end)

	local cardC = makeCard(pageParry, 70, 3)
	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 14),
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MODO DE PARRY",
		LayoutOrder = 1,
	}, cardC)
	makeModes(cardC, 2)

	local cardD = makeCard(pageParry, 66, 4)
	local statsRow = inst("Frame", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, cardD)
	inst("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, statsRow)

	local function makeStat(order, title)
		local f = inst("Frame", {
			Size = UDim2.new(1 / 3, -6, 1, 0),
			BackgroundTransparency = 1,
			LayoutOrder = order,
		}, statsRow)
		inst("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 12),
			Font = Enum.Font.GothamMedium,
			TextSize = 9,
			TextColor3 = Theme.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = title,
		}, f)
		return inst("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, 14),
			Size = UDim2.new(1, 0, 0, 18),
			Font = Enum.Font.GothamBlack,
			TextSize = 14,
			TextColor3 = Theme.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "0",
		}, f)
	end

	UI.statParries = makeStat(1, "PARRYS")
	UI.statBall = makeStat(2, "PELOTA")
	UI.statPing = makeStat(3, "PING")

	--====================== PÁGINA 2 : CLICKER ======================
	local pageClick = inst("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, content)
	inst("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, pageClick)
	pages[2] = pageClick

	local cardE = makeCard(pageClick, 84, 1)
	makeToggleRow(
		cardE,
		1,
		"AUTO CLICKER",
		"Clic izquierdo automático con tasa configurable",
		"autoClick",
		nil
	)

	local clickWrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, cardE)
	local clickDot = inst("Frame", {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Theme.muted,
		BorderSizePixel = 0,
	}, clickWrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, clickDot)
	local clickText = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -12, 1, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "INACTIVO",
	}, clickWrap)

	table.insert(UI.sync, function()
		local on = Config.autoClick
		clickText.Text = on and "ACTIVO" or "INACTIVO"
		clickText.TextColor3 = on and Theme.good or Theme.muted
		clickDot.BackgroundColor3 = on and Theme.good or Theme.muted
	end)

	local cardF = makeCard(pageClick, 100, 2)
	makeSlider(cardF, 1, "Clicks por segundo", "cps", 1, 25, 1, function(v)
		return string.format("%d cps", v)
	end)
	makeKeybindRow(cardF, 2, "Tecla de activación", "keyClick")

	local cardG = makeCard(pageClick, 190, 3)
	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 14),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ATAJOS DE TECLADO",
		LayoutOrder = 1,
	}, cardG)

	local function infoLine(order, k, v)
		local row = inst("Frame", {
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			LayoutOrder = order,
		}, cardG)
		local key = inst("TextButton", {
			Size = UDim2.fromOffset(84, 20),
			BackgroundColor3 = Theme.card2,
			BorderSizePixel = 0,
			Text = k,
			Font = Enum.Font.GothamBold,
			TextSize = 9,
			TextColor3 = Theme.text,
			AutoButtonColor = false,
		}, row)
		inst("UICorner", { CornerRadius = UDim.new(0, 6) }, key)
		inst("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(92, 0),
			Size = UDim2.new(1, -92, 1, 0),
			Font = Enum.Font.GothamMedium,
			TextSize = 9,
			TextColor3 = Theme.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = v,
		}, row)
		return row
	end

	infoLine(2, "matusalen", "activa / desactiva el Auto-Parry")
	infoLine(3, "RightShift", "muestra u oculta esta ventana")
	infoLine(4, "X", "activa / desactiva el Auto-Clicker")

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 30),
		Font = Enum.Font.GothamMedium,
		TextSize = 9,
		TextColor3 = Theme.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "Escribe \"matusalen\" con el chat CERRADO (sin abrir el teclado). "
			.. "Cada letra se registra aunque estés jugando.",
		LayoutOrder = 5,
	}, cardG)

	--======================= PÁGINA 3 : CONFIG ======================
	local pageCfg = inst("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, content)
	inst("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, pageCfg)
	pages[3] = pageCfg

	local cardH = makeCard(pageCfg, 100, 1)
	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 14),
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "GATILLO SECRETO",
		LayoutOrder = 1,
	}, cardH)

	local wordChip = inst("TextButton", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Text = "matusalen",
		Font = Enum.Font.GothamBlack,
		TextSize = 15,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		AutoButtonColor = false,
		LayoutOrder = 2,
	}, cardH)
	inst("UICorner", { CornerRadius = UDim.new(0, 8) }, wordChip)
	inst("UIStroke", { Color = Theme.a1, Transparency = 0.35, Thickness = 1 }, wordChip)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a1, Theme.a2), Rotation = 15 }, wordChip)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 22),
		Font = Enum.Font.Gotham,
		TextSize = 9,
		TextColor3 = Theme.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "Escríbelo en el juego para activar o desactivar el Auto-Parry al instante.",
		LayoutOrder = 3,
	}, cardH)

	local cardI = makeCard(pageCfg, 112, 2)
	makeToggleRow(
		cardI,
		1,
		"Solo si me apunta",
		"Ignora pelotas dirigidas a otros jugadores",
		"targeted",
		nil
	)
	makeToggleRow(
		cardI,
		2,
		"Anti-AFK",
		"Evita que Roblox te expulse por inactividad",
		"antiAfk",
		function(v)
			if v then
				enableAntiAfk()
			end
		end
	)

	local cardJ = makeCard(pageCfg, 108, 3)
	makeActionButton(cardJ, 1, "RESTABLECER AJUSTES", false, function()
		for k, v in pairs(DEFAULTS) do
			Config[k] = v
		end
		for _, fn in ipairs(UI.sync) do
			pcall(fn)
		end
		saveConfig()
		notify("MATUSALEN", "Ajustes restablecidos")
	end)
	makeActionButton(cardJ, 2, "CERRAR SCRIPT", true, function()
		unload()
	end)

	--=========================== FOOTER =============================
	local footer = inst("Frame", {
		Position = UDim2.new(0, 0, 1, -46),
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, win)

	local fLine = inst("Frame", {
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(1, -28, 0, 1),
		BackgroundColor3 = Theme.stroke,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, footer)

	UI.footState = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -160, 0, 16),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.a2,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "SISTEMA LISTO",
	}, footer)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(180, 16),
		Font = Enum.Font.GothamMedium,
		TextSize = 9,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "matusalen  •  right shift",
	}, footer)

	fLine.BackgroundTransparency = 0.4

	--========================== MINI PÍLDORA ========================
	local pill = inst("TextButton", {
		Size = UDim2.fromOffset(186, 38),
		Position = UDim2.new(0.5, 0, 0, 12),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
		Visible = false,
	}, gui)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, pill)
	inst("UIStroke", { Color = Theme.stroke, Transparency = 0.15, Thickness = 1 }, pill)

	local pillDot = inst("Frame", {
		Position = UDim2.fromOffset(14, 16),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Theme.good,
		BorderSizePixel = 0,
	}, pill)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, pillDot)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -90, 1, 0),
		Font = Enum.Font.GothamBlack,
		TextSize = 11,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MATUSALEN",
	}, pill)

	local pillKey = inst("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(56, 18),
		Font = Enum.Font.GothamBlack,
		TextSize = 10,
		TextColor3 = Theme.a2,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "ON",
	}, pill)

	UI.pill = pill

	local function setOpen(open)
		UI.open = open
		if open then
			pill.Visible = false
			win.Visible = true
			win.GroupTransparency = 1
			scale.Scale = 0.94
			tw(win, { GroupTransparency = 0 }, 0.22)
			tw(scale, { Scale = 1 }, 0.28, Enum.EasingStyle.Back)
		else
			tw(win, { GroupTransparency = 1 }, 0.16)
			tw(scale, { Scale = 0.96 }, 0.16)
			task.delay(0.16, function()
				if not UI.open then
					win.Visible = false
					pill.Visible = true
				end
			end)
		end
	end

	UI.setOpen = setOpen

	minBtn.Activated:Connect(function()
		setOpen(false)
	end)

	pill.Activated:Connect(function()
		setOpen(true)
	end)

	closeBtn.MouseEnter:Connect(function()
		tw(closeBtn, { BackgroundColor3 = Theme.bad }, 0.14)
		closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	end)
	closeBtn.MouseLeave:Connect(function()
		tw(closeBtn, { BackgroundColor3 = Theme.card2 }, 0.14)
		closeBtn.TextColor3 = Theme.muted
	end)
	closeBtn.Activated:Connect(function()
		setOpen(false)
	end)

	minBtn.MouseEnter:Connect(function()
		tw(minBtn, { BackgroundColor3 = Theme.a1 }, 0.14)
		minBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	end)
	minBtn.MouseLeave:Connect(function()
		tw(minBtn, { BackgroundColor3 = Theme.card2 }, 0.14)
		minBtn.TextColor3 = Theme.muted
	end)

	selectTab(1)

	task.delay(0.05, function()
		tw(win, { GroupTransparency = 0 }, 0.28)
		tw(scale, { Scale = 1 }, 0.34, Enum.EasingStyle.Back)
	end)

	UI.gui = gui
	return gui, setOpen
end

--====================================================================
--  ANTI-AFK
--====================================================================
local antiAfkConn = nil

function enableAntiAfk()
	if antiAfkConn then
		return
	end
	antiAfkConn = LocalPlayer.Idled:Connect(function()
		if not Config.antiAfk then
			return
		end
		local vu = game:GetService("VirtualUser")
		pcall(function()
			vu:CaptureController()
			vu:ClickButton2(Vector2.new())
		end)
	end)
end

function disableAntiAfk()
	if antiAfkConn then
		antiAfkConn:Disconnect()
		antiAfkConn = nil
	end
end

if Config.antiAfk then
	enableAntiAfk()
end

--====================================================================
--  TOGGLES GLOBALES
--====================================================================
local function refreshUI()
	for _, fn in ipairs(UI.sync) do
		pcall(fn)
	end
end

UI.refresh = refreshUI

local function setAutoParry(value)
	Config.autoParry = value
	saveConfig()
	refreshUI()
	notify("MATUSALEN", value and "Auto-Parry ACTIVADO" or "Auto-Parry DESACTIVADO")
end

local function setAutoClick(value)
	Config.autoClick = value
	saveConfig()
	refreshUI()
	notify("MATUSALEN", value and "Auto-Clicker ACTIVADO" or "Auto-Clicker DESACTIVADO")
end

--====================================================================
--  UI + LISTENERS
--====================================================================
buildUI()

local function toggleUI()
	if UI.setOpen then
		UI.setOpen(not UI.open)
	end
end

local SEQ_WORD = "matusalen"
local seqBuffer = ""
local seqTime = 0

addConn(UserInputService.InputBegan, function(input, processed)
	if processed then
		return
	end
	if capturing or os.clock() < captureLock then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end

	local key = input.KeyCode

	local uiKey = keyNameToEnum(Config.keyUI)
	if uiKey and key == uiKey then
		toggleUI()
		return
	end

	local clickKey = keyNameToEnum(Config.keyClick)
	if clickKey and key == clickKey then
		setAutoClick(not Config.autoClick)
		return
	end

	local name = input.KeyCode.Name
	if #name == 1 then
		if (os.clock() - seqTime) > 1.5 then
			seqBuffer = ""
		end
		seqTime = os.clock()
		seqBuffer = (seqBuffer .. string.lower(name)):sub(-24)
		if string.sub(seqBuffer, -#SEQ_WORD) == SEQ_WORD then
			seqBuffer = ""
			setAutoParry(not Config.autoParry)
		end
	end
end)

--====================================================================
--  LOOP PRINCIPAL
--====================================================================
pcall(discoverParry)

local pingItem = nil
pcall(function()
	pingItem = Stats.Network.ServerStatsItem["Data Ping"]
end)

local lastParry = 0
local clickAcc = 0
local uiAcc = 0
local fpsAcc = 0
local fpsTime = 0
local nextPing = 0

local function getRoot()
	local char = LocalPlayer.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	return hum.RootPart or char:FindFirstChild("HumanoidRootPart")
end

local function updateStats()
	if not UI.statParries then
		return
	end
	UI.statParries.Text = tostring(State.parries)
	UI.statBall.Text = (State.ballDist < 900) and string.format("%.0f", State.ballDist) or "--"
	UI.statPing.Text = string.format("%d", math.floor(State.ping + 0.5))

	local st = "ESPERANDO"
	local col = Theme.muted

	if not Config.autoParry then
		st = "APAGADO"
		col = Theme.dim
	elseif State.status == "dead" then
		st = "SIN PERSONAJE"
		col = Theme.warn
	elseif State.armed then
		st = "ARMADO"
		col = Theme.good
	end

	UI.statusText.Text = st
	UI.statusText.TextColor3 = col
	UI.statusDot.BackgroundColor3 = col

	if UI.footState then
		if Config.autoParry then
			UI.footState.Text = "AUTO-PARRY ON  •  " .. Config.mode
			UI.footState.TextColor3 = Theme.a2
		else
			UI.footState.Text = "AUTO-PARRY OFF"
			UI.footState.TextColor3 = Theme.dim
		end
	end
end

local function onHeartbeat(dt)
	-- FPS
	fpsAcc = fpsAcc + 1
	fpsTime = fpsTime + dt
	if fpsTime >= 0.5 then
		State.fps = math.floor(fpsAcc / fpsTime)
		fpsAcc = 0
		fpsTime = 0
	end

	-- PING
	if os.clock() >= nextPing then
		nextPing = os.clock() + 0.5
		if pingItem then
			pcall(function()
				State.ping = pingItem:GetValue()
			end)
		end
	end

	-- AUTO CLICKER
	if Config.autoClick then
		clickAcc = clickAcc + dt
		local interval = 1 / math.max(Config.cps, 1)
		if clickAcc >= interval then
			clickAcc = 0
			doClick()
		end
	else
		clickAcc = 0
	end

	-- AUTO PARRY
	if not Config.autoParry then
		State.armed = false
		State.status = "idle"
		State.ballDist = 999
	else
		local root = getRoot()
		if not root then
			State.status = "dead"
			State.armed = false
			State.ballDist = 999
		else
			State.status = "alive"

			if os.clock() >= nextScan then
				balls = scanBalls()
				nextScan = os.clock() + 0.20
			end

			local rootPos = root.Position
			local best = nil
			local bestDist = 999

			for _, part in ipairs(balls) do
				if part.Parent then
					local skip = false
					if Config.targeted then
						local aimed = targetsMe(part)
						if aimed == false then
							skip = true
						end
					end
					if not skip then
						local threat = evaluateThreat(part, rootPos)
						if threat.approaching and threat.dist < 90 then
							if threat.dist < bestDist then
								bestDist = threat.dist
							end
							if not best or threat.eta < best.eta then
								best = threat
							end
						end
					end
				end
			end

			State.ballDist = bestDist

			if best then
				local window = Config.window + (State.ping / 1000) * Config.pingComp
				local travel = best.speed * window
				local inRange = best.dist <= Config.distance
				local willHit = best.miss <= (Config.hitRadius + travel * 0.5)

				State.armed = inRange and willHit

				local doIt = false
				if Config.mode == "Spam" then
					doIt = inRange
				elseif Config.mode == "Preciso" then
					doIt = inRange and willHit and best.eta <= window
				else
					-- Híbrido
					if inRange and willHit and best.eta <= window then
						doIt = true
					elseif best.dist <= 7.5 then
						doIt = true
					end
				end

				if doIt and (os.clock() - lastParry) >= Config.cooldown then
					lastParry = os.clock()
					State.parries = State.parries + 1
					State.armed = true
					fireParry()
				end
			else
				State.armed = false
			end
		end
	end

	-- UI
	uiAcc = uiAcc + dt
	if uiAcc >= 0.10 then
		uiAcc = 0
		updateStats()
	end
end

addConn(RunService.Heartbeat, onHeartbeat)

--====================================================================
--  UNLOAD
--====================================================================
function unload()
	disableAntiAfk()
	for _, c in ipairs(connections) do
		pcall(function()
			c:Disconnect()
		end)
	end
	connections = {}
	if UI.gui then
		pcall(function()
			UI.gui:Destroy()
		end)
	end
	ENV.__MATUSALEN_LOADED = false
	ENV.__MATUSALEN_DESTROY = nil
end

ENV.__MATUSALEN_DESTROY = unload

-- API opcional desde la consola del ejecutor:
--   Matusalen.toggle()      -> enciende / apaga el auto-parry
--   Matusalen.parry()       -> fuerza un parry ahora
--   Matusalen.Config        -> ajustes en vivo
--   Matusalen.unload()      -> cierra el script
ENV.Matusalen = {
	Config = Config,
	State = State,
	toggle = function()
		setAutoParry(not Config.autoParry)
	end,
	parry = fireParry,
	unload = unload,
}

--====================================================================
--  MENSAJE DE CARGA
--====================================================================
notify("MATUSALEN", "Cargado. Escribe matusalen para activar el Auto-Parry.")

print("[MATUSALEN] Suite cargada • Auto-Parry: " .. tostring(Config.autoParry)
	.. " • Trigger: matusalen • UI: " .. Config.keyUI)

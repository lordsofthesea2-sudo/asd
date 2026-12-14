--[[
	========================================================================
	  M A T U S A L E N  •  Blade Ball Suite  v3.0
	  Auto-Parry por tasa de cierre  +  Auto-Clicker multi-método
	------------------------------------------------------------------------
	  GATILLO     :  escribe  matusalen  (chat cerrado)   — PC
	                en móvil usa el switch de la ventana
	  UI          :  RightShift
	  AUTO-CLICK  :  X  (rebindable)
	------------------------------------------------------------------------
	  v3.0  ·  rediseño completo: rail lateral, radar en vivo,
	           métricas (distancia / ETA / cierre), toasts,
	           segmentados animados, hairlines, escala automática.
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
local CollectionService   = game:GetService("CollectionService")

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
local FILE = "Matusalen_BladeBall_v2.json"

local DEFAULTS = {
	autoParry = true,
	mode      = "Híbrido",
	distance  = 20,
	window    = 0.10,
	pingComp  = 1.0,
	cooldown  = 0.10,
	targeted  = false,
	autoClick = false,
	cps       = 10,
	antiAfk   = true,
	parryMethod = "Remoto",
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
	if type(writefile) ~= "function" or saveQueued then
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
	bg     = Color3.fromRGB(10, 12, 18),
	rail   = Color3.fromRGB(13, 16, 23),
	card   = Color3.fromRGB(18, 22, 31),
	card2  = Color3.fromRGB(23, 28, 39),
	card3  = Color3.fromRGB(29, 35, 48),
	line   = Color3.fromRGB(42, 49, 63),
	line2  = Color3.fromRGB(58, 66, 86),
	stroke = Color3.fromRGB(42, 49, 67),
	text   = Color3.fromRGB(238, 242, 250),
	muted  = Color3.fromRGB(152, 162, 184),
	dim    = Color3.fromRGB(95, 106, 128),
	a1     = Color3.fromRGB(139, 92, 246),
	a2     = Color3.fromRGB(34, 211, 238),
	good   = Color3.fromRGB(45, 212, 163),
	bad    = Color3.fromRGB(251, 107, 107),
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

-- click compatible PC / touch / gamepad, con antirrebote
local function onClick(obj, fn)
	local last = 0
	local function run()
		local now = os.clock()
		if now - last < 0.2 then
			return
		end
		last = now
		local ok, err = pcall(fn)
		if not ok then
			warn("[MATUSALEN] " .. tostring(err))
		end
	end
	obj.Activated:Connect(run)
	obj.MouseButton1Click:Connect(run)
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

local function hasBallName(str)
	return string.find(string.lower(str), "ball") ~= nil
end

--====================================================================
--  ESTADO
--====================================================================
local State = {
	ping       = 0,
	ballName   = "-",
	ballDist   = 999,
	ballSpeed  = 0,
	ballAngle  = 35,
	eta        = 0,
	closing    = 0,
	status     = "idle",
	armed      = false,
	parries    = 0,
	clicks     = 0,
	remoteInfo = "buscando",
	clickInfo  = "-",
	ballsFound = 0,
	fps        = 60,
}

--====================================================================
--  REGISTRO DE PELOTAS
--====================================================================
local Ball = {
	parts = {},
	lastScan = 0,
}

local function isMyPart(part)
	local char = LocalPlayer.Character
	return (char and part:IsDescendantOf(char)) or false
end

-- ¿está dentro de una carpeta de pelotas? (cubre cualquier nombre de parte)
local function inBallFolder(part)
	local ok, anc = pcall(function()
		return part:FindFirstAncestor("Balls")
	end)
	return ok and anc ~= nil
end

local function registerPart(part)
	if part and part:IsA("BasePart") and part.Parent and not isMyPart(part) then
		Ball.parts[part] = true
	end
end

local function considerInstance(obj)
	if not obj then
		return
	end
	if obj:IsA("BasePart") then
		if hasBallName(obj.Name) then
			registerPart(obj)
		end
	elseif obj:IsA("Model") then
		if hasBallName(obj.Name) then
			local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
			if p then
				registerPart(p)
			end
		end
	end
end

local function fullScan()
	Ball.parts = {}

	-- 1) cualquier BasePart dentro de una carpeta "Balls" (máxima cobertura)
	local folder = workspace:FindFirstChild("Balls", true)
	if folder then
		for _, obj in ipairs(folder:GetDescendants()) do
			if obj:IsA("BasePart") and not isMyPart(obj) then
				Ball.parts[obj] = true
			end
		end
	end

	-- 2) por nombre en todo el workspace
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("BasePart") then
			if hasBallName(obj.Name) and not isMyPart(obj) then
				Ball.parts[obj] = true
			end
		elseif obj:IsA("Model") and hasBallName(obj.Name) then
			local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
			if p and not isMyPart(p) then
				Ball.parts[p] = true
			end
		end
	end

	-- 3) etiquetas de CollectionService
	pcall(function()
		for _, obj in ipairs(CollectionService:GetTagged("Ball")) do
			if obj:IsA("BasePart") then
				Ball.parts[obj] = true
			elseif obj:IsA("Model") then
				local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
				if p then
					Ball.parts[p] = true
				end
			end
		end
	end)

	-- 4) último recurso: esferas pequeñas sueltas (la pelota es una bola)
	if next(Ball.parts) == nil then
		local char = LocalPlayer.Character
		local root = char and (char:FindFirstChild("HumanoidRootPart"))
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("Part") and obj.Shape == Enum.PartType.Ball and not isMyPart(obj) then
				local size = obj.Size
				local big = math.max(size.X, size.Y, size.Z)
				local small = math.min(size.X, size.Y, size.Z)
				if big <= 8 and small >= 0.5 and (big - small) < 1.5 then
					if root then
						local d = (obj.Position - root.Position).Magnitude
						if d < 400 then
							Ball.parts[obj] = true
						end
					else
						Ball.parts[obj] = true
					end
				end
			end
		end
	end

	Ball.lastScan = os.clock()

	-- log útil para depurar
	local names = {}
	for part in pairs(Ball.parts) do
		table.insert(names, part.Name)
		if #names >= 5 then
			break
		end
	end
	if #names > 0 then
		print("[MATUSALEN] pelotas detectadas: " .. table.concat(names, ", "))
	end
end

--====================================================================
--  SEGUIMIENTO (tasa de acercamiento real)
--====================================================================
local tracks = setmetatable({}, { __mode = "k" })

local function updateTrack(part, rootPos)
	local now = os.clock()
	local pos = part.Position
	local dist = (pos - rootPos).Magnitude
	local tr = tracks[part]

	if not tr then
		tr = { dist = dist, t = now, closing = 0, eta = math.huge, speed = 0 }
		tracks[part] = tr
		return tr
	end

	-- vector de velocidad: si existe, es lo más exacto
	local vel = part.AssemblyLinearVelocity
	local usedVector = false
	if vel and vel.Magnitude > 15 then
		local toward = rootPos - pos
		if toward.Magnitude > 0.1 then
			tr.closing = vel:Dot(toward.Unit)
			tr.speed = vel.Magnitude
			usedVector = true
		end
	end

	local dt = now - tr.t
	if not usedVector and dt >= 0.004 then
		local rate = (tr.dist - dist) / dt
		if math.abs(rate) > 6000 then
			rate = 0
		end
		tr.closing = tr.closing * 0.55 + rate * 0.45
		tr.speed = math.abs(tr.closing)
	end

	if dt >= 0.004 then
		tr.t = now
		tr.dist = dist
	end

	if tr.closing > 2 then
		tr.eta = dist / tr.closing
	else
		tr.eta = math.huge
	end
	tr.dist = dist

	return tr
end

-- devuelve la lista de candidatas: primero las de la carpeta Balls
local function candidates()
	local folder = workspace:FindFirstChild("Balls", true)
	local list = {}
	local hasFolder = false

	if folder then
		for part in pairs(Ball.parts) do
			if part.Parent and part:IsDescendantOf(folder) then
				table.insert(list, part)
				hasFolder = true
			end
		end
	end

	if not hasFolder then
		list = {}
		for part in pairs(Ball.parts) do
			if part.Parent then
				table.insert(list, part)
			end
		end
	end

	return list
end

--====================================================================
--  PARRY
--====================================================================
local Parry = {
	callers = nil,
	lastMode = "none",
}

-- referencia adelantada (el clic se define más abajo)
local doClick

local function isParryInstance(obj)
	if obj:IsA("RemoteEvent") or obj:IsA("RemoteFunction") then
		if obj.Name == "CommF_" then
			return true
		end
		local n = string.lower(obj.Name)
		if string.find(n, "parry") or string.find(n, "deflect") then
			return true
		end
	end
	return false
end

local function discoverParry()
	local best = nil
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")

	local commF = remotes and remotes:FindFirstChild("CommF_")
	if commF and (commF:IsA("RemoteFunction") or commF:IsA("RemoteEvent")) then
		best = commF
	end

	if not best and remotes then
		for _, obj in ipairs(remotes:GetDescendants()) do
			if isParryInstance(obj) then
				best = obj
				break
			end
		end
	end

	if not best then
		for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
			if isParryInstance(obj) then
				best = obj
				break
			end
		end
	end

	Parry.callers = best
	if best then
		State.remoteInfo = best.Name .. " (" .. best.ClassName .. ")"
	else
		State.remoteInfo = "no encontrado"
	end
	return best
end

local function fireParry()
	local method = Config.parryMethod or "Remoto"
	local used = nil

	if method ~= "Clic" then
		local target = Parry.callers
		if not target or not target.Parent then
			target = discoverParry()
		end

		if target then
			if target:IsA("RemoteFunction") then
				Parry.lastMode = "Remoto: " .. target.Name
				task.spawn(function()
					pcall(function()
						target:InvokeServer("Parry")
					end)
				end)
			else
				Parry.lastMode = "Evento: " .. target.Name
				task.spawn(function()
					pcall(function()
						target:FireServer("Parry")
					end)
				end)
			end
			used = Parry.lastMode
		end
	end

	if method ~= "Remoto" or not used then
		local clicked = doClick(true)
		if clicked then
			used = used and (used .. " + clic") or "Clic directo"
		end
	end

	if not used then
		local char = LocalPlayer.Character
		local tool = char and char:FindFirstChildWhichIsA("Tool")
		if tool then
			pcall(function()
				tool:Activate()
			end)
			used = "Herramienta: " .. tool.Name
		end
	end

	if not used then
		used = "sin método"
	end

	Parry.lastMode = used
	return used
end

--====================================================================
--  CLICKER
--====================================================================
local function clickPoint()
	local cam = workspace.CurrentCamera
	local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
	return Vector2.new(math.floor(vp.X * 0.5), math.floor(vp.Y * 0.75)), vp
end

function doClick(silent)
	local p, vp = clickPoint()

	if type(mouse1click) == "function" then
		local ok = pcall(mouse1click)
		if ok then
			State.clickInfo = "mouse1click"
			if not silent then
				State.clicks = State.clicks + 1
			end
			return true
		end
	end

	if type(mouse1press) == "function" and type(mouse1release) == "function" then
		local ok = pcall(mouse1press)
		if ok then
			task.delay(0.008, function()
				pcall(mouse1release)
			end)
			State.clickInfo = "mouse1press"
			if not silent then
				State.clicks = State.clicks + 1
			end
			return true
		end
	end

	local ok2 = pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton1(p)
	end)
	if ok2 then
		State.clickInfo = "VirtualUser tap"
		if not silent then
			State.clicks = State.clicks + 1
		end
		return true
	end

	local ok3 = pcall(function()
		VirtualInputManager:SendMouseButtonEvent(p.X, p.Y, 0, true, game, 1)
	end)
	pcall(function()
		VirtualInputManager:SendMouseButtonEvent(p.X, p.Y, 0, false, game, 1)
	end)
	if ok3 then
		State.clickInfo = "VirtualInputManager"
		if not silent then
			State.clicks = State.clicks + 1
		end
		return true
	end

	State.clickInfo = "sin método (" .. tostring(vp.X) .. "x" .. tostring(vp.Y) .. ")"
	return false
end

--====================================================================
--  UI
--====================================================================
--====================================================================
--  UI  (v3 · rail lateral + radar + segmentados + toasts)
--====================================================================
local UI = {
	sync = {},
	open = true,
	baseScale = 1,
}

local capturing = false
local captureLock = 0
local connections = {}

local enableAntiAfk, disableAntiAfk, unload

local function addConn(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

--====================================================================
--  TOASTS
--====================================================================
local function pushToast(text)
	if not UI.toastHost or not UI.window or not UI.open then
		pcall(function()
			StarterGui:SetCore("SendNotification", {
				Title = "MATUSALEN",
				Text = text,
				Duration = 2,
			})
		end)
		return
	end

	local row = inst("Frame", {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 26),
		BackgroundColor3 = Color3.fromRGB(20, 25, 35),
		BorderSizePixel = 0,
		BackgroundTransparency = 0.03,
	}, UI.toastHost)
	inst("UICorner", { CornerRadius = UDim.new(0, 9) }, row)
	inst("UIStroke", { Color = Theme.a1, Transparency = 0.55, Thickness = 1 }, row)
	inst("UIPadding", {
		PaddingLeft = UDim.new(0, 9),
		PaddingRight = UDim.new(0, 10),
	}, row)
	inst("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 7),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)

	local dot = inst("Frame", {
		Size = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Theme.a2,
		BorderSizePixel = 0,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
	inst("UIStroke", { Color = Theme.a2, Transparency = 0.55, Thickness = 4 }, dot)

	inst("TextLabel", {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 9,
		TextColor3 = Theme.text,
		Text = text,
	}, row)

	row.BackgroundTransparency = 1
	row.Position = UDim2.new(1, 0, 0, 0)
	tw(row, { BackgroundTransparency = 0.03 }, 0.26)

	task.delay(2.1, function()
		if row.Parent then
			tw(row, { BackgroundTransparency = 1 }, 0.25)
			pcall(function()
				row:Destroy()
			end)
		end
	end)
end

UI.toast = pushToast

--====================================================================
--  ICONOS (dibujados con Frames, sin assets)
--====================================================================
local function iconRadar(parent)
	local wrap = inst("Frame", {
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
	}, parent)

	local ring = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(15, 15),
		BackgroundTransparency = 1,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, ring)
	inst("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.15, Thickness = 1.4 }, ring)

	local dot = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)

	local line = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(7, 1.4),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Rotation = 35,
	}, wrap)

	return wrap
end

local function iconMouse(parent)
	local wrap = inst("Frame", {
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
	}, parent)

	local body = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(11, 15),
		BackgroundTransparency = 1,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(0, 4) }, body)
	inst("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.15, Thickness = 1.4 }, body)

	inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.fromOffset(1.2, 4),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, body)

	return wrap
end

local function iconSliders(parent)
	local wrap = inst("Frame", {
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 1,
	}, parent)

	local rows = {
		{ y = 4, knob = 12 },
		{ y = 9, knob = 6 },
		{ y = 14, knob = 10 },
	}

	for _, cfg in ipairs(rows) do
		inst("Frame", {
			Position = UDim2.new(0, 2, 0, cfg.y),
			Size = UDim2.fromOffset(14, 1.2),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
		}, wrap)

		local knob = inst("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, cfg.knob, 0, cfg.y + 0.6),
			Size = UDim2.fromOffset(3.4, 3.4),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderSizePixel = 0,
		}, wrap)
		inst("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
	end

	return wrap
end

--====================================================================
--  COMPONENTES
--====================================================================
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

local function makeCard(parent, order, height, highlight)
	local card = inst("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = Theme.card,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 14) }, card)
	inst("UIStroke", { Color = Theme.line, Transparency = 0, Thickness = 1 }, card)
	inst("UIPadding", {
		PaddingTop = UDim.new(0, 11),
		PaddingBottom = UDim.new(0, 11),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, card)

	if highlight then
		local line = inst("Frame", {
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BorderSizePixel = 0,
			ZIndex = 2,
		}, card)
		inst("UIGradient", {
			Color = ColorSequence.new(Theme.a1, Theme.a2),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.3, 0.35),
				NumberSequenceKeypoint.new(0.7, 0.35),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, line)
	end

	inst("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, card)

	return card
end

local function cardTitle(parent, order, text, right)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 12),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	local bar = inst("Frame", {
		Position = UDim2.fromOffset(0, 1),
		Size = UDim2.fromOffset(3, 10),
		BackgroundColor3 = Theme.a1,
		BorderSizePixel = 0,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a1, Theme.a2),
		Rotation = 90,
	}, bar)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -70, 1, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 9,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = string.upper(text),
	}, row)

	local rightLabel = inst("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(70, 12),
		Font = Enum.Font.GothamBold,
		TextSize = 8,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = right or "",
	}, row)

	return row, rightLabel
end

local function makeToggle(parent, order, title, desc, cfgKey, onChange)
	local wrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -62, 0, 16),
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	}, wrap)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 17),
		Size = UDim2.new(1, -62, 0, 13),
		Font = Enum.Font.Gotham,
		TextSize = 9.5,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = desc,
	}, wrap)

	local track = inst("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(50, 26),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
	local stroke = inst("UIStroke", { Color = Theme.line2, Thickness = 1 }, track)

	local knob = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Color3.fromRGB(126, 136, 158),
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	local hit = inst("TextButton", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 5,
	}, wrap)

	local function apply(animate)
		local on = Config[cfgKey] and true or false
		local px = on and 36 or 13
		local knobColor = on and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(126, 136, 158)
		local trackColor = on and Theme.a1 or Theme.card3
		if animate then
			tw(knob, { Position = UDim2.new(0, px, 0.5, 0), BackgroundColor3 = knobColor }, 0.22)
			tw(track, { BackgroundColor3 = trackColor }, 0.2)
		else
			knob.Position = UDim2.new(0, px, 0.5, 0)
			knob.BackgroundColor3 = knobColor
			track.BackgroundColor3 = trackColor
		end
		stroke.Color = on and Theme.a1 or Theme.line2
		stroke.Transparency = on and 0.55 or 0
	end

	apply(false)

	onClick(hit, function()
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

	return wrap
end

local function makeSeg(parent, order, cfgKey, options, onChange)
	local n = #options
	local wrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 11) }, wrap)
	inst("UIStroke", { Color = Theme.line, Thickness = 1 }, wrap)

	local thumb = inst("Frame", {
		Size = UDim2.new(1 / n, -6 / n, 1, -6),
		Position = UDim2.new(0, 3, 0, 3),
		BackgroundColor3 = Theme.a1,
		BorderSizePixel = 0,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(0, 8) }, thumb)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a1, Color3.fromRGB(109, 92, 255)),
		Rotation = 160,
	}, thumb)

	local labels = {}

	for i, name in ipairs(options) do
		local btn = inst("TextButton", {
			Size = UDim2.new(1 / n, 0, 1, 0),
			Position = UDim2.new((i - 1) / n, 0, 0, 0),
			BackgroundTransparency = 1,
			Text = name,
			Font = Enum.Font.GothamBold,
			TextSize = 10,
			TextColor3 = Theme.dim,
			AutoButtonColor = false,
			ZIndex = 2,
		}, wrap)
		labels[i] = btn
	end

	local function apply(animate)
		local index = 1
		for i, name in ipairs(options) do
			if Config[cfgKey] == name then
				index = i
			end
		end
		local pos = UDim2.new((index - 1) / n, 3 - (6 / n) * (index - 1), 0, 3)
		if animate then
			tw(thumb, { Position = pos }, 0.24, Enum.EasingStyle.Quart)
		else
			thumb.Position = pos
		end
		for i, btn in ipairs(labels) do
			tw(btn, {
				TextColor3 = (i == index) and Color3.fromRGB(255, 255, 255) or Theme.dim,
			}, 0.18)
		end
	end

	for i, btn in ipairs(labels) do
		onClick(btn, function()
			Config[cfgKey] = options[i]
			apply(true)
			saveConfig()
			if onChange then
				onChange(options[i])
			end
		end)
	end

	apply(false)
	table.insert(UI.sync, function()
		apply(true)
	end)

	return wrap
end

local function makeSlider(parent, order, title, cfgKey, min, max, step, fmt, right)
	local wrap = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -70, 0, 12),
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	}, wrap)

	local chip = inst("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(66, 14),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Theme.text,
		Text = "",
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(0, 6) }, chip)
	inst("UIStroke", { Color = Theme.line, Thickness = 1 }, chip)

	local track = inst("Frame", {
		Position = UDim2.fromOffset(0, 19),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
	}, wrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, track)

	local fill = inst("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Theme.a1,
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a1, Theme.a2) }, fill)

	local knob = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, track)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)
	inst("UIStroke", { Color = Theme.a1, Transparency = 0.55, Thickness = 3 }, knob)

	local ticks = inst("Frame", {
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 8),
		BackgroundTransparency = 1,
	}, wrap)
	for i, label in ipairs({ tostring(min), tostring((min + max) / 2), tostring(max) }) do
		inst("TextLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(i == 1 and 0 or (i == 2 and 0.5 or 1), 0),
			Position = UDim2.new(i == 1 and 0 or (i == 2 and 0.5 or 1), 0, 0, 0),
			Size = UDim2.fromOffset(30, 8),
			Font = Enum.Font.GothamBold,
			TextSize = 7,
			TextColor3 = Theme.dim,
			Text = label,
		}, ticks)
	end

	local hitArea = inst("TextButton", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 10),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 10,
	}, wrap)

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
		chip.Text = fmt and fmt(v) or tostring(v)
		chip.TextColor3 = right and Theme.a2 or Theme.text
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

	return wrap
end

local function kvRow(parent, order, label)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -110, 1, 0),
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Theme.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = label,
	}, row)

	local chip = inst("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(96, 20),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 9,
		TextColor3 = Theme.text,
		Text = "-",
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(0, 7) }, chip)
	inst("UIStroke", { Color = Theme.line, Thickness = 1 }, chip)

	return chip
end

local function diagRow(parent, order, label)
	local row = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(58, 24),
		Font = Enum.Font.GothamBold,
		TextSize = 8,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = label,
	}, row)

	local dot = inst("Frame", {
		Position = UDim2.fromOffset(60, 10),
		Size = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Theme.warn,
		BorderSizePixel = 0,
	}, row)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)

	local value = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(72, 0),
		Size = UDim2.new(1, -72, 1, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 9.5,
		TextColor3 = Theme.a2,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "-",
	}, row)

	return dot, value
end

local function makeBtn(parent, order, text, style, fn)
	local colors = {
		pri = Theme.a1,
		normal = Theme.card3,
		danger = Theme.card3,
	}

	local btn = inst("TextButton", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = colors[style] or Theme.card3,
		BorderSizePixel = 0,
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		AutoButtonColor = false,
		LayoutOrder = order,
	}, parent)
	inst("UICorner", { CornerRadius = UDim.new(0, 10) }, btn)
	local stroke = inst("UIStroke", {
		Color = (style == "pri") and Theme.a1 or Theme.line,
		Transparency = (style == "pri") and 0.45 or 0,
		Thickness = 1,
	}, btn)
	if style == "pri" then
		inst("UIGradient", {
			Color = ColorSequence.new(Theme.a1, Color3.fromRGB(111, 91, 255)),
			Rotation = 160,
		}, btn)
	end

	btn.MouseEnter:Connect(function()
		if style == "danger" then
			btn.BackgroundColor3 = Color3.fromRGB(60, 30, 34)
			stroke.Color = Theme.bad
			stroke.Transparency = 0.5
		elseif style == "pri" then
			stroke.Transparency = 0.2
		else
			btn.BackgroundColor3 = Color3.fromRGB(36, 42, 56)
			stroke.Color = Theme.line2
		end
	end)

	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = colors[style] or Theme.card3
		stroke.Color = (style == "pri") and Theme.a1 or ((style == "danger") and Theme.line or Theme.line)
		stroke.Transparency = (style == "pri") and 0.45 or 0
	end)

	onClick(btn, fn)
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
	local win = inst("Frame", {
		Name = "Window",
		Size = UDim2.fromOffset(560, 566),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, gui)
	inst("UICorner", { CornerRadius = UDim.new(0, 18) }, win)
	inst("UIStroke", { Color = Theme.line2, Thickness = 1 }, win)

	local winScale = inst("UIScale", { Scale = 1 }, win)
	UI.window = win

	local function computeScale()
		local cam = workspace.CurrentCamera
		local vp = (cam and cam.ViewportSize) or Vector2.new(1280, 720)
		local sx = (vp.X - 16) / 560
		local sy = (vp.Y - 16) / 566
		local s = math.min(sx, sy, 1)
		if s < 0.5 then
			s = 0.5
		end
		return s
	end

	UI.computeScale = computeScale
	UI.baseScale = computeScale()

	UI.applyScale = function()
		local s = computeScale()
		UI.baseScale = s
		if UI.open then
			winScale.Scale = s
		end
	end

	--============================= RAIL ==============================
	local rail = inst("Frame", {
		Size = UDim2.fromOffset(60, 1),
		BackgroundColor3 = Theme.rail,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, win)
	inst("UIPadding", {
		PaddingTop = UDim.new(0, 13),
		PaddingBottom = UDim.new(0, 10),
	}, rail)
	inst("UIListLayout", {
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, rail)

	inst("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = Theme.line,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, rail)

	local logoWrap = inst("Frame", {
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, rail)
	inst("UICorner", { CornerRadius = UDim.new(0, 11) }, logoWrap)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a1, Theme.a2),
		Rotation = 35,
	}, logoWrap)
	inst("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBlack,
		TextSize = 17,
		TextColor3 = Color3.fromRGB(10, 12, 18),
		Text = "M",
	}, logoWrap)

	inst("Frame", {
		Size = UDim2.fromOffset(22, 1),
		BackgroundColor3 = Theme.line,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, rail)

	local navIcons = { iconRadar, iconMouse, iconSliders }
	local navs = {}
	local pages = {}

	local function iconParts(wrap)
		local list = {}
		for _, ch in ipairs(wrap:GetDescendants()) do
			if ch:IsA("UIStroke") then
				table.insert(list, { obj = ch, stroke = true, base = ch.Transparency })
			elseif ch:IsA("Frame") then
				table.insert(list, { obj = ch, stroke = false, base = ch.BackgroundTransparency })
			end
		end
		return list
	end

	local function paintIcon(nav, on)
		local color = on and Color3.fromRGB(255, 255, 255) or Theme.dim
		for _, p in ipairs(nav.parts) do
			if p.stroke then
				p.obj.Color = color
				p.obj.Transparency = on and math.max(0, p.base - 0.1) or p.base
			else
				p.obj.BackgroundColor3 = color
				p.obj.BackgroundTransparency = on and p.base or math.min(1, p.base + 0.2)
			end
		end
	end

	local function selectTab(index)
		for i, nav in ipairs(navs) do
			local on = (i == index)
			tw(nav.btn, {
				BackgroundColor3 = on and Color3.fromRGB(34, 30, 58) or Color3.fromRGB(20, 24, 34),
			}, 0.18)
			nav.stroke.Color = on and Theme.a1 or Theme.line
			nav.stroke.Transparency = on and 0.35 or 1
			paintIcon(nav, on)
			if pages[i] then
				pages[i].Visible = on
			end
		end
	end

	for i = 1, 3 do
		local btn = inst("TextButton", {
			Size = UDim2.fromOffset(38, 38),
			BackgroundColor3 = Color3.fromRGB(20, 24, 34),
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			LayoutOrder = i + 2,
		}, rail)
		inst("UICorner", { CornerRadius = UDim.new(0, 12) }, btn)
		local stroke = inst("UIStroke", { Color = Theme.line, Transparency = 1, Thickness = 1 }, btn)
		local icon = navIcons[i](btn)
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)

		local nav = { btn = btn, stroke = stroke, icon = icon }
		nav.parts = iconParts(icon)
		navs[i] = nav

		onClick(btn, function()
			selectTab(i)
		end)
	end

	inst("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Size = UDim2.new(0, 40, 0, 10),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 7,
		TextColor3 = Theme.dim,
		Text = "V3.0",
	}, rail)

	--============================= MAIN ==============================
	local main = inst("Frame", {
		Position = UDim2.fromOffset(60, 0),
		Size = UDim2.new(1, -60, 1, 0),
		BackgroundTransparency = 1,
	}, win)

	--============================ HEADER =============================
	local header = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 58),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, main)

	local hLine = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 0),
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
	}, hLine)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 12),
		Size = UDim2.fromOffset(200, 18),
		Font = Enum.Font.GothamBlack,
		TextSize = 14,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MATUSALEN",
	}, header)

	local sub = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 30),
		Size = UDim2.fromOffset(220, 12),
		Font = Enum.Font.GothamBold,
		TextSize = 8.5,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "BLADE BALL · CONTROL CENTER",
	}, header)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a2, Theme.dim) }, sub)

	local chipWrap = inst("Frame", {
		Position = UDim2.fromOffset(214, 17),
		Size = UDim2.fromOffset(78, 20),
		BackgroundColor3 = Theme.good,
		BackgroundTransparency = 0.9,
		BorderSizePixel = 0,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, chipWrap)
	local chipStroke = inst("UIStroke", { Color = Theme.good, Transparency = 0.72, Thickness = 1 }, chipWrap)

	local chipDot = inst("Frame", {
		Position = UDim2.fromOffset(8, 7.5),
		Size = UDim2.fromOffset(5, 5),
		BackgroundColor3 = Theme.good,
		BorderSizePixel = 0,
	}, chipWrap)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, chipDot)
	inst("UIStroke", { Color = Theme.good, Transparency = 0.5, Thickness = 4 }, chipDot)

	UI.chipText = inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(17, 0),
		Size = UDim2.new(1, -17, 1, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 7.5,
		TextColor3 = Theme.good,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ACTIVO",
	}, chipWrap)
	UI.chipDot = chipDot
	UI.chipStroke = chipStroke

	local minBtn = inst("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -40, 0, 15),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Text = "–",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = Theme.muted,
		AutoButtonColor = false,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 8) }, minBtn)
	inst("UIStroke", { Color = Theme.line, Thickness = 1 }, minBtn)

	local closeBtn = inst("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 15),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Theme.card2,
		BorderSizePixel = 0,
		Text = "×",
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextColor3 = Theme.muted,
		AutoButtonColor = false,
	}, header)
	inst("UICorner", { CornerRadius = UDim.new(0, 8) }, closeBtn)
	inst("UIStroke", { Color = Theme.line, Thickness = 1 }, closeBtn)

	makeDraggable(win, header)

	--============================= CUERPO ============================
	local body = inst("Frame", {
		Position = UDim2.fromOffset(0, 58),
		Size = UDim2.new(1, 0, 1, -96),
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, main)
	inst("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 4),
	}, body)

	local function makePage(index, visible)
		local page = inst("ScrollingFrame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.line2,
			ScrollBarImageTransparency = 0.2,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
			Visible = visible,
		}, body)
		inst("UIListLayout", {
			Padding = UDim.new(0, 7),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, page)
		pages[index] = page
		return page
	end

	--======================= PÁGINA 1 : PARRY =======================
	local pageParry = makePage(1, true)

	local cardA = makeCard(pageParry, 1, 158, true)

	local master = makeToggle(
		cardA,
		1,
		"AUTO PARRY",
		"Predicción por tasa de acercamiento",
		"autoParry",
		nil
	)
	master.Size = UDim2.new(1, 0, 0, 34)

	local live = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 96),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, cardA)

	-- radar
	local radar = inst("Frame", {
		Size = UDim2.fromOffset(96, 96),
		BackgroundColor3 = Color3.fromRGB(9, 13, 19),
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, live)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, radar)
	inst("UIStroke", { Color = Theme.a2, Transparency = 0.72, Thickness = 1 }, radar)

	for _, inset in ipairs({ 0.18, 0.34, 0.47 }) do
		local ring = inst("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1 - inset * 2, 0, 1 - inset * 2, 0),
			BackgroundTransparency = 1,
		}, radar)
		inst("UICorner", { CornerRadius = UDim.new(1, 0) }, ring)
		inst("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.93, Thickness = 1 }, ring)
	end

	inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.92, 0, 0, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, radar)
	inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 1, 0.92, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, radar)

	local sweepWrap = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, radar)

	local sweep = inst("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.46, 0, 0, 1.6),
		BackgroundColor3 = Theme.a2,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, sweepWrap)
	inst("UIGradient", {
		Color = ColorSequence.new(Theme.a2, Color3.fromRGB(34, 211, 238)),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.9),
			NumberSequenceKeypoint.new(1, 0.15),
		}),
	}, sweep)

	local sweepAngle = 0
	addConn(RunService.Heartbeat, function(dt)
		sweepAngle = (sweepAngle + dt * 138) % 360
		sweepWrap.Rotation = sweepAngle
	end)

	local meDot = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 4,
	}, radar)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, meDot)
	inst("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.7, Thickness = 5 }, meDot)

	local blip = inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.62, 0.36),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = Theme.good,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, radar)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, blip)
	local blipGlow = inst("UIStroke", { Color = Theme.good, Transparency = 0.65, Thickness = 6 }, blip)
	UI.blip = blip
	UI.blipGlow = blipGlow

	inst("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -3),
		Size = UDim2.fromOffset(60, 8),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 7,
		TextColor3 = Theme.a2,
		TextTransparency = 0.25,
		Text = "RADAR",
	}, radar)

	-- métricas
	local metrics = inst("Frame", {
		Position = UDim2.fromOffset(110, 2),
		Size = UDim2.new(1, -110, 1, -4),
		BackgroundTransparency = 1,
	}, live)
	inst("UIListLayout", {
		Padding = UDim.new(0, 5),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, metrics)

	local function makeMetric(order, label)
		local row = inst("Frame", {
			Size = UDim2.new(1, 0, 0, 15),
			BackgroundTransparency = 1,
			LayoutOrder = order,
		}, metrics)

		inst("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(52, 15),
			Font = Enum.Font.GothamBold,
			TextSize = 7.5,
			TextColor3 = Theme.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = label,
		}, row)

		return inst("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(52, 0),
			Size = UDim2.new(1, -52, 1, 0),
			Font = Enum.Font.GothamBlack,
			TextSize = 13,
			TextColor3 = Theme.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			RichText = true,
			Text = "--",
		}, row)
	end

	UI.mDist = makeMetric(1, "DISTANCIA")
	UI.mEta = makeMetric(2, "ETA")
	UI.mClose = makeMetric(3, "CIERRE")

	local meter = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = Theme.card3,
		BorderSizePixel = 0,
		LayoutOrder = 4,
	}, metrics)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, meter)
	local meterFill = inst("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Theme.a1,
		BorderSizePixel = 0,
	}, meter)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, meterFill)
	inst("UIGradient", { Color = ColorSequence.new(Theme.a2, Theme.a1) }, meterFill)
	UI.meter = meterFill

	local cardB = makeCard(pageParry, 2, 190, false)
	local _, presetLabel = cardTitle(cardB, 1, "Afinación", "PING MEDIO")
	UI.presetLabel = presetLabel

	makeSlider(cardB, 2, "Distancia de activación", "distance", 8, 60, 1, function(v)
		return string.format("%d studs", v)
	end)
	makeSlider(cardB, 3, "Ventana de parry", "window", 0.02, 0.30, 0.01, function(v)
		return string.format("%d ms", math.floor(v * 1000 + 0.5))
	end)
	makeSlider(cardB, 4, "Compensación de ping", "pingComp", 0, 2, 0.1, function(v)
		return string.format("x%.1f", v)
	end)

	local cardC = makeCard(pageParry, 3, 72, false)
	cardTitle(cardC, 1, "Modo de parry")
	makeSeg(cardC, 2, "mode", { "Preciso", "Híbrido", "Spam" })

	--====================== PÁGINA 2 : CLICKER ======================
	local pageClick = makePage(2, false)

	local cardD = makeCard(pageClick, 1, 120, true)
	makeToggle(
		cardD,
		1,
		"AUTO CLICKER",
		"4 métodos · PC, tablet y celular",
		"autoClick",
		nil
	)
	UI.clickState = kvRow(cardD, 2, "Estado")
	UI.clickCount = kvRow(cardD, 3, "Clics enviados")

	local cardE = makeCard(pageClick, 2, 86, false)
	cardTitle(cardE, 1, "Tasa de clics")
	makeSlider(cardE, 2, "Clicks por segundo", "cps", 1, 25, 1, function(v)
		return string.format("%d cps", v)
	end)

	local cardF = makeCard(pageClick, 3, 124, false)
	cardTitle(cardF, 1, "Atajos")
	kvRow(cardF, 2, "Auto-clicker").Text = Config.keyClick
	kvRow(cardF, 3, "Ventana").Text = Config.keyUI
	local parryRow = kvRow(cardF, 4, "Auto-parry")
	parryRow.Text = "matusalen"
	table.insert(UI.sync, function()
		parryRow.Text = "matusalen"
	end)

	local cardG = makeCard(pageClick, 4, 94, false)
	cardTitle(cardG, 1, "Método de clic")
	UI.clickMethod = kvRow(cardG, 2, "Método activo")
	kvRow(cardG, 3, "Zona del tap").Text = "50% · 75%"

	--======================= PÁGINA 3 : CONFIG ======================
	local pageCfg = makePage(3, false)

	local cardH = makeCard(pageCfg, 1, 72, true)
	cardTitle(cardH, 1, "Método de parry", "SI NO RESPONDE")
	makeSeg(cardH, 2, "parryMethod", { "Remoto", "Clic", "Ambos" })

	local cardI = makeCard(pageCfg, 2, 124, false)
	cardTitle(cardI, 1, "Diagnóstico en vivo")
	UI.diagBallDot, UI.diagBall = diagRow(cardI, 2, "PELOTA")
	UI.diagRemoteDot, UI.diagRemote = diagRow(cardI, 3, "REMOTO")
	UI.diagClickDot, UI.diagClick = diagRow(cardI, 4, "CLICK")

	local cardJ = makeCard(pageCfg, 3, 92, false)

	local rowA = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, cardJ)
	inst("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 7),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, rowA)

	local testParry = makeBtn(rowA, 1, "PROBAR PARRY", "pri", function()
		local method = fireParry()
		pushToast(method and ("Parry: " .. method) or "Sin remoto ni espada")
	end)
	testParry.Size = UDim2.new(0.5, -4, 1, 0)

	local testClick = makeBtn(rowA, 2, "PROBAR CLIC", "normal", function()
		local ok = doClick(true)
		pushToast(ok and ("Clic OK: " .. State.clickInfo) or "El clic falló")
	end)
	testClick.Size = UDim2.new(0.5, -4, 1, 0)

	local rowB = inst("Frame", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, cardJ)
	inst("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 7),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, rowB)

	local reBtn = makeBtn(rowB, 1, "PROBAR TODO", "normal", function()
		fullScan()
		discoverParry()

		local balls = State.ballsFound
		local remote = State.remoteInfo or "no encontrado"
		local method = fireParry()
		local clicked = doClick(true)

		print("[MATUSALEN] TEST · pelotas: " .. tostring(balls)
			.. " · remoto: " .. remote
			.. " · parry: " .. tostring(method)
			.. " · clic: " .. tostring(clicked) .. " (" .. tostring(State.clickInfo) .. ")")

		pushToast("Pelotas: " .. tostring(balls) .. " · Parry: " .. (method and "OK" or "NO"))
		task.delay(1.2, function()
			pushToast("Clic: " .. (clicked and (State.clickInfo or "OK") or "FALLÓ"))
		end)
	end)
	reBtn.Size = UDim2.new(0.5, -4, 1, 0)

	local closeScript = makeBtn(rowB, 2, "CERRAR SCRIPT", "danger", function()
		unload()
	end)
	closeScript.Size = UDim2.new(0.5, -4, 1, 0)

	--============================ FOOTER =============================
	local footer = inst("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.985,
		ZIndex = 2,
	}, main)

	inst("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Theme.line,
		BorderSizePixel = 0,
	}, footer)

	local function pill(order, label)
		local wrap = inst("Frame", {
			Position = UDim2.fromOffset(14 + (order - 1) * 78, 9),
			Size = UDim2.fromOffset(72, 20),
			BackgroundColor3 = Theme.card2,
			BorderSizePixel = 0,
		}, footer)
		inst("UICorner", { CornerRadius = UDim.new(0, 7) }, wrap)
		inst("UIStroke", { Color = Theme.line, Thickness = 1 }, wrap)

		inst("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.fromOffset(38, 20),
			Font = Enum.Font.GothamBold,
			TextSize = 7,
			TextColor3 = Theme.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = label,
		}, wrap)

		return inst("TextLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(30, 12),
			Font = Enum.Font.GothamBold,
			TextSize = 9,
			TextColor3 = Theme.text,
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "0",
		}, wrap)
	end

	UI.fParry = pill(1, "PARRY")
	UI.fPing = pill(2, "PING")
	UI.fFps = pill(3, "FPS")

	inst("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(180, 12),
		Font = Enum.Font.GothamBold,
		TextSize = 7.5,
		TextColor3 = Theme.dim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "MATUSALEN · SHIFT",
	}, footer)

	--========================== TOASTS ==============================
	local toastHost = inst("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 62),
		Size = UDim2.fromOffset(240, 100),
		BackgroundTransparency = 1,
		ZIndex = 20,
	}, main)
	inst("UIListLayout", {
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, toastHost)
	UI.toastHost = toastHost

	--========================== MINI PÍLDORA ========================
	local pillBtn = inst("TextButton", {
		Size = UDim2.fromOffset(190, 38),
		Position = UDim2.new(0.5, 0, 0, 12),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = Theme.bg,
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
		Visible = false,
	}, gui)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, pillBtn)
	inst("UIStroke", { Color = Theme.line2, Transparency = 0.1, Thickness = 1 }, pillBtn)

	local pillDot = inst("Frame", {
		Position = UDim2.fromOffset(14, 16),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Theme.good,
		BorderSizePixel = 0,
	}, pillBtn)
	inst("UICorner", { CornerRadius = UDim.new(1, 0) }, pillDot)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -92, 1, 0),
		Font = Enum.Font.GothamBlack,
		TextSize = 11,
		TextColor3 = Theme.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MATUSALEN",
	}, pillBtn)

	inst("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(56, 12),
		Font = Enum.Font.GothamBold,
		TextSize = 8,
		TextColor3 = Theme.a2,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "ABRIR",
	}, pillBtn)

	UI.pill = pillBtn

	local function setOpen(open)
		UI.open = open
		if open then
			pillBtn.Visible = false
			win.Visible = true
			winScale.Scale = UI.baseScale * 0.94
			tw(winScale, { Scale = UI.baseScale }, 0.28, Enum.EasingStyle.Back)
		else
			win.Visible = false
			pillBtn.Visible = true
		end
	end

	UI.setOpen = setOpen

	onClick(minBtn, function()
		setOpen(false)
	end)

	onClick(pillBtn, function()
		setOpen(true)
	end)

	onClick(closeBtn, function()
		setOpen(false)
	end)

	closeBtn.MouseEnter:Connect(function()
		tw(closeBtn, { BackgroundColor3 = Theme.bad }, 0.14)
		closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	end)
	closeBtn.MouseLeave:Connect(function()
		tw(closeBtn, { BackgroundColor3 = Theme.card2 }, 0.14)
		closeBtn.TextColor3 = Theme.muted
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

	winScale.Scale = UI.baseScale * 0.94
	tw(winScale, { Scale = UI.baseScale }, 0.32, Enum.EasingStyle.Back)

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
--  ARRANQUE
--====================================================================
buildUI()

pcall(fullScan)
pcall(discoverParry)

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

-- registro de pelotas por evento
addConn(workspace.DescendantAdded, function(obj)
	if obj:IsA("BasePart") then
		if not isMyPart(obj) and (hasBallName(obj.Name) or inBallFolder(obj)) then
			Ball.parts[obj] = true
		end
	elseif obj:IsA("Model") and (hasBallName(obj.Name) or inBallFolder(obj)) then
		local p = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
		if p and not isMyPart(p) then
			Ball.parts[p] = true
		end
	end
end)

--====================================================================
--  BUCLE PRINCIPAL
--====================================================================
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
local nextScan = 0
local nextScale = 0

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

local function ballTargetsMe(part)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("ObjectValue") and string.find(string.lower(child.Name), "target") then
			local v = child.Value
			if v then
				return (v == LocalPlayer or v == LocalPlayer.Character)
			end
		end
	end
	return nil
end

local function updateStats()
	if not UI.fParry then
		return
	end

	UI.fParry.Text = tostring(State.parries)
	UI.fPing.Text = string.format("%d", math.floor(State.ping + 0.5))
	UI.fFps.Text = tostring(State.fps)

	-- chip del header
	local st = "ACTIVO"
	local col = Theme.good

	if not Config.autoParry then
		st = "APAGADO"
		col = Theme.dim
	elseif State.status == "dead" then
		st = "SIN CHAR"
		col = Theme.warn
	elseif State.status == "noball" then
		st = "SIN PELOTA"
		col = Theme.warn
	elseif State.armed then
		st = "ARMADO"
		col = Theme.a2
	end

	UI.chipText.Text = st
	UI.chipText.TextColor3 = col
	if UI.chipDot then
		UI.chipDot.BackgroundColor3 = col
		UI.chipDot.UIStroke.Color = col
	end

	-- métricas en vivo
	local hasBall = State.ballsFound > 0
	local dist = State.ballDist
	local eta = State.eta
	local closing = State.closing

	if hasBall and dist < 900 then
		UI.mDist.Text = string.format("%d<font size='8' color='#5f6a80'> studs</font>", math.floor(dist + 0.5))
		UI.mDist.TextColor3 = (dist <= Config.distance) and Theme.bad
			or (dist <= Config.distance * 1.6) and Theme.warn
			or Theme.text

		if eta and eta < 90 then
			UI.mEta.Text = string.format("%.2f<font size='8' color='#5f6a80'> s</font>", eta)
		else
			UI.mEta.Text = "--"
		end
		UI.mEta.TextColor3 = (eta and eta <= Config.window * 2) and Theme.bad or Theme.text

		UI.mClose.Text = string.format("%d<font size='8' color='#5f6a80'> st/s</font>", math.floor(closing + 0.5))
		UI.mClose.TextColor3 = (closing > 3) and Theme.good or Theme.dim

		local alpha = math.clamp(1 - (dist / math.max(Config.distance * 1.6, 1)), 0, 1)
		UI.meter.Size = UDim2.new(alpha, 0, 1, 0)
		UI.meter.BackgroundColor3 = (dist <= Config.distance) and Theme.bad or Theme.a1
	else
		UI.mDist.Text = "--"
		UI.mDist.TextColor3 = Theme.dim
		UI.mEta.Text = "--"
		UI.mEta.TextColor3 = Theme.dim
		UI.mClose.Text = "--"
		UI.mClose.TextColor3 = Theme.dim
		UI.meter.Size = UDim2.new(0, 0, 1, 0)
	end

	-- radar: posición del blip
	if UI.blip then
		local p = math.clamp(dist / 40, 0.08, 1)
		local ang = math.rad(State.ballAngle or 35)
		UI.blip.Position = UDim2.fromScale(0.5 + math.cos(ang) * p * 0.44, 0.5 + math.sin(ang) * p * 0.44)
		local col2 = (dist <= Config.distance) and Theme.bad
			or (dist <= Config.distance * 1.6) and Theme.warn
			or Theme.good
		UI.blip.BackgroundColor3 = col2
		if UI.blipGlow then
			UI.blipGlow.Color = col2
			UI.blipGlow.Transparency = (dist <= Config.distance) and 0.35 or 0.65
		end
		UI.blip.Visible = hasBall
	end

	-- preset de ping
	if UI.presetLabel then
		if State.ping >= 120 then
			UI.presetLabel.Text = "PING ALTO"
		elseif State.ping >= 60 then
			UI.presetLabel.Text = "PING MEDIO"
		else
			UI.presetLabel.Text = "PING BAJO"
		end
	end

	-- diagnóstico
	if UI.diagBall then
		if hasBall then
			UI.diagBall.Text = State.ballName .. " · " .. string.format("%.0f", dist) .. " studs"
		else
			UI.diagBall.Text = "no detectada"
		end
		UI.diagBall.TextColor3 = hasBall and Theme.good or Theme.warn
		UI.diagBallDot.BackgroundColor3 = hasBall and Theme.good or Theme.warn

		UI.diagRemote.Text = State.remoteInfo
		local remoteOk = Parry.callers ~= nil and Parry.callers.Parent ~= nil
		UI.diagRemote.TextColor3 = remoteOk and Theme.good or Theme.warn
		UI.diagRemoteDot.BackgroundColor3 = remoteOk and Theme.good or Theme.warn

		UI.diagClick.Text = State.clickInfo
		local clickOk = State.clickInfo and State.clickInfo ~= "-"
			and string.find(State.clickInfo, "sin método") == nil
		UI.diagClick.TextColor3 = clickOk and Theme.good or Theme.warn
		UI.diagClickDot.BackgroundColor3 = clickOk and Theme.good or Theme.warn
	end

	-- clicker
	if UI.clickState then
		local on = Config.autoClick
		UI.clickState.Text = on and "ACTIVO" or "INACTIVO"
		UI.clickState.TextColor3 = on and Theme.good or Theme.muted
		UI.clickCount.Text = tostring(State.clicks)
		UI.clickMethod.Text = State.clickInfo or "-"
	end
end

local function onHeartbeat(dt)
	-- fps
	fpsAcc = fpsAcc + 1
	fpsTime = fpsTime + dt
	if fpsTime >= 0.5 then
		State.fps = math.floor(fpsAcc / fpsTime)
		fpsAcc = 0
		fpsTime = 0
	end

	-- ping
	if os.clock() >= nextPing then
		nextPing = os.clock() + 0.5
		if pingItem then
			pcall(function()
				State.ping = pingItem:GetValue()
			end)
		end
	end

	-- escala responsive
	if os.clock() >= nextScale then
		nextScale = os.clock() + 1
		if UI.computeScale and math.abs(UI.computeScale() - UI.baseScale) > 0.02 then
			UI.applyScale()
		end
	end

	-- clics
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

	-- auto parry
	if not Config.autoParry then
		State.armed = false
		State.status = "idle"
		State.ballDist = 999
		State.ballsFound = 0
	else
		local root = getRoot()
		if not root then
			State.status = "dead"
			State.armed = false
			State.ballDist = 999
		else
			if os.clock() >= nextScan then
				nextScan = os.clock() + 5
				if os.clock() - Ball.lastScan > 4.5 then
					fullScan()
				end
			end

			local rootPos = root.Position
			local list = candidates()
			local count = 0
			local best = nil
			local bestPart = nil
			local bestDist = 999

			for _, part in ipairs(list) do
				if part.Parent then
					local skip = false
					if Config.targeted then
						local aimed = ballTargetsMe(part)
						if aimed == false then
							skip = true
						end
					end
					if not skip then
						count = count + 1
						local tr = updateTrack(part, rootPos)
						if tr.dist < bestDist then
							bestDist = tr.dist
							bestPart = part
						end
						if tr.closing > 2 and tr.dist < 250 then
							if not best or tr.eta < best.eta then
								best = tr
								bestPart = part
							end
						elseif tr.dist < 14 then
							-- red de seguridad: pelota encima aunque la velocidad no se detecte
							if not best or tr.dist < best.dist then
								best = tr
								bestPart = part
							end
						end
					end
				end
			end

			State.ballsFound = count
			State.ballDist = bestDist
			State.status = (count > 0) and "alive" or "noball"

			if bestPart then
				State.ballName = bestPart.Name
				local delta = bestPart.Position - rootPos
				State.ballAngle = math.deg(math.atan(delta.Z, delta.X))
			end

			if best then
				State.eta = best.eta
				State.closing = best.closing
			else
				State.eta = 0
				State.closing = 0
			end

			if count == 0 then
				State.armed = false
			end

			if best then
				local window = Config.window + (State.ping / 1000) * Config.pingComp
				local doIt = false
				local d = best.dist

				if Config.mode == "Spam" then
					doIt = d <= Config.distance
				elseif Config.mode == "Preciso" then
					doIt = (d <= Config.distance)
						and (best.eta <= window * 1.6 or d <= Config.distance * 0.5)
				else
					-- Híbrido: distancia como regla principal + filtro de dirección
					doIt = (d <= Config.distance)
						and (best.closing > 3 or best.eta <= window or d <= Config.distance * 0.6)
				end

				State.armed = doIt

				if doIt and (os.clock() - lastParry) >= Config.cooldown then
					lastParry = os.clock()
					State.parries = State.parries + 1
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

ENV.Matusalen = {
	Config = Config,
	State = State,
	toggle = function()
		setAutoParry(not Config.autoParry)
	end,
	parry = fireParry,
	click = doClick,
	scan = fullScan,
	unload = unload,
}

notify("MATUSALEN", "v3.0 cargado · revisa CONFIG → DIAGNÓSTICO")

print("[MATUSALEN] v3.0 · pelotas: " .. tostring(State.ballsFound)
	.. " · remoto: " .. tostring(State.remoteInfo)
	.. " · trigger: matusalen")

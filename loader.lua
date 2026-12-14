--[[
	========================================================================
	  MATUSALEN • Loader
	  Descarga y ejecuta la última versión desde GitHub.
	------------------------------------------------------------------------
	  Pega UNA línea en tu ejecutor:

	  loadstring(game:HttpGet("https://raw.githubusercontent.com/lordsofthesea2-sudo/asd/main/Matusalen_BladeBall.lua"))()

	  Este archivo es la versión "a prueba de fallos": intenta varios
	  métodos de descarga y avisa si algo falla.
	========================================================================
]]

local URL = "https://raw.githubusercontent.com/lordsofthesea2-sudo/asd/main/Matusalen_BladeBall.lua"
local URL_CACHE = URL .. "?v=" .. tostring(os.time())

local function httpGet(url)
	-- 1) ejecutores tipo Synapse / Delta / Wave
	if type(syn) == "table" and type(syn.request) == "function" then
		local ok, res = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and res and res.Body then
			return res.Body
		end
	end
	-- 2) request universal
	if type(request) == "function" then
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and res and res.Body then
			return res.Body
		end
	end
	-- 3) http.request
	if type(http) == "table" and type(http.request) == "function" then
		local ok, res = pcall(http.request, { Url = url, Method = "GET" })
		if ok and res and res.Body then
			return res.Body
		end
	end
	-- 4) HttpGet estándar
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 100 then
		return body
	end
	return nil
end

local source = httpGet(URL_CACHE)

if not source or #source < 100 then
	source = httpGet(URL)
end

if not source or #source < 100 then
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", {
			Title = "MATUSALEN",
			Text = "No se pudo descargar el script (revisa tu conexión).",
			Duration = 4,
		})
	end)
	error("[MATUSALEN] Descarga fallida. Abre el link en el navegador o pega el .lua directamente.")
end

local chunk, err = loadstring(source)
if not chunk then
	error("[MATUSALEN] Error de sintaxis al compilar: " .. tostring(err))
end

local ok, runErr = pcall(chunk)
if not ok then
	error("[MATUSALEN] Error al ejecutar: " .. tostring(runErr))
end

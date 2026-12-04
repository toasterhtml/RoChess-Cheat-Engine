--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer

local API_KEY = "637a531d49bdbb9982525c2d1f72e281"
local ENDPOINT = "https://api.aimlapi.com/v1/chat/completions"
local MODEL_ID = "openai/gpt-4o-mini"

local env = getgenv and getgenv() or _G
if env.__ROCHESS_FULL_CLEANUP then
	pcall(env.__ROCHESS_FULL_CLEANUP)
end
local function getUiRoots(): { Instance }
	local roots: { Instance } = {}
	if gethui then
		local ok, hui = pcall(gethui)
		if ok and typeof(hui) == "Instance" then
			table.insert(roots, hui)
		end
	end
	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		table.insert(roots, playerGui)
	end
	return roots
end

local overlayGui = Instance.new("ScreenGui")
overlayGui.Name = "RoChess2dMoveOverlay"
overlayGui.ResetOnSpawn = false
overlayGui.IgnoreGuiInset = true
overlayGui.DisplayOrder = 999

for _, root in ipairs(getUiRoots()) do
	local ok = pcall(function()
		overlayGui.Parent = root
	end)
	if ok and overlayGui.Parent == root then
		break
	end
end

local function clear2dArrow()
	for _, child in ipairs(overlayGui:GetChildren()) do
		child:Destroy()
	end
end
local function findSquareGui(squareName: string): GuiObject?
	local variants = { squareName, string.upper(squareName), string.lower(squareName) }
	for _, root in ipairs(getUiRoots()) do
		for _, name in ipairs(variants) do
			local found = root:FindFirstChild(name, true)
			if found and found:IsA("GuiObject") then
				return found
			end
		end
	end
	return nil
end

local function draw2dArrow(fromObj: GuiObject, toObj: GuiObject, color: Color3?)
	clear2dArrow()

	local activeColor = color or Color3.fromRGB(0, 230, 120)
	local p1 = fromObj.AbsolutePosition + (fromObj.AbsoluteSize * 0.5)
	local p2 = toObj.AbsolutePosition + (toObj.AbsoluteSize * 0.5)
	local delta = p2 - p1
	local dist = delta.Magnitude
	if dist < 4 then
		return
	end

	local angleDeg = math.deg(math.atan2(delta.Y, delta.X))
	local mid = (p1 + p2) * 0.5

	local shaft = Instance.new("Frame")
	shaft.Name = "MoveArrowShaft"
	shaft.AnchorPoint = Vector2.new(0.5, 0.5)
	shaft.Position = UDim2.fromOffset(mid.X, mid.Y)
	shaft.Size = UDim2.fromOffset(dist, 5)
	shaft.Rotation = angleDeg
	shaft.BackgroundColor3 = activeColor
	shaft.BorderSizePixel = 0
	shaft.Parent = overlayGui

	local tip = Instance.new("TextLabel")
	tip.Name = "MoveArrowTip"
	tip.AnchorPoint = Vector2.new(0.5, 0.5)
	tip.Position = UDim2.fromOffset(p2.X, p2.Y)
	tip.Size = UDim2.fromOffset(26, 26)
	tip.Rotation = angleDeg
	tip.BackgroundTransparency = 1
	tip.Text = "➤"
	tip.TextColor3 = activeColor
	tip.TextScaled = true
	tip.Font = Enum.Font.GothamBold
	tip.Parent = overlayGui
end

local function show2dMoveArrow(fromSq: string, toSq: string)
	local fromObj = findSquareGui(fromSq)
	local toObj = findSquareGui(toSq)
	if not fromObj or not toObj then
		warn("Не найдены 2D-клетки:", fromSq, toSq)
		return
	end
	draw2dArrow(fromObj, toObj, Color3.fromRGB(0, 230, 120))
end
-- Собирает текстовый слепок видимых элементов доски/клеток в UI для передачи модели
local function collectUiBoardSnapshot(): string
	local lines: { string } = {}
	for _, root in ipairs(getUiRoots()) do
		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("GuiObject") and desc.Visible then
				local n = desc.Name
				if string.match(n, "^[A-Ha-h][1-8]$") then
					local pieceInfo = ""
					for _, child in ipairs(desc:GetDescendants()) do
						if child:IsA("ImageLabel") and child.Image ~= "" then
							pieceInfo = child.Image
							break
						elseif child:IsA("TextLabel") and child.Text ~= "" then
							pieceInfo = child.Text
							break
						end
					end
					table.insert(lines, string.upper(n) .. ":" .. (pieceInfo ~= "" and pieceInfo or "empty"))
				end
			end
		end
	end
	return table.concat(lines, ", ")
end
local function getRequestFn()
	if typeof(request) == "function" then
		return request
	end
	if typeof(http_request) == "function" then
		return http_request
	end
	if type(syn) == "table" and typeof(syn.request) == "function" then
		return syn.request
	end
	if type(http) == "table" and typeof(http.request) == "function" then
		return http.request
	end
	return nil
end

local function fetchBestUciMove(positionOrSnapshot: string): string?
	local req = getRequestFn()
	if typeof(req) ~= "function" then
		warn("HTTP-функция в экзекуторе равна nil — вызови ApplyBestMoveFromUci('e2e4') напрямую")
		return nil
	end

	local ok, res = pcall(req, {
		Url = ENDPOINT,
		Method = "POST",
		Headers = {
			["Authorization"] = "Bearer " .. API_KEY,
			["Content-Type"] = "application/json",
		},
		Body = HttpService:JSONEncode({
			model = MODEL_ID,
			temperature = 0.1,
			max_tokens = 16,
			messages = {
				{
					role = "system",
					content = "Return ONLY the best chess move in UCI format like e2e4. No extra text.",
				},
				{
					role = "user",
					content = "Board state: " .. positionOrSnapshot,
				},
			},
		}),
	})

	if not ok or type(res) ~= "table" or type(res.Body) ~= "string" then
		warn("Ошибка запроса к AIML API:", res)
		return nil
	end

	local decodedOk, data = pcall(function()
		return HttpService:JSONDecode(res.Body)
	end)

	if decodedOk and type(data) == "table" and data.choices and data.choices[1] and data.choices[1].message then
		local text = tostring(data.choices[1].message.content or "")
		return string.match(string.lower(text), "[a-h][1-8][a-h][1-8][qrbn]?")
	end

	warn("Неожиданный ответ API:", res.Body)
	return nil
end
local function applyBestMoveFromUci(uci: string)
	if type(uci) ~= "string" then
		return
	end
	local clean = string.match(string.lower(uci), "[a-h][1-8][a-h][1-8][qrbn]?")
	if not clean then
		warn("Неверный UCI-ход:", uci)
		return
	end
	show2dMoveArrow(string.sub(clean, 1, 2), string.sub(clean, 3, 4))
end

local function updateBestMoveFromUi()
	local snapshot = collectUiBoardSnapshot()
	local inputStr = if #snapshot > 0 then snapshot else "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
	local move = fetchBestUciMove(inputStr)
	if move then
		applyBestMoveFromUci(move)
	end
end

local function cleanup()
	clear2dArrow()
	overlayGui:Destroy()
end

env.__ROCHESS_FULL_CLEANUP = cleanup
env.ApplyBestMoveFromUci = applyBestMoveFromUci
env.UpdateBestMoveFromUi = updateBestMoveFromUi
env.ClearRoChess2dArrow = clear2dArrow

-- Безопасный запуск без падения, если HTTP в экзекуторе недоступен
task.spawn(function()
	updateBestMoveFromUi()
end)
	

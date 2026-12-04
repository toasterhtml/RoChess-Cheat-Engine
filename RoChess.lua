--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer

local CHESSVOX_URL = "https://chessvox.com/api/v1/best-move"
local FALLBACK_URL = "https://chess-api.com/v1"
local START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

local env: { [any]: any } = (typeof(getgenv) == "function" and getgenv()) or _G
if typeof(env.__ROCHESS_FREE_CLEANUP) == "function" then
	pcall(env.__ROCHESS_FREE_CLEANUP)
end
local function getUiRoots(): { Instance }
	local roots: { Instance } = {}
	if typeof(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and typeof(hui) == "Instance" then
			table.insert(roots, hui)
		end
	end
	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:FindFirstChild("PlayerGui")
	if typeof(playerGui) == "Instance" then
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
		warn("2D squares not found:", fromSq, toSq)
		return
	end
	draw2dArrow(fromObj, toObj, Color3.fromRGB(0, 230, 120))
end
local function getRequestFn(): ((any) -> any)?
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

local function extractUci(data: any): string?
	if type(data) ~= "table" then
		return nil
	end
	if type(data.from) == "string" and type(data.to) == "string" then
		return string.lower(data.from .. data.to)
	end
	if type(data.best_move) == "string" then
		return string.match(string.lower(data.best_move), "[a-h][1-8][a-h][1-8][qrbn]?")
	end
	if type(data.move) == "string" then
		return string.match(string.lower(data.move), "[a-h][1-8][a-h][1-8][qrbn]?")
	end
	if type(data.lan) == "string" then
		return string.match(string.lower(data.lan), "[a-h][1-8][a-h][1-8][qrbn]?")
	end
	return nil
end

local function fetchBestUciMove(fenInput: string?): string?
	local req = getRequestFn()
	if typeof(req) ~= "function" then
		warn("HTTP function is nil in executor")
		return nil
	end

	local fen = if type(fenInput) == "string" and string.find(fenInput, "/")
		then fenInput
		else START_FEN

	-- 1) Бесплатный Stockfish endpoint ChessVox без ключа (depth 1..16)
	local encodedFen = HttpService:UrlEncode(fen)
	local okVox, resVox = pcall(req, {
		Url = CHESSVOX_URL .. "?fen=" .. encodedFen .. "&depth=12",
		Method = "GET",
	})
	if okVox and type(resVox) == "table" and type(resVox.Body) == "string" and #resVox.Body > 0 then
		local decOk, data = pcall(function()
			return HttpService:JSONDecode(resVox.Body)
		end)
		local move = decOk and extractUci(data) or nil
		if move then
			return move
		end
	end

	-- 2) Запасной бесплатный Stockfish API
	local encodeOk, bodyStr = pcall(function()
		return HttpService:JSONEncode({ fen = fen })
	end)
	if encodeOk and type(bodyStr) == "string" then
		local okFb, resFb = pcall(req, {
			Url = FALLBACK_URL,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = bodyStr,
		})
		if okFb and type(resFb) == "table" and type(resFb.Body) == "string" then
			local decOk, data = pcall(function()
				return HttpService:JSONDecode(resFb.Body)
			end)
			local move = decOk and extractUci(data) or nil
			if move then
				return move
			end
		end
	end

	warn("Free chess APIs did not return a move")
	return nil
	end
	local function applyBestMoveFromUci(uci: string)
	if type(uci) ~= "string" then
		return
	end
	local clean = string.match(string.lower(uci), "[a-h][1-8][a-h][1-8][qrbn]?")
	if not clean then
		warn("Invalid UCI move:", uci)
		return
	end
	show2dMoveArrow(string.sub(clean, 1, 2), string.sub(clean, 3, 4))
end

local function updateBestMoveArrowByFen(fen: string?)
	local move = fetchBestUciMove(fen)
	if type(move) == "string" then
		applyBestMoveFromUci(move)
	end
end

local function cleanup()
	clear2dArrow()
	pcall(function()
		overlayGui:Destroy()
	end)
end

env.__ROCHESS_FREE_CLEANUP = cleanup
env.ApplyBestMoveFromUci = applyBestMoveFromUci
env.UpdateBestMoveArrowByFen = updateBestMoveArrowByFen
env.ClearRoChess2dArrow = clear2dArrow

task.spawn(function()
	pcall(updateBestMoveArrowByFen, START_FEN)
end)
	

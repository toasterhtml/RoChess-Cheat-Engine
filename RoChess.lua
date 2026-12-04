--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

export type HttpRequestPayload = {
	Url: string,
	Method: string,
	Headers: { [string]: string }?,
	Body: string?,
}

export type HttpResponse = {
	Success: boolean?,
	StatusCode: number?,
	Body: string?,
}

export type HttpRequestFn = (payload: HttpRequestPayload) -> HttpResponse?

local localPlayer: Player = Players.LocalPlayer
local CHESSVOX_URL: string = "https://chessvox.com/api/v1/best-move"
local FALLBACK_URL: string = "https://chess-api.com/v1"
local START_FEN: string = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

local env: { [any]: any } = (typeof(getgenv) == "function" and getgenv()) or _G
if typeof(env.__ROCHESS_FULL_FIXED_CLEANUP) == "function" then
	pcall(env.__ROCHESS_FULL_FIXED_CLEANUP)
end
local function getUiRoots(): { Instance }
	local roots: { Instance } = {}
	if typeof(gethui) == "function" then
		local ok: boolean, hui: any = pcall(gethui)
		if ok and typeof(hui) == "Instance" then
			table.insert(roots, hui)
		end
	end

	local playerGui: Instance? = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:FindFirstChild("PlayerGui")
	if typeof(playerGui) == "Instance" then
		table.insert(roots, playerGui)
	end

	return roots
end

local overlayGui: ScreenGui = Instance.new("ScreenGui")
overlayGui.Name = "RoChess2dMoveOverlay"
overlayGui.ResetOnSpawn = false
overlayGui.IgnoreGuiInset = true
overlayGui.DisplayOrder = 9999

for _, root: Instance in ipairs(getUiRoots()) do
	local ok: boolean = pcall(function()
		overlayGui.Parent = root
	end)
	if ok and overlayGui.Parent == root then
		print("[RoChess] Overlay mounted in:", root:GetFullName())
		break
	end
end

local function clearGuiArrow(): ()
	for _, child: Instance in ipairs(overlayGui:GetChildren()) do
		if child:IsA("GuiObject") and string.find(child.Name, "^RoChessArrow") then
			child:Destroy()
		end
	end
end

local function findSquareGui(squareName: string): GuiObject?
	local variants: { string } = { squareName, string.upper(squareName), string.lower(squareName) }
	for _, root: Instance in ipairs(getUiRoots()) do
		for _, variant: string in ipairs(variants) do
			local found: Instance? = root:FindFirstChild(variant, true)
			if found and found:IsA("GuiObject") then
				return found
			end
		end
	end
	return nil
end

local function drawGuiArrow(fromObj: GuiObject, toObj: GuiObject, color: Color3?): ()
	clearGuiArrow()

	local arrowColor: Color3 = color or Color3.fromRGB(0, 235, 130)
	local p1: Vector2 = fromObj.AbsolutePosition + (fromObj.AbsoluteSize * 0.5)
	local p2: Vector2 = toObj.AbsolutePosition + (toObj.AbsoluteSize * 0.5)
	local delta: Vector2 = p2 - p1
	local distance: number = delta.Magnitude
	if distance < 4 then
		warn("[RoChess] Arrow distance too short:", distance)
		return
	end

	local angleDeg: number = math.deg(math.atan2(delta.Y, delta.X))
	local headSize: number = math.clamp(math.min(fromObj.AbsoluteSize.X, fromObj.AbsoluteSize.Y) * 0.42, 16, 34)
	local shaftLength: number = math.max(4, distance - (headSize * 0.65))
	local shaftMid: Vector2 = p1 + (delta.Unit * (shaftLength * 0.5))

	local shaft: Frame = Instance.new("Frame")
	shaft.Name = "RoChessArrowShaft"
	shaft.AnchorPoint = Vector2.new(0.5, 0.5)
	shaft.Position = UDim2.fromOffset(shaftMid.X, shaftMid.Y)
	shaft.Size = UDim2.fromOffset(shaftLength, 6)
	shaft.Rotation = angleDeg
	shaft.BackgroundColor3 = arrowColor
	shaft.BorderSizePixel = 0
	shaft.ZIndex = 10
	shaft.Parent = overlayGui

	local corner: UICorner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = shaft

	local tip: TextLabel = Instance.new("TextLabel")
	tip.Name = "RoChessArrowHead"
	tip.AnchorPoint = Vector2.new(0.5, 0.5)
	tip.Position = UDim2.fromOffset(p2.X, p2.Y)
	tip.Size = UDim2.fromOffset(headSize, headSize)
	tip.Rotation = angleDeg
	tip.BackgroundTransparency = 1
	tip.Text = "▸"
	tip.TextColor3 = arrowColor
	tip.TextScaled = true
	tip.Font = Enum.Font.GothamBold
	tip.ZIndex = 11
	tip.Parent = overlayGui
end

local function show2dMoveArrow(fromSq: string, toSq: string): ()
	local fromObj: GuiObject? = findSquareGui(fromSq)
	local toObj: GuiObject? = findSquareGui(toSq)
	if not fromObj or not toObj then
		warn("[RoChess] Squares not found in UI:", fromSq, toSq)
		return
	end
	drawGuiArrow(fromObj, toObj, Color3.fromRGB(0, 235, 130))
	print("[RoChess] Drew GUI arrow:", string.upper(fromSq), "->", string.upper(toSq))
end
local function getRequestFn(): HttpRequestFn?
	if typeof(request) == "function" then
		return request :: HttpRequestFn
	end
	if typeof(http_request) == "function" then
		return http_request :: HttpRequestFn
	end
	if type(syn) == "table" and typeof(syn.request) == "function" then
		return syn.request :: HttpRequestFn
	end
	if type(http) == "table" and typeof(http.request) == "function" then
		return http.request :: HttpRequestFn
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
	local req: HttpRequestFn? = getRequestFn()
	if not req then
		warn("[RoChess] HTTP request function is nil; test UI with ApplyBestMoveFromUci('e2e4')")
		return nil
	end

	local fen: string = if type(fenInput) == "string" and string.find(fenInput, "/")
		then fenInput
		else START_FEN

	local encodedFen: string = HttpService:UrlEncode(fen)
	local okVox: boolean, resVox: any = pcall(req, {
		Url = CHESSVOX_URL .. "?fen=" .. encodedFen .. "&depth=12",
		Method = "GET",
	})

	if okVox and type(resVox) == "table" and type(resVox.Body) == "string" and #resVox.Body > 0 then
		if string.find(resVox.Body, "504 Gateway Time%-out") then
			warn("[RoChess] ChessVox 504 timeout")
		else
			local decOk: boolean, data: any = pcall(function()
				return HttpService:JSONDecode(resVox.Body)
			end)
			local move: string? = if decOk then extractUci(data) else nil
			if move then
				print("[RoChess] Move from ChessVox:", move)
				return move
			end
		end
	else
		warn("[RoChess] ChessVox request failed:", okVox, resVox)
	end

	local encodeOk: boolean, bodyStr: any = pcall(function()
		return HttpService:JSONEncode({ fen = fen })
	end)

	if encodeOk and type(bodyStr) == "string" then
		for attempt: number = 1, 2 do
			local okFb: boolean, resFb: any = pcall(req, {
				Url = FALLBACK_URL,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = bodyStr,
			})
			if okFb and type(resFb) == "table" and type(resFb.Body) == "string" then
				if string.find(resFb.Body, "504 Gateway Time%-out") then
					warn("[RoChess] Fallback 504 timeout, attempt", attempt)
					if attempt < 2 then
						task.wait(1.5)
						continue
					end
				end
				local decOk: boolean, data: any = pcall(function()
					return HttpService:JSONDecode(resFb.Body)
				end)
				local move: string? = if decOk then extractUci(data) else nil
				if move then
					print("[RoChess] Move from fallback:", move)
					return move
				end
			else
				warn("[RoChess] Fallback request failed:", okFb, resFb)
				if attempt < 2 then
					task.wait(1.5)
				end
			end
		end
	end

	warn("[RoChess] Could not retrieve a move from free APIs")
	return nil
			end
			local function applyBestMoveFromUci(uci: string): ()
	if type(uci) ~= "string" then
		return
	end
	local clean: string? = string.match(string.lower(uci), "[a-h][1-8][a-h][1-8][qrbn]?")
	if not clean then
		warn("[RoChess] Invalid UCI move:", uci)
		return
	end
	show2dMoveArrow(string.sub(clean, 1, 2), string.sub(clean, 3, 4))
end

local function updateBestMoveArrowByFen(fen: string?): ()
	local move: string? = fetchBestUciMove(fen)
	if type(move) == "string" then
		applyBestMoveFromUci(move)
	end
end

local function cleanup(): ()
	clearGuiArrow()
	pcall(function()
		overlayGui:Destroy()
	end)
end

env.__ROCHESS_FULL_FIXED_CLEANUP = cleanup
env.ApplyBestMoveFromUci = applyBestMoveFromUci
env.UpdateBestMoveArrowByFen = updateBestMoveArrowByFen
env.ClearRoChess2dArrow = clearGuiArrow

task.spawn(function()
	local ok: boolean, err: any = pcall(updateBestMoveArrowByFen, START_FEN)
	if not ok then
		warn("[RoChess] Startup error:", err)
	end
end)
			

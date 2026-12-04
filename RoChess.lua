--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer

local API_KEY = "637a531d49bdbb9982525c2d1f72e281"
local ENDPOINT = "https://api.aimlapi.com/v1/chat/completions"
local MODEL_ID = "openai/gpt-4o-mini"

local env = getgenv and getgenv() or _G
if env.__ROCHESS_2D_ARROW_CLEANUP then
	pcall(env.__ROCHESS_2D_ARROW_CLEANUP)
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
local function applyBestMoveFromUci(uci: string)
	local clean = string.match(string.lower(uci), "[a-h][1-8][a-h][1-8][qrbn]?")
	if not clean then
		warn("Неверный UCI-ход:", uci)
		return
	end
	show2dMoveArrow(string.sub(clean, 1, 2), string.sub(clean, 3, 4))
end

local function updateBestMoveArrowByFen(fen: string)
	local move = fetchBestUciMove(fen)
	if move then
		applyBestMoveFromUci(move)
	end
end

local function cleanup()
	clear2dArrow()
	overlayGui:Destroy()
end

env.__ROCHESS_2D_ARROW_CLEANUP = cleanup
env.ApplyBestMoveFromUci = applyBestMoveFromUci
env.UpdateBestMoveArrowByFen = updateBestMoveArrowByFen
env.ClearRoChess2dArrow = clear2dArrow

updateBestMoveArrowByFen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")

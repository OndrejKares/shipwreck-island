--[[
	Main client script: the on-screen UI.
	- Shows what you're carrying, with a drop button (G key, or a button on mobile).
	- Shows short messages from the server (e.g. "Your hands are full").
	The server decides everything; this script only shows things and sends requests.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local player = Players.LocalPlayer

-- UI setup ---------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "ShipwreckHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function makeLabel(name: string, position: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = position
	label.Size = UDim2.fromOffset(420, 56)
	label.BackgroundColor3 = Color3.fromRGB(40, 50, 45)
	label.BackgroundTransparency = 0.25
	label.TextColor3 = Color3.fromRGB(245, 240, 225)
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 18
	label.TextWrapped = true
	label.Visible = false
	label.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = label
	return label
end

local carryLabel = makeLabel("CarryLabel", UDim2.new(0.5, 0, 1, -90))
local messageLabel = makeLabel("MessageLabel", UDim2.new(0.5, 0, 0, 70))

-- Carrying ----------------------------------------------------------------

local DROP_ACTION = "DropItem"

local function onDropAction(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		Remotes.DropItem:FireServer()
	end
	return Enum.ContextActionResult.Sink
end

local function onCarryingChanged()
	local material = player:GetAttribute("Carrying")
	if material then
		carryLabel.Text = `Carrying: {material}   ({Config.Carry.DropKey.Name} to drop)`
		carryLabel.Visible = true
		-- `true` also adds a touch button for phones and tablets
		ContextActionService:BindAction(DROP_ACTION, onDropAction, true, Config.Carry.DropKey)
		ContextActionService:SetTitle(DROP_ACTION, "Drop")
	else
		carryLabel.Visible = false
		ContextActionService:UnbindAction(DROP_ACTION)
	end
end

player:GetAttributeChangedSignal("Carrying"):Connect(onCarryingChanged)
onCarryingChanged()

-- Messages from the server --------------------------------------------------

local messageCount = 0

Remotes.Notify.OnClientEvent:Connect(function(text: string)
	messageCount += 1
	local thisMessage = messageCount
	messageLabel.Text = text
	messageLabel.Visible = true
	task.delay(3, function()
		-- Only hide it if no newer message replaced it
		if messageCount == thisMessage then
			messageLabel.Visible = false
		end
	end)
end)

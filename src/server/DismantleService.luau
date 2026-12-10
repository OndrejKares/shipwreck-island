--[[
	DismantleService
	Wreck pieces you can take apart.

	In Studio, give a wreck piece (a Part, or a Model with parts) the tag "Dismantle"
	and these attributes:
	  Material (string)  "Wood" or "Cloth"
	  Amount   (number)  how many items it drops, e.g. 3
	  HoldTime (number)  optional, seconds to hold the key (otherwise worked out from Amount)

	The player holds the prompt key; the piece disappears and drops items.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CarryService = require(script.Parent.CarryService)
local getSaveId = require(script.Parent.SaveId)

local DismantleService = {}

local removedIds: { [string]: boolean } = {} -- pieces already taken apart (from this session or the save)
local seenIds: { [string]: Instance } = {}

-- The part that holds the prompt: the piece itself, or a part inside a model.
local function getMainPart(piece: Instance): BasePart?
	if piece:IsA("BasePart") then
		return piece
	elseif piece:IsA("Model") then
		return piece.PrimaryPart or piece:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function setupPiece(piece: Instance)
	-- Ignore tagged templates kept in ServerStorage etc.
	if not piece:IsDescendantOf(workspace) then
		return
	end

	local id = getSaveId(piece)
	if removedIds[id] then
		piece:Destroy() -- already taken apart in an earlier session
		return
	end
	if seenIds[id] and seenIds[id] ~= piece then
		warn(`[DismantleService] Two pieces share the id "{id}". Move one or give it a SaveId attribute.`)
	end
	seenIds[id] = piece

	local material = piece:GetAttribute("Material")
	if typeof(material) ~= "string" or not Config.Materials[material] then
		warn(`[DismantleService] {piece:GetFullName()} needs a Material attribute (e.g. "Wood").`)
		return
	end

	local mainPart = getMainPart(piece)
	if not mainPart then
		warn(`[DismantleService] {piece:GetFullName()} has no part to put the prompt on.`)
		return
	end

	local amount = piece:GetAttribute("Amount") or Config.Dismantle.DefaultAmount
	local holdTime = piece:GetAttribute("HoldTime")
		or (Config.Dismantle.BaseHoldTime + Config.Dismantle.HoldTimePerItem * amount)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DismantlePrompt"
	prompt.ActionText = "Take apart"
	prompt.ObjectText = `{amount} {material}`
	prompt.HoldDuration = holdTime
	prompt.MaxActivationDistance = Config.Dismantle.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = mainPart

	local done = false
	prompt.Triggered:Connect(function()
		if done then
			return
		end
		done = true

		local position = mainPart.Position
		removedIds[id] = true
		piece:Destroy()
		CarryService.SpawnItems(material, amount, position)
	end)
end

-- Save support
function DismantleService.GetSaveData()
	local list = {}
	for id in removedIds do
		table.insert(list, id)
	end
	return list
end

function DismantleService.ApplySave(list)
	for _, id in list do
		removedIds[id] = true
	end
end

function DismantleService.Start()
	for _, piece in CollectionService:GetTagged(Config.Tags.Dismantle) do
		setupPiece(piece)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.Dismantle):Connect(setupPiece)
end

return DismantleService

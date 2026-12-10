--[[
	CarryService
	Loose items on the ground, picking them up, holding one at a time, and dropping them.

	Every loose item lives in Workspace/Items. An item is a single part with a
	"Material" attribute (e.g. "Wood"). If ServerStorage/Items has a part named
	after the material, that part is cloned; otherwise a plain colored block is used.

	The player's "Carrying" attribute holds the material in their hands (or nil),
	so the client can show it on screen without any extra remote.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local CarryService = {}

local itemsFolder = Instance.new("Folder")
itemsFolder.Name = "Items"
itemsFolder.Parent = workspace

local carried: { [Player]: BasePart } = {} -- the item each player is holding

local function notify(player: Player, text: string)
	Remotes.Notify:FireClient(player, text)
end

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Makes a new loose item at a position and gives it a "Pick up" prompt.
local function createItem(material: string, position: Vector3): BasePart?
	local info = Config.Materials[material]
	if not info then
		warn("[CarryService] Unknown material:", material)
		return nil
	end

	local templates = ServerStorage:FindFirstChild("Items")
	local template = templates and templates:FindFirstChild(material)

	local item: BasePart
	if template and template:IsA("BasePart") then
		item = template:Clone()
	else
		local part = Instance.new("Part")
		part.Size = info.Size
		part.Color = info.Color
		part.Material = Enum.Material.SmoothPlastic
		item = part
	end

	item.Name = material
	item.Anchored = false
	item.CanCollide = true
	item:SetAttribute("Material", material)
	-- A small random turn so a pile of items doesn't look like a stack of clones
	item.CFrame = CFrame.new(position) * CFrame.Angles(0, math.random() * math.pi * 2, 0)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = "Pick up"
	prompt.ObjectText = material
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Carry.PickupDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = item
	prompt.Triggered:Connect(function(player)
		CarryService.PickUp(player, item)
	end)

	item.Parent = itemsFolder
	return item
end

-- Spawns `amount` items of a material around a position (used by DismantleService).
function CarryService.SpawnItems(material: string, amount: number, position: Vector3)
	for _ = 1, amount do
		local jitter = Vector3.new(math.random() * 3 - 1.5, 1 + math.random(), math.random() * 3 - 1.5)
		createItem(material, position + jitter)
	end
end

function CarryService.PickUp(player: Player, item: BasePart)
	if carried[player] then
		notify(player, "Your hands are full. Bring it to a build site, or press G to drop it.")
		return
	end
	if item:GetAttribute("CarriedBy") or item.Parent ~= itemsFolder then
		return -- already picked up or gone
	end
	local root = getRoot(player)
	if not root then
		return
	end

	-- Stick the item in front of the player with a weld
	item.CanCollide = false
	item.Massless = true
	item.CFrame = root.CFrame * Config.Carry.HoldOffset
	local weld = Instance.new("WeldConstraint")
	weld.Name = "CarryWeld"
	weld.Part0 = root
	weld.Part1 = item
	weld.Parent = item

	local prompt = item:FindFirstChild("PickupPrompt") :: ProximityPrompt?
	if prompt then
		prompt.Enabled = false
	end

	item:SetAttribute("CarriedBy", player.UserId)
	carried[player] = item
	player:SetAttribute("Carrying", item:GetAttribute("Material"))
end

-- Puts the held item down on the ground in front of the player.
function CarryService.Drop(player: Player)
	local item = carried[player]
	if not item then
		return
	end
	carried[player] = nil
	player:SetAttribute("Carrying", nil)

	local weld = item:FindFirstChild("CarryWeld")
	if weld then
		weld:Destroy()
	end
	item:SetAttribute("CarriedBy", nil)

	-- If the item was already destroyed (e.g. the character got removed), stop here
	if item.Parent ~= itemsFolder then
		return
	end

	local root = getRoot(player)
	if root then
		item.CFrame = root.CFrame * CFrame.new(0, 0, -3)
	end
	item.CanCollide = true
	item.Massless = false

	local prompt = item:FindFirstChild("PickupPrompt") :: ProximityPrompt?
	if prompt then
		prompt.Enabled = true
	end
end

-- Returns the material the player is holding, or nil.
function CarryService.GetCarriedMaterial(player: Player): string?
	local item = carried[player]
	return item and item:GetAttribute("Material")
end

-- Removes the held item for good (used when it is added to a build site).
function CarryService.TakeCarried(player: Player)
	local item = carried[player]
	if not item then
		return
	end
	carried[player] = nil
	player:SetAttribute("Carrying", nil)
	item:Destroy()
end

-- Save support: every loose item (and carried ones) with its material and position.
function CarryService.GetSaveData()
	local list = {}
	for _, item in itemsFolder:GetChildren() do
		if item:IsA("BasePart") then
			local p = item.Position
			table.insert(list, {
				Material = item:GetAttribute("Material"),
				X = math.floor(p.X * 10) / 10,
				Y = math.floor(p.Y * 10) / 10,
				Z = math.floor(p.Z * 10) / 10,
			})
		end
	end
	return list
end

function CarryService.ApplySave(list)
	for _, entry in list do
		-- Spawn a little higher than saved so items never start inside the ground
		createItem(entry.Material, Vector3.new(entry.X, entry.Y + 1, entry.Z))
	end
end

function CarryService.Start()
	Remotes.DropItem.OnServerEvent:Connect(function(player)
		CarryService.Drop(player)
	end)

	-- Drop what you hold when your character dies or respawns, so items never vanish.
	local function onPlayerAdded(player: Player)
		player.CharacterRemoving:Connect(function()
			CarryService.Drop(player)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		CarryService.Drop(player)
	end)
end

return CarryService

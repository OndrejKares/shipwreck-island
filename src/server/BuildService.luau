--[[
	BuildService
	Build sites: collect materials, show progress, and spawn the building when done.

	In Studio, a build site is a flat, anchored Part (the "ghost outline") with
	the tag "BuildSite" and a string attribute:
	  Recipe = "SmallHouse"   (a key from Config.Recipes)
	The part's Front face is where the door goes, and where a crew member will stand.

	The finished building is ServerStorage/Buildings/<Recipe> (e.g. SmallHouse),
	a Model whose pivot is at the bottom center of its floor, facing the same way
	as the site. If that model is missing, a simple placeholder house is built.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CarryService = require(script.Parent.CarryService)
local getSaveId = require(script.Parent.SaveId)

local BuildService = {}

-- Fires (siteId, standPosition, fromSave) when a building is finished.
-- standPosition is the spot in front of the door; CrewService listens to this.
local builtEvent = Instance.new("BindableEvent")
BuildService.Built = builtEvent.Event

local sites = {} -- [siteId] = { Id, Part, RecipeName, Recipe, Delivered, Built, Prompt, Label }
local savedSites = {} -- data from the save file, applied when each site is set up

local buildingsFolder = Instance.new("Folder")
buildingsFolder.Name = "Buildings"
buildingsFolder.Parent = workspace

-- The CFrame of the site's top surface center (where the building's floor goes).
local function getGroundCFrame(sitePart: BasePart): CFrame
	return sitePart.CFrame * CFrame.new(0, sitePart.Size.Y / 2, 0)
end

local function isComplete(site): boolean
	for material, needed in site.Recipe.Needs do
		if (site.Delivered[material] or 0) < needed then
			return false
		end
	end
	return true
end

local function updateLabel(site)
	local lines = { site.Recipe.DisplayName }
	for material, needed in site.Recipe.Needs do
		table.insert(lines, `{material} {site.Delivered[material] or 0}/{needed}`)
	end
	site.Label.Text = table.concat(lines, "\n")
end

-- A very simple low-poly house made of parts, used until you make a real model.
local function makePlaceholderHouse(groundCFrame: CFrame, footprint: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "PlaceholderHouse"

	local width, depth = footprint.X, footprint.Z
	local height = Config.Build.PlaceholderHouseHeight
	local woodColor = Color3.fromRGB(176, 128, 82)
	local roofColor = Color3.fromRGB(196, 90, 70)

	local function addPart(name: string, size: Vector3, cframe: CFrame, color: Color3)
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.CFrame = cframe
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.Parent = model
		return part
	end

	addPart("Walls", Vector3.new(width, height, depth), groundCFrame * CFrame.new(0, height / 2, 0), woodColor)

	-- Roof: two tilted slabs leaning on each other (an "A" shape seen from the front)
	local angle = math.rad(30)
	local slabLength = (width / 2) / math.cos(angle) + 1
	local roofRise = (width / 4) * math.tan(angle)
	local slabSize = Vector3.new(slabLength, 0.6, depth + 1)
	addPart("RoofLeft", slabSize, groundCFrame * CFrame.new(-width / 4, height + roofRise, 0) * CFrame.Angles(0, 0, angle), roofColor)
	addPart("RoofRight", slabSize, groundCFrame * CFrame.new(width / 4, height + roofRise, 0) * CFrame.Angles(0, 0, -angle), roofColor)

	-- Door on the front face (-Z is "Front" in Roblox)
	addPart("Door", Vector3.new(3, 5, 0.3), groundCFrame * CFrame.new(0, 2.5, -depth / 2 - 0.15), Color3.fromRGB(110, 75, 50))

	return model
end

local function spawnBuilding(site): Model
	local groundCFrame = getGroundCFrame(site.Part)
	local templates = ServerStorage:FindFirstChild("Buildings")
	local template = templates and templates:FindFirstChild(site.RecipeName)

	local building: Model
	if template and template:IsA("Model") then
		building = template:Clone()
		building:PivotTo(groundCFrame)
	else
		building = makePlaceholderHouse(groundCFrame, site.Part.Size)
	end
	building.Parent = buildingsFolder
	return building
end

local function completeSite(site, fromSave: boolean)
	site.Built = true
	site.Prompt:Destroy()
	site.Label.Parent:Destroy() -- the BillboardGui

	-- Hide the ghost outline
	site.Part.Transparency = 1
	site.Part.CanCollide = false
	site.Part.CanQuery = false

	spawnBuilding(site)

	local front = getGroundCFrame(site.Part) * CFrame.new(0, 0, -(site.Part.Size.Z / 2 + Config.Crew.StandInFrontOfHouse))
	builtEvent:Fire(site.Id, front.Position, fromSave)
end

local function onDeliver(site, player: Player)
	if site.Built then
		return
	end

	local material = CarryService.GetCarriedMaterial(player)
	if not material then
		Remotes.Notify:FireClient(player, "Bring materials from the wreck to build this.")
		return
	end

	local needed = site.Recipe.Needs[material]
	if not needed then
		Remotes.Notify:FireClient(player, `This building doesn't need {material}.`)
		return
	end
	if (site.Delivered[material] or 0) >= needed then
		Remotes.Notify:FireClient(player, `There is enough {material} here already.`)
		return
	end

	CarryService.TakeCarried(player)
	site.Delivered[material] = (site.Delivered[material] or 0) + 1
	updateLabel(site)

	if isComplete(site) then
		completeSite(site, false)
	end
end

local function setupSite(part: Instance)
	if not part:IsDescendantOf(workspace) then
		return
	end
	if not part:IsA("BasePart") then
		warn(`[BuildService] {part:GetFullName()} is tagged BuildSite but is not a Part.`)
		return
	end

	local recipeName = part:GetAttribute("Recipe")
	local recipe = Config.Recipes[recipeName]
	if not recipe then
		warn(`[BuildService] {part:GetFullName()} needs a Recipe attribute (e.g. "SmallHouse").`)
		return
	end

	local id = getSaveId(part)
	if sites[id] then
		warn(`[BuildService] Two build sites share the id "{id}". Give one a SaveId attribute.`)
		return
	end

	local saved = savedSites[id]
	local site = {
		Id = id,
		Part = part,
		RecipeName = recipeName,
		Recipe = recipe,
		Delivered = if saved then table.clone(saved.Delivered or {}) else {},
		Built = false,
	}
	sites[id] = site

	-- Floating progress label, e.g. "Small house / Wood 4/10 / Cloth 0/2"
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(200, 80)
	billboard.StudsOffset = Vector3.new(0, 5, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 80
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = billboard
	billboard.Parent = part
	site.Label = label

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "BuildPrompt"
	prompt.ActionText = "Add material"
	prompt.ObjectText = recipe.DisplayName
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Build.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(player)
		onDeliver(site, player)
	end)
	site.Prompt = prompt

	updateLabel(site)

	if (saved and saved.Built) or isComplete(site) then
		completeSite(site, true)
	end
end

-- Save support
function BuildService.GetSaveData()
	local data = {}
	for id, site in sites do
		data[id] = { Delivered = site.Delivered, Built = site.Built }
	end
	return data
end

function BuildService.ApplySave(data)
	savedSites = data
end

function BuildService.Start()
	for _, part in CollectionService:GetTagged(Config.Tags.BuildSite) do
		setupSite(part)
	end
	CollectionService:GetInstanceAddedSignal(Config.Tags.BuildSite):Connect(setupSite)
end

return BuildService

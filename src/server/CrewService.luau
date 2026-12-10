--[[
	CrewService
	The crew NPCs who wait by the wreck and move into finished houses.

	In Studio, put crew rigs in a folder Workspace/Crew (Avatar tab > Rig Builder
	makes one). Each rig's name is the sailor's name. If the folder is empty,
	placeholder sailors from Config.Crew.PlaceholderNames are spawned at a part
	named "CrewStart" in Workspace (or near the middle of the map).

	When a house is built, the first crew member without a home walks to it.
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BuildService = require(script.Parent.BuildService)

local CrewService = {}

local crew = {} -- list of { Name, Model, HomeSiteId }
local savedHomes: { [string]: string } = {} -- [siteId] = crew name, from the save file

-- Spawns a basic R15 sailor so the game works before you make real crew rigs.
local function makePlaceholderSailor(name: string, position: Vector3): Model
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = Color3.fromRGB(234, 184, 146)
	description.LeftArmColor = description.HeadColor
	description.RightArmColor = description.HeadColor
	description.TorsoColor = Color3.fromRGB(60, 90, 140) -- navy shirt
	description.LeftLegColor = Color3.fromRGB(230, 225, 210)
	description.RightLegColor = description.LeftLegColor

	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	model.Name = name
	model:PivotTo(CFrame.new(position))
	return model
end

local function loadCrew()
	local folder = workspace:FindFirstChild("Crew")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Crew"
		folder.Parent = workspace
	end

	local models = {}
	for _, child in folder:GetChildren() do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			table.insert(models, child)
		end
	end

	if #models == 0 then
		local start = workspace:FindFirstChild("CrewStart")
		local basePosition = if start and start:IsA("BasePart") then start.Position else Vector3.new(0, 5, 0)
		for i, name in Config.Crew.PlaceholderNames do
			local model = makePlaceholderSailor(name, basePosition + Vector3.new(i * 4, 3, 0))
			model.Parent = folder
			table.insert(models, model)
		end
	end

	for _, model in models do
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		humanoid.WalkSpeed = Config.Crew.WalkSpeed
		humanoid.DisplayName = model.Name
		-- Let the server move the NPC, so it doesn't stutter when the player is close
		local root = model:FindFirstChild("HumanoidRootPart")
		if root then
			root.Anchored = false
			root:SetNetworkOwner(nil)
		end
		table.insert(crew, { Name = model.Name, Model = model, HomeSiteId = nil })
	end
end

-- Walks one step and waits until it arrives (MoveTo gives up by itself after 8 seconds).
local function moveTo(humanoid: Humanoid, position: Vector3): boolean
	humanoid:MoveTo(position)
	return humanoid.MoveToFinished:Wait()
end

-- Walks a crew member to a spot, going around obstacles when it can.
local function walkTo(model: Model, target: Vector3)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root then
		return
	end

	local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
	local ok = pcall(function()
		path:ComputeAsync(root.Position, target)
	end)

	if ok and path.Status == Enum.PathStatus.Success then
		for _, waypoint in path:GetWaypoints() do
			if waypoint.Action == Enum.PathWaypointAction.Jump then
				humanoid.Jump = true
			end
			if not moveTo(humanoid, waypoint.Position) then
				break -- got stuck; the fallback below finishes the trip
			end
		end
	else
		-- No path found: just walk in a straight line
		moveTo(humanoid, target)
	end

	-- If they still didn't make it, place them there so the game never gets stuck
	if (root.Position - target).Magnitude > 6 then
		model:PivotTo(CFrame.new(target + Vector3.new(0, 3, 0)))
	end
end

local function onBuilt(siteId: string, standPosition: Vector3, fromSave: boolean)
	-- Prefer the sailor who lived here in the save, otherwise the first homeless one
	local member
	local savedName = savedHomes[siteId]
	for _, m in crew do
		if not m.HomeSiteId and (savedName == nil or m.Name == savedName) then
			member = m
			break
		end
	end
	if not member then
		for _, m in crew do
			if not m.HomeSiteId then
				member = m
				break
			end
		end
	end
	if not member then
		return -- more houses than crew
	end

	member.HomeSiteId = siteId
	if fromSave then
		member.Model:PivotTo(CFrame.new(standPosition + Vector3.new(0, 3, 0)))
	else
		task.spawn(walkTo, member.Model, standPosition)
	end
end

-- Save support
function CrewService.GetSaveData()
	local homes = {}
	for _, member in crew do
		if member.HomeSiteId then
			homes[member.HomeSiteId] = member.Name
		end
	end
	return homes
end

function CrewService.ApplySave(homes)
	savedHomes = homes
end

-- Call before BuildService.Start, so crew hear about houses loaded from the save.
function CrewService.Start()
	loadCrew()
	BuildService.Built:Connect(onBuilt)
end

return CrewService

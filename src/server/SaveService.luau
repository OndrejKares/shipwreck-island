--[[
	SaveService
	Saves and loads the island with DataStore: which wreck pieces are gone,
	what each build site has, who lives where, and items lying around.

	This is a solo game: one player per server, and the island belongs to them.
	In Studio, saving only works after you publish the game and turn on
	Game Settings > Security > "Enable Studio Access to API Services".
	Without that, the game still runs and just warns that it can't save.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local BuildService = require(script.Parent.BuildService)
local CarryService = require(script.Parent.CarryService)
local CrewService = require(script.Parent.CrewService)
local DismantleService = require(script.Parent.DismantleService)

local SAVE_VERSION = 1

local SaveService = {}

local store: DataStore? = nil
local ownerKey: string? = nil -- the key of the player whose island is loaded
local canSave = false -- stays false if loading failed, so we never overwrite a good save with an empty one

local function getKey(player: Player): string
	return `Player_{player.UserId}`
end

-- Loads the player's island. Returns the saved data, or nil for a new island.
function SaveService.Load(player: Player)
	if not Config.Save.Enabled then
		return nil
	end

	local ok, result = pcall(function()
		local dataStore = DataStoreService:GetDataStore(Config.Save.DataStoreName)
		store = dataStore
		return dataStore:GetAsync(getKey(player))
	end)

	if not ok then
		warn("[SaveService] Could not load, so saving is off for this session:", result)
		return nil
	end

	ownerKey = getKey(player)
	canSave = true
	return result
end

function SaveService.Save()
	if not canSave or not store or not ownerKey then
		return
	end

	local data = {
		Version = SAVE_VERSION,
		RemovedPieces = DismantleService.GetSaveData(),
		Sites = BuildService.GetSaveData(),
		Crew = CrewService.GetSaveData(),
		LooseItems = CarryService.GetSaveData(),
	}

	local ok, err = pcall(function()
		store:SetAsync(ownerKey, data)
	end)
	if not ok then
		warn("[SaveService] Save failed:", err)
	end
end

-- Hands saved data to each service. Call before the services start.
function SaveService.Apply(data)
	if not data then
		return
	end
	DismantleService.ApplySave(data.RemovedPieces or {})
	BuildService.ApplySave(data.Sites or {})
	CrewService.ApplySave(data.Crew or {})
	CarryService.ApplySave(data.LooseItems or {})
end

-- Autosave, plus a save when the player leaves or the server shuts down.
function SaveService.Start(owner: Player)
	task.spawn(function()
		while true do
			task.wait(Config.Save.AutosaveSeconds)
			SaveService.Save()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		if player == owner then
			-- Wait a moment so CarryService can drop whatever they were holding first
			task.wait()
			SaveService.Save()
		end
	end)

	game:BindToClose(function()
		SaveService.Save()
	end)
end

return SaveService

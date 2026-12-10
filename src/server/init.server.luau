--[[
	Main server script: loads the player's island, then starts every service.
	The services are the ModuleScripts next to this script (inside "Server").
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Create the RemoteEvents first, so the client can find them
require(ReplicatedStorage.Shared.Remotes)

local BuildService = require(script.BuildService)
local CarryService = require(script.CarryService)
local CrewService = require(script.CrewService)
local DismantleService = require(script.DismantleService)
local SaveService = require(script.SaveService)

-- Solo game: the first player to join owns this island.
-- (Set Max Players to 1 in Game Settings > Places.)
local owner = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()

SaveService.Apply(SaveService.Load(owner))

CarryService.Start()
DismantleService.Start()
CrewService.Start() -- before BuildService, so crew hear about houses from the save
BuildService.Start()
SaveService.Start(owner)

print("[Shipwreck Island] Server ready")

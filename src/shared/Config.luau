--[[
	Config
	All the numbers and names the game uses live here, so balancing the game
	never means hunting through the other scripts.
]]

local Config = {}

-- Tags you put on parts in Studio (Model tab > Tag Editor, or Properties > Tags).
Config.Tags = {
	Dismantle = "Dismantle", -- wreck pieces the player can take apart
	BuildSite = "BuildSite", -- ghost outlines where a building will appear
}

-- Raw materials in v1. Color and Size are only used for the placeholder
-- pickup block when there is no part named after the material in ServerStorage/Items.
Config.Materials = {
	Wood = { Color = Color3.fromRGB(150, 105, 65), Size = Vector3.new(3, 0.6, 1) },
	Cloth = { Color = Color3.fromRGB(235, 225, 200), Size = Vector3.new(1.6, 0.6, 1.6) },
}

Config.Dismantle = {
	-- Hold time in seconds = BaseHoldTime + HoldTimePerItem * Amount,
	-- so bigger pieces take longer. A piece can override it with a HoldTime attribute.
	BaseHoldTime = 0.8,
	HoldTimePerItem = 0.3,
	DefaultAmount = 1, -- used when a piece has no Amount attribute
	PromptDistance = 10,
}

Config.Carry = {
	PickupDistance = 8,
	DropKey = Enum.KeyCode.G,
	-- Where the carried item sits, relative to the player's HumanoidRootPart
	-- (a little up, and 2 studs in front of the chest).
	HoldOffset = CFrame.new(0, 0.5, -2),
}

-- What each building costs. The key (e.g. SmallHouse) is what you type in a
-- build site's Recipe attribute, and the name of its model in ServerStorage/Buildings.
Config.Recipes = {
	SmallHouse = {
		DisplayName = "Small house",
		Needs = { Wood = 10, Cloth = 2 },
	},
}

Config.Build = {
	PromptDistance = 12,
	PlaceholderHouseHeight = 7, -- only used when there is no house model in ServerStorage
}

Config.Crew = {
	-- Placeholder sailors, only spawned when Workspace/Crew has no models.
	-- Add a name for every extra house you add.
	PlaceholderNames = { "Barnaby", "Mira", "Tobias" },
	WalkSpeed = 10,
	StandInFrontOfHouse = 4, -- studs in front of the house where a crew member stops
}

Config.Save = {
	Enabled = true,
	DataStoreName = "ShipwreckIsland_v1", -- change the name to start everyone fresh
	AutosaveSeconds = 60,
}

return Config

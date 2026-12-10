--[[
	IslandGenerator
	A one-shot tool that builds the Shipwreck Island map in Studio. It never runs
	during the game: Rojo puts it in ServerStorage > Tools, and you run it yourself
	from the Command Bar (View tab > Command Bar):

	    require(game.ServerStorage.Tools.IslandGenerator:Clone())()

	(The :Clone() makes Studio read the newest version of this file every time.)

	What it makes:
	  * Workspace > Island        low-poly ground, mountains, lake, sea, paths,
	                              trees, rocks, an old hut, the campfire, the wreck
	  * Workspace > CrewStart     where the crew waits (by the campfire)
	  * Wreck pieces tagged Dismantle, 3 build sites tagged BuildSite
	  * Lighting, Atmosphere and color effects for the soft, misty pastel look

	Running it again replaces everything it made before, so it's safe to tweak a
	number below and run it again. Things from your old map (Baseplate, old wreck
	pieces, build sites, CrewStart, SpawnLocation, Sky, ...) are not deleted: they
	are moved to ServerStorage > OldMap, so you can bring anything back.

	Change SETTINGS.Seed to get a different (but always repeatable) island.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ServerStorage = game:GetService("ServerStorage")

local SETTINGS = {
	Seed = 7,

	-- Ground: a grid of triangles. Smaller CellSize = more detail, more parts.
	GroundHalfSize = 288, -- the ground grid covers -288..288 on X and Z
	CellSize = 18,
	GroundThickness = 2,

	WaterLevel = -3, -- the top of the sea and the lake
	CoastZ = 205, -- roughly where the beach meets the sea (the sea is toward +Z)
	Lake = { X = -120, Z = -135, Radius = 50, Depth = -10 },

	PathWidth = 20,
	Paths = {
		-- beach -> meadow -> village square -> lake
		{ { 10, 178 }, { -22, 135 }, { 5, 88 }, { 15, 20 }, { -35, -25 }, { -70, -68 }, { -88, -92 } },
		-- village square -> hills in the east
		{ { 15, 20 }, { 70, 5 }, { 118, -38 }, { 155, -95 } },
	},
	Plaza = { X = 15, Z = 20, Radius = 22 }, -- sandy village square

	Wreck = { X = 40, Z = 192, Yaw = 25 },
	Camp = { X = -30, Z = 170 }, -- campfire + CrewStart
	Spawn = { X = -14, Z = 156 },
	OldHut = { X = -165, Z = -80 },

	-- Build sites. Their door side faces the village square.
	BuildSiteSize = Vector3.new(14, 1, 12),
	BuildSites = {
		{ X = -12, Z = 55 },
		{ X = 52, Z = 38 },
		{ X = 28, Z = -16 },
	},

	TreeCount = 40,
	RockCount = 18,
	NearMountainCount = 24,
	FarMountainCount = 26,
	WallDistance = 268, -- invisible walls keep the player on the island
}

local COLORS = {
	Meadow = Color3.fromRGB(156, 199, 108),
	MeadowDark = Color3.fromRGB(122, 178, 98),
	Hill = Color3.fromRGB(96, 158, 104),
	Steep = Color3.fromRGB(70, 128, 98),
	Path = Color3.fromRGB(218, 152, 104),
	Sand = Color3.fromRGB(228, 200, 146),
	Seabed = Color3.fromRGB(176, 170, 130),
	Water = Color3.fromRGB(122, 190, 186),
	MountainLight = Color3.fromRGB(118, 176, 122),
	Mountain = Color3.fromRGB(78, 146, 112),
	MountainDark = Color3.fromRGB(56, 112, 96),
	Pine = Color3.fromRGB(62, 122, 86),
	PineDark = Color3.fromRGB(48, 100, 78),
	Trunk = Color3.fromRGB(110, 78, 56),
	Rock = Color3.fromRGB(136, 146, 134),
	Wood = Color3.fromRGB(128, 88, 58),
	WoodDark = Color3.fromRGB(94, 64, 44),
	WoodLight = Color3.fromRGB(164, 120, 80),
	Cloth = Color3.fromRGB(236, 226, 204),
	Window = Color3.fromRGB(58, 78, 96),
	Stone = Color3.fromRGB(120, 124, 118),
	Fire = Color3.fromRGB(255, 150, 60),
	Ghost = Color3.fromRGB(255, 244, 214),
}

local GENERATED = "GeneratedByIslandTool" -- attribute that marks things this tool made

--------------------------------------------------------------------------------
-- Small math helpers
--------------------------------------------------------------------------------

local rng: Random

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- 0 at edge0, 1 at edge1, smooth in between (edge0 may be bigger than edge1)
local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function vary(color: Color3, amount: number): Color3
	local function c(v: number): number
		return math.clamp(v * 255 + rng:NextNumber(-amount, amount), 0, 255)
	end
	return Color3.fromRGB(c(color.R), c(color.G), c(color.B))
end

local function dist2D(x1: number, z1: number, x2: number, z2: number): number
	return math.sqrt((x1 - x2) ^ 2 + (z1 - z2) ^ 2)
end

--------------------------------------------------------------------------------
-- Paths (smooth curves through the points in SETTINGS.Paths)
--------------------------------------------------------------------------------

local pathSegments = {} -- list of { ax, az, bx, bz }

local function catmullRom(p0, p1, p2, p3, t: number)
	local function axis(i: number): number
		return 0.5 * ((2 * p1[i]) + (-p0[i] + p2[i]) * t + (2 * p0[i] - 5 * p1[i] + 4 * p2[i] - p3[i]) * t * t
			+ (-p0[i] + 3 * p1[i] - 3 * p2[i] + p3[i]) * t * t * t)
	end
	return { axis(1), axis(2) }
end

local function buildPathSegments()
	table.clear(pathSegments)
	for _, points in SETTINGS.Paths do
		local p = { points[1] }
		for _, point in points do
			table.insert(p, point)
		end
		table.insert(p, points[#points])

		local samples = {}
		for i = 2, #p - 2 do
			for k = 0, 7 do
				table.insert(samples, catmullRom(p[i - 1], p[i], p[i + 1], p[i + 2], k / 8))
			end
		end
		table.insert(samples, points[#points])

		for i = 1, #samples - 1 do
			local a, b = samples[i], samples[i + 1]
			table.insert(pathSegments, { a[1], a[2], b[1], b[2] })
		end
	end
end

local function distanceToPath(x: number, z: number): number
	local best = math.huge
	for _, s in pathSegments do
		local ax, az, bx, bz = s[1], s[2], s[3], s[4]
		local dx, dz = bx - ax, bz - az
		local lengthSq = dx * dx + dz * dz
		local t = if lengthSq == 0 then 0 else math.clamp(((x - ax) * dx + (z - az) * dz) / lengthSq, 0, 1)
		local d = dist2D(x, z, ax + dx * t, az + dz * t)
		if d < best then
			best = d
		end
	end
	return best
end

local function isOnPath(x: number, z: number, extra: number): boolean
	local plaza = SETTINGS.Plaza
	if dist2D(x, z, plaza.X, plaza.Z) < plaza.Radius + extra then
		return true
	end
	return distanceToPath(x, z) < SETTINGS.PathWidth / 2 + extra
end

--------------------------------------------------------------------------------
-- Ground height
--------------------------------------------------------------------------------

local flatZones = {} -- list of { X, Z, Radius, Height }

local function coastZ(x: number): number
	return SETTINGS.CoastZ + 22 * math.sin(x / 85 + 0.6)
end

-- How far a point is from the shoreline (negative = on land, positive = in the sea)
local function seaDistance(x: number, z: number): number
	return z - coastZ(x)
end

local function naturalHeight(x: number, z: number): number
	local seed = SETTINGS.Seed
	local h = math.noise(x / 90, z / 90, seed + 0.5) * 3

	-- Hills rise around the edge of the island, but not on the sea side
	local r = math.sqrt(x * x + z * z)
	local hills = smoothstep(170, 285, r) * (1 - smoothstep(30, 160, z))
	h += hills * (40 + math.noise(x / 70, z / 70, seed + 3.3) * 18)

	-- Beach slopes down into the sea
	local d = seaDistance(x, z)
	if d > -90 then
		h = lerp(h, SETTINGS.WaterLevel + 0.6, smoothstep(-90, 0, d))
		if d > 0 then
			h = SETTINGS.WaterLevel + 0.6 - math.min(d, 70) * 0.2
		end
	end

	-- The lake is a dip in the ground; the water plane fills it
	local lake = SETTINGS.Lake
	local lakeDistance = dist2D(x, z, lake.X, lake.Z)
	h = lerp(h, lake.Depth, smoothstep(lake.Radius + 20, lake.Radius - 15, lakeDistance))

	return h
end

-- Returns the height, and how much the ground there is flattened (0..1)
local function groundHeight(x: number, z: number): (number, number)
	local h = naturalHeight(x, z)
	local flat = 0
	for _, zone in flatZones do
		local t = smoothstep(zone.Radius + 14, zone.Radius, dist2D(x, z, zone.X, zone.Z))
		if t > 0 then
			h = lerp(h, zone.Height, t)
			flat = math.max(flat, t)
		end
	end
	return h, flat
end

local function addFlatZone(x: number, z: number, radius: number)
	local zone = { X = x, Z = z, Radius = radius, Height = naturalHeight(x, z) }
	table.insert(flatZones, zone)
	return zone
end

--------------------------------------------------------------------------------
-- Making parts
--------------------------------------------------------------------------------

local function newPart(className: string, props: { [string]: any }, parent: Instance): BasePart
	local part = Instance.new(className) :: BasePart
	part.Anchored = true
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		(part :: any).Shape = props.Shape -- set the shape first, it can change the size
	end
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = parent
	return part
end

local function newFolder(name: string, parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local triangleCount = 0

-- Draws a flat-shaded triangle out of two WedgeParts. `outward` is any direction
-- pointing roughly away from the solid side; the wedges get `thickness` on the other side.
local function triangle(a: Vector3, b: Vector3, c: Vector3, outward: Vector3, thickness: number, color: Color3, parent: Instance, castShadow: boolean)
	-- Reorder so that bc is the longest edge
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b

	local cross = ac:Cross(ab)
	if cross.Magnitude < 1e-4 then
		return
	end
	local right = cross.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))
	if height < 0.05 then
		return
	end

	local normal = if right:Dot(outward) >= 0 then right else -right
	local shift = -normal * (thickness / 2)

	local depth1 = math.abs(ab:Dot(back))
	local depth2 = math.abs(ac:Dot(back))
	if depth1 > 0.01 then
		newPart("WedgePart", {
			Size = Vector3.new(thickness, height, depth1),
			CFrame = CFrame.fromMatrix((a + b) / 2 + shift, right, up, back),
			Color = color,
			CastShadow = castShadow,
			CanTouch = false,
		}, parent)
	end
	if depth2 > 0.01 then
		newPart("WedgePart", {
			Size = Vector3.new(thickness, height, depth2),
			CFrame = CFrame.fromMatrix((a + c) / 2 + shift, -right, up, -back),
			Color = color,
			CastShadow = castShadow,
			CanTouch = false,
		}, parent)
	end
	triangleCount += 1
end

-- A faceted cone (mountain, rock or pine layer). `rings` are { heightFraction, radiusFraction }.
local function cone(center: Vector3, radius: number, height: number, sides: number, rings, peakOffset: number, colors: { Color3 }, thickness: number, parent: Instance, castShadow: boolean)
	local function ring(y: number, r: number, wobble: number)
		local points = {}
		local turn = rng:NextNumber(0, math.pi * 2)
		for i = 1, sides do
			local angle = turn + (i - 1) / sides * math.pi * 2 + rng:NextNumber(-wobble, wobble) / sides
			local rr = r * rng:NextNumber(0.8, 1.2)
			table.insert(points, center + Vector3.new(math.cos(angle) * rr, y, math.sin(angle) * rr))
		end
		return points
	end

	local layers = { ring(0, radius, 1.2) }
	for _, info in rings do
		table.insert(layers, ring(height * info[1], radius * info[2], 1.5))
	end
	local peak = center
		+ Vector3.new(rng:NextNumber(-peakOffset, peakOffset) * radius, height, rng:NextNumber(-peakOffset, peakOffset) * radius)

	local function face(a: Vector3, b: Vector3, c: Vector3)
		local middle = (a + b + c) / 3
		local outward = middle - center
		triangle(a, b, c, outward, thickness, vary(colors[rng:NextInteger(1, #colors)], 8), parent, castShadow)
	end

	for l = 1, #layers - 1 do
		local lower, upper = layers[l], layers[l + 1]
		for i = 1, sides do
			local j = i % sides + 1
			face(lower[i], lower[j], upper[j])
			face(lower[i], upper[j], upper[i])
		end
	end
	local top = layers[#layers]
	for i = 1, sides do
		face(top[i], top[i % sides + 1], peak)
	end
end

local function tagPiece(piece: Instance, saveId: string, material: string, amount: number)
	piece:AddTag("Dismantle")
	piece:SetAttribute("Material", material)
	piece:SetAttribute("Amount", amount)
	piece:SetAttribute("SaveId", saveId)
end

--------------------------------------------------------------------------------
-- Island pieces
--------------------------------------------------------------------------------

local function buildGround(parent: Instance)
	local folder = newFolder("Ground", parent)
	local half, cell = SETTINGS.GroundHalfSize, SETTINGS.CellSize
	local count = math.floor(half * 2 / cell)

	-- Grid points, nudged a little so the facets look hand-made
	local points = {}
	for i = 0, count do
		points[i] = {}
		for j = 0, count do
			local x = -half + i * cell
			local z = -half + j * cell
			local edge = i == 0 or j == 0 or i == count or j == count
			if not edge then
				x += rng:NextNumber(-0.3, 0.3) * cell
				z += rng:NextNumber(-0.3, 0.3) * cell
			end
			local h, flat = groundHeight(x, z)
			local bumpiness = if isOnPath(x, z, 0) then 0.3 else 1
			h += rng:NextNumber(-0.7, 0.7) * (1 - flat) * bumpiness
			points[i][j] = Vector3.new(x, h, z)
		end
	end

	local water = SETTINGS.WaterLevel
	local function groundTriangle(a: Vector3, b: Vector3, c: Vector3)
		local middle = (a + b + c) / 3
		local normal = (b - a):Cross(c - a).Unit
		if normal.Y < 0 then
			normal = -normal
		end

		local color
		if middle.Y < water - 0.4 then
			color = vary(COLORS.Seabed, 6)
		elseif isOnPath(middle.X, middle.Z, 0) then
			color = vary(COLORS.Path, 7)
		elseif middle.Y < water + 1.4 or seaDistance(middle.X, middle.Z) > -55 then
			color = vary(COLORS.Sand, 6)
		else
			local green = COLORS.Meadow:Lerp(COLORS.MeadowDark, rng:NextNumber(0, 0.6))
			green = green:Lerp(COLORS.Hill, smoothstep(6, 40, middle.Y))
			green = green:Lerp(COLORS.Steep, smoothstep(0.9, 0.7, normal.Y))
			color = vary(green, 6)
		end
		triangle(a, b, c, Vector3.yAxis, SETTINGS.GroundThickness, color, folder, false)
	end

	for i = 0, count - 1 do
		for j = 0, count - 1 do
			local p00, p10, p01, p11 = points[i][j], points[i + 1][j], points[i][j + 1], points[i + 1][j + 1]
			if (i + j) % 2 == 0 then
				groundTriangle(p00, p10, p11)
				groundTriangle(p00, p11, p01)
			else
				groundTriangle(p00, p10, p01)
				groundTriangle(p10, p11, p01)
			end
		end
	end

	-- Big flat seabed under everything, so there is never a hole at the edge
	for x = -1, 1 do
		for z = -1, 1 do
			newPart("Part", {
				Name = "Seabed",
				Size = Vector3.new(2048, 4, 2048),
				CFrame = CFrame.new(x * 2048, -18, z * 2048),
				Color = COLORS.Seabed,
				CastShadow = false,
				CanTouch = false,
			}, folder)
		end
	end
end

local function buildWater(parent: Instance)
	local folder = newFolder("Water", parent)
	for x = -1, 1 do
		for z = -1, 1 do
			newPart("Part", {
				Name = "Water",
				Size = Vector3.new(2048, 1, 2048),
				CFrame = CFrame.new(x * 2048, SETTINGS.WaterLevel - 0.5, z * 2048),
				Color = COLORS.Water,
				Transparency = 0.3,
				Reflectance = 0.05,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, folder)
		end
	end
end

-- Angle in degrees; 90 = straight toward the sea (+Z). Mountains stay away from the sea.
local function isSeaDirection(angleDegrees: number, margin: number): boolean
	local a = angleDegrees % 360
	return a > 20 - margin and a < 160 + margin
end

local function buildMountains(parent: Instance)
	local folder = newFolder("Mountains", parent)
	local colors = { COLORS.MountainLight, COLORS.Mountain, COLORS.Mountain, COLORS.MountainDark }

	local function place(count: number, minR: number, maxR: number, sizeMin: number, sizeMax: number, far: boolean)
		local placed = 0
		local tries = 0
		while placed < count and tries < count * 30 do
			tries += 1
			local angle = rng:NextNumber(0, 360)
			if not isSeaDirection(angle, if far then -15 else 5) then
				local r = rng:NextNumber(minR, maxR)
				local x, z = math.cos(math.rad(angle)) * r, math.sin(math.rad(angle)) * r
				local radius = rng:NextNumber(sizeMin, sizeMax)
				local height = radius * rng:NextNumber(1.8, 3.0)
				local base = Vector3.new(x, -25, z)
				if far then
					cone(base, radius, height, 6, { { 0.45, 0.45 } }, 0.15, colors, 3, folder, false)
				else
					cone(base, radius, height, 7, { { 0.35, 0.62 }, { 0.7, 0.3 } }, 0.18, colors, 3, folder, true)
				end
				placed += 1
			end
		end
	end

	place(SETTINGS.NearMountainCount, 320, 420, 45, 80, false)
	place(SETTINGS.FarMountainCount, 560, 1000, 110, 220, true)
end

-- The real height of the ground mesh (the triangles), found with a raycast
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include

local function surfaceHeight(x: number, z: number): number
	local result = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), groundParams)
	return if result then result.Position.Y else groundHeight(x, z)
end

local function buildTree(position: Vector3, scale: number, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Pine"
	local trunkHeight = 5 * scale
	newPart("Part", {
		Name = "Trunk",
		Size = Vector3.new(1.2 * scale, trunkHeight + 2, 1.2 * scale),
		CFrame = CFrame.new(position + Vector3.new(0, trunkHeight / 2 - 1, 0)),
		Color = COLORS.Trunk,
		CanTouch = false,
	}, model)
	local colors = { COLORS.Pine, COLORS.PineDark }
	cone(position + Vector3.new(0, 2.5 * scale, 0), 5 * scale, 8 * scale, 5, {}, 0.05, colors, 0.4, model, true)
	cone(position + Vector3.new(0, 6.5 * scale, 0), 3.6 * scale, 7 * scale, 5, {}, 0.05, colors, 0.4, model, true)
	model.Parent = parent
end

local function isFreeSpot(x: number, z: number, margin: number): boolean
	if isOnPath(x, z, margin) then
		return false
	end
	if seaDistance(x, z) > -70 then
		return false
	end
	local lake = SETTINGS.Lake
	if dist2D(x, z, lake.X, lake.Z) < lake.Radius + 14 then
		return false
	end
	for _, zone in flatZones do
		if dist2D(x, z, zone.X, zone.Z) < zone.Radius + margin then
			return false
		end
	end
	return true
end

local function buildTreesAndRocks(parent: Instance)
	local trees = newFolder("Trees", parent)
	local placed, tries = 0, 0
	local limit = SETTINGS.WallDistance - 10
	while placed < SETTINGS.TreeCount and tries < 3000 do
		tries += 1
		local x, z = rng:NextNumber(-limit, limit), rng:NextNumber(-limit, limit)
		if isFreeSpot(x, z, 10) then
			local h = surfaceHeight(x, z)
			buildTree(Vector3.new(x, h - 0.5, z), rng:NextNumber(0.8, 1.5), trees)
			placed += 1
		end
	end

	local rocks = newFolder("Rocks", parent)
	placed, tries = 0, 0
	while placed < SETTINGS.RockCount and tries < 3000 do
		tries += 1
		local x, z = rng:NextNumber(-limit, limit), rng:NextNumber(-limit, limit)
		if isFreeSpot(x, z, 4) then
			local h = surfaceHeight(x, z)
			local radius = rng:NextNumber(2, 5)
			cone(Vector3.new(x, h - 0.8, z), radius, radius * rng:NextNumber(0.7, 1.2), 5, { { 0.5, 0.75 } }, 0.25, { COLORS.Rock, COLORS.Stone }, 0.6, rocks, true)
			placed += 1
		end
	end
end

local function buildWalls(parent: Instance)
	local folder = newFolder("Walls", parent)
	local d = SETTINGS.WallDistance
	local function wall(position: Vector3, size: Vector3)
		newPart("Part", {
			Name = "InvisibleWall",
			Size = size,
			Position = position,
			Transparency = 1,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		}, folder)
	end
	wall(Vector3.new(d, 150, 0), Vector3.new(2, 400, d * 2))
	wall(Vector3.new(-d, 150, 0), Vector3.new(2, 400, d * 2))
	wall(Vector3.new(0, 150, -d), Vector3.new(d * 2, 400, 2))
	-- On the sea side the wall follows the shore, so you can wade in but not wander off
	for x = -d, d - 40, 40 do
		local middle = x + 20
		wall(Vector3.new(middle, 150, coastZ(middle) + 14), Vector3.new(42, 400, 14))
	end
end

local function buildOldHut(parent: Instance, zone)
	local model = Instance.new("Model")
	model.Name = "OldHut"
	local lake = SETTINGS.Lake
	local base = CFrame.lookAt(Vector3.new(zone.X, zone.Height, zone.Z), Vector3.new(lake.X, zone.Height, lake.Z))
	newPart("Part", { Name = "Walls", Size = Vector3.new(9, 7, 8), CFrame = base * CFrame.new(0, 3.5, 0), Color = COLORS.WoodDark }, model)
	local angle = math.rad(55)
	local slab = Vector3.new(7.6, 0.6, 9.5)
	newPart("Part", { Name = "RoofLeft", Size = slab, CFrame = base * CFrame.new(-2.1, 9.6, 0) * CFrame.Angles(0, 0, angle), Color = COLORS.Steep }, model)
	newPart("Part", { Name = "RoofRight", Size = slab, CFrame = base * CFrame.new(2.1, 9.6, 0) * CFrame.Angles(0, 0, -angle), Color = COLORS.Steep }, model)
	newPart("Part", { Name = "Door", Size = Vector3.new(2.6, 4.6, 0.3), CFrame = base * CFrame.new(0, 2.3, -4.1), Color = COLORS.Window }, model)
	newPart("Part", { Name = "Window", Size = Vector3.new(1.6, 1.6, 0.3), CFrame = base * CFrame.new(3, 4.5, -4.1), Color = COLORS.Fire, Material = Enum.Material.Neon }, model)
	model.Parent = parent
end

local function buildCamp(parent: Instance, zone)
	local camp = Instance.new("Model")
	camp.Name = "Campfire"
	local center = Vector3.new(zone.X, zone.Height, zone.Z)
	for i = 1, 7 do
		local angle = i / 7 * math.pi * 2
		newPart("Part", {
			Name = "Stone",
			Size = Vector3.new(1.4, 0.9, 1.2),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 2.6, 0.35, math.sin(angle) * 2.6)) * CFrame.Angles(0, angle, 0.2),
			Color = vary(COLORS.Stone, 10),
		}, camp)
	end
	for i = 1, 3 do
		newPart("Part", {
			Name = "Log",
			Size = Vector3.new(0.7, 0.7, 3.2),
			CFrame = CFrame.new(center + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, i * 2.1, 0) * CFrame.Angles(0.35, 0, 0),
			Color = COLORS.WoodDark,
		}, camp)
	end
	local fire = newPart("Part", {
		Name = "Flame",
		Size = Vector3.new(1.4, 1.8, 1.4),
		CFrame = CFrame.new(center + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, math.rad(45), 0),
		Color = COLORS.Fire,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CastShadow = false,
	}, camp)
	local light = Instance.new("PointLight")
	light.Color = COLORS.Fire
	light.Range = 18
	light.Brightness = 1.5
	light.Parent = fire
	-- Log benches
	for _, offset in { Vector3.new(-5.5, 0.5, 1), Vector3.new(4.5, 0.5, -3) } do
		newPart("Part", {
			Name = "Bench",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(5, 1.2, 1.2),
			CFrame = CFrame.new(center + offset) * CFrame.Angles(0, math.rad(offset.X * 10), 0),
			Color = COLORS.Wood,
		}, camp)
	end
	camp.Parent = parent

	-- CrewStart has to sit right in Workspace (CrewService looks for it there)
	local crewStart = newPart("Part", {
		Name = "CrewStart",
		Size = Vector3.new(4, 1, 4),
		CFrame = CFrame.new(center + Vector3.new(-2, 0.5, 6)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, workspace)
	crewStart:SetAttribute(GENERATED, true)
end

local function buildSpawn(parent: Instance, zone)
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "SpawnLocation"
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Duration = 0
	spawnLocation.Size = Vector3.new(6, 1, 6)
	spawnLocation.CFrame = CFrame.lookAt(Vector3.new(zone.X, zone.Height + 0.5, zone.Z), Vector3.new(SETTINGS.Wreck.X, zone.Height + 0.5, SETTINGS.Wreck.Z))
	spawnLocation.Transparency = 1
	spawnLocation.CanCollide = false
	spawnLocation.CanQuery = false
	spawnLocation.Parent = parent
end

local function buildSites(parent: Instance, zones)
	local folder = newFolder("BuildSites", parent)
	local plaza = SETTINGS.Plaza
	for i, zone in zones do
		local position = Vector3.new(zone.X, zone.Height + SETTINGS.BuildSiteSize.Y / 2, zone.Z)
		-- LookVector (the Front face, where the door goes) points at the village square
		local site = newPart("Part", {
			Name = `BuildSite{i}`,
			Size = SETTINGS.BuildSiteSize,
			CFrame = CFrame.lookAt(position, Vector3.new(plaza.X, position.Y, plaza.Z)),
			Color = COLORS.Ghost,
			Transparency = 0.6,
			CastShadow = false,
		}, folder)
		site:AddTag("BuildSite")
		site:SetAttribute("Recipe", "SmallHouse")
		site:SetAttribute("SaveId", `Site{i}`)
	end
end

--------------------------------------------------------------------------------
-- The wreck: pieces tagged Dismantle (Wood 47, Cloth 9 in total)
--------------------------------------------------------------------------------

local function buildWreck(parent: Instance, zone)
	local folder = newFolder("Shipwreck", parent)
	local W = SETTINGS.Wreck
	local base = CFrame.new(W.X, zone.Height, W.Z) * CFrame.Angles(0, math.rad(W.Yaw), 0)

	-- The ship broke in two: each half leans over a different way
	local front = base * CFrame.new(-1, 1.4, -9) * CFrame.Angles(0, math.rad(-6), math.rad(24))
	local back = base * CFrame.new(1, 1.0, 9) * CFrame.Angles(0, math.rad(8), math.rad(-12))

	local function piece(name: string, material: string, amount: number): Model
		local model = Instance.new("Model")
		model.Name = name
		tagPiece(model, `Wreck_{name}`, material, amount)
		model.Parent = folder
		return model
	end

	local function part(model: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, shape: Enum.PartType?)
		return newPart("Part", {
			Name = name,
			Size = size,
			CFrame = cframe,
			Color = color,
			Shape = shape or Enum.PartType.Block,
		}, model)
	end

	-- One slice of hull: bottom, keel, two flared sides, two rails
	local function hull(model: Model, cf: CFrame, length: number)
		part(model, "Keel", Vector3.new(1.2, 1.2, length), cf * CFrame.new(0, -0.5, 0), COLORS.WoodDark)
		part(model, "Bottom", Vector3.new(6, 1, length), cf * CFrame.new(0, 0.5, 0), COLORS.Wood)
		part(model, "SideL", Vector3.new(1, 4.5, length), cf * CFrame.new(-3.6, 2.6, 0) * CFrame.Angles(0, 0, math.rad(12)), COLORS.Wood)
		part(model, "SideR", Vector3.new(1, 4.5, length), cf * CFrame.new(3.6, 2.6, 0) * CFrame.Angles(0, 0, math.rad(-12)), COLORS.Wood)
		part(model, "RailL", Vector3.new(0.8, 0.6, length), cf * CFrame.new(-4.2, 4.9, 0), COLORS.WoodDark)
		local rail = part(model, "RailR", Vector3.new(0.8, 0.6, length), cf * CFrame.new(4.2, 4.9, 0), COLORS.WoodDark)
		model.PrimaryPart = rail
	end

	-- Bow (front tip)
	local bow = piece("Bow", "Wood", 5)
	part(bow, "Bottom", Vector3.new(3.5, 1, 9), front * CFrame.new(0, 0.5, -10.5), COLORS.Wood)
	part(bow, "SideL", Vector3.new(1, 4.5, 11), front * CFrame.new(-1.9, 2.6, -11) * CFrame.Angles(0, math.rad(-18), math.rad(10)), COLORS.Wood)
	part(bow, "SideR", Vector3.new(1, 4.5, 11), front * CFrame.new(1.9, 2.6, -11) * CFrame.Angles(0, math.rad(18), math.rad(-10)), COLORS.Wood)
	bow.PrimaryPart = part(bow, "Stem", Vector3.new(1, 7, 1.2), front * CFrame.new(0, 3.5, -16) * CFrame.Angles(math.rad(-20), 0, 0), COLORS.WoodDark)

	-- Front half of the hull, with the stump of the broken mast
	hull(piece("HullFront", "Wood", 6), front, 12)
	local stump = piece("MastStump", "Wood", 2)
	stump.PrimaryPart = part(stump, "Stump", Vector3.new(6, 1.6, 1.6), front * CFrame.new(0, 3.5, -3) * CFrame.Angles(0, 0, math.rad(90)), COLORS.WoodLight, Enum.PartType.Cylinder)

	-- Back half of the hull, with a big sail draped over it
	hull(piece("HullBack", "Wood", 6), back, 12)
	local bigSail = piece("BigSail", "Cloth", 3)
	bigSail.PrimaryPart = part(bigSail, "Sail", Vector3.new(10, 0.25, 9), back * CFrame.new(-2, 5.4, -1) * CFrame.Angles(0.2, 0, 0.45), COLORS.Cloth)

	-- Stern (back end) with the captain's cabin
	local stern = piece("Stern", "Wood", 7)
	hull(stern, back * CFrame.new(0, 0, 10), 8)
	part(stern, "Cabin", Vector3.new(6.4, 4.5, 6), back * CFrame.new(0, 3.2, 10.5), COLORS.WoodLight)
	part(stern, "CabinRoof", Vector3.new(7.6, 0.6, 7.2), back * CFrame.new(0, 5.7, 10.5), COLORS.WoodDark)
	part(stern, "WindowL", Vector3.new(1.4, 1.4, 0.2), back * CFrame.new(-1.6, 3.6, 13.55), COLORS.Window)
	part(stern, "WindowR", Vector3.new(1.4, 1.4, 0.2), back * CFrame.new(1.6, 3.6, 13.55), COLORS.Window)
	stern.PrimaryPart = stern:FindFirstChild("Cabin") :: BasePart

	-- The mast, snapped off and lying in the sand
	local mastCF = base * CFrame.new(-15, 0.8, 4) * CFrame.Angles(0, math.rad(70), 0)
	local mast = piece("Mast", "Wood", 5)
	mast.PrimaryPart = part(mast, "Pole", Vector3.new(26, 1.6, 1.6), mastCF, COLORS.WoodLight, Enum.PartType.Cylinder)
	part(mast, "Spar", Vector3.new(1, 1, 14), mastCF * CFrame.new(8, 0, 0), COLORS.WoodLight)
	local mastSail = piece("MastSail", "Cloth", 2)
	mastSail.PrimaryPart = part(mastSail, "Sail", Vector3.new(7, 0.25, 12), mastCF * CFrame.new(12, -0.55, 0) * CFrame.Angles(0, 0, math.rad(4)), COLORS.Cloth)

	-- Torn sail, cloth bundles, crates, barrels and loose deck boards
	local tornSail = piece("TornSail", "Cloth", 2)
	tornSail.PrimaryPart = part(tornSail, "Sail", Vector3.new(9, 0.25, 7), base * CFrame.new(13, 0.15, -13) * CFrame.Angles(0, 0.7, 0.04), COLORS.Cloth)

	for i, offset in { Vector3.new(17, 1, 3), Vector3.new(-9, 1, 19) } do
		local bundle = piece(`ClothBundle{i}`, "Cloth", 1)
		bundle.PrimaryPart = part(bundle, "Bundle", Vector3.new(2.2, 2, 2.2), base * CFrame.new(offset), COLORS.Cloth, Enum.PartType.Ball)
	end

	for i, offset in { Vector3.new(10, 1.5, 9), Vector3.new(13.5, 1.5, 12.5), Vector3.new(-13, 1.5, -7), Vector3.new(7, 1.5, -21) } do
		local crate = piece(`Crate{i}`, "Wood", 2)
		crate.PrimaryPart = part(crate, "Crate", Vector3.new(3, 3, 3), base * CFrame.new(offset) * CFrame.Angles(0, i * 0.6, 0), COLORS.WoodLight)
		part(crate, "Band", Vector3.new(3.1, 0.4, 3.1), base * CFrame.new(offset) * CFrame.Angles(0, i * 0.6, 0), COLORS.WoodDark)
	end

	local barrel1 = piece("Barrel1", "Wood", 1)
	barrel1.PrimaryPart = part(barrel1, "Barrel", Vector3.new(3, 2.4, 2.4), base * CFrame.new(16, 1.5, -3) * CFrame.Angles(0, 0, math.rad(90)), COLORS.Wood, Enum.PartType.Cylinder)
	local barrel2 = piece("Barrel2", "Wood", 1)
	barrel2.PrimaryPart = part(barrel2, "Barrel", Vector3.new(3, 2.4, 2.4), base * CFrame.new(-5, 1.2, 15) * CFrame.Angles(0, 0.9, 0), COLORS.Wood, Enum.PartType.Cylinder)

	for i, offset in { Vector3.new(8, 0.25, 0), Vector3.new(-10, 0.25, -14), Vector3.new(4, 0.25, 19) } do
		local board = piece(`DeckBoard{i}`, "Wood", 2)
		board.PrimaryPart = part(board, "Board", Vector3.new(1.4, 0.5, 8), base * CFrame.new(offset) * CFrame.Angles(0, i * 1.1, 0), COLORS.WoodLight)
	end
end

--------------------------------------------------------------------------------
-- Lighting: soft sun, pastel mist, slightly warm colors
--------------------------------------------------------------------------------

local function setupLighting(backup: Folder)
	local lightingBackup = backup:FindFirstChild("Lighting") or newFolder("Lighting", backup)
	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") or child:IsA("Atmosphere") or child:IsA("PostEffect") or child:IsA("Clouds") then
			if child:GetAttribute(GENERATED) then
				child:Destroy()
			else
				child.Parent = lightingBackup
			end
		end
	end

	pcall(function()
		(Lighting :: any).Technology = Enum.Technology.Future
	end)
	Lighting.ClockTime = 15.2
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(92, 104, 98)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 162, 150)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 238, 214)
	Lighting.ColorShift_Bottom = Color3.fromRGB(0, 0, 0)
	Lighting.EnvironmentDiffuseScale = 0.4
	Lighting.EnvironmentSpecularScale = 0.15
	Lighting.ExposureCompensation = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.4

	local function add(className: string, props: { [string]: any })
		local effect = Instance.new(className)
		for key, value in props do
			(effect :: any)[key] = value
		end
		effect:SetAttribute(GENERATED, true)
		effect.Parent = Lighting
	end

	add("Atmosphere", {
		Density = 0.36,
		Offset = 0.15,
		Color = Color3.fromRGB(208, 226, 200),
		Decay = Color3.fromRGB(150, 182, 160),
		Glare = 0,
		Haze = 1.8,
	})
	add("ColorCorrectionEffect", {
		Brightness = 0.02,
		Contrast = 0.06,
		Saturation = -0.08,
		TintColor = Color3.fromRGB(255, 249, 236),
	})
	add("BloomEffect", { Intensity = 0.35, Size = 24, Threshold = 1.6 })
	add("DepthOfFieldEffect", { FarIntensity = 0.18, FocusDistance = 120, InFocusRadius = 220, NearIntensity = 0 })
end

--------------------------------------------------------------------------------
-- Put old map pieces away, then build
--------------------------------------------------------------------------------

local function clearOldMap(): Folder
	local backup = ServerStorage:FindFirstChild("OldMap") :: Folder? or newFolder("OldMap", ServerStorage)

	local old = workspace:FindFirstChild("Island")
	if old then
		old:Destroy()
	end

	local toMove = {}
	for _, child in workspace:GetChildren() do
		if child.Name == "CrewStart" and child:GetAttribute(GENERATED) then
			child:Destroy()
		elseif child.Name == "Baseplate" or child.Name == "CrewStart" or child:IsA("SpawnLocation") then
			table.insert(toMove, child)
		end
	end
	for _, tag in { "Dismantle", "BuildSite" } do
		for _, tagged in CollectionService:GetTagged(tag) do
			if tagged:IsDescendantOf(workspace) and not table.find(toMove, tagged) then
				table.insert(toMove, tagged)
			end
		end
	end
	for _, instance in toMove do
		if instance.Parent then
			instance.Parent = backup
		end
	end
	if #toMove > 0 then
		print(`[IslandGenerator] Moved {#toMove} old map pieces to ServerStorage > OldMap`)
	end
	return backup
end

return function()
	local started = os.clock()
	rng = Random.new(SETTINGS.Seed)
	triangleCount = 0
	table.clear(flatZones)
	buildPathSegments()

	local backup = clearOldMap()

	-- Flat spots for the things that need level ground
	local wreckZone = addFlatZone(SETTINGS.Wreck.X, SETTINGS.Wreck.Z, 30)
	local campZone = addFlatZone(SETTINGS.Camp.X, SETTINGS.Camp.Z, 9)
	local spawnZone = addFlatZone(SETTINGS.Spawn.X, SETTINGS.Spawn.Z, 6)
	local hutZone = addFlatZone(SETTINGS.OldHut.X, SETTINGS.OldHut.Z, 9)
	local siteZones = {}
	for _, site in SETTINGS.BuildSites do
		table.insert(siteZones, addFlatZone(site.X, site.Z, 12))
	end
	addFlatZone(SETTINGS.Plaza.X, SETTINGS.Plaza.Z, SETTINGS.Plaza.Radius)

	-- Build the ground in a folder outside Workspace first (much faster), then move it in
	local island = Instance.new("Folder")
	island.Name = "Island"
	island:SetAttribute(GENERATED, true)

	buildGround(island)
	-- Ground goes into Workspace now, so trees and rocks can find it with raycasts
	island.Parent = workspace
	groundParams.FilterDescendantsInstances = { island:FindFirstChild("Ground") :: Instance }
	buildWater(island)
	buildMountains(island)
	buildTreesAndRocks(island)
	buildWalls(island)
	buildOldHut(island, hutZone)
	buildCamp(island, campZone)
	buildSpawn(island, spawnZone)
	buildSites(island, siteZones)
	buildWreck(island, wreckZone)

	setupLighting(backup)

	-- Point the Studio camera at the beach
	local camera = workspace.CurrentCamera
	if camera then
		camera.CFrame = CFrame.lookAt(Vector3.new(-60, 45, 260), Vector3.new(10, 0, 110))
	end

	local partCount = 0
	for _, d in island:GetDescendants() do
		if d:IsA("BasePart") then
			partCount += 1
		end
	end
	print(string.format("[IslandGenerator] Done in %.1fs: %d triangles, %d parts. Press Play to try it!", os.clock() - started, triangleCount, partCount))
end

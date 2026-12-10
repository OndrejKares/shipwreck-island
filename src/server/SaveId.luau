--[[
	SaveId
	Gives a wreck piece or build site a stable id, so the save file can say
	"this piece is gone" or "this house is built".

	By default the id is the name plus the rounded position, e.g. "Plank@12,5,-30".
	If you move a piece in Studio its id changes (it comes back for old saves).
	To pin an id, add a string attribute named SaveId to the part.
]]

local function round(n: number): number
	return math.floor(n + 0.5)
end

return function(instance: Instance): string
	local custom = instance:GetAttribute("SaveId")
	if typeof(custom) == "string" and custom ~= "" then
		return custom
	end

	local position
	if instance:IsA("Model") then
		position = instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		position = instance.Position
	else
		position = Vector3.zero
	end

	return string.format("%s@%d,%d,%d", instance.Name, round(position.X), round(position.Y), round(position.Z))
end

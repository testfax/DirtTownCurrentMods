-- Manipulateurs de la cabine (comme la pelle) : gauche = traction (avant/arriere) et rotation,
-- droit = levage (avant/arriere) et godet.
local LEAN = 12   -- degres a fond
local left = machine.part("cab_stick_l")
local right = machine.part("cab_stick_r")

local function ask(name)
	local ok, v = pcall(function() return machine.joint_ask(name) end)
	if ok and type(v) == "number" then return v end
	return 0
end

function cab(dt, fresh)
	local swing = ask("slew") + ask("slew2")
	left:turn(-ask("dl_drag") * LEAN, -swing * LEAN)
	right:turn(-ask("dl_hoist") * LEAN, -ask("dl_tilt") * LEAN)
end

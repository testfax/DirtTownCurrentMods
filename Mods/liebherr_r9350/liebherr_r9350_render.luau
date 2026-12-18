-- Liebherr R 9350 : le basculeur et la biellette du godet suivent le godet (quadrilatere articule).
-- Reperes (y, z) dans le repere du bras, mesures dans le modele au repos (articulations a 0).
-- Le basculeur tourne autour de son pivot ; sa broche est reliee au godet par la biellette de longueur fixe.

local rocker = machine.part("rocker")
local link = machine.part("bucket_link")
local engine = machine.voice("engine_voice")

local PR_Y, PR_Z = 0.0374, 4.394 -- pivot du basculeur
local A_Y, A_Z = 1.255, -0.08 -- broche (vecteur depuis le pivot, au repos)
local PB_Y, PB_Z = 0.0, 5.208 -- pivot du godet : le raccord, au bout du bras
local LINK = 1.01395 -- longueur de la biellette
local DEG = 180 / math.pi

local function rot(y, z, a)
	local c, s = math.cos(a), math.sin(a)
	return y * c - z * s, y * s + z * c
end

-- bout de la biellette au repos : broche + biellette le long de +z
-- trou de la biellette sur le raccord (ancien [bucket_lug] = [z, y] dans le repere du raccord) : a LINK de la broche au repos
local E0_Y, E0_Z = PB_Y + 1.08763, PB_Z + 0.098875
local ROCK_R = math.sqrt(A_Y * A_Y + A_Z * A_Z)
local A_ANG = math.atan2(A_Z, A_Y)

local function wrap(a)
	while a > math.pi do a = a - 2 * math.pi end
	while a < -math.pi do a = a + 2 * math.pi end
	return a
end

-- les deux solutions du basculeur pour un angle de godet ; on garde celle qui vaut 0 au repos
local function solve(theta)
	local ly, lz = rot(E0_Y - PB_Y, E0_Z - PB_Z, theta)
	local cy, cz = PB_Y + ly - PR_Y, PB_Z + lz - PR_Z
	local r = math.sqrt(cy * cy + cz * cz)
	local arg = (ROCK_R * ROCK_R + r * r - LINK * LINK) / (2 * ROCK_R * r)
	arg = math.max(-1, math.min(1, arg))
	local g = math.acos(arg)
	return math.atan2(cz, cy) - A_ANG, g, cy, cz
end

local base, g0 = solve(0)
local sign = 1
do
	local a0 = wrap(base)
	-- au repos phi = 0 : base + sign * g0 = 0
	if math.abs(wrap(base + g0)) < math.abs(wrap(base - g0)) then
		sign = 1
	else
		sign = -1
	end
end

function render(dt)
	local theta = machine.joint("bucket") / DEG
	local ang, g, cy, cz = solve(theta)
	local phi = wrap(ang + sign * g)
	rocker:turn(phi * DEG)
	-- direction voulue de la biellette : de la broche du basculeur au point d'attache du godet
	local ay, az = rot(A_Y, A_Z, phi)
	local ly, lz = rot(E0_Y - PB_Y, E0_Z - PB_Z, theta)
	local dy, dz = (PB_Y + ly) - (PR_Y + ay), (PB_Z + lz) - (PR_Z + az)
	local want = math.atan2(dz, dy) - math.pi / 2
	link:turn(wrap(want - phi) * DEG)
	-- Le moteur se fait entendre en charge quand les verins tirent sur la pompe (leviers hydrauliques) ou quand on roule.
	engine:load(math.max(0, math.min(1, machine.pump_load() * 4 + machine.drive_load())))
end

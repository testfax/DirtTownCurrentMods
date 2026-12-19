-- Dragline : chocs du godet, balancement des chaines et des cables (le cable de traction est un
-- [[hose]] du rig, suivi par le jeu).

TIP = {17.2434, 17.6351}
FAIR = {2.0150, 2.2750}
L0 = 13.388421217947133
HITCH = {-2.5200, -3.6750}
DRAG_MIN = -30
DRAG_MAX = 45
HOIST_MIN = -4.194210608973567
HOIST_MAX = 15.0


local HIT_FROM, HIT_HARD, LAND_FROM, LAND_HARD = 0.7, 2.0, 0.4, 1.5
local told = {}
local function note(what, err)
	if not told[what] then
		told[what] = true
		print("render " .. what .. ": " .. tostring(err))
	end
end
local voice = nil
-- Chaque piece est un ressort amorti qui tourne autour de la droite de ses deux attaches (axe y
-- de son repere ; turn ne lit que son premier angle) : les bouts restent accroches. w = frequence, k = force, max = angle en degres.
TEST_ANGLE = nil
local sways = {
	{ name = "sw_chain_l", w = 4.4, k = 4.5, max = 55, damp = 0.8 },
	{ name = "sw_chain_r", w = 5.1, k = 4.5, max = 55, damp = 0.8 },
	{ name = "sw_dump", w = 6.0, k = 1.6, max = 22, damp = 1.2 },
}
local last, smooth, clock = {}, {}, 0
local function speed(joint, dt)
	local ok, a = pcall(machine.joint, joint)
	if not ok or type(a) ~= "number" then return 0 end
	local was = last[joint]
	last[joint] = a
	if was == nil then return 0 end
	return (a - was) / dt
end
local function sway(dt, kick)
	if dt <= 0 or dt > 0.25 then return end
	local travel = 0
	local ok, v = pcall(machine.forward_speed)
	if ok and type(v) == "number" then travel = v end
	local move = {
		speed("slew", dt) + speed("slew2", dt),
		speed("dl_drag", dt) + speed("dl_boom", dt),
		speed("dl_hoist", dt) * 8,
		speed("dl_tilt", dt) * 0.3,
		travel * 8,
	}
	local jerk, going = 0, 0
	for i = 1, #move do
		local before = smooth[i] or move[i]
		local now = before + (move[i] - before) * math.min(1, dt * 6)
		smooth[i] = now
		jerk += math.abs(now - before) * (if i == 1 then 2.6 else 1.6)
		going += math.abs(move[i])
	end
	going = math.clamp(going / 14, 0, 1)
	clock += dt
	for i, c in sways do
		local sign = if i % 2 == 0 then -1 else 1
		c.a = c.a or 0
		c.v = (c.v or 0) + c.k * (sign * (jerk * 7 + kick * 60) + math.sin(clock * (c.w * 1.4) + i * 2) * going * 90 * dt)
		c.v += (-c.w * c.w * c.a - c.damp * c.v) * dt
		c.a = math.clamp(c.a + c.v * dt, -c.max, c.max)
		if i == 1 and math.abs(c.a) > (c.top or 0) + 10 then
			c.top = math.abs(c.a)
			print(string.format("dragline balancement : angle atteint %.0f deg", c.top))
		end
		local ok2, err = pcall(function() machine.part(c.name):turn(TEST_ANGLE or c.a, 0, 0) end)
		if not ok2 then note("balancement " .. c.name, err) end
	end
	if not told.sway and going > 0.3 then
		told.sway = true
		print(string.format("dragline balancement : chaine %.1f deg", sways[1].a))
	end
end

-- ---- cables pesants : chaque noeud est au bout de deux bras, place par IK dans le plan y-z ----
local FOOT = {2.7807, 0.3991}
local NODES = {
	drag1 = { y = 1.6531, z = 3.5860, r = 1.6005, rest = 225 },
	drag2 = { y = 1.3313, z = 4.8969, r = 2.9900, rest = 270 },
	drag3 = { y = 1.0494, z = 6.2079, r = 4.3684, rest = 270 },
	drag4 = { y = 0.8076, z = 7.5189, r = 5.7361, rest = 270 },
	drag5 = { y = 0.6057, z = 8.8299, r = 7.0931, rest = 270 },
	drag6 = { y = 0.4439, z = 10.1408, r = 8.4398, rest = 270 },
	drag7 = { y = 0.3220, z = 11.4518, r = 9.7761, rest = 270 },
	drag8 = { y = 0.2402, z = 12.7628, r = 11.1024, rest = 270 },
	drag9 = { y = 0.1983, z = 14.0738, r = 12.4188, rest = 270 },
	hau1 = { y = 12.2293, z = 4.1926, r = 0.8221, rest = 180 },
	hau2 = { y = 13.9575, z = 8.2853, r = 1.3983, rest = 180 },
	hau3 = { y = 15.7981, z = 12.3780, r = 1.9303, rest = 180 },
	drum1 = { y = 8.1877, z = 2.6109, r = 0.8487, rest = 180 },
	drum2 = { y = 11.2877, z = 7.2367, r = 1.4353, rest = 180 },
	drum3 = { y = 14.5376, z = 11.8626, r = 1.9627, rest = 225 },
}
local function rotv(y, z, deg)
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return y * c - z * s, y * s + z * c
end
local function boomed(y, z, th)
	local ry, rz = rotv(y - FOOT[1], z - FOOT[2], th)
	return FOOT[1] + ry, FOOT[2] + rz
end
local function val(n)
	local ok, a = pcall(machine.joint, n)
	if ok and type(a) == "number" then return a end
	return 0
end
local parts = {}
local function part(n)
	local p = parts[n]
	if p == nil then p = machine.part(n); parts[n] = p end
	return p
end
local function place(name, y, z)
	local nd = NODES[name]
	local vy, vz = y - nd.y, z - nd.z
	local d = math.min(math.sqrt(vy * vy + vz * vz), 2 * nd.r - 0.001)
	local phi = math.deg(math.atan2(vz, vy))
	local beta = math.deg(math.acos(d / (2 * nd.r)))
	part("cb_" .. name .. "_s"):turn(phi + beta - nd.rest)
	part("cb_" .. name .. "_e"):turn(-2 * beta)
end
local springs = {}
-- fleche du cable : ressort amorti vers la valeur voulue, secoue quand les bouts montent ou descendent
local function sag_of(key, want, endy, dt)
	local s = springs[key]
	if s == nil then s = { v = want, sp = 0, y = endy }; springs[key] = s end
	if dt > 0 and dt < 0.25 then
		local vy = (endy - s.y) / dt
		s.y = endy
		s.sp += (30 * (want - s.v) - 7.0 * s.sp) * dt + math.clamp(vy, -4, 4) * 0.12 * want * dt * 8
		s.v = math.clamp(s.v + s.sp * dt, 0, want * 2 + 0.3)
	end
	return s.v
end
local function hang(key, n, ay, az, by, bz, want, dt)
	local sag = sag_of(key, want, by, dt)
	for k = 1, n do
		local f = k / (n + 1)
		place(key .. k, ay + (by - ay) * f - 4 * sag * f * (1 - f), az + (bz - az) * f)
	end
end
local drag_prev = nil
local slack = 0.3
local function cables(dt)
	local th, drag, hoist, tilt = val("dl_boom"), val("dl_drag"), val("dl_hoist"), val("dl_tilt")
	local ty, tz = boomed(TIP[1], TIP[2], th)
	local ly, lz = rotv(-(L0 + hoist), 0, th + drag)
	local hy, hz = rotv(HITCH[1], HITCH[2], th + drag + tilt)
	local by, bz = ty + ly + hy, tz + lz + hz
	-- traction : lache (le levier relache le cable) = il pend, tire = il se tend
	local rate = 0
	if drag_prev ~= nil and dt > 0 then rate = (drag - drag_prev) / dt end
	drag_prev = drag
	local goal = if rate < -0.5 then 1.0 elseif rate > 0.5 then 0.08 else 0.35
	slack += math.clamp(goal - slack, -dt * 2, dt * 2)
	local len = math.sqrt((by - FAIR[1]) ^ 2 + (bz - FAIR[2]) ^ 2)
	local room = math.max(0.12, (FAIR[1] + by) / 2 - 0.3)     -- le cable ne traverse pas le sol
	hang("drag", 9, FAIR[1], FAIR[2], by, bz, math.min(1.0, room, slack * len / 20), dt)
	local ay, az = boomed(17.7434, 17.0351, th)
	hang("hau", 3, 10.6137, 0.09995, ay, az, 0.3, dt)
	local cy, cz = boomed(17.9329, 17.0566, th)
	hang("drum", 3, 5.2377, -2.015, cy, cz, 0.45, dt)
end

-- ---- son comme la pelle : effort du moteur et a-coups des verins ----
local engine_v, heard = nil, 0
local ARM = {"dl_boom", "dl_drag", "dl_hoist", "slew", "slew2"}
local function effort(dt)
	if engine_v == nil then engine_v = machine.voice("engine_voice") end
	local work = 0
	for _, n in ARM do work += math.abs(machine.joint_ask(n)) end
	local cut = machine.cut_force()
	local want = math.clamp(math.max(0.6 * math.min(work, 1.5) + cut / 120000, machine.drive_load(), machine.pump_load()), 0, 1)
	heard += math.clamp(want - heard, -2 * dt, 4 * dt)
	engine_v:load(heard)
end
local seen, cool = {}, 0
local KNOCK = {"dl_hoist", "dl_drag", "slew2"}
local function jerk(dt)
	local worst = 0
	local held, copy = machine.stream_held(), machine.is_copy()
	for _, n in KNOCK do
		local r = machine.ram(n)
		local at = if copy then r:stroke() else machine.joint(n)
		local s = seen[n]
		if s == nil or held then
			seen[n] = {at = at, v = {0, 0, 0, 0}}
		else
			local v = s.v
			v[4], v[3], v[2] = v[3], v[2], v[1]
			v[1] = (at - s.at) / dt
			s.at = at
			-- verin lent (levage en m/s) : plancher pour ne pas claquer au moindre ajustement
			worst = math.max(worst, math.abs(v[1] - v[4]) / math.max(if n == "dl_hoist" then 1.0 else 6.0, r:rate()))
		end
	end
	return worst
end

function render(dt)
	local kick = 0
	if voice == nil then
		local ok, v = pcall(machine.voice, "klonk")
		if ok then voice = v else note("voice", v); voice = false end
	end
	local ok, imps = pcall(machine.impacts)
	if ok and type(imps) == "table" then
		for _, h in imps do
			if type(h) == "table" then
				local sp = h.speed or 0
				kick = math.max(kick, math.clamp(sp / 2, 0, 1))
				if voice then
					if h.ground and sp > LAND_FROM then
						pcall(voice.land, voice, math.clamp((sp - LAND_FROM) / (LAND_HARD - LAND_FROM), 0, 1))
					elseif sp > HIT_FROM then
						pcall(voice.hit, voice, math.clamp((sp - HIT_FROM) / (HIT_HARD - HIT_FROM), 0, 1))
					end
				end
			end
		end
	end
	sway(dt, kick)
	if dt > 0 and dt < 0.25 then
		local oke, erre = pcall(effort, dt)
		if not oke then note("effort", erre) end
		cool -= dt
		local okj, j = pcall(jerk, dt)
		if not okj then note("jerk", j); j = 0 end
		if voice and cool <= 0 and j >= 0.3 then
			pcall(voice.hit, voice, math.clamp((j - 0.3) / 0.7, 0, 1))
			cool = 0.5
		end
	end
	local okc, errc = pcall(cables, dt)
	if not okc then note("cables", errc) end
end

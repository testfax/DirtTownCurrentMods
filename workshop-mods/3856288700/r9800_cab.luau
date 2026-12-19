-- Liebherr R 9800 HD, cab view.
-- 1. Joysticks and travel levers follow the operator's inputs.
-- 2. Dig display: boom, stick and bucket follow the real joints; the ground in front of the machine is drawn as it is
--    learned from the bucket (the game tells how high the bucket pin is above the ground); depth of the cutting edge
--    under track level and its reach are shown in seven segment digits.
-- 3. Ceiling: swing display with heading, inclinometer with roll and pitch.
-- A lit segment lies flat, a dark one is turned edge-on.

local told = {}
local function note(what, err)
	if not told[what] then
		told[what] = true
		print("R9800 cab " .. what .. ": " .. tostring(err))
	end
end
local function piece(name)
	local ok, p = pcall(machine.part, name)
	if ok then
		return p
	end
	note("part " .. name, p)
	return nil
end

local SMOOTH = 0.08
local stick_l, stick_r = piece("cab_stick_l"), piece("cab_stick_r")
local travel_l, travel_r = piece("cab_travel_l"), piece("cab_travel_r")
local scr_slew, scr_roll = piece("cab_scr_slew"), piece("cab_scr_roll")
local N_SLEW = 6
local pos = { la = 0, lb = 0, ra = 0, rb = 0, tl = 0, tr = 0 }

local function ease(cur, want, dt, fresh)
	if fresh then
		return want
	end
	return cur + (want - cur) * math.min(1, dt / SMOOTH)
end

-- seven segment digits
local DIGITS = { [0] = "abcdef", "bc", "abged", "abgcd", "fgbc", "afgcd", "afgedc", "abc", "abcdefg", "abcdfg" }
local state = {}
local function light(p, on)
	if p == nil or state[p] == on then
		return
	end
	state[p] = on
	p:turn(on and 0 or 90)
end
local function digit(name)
	local t = {}
	for _, k in { "a", "b", "c", "d", "e", "f", "g" } do
		t[k] = piece("cab_scr_" .. name .. k)
	end
	return t
end
local function show(d, v)
	local pattern = (v == nil) and "" or DIGITS[v]
	for k, p in d do
		light(p, string.find(pattern, k, 1, true) ~= nil)
	end
end
local sw = { digit("sw1"), digit("sw2"), digit("sw3") }
local rl = { digit("rl1"), digit("rl2") }
local pt = { digit("pt1"), digit("pt2") }
local rl_minus, pt_minus = piece("cab_scr_rlm"), piece("cab_scr_ptm")

-- tenths: [tens] ones . tenths
local function show_tenths(d, v)
	local n = math.floor(math.clamp(math.abs(v), 0, 99.9) * 10 + 0.5)
	local tens = math.floor(n / 100) % 10
	show(d[1], (tens > 0) and tens or nil)
	show(d[2], math.floor(n / 10) % 10)
	show(d[3], n % 10)
end
local function show_int(d, v)
	local n = math.floor(math.abs(v) + 0.5)
	local count = #d
	local lead = true
	for i = 1, count do
		local digit_v = math.floor(n / 10 ^ (count - i)) % 10
		if lead and digit_v == 0 and i < count then
			show(d[i], nil)
		else
			lead = false
			show(d[i], digit_v)
		end
	end
end

-- the arm in the plane of the upper structure: z forward from the slew axis, y up from track level
local A_Z, A_Y = 2.6, 5.1
local BOOM_L, STICK_L = 11.4, 5.3
local LIP_Z, LIP_Y = 4.5, -0.65
local function turn2(z, y, a)
	local c, s = math.cos(a), math.sin(a)
	return z * c - y * s, z * s + y * c
end

local bucket_body, hull_body, crawler_l, crawler_r = nil, nil, nil, nil
pcall(function() hull_body = machine.body("hull") end)
pcall(function() crawler_l = machine.body("crawler_l") end)
pcall(function() crawler_r = machine.body("crawler_r") end)

local function slew_total()
	local t = 0
	for i = 1, N_SLEW do
		t = t + machine.joint((i == 1) and "slew" or ("slew" .. i))
	end
	return t
end

-- bucket view from above: tracks turn under the upper structure, the bucket icon slides with the reach
local BCAM_S, BCAM_LEVER, BCAM_AT = 0.0145, 3.0, 10.0
local scr_trk, scr_bkl, scr_bk = piece("cab_scr_trk"), piece("cab_scr_bkl"), piece("cab_scr_bk")
local bh = { digit("bh1"), digit("bh2"), digit("bh3") }
local bh_minus = piece("cab_scr_bhm")

local function screens(dt)
	local b, st, bk = machine.joint("boom"), machine.joint("stick"), machine.joint("bucket")
	local a1, a2, a3 = math.rad(b), math.rad(b - st), math.rad(b - st - bk)
	local dz, dy = turn2(BOOM_L, 0, a1)
	local z1, y1 = A_Z + dz, A_Y + dy
	dz, dy = turn2(STICK_L, 0, a2)
	local z2, y2 = z1 + dz, y1 + dy
	dz, dy = turn2(LIP_Z, LIP_Y, a3)
	local z3, y3 = z2 + dz, y2 + dy
	local sl = slew_total()
	if scr_slew then scr_slew:turn(-sl) end
	show_int(sw, sl % 360)
	if scr_trk then scr_trk:turn(sl) end
	-- the icon is drawn at 10 m reach; its front edge follows the foremost point of the bucket
	local reach = math.clamp(math.max(z3, z2), 3.0, 21.5)
	local a = math.deg(math.asin(math.clamp((reach - BCAM_AT) * BCAM_S / BCAM_LEVER, -0.9, 0.9)))
	if scr_bkl then scr_bkl:turn(-a) end
	if scr_bk then scr_bk:turn(a) end
	light(bh_minus, y3 < -0.05)
	show_tenths(bh, y3)
end

-- Payload: what lies in the bucket, in tonnes, on the strip under the grade monitor.
-- The boom rams carry the whole arm. machine.joint_load("boom") is the share of their full moment (force x lever) in use;
-- from it the moment of the empty arm in its present pose is taken off, the rest divided by the horizontal distance of
-- the bucket's hollow from the boom foot is the load. Centres of mass: from the collision shapes of each body, relative
-- to its own pin (z forward, y up, arm stretched out). Only right while the bucket hangs free and the boom is not on a stop.
local PL = {
	full = 3200000 * 5.2, g = 9.81,
	boom = { m = 24000, z = 5.564, y = 1.215 },
	stick = { m = 12000, z = 2.018, y = 0.384 },
	bucket = { m = 16000, z = 2.312, y = 1.260 },
	load = { z = 2.246, y = 0.979 },
}
local pl = { digit("pl1"), digit("pl2"), digit("pl3") }
local house_body = nil
pcall(function() house_body = machine.body("house") end)
local payload_t, payload_new = 0, true

local function payload(dt, fresh)
	local share = machine.joint_load("boom")
	if type(share) ~= "number" then
		return
	end
	local b, st, bk = machine.joint("boom"), machine.joint("stick"), machine.joint("bucket")
	local a1, a2, a3 = math.rad(b), math.rad(b - st), math.rad(b - st - bk)
	local cp, sp = 1, 0
	if house_body then
		sp = math.clamp(house_body:forward().y, -0.7, 0.7)
		cp = math.sqrt(1 - sp * sp)
	end
	-- horizontal distance from the boom foot of a point given in the plane of the arm
	local function reach(z, y) return z * cp - y * sp end
	local z, y = turn2(PL.boom.z, PL.boom.y, a1)
	local moment = PL.boom.m * reach(z, y)
	local z1, y1 = turn2(BOOM_L, 0, a1)
	z, y = turn2(PL.stick.z, PL.stick.y, a2)
	moment = moment + PL.stick.m * reach(z1 + z, y1 + y)
	z, y = turn2(STICK_L, 0, a2)
	local z2, y2 = z1 + z, y1 + y
	z, y = turn2(PL.bucket.z, PL.bucket.y, a3)
	moment = moment + PL.bucket.m * reach(z2 + z, y2 + y)
	z, y = turn2(PL.load.z, PL.load.y, a3)
	local arm = reach(z2 + z, y2 + y)
	-- Weigh only while the arm is at rest and the bucket is out of the ground: a moving ram also carries what it takes
	-- to speed the arm up or slow it down (worth up to 10 t either way), and a digging bucket pulls on the ground.
	-- Slewing does not disturb it. While the arm moves, the last weighed value stays.
	local cut = 0
	pcall(function() cut = machine.cut_force() end)
	local rate = 0
	if PL.last and dt > 0 then
		rate = math.max(math.abs(b - PL.last[1]), math.abs(st - PL.last[2]), math.abs(bk - PL.last[3])) / dt
	end
	PL.last = { b, st, bk }
	if rate > 1.0 or math.abs(tonumber(cut) or 0) > 500 or arm <= 3.0 then
		PL.quiet = 0
	else
		PL.quiet = (PL.quiet or 0) + dt
	end
	local kg = (math.abs(share) * PL.full * tune.payload_gain / PL.g - moment) / math.max(arm, 3.0)
	local t = math.max(0, kg / 1000 - tune.payload_tare_t)
	if fresh or payload_new then
		payload_t, payload_new = (PL.quiet > 0) and t or 0, false
	elseif PL.quiet >= tune.payload_wait_s then
		payload_t = payload_t + (t - payload_t) * math.min(1, dt / tune.payload_s)
	end
	local shown = math.floor(payload_t + 0.5)
	if payload_t < 1.5 then shown = 0 end
	show_int(pl, math.min(shown, 999))
end

local function incline()
	local roll, pitch = 0, 0
	if crawler_l and crawler_r then
		local l, r = crawler_l:position(), crawler_r:position()
		local dx, dy, dz = l.x - r.x, l.y - r.y, l.z - r.z
		local len = math.sqrt(dx * dx + dy * dy + dz * dz)
		if len > 0.1 then
			roll = math.deg(math.asin(math.clamp(dy / len, -1, 1)))
		end
	end
	if hull_body then
		local f = hull_body:forward()
		pitch = math.deg(math.asin(math.clamp(f.y, -1, 1)))
	end
	if scr_roll then scr_roll:turn(-roll) end
	light(rl_minus, roll < -0.5)
	show_int(rl, math.min(math.abs(roll), 99))
	light(pt_minus, pitch < -0.5)
	show_int(pt, math.min(math.abs(pitch), 99))
end

function cab(dt, fresh)
	local ok, err = pcall(screens, dt)
	if not ok then note("screens", err) end
	ok, err = pcall(incline)
	if not ok then note("incline", err) end
	ok, err = pcall(payload, dt, fresh)
	if not ok then note("payload", err) end
	local hands = machine.hands()
	if hands == nil then
		return
	end
	local deg = tune.lever_deg
	pos.la = ease(pos.la, hands:lever("stick"), dt, fresh)
	pos.lb = ease(pos.lb, hands:lever("swing"), dt, fresh)
	pos.ra = ease(pos.ra, hands:lever("boom"), dt, fresh)
	pos.rb = ease(pos.rb, hands:lever("bucket"), dt, fresh)
	local l, r = hands:travel()
	pos.tl = ease(pos.tl, l, dt, fresh)
	pos.tr = ease(pos.tr, r, dt, fresh)
	if stick_l then stick_l:turn(-pos.la * deg, -pos.lb * deg) end
	if stick_r then stick_r:turn(-pos.ra * deg, pos.rb * deg) end
	if travel_l then travel_l:turn(pos.tl * deg * 0.7) end
	if travel_r then travel_r:turn(pos.tr * deg * 0.7) end
end

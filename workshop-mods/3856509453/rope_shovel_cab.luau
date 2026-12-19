-- The operator's station: sticks, pedals, round gauges, and the tablet that shows the shovel from the side as it works.
local LEAN = 12
local BARS = { [0] = { 1, 1, 1, 1, 1, 1, 0 }, { 0, 1, 1, 0, 0, 0, 0 }, { 1, 1, 0, 1, 1, 0, 1 }, { 1, 1, 1, 1, 0, 0, 1 }, { 0, 1, 1, 0, 0, 1, 1 },
	{ 1, 0, 1, 1, 0, 1, 1 }, { 1, 0, 1, 1, 1, 1, 1 }, { 1, 1, 1, 0, 0, 0, 0 }, { 1, 1, 1, 1, 1, 1, 1 }, { 1, 1, 1, 1, 0, 1, 1 }, [-1] = { 0, 0, 0, 0, 0, 0, 0 } }
local told = {}
local KEYS = { "a", "b", "c", "d", "e", "f", "g" }
local handles, lit, digits, parts = {}, {}, {}, {}
local function get(name)
	local p = handles[name]
	if not p then p = machine.part(name); handles[name] = p end
	return p
end
local function turn(name, a) get(name):turn(a) end
local function ask(n)
	local ok, v = pcall(machine.joint_ask, n)
	return if ok and type(v) == "number" then v else 0
end
local function read(f, ...)
	local ok, v = pcall(f, ...)
	return if ok and type(v) == "number" then v else 0
end
local function show(name, on)                  -- the game draws one side of a face: turned round, a light is out
	if lit[name] ~= on then lit[name] = on; get(name):turn(if on then 0 else 180) end
end
-- v is a whole number; the places before its first figure stay dark, all but the last `least`
local function number(name, count, v, least)
	v = math.clamp(math.round(math.abs(v)), 0, 10 ^ count - 1)
	for i = count - 1, 0, -1 do
		local n = name .. i
		local d = if v > 0 or count - 1 - i < least then v % 10 else -1
		if digits[n] ~= d then
			digits[n] = d
			local bars, p = BARS[d], parts[n]
			if not p then
				p = {}
				for k = 1, 7 do p[k] = machine.part(n .. KEYS[k]) end
				parts[n] = p
			end
			for k = 1, 7 do p[k]:turn(if bars[k] == 1 then 0 else 180) end
		end
		v //= 10
	end
end
local function needle(name, share) turn(name, 125 - 250 * math.clamp(share, 0, 1)) end        -- -125 to 125 degrees, clockwise
local function cutting() return read(machine.cut_force) end

local SCALE, LINK = 0.005712, 4.5 * 0.005712 * 0.56                                            -- as drawn in src/build_mesh.py
local load, revs, at = 0, 0, 0
local edge, reach, hoist, out, swing, tram, turned = 0, 0, 0, 0, 0, 0, 0

-- The scale. The hoist holds up the arm, the dipper, its door and the dirt; what the first three need is known, the rest is
-- dirt. Dirt that has come to rest in the dipper stops pressing on it in this game (measured: the hoist then carries the
-- steel alone, to half a tonne), so a load is weighed while it is dug and lifted, the highest steady figure counts, and it
-- stays up until the door opens. Nothing is weighed before the dipper has dug: an empty one moving about weighs nothing.
local HOIST_NM = 1050000 * 8                   -- the hoist ram's full torque, as in the machine's file
local SAMPLES, LOOSE = 10, 2.5                 -- readings that have to agree, and to how many tonnes
local tons, shown, wait, opened, dug = 0, 0, 0, 0, 0
local run = {}
local function reach_of(p, q, s, c, o) return (p + o) * s + q * c end                      -- how far ahead of the shipper shaft a point stands
local function weigh(dt, s, c, o, height, gate)
	if gate > 25 then                          -- dumping
		opened += dt
		if opened > 0.3 then shown, dug = 0, 0 end
		table.clear(run)
	else
		opened = 0
	end
	tons += (shown - tons) * math.min(1, dt * 6)
	if math.abs(shown - tons) < 0.05 then tons = shown end

	wait -= dt
	if cutting() > 3000 then dug += dt end
	if wait > 0 or gate > 2 or dug < 0.3 then return end
	wait = 0.07
	local arm = reach_of(4.5, -0.2, s, c, o)
	if arm < 2.5 or height < 0.6 or cutting() > 3000 then table.clear(run) return end
	local force = read(machine.joint_load, "hoist")
	local held = math.abs(force) * HOIST_NM / 9.81
	local steel = 18000 * reach_of(3.21, 0.05, s, c, o) + 3000 * reach_of(4.26, -1.43, s, c, o)
	if held < 0.7 * steel or read(machine.joint_speed, "hoist") < -1 then return end      -- the hoist is not what holds it up just now
	table.insert(run, (held - steel) / arm / 1000)
	if #run < SAMPLES then return end
	local in_order = table.clone(run)
	table.sort(in_order)
	table.remove(run, 1)
	if in_order[SAMPLES - 1] - in_order[2] > LOOSE then return end
	local t = math.clamp((in_order[5] + in_order[6]) / 2, 0, 99.9)
	if t > 0.6 and t > shown + 0.2 then shown = t end                                      -- only ever up, until the dump
end

local READOUTS = {
	function() number("cab_lit_edge", 3, edge * 10, 2) end,
	function() number("cab_lit_reach", 3, reach * 10, 2) end,
	function() number("cab_lit_hoist_", 3, hoist, 1) end,
	function() number("cab_lit_crowd_", 2, out * 10, 2) end,
	function() number("cab_lit_swing_", 3, (swing + 0.5) % 360 // 1, 1) end,
	function() number("cab_lit_load_", 3, load * 100, 1) end,
	function() number("cab_lit_tons", 3, tons * 10, 2) end,
	function() for k = 0, 9 do show("cab_lit_bar" .. k, tons > 3 * k + 1) end end,             -- a full dipper is about 30 t
	function()
		show("cab_lit_minus", edge < -0.05)
		show("cab_lit_plus", edge > 0.05)
		show("cab_lit_on_door", machine.joint("door") > 3)
		show("cab_lit_on_swing", turned > 0.05)
		show("cab_lit_on_dig", cutting() > 15000)
		show("cab_lit_on_tram", tram > 0.05)
	end,
    function() number("cab_lit_mon_rpm", 4, revs, 1) end,
    function() number("cab_lit_mon_speed", 3, math.abs(read(machine.forward_speed)) * 36, 2) end,
    function() number("cab_lit_mon_power", 3, load * 100, 1) end,
    function()
        local ok, occupied = true, true -- cab callback runs only for its seated player
        local grade_ok, grading = pcall(function() return machine.grade("hold"):engaged() end)
        show("cab_lit_mon_run", revs > 500)
        show("cab_lit_mon_occupied", ok and occupied)
        show("cab_lit_mon_grade", grade_ok and grading)
        show("cab_lit_mon_door", machine.joint("door") > 3)
        show("cab_lit_mon_ladder", ok and occupied) -- commanded state; not a fictional position sensor
    end,
}
function cab(dt, fresh)
	if fresh then lit, digits = {}, {} end
	hoist, out = machine.joint("hoist"), machine.joint("crowd")
	swing = machine.joint("slew") + machine.joint("slew2") + machine.joint("slew3")
	local turning = ask("slew") + ask("slew2") + ask("slew3")
	turn("cab_stick_r", -ask("hoist") * LEAN)
	turned = math.abs(turning)
	get("cab_stick_l"):turn(-ask("crowd") * LEAN, turning * LEAN)
	local l, r = 0, 0
	pcall(function() l, r = machine.track_speed() end)
	tram = math.max(math.abs(l or 0), math.abs(r or 0))
	turn("cab_foot_l", math.clamp(l or 0, -1.4, 1.4) * 9)
	turn("cab_foot_r", math.clamp(r or 0, -1.4, 1.4) * 9)

	-- the side view: two folded links carry the handle out along itself, the third joint sets its angle
	local d = math.max(0.0001, out * SCALE)
	local b = math.deg(math.acos(math.clamp(d / (2 * LINK), 0, 1)))
	turn("cab_lit_a", hoist - 90 + b)
	turn("cab_lit_b", -180 - 2 * b)
	turn("cab_lit_c", 270 + b)

	local ease = if fresh then 1 else math.min(1, dt * 5)
	load += (math.clamp(math.max(read(machine.pump_load), read(machine.load), read(machine.drive_load), read(machine.cut_force) / 400000), 0, 1) - load) * ease
	revs += (read(machine.rpm) - revs) * ease
	needle("cab_lit_hoist_n", hoist / 118)
	needle("cab_lit_crowd_n", out / 4.5)
	needle("cab_lit_load_n", load)
	needle("cab_lit_rpm_n", revs / 2000)
	turn("cab_lit_swing_n", -swing)
	turn("cab_lit_cab_heading", -swing) -- screen-facing normal requires the opposite rotation sign


	local a = math.rad(hoist)
	local s, c = math.sin(a), math.cos(a)
	local lip, heel = -(6.29 + out) * c + 2.21 * s, -(5.06 + out) * c - 1.30 * s
	edge = 7.81 + math.min(lip, heel)                                                    -- the dipper's lowest edge over the tracks' ground
	reach = 6.95 + (6.29 + out) * s + 2.21 * c
	weigh(dt, s, c, out, edge, machine.joint("door"))
	at = at % #READOUTS + 1                    -- one readout a tick: each is fresh several times a second
	local ok, err = pcall(READOUTS[at])
	if not ok and not told[at] then            -- one bad readout must not stop the rest
		told[at] = true
		print("cab readout " .. at .. ": " .. tostring(err))
	end
end

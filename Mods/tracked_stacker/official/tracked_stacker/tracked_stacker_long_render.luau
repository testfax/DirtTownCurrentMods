-- Tracked Stacker 24 m, render script: what is seen and heard of it, on every game that has it. In a multiplayer session the works run from
-- here too: on every guest's game, and on the host's while another player drives the machine.
-- Built by tools/build_model.js from tools/src: edit that one, not the copy in the mod.

-- The belt's cleats, two rings of them, one on the boom and one on the folding tip, spaced alike, so that where one goes down at
-- the knee the other's comes up. n of them; they run from x0 to x1 along the belt over pulleys of radius r, each on two arms.
local LOOPS = { boom = { n = 46, x0 = 0.3365533, x1 = 14.75, mid = 7.5432766, r = 0.135, reach = 4.0357651, late = 0, lap = 860.5785808 }, head = { n = 29, x0 = 15.05, x1 = 23.98, mid = 19.515, r = 0.135, reach = 2.5004, late = 14.7134467, lap = 860.5785808 } }

local engine, noise = machine.voice("engine_voice"), machine.voice("belt")
local head_pulley, joy_l, joy_r = machine.part("head_pulley"), machine.part("joy_l"), machine.part("joy_r")
local asin, deg, pi, min, max = math.asin, math.deg, math.pi, math.min, math.max

for id, l in pairs(LOOPS) do
	l.run, l.arm, l.lag = {}, {}, {}
	for i = 1, l.n do l.run[i], l.arm[i], l.lag[i] = machine.part(id .. "_run_" .. i), machine.part(id .. "_arm_" .. i), machine.part(id .. "_lag_" .. i) end
end

-- every cleat of a ring where the belt, `way` metres on, has it: along the top, over the pulley, back underneath, and up again
local function roll(l, way)
	local straight_m, bend = l.x1 - l.x0, pi * l.r
	local loop = 2 * (straight_m + bend)
	local s, apart = (way - l.late) % loop, loop / l.n
	for i = 1, l.n do
		local x, over = l.x0, 0
		if s < straight_m then
			x = l.x0 + s
		elseif s < straight_m + bend then
			x, over = l.x1, (s - straight_m) / bend * 180
		elseif s < 2 * straight_m + bend then
			x, over = l.x1 - (s - straight_m - bend), 180
		else
			over = 180 + (s - 2 * straight_m - bend) / bend * 180
		end
		local lean = deg(asin((x - l.mid) / (2 * l.reach)))
		l.run[i]:turn(-lean)
		l.arm[i]:turn(2 * lean)
		l.lag[i]:turn(over - lean)
		s = s + apart
		if s >= loop then s = s - loop end
	end
end

-- the belt's links at the knee, fanned out over the fold
local links, bent = {}, nil
for i = 1, 15 do links[i] = machine.part("bend_" .. i) end
local function bend()
	local fold = max(0, machine.joint("head_fold") or 0)
	if bent and math.abs(fold - bent) < 0.01 then return end
	bent = fold
	for i, link in ipairs(links) do link:turn(-fold * (i - 1) / (#links - 1)) end
end

local told, time = {}, 0
local function tell(key, text, every)
	if told[key] and time - told[key] < every then return end
	told[key] = time
	local p, me = machine.body("frame"):position(), loader.player_pos and loader.player_pos()
	if me and (me.x - p.x) ^ 2 + (me.z - p.z) ^ 2 < 1600 then loader.toast(text) end
end

-- Whether this game is in a multiplayer session, and whether it is the host's (so is a single player's): from the code mod, as
-- the loader does not know on every game build. nil till the site has run a tick.
local function whose()
	if not stacker_rocks then return false, true end
	local on, who = stacker_rocks.session()
	if on == nil then return nil end
	return on == 1, on ~= 1 or who == 0
end

-- What this machine is called between its scripts: the code mod knows it by where it stands. Asked every tick, so that the
-- name goes along when it drives or is moved, and a script that starts afresh finds it.
local function name_of(last)
	local p = machine.body("frame"):position()
	return "stacker_" .. stacker_rocks.name(p.x, p.y, p.z, last and tonumber(string.match(last, "%d+")) or 0)
end

-- Where things are, metres left, up and forward of the machine's origin, with the boom as the model is built.
local PIVOT = { 0, -0.0317, -7.3614 } -- of the boom on the frame
local HINGE = { 0, 6.171, 4.8735 } -- of the folding tip on the boom
local FOOT = { 0, -0.1863, -8.6061 }
local KNEE = { 0, 5.8741, 5.0057 }
local TIP = { 0, 9.6079, 13.3921 }
local MOUTH = { 0, 8.6617, 13.7551 } -- of the hood over the tip: there the soil falls out
local UP = { 0, 0.9135, -0.4067 }
-- the hopper as stacker_rocks.grains wants it: x, back, front, the belt's height at either, lip, rim x, back, front, height
local X, BACK, FRONT, YBACK, YFRONT, LIP, RIMX, RIMBACK, RIMFRONT, RIMY = 0.43, -8.45, -6.95, -0.1182, 0.5496, 0.325, 1.75, -9.85, -6.35, 1.5
local LOW = 0.35 -- metres over the belt: higher up only what has come to rest is taken
local S0, S1, HALF = 0.1642, 1.7061, 0.36
local GRAIN_M3 = 0.00125
local ROOM = 0.06 -- m3 that may be on its way between the hopper and the belt
local STRAIGHT = 2 -- degrees the folding tip may be off and the belt still runs

-- the folding tip is down and in line
local function straight() return (machine.joint("head_fold") or 0) < STRAIGHT end

local function turned(body, x, y, z)
	local r, u, w = body:right(), body:up(), body:forward()
	return u.x * y + w.x * z - r.x * x, u.y * y + w.y * z - r.y * x, u.z * y + w.z * z - r.z * x
end

-- The works, for both scripts (tools/shared/works.luau): loose soil out of the hopper, up the belt, off its tip. Loose soil is
-- each player's own in a multiplayer session, so every player's game has the works running for the soil that player brought. On
-- the host's game they run in the step script, or in the render script while another player's game drives the machine; on
-- another player's game always in the render script.
-- `show`: the same for what the other players brought, only to be seen. Their games do the work.
local function make_works(tell, show)
	local me = { taken = 0, laid = 0, inside = 0 } -- m3
	local slot = nil -- this conveyor's number with the code mod
	local fed = {} -- taken out of the hopper, not on the belt yet: { name, id, m3 } each
	local pace = 0 -- how fast the belt runs, 0..1
	local stuck = 0
	local noted = ""

	-- the code mod, where it is and works
	function me.open(machine_name)
		if not slot and stacker_rocks and machine_name then slot = stacker_rocks.open(machine_name .. (show and "~" or "")) end
		return slot
	end

	local function put(name, id, m3)
		for _, e in ipairs(fed) do
			if e.id == id then
				e.m3 = e.m3 + m3
				return
			end
		end
		table.insert(fed, { name = name, id = id, m3 = m3 })
	end

	-- What is on its way is noted down with the code mod, so that whichever script of this game goes on with the works has it,
	-- when the seat passes to another player's game and back. What is on the belt is the code mod's own anyway.
	local function recall()
		local note = stacker_rocks.stash(slot) or ""
		if note == noted then return end
		fed = {}
		for name, id, m3 in string.gmatch(note, "(%S+) (%d+) (%S+);") do table.insert(fed, { name = name, id = tonumber(id), m3 = tonumber(m3) }) end
	end
	local function note()
		local out = {}
		for i, e in ipairs(fed) do out[i] = string.format("%s %d %.9g;", e.name, e.id, e.m3) end
		local text = table.concat(out)
		if text == noted then return end
		noted = text
		stacker_rocks.stash(slot, noted)
	end

	function me.run(dt, go)
		go = go and straight()
		recall()
		pace = go and math.min(1, pace + dt) or math.max(0, pace - dt)
		local frame, boom, head = machine.body("frame"), machine.body("boom"), machine.body("head")
		-- the boom hangs on the frame and the tip on the boom: all of it is reckoned from the hinges
		local o = frame:position()
		local x, y, z = turned(frame, PIVOT[1], PIVOT[2], PIVOT[3])
		local a, b, c = turned(boom, PIVOT[1], PIVOT[2], PIVOT[3])
		x, y, z = o.x + x - a, o.y + y - b, o.z + z - c -- where the machine's origin would be, had it the boom's turn
		a, b, c = turned(boom, HINGE[1], HINGE[2], HINGE[3])
		local hx, hy, hz = x + a, y + b, z + c

		local inside = 0
		for _, e in ipairs(fed) do inside = inside + e.m3 end
		if go then
			local u, w = boom:up(), boom:forward()
			local name, id, m3 = stacker_rocks.grains(slot, x, y, z, u.x, u.y, u.z, w.x, w.y, w.z, X, BACK, FRONT, YBACK, YFRONT, LIP, RIMX, RIMBACK, RIMFRONT, RIMY,
				LOW, math.max(0, math.min(8, math.floor((ROOM - inside) / GRAIN_M3 + 0.5))))
			if name then
				put(name, id, m3)
				inside = inside + m3
				me.taken = me.taken + m3
			end
		end
		me.inside = inside

		local lot, at -- the largest lot goes on the belt first
		for i, e in ipairs(fed) do
			if not lot or e.m3 > lot.m3 then lot, at = e, i end
		end
		local fx, fy, fz = turned(boom, FOOT[1], FOOT[2], FOOT[3])
		local kx, ky, kz = turned(boom, KNEE[1], KNEE[2], KNEE[3])
		local tx, ty, tz = turned(head, TIP[1] - HINGE[1], TIP[2] - HINGE[2], TIP[3] - HINGE[3])
		local ux, uy, uz = turned(head, UP[1], UP[2], UP[3])
		local mx, my, mz = turned(head, MOUTH[1] - HINGE[1], MOUTH[2] - HINGE[2], MOUTH[3] - HINGE[3])
		local taken, _, waiting, poured = stacker_rocks.belt(slot, x + fx, y + fy, z + fz, hx + tx, hy + ty, hz + tz, ux, uy, uz, HALF, pace * tune.belt_speed, dt,
			lot and lot.id or -1, lot and math.min(lot.m3, tune.rate_lps * 0.001 * dt) or 0, S0, S1, x + kx, y + ky, z + kz, hx + mx, hy + my, hz + mz)
		if lot and taken and taken > 0 then
			lot.m3 = lot.m3 - taken
			if lot.m3 <= 1e-9 then table.remove(fed, at) end
		end
		me.laid = me.laid + (poured or 0)
		note()
		stuck = (waiting or 0) > 40 and stuck + dt or 0
		if stuck > 1.5 and go and not show then tell("stuck", "Belt blocked: clear the pile", 8) end
	end

	return me
end
local works = make_works(tell)
local others = make_works(tell, true) -- what the other players brought: their games convey it, here it is only seen
local cleared, started = false, false
local away, left = false, nil -- another player's game drives it, and this is the host's; what its arm last said
local my_name = nil
local speed, way, ask_wait, loop_wait = 0, 0, 0, 0
local told_on, busy = false, false
local online, ours, guest = false, false, false -- in a session; this game has the works for its own soil; it is a guest's
local ROUND = 5.6 -- as in tools/build_run_sound.js: the recording goes round in this without a seam, each start ends the last one at once
local heard = false
local drive, steer, lift, fold = 0, 0, 0, 0
local last_f = nil

function render(dt)
	if dt <= 0 then return end
	time = time + dt
	-- What the step script leaves in the loader's store is read here. Another player's game has no such line: it goes by the
	-- arm the game sends it (see the step script's signal).
	ask_wait = ask_wait - dt
	if stacker_rocks then my_name = name_of(my_name) end
	local session, host = whose()
	if ask_wait <= 0 and session ~= nil then
		ask_wait = 0.1
		guest = session and not host
		online = session and my_name ~= nil
		local copy = machine.is_copy()
		local state = not guest and store and my_name and store.get("tracked_stacker", my_name) or false
		-- while another player drives it, no step script of this game runs: the arm says whether the belt does
		local up = (machine.joint("works") or 0) > 20
		local was = away
		away = online and host and copy and works.open(my_name) ~= nil
		if my_name and store and not guest then
			if not cleared then
				cleared = true -- what is there is from the last time it was played
				store.set("tracked_stacker", my_name .. "/left", nil)
			end
			if away and (left ~= up or not was) then
				left = up
				store.set("tracked_stacker", my_name .. "/left", up)
			end
		end
		told_on = state == true
		if guest or copy then told_on = up end -- so it is seen running without the code mod too
		local slot = my_name and works.open(my_name)
		ours = guest and online and slot ~= nil
		online = online and others.open(my_name) ~= nil
		busy = slot ~= nil and stacker_rocks.riding(slot) + (online and stacker_rocks.riding(others.open()) or 0) > 60
	end
	if ours or away then works.run(min(dt, 0.1), told_on) end
	if online then others.run(min(dt, 0.1), told_on) end
	local on = told_on and straight()
	speed = on and min(1, speed + dt) or max(0, speed - dt) -- as the works' own, so the load keeps to the belt
	if speed > 0 or not started then
		started = true
		way = (way + speed * dt * tune.belt_speed) % LOOPS.boom.lap
		for _, l in pairs(LOOPS) do roll(l, way) end
		head_pulley:turn(deg(way / LOOPS.head.r) % 360)
	end

	bend()

	-- the operator's sticks follow what the machine does
	local ease = min(1, dt * 12)
	local f = machine.body("frame"):forward()
	local yaw = last_f and (last_f.z * f.x - last_f.x * f.z) / dt or 0
	last_f = f
	local function to(v, full) return max(-1, min(1, v / full)) end
	drive = drive + (to(machine.forward_speed(), 1.2) - drive) * ease
	steer = steer + (to(yaw, 0.4) - steer) * ease
	lift = lift + (to(machine.joint_speed("boom_raise") or 0, 1.5) - lift) * ease
	fold = fold + (to(machine.joint_speed("head_fold") or 0, 10) - fold) * ease
	joy_l:turn(drive * 16, -steer * 16)
	joy_r:turn(-lift * 16, -fold * 16)

	-- heard: the engine labours while it conveys. The game's engine stops when the seat is left, so the belt's own noise is a
	-- recording of its own, played end to end while it runs.
	engine:load(max(0, min(1, machine.drive_load() + speed * (busy and 0.4 or 0.15))))
	loop_wait = loop_wait - dt
	if on and (not heard or loop_wait <= 0) then
		loop_wait = heard and loop_wait > -0.1 and loop_wait + ROUND or ROUND -- what this frame was late by is made up for, so it keeps time
		heard = true
		noise:hit(1)
	elseif heard and not on then
		heard = false
		noise:hit(0.05) -- the soft one: the belt running down, which ends the running one
	end
end

-- Tracked crusher, render script: what is seen and heard of it, on every game that has it. In a multiplayer session the
-- works run from here too: on every guest's game, and on the host's while another player drives the machine.

-- The belts, for both scripts (tools/shared/belts.luau).
-- Where the belts hang on the frame. All that is on a belt is reckoned from its hinge: a body's position() is not that point
-- but the whole machine's origin, carried along with the body.
local HINGE = { main_conveyor = { 0, 0.15, 1.9 }, side_conveyor = { 1.6709, 0.4852, 0.3 }, frame = { 0, 0, 0 } }
-- The belts' lines: foot, tip, up in their body's frame. half: how far to the sides the soil lies; s0, s1: where it comes
-- down on them, metres from the foot; mode: see crusher_rocks.belt.
local LINES = {
	feed = { k = 2, body = "frame", at = { 0, 0.0999, -2.7009, 0, 0.2191, -0.2638, 0, 0.9988, -0.0488 }, half = 0.34, s0 = 0.75, s1 = 1.85, mode = 0, pace = 0.8 },
	main = { k = 0, body = "main_conveyor", at = { 0, 0.0588, 0.0823, 0, 2.3196, 4.5195, 0, 0.891, -0.454 }, half = 0.32, s0 = 0.05, s1 = 0.6, mode = 1, pace = 1 },
	side = { k = 1, body = "side_conveyor", at = { -0.8321, -0.2869, 0, 3.0771, 1.1359, 0, -0.342, 0.9397, 0 }, foot = { 0.8388, 0.1983, 0.3 }, knee = { 0, 0.015, 0 }, half = 0.21, s0 = 0.05, s1 = 0.5, mode = 1, pace = 1 },
}

local function place(body, x, y, z)
	local p, r, u, f = body:position(), body:right(), body:up(), body:forward()
	return p.x - r.x * x + u.x * y + f.x * z, p.y - r.y * x + u.y * y + f.y * z, p.z - r.z * x + u.z * y + f.z * z
end

-- the same for a point on a belt: metres from its hinge, along the belt body's own axes
local function on(name, x, y, z)
	local h, body = HINGE[name], machine.body(name)
	local ox, oy, oz = place(machine.body("frame"), h[1], h[2], h[3])
	local r, u, f = body:right(), body:up(), body:forward()
	return ox - r.x * x + u.x * y + f.x * z, oy - r.y * x + u.y * y + f.y * z, oz - r.z * x + u.z * y + f.z * z
end

-- a belt's foot, tip, up and knee in the world, all that crusher_rocks.belt asks of where it is
local function run_belt(slot, line, speed, dt, mode, id, m3)
	local l = LINES[line]
	local a = l.at
	local x, y, z = on(l.body, a[1], a[2], a[3])
	local tx, ty, tz = on(l.body, a[4], a[5], a[6])
	local ux, uy, uz = on(l.body, a[1] + a[7], a[2] + a[8], a[3] + a[9])
	ux, uy, uz = ux - x, uy - y, uz - z
	-- the side belt folds at a knee, and its foot stays where it is on the frame
	local kx, ky, kz = (x + tx) / 2, (y + ty) / 2, (z + tz) / 2
	if l.knee then
		x, y, z = on("frame", l.foot[1], l.foot[2], l.foot[3])
		kx, ky, kz = on(l.body, l.knee[1], l.knee[2], l.knee[3])
	end
	return crusher_rocks.belt(slot, l.k, x, y, z, tx, ty, tz, ux, uy, uz, l.half, speed, dt, mode, id, m3, l.s0, l.s1, kx, ky, kz)
end

-- the belts' cleats: how many, and the line they run on, metres from the hinge (tools/build_model.js, conveyor)
local ARM = 1.5
local LOOPS = { main = { n = 22, x0 = 0.15, x1 = 4.98, mid = 2.5, r = 0.135, way = 0 }, feed = { n = 11, x0 = 0.15, x1 = 2.44, mid = 1.23, r = 0.135, way = 0 }, side = { n = 14, x0 = 0.15, x1 = 3.18, mid = 1.6, r = 0.135, way = 0 }, side_foot = { n = 5, x0 = -0.8595, x1 = -0.05, mid = -0.5197, r = 0.135, way = 1.0095 } }

local engine, noise = machine.voice("engine_voice"), machine.voice("crusher")
local part = {}
for _, n in ipairs({ "jaw", "feeder", "flywheels", "flywheel", "screen_deck", "main_pulley", "side_pulley", "feed_pulley", "joy_l", "joy_r" }) do
	part[n] = machine.part(n)
end

for id, l in pairs(LOOPS) do
	l.run, l.arm, l.lag = {}, {}, {}
	for i = 1, l.n do l.run[i], l.arm[i], l.lag[i] = machine.part(id .. "_run_" .. i), machine.part(id .. "_arm_" .. i), machine.part(id .. "_lag_" .. i) end
end

-- every cleat `by` metres on: along the top to the tip, over its pulley, back underneath, and over the foot's
local function roll(l, by)
	local straight, bend = l.x1 - l.x0, math.pi * l.r
	local loop = 2 * (straight + bend)
	l.way = (l.way + by) % loop
	for i = 1, l.n do
		local s, x, over = (l.way + (i - 1) * loop / l.n) % loop, l.x0, 0
		if s < straight then
			x = l.x0 + s
		elseif s < straight + bend then
			x, over = l.x1, (s - straight) / bend * 180
		elseif s < 2 * straight + bend then
			x, over = l.x1 - (s - straight - bend), 180
		else
			over = 180 + (s - 2 * straight - bend) / bend * 180
		end
		local lean = math.deg(math.asin((x - l.mid) / (2 * ARM)))
		l.run[i]:turn(-lean)
		l.arm[i]:turn(2 * lean)
		l.lag[i]:turn(over - lean)
	end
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
	if not crusher_rocks then return false, true end
	local on, who = crusher_rocks.session()
	if on == nil then return nil end
	return on == 1, on ~= 1 or who == 0
end

-- What this machine is called between its scripts: the code mod knows it by where it stands. Asked every tick, so that the
-- name goes along when it drives or is moved, and a script that starts afresh finds it.
local function name_of(last)
	local p = machine.body("frame"):position()
	return "crusher_" .. crusher_rocks.name(p.x, p.y, p.z, last and tonumber(string.match(last, "%d+")) or 0)
end

-- The works, for both scripts (tools/shared/works.luau): what is taken in, crushed, sorted and let fall. Loose soil is each
-- player's own in a multiplayer session, so every player's game has the works running for the soil that player brought. On the
-- host's game, which has the boulders too, they run in the step script, or in the render script while another player's game
-- drives the machine; on another player's game always in the render script.
-- `show`: the same for what the other players brought, only to be seen. Their games do the work; the code mod tells what lies in
-- the hopper there.
local function make_works(tell, show)
-- what comes out of what: { main belt, side belt, share that goes to the main belt }. SAME = the material itself.
local SAME = "SAME"
-- Stone gives gravel alone, earth gives earth alone; only what is a mixture by itself comes out as both.
local SPLIT = {
	rock = { "gravel", SAME, 1 },
	gravel = { "gravel", SAME, 1 },
	concrete = { "gravel", SAME, 1 },
	asphalt = { "gravel", SAME, 1 },
	quartz = { "quartz_gravel", SAME, 1 },
	quartz_gravel = { SAME, SAME, 1 },
	rusty_ore = { SAME, SAME, 1 },
	rusty_ore_2 = { SAME, SAME, 1 },
	blue_ore_2 = { SAME, SAME, 1 },
	moraine = { "gravel", "dirt", 0.60 },
	roadmix = { "gravel", "dirt", 0.60 },
}
local SOFT = { SAME, SAME, 0.0 } -- earth, clay, sand, snow: nothing to crush, all of it falls through the screen

-- the site's own numbers of the products, from the code mod
local ids = {}

-- places in the machine's frame: metres left, up and forward of the body's origin
-- a boulder whose middle is in here lies in the hopper: from x, y, z to x, y, z
local HOPPER = { -1.65, 0.2, -4.05, 1.65, 3.65, -0.45 }
-- The hopper for loose soil: its throat over the feed belt, then the height of the rim and its x0, z0, x1, z1. The soil lies
-- in it as the game's own, and is taken from the bottom only as fast as it is crushed: the throat is the feeder's deck, on over
-- the jaw's mouth. What lies over LOW, just over the feeder's sides, may still be falling: it is taken once it has come to rest.
local THROAT = { -0.66, 0.9638, -3.1743, 0.66, 1.54, -0.8 }
local RIM = { 2.45, -1.75, -4.05, 1.75, -0.45 }
local LOW = 1.64
-- along the throat from here on is the jaw's mouth, where the soil is taken; short of it the feeder carries it on
local MOUTH = -1.88
-- m3 of soil and of broken boulders that may be on its way between the hopper and the jaw; the rest waits. Of boulders enough
-- to keep the main belt covered from one blow to the next.
local ROOM, STOCK = 0.4, 0.8
local GRAIN_M3 = 0.00125
-- Solid rock comes out as twice its volume of loose stuff, as from the game's own crusher (crush.yield). Only boulders: what
-- is loose already passes one to one, or the same gravel could be put through again and again.
local SWELL = 2
local BREAK_OVER = 0.4 -- m3: a larger boulder is broken into pieces first (the game's own crusher: 0.8, its mouth is larger)
local BLOW = 1.5 -- seconds to a blow, as the game's own crusher

-- What was loose in the hopper and what was a boulder go through side by side, each at its own rate (lps) and with room of its own:
-- soil falls in by itself all the time, and with one room for both no boulder ever found any.
-- fed: come down on the feed belt, { name, id, m3 } each; raw: in the jaw, likewise
local lanes = {
	loose = { fed = {}, raw = {}, swell = 1, lps = tune.pass_lps },
	solid = { fed = {}, raw = {}, swell = SWELL, lps = tune.crush_lps },
}
local belts = {
	main = { held = {}, full = false },
	side = { held = {}, full = false },
}
local going = false
local clock = 0
local slot = nil -- this crusher's number with the code mod
local side_pace = 1 -- the side belt's share of the belts' speed: it stands while it is folded up
local pace = 0 -- how fast the belts run, 0..1
local me = { bites = 0, inside = 0, held = 0, taken = 0, laid = 0, boulder = 0 } -- bites: boulders broken or taken; the rest m3
-- The boulders between the rolls, two at a time, each with a slot of its own at the code mod; since when each one has been in there
local bites = {}
for i = 1, 2 do bites[i] = { since = {}, broke = {}, lost = 0, asked = false } end

local function total(list)
	local sum = 0
	for _, e in ipairs(list) do sum = sum + e.m3 end
	return sum
end

local function put(list, name, id, m3)
	if m3 <= 0 then return end
	for _, e in ipairs(list) do
		if e.id == id and e.name == name then
			e.m3 = e.m3 + m3
			return
		end
	end
	table.insert(list, { name = name, id = id, m3 = m3 })
end

-- a product's number, or the raw material's own where this site does not hold the product
local function product(want, name, id)
	if want == SAME or not ids[want] then
		if name == "rock" and ids.gravel then return "gravel", ids.gravel end -- never loose rock: it would set as bedrock
		return name, id
	end
	return want, ids[want]
end

-- The side belt carries up to 16 degrees over its working slope; folded up further, all goes to the main belt, till it is
-- let down under 13 again.
local folded = false
local function sorts()
	folded = (machine.joint("side_fold") or 0) > (folded and 13 or 16)
	return not folded
end

-- one belt's tick: what it carries moves on, and of `list` as much gets on it as finds room, the largest lot first.
-- What fell off its tip, and the lumps that found no room to fall.
local function belt(line, dt, list, most, drop)
	local l = LINES[line]
	local e
	for _, h in ipairs(list or {}) do
		if not e or h.m3 > e.m3 then e = h end
	end
	local taken, _, waiting, poured = run_belt(slot, line, pace * l.pace * (line == "side" and side_pace or 1) * tune.belt_speed, dt, drop and 2 or l.mode,
		e and e.id or -1, e and math.min(e.m3, most) or 0)
	taken = taken or 0
	if e and taken > 0 then
		e.m3 = e.m3 - taken
		if e.m3 <= 1e-6 then
			for i, h in ipairs(list) do
				if h == e then
					table.remove(list, i)
					break
				end
			end
		end
		return poured or 0, waiting or 0, e.name, e.id, taken
	end
	return poured or 0, waiting or 0
end

local function inside(lane) return total(lane.fed) + total(lane.raw) end

-- loose soil coming down on the feed belt, and the three belts
local function convey(frame, dt, sorting)
	if going then
		local p, u, f, b = frame:position(), frame:up(), frame:forward(), THROAT
		local name, id, m3 = crusher_rocks.grains(slot, p.x, p.y, p.z, u.x, u.y, u.z, f.x, f.y, f.z,
			b[1], b[2], b[3], b[4], b[5], b[6], RIM[1], RIM[2], RIM[3], RIM[4], RIM[5], LOW,
			math.max(0, math.min(8, math.floor((ROOM - inside(lanes.loose)) / GRAIN_M3))), MOUTH)
		if name then
			put(lanes.loose.fed, name, id, m3)
			me.taken = me.taken + m3
		end
	end
	-- no more gets on the feed belt than the rolls keep up with
	local lane, least, rate = lanes.loose, math.huge, 0
	for _, l in pairs(lanes) do
		local lies = total(l.raw)
		if #l.fed > 0 and lies < 0.25 then
			rate = rate + l.lps
			if lies / l.lps < least then lane, least = l, lies / l.lps end
		end
	end
	local _, _, name, id, m3 = belt("feed", dt, lane.fed, rate * 0.0012 * dt)
	if name then put(lane.raw, name, id, m3) end
	side_pace = sorting and math.min(1, side_pace + dt) or math.max(0, side_pace - dt)
	local poured, waiting = belt("main", dt, belts.main.held, 1)
	local more, stuck = belt("side", dt, sorting and belts.side.held or nil, 1, not sorting)
	me.laid = me.laid + poured + more
	for id, n in pairs({ main = waiting, side = stuck }) do
		local b = belts[id]
		b.stuck = n > 40 and (b.stuck or 0) + dt or 0
		b.full = b.stuck > 1.5
	end
end

-- all of a lane that is in the jaw goes through side by side, so stone and earth together come out together
local function crush(lane, dt, sorting)
	local raw = lane.raw
	local all = total(raw)
	if all <= 0 then return end
	local share = math.min(1, lane.lps * 0.001 * dt / all)
	for i = #raw, 1, -1 do
		local e = raw[i]
		local m3 = e.m3 * share
		if share == 1 or e.m3 - m3 <= 1e-6 then
			m3 = e.m3
			table.remove(raw, i)
		else
			e.m3 = e.m3 - m3
		end
		local name = e.name
		m3 = m3 * lane.swell
		local s = SPLIT[name] or SOFT
		local coarse, coarse_id = product(s[1], name, e.id)
		local fine, fine_id = product(s[2], name, e.id)
		if sorting then
			put(belts.main.held, coarse, coarse_id, m3 * s[3])
			put(belts.side.held, fine, fine_id, m3 * (1 - s[3]))
		else
			-- the side belt is folded up: the screen is passed by, and all of it leaves over the main belt crushed
			put(belts.main.held, coarse, coarse_id, m3)
		end
	end
end

-- A boulder between the rolls: it is worked on for a while, then the code mod breaks it into pieces, those into smaller
-- ones, and takes away what is small enough: that goes on over the feed belt. The answer to a request comes a tick later.
local function chew(bite, other, frame, dt, room, empty)
	local p, u, f, b = frame:position(), frame:up(), frame:forward(), HOPPER
	local big = bite.body and bite.m3 > BREAK_OVER
	-- one that came out of a blow as it went in is taken whole
	if big and bite.broke[bite.body] and bite.m3 > bite.broke[bite.body] * 0.95 then big = false end
	-- one larger than the whole bin is taken when the bin is empty
	local eat = going and bite.body and clock - bite.since[bite.body] >= (big and BLOW or 0.35) and (big or bite.m3 <= room or empty)
	local body, name, id, m3, done = crusher_rocks.ask(bite.slot, p.x, p.y, p.z, u.x, u.y, u.z, f.x, f.y, f.z,
		b[1], b[2], b[3], b[4], b[5], b[6], eat and bite.body or -1, big and BREAK_OVER or 1e9, other.body or -1)
	bite.asked = eat
	if body and done == 0 and body == other.body then body = nil end -- both came upon it in the same tick
	if done == 1 then
		put(lanes.solid.fed, name, id, m3)
		me.taken, me.bites = me.taken + m3, me.bites + 1
		bite.since[body], bite.broke[body], bite.body = nil, nil, nil
	elseif done == 2 then
		me.bites = me.bites + 1
		bite.since[body], bite.broke[body], bite.body = nil, m3, nil
	elseif body then
		bite.body, bite.m3, bite.lost = body, m3, 0
		bite.since[body] = bite.since[body] or clock
	elseif bite.body then
		bite.lost = bite.lost + dt
		if bite.lost > 0.5 then bite.body, bite.since, bite.broke = nil, {}, {} end
	end
end

-- the code mod, where it is and works
function me.open(machine_name)
	if not slot and crusher_rocks and machine_name then 
		slot = crusher_rocks.open(machine_name .. (show and "~" or ""))
		if not show then bites[1].slot, bites[2].slot = slot, crusher_rocks.open(machine_name .. "+") end
	end
	return slot
end

-- What is inside is noted down with the code mod every time, so that whichever script of this game goes on with the works has
-- it, when the seat passes to another player's game and back. What is on the belts is the code mod's own anyway.
local noted = ""
local LISTS = { f = lanes.loose.fed, r = lanes.loose.raw, g = lanes.solid.fed, q = lanes.solid.raw, m = belts.main.held, s = belts.side.held }
local function recall()
	local note = crusher_rocks.stash(slot) or ""
	if note == noted then return end
	for _, list in pairs(LISTS) do
		for i = #list, 1, -1 do list[i] = nil end
	end
	for k, name, id, m3 in string.gmatch(note, "(%a) (%S+) (%d+) (%S+);") do
		table.insert(LISTS[k], { name = name, id = tonumber(id), m3 = tonumber(m3) })
	end
end
local function note()
	local out = {}
	for k, list in pairs(LISTS) do
		for _, e in ipairs(list) do table.insert(out, string.format("%s %s %d %.9g;", k, e.name, e.id, e.m3)) end
	end
	noted = table.concat(out)
	crusher_rocks.stash(slot, noted)
end

local function run(dt, go)
	going = go
	local frame, sorting = machine.body("frame"), sorts()
	for _, n in ipairs({ "gravel", "dirt", "quartz_gravel" }) do
		ids[n] = ids[n] or crusher_rocks.material(n)
	end
	if not go then
		-- one asked for in the very tick the crusher was switched off still counts
		for i, bite in ipairs(bites) do
			if bite.asked then chew(bite, bites[3 - i], frame, dt, 0, false) end
		end
		for _, bite in ipairs(bites) do bite.body, bite.since, bite.broke = nil, {}, {} end
		-- the belts run down with what is on them, and keep it
		pace = math.max(0, pace - dt)
		convey(frame, dt, sorting)
		return
	end
	me.held = total(belts.main.held) + total(belts.side.held)
	local solid = inside(lanes.solid)
	me.inside = inside(lanes.loose) + solid
	me.boulder = 0
	for _, bite in ipairs(bites) do me.boulder = me.boulder + (bite.body and bite.m3 or 0) end
	pace = math.min(1, pace + dt)
	if not show then
		for i, bite in ipairs(bites) do chew(bite, bites[3 - i], frame, dt, STOCK - solid, solid < 0.2) end
	end
	if me.held < 1.5 then
		for _, lane in pairs(lanes) do crush(lane, dt, sorting) end
	end
	convey(frame, dt, sorting)
	if show then return end
	if belts.main.full then tell("main", "Main belt blocked: clear the pile", 8) end
	if belts.side.full and sorting then tell("side", "Side belt blocked: clear the pile", 8) end
end

function me.run(dt, go)
	clock = clock + dt
	recall()
	run(dt, go)
	note()
end

return me
end

local works = make_works(tell)
local others = make_works(tell, true) -- what the other players brought: their games crush it, here it is only seen
local cleared = false
local away, left = false, nil -- another player's game drives it, and this is the host's; what its arm last said
local started = false
local my_name = nil
local folded, side_pace = false, 1 -- the side belt stands while it is folded up too far to be fed: the step script's own limits
local speed, turned, phase = 0, 0, 0
local ask_wait = 0
local heard = false -- the recording of the running crusher is on
local busy = false -- there is something in it
local told_on = false
local online, ours = false, false -- in a session; this is a guest's game, with the works for its own soil
local guest = false -- another player's game is told by the arm "works" that the crusher runs
-- as in tools/build_sound.js: the recording is a real jaw crusher biting every BITE s, its round NB bites; the jaw closes at
-- CLOSE of a bite from the round's start. The jaw and the flywheels turn with it, so what is heard bites with what is seen.
-- The game cuts a klonk's recording off after about 8.5 s, so the round is shorter and started again here.
local BITE, NB, CLOSE = 0.230, 26, 0.80
local heard_bites = 0 -- how far the recording has gone, in bites
-- 3.5: the takes are two of the stop, four rounds empty, four crushing (softest first, the hit names one): the crushing ones
-- play only while something is in it, swapped at a bite's end so the jaw stays on the beat; empty again after a while without
local heard_full, full_for, empty_for = false, 0, 0
local HIT_EMPTY, HIT_FULL, HIT_STOP = 0.39, 1, 0.02
local drive, steer, lift, fold = 0, 0, 0, 0
local last_f = nil

function render(dt)
	if dt <= 0 then return end
	local ease = math.min(1, dt * 12)
	time = time + dt
	-- What the step script leaves in the loader's store is read here. Another player's game has no such line: it goes by the
	-- arm the game sends it (see the step script's signal).
	ask_wait = ask_wait - dt
	if crusher_rocks then my_name = name_of(my_name) end
	local session, host = whose()
	if ask_wait <= 0 and session ~= nil then
		ask_wait = 0.1
		guest = session and not host
		online = session and my_name ~= nil
		local state = not guest and store and my_name and store.get("tracked_crusher", my_name) or nil
		-- while another player drives it, no step script of this game runs: the arm says whether the crusher does
		local up = (machine.joint("works") or 0) > 20
		local was = away
		away = online and host and machine.is_copy() and works.open(my_name) ~= nil
		if my_name and store and not guest then
			if not cleared then
				cleared = true
				store.set("tracked_crusher", my_name .. "/left", nil)
			end -- what is there is from the last time it was played
			if away and (left ~= up or not was) then
				left = up
				store.set("tracked_crusher", my_name .. "/left", up)
			end
		end
		if away then state = up and works.bites end
		told_on = state ~= nil and state ~= false
		if guest or machine.is_copy() then told_on = up end -- so it is seen running without the code mod too
		local slot = my_name and works.open(my_name)
		ours = guest and online and slot ~= nil
		online = online and others.open(my_name) ~= nil
		busy = slot and crusher_rocks.stash(slot) ~= "" or online and crusher_rocks.stash(others.open()) ~= ""
	end
	if ours or away and machine.is_copy() then works.run(math.min(dt, 0.1), told_on) end
	if online then others.run(math.min(dt, 0.1), told_on) end
	local on = told_on
	speed = on and math.min(1, speed + dt) or math.max(0, speed - dt) -- as the step script's own, so the load keeps to the belt

	-- flywheels and jaw at a turn a bite (261 a minute), the feeder's and the screen's shake, the belts
	if heard and speed >= 1 then
		turned = ((heard_bites + 0.25 - CLOSE) * 360) % 360 -- closed (sin = 1) as the recording bites
	else
		turned = (turned + speed * dt * 360 / BITE) % 360
	end
	phase = (phase + speed * dt * 2 * math.pi * 9) % (2 * math.pi)
	part.flywheel:turn(turned)
	part.flywheels:turn(turned)
	part.feeder:turn(0.35 * speed * math.sin(phase * 1.6)) -- the vibrating feeder: a quick small throw
	part.jaw:turn(1.6 * speed * math.sin(math.rad(turned)))
	part.screen_deck:turn(1.2 * speed * math.sin(phase))
	folded = (machine.joint("side_fold") or 0) > (folded and 13 or 16)
	side_pace = folded and math.max(0, side_pace - dt) or math.min(1, side_pace + dt)
	for _, id in ipairs({ "main", "side", "side_foot", "feed" }) do
		if speed > 0 or not started then roll(LOOPS[id], speed * dt * tune.belt_speed * (id == "feed" and 0.8 or (id == "side" or id == "side_foot") and side_pace or 1)) end
		if part[id .. "_pulley"] then part[id .. "_pulley"]:turn(math.deg(LOOPS[id].way / LOOPS[id].r) % 360) end
	end
	started = true

	-- the operator's sticks follow what the machine does
	local f = machine.body("frame"):forward()
	local yaw = last_f and (last_f.z * f.x - last_f.x * f.z) / dt or 0
	last_f = f
	local function to(v, full) return math.max(-1, math.min(1, v / full)) end
	drive = drive + (to(machine.forward_speed(), 1.2) - drive) * ease
	steer = steer + (to(yaw, 0.4) - steer) * ease
	lift = lift + (to(machine.joint_speed("main_raise") or 0, 6) - lift) * ease
	fold = fold + (to(machine.joint_speed("side_fold") or 0, 12) - fold) * ease
	part.joy_l:turn(drive * 16, -steer * 16)
	part.joy_r:turn(-lift * 16, -fold * 16)

	-- heard: the engine labours while it crushes. The game's engine stops when the seat is left, so the crusher's own
	-- noise (engine and jaw) is a recording of its own, started again as it comes round; each start ends the last one at once, and so
	-- does the soft hit, which plays the machine running down. A breaking boulder has the rock's own
	-- sound, from the game: another start of this one would be heard as a second engine.
	engine:load(math.max(0, math.min(1, machine.drive_load() + speed * (busy and 0.65 or 0.25))))
	local was_bite = math.floor(heard_bites)
	heard_bites = heard_bites + dt / BITE
	if busy then full_for, empty_for = full_for + dt, 0 else full_for, empty_for = 0, empty_for + dt end
	local want_full = heard_full and empty_for < 1.5 or not heard_full and full_for > 0.2
	if on and (not heard or heard_bites >= NB) then
		heard_bites = heard and heard_bites < NB + 0.5 and heard_bites - NB or 0 -- what a frame was late does not add up
		heard, heard_full = true, want_full
		noise:hit(heard_full and HIT_FULL or HIT_EMPTY) -- the game picks about the take the hit names: two alike either side of it
	elseif heard and on and want_full ~= heard_full and math.floor(heard_bites) > was_bite then
		heard_bites = heard_bites - math.floor(heard_bites) -- the other round from its start, at the same point of the bite
		heard_full = want_full
		noise:hit(heard_full and HIT_FULL or HIT_EMPTY)
	elseif heard and not on then
		heard = false
		noise:hit(HIT_STOP)
	end
end

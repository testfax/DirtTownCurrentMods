-- Tracked Stacker 24 m, step script: its switch, and the works while this game runs them. Runs only where the machine is simulated.
-- Built by tools/build_model.js from tools/src: edit that one, not the copy in the mod.
--
-- The code mod tracked_stacker_rocks (the stacker_rocks table) takes loose soil out of the hopper, shows it riding on the belt and
-- lets it fall off the tip as the game's own loose soil does. Without it the belt cannot be switched on and says what is missing.
--
-- In a multiplayer session loose soil is each player's own, and every player's game conveys what that player brought. On the
-- host's game this script does it, while nobody or the host has the seat. While another player has it, it runs on that player's
-- game, where it only moves the arm "works" by the switch; the render scripts follow the arm and do the works, and the host's
-- leaves what the arm last said for this script.
-- Nothing is made up and nothing is lost but what is on the belt when a save is loaded.

local clock, log_wait, ask_wait = 0, 0, 0
local was_in, logged = false, 0
-- The game stops the machine's engine when the seat is left. So the belt's own state is kept here, and it runs on by itself
-- until it is switched off from the seat. It always starts switched off, and only a press of its key changes that.
local running = false
local want = nil -- on another player's game: where the arm is being moved to
local sent, send_wait, my_name = nil, 0, nil
local told = {}

local function tell(key, text, every)
	if told[key] and clock - told[key] < every then return end
	told[key] = clock
	if machine.occupied() or not (loader and loader.player_pos) then
		machine.toast(text)
		return
	end
	-- nobody in the seat: tell the player who is near it, on foot or in the loader that fills it
	local p, me = machine.body("frame"):position(), loader.player_pos()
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

-- The render script has no reading of the belt's state, so it is left for it in the loader's store.
local function send(dt)
	send_wait = send_wait - dt
	if not store or not my_name or (sent == running and send_wait > 0) then return end
	send_wait = 5
	if sent ~= running then
		sent = running
		store.set("tracked_stacker", my_name, running)
	end
end

-- What keeps it from working here, or nil. Without the code mod there is nothing it could do.
local function missing()
	-- no Mod Loader, or 4.0 and newer with its "extended luau" off, as it is after a fresh install
	if not loader then return "Conveyor: turn on extended luau in mod_configs/mod_loader.ini" end
	-- the code mod is there, but not for this build of the game
	if stacker_refused then return "Conveyor: this game version needs a mod update" end
	if not stacker_rocks then return "Conveyor: put the whole zip in mods folder by dirttown.exe" end
	if not works.open(my_name) then return "Conveyor: not ready yet" end
end

-- Tells every player's game whether the belt is switched on: an arm in the engine house, up or down (see the [[joint]] "works").
-- It stays up by itself when the engine stops with the seat left. Asked for only on the way, so the pump is not kept busy.
local arm = machine.ram("works_ram")
local function signal(up)
	local deg = machine.joint("works") or 0
	if up then
		arm:ask(deg < 45 and machine.running() and 1 or 0)
	elseif deg > 3 and not machine.running() then
		arm:float()
	else
		arm:ask(deg > 3 and -1 or 0)
	end
end

-- The tip folds only with the belt stopped and empty, or what lies on it would hang in the air.
local fold = machine.ram("head_ram")
local function hold_tip()
	if machine.lever("fold") <= 0.05 or not straight() then return end
	local lies = 0
	if stacker_rocks and my_name then
		lies = stacker_rocks.riding(stacker_rocks.open(my_name)) + stacker_rocks.riding(stacker_rocks.open(my_name .. "~"))
	end
	if running then
		fold:ask(0)
		tell("fold", "Switch the belt off (K) before folding", 3)
	elseif lies > 0 then
		fold:ask(0)
		tell("fold", "Run the belt empty before folding", 3)
	end
end

function step(dt)
	clock = clock + dt
	local online, owner = whose()
	if online == nil then return end
	local seated = machine.occupied()
	if stacker_rocks then my_name = name_of(my_name) end
	local lack = owner and missing() or nil
	if not owner then
		-- this game has only the arm to go by, and the arm is all it changes
		local up = (machine.joint("works") or 0) > 20
		if want == up then want = nil end
		running = want
		if want == nil then running = up end
	elseif store and my_name then
		-- the host's game has the machine back: it goes on as the other player left it
		ask_wait = ask_wait - dt
		if ask_wait <= 0 then
			ask_wait = 0.1
			local left = store.get("tracked_stacker", my_name .. "/left")
			if left ~= nil and clock > 0.5 then
				running = left == true and not lack
				store.set("tracked_stacker", my_name .. "/left", nil)
			end
		end
	end
	if seated and not was_in then
		if lack then
			tell("lack", lack, 5)
		elseif running then
			tell("still", "Belt is running, K stops it", 5)
		elseif not straight() then
			tell("folded", "Right arrow unfolds the boom, then K starts the belt", 30)
		else
			tell("hello", "K belt, Down/Up raise/lower boom, Left arrow folds the tip", 60)
		end
	end
	if machine.pressed("belt") and seated and was_in then
		if lack then
			machine.toast(lack)
		elseif running then
			running = false
			machine.toast("Belt off")
		elseif not machine.running() then
			machine.toast("Start the engine first")
		elseif not straight() then
			machine.toast("Unfold the boom first (Right arrow)")
		else
			running = true
			machine.toast("Belt on, it runs on when you leave")
		end
		if not owner then want = running end
	end
	was_in = seated
	hold_tip()
	if not owner then
		if want ~= nil then signal(want) else signal(running) end
		return
	end
	send(dt)
	if clock > 1 then signal(running and not lack) end -- till then it may be up yet for the line above
	if lack then return end
	works.run(dt, running)

	log_wait = log_wait - dt
	if running and tune.debug_log > 0 and log_wait <= 0 and logged ~= works.taken then
		log_wait, logged = 2, works.taken
		loader.log(string.format("tracked stacker: taken %.2f laid %.2f waiting %.3f", works.taken, works.laid, works.inside))
	end
end

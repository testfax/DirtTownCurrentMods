-- Small strip miner, cab script v29. v29: Part:turn takes two angles, each about an axis the model sets
-- (a child part <part>_axis, <part>_axis2); v27/v28 gave three, and the levers only spun on the spot. The game runs cab(dt, fresh) only where the player's eye is in this cab.
-- It rocks the two joysticks and the two travel pedals (each with its lever) with the controls, so the driver's hands (the item
-- file's [[driver]] row has them hold the sticks) move as the machine is worked.
--   left stick, sideways: swing            right stick, fore and aft: boom (back = raise)
--   right stick, sideways: wheel on        pedals and their levers: the tracks
-- Every game call is tried once under pcall; one that fails is noted in the log and not tried again.

local STICK_DEG = 13          -- a joystick's full throw
local LEVER_DEG = 6           -- a travel pedal's, and so its lever's (v35: they are one part)
local FOLLOW = 9.0            -- how fast a lever follows its control (shares of full throw a second)

local LEVERS = {"boom_ctl", "swing_ctl", "bucket_ctl", "track_left", "track_right"}

local at = {}                 -- control name -> where its lever stands now, -1 to 1
local want = {}
for _, n in LEVERS do at[n] = 0.0; want[n] = 0.0 end
local part = {}               -- part name -> Part, or false once it has failed
local posed = {}              -- part name -> the turn it was last given, as text, so a still lever costs no call
local read_ok = nil           -- nil: not tried yet
local said = {}
local turn_i = 0

local function say(what, detail)
	if not said[what] then
		said[what] = true
		print("strip miner cab: " .. what .. (if detail ~= nil then ": " .. tostring(detail) else ""))
	end
end

-- the controls as the driver's hands hold them. The first time all five are read (and so tested); after
-- that one a frame in turn, which is plenty for a lever that follows smoothly.
local read_i = 0
local function read(all)
	local ok, hands = pcall(machine.hands)
	if not ok or hands == nil then say("machine.hands failed", hands); return false end
	read_i = read_i % #LEVERS + 1
	for i, n in LEVERS do
		if not all and i ~= read_i then continue end
		local ok2, v = pcall(hands.lever, hands, n)
		if not ok2 then say("Hands:lever " .. n .. " failed", v); return false end
		if type(v) == "boolean" then v = if v then 1 else 0 end
		if type(v) ~= "number" then say("Hands:lever " .. n .. " gave a " .. type(v), v); return false end
		want[n] = math.clamp(v, -1, 1)
	end
	return true
end

-- a: degrees forward (a positive a tips the top toward the front); b: degrees to the right (sticks only)
local function turn(name, a, b)
	local key = string.format("%.1f %.1f", a, b)
	if posed[name] == key then return end
	local p = part[name]
	if p == nil then
		local ok, got = pcall(machine.part, name)
		if not ok or got == nil then say("part " .. name .. " failed", got); part[name] = false; return end
		p = got
		part[name] = p
	end
	if p == false then return end
	local ok, err = pcall(p.turn, p, a, b)
	if not ok then say("Part:turn " .. name .. " failed", err); part[name] = false; return end
	posed[name] = key
end

function cab(dt, fresh)
	if read_ok == nil then
		read_ok = read(true)
		print("strip miner cab v35: started, controls " .. (if read_ok then "read" else "NOT read (levers stay still)"))
	elseif read_ok then
		read_ok = read(false)
	end
	if not read_ok then return end
	if dt <= 0 then return end
	local step = FOLLOW * dt
	for _, n in LEVERS do
		at[n] += math.clamp(want[n] - at[n], -step, step)
	end
	-- one part a frame is enough for the eye and keeps the game calls few
	turn_i = turn_i % 4 + 1
	if turn_i == 1 then
		-- swing: the lever is flipped in the step script, so a positive lever turns the house right: tip right
		turn("cab_stick_l", 0, STICK_DEG * at.swing_ctl)
	elseif turn_i == 2 then
		-- boom: a positive lever raises, and the stick comes back for that; the wheel's hold tips it inward
		turn("cab_stick_r", -STICK_DEG * at.boom_ctl, -0.6 * STICK_DEG * at.bucket_ctl)
	elseif turn_i == 3 then
		turn("cab_pedal_l", LEVER_DEG * at.track_left, 0)
	else
		turn("cab_pedal_r", LEVER_DEG * at.track_right, 0)
	end
end

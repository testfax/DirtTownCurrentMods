-- Rope shovel: swing over three slew rings (about 1.4 turns each way), hoist, crowd, dipper door.
-- Left stick: swing. Right stick: hoist and crowd. The dump button releases the dipper door latch.
-- The boom is fixed, as on the real machine. The hoist ropes lift the dipper in an arc round the shipper shaft; the crowd runs the handle in and out.

local REACH0 = 3.3          -- shipper shaft to the dipper's top with the handle fully in, metres
local BOOM = 138            -- the boom's angle on the hoist joint's scale (0 = handle straight down)
local STOP = 168            -- hand over to the next slew ring here, degrees

local rings = {}
for i, n in ipairs({ "slew", "slew2", "slew3" }) do
	rings[i] = { joint = n, ram = machine.ram(n .. "_ram") }
end
local hoist, crowd, door = machine.ram("hoist_ram"), machine.ram("crowd_ram"), machine.ram("door_ram")
local active, v_swing, v_hoist, v_crowd = 1, 0, 0, 0

local function ramp(v, want, dt, slow)
	local t = if want == 0 or want * v < 0 or math.abs(want) < math.abs(v) then tune.release_s else tune.ramp_s
	local s = dt / (t * (slow or 1))
	return v + math.clamp(want - v, -s, s)
end

-- a lever with a small dead zone, so a worn controller stick does not creep the machine
local DEAD = 0.1
local function lever(name)
	local v = machine.lever(name)
	return math.sign(v) * math.max(0, math.abs(v) - DEAD) / (1 - DEAD)
end

-- Grade hold: the hand works the hoist, which sweeps the dipper forward, and the crowd keeps its lowest edge on the
-- held grade. The edge is the lip near straight down and the heel once the dipper has swung out.
local SHAFT_TO = { { 6.29, 2.21 }, { 5.06, -1.30 } }     -- lip and heel from the shipper shaft, down and ahead, arm fully in
local OUT_MAX = 4.5
local hold = machine.grade("hold")
local HOIST_DEG, CROWD_MS = 14, 1.2

-- hoist and crowd asks that keep to grade, or nil when the arm has no reach left for it
local function follow(hand, angle, out)
	local s, c = math.sin(math.rad(angle)), math.cos(math.rad(angle))
	local low, ahead = math.huge, 0
	for _, p in SHAFT_TO do
		local y = -(p[1] + out) * c + p[2] * s
		if y < low then low, ahead = y, (p[1] + out) * s + p[2] * c end
	end
	if c < 0.5 or (out > OUT_MAX - 0.05 and hand > 0.05) then return nil end
	local rise = math.clamp(tune.hold_gain * hold:error(), -tune.hold_speed, tune.hold_speed)
	local lift = hand * math.rad(HOIST_DEG) * ahead / c / CROWD_MS          -- share of the crowd the sweep uses up
	local share = math.min(1, 0.7 / math.max(0.01, math.abs(lift)))
	return hand * share, math.clamp(lift * share - rise / c / CROWD_MS, -1, 1)
end

-- highest hoist angle that keeps the dipper and its ropes clear of the boom at this reach
local function ceiling(e)
	return math.min(116, BOOM - math.deg(math.atan(2.2 / (e + 1.0))) - math.deg(math.atan(0.9 / e)))
end

-- Use actual measured hinge feedback, exactly as the existing dipper door does.
-- The native ram drives the physical body; no set-axis or reference-hinge drawing.
local access_ram = machine.ram("access_ram")
local access_target, access_elapsed, access_reported = nil, 0, false
local function update_access(dt)
    local target = if machine.occupied() then 95 else 0
    if target ~= access_target then
        access_target, access_elapsed, access_reported = target, 0, false
        print("access ladder: hinge target " .. tostring(target) .. " degrees")
    end
    local actual = machine.joint("access_hinge")
    local error = target - actual
    if target == 0 and actual > 0.25 then
        -- The engine stops when the seat empties. Release the return valve so
        -- gravity lowers the flight; dedicated body damping limits its speed.
        access_ram:float()
    else
        access_ram:ask(if math.abs(error) < 0.25 then 0 else math.clamp(error / 8, -1, 1))
    end
    access_elapsed += dt
    if not access_reported and (math.abs(error) < 0.5 or access_elapsed >= 5) then
        print("access ladder: measured hinge " .. tostring(math.round(actual)) .. " degrees; target " .. tostring(target))
        access_reported = true
    end
end

-- The door is a physical hinged body. A button press releases the latch;
-- the float valve removes powered door torque, allowing gravity/load/inertia.
local dipper_latched = nil
local dipper_trip_was_down = false
local dipper_has_opened = false
local dipper_previous_gate = nil
-- The dump counts as pressed once its input moves a quarter of the way from where it rested when the seat was taken,
-- either way. Any binding works: a button, an axis pushed either way, a throttle that rests at full, and a game that
-- reports a full press as 0.5 (it does with some flight sticks plugged in).
local trip_rest = nil
local function trip_pressed()
    local v = machine.lever("trip")
    if trip_rest == nil then trip_rest = v end
    return math.abs(v - trip_rest) > 0.25
end

-- The catch takes the door within CATCH degrees of shut and draws it home; it never reaches for a door further open.
-- The door's weight hangs a little behind its hinge, so it swings shut by itself once the dipper is low (about 12 degrees).
local CATCH, OPENED, HOME = 6, 10, 0.4
local dipper_free_s = 0
local function update_dipper_latch(dt, gate)
    local trip_down = trip_pressed()
    local speed = if dipper_previous_gate ~= nil then (gate - dipper_previous_gate) / dt else 0
    if dipper_latched == nil then
        dipper_latched = gate <= CATCH
        dipper_has_opened = not dipper_latched
    end
    if trip_down and not dipper_trip_was_down then
        dipper_latched = false
        dipper_has_opened = gate >= OPENED
        dipper_free_s = 0
        print("dipper latch: released")
    end
    if not dipper_latched then
        -- a door that barely moved after a tap may catch again a second after the button is let go
        dipper_free_s = if trip_down then 0 else dipper_free_s + dt
        if gate >= OPENED or dipper_free_s >= 1 then dipper_has_opened = true end
        -- never catch while opening; a small tolerance handles solver jitter
        if not trip_down and dipper_has_opened and gate <= CATCH and speed <= 0.5 then
            dipper_latched = true
            print("dipper latch: caught closed")
        end
    end
    if dipper_latched then
        door:ask(if gate > HOME then -math.clamp(gate / 20, 0.04, 0.3) else 0) -- draw the last few degrees shut, then lock
    else
        door:float() -- remains free after the button is released
    end
    dipper_trip_was_down, dipper_previous_gate = trip_down, gate
end

-- The game stops a script for good when one step takes 20 ms of real time, and a stutter just after a save loads counts.
-- A parked shovel therefore does next to nothing: once the seat is empty and everything is held still, steps return at once.
local parked = false

function step(dt)
	if dt <= 0 then return end
	if not machine.occupied() then trip_rest = nil end -- the next driver's dump input rests where theirs does
	if machine.occupied() then parked = false elseif parked then return end
	update_access(dt)
	local angle, out, gate = machine.joint("hoist"), machine.joint("crowd"), machine.joint("door")
	local e = REACH0 + out

	-- hoist: rope speed is steady, so the arc slows down as the handle runs out
	v_hoist = ramp(v_hoist, lever("hoist"), dt)
	local top = ceiling(e)
	local h = v_hoist * math.clamp(5.5 / (e + 1.3), 0.6, 1)
	h = math.clamp(h, math.clamp(-angle / 4, -1, 0), math.clamp((top - angle) / 4, -0.6, 1))

	-- crowd: held off when running in would push the dipper into the boom
	v_crowd = ramp(v_crowd, lever("crowd"), dt)
	local c = v_crowd
	if c < 0 then c *= math.clamp((ceiling(math.max(REACH0, e - 0.3)) - angle) / 3 + 1, 0, 1) end

	if hold:engaged() then
		local hs, cs = nil, nil
		if math.abs(lever("crowd")) <= tune.hold_release then hs, cs = follow(h, angle, out) end
		if hs then
			h, c = hs, cs
			v_crowd = 0
		else
			hold:let_go()                                     -- the crowd lever, or the end of the arm's reach: back to the hand
		end
	end
	hoist:ask(h)
	crowd:ask(c)

	update_dipper_latch(dt, gate)

	-- swing: heavy, so it spins up and down slower; one ring turns at a time
	v_swing = ramp(v_swing, lever("swing"), dt, 2)
	local dir = math.sign(v_swing)
	local room = if dir == 0 then 1 else STOP - machine.joint(rings[active].joint) * dir
	if dir ~= 0 and room <= 0 then
		for i, r in ipairs(rings) do
			local left = STOP - machine.joint(r.joint) * dir
			if left > math.max(room, 1) then active, room = i, left end
		end
	end
	for i, r in ipairs(rings) do
		r.ram:ask(if i == active and (dir == 0 or room > 0) then v_swing else 0)
	end

	parked = access_target == 0 and access_reported and machine.joint("access_hinge") <= 0.25 and dipper_latched
		and v_hoist == 0 and v_crowd == 0 and v_swing == 0 and not hold:engaged()
end

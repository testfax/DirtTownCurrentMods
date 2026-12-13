-- Small strip miner v35 (Bagger-style). v35: rocking pedals under the feet (model and cab script). v34: the pedals moved under the feet (model only). v33: slimmer joystick handles (model only). v32: the hands face the right way (model only). v31: the marks that aim the hands (model only). v30: the driver sits lower (model only). v29: cab only (driver follows the boom, levers tip the right way). v28: the driver row fixed (clip, feet), nothing changed here. v27: a seated driver and moving cab levers (see strip_miner_cab.luau);
-- nothing changed in this script. v26: the base machine (tracks, house, cab, sounds) is this mod's own. The swing
-- code is rewritten too (same behaviour: two hinges in a row, the ring takes over at 170 degrees).
-- v25: the shop picture only.
-- v24: the stabilizers sit 0.20 m higher and are longer (they caught on debris).
-- v23: model only (a loose strip under the discharge end removed).
-- v22: keys. The wheel is switched with the left mouse button; J puts the stabilizers down or up by hand
-- (they still come down by themselves when the wheel starts, and always lift when you drive).
-- v21: the outriggers fold. Each leg lies along its track; it swings out to its corner and tilts down as it
-- comes, landing as a slanted strut with a flat pad. Two hinges a leg, so the wheel's chain is 12 joints now.
-- v20: four outriggers. They come down by themselves a second after the wheel is switched on (if the tracks
-- stand still), go up when you drive or switch the wheel off, and press down again every 8 s to take up slack.
-- v19: model only (the mast feet stand on sole beams, wholly on the house roof).
-- v18: conveyors 1.5 times as fast (0.60 m/s); they have solid roofs now (model).
-- v17: model only (the conveyors are closed in by hoods; no drawn buckets).
-- v16: A and D swapped; a jammed wheel no longer runs through its joints and unwinds.
-- v15: softer boom start/stop; the house is heavier, to balance (model).
-- v14: pushes read every 4th step (was 8th); slide and sill changed in the model.
-- v13: far fewer game calls a step. The game stops a script whose steps
-- take more than 150 ms in a second, it steps about 120 times a second, and each game call is slow: v12 made
-- 20 to 24 a step and was stopped mid dig. Now: a ram that holds still is not asked (an unasked ram holds),
-- levers and joints are read in turn (one a step) and guessed in between. About 8 a step, 12 at most.
-- v12: render script hides a bucket set while it is lifted.
-- v11: model and catch only (ropes by the rig, buckets shown, slide wing).
-- v10: model detail pass only (lattice boom, machinery cabin, wheel, mast).
-- v8: level boom conveyor again; the ramp starts at its end (one piece that
-- bends at the boom hinge); the house is cut: a real trench for the ramp. (v7, one straight slope, was wrong.)
-- v6: boom back low (as v2); the rear conveyor tunnels through the house.
-- v5: door gap in the cab railing, stair down to the ground.
-- v4: faster conveyors (0.40 m/s), transfer closed in, cab steel, cables.
-- v3: second conveyor along the house to past the counterweight
-- (a truck parks under its end); sweepers invisible, belts drawn. v2: heavier wheel links (stopped the shake). Built from the bucket wheel test v20 script.
-- A click of the bucket control (the left mouse button since v22) starts or stops the wheel, always in the
-- digging direction. Its 16 joints each stop at +-175 (the game allows no more), so when one runs
-- out the script moves on to the next: about 2.3 minutes of digging. Past the last, the wheel
-- unwinds at 3x speed for about 46 s, then digs again. (The game has no joint that turns freely:
-- hinge, slider, gimbal and articulation are all it knows, and a hinge stops at 175 degrees.)
-- Boom: K / I. Swing: A / D. The arm control does nothing (there is no arm).

local SWING_START = 2.0     -- shares of full swing speed gained a second when setting off
local SWING_BRAKE = 2.8     -- and lost a second when stopping or turning back
local TURN_END = 170.0      -- the house's own hinge hands over to the ring here (degrees off centre)
local RING_END = 175.0      -- the ring's stop
local RING_SLACK = 2.0      -- a ring this near its centre counts as centred
local RING_EASE = 15.0      -- the ring slows down over its last degrees
local swing = 0.0

local WHEEL = {}
for i = 1, 12 do WHEEL[i] = "w" .. i end
local WHEEL_ROOM = 172.0 -- switch to the next joint just before this one's 175 stop
local WHEEL_RAMP = 2.0
local WHEEL_DIR = -1          -- digging direction: buckets rise up the front and tip inward at the top, onto the slide.
                              -- If the wheel digs backwards, change this to 1.
local WHEEL_RUN = 1 / 3       -- digging speed, a share of the rams' 120 deg/s: 40 deg/s
local WHEEL_UNWIND = 1.0      -- unwinding speed: 120 deg/s
local wheel_cmd = 0.0
local active = 1 -- index into WHEEL of the joint that turns now
local spin_dir = 0
local was_down = false
local last_at = nil
local stuck_s = 0.0
local jammed = false
local function wrap(a) return (a + 180) % 360 - 180 end

-- twin sweepers in the trough along the boom, handing the dirt over without a pause.
-- Each set's paddles stand PITCH apart, set B's halfway between set A's. A set pushes STROKE at
-- SPEED, then lifts, goes back and lowers. B runs half a loop behind A, which drops each B paddle
-- in exactly where an A paddle is: they push side by side for a moment, then A lifts. The dirt
-- always has a paddle behind it, at one speed.
-- A ram's ask lasts one step (tested in v9), so every ram is asked every step. The pushes are
-- read each step and steered to their place on the loop; the lifts are not read, they ask a
-- little past their travel and end on the slider's stops.
local PITCH = 0.90                   -- m between a set's paddles (v4: was 0.60)
local STROKE = 0.72                  -- m pushed each loop (slider -0.02 .. 0.70; its stop is 0.74)
local SPEED = 0.60                   -- m/s, the dirt's speed along the trough (v18: was 0.40; the conveyors are roofed now)
local SWEEP_PERIOD = PITCH / SPEED   -- 1.5 s for one loop
local PUSH_SHARE = STROKE / PITCH    -- 0.8 of the loop pushing
local LIFT_SHARE, BACK_SHARE = 0.09, 0.075 -- then lift (slow start), go back (lower is the rest, 0.035)
local PUSH_FROM = -0.02
local PUSH_CATCH = 0.12              -- s to close a gap between a push and its place
local SWEEP_RATE_PUSH = 9.0          -- m/s, the [[ram]] rows' rate (lifts: 10, the game's limit). v18: 1.5 times v17's, as SPEED:
                                     -- to change the speed, change SPEED and this by the same factor, and PUSH_RATE in build_sm.py to match
local SWEEP_HOLD = 0.1               -- a lift's ask to stay on its stop
local sweep_u = 0.0
-- on each start the sets line up first: {seconds, lift ask}; the pushes steer to their places
-- the boom conveyor (a, b) and the house conveyor (c, d): {push, lift, push, lift} of its two sets
local CONVEYORS = {
	{"rake_a", "rake_lift_a", "rake_b", "rake_lift_b"},
	{"rake_c", "rake_lift_c", "rake_d", "rake_lift_d"},
}
local HOME = { {0.15, 1}, {0.45, SWEEP_HOLD}, {0.15, -1} }
local home_t = -1.0                  -- below 0: not lining up

-- where a push should be at a point u of the loop
local function push_at(u)
	u = u % 1
	if u < PUSH_SHARE then return PUSH_FROM + STROKE * u / PUSH_SHARE end
	u -= PUSH_SHARE
	if u < LIFT_SHARE then return PUSH_FROM + STROKE end
	u -= LIFT_SHARE
	if u < BACK_SHARE then return PUSH_FROM + STROKE * (1 - u / BACK_SHARE) end
	return PUSH_FROM
end
-- what a lift asks at a point u of the loop
local function lift_ask(u)
	u = u % 1
	-- v13: pressed onto its bottom stop only at the start of the push; after that it is not asked and holds
	if u < 0.08 then return -SWEEP_HOLD end
	if u < PUSH_SHARE then return 0 end
	u -= PUSH_SHARE
	-- the lift eases out of the dirt: 0.15 of its rate at first, rising to all of it (v19; it flung rocks at full speed)
	-- v18: 0.18 rising to 0.90 of a 10 m/s ram (the game's limit): the same climb, in the same share of a 1.5 times shorter loop
	if u < LIFT_SHARE then return 0.18 + 0.72 * u / LIFT_SHARE end
	u -= LIFT_SHARE
	if u < BACK_SHARE then return SWEEP_HOLD end
	return -1
end

local ARM_RAMP = 1.5       -- v15: the boom starts over 0.7 s and stops over 0.4 s (was 0.33 and 0.2: a 19 t boom stopped
local ARM_STOP = 2.5       -- that fast kicks the whole machine)
local ARMS = { {"boom", "boom_ctl"} }
local arm_cmd = {0.0}

local told = {}
local function note(what, err)
	if not told[what] then
		told[what] = true
		print("strip miner: " .. what .. ": " .. tostring(err))
	end
end

local function toast(text)
	local ok, err = pcall(machine.toast, text)
	if not ok then note("toast", err) end
end

-- A ram is asked only while it should move: unasked, it holds where it is (an ask lasts one step, v9).
-- When it comes to rest it is asked 0 once, then left alone.
local rams = {}
local asked = {}
local DEAD = 0.003                   -- shares of a ram's rate below this count as standing still
local function ask(name, v)
	if math.abs(v) < DEAD then
		if not asked[name] then return end
		v = 0
	end
	local r = rams[name]
	if r == nil then
		local ok, got = pcall(machine.ram, name)
		if not ok then note("ram " .. name, got); return end
		r = got
		rams[name] = r
		local ok2, err = pcall(r.ask, r, v)      -- the first ask of each ram is guarded; after that, none can fail
		if not ok2 then note("ask " .. name, err) end
	else
		r:ask(v)
	end
	asked[name] = v ~= 0
end

local seen = {}
local function joint(name)
	if seen[name] then return machine.joint(name) end
	local ok, a = pcall(machine.joint, name)
	if ok then seen[name] = true; return a end
	note("joint " .. name, a)
	return nil
end

local first = true
local tick = 0

-- the three levers are read in turn, one a step
local LEVERS = {"boom_ctl", "bucket_ctl", "swing_ctl"}
local lever = {0.0, 0.0, 0.0}

-- steer one push to where it should be, moving as the loop moves. Its place is read every fourth step
-- (the four pushes take turns, one read a step) and reckoned from what it was asked in between. (v13 read
-- every eighth step; under load, when a ram moves slower than asked, that let the speed ripple.)
local PUSHES = {"rake_a", "rake_b", "rake_c", "rake_d"}
local push_at_est = {}
local push_cmd = {}
local function steer_push(i, u, du, dt)
	local name = PUSHES[i]
	local at = push_at_est[i]
	if at == nil or tick % 4 == i - 1 then
		at = joint(name)
		if at == nil then return end
	else
		at = math.clamp(at + (push_cmd[i] or 0) * SWEEP_RATE_PUSH * dt, PUSH_FROM - 0.02, PUSH_FROM + STROKE + 0.04)
	end
	push_at_est[i] = at
	local want = push_at(u)
	local v = (push_at(u + du) - want) / math.max(du * SWEEP_PERIOD, 1e-3)
	if du <= 0 then v = 0 end
	local cmd = math.clamp((v + (want - at) / PUSH_CATCH) / SWEEP_RATE_PUSH, -1, 1)
	if math.abs(cmd) < DEAD then cmd = 0 end
	push_cmd[i] = cmd
	ask(name, cmd)
end

-- v21: outriggers. A leg is asked only while it moves; standing, it holds as any unasked ram does.
-- Front pair: 1, 2. Rear pair: 3, 4.
local LEG_SWING = {"leg_fl_swing", "leg_fr_swing", "leg_rl_swing", "leg_rr_swing"}
local LEG_TILT = {"leg_fl_tilt", "leg_fr_tilt", "leg_rl_tilt", "leg_rr_tilt"}
local TRACKS = {"track_left", "track_right"}
local track = {0.0, 0.0}
local LEG_WAIT = 1.0          -- s the tracks must stand still, wheel on, before the legs come out
local OUT_S = 1.7             -- s of swinging out (135 deg at 90 deg/s is 1.5 s)
local TILT_LAG = 0.7          -- s after a leg starts out before it starts down: it lands after it is fully out
local TILT_ASK = 0.6          -- share of the tilt's 36 deg/s on the way down
local TILT_S = 2.2            -- s of pressing down: 45 deg at most (33 on level ground); a leg stops when its pad bears on the ground
local REAR_LAG = 1.2          -- s the rear pair starts after the front pair
local LIFT_S = 1.5            -- s of lifting, at full speed
local FOLD_LAG = 0.4          -- s of lifting before the legs start to fold in
local FOLD_S = 1.7            -- s of folding in
local PRESS_S = 0.3           -- s of a press while down
local LEG_AGAIN = 8.0         -- s between presses: takes up what the ground has given
local legs_down = false
local leg_manual = nil                  -- nil: automatic. true / false: J put them down / lifted them
local leg_key = 0                       -- J's control: 0 not tried yet, 1 works, -1 the game refused it
local leg_was_spin = 0
local leg_mode, leg_t = 0, 0.0          -- 0 at rest, 1 going down, 2 coming up, 3 pressing
local still_s, press_s = 0.0, 0.0

local wheel_at = nil
local wheel_dt = 0.0
local ring_at, house_at = 0.0, 0.0

function step(dt)
	if first then
		first = false
		print("strip miner v35: started")
	end
	if dt <= 0 then return end
	tick += 1

	-- one lever a step
	local li = tick % 3 + 1
	lever[li] = machine.lever(LEVERS[li])

	-- boom
	for i, a in ARMS do
		local want = lever[1]
		local now = arm_cmd[i]
		local slow = math.abs(want) < math.abs(now) or want * now < 0
		local d = (if slow then ARM_STOP else ARM_RAMP) * dt
		now += math.clamp(want - now, -d, d)
		arm_cmd[i] = now
		ask(a[1], now)
	end

	-- wheel: a click of the left mouse button starts it digging, the next click stops it
	local down = math.abs(lever[2]) > 0.5
	if down and not was_down then
		if spin_dir ~= 0 then
			spin_dir = 0
			toast("Wheel stopped")
		else
			spin_dir = WHEEL_DIR
			home_t = 0
			toast("Wheel digging")
		end
	end
	was_down = down
	local unwinding = spin_dir == -WHEEL_DIR
	local want_w = spin_dir * (if unwinding then WHEEL_UNWIND else WHEEL_RUN)
	wheel_cmd += math.clamp(want_w - wheel_cmd, -WHEEL_RAMP * dt, WHEEL_RAMP * dt)

	-- the joint in use: near its stop, or stuck while asked, move to the next; past the last one,
	-- unwind (or, unwound, dig again). Read every fourth step digging (every second unwinding, which is
	-- three times as fast), and only while the wheel is asked to turn.
	local going = math.abs(wheel_cmd) > 0.1
	wheel_dt += dt
	if going and tick % (if math.abs(wheel_cmd) > 0.5 then 2 else 4) == 1 then
		local at = joint(WHEEL[active])
		if at ~= nil then
			local moved = if last_at then wrap(at - last_at) else 0
			if last_at and math.abs(moved) < 2 * wheel_dt then
				stuck_s += wheel_dt
			else
				stuck_s = 0
			end
			last_at = at
			wheel_dt = 0
			local near_end = (wheel_cmd > 0 and at > WHEEL_ROOM) or (wheel_cmd < 0 and at < -WHEEL_ROOM)
			-- v16: a wheel that stops turning in the middle of a joint's travel is jammed in the dirt, not at a
			-- joint's end: it stays on this joint and keeps pushing. (Until v15 it moved on to the next joint,
			-- which was jammed just the same, ran through all 16 in 8 s and then "unwound" for nothing.)
			if stuck_s > 0.5 and not near_end then
				if not jammed then
					jammed = true
					toast("Wheel jammed: raise the boom or swing clear")
				end
			elseif stuck_s == 0 then
				jammed = false
			end
			if near_end then
				stuck_s = 0
				local dir = if wheel_cmd > 0 then 1 else -1
				-- digging walks up the chain, unwinding walks back down (v14 got this wrong for WHEEL_DIR = -1)
				local nxt = active + (if dir == WHEEL_DIR then 1 else -1)
				if nxt < 1 or nxt > #WHEEL then
					if spin_dir == dir then -- once, not again while it slows
						spin_dir = -dir
						toast(if spin_dir == WHEEL_DIR then "Wheel digging" else "Wheel unwinding")
					end
				else
					ask(WHEEL[active], 0)
					active = nxt
					last_at = nil
				end
			end
		end
	elseif not going then
		last_at = nil
		jammed = false
		stuck_s = 0
		wheel_dt = 0
	end
	ask(WHEEL[active], wheel_cmd)

	-- sweepers: line up on each start, then run while the wheel spins (unwinding too).
	-- Stopped, they are not asked: they hold where they are, so nothing slides when you get in.
	if spin_dir ~= 0 and home_t >= 0 then
		local t, lift = home_t, nil
		for _, ph in HOME do
			if t < ph[1] then lift = ph[2]; break end
			t -= ph[1]
		end
		if lift == nil then
			home_t = -1
			sweep_u = 0
			lift = -SWEEP_HOLD
		else
			home_t += dt
		end
		for ci, c in CONVEYORS do
			steer_push(2 * ci - 1, 0.0, 0, dt)
			steer_push(2 * ci, 0.5, 0, dt)
			ask(c[2], lift)
			ask(c[4], lift)
		end
	elseif spin_dir ~= 0 then
		local du = dt / SWEEP_PERIOD
		sweep_u = (sweep_u + du) % 1
		local la, lb = lift_ask(sweep_u), lift_ask(sweep_u + 0.5)
		for ci, c in CONVEYORS do
			steer_push(2 * ci - 1, sweep_u, du, dt)
			steer_push(2 * ci, sweep_u + 0.5, du, dt)
			ask(c[2], la)
			ask(c[4], lb)
		end
	else
		for _, c in CONVEYORS do
			for _, r in c do ask(r, 0) end
		end
		for i = 1, 4 do push_at_est[i] = nil end
	end

	-- outriggers (v20, v21, v22). The two track levers are read in turn, every third step.
	if tick % 3 == 0 then
		local ti = (tick // 3) % 2 + 1
		track[ti] = machine.lever(TRACKS[ti])
	end
	local moving = math.abs(track[1]) > 0.05 or math.abs(track[2]) > 0.05
	if moving or spin_dir == 0 then still_s = 0 else still_s += dt end
	-- J (v22): a press is true for one step only, so it is read every step
	local pressed = false
	if leg_key == 1 then
		local p = machine.pressed("legs_ctl")
		pressed = p == true or p == 1
	elseif leg_key == 0 then
		local ok, p = pcall(machine.pressed, "legs_ctl")
		if ok then
			leg_key = 1
			pressed = p == true or p == 1
		else
			leg_key = -1
			print("strip miner: the J key for the stabilizers does not work: " .. tostring(p))
		end
	end
	if pressed then
		if moving then
			toast("Stabilizers: stop driving first")
		else
			leg_manual = not legs_down
			toast(if leg_manual then "Stabilizers down" else "Stabilizers up")
		end
	end
	if moving then leg_manual = nil end                                             -- driving always lifts them
	if spin_dir ~= 0 and leg_was_spin == 0 and leg_manual == false then leg_manual = nil end   -- the wheel was switched on: automatic again
	leg_was_spin = spin_dir
	local want_down
	if leg_manual ~= nil then want_down = leg_manual else want_down = spin_dir ~= 0 and still_s >= LEG_WAIT end
	if want_down ~= legs_down then
		legs_down = want_down
		leg_mode = if want_down then 1 else 2
		leg_t = 0
		press_s = 0
	elseif legs_down and leg_mode == 0 then
		press_s += dt
		if press_s >= LEG_AGAIN then
			press_s = 0
			leg_mode = 3
			leg_t = 0
		end
	end
	local sw_f, ti_f, sw_r, ti_r = 0, 0, 0, 0
	if leg_mode == 1 then
		local ur = leg_t - REAR_LAG
		if leg_t < OUT_S then sw_f = 1 end
		if leg_t >= TILT_LAG and leg_t < TILT_LAG + TILT_S then ti_f = TILT_ASK end
		if ur >= 0 and ur < OUT_S then sw_r = 1 end
		if ur >= TILT_LAG and ur < TILT_LAG + TILT_S then ti_r = TILT_ASK end
		if ur >= TILT_LAG + TILT_S then leg_mode = 0 end
	elseif leg_mode == 2 then
		if leg_t < LIFT_S then ti_f = -1; ti_r = -1 end
		if leg_t >= FOLD_LAG then sw_f = -1; sw_r = -1 end
		if leg_t >= FOLD_LAG + FOLD_S then leg_mode = 0; sw_f = 0; sw_r = 0 end
	elseif leg_mode == 3 then
		if leg_t < PRESS_S then ti_f = TILT_ASK; ti_r = TILT_ASK else leg_mode = 0 end
	end
	if leg_mode ~= 0 then leg_t += dt end
	ask(LEG_SWING[1], sw_f)
	ask(LEG_SWING[2], sw_f)
	ask(LEG_TILT[1], ti_f)
	ask(LEG_TILT[2], ti_f)
	ask(LEG_SWING[3], sw_r)
	ask(LEG_SWING[4], sw_r)
	ask(LEG_TILT[3], ti_r)
	ask(LEG_TILT[4], ti_r)

	-- v26: the swing, written afresh for this mod. Two hinges in a row carry the house: "slew2" (ring to house)
	-- does the turning until it is TURN_END degrees off centre, then "slew" (chassis to ring) carries on, so the
	-- house comes round almost a full circle each way. Coming back, a ring that is off centre unwinds first.
	-- The lever is flipped here (v16), so A and D swing the way Stell asked. To swap them, drop the minus sign.
	local want = -lever[3]
	if math.abs(want) < 0.05 then want = 0 end
	-- the house follows the lever at a limited rate: a gentle start, a quicker stop
	local rate = SWING_START
	if want == 0 or want * swing < 0 or math.abs(want) < math.abs(swing) then rate = SWING_BRAKE end
	if swing < want then
		swing = math.min(want, swing + rate * dt)
	else
		swing = math.max(want, swing - rate * dt)
	end
	-- standing still: no reads and no asks (each game call costs), the rams hold
	if swing == 0 then
		ask("slew", 0)
		ask("slew2", 0)
		return
	end
	-- the two hinges' angles are read in turn, one a step
	if tick % 2 == 0 then
		ring_at = joint("slew") or ring_at
	else
		house_at = joint("slew2") or house_at
	end
	-- seen along the way we are turning: how far each hinge has gone
	local way = if swing > 0 then 1 else -1
	local ring_gone, house_gone = ring_at * way, house_at * way
	if ring_gone < -RING_SLACK or house_gone >= TURN_END then
		-- the ring's turn; it eases off over its last degrees before the stop
		ask("slew", swing * math.clamp((RING_END - 1 - ring_gone) / RING_EASE, 0, 1))
		ask("slew2", 0)
	else
		ask("slew", 0)
		ask("slew2", swing)
	end

end

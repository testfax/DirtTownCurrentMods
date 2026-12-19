-- Liebherr R 9800: soft start and stop of the work functions, and the slew ring.
-- The game stops every hinge at +-175 degrees. The upper structure therefore sits on N hinges in series; this script
-- turns one of them at a time and moves on to the next one when the current one reaches its stop, so the machine
-- keeps slewing for several full turns in either direction.

local N = 6
local slew = {}
for i = 1, N do
	local name = (i == 1) and "slew" or ("slew" .. i)
	slew[i] = { ram = machine.ram(name .. "_ram"), joint = name, blocked = 0 }
end
local active = 1
local slew_v = 0
local last_angle = nil
local stall_t = 0

local arm = {
	{ ram = machine.ram("boom_ram"), lever = "boom", v = 0 },
	{ ram = machine.ram("stick_ram"), lever = "stick", v = 0 },
	{ ram = machine.ram("bucket_ram"), lever = "bucket", v = 0 },
}

local function ramp(v, want, dt, up_s, down_s)
	local rate = 1 / (up_s or tune.ramp_s)
	if want == 0 or want * v < 0 or math.abs(want) < math.abs(v) then
		rate = 1 / (down_s or tune.release_s)
	end
	local d = want - v
	local move = rate * dt
	if d > move then
		return v + move
	elseif d < -move then
		return v - move
	end
	return want
end

local function sign(x)
	if x > 0 then return 1 elseif x < 0 then return -1 end
	return 0
end

-- another hinge that can still turn in direction dir: best one that stands at its opposite stop
local function next_free(dir)
	local pick = nil
	for i = 1, N do
		if i ~= active and slew[i].blocked ~= dir then
			if slew[i].blocked == -dir then
				return i
			end
			pick = pick or i
		end
	end
	return pick
end

local slew_out = 0

function step(dt)
	for _, r in ipairs(arm) do
		r.v = ramp(r.v, machine.lever(r.lever), dt)
		r.ram:ask(r.v)
	end

	-- the upper structure with the arm stretched out is far heavier to turn than the arm is to move: its own, longer
	-- ramps, so that starting and stopping no longer twist the undercarriage on the ground and swing back
	slew_v = ramp(slew_v, machine.lever("swing"), dt, tune.slew_ramp_s, tune.slew_release_s)
	local dir = sign(slew_v)
	local a = machine.joint(slew[active].joint)
	if dir ~= 0 and slew[active].blocked == dir then
		local j = next_free(dir)
		if j then
			active = j
			a = machine.joint(slew[active].joint)
			last_angle = a
			stall_t = 0
		end
	end
	if last_angle == nil then
		last_angle = a
	end
	if math.abs(slew_v) > 0.7 then
		-- asked to turn: if the hinge does not move although it stands near a stop, it has reached that stop
		if math.abs(a - last_angle) < 0.02 and math.abs(a) > 165 then
			stall_t = stall_t + dt
			if stall_t > 0.15 then
				slew[active].blocked = dir
				stall_t = 0
			end
		else
			stall_t = 0
			if math.abs(a - last_angle) > 0.02 then
				slew[active].blocked = 0
			end
		end
	else
		stall_t = 0
	end
	last_angle = a
	-- round off the corners of the ramp (first-order lag): no jerk at the start and at the end of a turn
	local tau = tune.slew_smooth_s
	if tau > 0.001 then
		slew_out = slew_out + (slew_v - slew_out) * math.min(dt / tau, 1)
		if slew_v == 0 and math.abs(slew_out) < 0.002 then slew_out = 0 end
	else
		slew_out = slew_v
	end
	for i = 1, N do
		if i == active and slew[i].blocked ~= dir then
			slew[i].ram:ask(slew_out)
		else
			slew[i].ram:ask(0)
		end
	end
end

-- Liebherr R 9800 HD: exhaust smoke from both pipes, rain caps, and the powered access stair at the rear left.
-- Every puff is a blob on a long invisible lever. Turning the lever swings the puff up and back out of the pipe;
-- puffs that are not needed wait inside the engine house (that is also where the model has them: turn 0). Idle: a few grey puffs, slowly. The more the engine
-- revs and the harder it works, the more puffs and the faster; under heavy load the black ones join in.

local PARK = -30.0
local puffs = {
	{ name = "smoke_0_0", need = 0.00, top = 42.0, offset = 0.00, speed = 0.85 },
	{ name = "smoke_0_1", need = 0.00, top = 35.0, offset = 0.37, speed = 0.97 },
	{ name = "smoke_0_2", need = 0.18, top = 48.5, offset = 0.74, speed = 1.09 },
	{ name = "smoke_0_3", need = 0.32, top = 38.2, offset = 0.11, speed = 0.91 },
	{ name = "smoke_0_4", need = 0.46, top = 32.3, offset = 0.48, speed = 1.03 },
	{ name = "smoke_0_5", need = 0.55, top = 40.0, offset = 0.85, speed = 0.85 },
	{ name = "smoke_0_6", need = 0.63, top = 45.0, offset = 0.22, speed = 0.97 },
	{ name = "smoke_0_7", need = 0.71, top = 36.0, offset = 0.59, speed = 1.09 },
	{ name = "smoke_0_8", need = 0.79, top = 42.0, offset = 0.96, speed = 0.91 },
	{ name = "smoke_0_9", need = 0.87, top = 33.6, offset = 0.33, speed = 1.03 },
	{ name = "smoke_1_0", need = 0.00, top = 42.0, offset = 0.19, speed = 0.85 },
	{ name = "smoke_1_1", need = 0.00, top = 35.0, offset = 0.56, speed = 0.97 },
	{ name = "smoke_1_2", need = 0.18, top = 48.5, offset = 0.93, speed = 1.09 },
	{ name = "smoke_1_3", need = 0.32, top = 38.2, offset = 0.30, speed = 0.91 },
	{ name = "smoke_1_4", need = 0.46, top = 32.3, offset = 0.67, speed = 1.03 },
	{ name = "smoke_1_5", need = 0.55, top = 40.0, offset = 0.04, speed = 0.85 },
	{ name = "smoke_1_6", need = 0.63, top = 45.0, offset = 0.41, speed = 0.97 },
	{ name = "smoke_1_7", need = 0.71, top = 36.0, offset = 0.78, speed = 1.09 },
	{ name = "smoke_1_8", need = 0.79, top = 42.0, offset = 0.15, speed = 0.91 },
	{ name = "smoke_1_9", need = 0.87, top = 33.6, offset = 0.52, speed = 1.03 },
}
local caps = {}
for i = 0, 1 do
	local ok, part = pcall(machine.part, "exh_cap_" .. i)
	if ok then
		table.insert(caps, part)
	end
end
for _, p in puffs do
	local ok, part = pcall(machine.part, p.name)
	p.part = ok and part or nil
	p.on = false
	p.last = 1
end
-- Access stair: lowered to the ground while the engine is off, swung up until it stands nearly upright beside the counterweight as soon as the engine is started.
-- The model has the stair lowered (turn 0). Its hydraulic cylinder is two parts: the barrel hangs on the frame under
-- the landing, the rod on the stair; each is turned so that both keep pointing at each other.
-- Numbers are metres in the upper structure, as (up, forward): stair hinge, barrel pin, rod pin with the stair lowered.
local ST_HY, ST_HZ = 0.5000, -6.4600
local ST_BY, ST_BZ = -1.1000, -6.4600
local ST_LY, ST_LZ = 0.0899, -6.6438
local ST_UP = 128.0         -- degrees from lowered to stowed (nearly upright)
local ST_TIME = 10.0        -- seconds for the whole way
pcall(function()
	if tune and tune.stair_s then ST_TIME = tune.stair_s end
end)
local function st_part(name)
	local ok, p = pcall(machine.part, name)
	return ok and p or nil
end
local st_stair, st_cyl, st_rod = st_part("stair"), st_part("stair_cyl"), st_part("stair_rod")
local function st_angle(y, z)
	return math.deg(math.atan2(z, y))
end
local function st_wrap(a)
	return (a + 180) % 360 - 180
end
local ST_A_BARREL = st_angle(ST_LY - ST_BY, ST_LZ - ST_BZ)
local ST_A_ROD = st_angle(ST_BY - ST_LY, ST_BZ - ST_LZ)
local st_pos = nil          -- 0 = on the ground, 1 = swung up

local function stair_update(dt, running)
	if not st_stair then
		return
	end
	local want = running and 1 or 0
	if st_pos == nil then
		st_pos = want       -- a machine that is loaded with its engine running has the stair up already
	end
	local move = dt / math.max(ST_TIME, 0.5)
	if want > st_pos then
		st_pos = math.min(want, st_pos + move)
	else
		st_pos = math.max(want, st_pos - move)
	end
	local e = st_pos * st_pos * (3 - 2 * st_pos)          -- soft start and stop
	local th = ST_UP * e
	local c, s = math.cos(math.rad(th)), math.sin(math.rad(th))
	local ry, rz = ST_LY - ST_HY, ST_LZ - ST_HZ
	local ly, lz = ST_HY + ry * c - rz * s, ST_HZ + ry * s + rz * c    -- where the rod pin is now
	st_stair:turn(th)
	if st_cyl then
		st_cyl:turn(st_wrap(st_angle(ly - ST_BY, lz - ST_BZ) - ST_A_BARREL))
	end
	if st_rod then
		st_rod:turn(st_wrap(st_angle(ST_BY - ly, ST_BZ - lz) - ST_A_ROD - th))
	end
end

local clock = 0
local power = 0

function render(dt)
	local running, rpm, load = false, 0, 0
	pcall(function() running = machine.running() end)
	pcall(function() rpm = machine.rpm() end)
	pcall(function() load = machine.load() end)
	pcall(stair_update, dt, running)
	local want = 0
	if running then
		want = math.clamp(0.10 + 0.35 * math.clamp((rpm - 750) / 1350, 0, 1) + 0.65 * math.clamp(load, 0, 1), 0, 1)
	end
	power = power + (want - power) * math.min(1, dt * 2.5)
	clock = clock + dt * (0.22 + 0.75 * power)
	-- rain caps: shut when the engine is off, fluttering at idle, blown wide open under load
	for i, cap in caps do
		local open = 0
		if running then
			open = 14 + 58 * power + (5 + 4 * (1 - power)) * math.sin(clock * 23 + i * 1.7)
		end
		cap:turn(math.max(open, 0))
	end
	for _, p in puffs do
		if p.part then
			local ph = (clock * p.speed + p.offset) % 1
			if ph < p.last then
				p.on = running and power >= p.need       -- decided at the pipe, so no puff vanishes in mid air
			end
			p.last = ph
			if p.on then
				p.part:turn(ph * p.top - PARK)
			else
				p.part:turn(0)
			end
		end
	end
end

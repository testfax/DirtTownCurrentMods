-- CZ 580 Paver, on every game that has the machine: the asphalt behind the screed, its steam, the augers and the wheel.
-- The flow gate, a part of the machine that every game sees move, tells whether it paves and how thick: see SHUT and EXACT.
-- In a session only the host's game lays (cz.lay does nothing on the others), so every player gets the same road.

local cz = cz_580_paver
local RESERVE = 30
local HITCH_Y, HITCH_Z = -0.15, 0.5
local PIVOT_Y, PIVOT_Z = -0.75, -3.05
local EDGE_Y, EDGE_Z = -0.9, -3.7
local HALF = 1.48
local STEP = 0.1 -- metres between two strips
-- the same in cz_580_paver_step.luau: shut, no paving; open by SHUT and the thickness, a layer that thick; open to EXACT, up to
-- the screed's edge, which the grade hold or the terrain follow guides
local SHUT, EXACT = 0.05, 0.45
local LOW = 0.2

local augerL, augerR = machine.part("auger_l"), machine.part("auger_r")
local wheel, lever = machine.part("cab_wheel"), machine.part("cab_lever")
local engine, knock = machine.voice("engine_voice"), machine.voice("knock")

local lastA: vector?, lastB: vector? = nil, nil
local turned, steer, push, paving = 0, 0, 0, 0
local lift, falling = 0, 0

local function edge()
	local body = machine.body("hull")
	local at, up, on = body:position(), body:up(), body:forward()
	local side = vector.cross(up, on)
	local a, r = math.rad(machine.joint("lift")), math.rad(machine.joint("tilt"))
	local function place(x: number)
		local dy = EDGE_Y - PIVOT_Y
		local X, Y = x * math.cos(r) - dy * math.sin(r), PIVOT_Y + x * math.sin(r) + dy * math.cos(r)
		local u, w = Y - HITCH_Y, EDGE_Z - HITCH_Z
		return at + side * X + up * (HITCH_Y + u * math.cos(a) - w * math.sin(a)) + on * (HITCH_Z + u * math.sin(a) + w * math.cos(a))
	end
	local hopper = at + up * 0.05 + on * 2.1
	return place(-HALF - math.abs(machine.joint("ext_r"))), place(HALF + math.abs(machine.joint("ext_l"))), on, hopper
end

-- the ground the layer goes on, as in cz_580_paver_step.luau: the middle's height, and half the rise from a to b
local function ground(a, b, on, thick: number)
	local n, sx, sy, sxx, sxy = 0, 0, 0, 0, 0
	for row = -2, 2 do
		for i = 0, 6 do
			local x = i / 6 * 2 - 1
			local p = a + (b - a) * ((x + 1) / 2) + on * (row * 0.4)
			local y, paved = cz.height(p.x, p.z)
			if y then
				if paved == 1 then y -= thick end
				n += 1
				sx += x
				sy += y
				sxx += x * x
				sxy += x * y
			end
		end
	end
	if n < 12 then return nil end
	local k = n * sxx - sx * sx
	local slope = if k > 1e-6 then (n * sxy - sx * sy) / k else 0
	return (sy - slope * sx) / n, slope
end

-- how far the flow gate stands open, once it stands still: on its way it would tell of thicknesses nobody asked for
local near, still, gateAt = 0, 0, 0
local function told(open: number, dt: number): number
	if math.abs(open - near) > 0.003 then
		near, still = open, 0
	else
		still += dt
		if still > 0.15 then gateAt = open end
	end
	if open < SHUT * 0.5 then gateAt = 0 end
	return gateAt
end

function render(dt)
	local l, r = machine.track_speed()
	l, r = l or 0, r or 0
	local speed = (l + r) / 2
	local on_ = false

	if cz ~= nil and cz.ready() then
		local a, b, on, hopper = edge()
		cz.watch(hopper.x, hopper.y, hopper.z, RESERVE)
		local load = cz.read(hopper.x, hopper.y, hopper.z)
		local open = told(machine.joint("gate"), dt)
		local exact = open > EXACT - 0.05
		local thick = if exact then tune.thickness else math.clamp(math.round((open - SHUT) * 50) / 50, 0.04, 0.3)
		local middle, half
		if open > SHUT and load and load > 0.02 then middle, half = ground(a, b, on, thick) end
		local over = if middle then (a.y + b.y) / 2 - middle else 9
		if middle and over > -0.15 and over < (if exact then 0.3 else thick) + LOW then
			on_ = true
			if not exact then -- the layer has its thickness, wherever the driver holds the screed
				a = vector.create(a.x, middle - half + thick, a.z)
				b = vector.create(b.x, middle + half + thick, b.z)
			end
			if lastA == nil or lastB == nil then
				lastA, lastB = a, b
			else
				local d = (a + b - lastA - lastB) / 2
				local ahead = d.x * on.x + d.z * on.z
				if ahead >= STEP then
					if ahead < 1.5 then
						cz.lay(lastA.x, lastA.y, lastA.z, lastB.x, lastB.y, lastB.z, a.x, a.y, a.z, b.x, b.y, b.z, thick)
						cz.steam(a.x, a.y, a.z, b.x, b.y, b.z)
					end
					lastA, lastB = a, b
				elseif ahead < -0.3 then
					lastA, lastB = a, b -- it backs up: the next strip starts from there
				end
			end
		else
			lastA, lastB = nil, nil
		end
	end

	-- the augers turn while it paves, faster with the speed
	local want = if on_ and speed > 0.02 then 0.35 + math.min(speed, 2) * 0.35 else 0
	paving += (want - paving) * math.min(1, dt * 3)
	if paving > 0.005 then
		turned = (turned + paving * 360 * dt) % 360
		augerL:turn(turned)
		augerR:turn(-turned)
	end

	-- the driver's hands: the wheel goes with the turn, the lever with the speed
	steer += (math.clamp((r - l) * 0.6, -1, 1) - steer) * math.min(1, dt * 6)
	push += (math.clamp(speed / 3, -1, 1) - push) * math.min(1, dt * 6)
	wheel:turn(steer * 70) -- as far as the driver's hand on the knob reaches
	lever:turn(push * 18)

	-- the engine works harder while it paves; the screed is heard when it comes down
	if machine.running() then engine:load(math.clamp(math.abs(speed) * 0.12 + paving * 0.7, 0, 1)) end
	local angle = machine.joint("lift")
	local fall = if dt > 0 then (lift - angle) / dt else 0
	if falling > 4 and fall < 1 and angle < 3 then knock:hit(math.clamp(falling / 9, 0.2, 0.8)) end
	lift, falling = angle, fall
end

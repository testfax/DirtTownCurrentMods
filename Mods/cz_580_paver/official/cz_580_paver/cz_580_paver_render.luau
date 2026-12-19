-- CZ 580 Paver, on every game that has the machine: the layer behind the screed, the steam over asphalt, the augers with the
-- material round them, the wheel and the dashboard's needles.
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
local SHUT, EXACT, GRADED = 0.05, 0.45, 0.5 -- GRADED: EXACT, the game's grade hold guiding the screed
local LOW = 0.2

local augerL, augerR = machine.part("auger_l"), machine.part("auger_r")
local wheel, lever = machine.part("cab_wheel"), machine.part("cab_lever")
local needles = { machine.part("cab_needle_speed"), machine.part("cab_needle_load"), machine.part("cab_needle_thick") }
local shown = { 0, 0, 0 } -- of the dial, from 0 to 1
local engine, spreading = machine.voice("engine_voice"), machine.voice("spreading")
-- the material round the augers: two heaps across the machine and one before each extension, every one on an arm of ARM metres that
-- lowers it, and the rolls in them that turn. A script cannot hide a part: once a heap is GONE metres low, half a turn takes it into
-- the hood (or the extension) where it cannot be seen. There are five of all this, by the looks that cz.read tells: asphalt, gravel,
-- roadmix, dirt, sand
local ARM, GONE, FULL = 3, 0.75, 12 -- FULL: from so many m3 in the hopper and in reserve the heaps are whole
local LEVEL = -53.3 -- degrees that lay a heap level in the hood, as in the model
local function heapOf(kind: string)
	local stows, arms, heaps, rolls = {}, {}, {}, {}
	for i, name in { "heap_l", "heap_r", "wing_l", "wing_r" } do
		stows[i], arms[i], heaps[i] = machine.part(kind .. name .. "_stow"), machine.part(kind .. name .. "_arm"), machine.part(kind .. name)
	end
	for _, side in { "l", "r" } do
		for i = 1, 6 do table.insert(rolls, machine.part(kind .. "roll_" .. side .. i)) end
	end
	return { stows = stows, arms = arms, heaps = heaps, rolls = rolls, low = GONE, placed = false }
end
local mixes = { heapOf(""), heapOf("gravel_"), heapOf("roadmix_"), heapOf("dirt_"), heapOf("sand_") }
local PACE = { 0.5, 0.36, 0.56, 0.42, 0.46, 0.6, 0.4, 0.58, 0.38, 0.52, 0.62, 0.44 } -- each roll's share of the augers' speed
local churned, pavedAt = 0, 0
local PIECE = 2.4 -- the sound of the laying: the next piece cuts the one before off; a piece left alone fades away from 2.5 s to 3 s

local lastA: vector?, lastB: vector? = nil, nil
local turned, steer, push, paving = 0, 0, 0, 0
local piece = 0 -- seconds until the next piece of the sound


-- The game's grade hold keeps the lowest corner of the screed's box (cz_580_paver.toml, body "screed": bottom at y -0.89, from
-- z -2.76 to -3.20) at the grade, not the back edge the layer is laid from. Metres to add to the edge's height so that the
-- layer's top is where the game holds the screed: under 0 while the screed is raised, as much as -0.2 at the top of its travel.
local function toGame(a: number): number
	local u = -0.89 - HITCH_Y
	local low = math.min(u * math.cos(a) - (-2.76 - HITCH_Z) * math.sin(a), u * math.cos(a) - (-3.20 - HITCH_Z) * math.sin(a))
	return low - ((EDGE_Y - HITCH_Y) * math.cos(a) - (EDGE_Z - HITCH_Z) * math.sin(a))
end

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
	return place(-HALF - math.abs(machine.joint("ext_r"))), place(HALF + math.abs(machine.joint("ext_l"))), on, hopper, up * toGame(a)
end

-- the ground the layer goes on, as in cz_580_paver_step.luau: the middle's height, and half the rise from a to b
local function ground(a, b, on, thick: number, kind: number)
	local n, sx, sy, sxx, sxy = 0, 0, 0, 0, 0
	for row = -2, 2 do
		for i = 0, 6 do
			local x = i / 6 * 2 - 1
			local p = a + (b - a) * ((x + 1) / 2) + on * (row * 0.4)
			local y, paved = cz.height(p.x, p.z, kind)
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
	local stock = 0 -- m3, in the hopper and in reserve
	local look, layer = 0, 0 -- the load's looks; metres of the layer laid

	if cz ~= nil and cz.ready() then
		local a, b, on, hopper, shift = edge()
		cz.watch(hopper.x, hopper.y, hopper.z, RESERVE)
		local load, _, kind, looks = cz.read(hopper.x, hopper.y, hopper.z)
		kind, look = kind or -1, looks or 0
		stock = (load or 0) + (cz.stock and cz.stock(hopper.x, hopper.y, hopper.z) or 0)
		local open = told(machine.joint("gate"), dt)
		local exact = open > EXACT - 0.05
		if open > GRADED - 0.025 then a, b = a + shift, b + shift end -- the game's grade hold: the layer's top at the grade
		local thick = if exact then tune.thickness else math.clamp(math.round((open - SHUT) * 50) / 50, 0.04, 0.3)
		local middle, half
		if open > SHUT and load and load > 0.02 then middle, half = ground(a, b, on, thick, kind) end
		local over = if middle then (a.y + b.y) / 2 - middle else 9
		if middle and over > -0.15 and over < (if exact then 0.3 else thick) + LOW then
			on_ = true
			layer = thick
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
						cz.lay(lastA.x, lastA.y, lastA.z, lastB.x, lastB.y, lastB.z, a.x, a.y, a.z, b.x, b.y, b.z, thick, kind, if exact then 1 else 0)
						if look == 0 then cz.steam(a.x, a.y, a.z, b.x, b.y, b.z) end -- only asphalt is hot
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

	-- the material round the augers: it comes up as the laying starts, stays while the machine waits, sinks as the load runs out,
	-- and is gone once the machine drives off or lifts its screed
	if on_ then pavedAt = machine.joint("lift") end
	local waits = not on_ and math.abs(speed) < 0.05 and math.abs(machine.joint("lift") - pavedAt) < 1.5 and stock > 0.02
	if paving > 0.005 then churned += paving * 360 * dt end
	local upright = machine.body("hull"):up().y > 0.9 -- on its side, the ground hides nothing
	for i, m in mixes do
		local sunk = GONE
		if not upright then
			m.low = GONE
			m.placed = false
		elseif i == look + 1 then
			if on_ then
				sunk = 0.3 * (1 - math.min(1, stock / FULL))
			elseif waits and m.low < 0.5 then
				sunk = m.low
			end
		end
		if m.low ~= sunk or not m.placed then
			m.placed = true
			m.low = if m.low < sunk then math.min(sunk, m.low + dt * 0.5) else math.max(sunk, m.low - dt * 0.6)
			local stowed = m.low >= GONE
			local lean = if stowed then 0 else math.deg(math.asin(m.low / ARM))
			for k, arm in m.arms do
				m.stows[k]:turn(if stowed then 180 else 0)
				arm:turn(-lean)
				m.heaps[k]:turn(if stowed and k <= 2 then LEVEL else lean)
			end
		end
		if paving > 0.005 and m.low < GONE then
			for k, p in m.rolls do p:turn(-(churned * PACE[k]) % 360) end
		end
	end
	piece = math.max(0, piece - dt)
	if want > 0 and piece <= 0 then
		piece = PIECE
		spreading:hit(math.clamp(0.5 + paving * 0.5, 0, 1))
	end

	-- the driver's hands: the wheel goes with the turn, the lever with the speed
	steer += (math.clamp((r - l) * 0.6, -1, 1) - steer) * math.min(1, dt * 6)
	push += (math.clamp(speed / 3, -1, 1) - push) * math.min(1, dt * 6)
	wheel:turn(steer * 70) -- as far as the driver's hand on the knob reaches
	lever:turn(push * 18)

	-- the dials, from 120 degrees on the left to 120 on the right: the speed up to 5 m/s, the load up to 40 m3, the layer up to 32 cm
	for i, v in { math.abs(speed) / 5, stock / 40, layer / 0.32 } do
		shown[i] += (math.clamp(v, 0, 1) - shown[i]) * math.min(1, dt * 5)
		needles[i]:turn(120 - 240 * shown[i])
	end

	-- the engine works harder while it paves
	if machine.running() then engine:load(math.clamp(math.abs(speed) * 0.12 + paving * 0.7, 0, 1)) end
end

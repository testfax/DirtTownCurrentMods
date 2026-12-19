-- CZ 580 Paver, on the game that simulates the machine: the screed, the hopper's load and the driver's keys.
-- The layer itself, of asphalt or of any other material tipped in, is laid by cz_580_paver_render.luau. What a script cannot do is in cz_580_asphalt.dll (library cz_580_paver).

local cz = cz_580_paver
local HOPPER = 10 -- m3 kept in the hopper
local RESERVE = 30 -- m3 the paver holds besides: 40 in all

-- places on the machine, in metres: x to the left, y up, z ahead, from the hull's middle, the screed down
local HITCH_Y, HITCH_Z = -0.15, 0.5
local PIVOT_Y, PIVOT_Z = -0.75, -3.05
local EDGE_Y, EDGE_Z = -0.9, -3.7
local HALF = 1.48 -- the screed's half width, extensions in
local ARM = HITCH_Z - EDGE_Z
local LIFT_RATE, TILT_RATE, GATE_RATE = 9, 12, 0.6 -- degrees and metres a second, as in cz_580_paver.toml

-- The flow gate tells the render scripts what to lay, the same in cz_580_paver_render.luau: shut, no paving; open by SHUT and
-- the thickness, a layer that thick; open to EXACT, up to the screed's edge, which the grade hold or the terrain follow guides.
local SHUT, EXACT, GRADED = 0.05, 0.45, 0.5 -- GRADED: EXACT, the game's grade hold guiding the screed
local LOW = 0.2 -- metres the screed may stand over the layer's top: higher, it does not pave

local lift, tilt = machine.ram("lift_ram"), machine.ram("tilt_ram")
local left, right = machine.ram("left_ram"), machine.ram("right_ram")
local gate = machine.ram("gate_ram")
local grade: any = nil

local seated = false
local work, follow = false, false
local thick = tune.thickness
local reserve: number? = nil
local full = HOPPER -- m3: what the hopper takes, HOPPER at most
local filling = false -- the reserve is topping the hopper up
local kind = -1 -- the load's material: a number of the game's, -1 for none yet
local owed = 0 -- m3 laid and not yet taken out of the hopper
local was: vector? = nil
local said, quiet = "", 0
local emptying = 0
local holding, free, held, sum = false, false, 0, 0
local crossSign, crossFrom, crossFor = 1, -1, 0 -- the screed's tilt on the grade's cross fall: which way, and how it went lately

local function french() return cz ~= nil and cz.french() == 1 end
local function say(en: string, fr: string)
	machine.toast(if french() then fr else en)
end
local function once(en: string, fr: string)
	if said ~= en or quiet <= 0 then
		said, quiet = en, 20
		say(en, fr)
	end
end

-- the hull's place and axes, and a point of the hull or of the screed in the world
local function pose()
	local b = machine.body("hull")
	local up, on = b:up(), b:forward()
	return b:position(), vector.cross(up, on), up, on
end
-- The game's grade hold keeps the lowest corner of the screed's box (cz_580_paver.toml, body "screed": bottom at y -0.89, from
-- z -2.76 to -3.20) at the grade, not the back edge the layer is laid from. Metres to add to the edge's height so that the
-- layer's top is where the game holds the screed: under 0 while the screed is raised, as much as -0.2 at the top of its travel.
local function toGame(a: number): number
	local u = -0.89 - HITCH_Y
	local low = math.min(u * math.cos(a) - (-2.76 - HITCH_Z) * math.sin(a), u * math.cos(a) - (-3.20 - HITCH_Z) * math.sin(a))
	return low - ((EDGE_Y - HITCH_Y) * math.cos(a) - (EDGE_Z - HITCH_Z) * math.sin(a))
end
local function onScreed(at, side, up, on, x: number, y: number, z: number)
	local a, r = math.rad(machine.joint("lift")), math.rad(machine.joint("tilt"))
	local dy = y - PIVOT_Y
	x, y = x * math.cos(r) - dy * math.sin(r), PIVOT_Y + x * math.sin(r) + dy * math.cos(r)
	local u, w = y - HITCH_Y, z - HITCH_Z
	y, z = HITCH_Y + u * math.cos(a) - w * math.sin(a), HITCH_Z + u * math.sin(a) + w * math.cos(a)
	return at + side * x + up * y + on * z
end

-- The ground the layer goes on: a plane through heights read round the screed's edge, as many behind it as ahead. Where
-- the paver's layer lies already, the ground is its top less the layer: the new one follows on from it. Gives the middle's height,
-- half the rise from a to b, and the share of the ground just ahead that has no layer yet.
local function ground(a, b, on)
	local n, sx, sy, sxx, sxy, bare = 0, 0, 0, 0, 0, 0
	for row = -2, 2 do
		for i = 0, 6 do
			local x = i / 6 * 2 - 1
			local p = a + (b - a) * ((x + 1) / 2) + on * (row * 0.4)
			local y, paved = cz.height(p.x, p.z, kind)
			if y then
				if paved == 1 then y -= thick elseif row == 2 then bare += 1 / 7 end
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
	return (sy - slope * sx) / n, slope, bare
end

-- buys more of what is loaded, asphalt for an empty hopper:
-- fills up to HOPPER and RESERVE in all, as far as the money goes: it comes into the reserve, which then fills the hopper
local function buy(p)
	local good, other = cz.read(p.x, p.y, p.z)
	if good == nil or reserve == nil then return end
	if other > 0.01 then cz.clear(p.x, p.y, p.z) end
	local r: number = reserve
	local want = full + RESERVE - good - r
	if want < 0.05 then
		say("The hopper is full", "La trémie est pleine")
		return
	end
	local money, price, name = cz.money(), cz.price(kind), cz.name(kind)
	if money == nil then return end
	want = math.min(want, math.max(0, money) / price)
	if want < 0.05 then
		say("Not enough money", "Pas assez d'argent")
		return
	end
	reserve = r + want
	filling = true
	local cost = math.ceil(want * price)
	cz.add_money(-cost)
	say(string.format("%.1f m3 %s: -$%d", want, name, cost), string.format("%.1f m3 %s : -%d $", want, name, cost))
end

-- The game's grade hold: while it is on, the screed's edge goes to the grade. The lever gives the screed back to the driver.
local function graded(dt: number, hand: number, lean: number): (number?, number?)
	if grade == nil then
		local ok, g = pcall(machine.grade, "grade")
		grade = if ok then g else false
	end
	if not grade or not grade:engaged() then
		holding = false
		return nil, nil
	end
	if not holding then
		holding, free, held, sum = true, false, 0, 0
		crossFrom, crossFor = -1, 0
		follow = false
	end
	held += dt
	if math.abs(hand) < 0.1 or held > 0.6 then free = true end -- a lever still pushed when the hold comes on
	if free and (math.abs(hand) > 0.25 or (grade:locked() and math.abs(lean) > 0.25)) then -- the hand takes the screed back, or the tilt the hold has locked
		grade:let_go()
		holding = false
		return nil, nil
	end
	local e = grade:error() -- over 0: the edge must go up
	if math.abs(e) < 0.1 then sum = math.clamp(sum + e * dt, -0.08, 0.08) else sum = 0 end -- what is left over, a centimetre or two, is caught up
	local up = math.clamp((e * 8 + sum * 6) / (ARM * math.rad(LIFT_RATE)), -1, 1)
	-- The screed also takes the grade's cross fall, unless the hand is on the slope lever (Tilt lock on: that lets the hold go, above).
	-- Which way the game counts the cross error is not written down: the tilt is turned the other way when it makes it worse.
	if math.abs(lean) > 0.25 then return up, nil end
	local okc, ce = pcall(function() return grade:cross_error() end)
	if not okc or type(ce) ~= "number" or ce ~= ce then return up, nil end
	if crossFrom < 0 then crossFrom, crossFor = math.abs(ce), 0 end
	crossFor += dt
	if crossFor > 0.6 then
		if math.abs(ce) > crossFrom + 0.01 and math.abs(ce) > 0.02 then crossSign = -crossSign end
		crossFrom, crossFor = math.abs(ce), 0
	end
	return up, math.clamp(crossSign * ce * 8 / (HALF * math.rad(TILT_RATE)), -1, 1)
end

function step(dt)
	quiet -= dt
	local driven = machine.occupied()
	local ok = cz ~= nil and cz.ready()
	local at, side, up, on = pose()
	local hopper = at + up * 0.05 + on * 2.1

	if driven ~= seated then -- paving is always off when somebody gets in, and goes off when they leave
		seated = driven
		work = false
	end

	-- the screed's width, by hand at any time
	left:ask(machine.lever("wide_l"))
	right:ask(machine.lever("wide_r"))
	local wl, wr = HALF + math.abs(machine.joint("ext_l")), HALF + math.abs(machine.joint("ext_r"))

	if driven then
		local more, less = machine.pressed("thicker"), machine.pressed("thinner")
		if more or less then
			thick = math.clamp(thick + (if more then 0.02 else -0.02), 0.04, 0.3)
			say(string.format("Layer: %d cm", math.round(thick * 100)), string.format("Couche : %d cm", math.round(thick * 100)))
		end
		if machine.pressed("pave") then
			if not ok then
				say("CZ 580 Paver: the CZ 580 Asphalt mod is needed to pave", "CZ 580 Paver : il faut le mod CZ 580 Asphalt pour poser")
			else
				work = not work
				if work then say("Paving on", "Pose en marche") else say("Paving off", "Pose arrêtée") end
			end
		end
		if machine.pressed("follow") and ok then
			follow = not follow
			if follow and holding and grade then
				grade:let_go()
				holding = false
			end
			if follow then say("The screed follows the ground", "La table suit le terrain") else say("The screed is yours", "La table est à toi") end
		end
	end

	-- the load: what is over the hopper's share goes into the reserve, which is laid first; the hopper stays full until it is empty
	local good, other = 0, 0
	if ok then
		if reserve == nil then reserve = cz.reserve(hopper.x, hopper.y, hopper.z) end
		if reserve ~= nil then
			local r: number = reserve
			local gone, most = cz.conveyor(hopper.x, hopper.y, hopper.z, full, math.max(0, RESERVE - r), r)
			if gone then
				r += gone
				if most and most > 0.5 then full = math.min(HOPPER, most * 0.97) end
			end
			good, other, kind = cz.read(hopper.x, hopper.y, hopper.z)
			good, other, kind = good or 0, other or 0, kind or -1
			if owed > 0.01 then -- the road takes it out of the reserve, and out of the hopper once that is empty
				local spare = math.min(owed, r)
				r -= spare
				local out = math.min(owed - spare, good)
				if out > 0 then cz.take(hopper.x, hopper.y, hopper.z, out) end
				good -= out
				owed = 0
			end
			-- the reserve fills the hopper little by little, 5 m3 a second, and again each time the heap gets low
			if good < full * 0.95 then filling = true end
			if filling and r > 0 then
				local want = math.min(r, 5 * dt, math.max(0, full - good))
				local put = if want > 0 then cz.fill(hopper.x, hopper.y, hopper.z, want) or 0 else 0
				r = math.max(0, r - put)
				good += put
				if put < want * 0.5 or good >= full - 0.02 then filling = false end
			end
			reserve = r
		end
		if driven and machine.pressed("refill") then buy(hopper) end
		-- held for a second: everything goes
		if driven and math.abs(machine.lever("empty")) > 0.5 then
			emptying += dt
			if emptying >= 1 and emptying - dt < 1 then
				cz.clear(hopper.x, hopper.y, hopper.z) -- the rest first: without the load, it would be the load
				if good > 0 then cz.take(hopper.x, hopper.y, hopper.z, good) end
				reserve, owed, good, other = 0, 0, 0, 0
				say("The hopper is empty", "La trémie est vidée")
			end
		else
			emptying = 0
		end
	end
	local all = good + (reserve or 0)

	-- the screed: by hand, at the game's grade, or over the ground at the layer's thickness
	local hand, lean = machine.lever("screed"), machine.lever("slope")
	local askLift, askTilt = hand, lean
	local a = onScreed(at, side, up, on, -wr, EDGE_Y, EDGE_Z)
	local b = onScreed(at, side, up, on, wl, EDGE_Y, EDGE_Z)
	local middle, half, bare
	if ok and (work or driven) then middle, half, bare = ground(a, b, on) end
	local toGrade, toTilt = graded(dt, hand, lean)
	if toTilt then askTilt = toTilt end
	if toGrade then
		askLift = toGrade
	elseif follow and middle then
		local off = middle + thick - (a.y + b.y) / 2
		if math.abs(hand) < 0.05 then askLift = math.clamp(off * 6 / (ARM * math.rad(LIFT_RATE)), -1, 1) end
		if math.abs(lean) < 0.05 then
			local want = math.atan(2 * half / (wl + wr)) - math.asin(math.clamp((b.y - a.y) / (wl + wr), -1, 1))
			askTilt = math.clamp(math.deg(want) * 5 / TILT_RATE, -1, 1)
		end
	end
	if toGrade then lift:ask(askLift, 1) else lift:ask(askLift) end -- the hold drives the valves at their full rate, as the game's dozer does
	if toTilt then tilt:ask(askTilt, 1) else tilt:ask(askTilt) end

	local guided = toGrade ~= nil or (follow and math.abs(hand) < 0.05)
	local open = if not work then 0 elseif toGrade then GRADED elseif guided then EXACT else SHUT + thick
	gate:ask(math.clamp((open - machine.joint("gate")) * 8 / GATE_RATE, -1, 1))

	-- what the road takes out of the load: the same rule as in cz_580_paver_render.luau
	local now = (a + b) / 2
	if toGrade then now += up * toGame(math.rad(machine.joint("lift"))) end -- where the game holds the screed: see toGame
	local low = false
	if middle then
		local over = now.y - middle
		low = over > -0.15 and over < (if guided then 0.3 else thick) + LOW
		if work and low and good > 0.02 and was ~= nil then
			local d = now - was
			local ahead = d.x * on.x + d.z * on.z
			if ahead > 0 and ahead < 1 then
				owed += ahead * (wl + wr) * (if guided then math.clamp(over, 0, 0.35) else thick) * bare
			end
		end
	end
	was = now

	if driven and ok then
		local metres = all / math.max(0.02, (wl + wr) * thick)
		local limit = 9
		if work and low then -- it slows down and stops where the load ends
			if all < 0.05 then
				limit = 0
				once("Nothing left to lay: have some tipped in, buy some, or stop paving", "Plus rien à poser : fais-en benner, achètes-en, ou arrête la pose")
			elseif metres < 3 then
				limit = 0.3 + metres * 0.7
			end
		end
		cz.speed(if work then 1 else 0, limit)
		cz.show(good, other, metres, reserve or 0, wl + wr, thick, kind)
	end
end

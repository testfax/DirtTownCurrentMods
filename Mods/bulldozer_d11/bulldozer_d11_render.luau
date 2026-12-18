--!strict
-- The crawler dozer's render script, the item's [scripts] render: what is heard of it from anywhere. render(dt) runs once
-- a tick on every game that has the dozer, its driver's and every watching game's, after the physics, in a Luau state of
-- its own that reads none of the step script's variables. It reads only what every game has, so every game hears the
-- same dozer. The cab's levers, pedals and needle are not here: they are seen only from the cab, and the cab script
-- moves them on the one game whose eye is there.
--
-- The mixer plays the dozer's voices, its engine, pump, tracks, klonks and horn, from the item's voice rows. What is this
-- dozer's own is told it here: how hard the engine is heard to work, the drive's load and what the blade cuts; and when
-- the blade klonks on its pins, a ram stopping or turning back, or the chassis landing while it stands. Every figure is
-- read from [tune] each tick, so the tuning shelf's sliders take at once.

local engine = machine.voice("engine_voice")
local klonk = machine.voice("klonk")
local hull = machine.body("hull")

-- The rams the klonk listens to, lift, pitch, angle and tilt, as Dozer::postStep reads them.
local RAMS = {machine.ram("lift_ram"), machine.ram("pitch_ram"), machine.ram("angle_ram"), machine.ram("tilt_ram")}
-- The hull's weight, which the cut is heard against on the tracks' grip.
local WEIGHT = hull:mass() * 9.81
-- Under way faster than this, m/s, a landing is the tracks' and not a klonk (the mixer's 0.5).
local STANDING = 0.5
-- A full lever's rate under this, degrees a second, is read as this (0.05 rad/s).
local RATE_FLOOR = 2.8647889757

-- Each ram's stroke last tick and its last four rates, newest first: a stop is the rate lost over three ticks.
local seen = {false, false, false, false}
local was = {0, 0, 0, 0}
local rates = {{0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}, {0, 0, 0, 0}}

local function share(x: number, from: number, hard: number): number
	return math.clamp((x - from) / math.max(0.01, hard - from), 0, 1)
end

function render(dt: number)
	-- Each ram's rate a tick off its stroke, and the hardest stop among them over its full lever's rate: a stop rings
	-- the blade on its pins, a start does not. A watching game whose stream held this tick starts the rates again, so
	-- the next sample's jump is not heard as a stop.
	local held = machine.stream_held()
	local stop = 0
	for i, ram in RAMS do
		local r = rates[i]
		if held then
			r[1], r[2], r[3], r[4] = 0, 0, 0, 0
			seen[i] = false
			was[i] = 0
		else
			local at = ram:stroke()
			r[4], r[3], r[2] = r[3], r[2], r[1]
			r[1] = if seen[i] then (at - was[i]) / dt else 0
			was[i], seen[i] = at, true
			local slowed = math.abs(r[1]) < math.abs(r[4]) or r[1] * r[4] < 0
			if slowed then
				stop = math.max(stop, math.abs(r[1] - r[4]) / math.max(RATE_FLOOR, ram:rate()))
			end
		end
	end
	if stop >= tune.klonk_from then
		klonk:hit(share(stop, tune.klonk_from, tune.klonk_hard))
	end
	-- The chassis coming down on its tracks while it stands: its own klonk, which the mixer follows with the blade's
	-- rattle on the bounce.
	for _, e in machine.impacts() do
		if e.kind == "landing" and e.speed >= tune.land_from and math.abs(machine.forward_speed()) <= STANDING then
			klonk:land(share(e.speed, tune.land_from, tune.land_hard))
		end
	end
	-- The engine labours with the drive and with what the blade cuts, over the hull's weight on the tracks' grip: a
	-- heavy cut is heard even standing.
	engine:load(math.clamp(machine.drive_load() + machine.cut_force() / math.max(1, WEIGHT * tune.cut_grip), 0, 1))
end

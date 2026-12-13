--!strict
-- The crawler dozer's cab script, the item's [scripts] cab: what is seen from the driver's seat and nowhere else.
-- cab(dt, fresh) runs once a tick, after render(dt), only on a game whose eye is in this dozer's cab: its driver's in
-- the cab view, a take played back from a cab key. Nowhere else is the inside drawn, so nothing else moves it. It runs in
-- a Luau state of its own that reads none of the step script's or the render script's variables; `fresh` is true on its first
-- tick after the eye was elsewhere, when what it tracked from tick to tick is stale.
--
-- The tiller shows the travel levers, the blade stick the lift and the tilt, the pedals the decelerator and the brake,
-- the needle the revs. Where this game drives the dozer, machine.hands() gives the hands. Where it does not (a take
-- played back, a seat whose ownership the host has not granted yet), there are no hands, and the levers are read off
-- the dozer's own motion: the tiller off the belts' speeds, the blade stick off the lift's and the tilt's rates, with
-- the decelerator up and the brake where this game's hands last left it. Either way each lever lies on the stick this
-- player's own bindings put its control on, and every lever eases to where it is asked. Every figure of the dozer's is
-- read from [tune] each tick, so the tuning shelf's sliders take at once.

local tiller = machine.part("cab_tiller")
local stick = machine.part("cab_blade_stick")
local decel = machine.part("cab_pedal_decel")
local brake = machine.part("cab_pedal_brake")
local needle = machine.part("cab_needle_rev")

-- The rams the blade stick follows where there are no hands: lift ahead and back, tilt aside.
local RAMS = {machine.ram("lift_ram"), machine.ram("tilt_ram")}
-- The four levers in the order the sticks take them: the tiller's travel and steer, the blade stick's lift and tilt.
local CONTROLS = {"throttle", "steer", "blade_lift", "blade_tilt"}
local TOP = math.max(0.1, machine.top_speed())
-- A ram's full rate under this, degrees a second, is read as this (0.05 rad/s), as the game's copy divides.
local RATE_FLOOR = 2.8648
-- How far the decelerator goes down for the belts outrunning the levers, a share of the top speed (Dozer::stepCab's 3).
local DECEL_GAIN = 3

-- Kept between ticks, made once here so cab allocates nothing a tick.
local seen = {false, false}
local was = {0, 0}
local rate = {0, 0}
local levers = {0, 0, 0, 0}
local tips = {0, 0, 0, 0}
local shown = {0, 0, 0, 0} -- the sticks' four tips as drawn
local pedals = {0, 0}
local gauge = 0
-- The brake's share as this game's hands last held it, where a copy's pedal stands as the game's dozer's does: its
-- brake state is the owner's alone and stays where this game last stepped it.
local braked = 0

local function ease(from: number, to: number, k: number): number
	return from + (to - from) * k
end

function cab(dt: number, fresh: boolean)
	-- Back in the cab, everything is shown where it stands at once rather than eased from where the eye left it.
	local k = if fresh then 1 else 1 - math.exp(-dt / tune.lever_s)
	local kGauge = if fresh then 1 else 1 - math.exp(-dt / tune.gauge_s)
	-- The lift's and the tilt's rates a tick off their strokes. A stream that held its last sample this tick starts
	-- them again, so the next sample's jump does not flick the stick.
	local held = machine.stream_held()
	for i, ram in RAMS do
		if held then
			rate[i], seen[i] = 0, false
		else
			local at = ram:stroke()
			rate[i] = if seen[i] and not fresh then (at - was[i]) / dt else 0
			was[i], seen[i] = at, true
		end
	end
	local ls, rs = machine.track_speed()
	local decelWant = 0
	local hands = machine.hands()
	if hands then
		local left, right = hands:travel()
		levers[1] = 0.5 * (left + right)
		levers[2] = 0.5 * (left - right)
		levers[3] = hands:lever("blade_lift")
		levers[4] = hands:lever("blade_tilt")
		-- The decelerator goes down while the belts run on faster than the levers ask: a stop or a slow-down.
		local ask = math.max(math.abs(left), math.abs(right)) * hands:lever("range")
		decelWant = math.clamp(DECEL_GAIN * (math.max(math.abs(ls), math.abs(rs)) / TOP - ask), 0, 1)
		braked = hands:brake()
	else
		levers[1] = 0.5 * (ls + rs) / TOP
		levers[2] = 0.5 * (ls - rs) / TOP
		levers[3] = rate[1] / math.max(RATE_FLOOR, RAMS[1]:rate())
		levers[4] = rate[2] / math.max(RATE_FLOOR, RAMS[2]:rate())
	end
	-- Each lever on the stick axis this player's bindings put its control on, the levers on one axis summed.
	for j = 1, 4 do
		tips[j] = 0
	end
	for j, id in CONTROLS do
		local axis, sign = machine.stick(id)
		if axis then
			tips[axis] += sign * levers[j]
		end
	end
	for j = 1, 4 do
		shown[j] = ease(shown[j], math.clamp(tips[j], -1, 1), k)
	end
	pedals[1] = ease(pedals[1], decelWant, k)
	pedals[2] = ease(pedals[2], math.clamp(braked, 0, 1), k)
	gauge = ease(gauge, math.clamp(machine.rpm() / tune.rev_full, 0, 1), kGauge)
	tiller:turn(shown[1] * tune.lever_deg, shown[2] * tune.lever_deg)
	stick:turn(shown[3] * tune.lever_deg, shown[4] * tune.lever_deg)
	decel:turn(pedals[1] * tune.pedal_deg)
	brake:turn(pedals[2] * tune.pedal_deg)
	needle:turn(gauge * tune.gauge_sweep_deg)
end

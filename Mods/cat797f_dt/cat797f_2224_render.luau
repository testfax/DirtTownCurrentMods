--!strict
-- CAT 797F render script. Visual only.
-- 1. The rock ejectors hang from pins between the rear duals and stay plumb as the body tips:
--    each turns about ejector_<side>_axis (across the machine) against the body's tip angle.
-- 2. The front steering knuckles and hubs turn with the front wheels about the strut axis (knuckle_<side>_axis,
--    vertical). The steer control is read through the driver's hands (render may not read machine.lever);
--    failing that, the angle is worked out from how fast the truck turns for its speed (wheelbase 7.195 m).
local ejectors = {machine.part("ejector_l"), machine.part("ejector_r")}
local knuckles = {machine.part("knuckle_l"), machine.part("knuckle_r")}
local chassis = machine.body("chassis")
local STEER_MAX = 30
local STEER_RATE = 40
local WHEELBASE = 7.195
local steer = 0
local useHands = true

local function fromHands(): number?
	if not useHands then return nil end
	local ok, v = pcall(function()
		return machine.hands():lever("steer")
	end)
	if ok and type(v) == "number" then return v * STEER_MAX end
	useHands = false
	print("797F: steering read from the truck's turn rate (" .. tostring(v) .. ")")
	return nil
end

local function fromTurn(): number?
	local ok, a = pcall(function()
		local vel = chassis:velocity()
		local fwd = chassis:forward()
		local up = chassis:up()
		local spin = chassis:spin()
		local speed = vel.x * fwd.x + vel.y * fwd.y + vel.z * fwd.z
		local yaw = spin.x * up.x + spin.y * up.y + spin.z * up.z
		if math.abs(speed) < 0.5 then return nil end
		return math.deg(math.atan(WHEELBASE * yaw / speed))
	end)
	if ok then return a end
	return nil
end

function render(dt: number)
	local tip = machine.joint("tip")
	for _, p in ejectors do
		if p then p:turn(tip, 0) end
	end
	local want = fromHands() or fromTurn()
	if want then
		want = math.clamp(want, -STEER_MAX, STEER_MAX)
		local step = STEER_RATE * dt
		steer += math.clamp(want - steer, -step, step)
	end
	for _, p in knuckles do
		if p then p:turn(steer, 0) end
	end
end
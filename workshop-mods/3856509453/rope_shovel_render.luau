-- Boom sheaves turn with the hoist rope; the dipper's knocks.
local TIP_Y, TIP_Z = 13.604 - 7.81, 13.168 - 6.95       -- rope leaving the sheave, from the shipper shaft
local BAIL_Y, BAIL_Z = 5.25 - 7.81, 8.03 - 6.95         -- rope end on the dipper at rest, from the same place
local sheave = machine.part("sheave")
local voice, rest, was, was_v, cool = nil, nil, {}, {}, 0

function render(dt)
	local a, e, d = math.rad(machine.joint("hoist")), machine.joint("crowd"), machine.joint("door")
	local y, z = BAIL_Y - e, BAIL_Z
	local by, bz = y * math.cos(a) + z * math.sin(a), z * math.cos(a) - y * math.sin(a)
	local L = math.sqrt((TIP_Y - by) ^ 2 + (TIP_Z - bz) ^ 2)
	rest = rest or L
	sheave:turn(math.deg(L - rest) % 360)
	if dt <= 0 or dt > 0.25 then return end
	if voice == nil then
		local ok, v = pcall(machine.voice, "klonk")
		voice = if ok then v else false
	end
	cool -= dt
	local jolt = 0
	for i, q in { e * 12, d * 0.35, machine.joint("hoist") } do
		local v = if was[i] then (q - was[i]) / dt else 0
		if was_v[i] then jolt = math.max(jolt, math.abs(was_v[i]) - math.abs(v)) end
		was[i], was_v[i] = q, v
	end
	if voice and cool <= 0 and jolt > 5 then
		pcall(voice.hit, voice, math.clamp((jolt - 5) / 15, 0, 1))
		cool = 0.35
	end
end

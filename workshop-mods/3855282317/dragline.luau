-- Dragline (format 2) : rotation de la tourelle, cable de traction, cable de levage, godet.
-- Traction (S/W) : le pendule au bout de la fleche ramene le godet vers la machine.
-- Levage (K/I) : longueur du cable. Pendant la traction, si on ne touche pas au levage, le
-- script ajuste le cable pour garder le godet a la meme hauteur : il racle le sol a plat.
-- Godet (J/L) : son assiette est gardee quand le cable bouge ; L le vide (bouche en bas).

TIP = {17.2434, 17.6351}
FAIR = {2.0150, 2.2750}
L0 = 13.388421217947133
HITCH = {-2.5200, -3.6750}
DRAG_MIN = -30
DRAG_MAX = 45
HOIST_MIN = -7.0
HOIST_MAX = 15.0

TRACE = false

local SWING_RAMP = 2.0
local SWING_STOP = 2.8
local SWING_RATE = 20
local LIMIT = 170.0
local swing, swing_was = 0.0, nil

local ARM_RAMP = 2.5   -- levier : 0 -> plein en 0,4 s
local ARM_STOP = 4.0
local cmd = {}

local TILT_RATE = 35   -- deg/s : le godet bascule sous son poids, pas d'un coup
local TILT_MIN, TILT_MAX = -85, 20
local CARRY = 4                  -- assiette du godet en transport
local AMIN = -12                 -- lancer du godet au-dela de la pointe de fleche (deg)
local CLEAR = 3.2                -- degagement godet / fleche (m)
local trim = 0.0
local tilt_off = 0.0
local hold = nil
local keep = nil       -- hauteur gardee pendant la traction (L * cos a)
-- anti-glissade : plafond de la traction (1 = libre, < 0 = le cable est relache)
local SLIP_SPEED = 0.03     -- m/s de glissade vers le godet qui declenche
local pull_cap, slip_told = 1.0, 0
local function slipping()
	local ok, s = pcall(function()
		local v = machine.body("chassis"):velocity()
		local f = machine.body("house"):forward()
		local fl = math.sqrt(f.x * f.x + f.z * f.z)
		if fl < 1e-3 then return 0 end
		return (v.x * f.x + v.z * f.z) / fl          -- vitesse au sol vers la fleche
	end)
	if not ok or type(s) ~= "number" then return 0 end
	return s
end

local rams = {}
local function ram(name)
	local r = rams[name]
	if r == nil then r = machine.ram(name); rams[name] = r end
	return r
end

local told = {}
local function try(what, f, ...)
	local ok, a = pcall(f, ...)
	if not ok and not told[what] then
		told[what] = true
		print(what .. ": " .. tostring(a))
	end
	if ok then return a end
	return nil
end
local function joint(n)
	if type(machine.joint) ~= "function" then return nil end
	local a = try("joint " .. n, machine.joint, n)
	if type(a) == "number" then return a end
	return nil
end
local function ramp(name, want, dt)
	local now = cmd[name] or 0
	local slow = math.abs(want) < math.abs(now) or want * now < 0
	local s = (if slow then ARM_STOP else ARM_RAMP) * dt
	now += math.clamp(want - now, -s, s)
	cmd[name] = now
	return now
end

-- ISO (defaut) : traction au manche gauche, levage au manche droit. SAE : l'inverse.
local function arm_lever(iso, sae)
	return machine.lever(if machine.lever("sae") > 0.5 then sae else iso)
end

local first, t = true, 0
function step(dt)
	if dt <= 0 then return end
	local a, s, b = joint("dl_drag"), joint("dl_hoist"), joint("dl_tilt")
	if first then
		first = false
		print(string.format("dragline api: drag=%s hoist=%s tilt=%s", tostring(a), tostring(s), tostring(b)))
	end

	-- traction : S tire le godet vers la machine (+), W le relache (-)
	local th = joint("dl_boom") or 0          -- angle de la fleche (negatif = relevee)
	local ml = ramp("mast", machine.lever("mast_ctl"), dt)
	try("dl_boom", function() ram("dl_boom"):ask(-ml) end)
	local dl = ramp("drag", arm_lever("drag_ctl", "hoist_ctl"), dt)
	local out = dl
	if a ~= nil then
		a += th                               -- angle du cable par rapport a la verticale
		if math.abs(dl) >= 0.02 then
			hold = nil
		else
			hold = hold or a                  -- quand la fleche bouge, le cable reste comme il etait
			-- en descendant, le cable revient a la verticale au lieu de partir vers l'exterieur
			if hold < 0 and arm_lever("hoist_ctl", "drag_ctl") < -0.05 then hold = math.min(0, hold + 6 * dt) end
			out = math.clamp((hold - a) / 2, -1, 1)
		end
	end
	-- limites reelles : la traction ne fait que tirer ; au lacher le godet revient par son poids ;
	-- il ne peut pas monter dans la fleche (angle maxi plus faible quand le cable est court)
	if a ~= nil and s ~= nil then
		if dl < -0.02 then out = dl * math.clamp(a / 12, 0.25, 1) end
		local amax = math.clamp(50 + th - math.deg(math.asin(math.clamp(CLEAR / (L0 + s), 0, 0.9))), 5, 42)
		out = math.clamp(out, math.clamp((AMIN - a) / 3, -1, 1), math.clamp((amax - a) / 3, -1, 1))
	end
	-- anti-glissade (seulement chenilles au repos : on ne gene pas la conduite)
	local travel = math.abs(machine.lever("travel")) + math.abs(machine.lever("travel_steer"))
	local sl = slipping()
	if travel < 0.05 and sl > SLIP_SPEED then
		pull_cap = math.max(-0.15, pull_cap - 3.0 * dt)
		if machine.time() - slip_told > 2 then
			slip_told = machine.time()
			print(string.format("dragline glisse %.2f m/s : traction limitee a %.2f", sl, pull_cap))
		end
	else
		pull_cap = math.min(1.0, pull_cap + 0.6 * dt)
	end
	out = math.min(out, pull_cap)
	-- le verin va a 16 deg/s pour le lacher ; traction et corrections restent a 9 deg/s
	if not (dl < -0.02 or pull_cap < 0) then out *= 9 / 16 end
	try("dl_drag", function() ram("dl_drag"):ask(out) end)

	-- levage : K remonte (cable plus court = glissiere -), I descend
	local hl = arm_lever("hoist_ctl", "drag_ctl")
	local h
	if math.abs(hl) > 0.05 or a == nil or s == nil then
		h = ramp("hoist", -hl, dt)
		keep = nil
	else
		local L = L0 + s
		local c = math.cos(math.rad(a))
		if keep == nil or math.abs(dl) < 0.02 then keep = L * c end
		if math.abs(dl) >= 0.02 then
			local want = math.clamp(keep / math.max(c, 0.3), L0 + HOIST_MIN, L0 + HOIST_MAX)
			h = math.clamp((want - L) * 4, -1, 1)
			cmd["hoist"] = h
		else
			h = ramp("hoist", 0, dt)
		end
	end
	try("dl_hoist", function() ram("dl_hoist"):ask(h) end)

	-- godet : J leve la bouche (+), L vide (-) ; l'assiette suit le pendule
	local bl = machine.lever("bucket_ctl")
	local okh, height = pcall(function() return machine.body("bucket"):com().y - machine.body("chassis"):position().y end)
	local air = okh and height > 3.0
	trim = math.clamp(trim + bl * TILT_RATE * dt, TILT_MIN, TILT_MAX)
	if dl > 0.15 then trim -= math.clamp(trim, -TILT_RATE * dt, TILT_RATE * dt) end
	local auto = if air and a ~= nil and a > 8 then CARRY else 0
	local goal = math.clamp(auto + trim, TILT_MIN, TILT_MAX)
	tilt_off += math.clamp(goal - tilt_off, -TILT_RATE * dt, TILT_RATE * dt)
	if a ~= nil and b ~= nil then
		local want = -a + tilt_off
		try("dl_tilt", function() ram("dl_tilt"):ask(math.clamp((want - b) / 6, -1, 1)) end)
	else
		try("dl_tilt", function() ram("dl_tilt"):ask(bl) end)
	end

	t += dt
	if TRACE and t > 0.5 then
		t = 0
		print(string.format("dl drag %.1f hoist %.2f tilt %.1f off %.0f lev %.2f %.2f %.2f", a or -999, s or -999, b or -999, tilt_off, dl, h, bl))
	end

	-- rotation : meme logique que la pelle longue (deux couronnes, +-345 deg)
	local want = -machine.lever("swing_ctl")   -- v15 : sens inverse a la demande
	local slowing = math.abs(want) < math.abs(swing) or want * swing < 0
	local maxd = (if slowing then SWING_STOP else SWING_RAMP) * dt
	swing += math.clamp(want - swing, -maxd, maxd)
	local ring_at, house_at = joint("slew"), joint("slew2")
	local has = ring_at ~= nil and house_at ~= nil
	ring_at, house_at = ring_at or 0, house_at or 0
	if has then
		local total = ring_at + house_at
		local speed = if swing_was then (total - swing_was) / dt / SWING_RATE else swing
		swing_was = total
		if math.abs(want) < 0.05 then
			if speed * swing <= 0 then
				swing = 0
			else
				swing = math.sign(swing) * math.min(math.abs(swing), math.abs(speed))
			end
		end
	end
	local use_ring = false
	if has then
		if swing > 0 then
			use_ring = ring_at < -2.0 or house_at >= LIMIT
		elseif swing < 0 then
			use_ring = ring_at > 2.0 or house_at <= -LIMIT
		end
	end
	if use_ring then
		local rem = (if swing > 0 then 175 - ring_at else 175 + ring_at)
		local c = swing * math.clamp((rem - 1) / 15, 0, 1)
		try("slew", function() ram("slew"):ask(c) end)
		try("slew2", function() ram("slew2"):ask(0) end)
	else
		try("slew", function() ram("slew"):ask(0) end)
		try("slew2", function() ram("slew2"):ask(swing) end)
	end
end

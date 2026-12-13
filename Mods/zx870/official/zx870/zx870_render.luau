--!strict
-- Hitachi ZX870 : la biellette du godet et le moteur qui force quand on bouge les bras.

local moteur = machine.voice("moteur")

local S_Z, S_Y = 11.4864, 2.5792 -- pivot de la biellette sur le balancier
local J_Z, J_Y = 11.4268, 3.5118 -- axe biellette / bielle
local K_Z, K_Y = 12.1716, 3.3684 -- axe de la bielle sur le godet
local B_Z, B_Y = 12.0909, 2.5514 -- pivot du godet

local told = {}
local function note(what: string, err: any)
	if not told[what] then
		told[what] = true
		print("ZX870 render " .. what .. " : " .. tostring(err))
	end
end

local function ang(y: number, z: number): number return math.atan2(z, y) end
local function wrap(a: number): number return (a + math.pi) % (2 * math.pi) - math.pi end
local R_SJ = math.sqrt((J_Y - S_Y) ^ 2 + (J_Z - S_Z) ^ 2)
local L_JK = math.sqrt((K_Y - J_Y) ^ 2 + (K_Z - J_Z) ^ 2)
local A0 = ang(J_Y - S_Y, J_Z - S_Z)
local SIDE = if wrap(A0 - ang(K_Y - S_Y, K_Z - S_Z)) >= 0 then 1 else -1

local biellette: any = nil
-- la biellette est un corps (verin cale par le script step) ; la bielle et le verin du godet sont poses par le jeu
-- entre les corps ([[cylinder]] du rig) : rien a tourner ici
local function poseBielle() end

local bras = {
	{ name = "slew_joint", full = 26.0 },
	{ name = "slew2_joint", full = 26.0 },
	{ name = "slew3_joint", full = 26.0 },
	{ name = "slew4_joint", full = 26.0 },
	{ name = "slew5_joint", full = 26.0 },
	{ name = "boom_joint", full = 15.0 },
	{ name = "stick_joint", full = 26.0 },
	{ name = "bucket_joint", full = 57.0 },
}
local charge = 0.0
local angPrec: { [string]: number } = {}

-- ---- chocs du godet : seulement le godet (pas la tourelle ni le bras)
local klonk: any = nil
local gA: number? = nil
local gV, gT, gDir, gPeak, gCool = 0.0, 0.0, 0, 0.0, 0.0
local function chocs(dt: number)
	if klonk == nil then
		local ok, v = pcall(machine.voice, "klonk")
		if ok then klonk = v else note("klonk", v) klonk = false end
	end
	if not klonk then return end
	gCool -= dt
	local a = machine.joint("bucket_joint")
	if gA == nil then gA = a return end
	gT += dt
	if gT < 0.08 then return end
	local v = math.rad((a - (gA :: number)) / gT) * 1.6    -- m/s aux dents (1,6 m du pivot)
	gA, gT = a, 0
	local hit = 0.0
	local dir = if v > 0.2 then 1 elseif v < -0.2 then -1 else 0
	-- inversion franche du godet
	if dir ~= 0 and gDir ~= 0 and dir ~= gDir and gPeak > 0.8 then hit = gPeak end
	-- arret net (butee, ou le godet qui bute dans quelque chose)
	if math.abs(gV) - math.abs(v) > 1.0 then hit = math.max(hit, math.abs(gV)) end
	if dir ~= 0 then
		if dir ~= gDir then gDir, gPeak = dir, 0 end
		gPeak = math.max(gPeak, math.abs(v))
	end
	gV = v
	if hit > 0 and gCool <= 0 then
		gCool = 0.3
		klonk:hit(math.clamp((hit - 0.4) / 1.2, 0.15, 1))
	end
	-- le godet qui tape le sol
	local ok, imps = pcall(machine.impacts)
	if ok and type(imps) == "table" then
		for _, h in imps do
			if type(h) == "table" and (h.body == nil or h.body == "bucket" or h.body == 4 or h.body == 5) then
				local sp = h.speed or 0
				if h.ground and sp > 0.6 and gCool <= 0 then
					gCool = 0.3
					klonk:land(math.clamp((sp - 0.6) / 1.2, 0.1, 1))
				end
			end
		end
	end
end

-- ---- bruit du moteur, joue par HeavyWorks (le jeu 0.2.0 ne joue pas encore le moteur des engins de mods)
-- un numero propre a chaque pelle : la ou elle se trouve a sa premiere image (math.random donne le meme nombre a
-- chaque pelle : deux pelles partageaient un seul moteur, celle a l'arret coupait le son de l'autre)
local MOTEUR_ID: number? = nil
local function lire(f: any): any
	local ok, v = pcall(f)
	if ok then return v end
	return nil
end
local function bruitMoteur(dt: number)
	local hw = (heavyworks :: any)
	if hw == nil or hw.moteur == nil then return end
	-- en marche : le jeu le dit, ou le moteur a des tours (une pelle livree par F10 peut dire "arretee" en tournant)
	local tourne = lire(function() return machine.running() end) == true
	if not tourne then
		local rpm = lire(function() return machine.rpm() end)
		tourne = type(rpm) == "number" and rpm > 300
	end
	-- travail : les bras (charge) et la translation
	local v = lire(function() return math.abs(machine.speed()) end) or 0
	local travail = math.clamp(math.max(charge, math.min(v / 1.5, 1) * 0.8), 0, 1)
	local p = machine.body("house"):position()
	-- assis dans la cabine : pas d'attenuation par la distance (si le jeu ne le dit pas, on fait comme si)
	local assis = lire(function() return machine.occupied() end)
	if assis == nil then assis = true end
	if MOTEUR_ID == nil then
		local q = machine.body("frame"):position()
		MOTEUR_ID = math.floor(q.x * 100) * 100003 + math.floor(q.z * 100) + math.floor(q.y * 7)
	end
	local ok, err = pcall(hw.moteur, MOTEUR_ID, "pelle", tourne == true, travail, p.x, p.y, p.z, assis == true)
	if not ok then note("heavyworks.moteur", err) end
end

function render(dt: number)
	local okC, errC = pcall(chocs, dt)
	if not okC then note("chocs", errC) end
	local ok, err = pcall(poseBielle)
	if not ok then note("pose", err) end

	if machine.stream_held() then
		charge = 0.0
		moteur:load(0.0)
		return
	end

	-- vitesse des bras : mesuree ici, en degres par seconde, a partir des angles (plus sur que joint_speed)
	local vite = 0.0
	local force = 0.0
	for _, j in bras do
		local a = machine.joint(j.name)
		local p = angPrec[j.name]
		angPrec[j.name] = a
		if p ~= nil and dt > 0 then
			local s = math.abs(a - p) / dt / j.full
			if s > vite then vite = s end
		end
		local okL, l = pcall(machine.joint_load, j.name)
		if okL and type(l) == "number" and l > force then force = l end
	end
	-- le godet dans la terre pendant que le bras travaille : le moteur force a fond
	local okT, dedans = pcall(function() return machine.body("bucket"):touching() end)
	if okT and dedans and vite > 0.08 then force = math.max(force, 1.0) end
	local voulu = math.clamp(math.max(math.min(vite, 1.0) * 0.8, force), 0.0, 1.0)
	local k = if voulu > charge then 6.0 else 2.0
	charge += (voulu - charge) * math.min(1.0, k * dt)
	-- le moteur du jeu force avec les bras et avec la translation (comme le bulldozer d'exemple du jeu)
	local okD, dl = pcall(machine.drive_load)
	local route = if okD and type(dl) == "number" then dl else 0
	moteur:load(math.clamp(math.max(charge, route), 0.0, 1.0))
	bruitMoteur(dt)
end

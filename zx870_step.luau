--!strict
-- Hitachi ZX870 : cale la biellette du godet sur l'angle du godet (quadrilatère biellette / bielle),
-- pour que le vérin du godet, accroché à la biellette, suive.
-- Plan du bras : (z avant, y haut), angles positifs vers le haut ; les charnières +X tournent dans l'autre sens.

local S_Z, S_Y = 11.4864, 2.5792 -- pivot de la biellette sur le balancier
local J_Z, J_Y = 11.4268, 3.5118 -- articulation biellette / bielle
local K_Z, K_Y = 12.1716, 3.3684 -- axe de la bielle sur le godet
local B_Z, B_Y = 12.0909, 2.5514 -- pivot du godet
local L_SJ = math.sqrt((J_Z - S_Z) ^ 2 + (J_Y - S_Y) ^ 2)
local L_JK = math.sqrt((K_Z - J_Z) ^ 2 + (K_Y - J_Y) ^ 2)
local REPOS = math.atan2(J_Y - S_Y, J_Z - S_Z)

local told = {}
local function note(what: string, err: any)
	if not told[what] then
		told[what] = true
		print("ZX870 step " .. what .. " : " .. tostring(err))
	end
end

local ram: any = nil

-- levier d'une commande : si le joueur a choisi des touches pour ce levier dans HeavyWorks (F7 > Commandes > Pelles
-- de mods), seulement celles-la ; sinon les touches du jeu (clavier, manette, joystick)
local function levier(nom: string): number
	local hw = (heavyworks :: any)
	if hw ~= nil and hw.levier ~= nil then
		local ok, h, choisi = pcall(hw.levier, nom)
		if ok and choisi == true and type(h) == "number" then return h end
	end
	return machine.lever(nom)
end

-- fleche et godet : pilotes ici (pour les touches HeavyWorks), avec le levier du jeu sinon
local rFleche: any, rGodet: any = nil, nil
local function brasDirect()
	if rFleche == nil then
		local ok, r = pcall(machine.ram, "boom_ram") rFleche = if ok then r else false
		local ok2, r2 = pcall(machine.ram, "bucket_ram") rGodet = if ok2 then r2 else false
	end
	if rFleche then rFleche:ask(levier("lift")) end
	if rGodet then rGodet:ask(levier("tilt")) end
end

-- angle de la biellette (degrés de charnière) pour un angle de godet (degrés de charnière)
local function biellette(godet: number): number?
	local a = -math.rad(godet)
	local c, s = math.cos(a), math.sin(a)
	local dz0, dy0 = K_Z - B_Z, K_Y - B_Y
	local kz, ky = B_Z + dz0 * c - dy0 * s, B_Y + dz0 * s + dy0 * c
	local dz, dy = kz - S_Z, ky - S_Y
	local d = math.sqrt(dz * dz + dy * dy)
	if d < 1e-4 or d > L_SJ + L_JK or d < math.abs(L_SJ - L_JK) then return nil end
	local m = (L_SJ * L_SJ - L_JK * L_JK + d * d) / (2 * d)
	local h = math.sqrt(math.max(0, L_SJ * L_SJ - m * m))
	local mz, my = S_Z + m * dz / d, S_Y + m * dy / d
	local jz, jy = mz - h * dy / d, my + h * dz / d
	if dz * (jy - S_Y) - dy * (jz - S_Z) < 0 then
		jz, jy = mz + h * dy / d, my - h * dz / d
	end
	return -math.deg(math.atan2(jy - S_Y, jz - S_Z) - REPOS)
end

-- ---- rotation de la tourelle : cinq charnieres a la suite (chacune +-175 deg, limite du jeu),
-- une seule travaille a la fois ; arrivee a sa butee, la suivante prend le relais (pres de 2 tours et demi par sens)
local SWING_RAMP = 2.5         -- levier : 0 -> plein en 0,4 s
local SWING_STOP = 3.5         -- relache : plein -> 0 en 0,3 s
local LIMIT = 172.0
-- du haut (la tourelle) vers le bas (le chassis)
local NOMS = { "slew2", "slew5", "slew4", "slew3", "slew" }
local swing = 0.0
local rams: any = nil
local function tourelle(dt: number)
	if rams == nil then
		rams = {}
		for _, n in NOMS do
			local ok, r = pcall(machine.ram, n .. "_ram")
			if not ok then note("couronne " .. n, r) rams = false return end
			table.insert(rams, { ram = r, joint = n .. "_joint" })
		end
	end
	if not rams then return end
	local want = levier("slew")
	local slowing = math.abs(want) < math.abs(swing) or want * swing < 0
	local maxd = (if slowing then SWING_STOP else SWING_RAMP) * dt
	swing += math.clamp(want - swing, -maxd, maxd)
	-- la premiere charniere (en partant du haut) qui a encore de la place dans ce sens travaille
	local actif = 0
	if swing ~= 0 then
		for i, c in rams do
			local a = machine.joint(c.joint)
			if (swing > 0 and a < LIMIT) or (swing < 0 and a > -LIMIT) then actif = i break end
		end
	end
	for i, c in rams do
		if i == actif then
			local a = machine.joint(c.joint)
			local rem = if swing > 0 then 175 - a else 175 + a
			-- la derniere charniere ralentit avant la vraie butee
			local f = if i == #rams then math.clamp((rem - 1) / 15, 0, 1) else 1
			c.ram:ask(swing * f)
		else
			c.ram:ask(0)
		end
	end
end

-- ---- attache rapide : les equipements du jeu sont des engins a part ; HeavyWorks les soude a l'attache (corps "bucket")
local ATTACHE_ID: number = 0     -- propre a chaque pelle, pris a son premier pas (voir step)
local dernierAppui = -1000
-- ---- menu des equipements (touche HeavyWorks "menu equipements", R) : liste des equipements de la carte ; le choisi
-- est pose sous l'attache puis verrouille (HeavyWorks le remet droit dans les crochets)
local MOTS = { "bucket", "claw", "breaker", "hammer", "rotator", "grapple" }
local prochainListe, arrivee, arriveeNom = 0, -1, ""
local function menuEquipements()
	local hw = (heavyworks :: any)
	if hw == nil or hw.equipements == nil then return end
	local t = world.tick()
	local moi = loader.controlled()
	if t >= prochainListe and moi ~= nil and string.find(moi, "zx870", 1, true) then
		prochainListe = t + 20
		local noms = {}
		for _, m in world.machines() do
			local n = m.name
			for _, w in MOTS do
				if string.find(n, w, 1, true) and not string.find(n, "zx870", 1, true) then
					table.insert(noms, n) break
				end
			end
		end
		hw.equipements(hw.soude(ATTACHE_ID), #noms, table.unpack(noms))
	end
	local c = hw.choix()
	if c == "lacher" then
		hw.dessouder(ATTACHE_ID)
		loader.toast("Attache ouverte : equipement lache")
	elseif c ~= nil and c ~= "" then
		if hw.soude(ATTACHE_ID) then hw.dessouder(ATTACHE_ID) end
		local f = machine.body("frame"):position()
		local x, y, z = hw.attache_pos(f.x, f.y, f.z, 4)
		if x ~= nil then
			local fw = machine.body("house"):forward()
			world.move(c, x, z, math.deg(math.atan2(fw.x, fw.z)))
			arrivee, arriveeNom = t + 45, c
			loader.toast("Equipement en route : " .. c)
			loader.log("zx870 : menu, " .. c .. " pose sous l'attache")
		end
	end
	if arrivee >= 0 and t >= arrivee then
		arrivee = -1
		local f = machine.body("frame"):position()
		local ok = hw.souder(ATTACHE_ID, f.x, f.y, f.z, 4, 10, 6.0)
		if ok then loader.toast("Attache verrouillee : " .. arriveeNom) else loader.toast("L'equipement n'est pas arrive sous l'attache : approche l'attache du sol et reessaie") end
	end
end

local function attache()
	local hw = (heavyworks :: any)
	if hw == nil or hw.souder == nil then
		if not told["hw"] then told["hw"] = true loader.log("zx870 : HeavyWorks absent (heavyworks.souder)") end
		return
	end
	if not (hw.atteler ~= nil and hw.atteler() == true) then return end
	if world.tick() - dernierAppui < 60 then return end
	dernierAppui = world.tick()
	loader.log("zx870 : touche atteler")
	if hw.soude(ATTACHE_ID) then
		hw.dessouder(ATTACHE_ID)
		loader.toast("Attache ouverte : equipement lache")
		return
	end
	-- le chassis (sa position est juste) ; l'attache rapide est le 5e corps du fichier (rang 4), la pelle en a 11
	local f = machine.body("frame"):position()
	local ok = hw.souder(ATTACHE_ID, f.x, f.y, f.z, 4, 11, 1.5)
	loader.log("zx870 : atteler : " .. tostring(ok))
	if ok then loader.toast("Attache verrouillee") else loader.toast("Attache : rien a verrouiller (approche l'equipement de l'attache)") end
end

-- ---- balancier : pilote ici (plus par la commande directe) pour l'arreter a 35 degres de la position tout droit,
-- comme la vraie ZX870. Le sens du verin (quelle demande ouvre le balancier) est appris en le regardant bouger.
local STICK_MIN = 35.0
local reachRam: any = nil
local reach = 0.0
local sensOuvre = 0           -- signe de la demande qui fait baisser l'angle (ouvre le balancier) ; 0 = pas encore vu
local angAvant: number? = nil
local askAvant = 0.0
local function balancier(dt: number)
	if reachRam == nil then
		local ok, r = pcall(machine.ram, "stick_ram")
		if not ok then note("balancier", r) reachRam = false return end
		reachRam = r
	end
	if not reachRam then return end
	local want = levier("reach")
	local maxd = 4.0 * dt
	reach += math.clamp(want - reach, -maxd, maxd)
	local a = machine.joint("stick_joint")
	if angAvant ~= nil and math.abs(askAvant) > 0.15 and math.abs(a - angAvant) > 0.02 then
		sensOuvre = if (a - angAvant) * askAvant < 0 then 1 else -1
	end
	local ask = reach
	if sensOuvre ~= 0 and a <= STICK_MIN and ask * sensOuvre > 0 then
		ask = 0
	elseif sensOuvre ~= 0 and a <= STICK_MIN + 3 and ask * sensOuvre > 0 then -- ralentit sur les 3 derniers degres
		ask *= math.clamp((a - STICK_MIN) / 3, 0, 1)
	end
	reachRam:ask(ask)
	angAvant, askAvant = a, ask
end

-- ---- pouce : pilote ici pour qu'il s'arrete contre le godet (le jeu ne fait pas toucher deux pieces d'une meme
-- machine). Dans le plan du bras (z avant, y haut, repere du balancier au repos) : le pouce tourne autour de T,
-- son bout a 2,93 m ; le godet tourne autour de B. On cherche le premier point du godet que le pouce rencontre en se
-- fermant et on l'arrete juste avant (son epaisseur + 5 cm).
local T_Z, T_Y = 11.5033, 2.121
local TIP_Z, TIP_Y = 8.60, 1.69
local GB_Z, GB_Y = 12.0909, 2.5514
-- contour du godet au repos (z, y) pour chaque article (tune godet_forme) : 1 godet du modele, 2 gros godet de
-- terrassement, 3 godet de nivellement
local FORMES = {
	[1] = { {12.89, 2.21}, {15.14, 1.74}, {15.11, 1.91}, {14.84, 2.52}, {14.70, 2.80}, {14.57, 3.01}, {14.45, 3.19}, {14.29, 3.38}, {14.12, 3.52}, {12.75, 3.50}, {12.67, 3.47}, {12.61, 3.40}, {12.45, 2.49}, {12.45, 2.40}, {12.47, 2.36}, {12.54, 2.31} },
	[2] = { {12.91, 2.20}, {15.61, 1.65}, {15.57, 1.85}, {15.24, 2.57}, {15.08, 2.91}, {14.93, 3.17}, {14.78, 3.38}, {14.59, 3.61}, {14.39, 3.78}, {12.74, 3.75}, {12.64, 3.71}, {12.57, 3.63}, {12.38, 2.54}, {12.38, 2.44}, {12.41, 2.39}, {12.49, 2.32} },
	[3] = { {12.54, 2.31}, {14.48, 1.48}, {14.48, 1.83}, {14.46, 2.15}, {14.41, 2.99}, {14.41, 2.99}, {14.38, 3.09}, {14.38, 3.09}, {14.16, 3.51}, {13.91, 3.67}, {13.45, 3.78}, {13.13, 3.69}, {12.70, 3.49}, {12.67, 3.47}, {12.63, 3.44}, {12.61, 3.40}, {12.60, 3.36}, {12.44, 2.49}, {12.44, 2.45}, {12.45, 2.40}, {12.47, 2.36}, {12.50, 2.33} },
}
local GODET = FORMES[1]
local formeLue = false
local R_TIP = math.sqrt((TIP_Z - T_Z) ^ 2 + (TIP_Y - T_Y) ^ 2)
local A_TIP = math.atan2(TIP_Y - T_Y, TIP_Z - T_Z)
local EPAIS = 0.17
local thumbRam: any = nil
local pouce = 0.0
local sensFerme = 0           -- signe de la demande qui ferme le pouce (fait monter son angle) ; 0 = pas encore vu
local pAvant: number? = nil
local pAskAvant = 0.0
local function butee(): number
	if not formeLue then
		formeLue = true
		pcall(function() GODET = FORMES[math.floor(((tune :: any).godet_forme or 1) + 0.5)] or FORMES[1] end)
	end
	local g = -math.rad(machine.joint("bucket_joint"))   -- charniere +X : sens inverse dans le plan (z, y)
	local c, s = math.cos(g), math.sin(g)
	local mieux = 170.0
	for _, q in GODET do
		local dz, dy = q[1] - GB_Z, q[2] - GB_Y
		local z, y = GB_Z + dz * c - dy * s, GB_Y + dz * s + dy * c
		local rz, ry = z - T_Z, y - T_Y
		local d = math.sqrt(rz * rz + ry * ry)
		if d <= R_TIP + 0.1 and d > 0.3 then
			local a = math.deg(math.atan2(ry, rz) - A_TIP) % 360
			local marge = math.deg(math.asin(math.min(1, EPAIS / d)))
			mieux = math.min(mieux, a - marge)
		end
	end
	return mieux
end
local function poucePilote(dt: number)
	if thumbRam == nil then
		local ok, r = pcall(machine.ram, "thumb_ram")
		if not ok then note("pouce", r) thumbRam = false return end
		thumbRam = r
	end
	if not thumbRam then return end
	local want = levier("thumb")
	local maxd = 4.0 * dt
	pouce += math.clamp(want - pouce, -maxd, maxd)
	local a = machine.joint("thumb_joint")
	if pAvant ~= nil and math.abs(pAskAvant) > 0.15 and math.abs(a - pAvant) > 0.02 then
		sensFerme = if (a - pAvant) * pAskAvant > 0 then 1 else -1
	end
	local ask = pouce
	if sensFerme ~= 0 then
		local lim = butee()
		if a > lim + 0.5 then
			-- le godet se replie sur le pouce : le pouce s'ouvre et le suit (il ne passe plus au travers)
			ask = -sensFerme * math.clamp((a - lim) / 3, 0.35, 1)
		elseif ask * sensFerme > 0 then
			if a >= lim then ask = 0
			elseif a >= lim - 4 then ask *= math.clamp((lim - a) / 4, 0.1, 1) end
		end
	end
	thumbRam:ask(ask)
	pAvant, pAskAvant = a, ask
end

-- ---- tenue au sol (comme la pelle du jeu, dont les chenilles restent collees) : quand le chassis se penche par
-- rapport au sol sous les chenilles (une chenille ou l'avant / l'arriere qui decolle : bras tendu, godet en l'air,
-- a-coups du bras), un couple sur le chassis le ramene vers le sol et freine le balancement. Rien quand les
-- chenilles suivent le sol (pente, bosses) ; au-dela de 30 degres de vraie pente il s'efface (une vraie chute reste).
local SOL_TENUE = { masse = 135000, rayon = 2.0, demi_l = 2.6, demi_w = 1.7, db0 = 0.4, db1 = 3.0, kp = 4.0, amort = 0.35, fade0 = 30, fade1 = 45 }
local DEG = math.pi / 180
local function coller(dt: number)
	if dt <= 0 or terrain == nil then return end
	local f = machine.body("frame")
	local up, fwd = f:up(), f:forward()
	local x = -f:right()                                  -- la gauche du chassis
	if up.y <= 0.3 then return end                       -- deja couchee
	local p = f:position()
	-- le sol sous les chenilles : quatre points aux coins des chenilles
	local function h(dl: number, dw: number): number
		return terrain.height(p.x + fwd.x * dl + x.x * dw, p.z + fwd.z * dl + x.z * dw)
	end
	local L, W = SOL_TENUE.demi_l, SOL_TENUE.demi_w
	local hav, har = (h(L, W) + h(L, -W)) * 0.5, (h(-L, W) + h(-L, -W)) * 0.5
	local hga, hdr = (h(L, W) + h(-L, W)) * 0.5, (h(L, -W) + h(-L, -W)) * 0.5
	if p.y - (hav + har) * 0.5 > 1.2 then return end    -- en l'air (chute, levage)
	-- pentes du sol dans les axes du chassis, et l'inclinaison du chassis : l'ecart est ce qui decolle
	local fl = math.sqrt(fwd.x * fwd.x + fwd.z * fwd.z); local xl = math.sqrt(x.x * x.x + x.z * x.z)
	if fl < 0.1 or xl < 0.1 then return end
	local solP = math.atan2(hav - har, 2 * L * fl)        -- le sol monte vers l'avant
	local solR = math.atan2(hga - hdr, 2 * W * xl)        -- le sol monte vers la gauche
	local machP = math.atan2(fwd.y, fl)                   -- l'avant du chassis monte
	local machR = math.atan2(x.y, xl)                     -- la gauche du chassis monte
	local spin = f:spin()
	local I = SOL_TENUE.masse * SOL_TENUE.rayon * SOL_TENUE.rayon
	local function axe(ecart: number, w: number, lean: number): number
		-- ecart > 0 : le chassis est tourne dans le sens + de l'axe ; w : sa vitesse dans ce sens
		local e = math.abs(ecart) - SOL_TENUE.db0 * DEG
		local fade = lean <= SOL_TENUE.fade0 and 1 or (lean >= SOL_TENUE.fade1 and 0 or (SOL_TENUE.fade1 - lean) / (SOL_TENUE.fade1 - SOL_TENUE.fade0))
		if fade <= 0 then return 0 end
		local s = ecart < 0 and -1 or 1
		local ramp = e <= 0 and 0 or math.clamp(e / ((SOL_TENUE.db1 - SOL_TENUE.db0) * DEG), 0, 1)
		local wt = -s * SOL_TENUE.kp * math.max(e, 0)                    -- vitesse voulue : vers le sol
		local dw = 0
		if ramp > 0 and s * w > s * wt then dw = (wt - w) * math.clamp(0.25 + 0.6 * ramp, 0, 0.85) end
		-- amortir le balancement (toujours un peu, plus fort quand ca decolle)
		dw += -w * SOL_TENUE.amort * (0.1 + 0.9 * ramp)
		local cap = 0.3 * dt * 60
		return math.clamp(dw, -cap, cap) * fade
	end
	-- tangage : une rotation + autour de la gauche fait plonger l'avant
	local dP = axe(-(machP - solP), vector.dot(spin, x), math.abs(machP) / DEG)
	-- roulis : une rotation + autour de l'avant fait monter la gauche
	local dR = axe(machR - solR, vector.dot(spin, fwd), math.abs(machR) / DEG)
	if dP == 0 and dR == 0 then return end
	f:torque((x * dP + fwd * dR) * (I / dt))
end

function step(dt: number)
	local okC, errC = pcall(coller, dt)
	if not okC then note("tenue au sol", errC) end
	if ATTACHE_ID == 0 then
		local q = machine.body("frame"):position()
		ATTACHE_ID = math.floor(q.x * 100) * 100003 + math.floor(q.z * 100) + 1
	end
	local okA, errA = true, nil
	local avecAttache = true
	pcall(function() avecAttache = (tune :: any).attache == nil or (tune :: any).attache >= 0.5 end)
	if avecAttache then okA, errA = pcall(attache) end
	local okM, errM = true, nil
	if avecAttache then okM, errM = pcall(menuEquipements) end
	if not okM then note("menu", errM) end
	if not okA then note("attache", errA) end
	local okP, errP = pcall(poucePilote, dt)
	if not okP then note("pouce", errP) end
	local okB, errB = pcall(balancier, dt)
	if not okB then note("balancier", errB) end
	local okD, errD = pcall(brasDirect)
	if not okD then note("bras", errD) end
	local okT, errT = pcall(tourelle, dt)
	if not okT then note("tourelle", errT) end
	if ram == nil then
		local ok, r = pcall(machine.ram, "rocker_ram")
		if not ok then note("ram", r) ram = false return end
		ram = r
	end
	if not ram then return end
	local ok, err = pcall(function()
		local voulu = biellette(machine.joint("bucket_joint"))
		if voulu == nil then
			ram:ask(0)
			return
		end
		local now = machine.joint("rocker_joint")
		local e = voulu - now
		-- petite zone morte : la biellette ne tremble pas (ni le sifflement de la pompe)
		if math.abs(e) < 0.5 then ram:ask(0) else ram:ask(math.clamp(e / 12, -1, 1)) end
	end)
	if not ok then note("biellette", err) end
end

--!strict
-- Hitachi ZX870, vue cabine : les manipulateurs et les pedales de translation suivent les commandes, et un petit ecran de
-- creusage (profondeur des dents du godet sous le sol, via le Mod Loader) s'affiche quand on est assis.
-- Les pieces "cab_" ne se voient que de la cabine : c'est ce script (cab) qui les tourne.

local told = {}
local function note(what: string, err: any)
	if not told[what] then
		told[what] = true
		print("ZX870 cab " .. what .. " : " .. tostring(err))
	end
end

local function piece(nom: string): any
	local ok, p = pcall(machine.part, nom)
	if ok then return p end
	note("piece " .. nom, p)
	return nil
end
local stickL, stickR = piece("cab_stick_l"), piece("cab_stick_r")
local travL, travR = piece("cab_travel_l"), piece("cab_travel_r")

local MAX_STICK = 18.0   -- degres de debattement des manipulateurs
local MAX_TRAV = 14.0    -- degres des pedales / leviers de translation

-- les mains du conducteur (machine.hands, comme le bulldozer d'exemple du jeu) : la position de chaque commande.
-- Sans mains (une prise rejouee, un siege pas encore accorde par l'hote) : la vitesse des articulations et des chenilles.
local last: { [string]: number } = {}
local function rate(j: string, full: number, dt: number): number
	local a = machine.joint(j)
	local p = last[j]
	last[j] = a
	if p == nil or dt <= 0 then return 0 end
	return math.clamp((a - p) / dt / full, -1, 1)
end
local TOP = 1.0
do
	local ok, t = pcall(machine.top_speed)
	if ok and type(t) == "number" and t > 0.1 then TOP = t end
end
local function mains(): any
	local ok, h = pcall(machine.hands)
	if ok then return h end
	note("hands", h)
	return nil
end
local function main(h: any, nom: string): number?
	local ok, v = pcall(function() return h:lever(nom) end)
	if ok and type(v) == "number" then return v end
	note("hands:lever " .. nom, v)
	return nil
end
-- chaque chenille : sa vitesse de bande (le jeu la donne), en part de la vitesse maxi
local function chenilles(): (number, number)
	local ok, l, r = pcall(machine.track_speed)
	if ok and type(l) == "number" and type(r) == "number" then
		return math.clamp(l / TOP, -1, 1), math.clamp(r / TOP, -1, 1)
	end
	note("track_speed", l)
	return 0, 0
end

-- un peu de douceur : la main ne saute pas d'une position a l'autre
local pos = { ly = 0.0, lx = 0.0, ry = 0.0, rx = 0.0, tl = 0.0, tr = 0.0 }
local function vers(k: string, v: number, dt: number)
	pos[k] += (v - pos[k]) * math.min(1, dt * 12)
end

local GODET_LEVRE = 3.11     -- m du pivot du godet a ses dents, le long de son axe avant
local ecranT = 0.0

-- ---- GPS de pelle (affiche par HeavyWorks quand on conduit la ZX870) : le bras recalcule depuis les angles des
-- articulations, dans le plan de la tourelle (z avant depuis l'axe de rotation, y haut depuis le niveau des chenilles)
local SOL_Y = 0.01
local creuse: { [number]: any } = {}
local function tourneZY(z: number, y: number, a: number): (number, number)
	local c, s = math.cos(a), math.sin(a)
	return z * c - y * s, z * s + y * c
end
local horloge = 0.0
local FORMES = {
	[1] = { {12.89, 2.21}, {15.14, 1.74}, {15.11, 1.91}, {14.84, 2.52}, {14.70, 2.80}, {14.57, 3.01}, {14.45, 3.19}, {14.29, 3.38}, {14.12, 3.52}, {12.75, 3.50}, {12.67, 3.47}, {12.61, 3.40}, {12.45, 2.49}, {12.45, 2.40}, {12.47, 2.36}, {12.54, 2.31} },
	[2] = { {12.91, 2.20}, {15.61, 1.65}, {15.57, 1.85}, {15.24, 2.57}, {15.08, 2.91}, {14.93, 3.17}, {14.78, 3.38}, {14.59, 3.61}, {14.39, 3.78}, {12.74, 3.75}, {12.64, 3.71}, {12.57, 3.63}, {12.38, 2.54}, {12.38, 2.44}, {12.41, 2.39}, {12.49, 2.32} },
	[3] = { {12.54, 2.31}, {14.48, 1.48}, {14.48, 1.83}, {14.46, 2.15}, {14.41, 2.99}, {14.41, 2.99}, {14.38, 3.09}, {14.38, 3.09}, {14.16, 3.51}, {13.91, 3.67}, {13.45, 3.78}, {13.13, 3.69}, {12.70, 3.49}, {12.67, 3.47}, {12.63, 3.44}, {12.61, 3.40}, {12.60, 3.36}, {12.44, 2.49}, {12.44, 2.45}, {12.45, 2.40}, {12.47, 2.36}, {12.50, 2.33} },
}
local B_Z, B_Y = 12.0909, 2.5514   -- axe du godet au repos
local function gps(dt: number)
	horloge += dt
	local hw = (heavyworks :: any)
	if hw == nil or hw.gps == nil then return end
	local a1 = math.rad(machine.joint("boom_joint"))
	local a2 = a1 - math.rad(machine.joint("stick_joint"))
	local a3 = a2 - math.rad(machine.joint("bucket_joint"))
	local lz, ly = 3.009, -0.791
	pcall(function() lz = (tune :: any).gps_lip_z or lz; ly = (tune :: any).gps_lip_y or ly end)
	local z0, y0 = 0.4241, 2.5514 - SOL_Y
	local dz, dy = tourneZY(7.798, 0, a1)
	local z1, y1 = z0 + dz, y0 + dy
	dz, dy = tourneZY(3.8688, 0, a2)
	local z2, y2 = z1 + dz, y1 + dy
	dz, dy = tourneZY(lz, ly, a3)
	local z3, y3 = z2 + dz, y2 + dy
	-- le sol devant la pelle, dans l'axe du bras : le chassis (sa position est juste) tourne de la somme des couronnes
	local sol = {}
	local PAS = 0.25
	if terrain ~= nil then
		local f = machine.body("frame")
		local p, fw = f:position(), f:forward()
		local lx, lz = fw.z, -fw.x                 -- la gauche du chassis (x = gauche), a plat
		local th = 0
		for _, n in { "slew_joint", "slew2_joint", "slew3_joint", "slew4_joint", "slew5_joint" } do
			local okJ, a = pcall(machine.joint, n)
			if okJ and type(a) == "number" then th += a end
		end
		local t = math.rad(th)
		local dx, dz = fw.x * math.cos(t) - lx * math.sin(t), fw.z * math.cos(t) - lz * math.sin(t)
		local nrm = math.sqrt(dx * dx + dz * dz)
		if nrm > 1e-4 then dx, dz = dx / nrm, dz / nrm end
		local niveau = p.y + SOL_Y
		for i = 0, 55 do
			local d = i * PAS
			table.insert(sol, terrain.height(p.x + dx * d, p.z + dz * d) - niveau)
		end
	end
	-- creusage en direct : le sol que le jeu rend arrive un peu apres le coup de godet ; la ou sont les dents, le
	-- sol dessine descend tout de suite a leur hauteur (et le reste quelques secondes, le temps que le jeu suive)
	local maintenant = horloge
	local iL = math.floor(z3 / PAS + 0.5)
	for k = iL - 3, iL + 3 do
		local i = k + 1
		if i >= 1 and i <= #sol and y3 < sol[i] then
			creuse[k] = { y = y3, t = maintenant }
		end
	end
	for k, c in creuse do
		local i = k + 1
		if maintenant - c.t > 4 then creuse[k] = nil
		elseif i >= 1 and i <= #sol and c.y < sol[i] then sol[i] = c.y end
	end
	-- pour le dessin : le coude de la fleche et le contour du godet monte (meme repere que les points du bras)
	if hw.gps_forme ~= nil then
		local forme = FORMES[1]
		pcall(function() forme = FORMES[math.floor(((tune :: any).godet_forme or 1) + 0.5)] or FORMES[1] end)
		local L = math.sqrt((z1 - z0) ^ 2 + (y1 - y0) ^ 2)
		local kz, ky = tourneZY(L * 0.45, L * 0.22, a1)
		local contour = {}
		for _, q in forme do
			local cz, cy = tourneZY(q[1] - B_Z, q[2] - B_Y, a3)
			table.insert(contour, z2 + cz); table.insert(contour, y2 + cy)
		end
		pcall(hw.gps_forme, z0 + kz, y0 + ky, #forme, table.unpack(contour))
	end
	hw.gps(y3, z3, z0, y0, z1, y1, z2, y2, z3, y3, PAS, #sol, table.unpack(sol))
end


function cab(dt: number, fresh: boolean)
	local okG, errG = pcall(gps, dt)
	if not okG then note("gps", errG) end
	-- valeurs des commandes : les mains du conducteur, sinon les vitesses des articulations et des chenilles
	local h = mains()
	local slew, reach, lift, tilt, tl, tr
	if h then
		slew = main(h, "slew"); reach = main(h, "reach"); lift = main(h, "lift"); tilt = main(h, "tilt")
		tl = main(h, "track_l"); tr = main(h, "track_r")
	end
	slew = slew or (rate("slew2_joint", 38, dt) + rate("slew_joint", 38, dt) + rate("slew3_joint", 38, dt) + rate("slew4_joint", 38, dt) + rate("slew5_joint", 38, dt))
	reach = reach or -rate("stick_joint", 26, dt)
	lift = lift or rate("boom_joint", 15, dt)
	tilt = tilt or -rate("bucket_joint", 57, dt)
	if tl == nil or tr == nil then tl, tr = chenilles() end
	vers("ly", reach, dt); vers("lx", slew, dt); vers("ry", lift, dt); vers("rx", tilt, dt)
	vers("tl", tl, dt); vers("tr", tr, dt)

	local ok, err = pcall(function()
		if stickL then stickL:turn(pos.ly * MAX_STICK, 0, -pos.lx * MAX_STICK) end
		if stickR then stickR:turn(-pos.ry * MAX_STICK, 0, -pos.rx * MAX_STICK) end
		if travL then travL:turn(pos.tl * MAX_TRAV, 0, 0) end
		if travR then travR:turn(pos.tr * MAX_TRAV, 0, 0) end
	end)
	if not ok then note("turn", err) end

	-- le GPS de creusage est dessine par HeavyWorks (script render)
end

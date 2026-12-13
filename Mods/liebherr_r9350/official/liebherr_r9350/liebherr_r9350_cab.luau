-- Liebherr R 9350 : les manettes de la cabine suivent les commandes du conducteur (vue de la cabine seulement).
-- Manette gauche : avant/arriere = bras, cote = rotation ; manette droite : avant/arriere = fleche, cote = godet ;
-- deux leviers de deplacement, un par chenille. 20 degres de debattement, adoucis sur 0,08 s (ancien lever_deg / lever_s).

local DEG = 20
local SMOOTH = 0.08

local stick_l = machine.part("cab_stick_l")
local stick_r = machine.part("cab_stick_r")
local trav_l = machine.part("cab_travel_l")
local trav_r = machine.part("cab_travel_r")

local pos = { sl_a = 0, sl_b = 0, sr_a = 0, sr_b = 0, tl = 0, tr = 0 }

local function ease(cur, want, dt, fresh)
	if fresh then
		return want
	end
	local k = math.min(1, dt / SMOOTH)
	return cur + (want - cur) * k
end

function cab(dt, fresh)
	local hands = machine.hands()
	if hands == nil then
		return
	end
	pos.sl_a = ease(pos.sl_a, hands:lever("stick"), dt, fresh)
	pos.sl_b = ease(pos.sl_b, hands:lever("swing"), dt, fresh)
	pos.sr_a = ease(pos.sr_a, hands:lever("boom"), dt, fresh)
	pos.sr_b = ease(pos.sr_b, hands:lever("bucket"), dt, fresh)
	local l, r = hands:travel()
	pos.tl = ease(pos.tl, l, dt, fresh)
	pos.tr = ease(pos.tr, r, dt, fresh)
	stick_l:turn(-pos.sl_a * DEG, -pos.sl_b * DEG)
	stick_r:turn(-pos.sr_a * DEG, pos.sr_b * DEG)
	trav_l:turn(pos.tl * DEG)
	trav_r:turn(pos.tr * DEG)
end

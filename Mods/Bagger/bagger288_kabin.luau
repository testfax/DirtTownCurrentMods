-- Kabin ici: oyun kollari, gostergeler, cark anahtari ve lambasi. Yalniz kabinden bakan oyuncuda calisir, surusu etkilemez.
local deger = {}

local function yumusat(ad, hedef, k, dt, fresh)
	local x = deger[ad]
	if x == nil or fresh then
		x = hedef
	else
		x = x + (hedef - x) * (1 - math.exp(-k * dt))
	end
	deger[ad] = x
	return x
end

-- kadran: 0 sol altta, 1 sag altta, 240 derece
local function ibre(ad, x, dt, fresh)
	machine.part(ad):turn(120 - 240 * math.clamp(yumusat(ad, x, 8, dt, fresh), 0, 1))
end

function cab(dt, fresh)
	local eller = machine.hands()
	local gaz = if eller then eller:lever("throttle") else 0
	local don = if eller then eller:lever("steer") else 0
	local kule = if eller then eller:lever("slew") else 0
	local kol = if eller then eller:lever("boom") else 0
	local kazi = if eller then eller:lever("dig") else 0

	-- sol el: kule ve kol (kolu kaldirmak icin geri cekilir); sag el: yuruyus
	machine.part("cab_inside_el_l"):turn(-13 * yumusat("kol", kol, 11, dt, fresh), -13 * yumusat("kule", kule, 11, dt, fresh))
	machine.part("cab_inside_el_r"):turn(13 * yumusat("gaz", gaz, 11, dt, fresh), 13 * yumusat("don", don, 11, dt, fresh))

	local acik = yumusat("kazi", if kazi > 0.5 then 1 else 0, 18, dt, fresh)
	machine.part("cab_inside_anahtar"):turn(-24 + 48 * acik)
	machine.part("cab_inside_cark_lamba"):turn(180 - 180 * acik)

	-- devir 0-2400; bant hizi 0-80 m/dakika
	ibre("cab_inside_ibre_devir", machine.rpm() / 2400, dt, fresh)
	local sol, sag = machine.track_speed()
	ibre("cab_inside_ibre_hiz", math.max(math.abs(sol), math.abs(sag)) * 60 / 80, dt, fresh)
	machine.part("cab_inside_kol_cizgisi"):turn(machine.joint("boom_lift"))
	-- kule sinirsiz doner, acisi govdelerin yonunden okunur
	local p, on = machine.body("undercarriage"), machine.body("tower"):forward()
	machine.part("cab_inside_kule_cizgisi"):turn(math.deg(math.atan2(vector.dot(on, vector.cross(p:up(), p:forward())), vector.dot(on, p:forward()))))
end

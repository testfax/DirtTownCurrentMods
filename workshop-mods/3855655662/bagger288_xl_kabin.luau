-- XL: buyut.py bagger288_kabin.luau'dan yazar, elle degistirme
-- Kabin ici (surum 43): oyun kollari, pedallar, kontak anahtari, tavan konsolu (cark ve bant saatleri, kazi derinligi),
-- kazi monitoru (makinenin canli yan silueti, oyunun kazi sayfasi) ve plan ekrani (ustten silueti).
-- Yalniz kabinden bakan oyuncuda calisir, surusu etkilemez. Standart ve XL ayni betigi kullanir.
-- Her karede kollar ve ibreler doner; rakam ve lambalardan ise yalniz BIR gosterge yenilenir (GOSTERGE listesi sirayla doner).
-- Yanan rakam parcasi 0 derecede on yuzde, sonen 180 derecede panelin icinde durur; durum degismezse parca dondurulmez.
local SEGMENT = { [0] = { 1, 1, 1, 1, 1, 1, 0 }, { 0, 1, 1, 0, 0, 0, 0 }, { 1, 1, 0, 1, 1, 0, 1 }, { 1, 1, 1, 1, 0, 0, 1 }, { 0, 1, 1, 0, 0, 1, 1 },
	{ 1, 0, 1, 1, 0, 1, 1 }, { 1, 0, 1, 1, 1, 1, 1 }, { 1, 1, 1, 0, 0, 0, 0 }, { 1, 1, 1, 1, 1, 1, 1 }, { 1, 1, 1, 1, 0, 1, 1 }, [-1] = { 0, 0, 0, 0, 0, 0, 0 } }
local HARF = { "a", "b", "c", "d", "e", "f", "g" }
local L = "cab_inside" .. "_lit_"          -- iki parca: denetle.py tirnaktaki ic parca adlarini modelde arar; tam adlari kabin_ad_denetle.py denetler
local parcalar, yanik, haneler, segler, deger, soylendi = {}, {}, {}, {}, {}, {}

local function al(ad)
	local p = parcalar[ad]
	if not p then
		p = machine.part(ad)
		parcalar[ad] = p
	end
	return p
end

local function oku(f, ...)
	local ok, v = pcall(f, ...)
	if ok and type(v) == "number" then
		return v
	end
	return 0
end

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
	al(ad):turn(120 - 240 * math.clamp(yumusat(ad, x, 8, dt, fresh), 0, 1))
end

local function lamba(ad, acik)
	if yanik[ad] ~= acik then
		yanik[ad] = acik
		al(ad):turn(if acik then 0 else 180)
	end
end

-- v tam sayi; ilk rakamdan onceki haneler karanlik, son `en_az` hane hep yanar
local function sayi(ad, hane, v, en_az)
	v = math.clamp(math.round(math.abs(v)), 0, 10 ^ hane - 1)
	for i = 0, hane - 1 do
		local n = ad .. i
		local d = if v > 0 or i < en_az then v % 10 else -1
		if haneler[n] ~= d then
			haneler[n] = d
			local s, p = SEGMENT[d], segler[n]
			if not p then
				p = {}
				for k = 1, 7 do p[k] = machine.part(n .. HARF[k]) end
				segler[n] = p
			end
			for k = 1, 7 do p[k]:turn(if s[k] == 1 then 0 else 180) end
		end
		v //= 10
	end
end

-- XL: buyut.py OLCU ve BANT_HIZ'i 1,3 kat yazar (bagger288_xl_kabin.luau). Derinlik: carkin alt kenari, paletlerin bastigi yere gore
local OLCU, BANT_HIZ = 1.3, 5.2                -- boy kati; bandin hizi m/s (cark donerken)
local PIM_Y, KOL_BOY, CARK_R = 5.25, 9.0, 2.22

-- olculer: cab() her karede gunceller, gostergeler buradan okur
local devir, yuk, cark_dev, bom, palet, kule, bant_a, derin, kaziyor, sikisti, tutuyor, donuyor = 0, 0, 0, 0, 0, 0, 0, 0, false, false, false, false

local GOSTERGE = {
	function() sayi(L .. "wheel", 2, cark_dev * 10, 2) end,
	function() sayi(L .. "belt", 2, (if kaziyor then BANT_HIZ else 0) * 10, 2) end,
	function()
		sayi(L .. "dep", 3, derin * 100, 3)
		lamba(L .. "dep_m", derin < -0.005)
	end,
	function()
		lamba(L .. "a_dig", kaziyor)
		lamba(L .. "a_belt", kaziyor)
		lamba(L .. "a_jam", sikisti)
		lamba(L .. "a_slew", donuyor)
	end,
	function()
		lamba(L .. "a_tram", palet > 0.05)
		lamba(L .. "a_grade", tutuyor)
		lamba(L .. "a_eng", devir > 300)
		lamba(L .. "a_over", yuk > 0.9)
		lamba(L .. "m_jam", sikisti)
	end,
	function() for k = 0, 15 do lamba(L .. "ld" .. k, yuk > k / 16 + 0.02) end end,
	function()
		sayi(L .. "m_dep", 3, derin * 100, 3)
		lamba(L .. "m_dep_m", derin < -0.005)
	end,
	function() sayi(L .. "m_slew", 3, kule, 1) end,
	function() sayi(L .. "m_rpm", 4, devir, 1) end,
	function()
		sayi(L .. "m_bom", 2, bom, 1)
		lamba(L .. "m_bom_m", bom < -0.5)
	end,
	function() sayi(L .. "p_slew", 3, kule, 1) end,
	function() sayi(L .. "p_tail", 2, bant_a, 1) end,
}
local sira = 0

function cab(dt, fresh)
	if fresh then
		yanik, haneler = {}, {}
	end
	local eller = machine.hands()
	local gaz = if eller then eller:lever("throttle") else 0
	local don = if eller then eller:lever("steer") else 0
	local slew = if eller then eller:lever("slew") else 0
	local kol = if eller then eller:lever("boom") else 0
	local kazi = if eller then eller:lever("dig") else 0
	local fren = 0
	if eller then
		local ok_f, f = pcall(function() return eller:lever("brake") end)
		fren = if ok_f and type(f) == "number" then f else 0
	end

	-- sol el: kule ve kol (kolu kaldirmak icin geri cekilir); sag el: yuruyus
	al("cab_inside_el_l"):turn(-13 * yumusat("kol", kol, 11, dt, fresh), -13 * yumusat("kule", slew, 11, dt, fresh))
	al("cab_inside_el_r"):turn(13 * yumusat("gaz", gaz, 11, dt, fresh), 13 * yumusat("don", don, 11, dt, fresh))
	-- ayaklar: sag pedal yuruyus, sol pedal fren
	al("cab_inside_pedal_r"):turn(-14 * yumusat("pr", math.abs(gaz), 9, dt, fresh))
	al("cab_inside_pedal_l"):turn(-14 * yumusat("pl", math.clamp(fren, 0, 1), 9, dt, fresh))

	local acik = yumusat("kazi", if kazi > 0.5 then 1 else 0, 18, dt, fresh)
	al("cab_inside_anahtar"):turn(-24 + 48 * acik)
	kaziyor = kazi > 0.5
	donuyor = math.abs(slew) > 0.05

	-- cark hizi govdelerin yonunden: sikisma = cark acik ama saniyede 8 dereceden yavas
	local on = machine.body("wheel"):forward()
	local u = machine.body("boom")
	local a = math.deg(math.atan2(vector.dot(on, u:up()), vector.dot(on, u:forward())))
	local hiz = if deger.cark_a and dt > 0 then math.abs((a - deger.cark_a + 180) % 360 - 180) / dt else 30
	deger.cark_a = a
	cark_dev = yumusat("cark_dev", hiz / 6, 3, dt, fresh)
	sikisti = yumusat("jam", if kaziyor and hiz < 8 then 1 else 0, 4, dt, fresh) > 0.5

	devir = yumusat("devir", oku(machine.rpm), 5, dt, fresh)
	yuk = yumusat("yuk", math.clamp(math.max(oku(machine.pump_load), oku(machine.load), oku(machine.drive_load)), 0, 1), 5, dt, fresh)
	bom = machine.joint("boom_lift")
	local sol, sag = 0, 0
	pcall(function() sol, sag = machine.track_speed() end)
	palet = math.max(math.abs(sol or 0), math.abs(sag or 0))
	local ok_t, t = pcall(function() return machine.grade("hold"):engaged() end)
	tutuyor = ok_t and t == true
	-- kule sinirsiz doner: acisi govdelerin yonunden
	local p, kon = machine.body("undercarriage"), machine.body("tower"):forward()
	local kac = math.deg(math.atan2(vector.dot(kon, vector.cross(p:up(), p:forward())), vector.dot(kon, p:forward())))
	kule = (kac + 360) % 360

	local tl, ts = machine.joint("tail_lift"), machine.joint("tail_swing")
	bant_a = ts
	derin = OLCU * (PIM_Y + KOL_BOY * math.sin(math.rad(bom)) - CARK_R)
	-- saatler 270 derece: 0 sol altta
	al(L .. "wheel_n"):turn(135 - 270 * math.clamp(yumusat("wn", cark_dev / 8, 8, dt, fresh), 0, 1))
	al(L .. "belt_n"):turn(135 - 270 * math.clamp(yumusat("bn", (if kaziyor then BANT_HIZ else 0) / 8, 3, dt, fresh), 0, 1))
	-- siluetler gercek eklemlerle: bom ve cark (yandan), arka bant (yandan ve ustten), kule (ustten)
	al(L .. "y_kol"):turn(bom)
	deger.cark_cizim = ((deger.cark_cizim or 0) - (if kaziyor and not sikisti then hiz else 0) * dt) % 360
	al(L .. "y_cark"):turn(deger.cark_cizim)
	al(L .. "y_bant"):turn(-tl)
	al(L .. "p_kule"):turn(kac)
	al(L .. "p_bant"):turn(ts)

	sira = sira % #GOSTERGE + 1
	local ok, hata = pcall(GOSTERGE[sira])
	if not ok and not soylendi[sira] then           -- bozuk bir gosterge digerlerini durdurmaz, gunluge bir kez yazilir
		soylendi[sira] = true
		print("kabin gosterge " .. sira .. ": " .. tostring(hata))
	end
end

-- Kuleyi, carki ve iki tasima hattini dondurur. Menteseler 175 derecede durdugu icin hepsi siniri olmayan "set" eksenleriyle doner.
-- Istek, olculen aciya HIC baglanmaz: eski surumde kayittan donen cark aciyi iki kez topluyor ve tam gucle kaciyordu.
-- Oyunun eksende tuttugu sabit kayma ("pay") makine dururken olculur; eksen GERI dereceden cok geride kalirsa istek bekler.
local CARK_HIZ = 20        -- derece/sn (agizda 0,8 m/sn)
local CARK_KALKIS = 12     -- derece/sn2
local CARK_GERI = 10       -- derece
local KULE_HIZ = 6         -- derece/sn: kule tam turu 60 saniyede doner, siniri yok
local KULE_KALKIS = 5      -- derece/sn2
local KULE_GERI = 4        -- derece
local KRANK_HIZ = 360      -- derece/sn: bant saniyede 1,2 m
local KRANK_KALKIS = 240
local KRANK_GERI = 20
local EGIK = 12            -- derece: tirmik bandina gore bundan cok yatarsa (ucuna kamyon dayanmis) bant durur, duzelince yeniden kalkar
local TEMIZLE = 30         -- sn: cark durunca bantlar bu kadar daha akar, ustleri bosalir
local OLC = 0.5            -- sn: basta payin olculdugu sure
local DUZELT = 2           -- 1/sn: pay, olculen sapmaya bu hizla yavasca yaklasir (tutma gucu asilip eksen kaydiysa)
local DUZELT_EN = 15       -- derece/sn: duzeltmenin en cok hizi

local function sar(a)
	return (a + 180) % 360 - 180
end

-- "alt" govdesinin "ust" govdesine gore acisi: arti = on taraf yukari
local function aci(ust, alt)
	local u, on = machine.body(ust), machine.body(alt):forward()
	return math.deg(math.atan2(vector.dot(on, u:up()), vector.dot(on, u:forward())))
end

-- kulenin alt govdeye gore donusu: arti = sola
local function kule_acisi()
	local p, on = machine.body("undercarriage"), machine.body("tower"):forward()
	return math.deg(math.atan2(vector.dot(on, vector.cross(p:up(), p:forward())), vector.dot(on, p:forward())))
end

local function eksen(ad, ust, alt, yon, kalkis, geri)
	return { ad = ad, ust = ust, alt = alt, yon = yon, kalkis = kalkis, geri = geri, hiz = 0, hedef = 0, pay = 0 }
end

local cark = eksen("wheel.spin", "boom", "wheel", 1, CARK_KALKIS, CARK_GERI)
local hatlar = {
	{ krank = eksen("boom_crank.spin", "boom", "boom_crank", -1, KRANK_KALKIS, KRANK_GERI),
	  a = eksen("boom_rake_a.spin", "boom_crank", "boom_rake_a", 1, 0, 0), b = eksen("boom_rake_b.spin", "boom_crank", "boom_rake_b", 1, 0, 0) },
	{ krank = eksen("tail_crank.spin", "tail", "tail_crank", -1, KRANK_KALKIS, KRANK_GERI),
	  a = eksen("tail_rake_a.spin", "tail_crank", "tail_rake_a", 1, 0, 0), b = eksen("tail_rake_b.spin", "tail_crank", "tail_rake_b", 1, 0, 0) },
}
local hepsi = { cark }
for _, h in hatlar do
	table.insert(hepsi, h.krank)
	table.insert(hepsi, h.a)
	table.insert(hepsi, h.b)
end

local sure, kalan = 0, 0
local kule = { hiz = 0, hedef = 0, pay = 0 }

-- kule iki yone de, sinirsiz doner. Bir yere dayanirsa tutma gucuyle iter; tutma gucu asilirsa pay yetisir, birikip firlamaz
local function kule_yurut(istenen, dt)
	local a = kule_acisi()
	if kule.hiz == 0 and istenen == 0 then
		kule.pay = sar(a - kule.hedef)
		machine.axis("slew.spin"):set(kule.hedef, 0)
		return
	end
	kule.hiz += math.clamp(istenen - kule.hiz, -KULE_KALKIS * dt, KULE_KALKIS * dt)
	local geri = sar(kule.hedef + kule.pay - a)
	if geri * kule.hiz > 0 and math.abs(geri) > KULE_GERI then
		kule.pay -= math.clamp(geri * DUZELT, -DUZELT_EN, DUZELT_EN) * dt
		machine.axis("slew.spin"):set(kule.hedef, 0)
		return
	end
	kule.hedef = sar(kule.hedef + kule.hiz * dt)
	machine.axis("slew.spin"):set(kule.hedef, kule.hiz)
end

local function yurut(e, istenen, dt)
	local a = aci(e.ust, e.alt)
	if e.hiz == 0 and istenen == 0 then
		e.pay = sar(a - e.hedef)
		machine.axis(e.ad):set(e.hedef, 0)
		return
	end
	e.hiz += math.clamp(istenen - e.hiz, -e.kalkis * dt, e.kalkis * dt)
	if sar(e.hedef + e.pay - a) * e.yon > e.geri then
		machine.axis(e.ad):set(e.hedef, 0)          -- takildi: bekle, kendi gucuyle itsin. Eksen kalici kaydiysa pay yetisir
		e.pay -= math.min((sar(e.hedef + e.pay - a) * e.yon) * DUZELT, DUZELT_EN) * dt * e.yon
		return
	end
	e.hedef = sar(e.hedef + e.hiz * dt * e.yon)
	machine.axis(e.ad):set(e.hedef, e.hiz * e.yon)
end

-- Tasima hatti: krank doner, iki tirmik ayni kadar ters doner, hep banda paralel kalir. Uc istek de yalniz krankin ISTENEN acisindan
-- cikar, olculen aciya baglanmaz: baglandiginda (surum 8-11) arka bandin ucuna kamyon dayanip cekilince krank sonsuza dek titriyordu.
-- Pompasiz tutma pistonu yuk kalkinca yerine geri yaylanir; bu yuzden "pay" bastaki olcumde kalir, sonradan duzeltilmez.
local function hat_yurut(h, istenen, dt)
	local k = h.krank
	if math.max(math.abs(aci(k.ust, h.a.alt)), math.abs(aci(k.ust, h.b.alt))) > EGIK then
		istenen, k.hiz = 0, 0
	end
	k.hiz += math.clamp(istenen - k.hiz, -k.kalkis * dt, k.kalkis * dt)
	local hiz = k.hiz
	if sar(k.hedef + k.pay - aci(k.ust, k.alt)) * k.yon > k.geri then
		hiz = 0          -- takildi: istek bekler, krank kendi gucuyle iter
	end
	k.hedef = sar(k.hedef + hiz * dt * k.yon)
	machine.axis(k.ad):set(k.hedef, hiz * k.yon)
	for _, e in { h.a, h.b } do
		e.hedef = sar(-k.hedef - k.pay - e.pay)
		machine.axis(e.ad):set(e.hedef, -hiz * k.yon)
	end
end

function step(dt)
	if sure < OLC then
		for _, e in hepsi do
			if sure == 0 then
				e.hedef = 0          -- okudugu mentese ("sabit") hep 0
			end
			machine.axis(e.ad):set(e.hedef, 0)
			e.pay = sar(aci(e.ust, e.alt) - e.hedef)
		end
		machine.axis("slew.spin"):set(0, 0)
		kule.pay = kule_acisi()
		sure += dt
		return
	end
	local acik = machine.occupied() and machine.lever("dig") > 0.5
	kalan = if acik then TEMIZLE else math.max(0, kalan - dt)
	kule_yurut(if machine.occupied() then KULE_HIZ * machine.lever("slew") else 0, dt)
	yurut(cark, if acik then CARK_HIZ else 0, dt)
	for _, h in hatlar do
		hat_yurut(h, if kalan > 0 and machine.occupied() then KRANK_HIZ else 0, dt)
	end
end

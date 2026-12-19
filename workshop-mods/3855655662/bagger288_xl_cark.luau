-- XL: buyut.py bagger288_cark.luau'dan yazar, elle degistirme
-- Kuleyi, carki ve iki tasima hattini dondurur. Kule uc halka menteseli pistonlarla, cark ve hatlar siniri olmayan "set" eksenleriyle doner.
-- Istek, olculen aciya HIC baglanmaz: eski surumde kayittan donen cark aciyi iki kez topluyor ve tam gucle kaciyordu.
-- Oyunun eksende tuttugu sabit kayma ("pay") makine dururken olculur; eksen GERI dereceden cok geride kalirsa istek bekler.
local CARK_HIZ = 30        -- derece/sn (agizda 1,2 m/sn)
local CARK_KALKIS = 16     -- derece/sn2
local CARK_GERI = 10       -- derece
local KULE_HIZ = 8         -- derece/sn: tam tur 45 sn; uc halkayla her yone ~1,4 tur (ayar.toml rate_deg ile ayni)
local KULE_KALKIS = 5      -- derece/sn2
local KULE_FREN = 10       -- derece/sn2: birakinca ya da ters yone basinca yavaslama
local YAVAS_SURE = 5       -- sn: kacistan sonra kule yuze bu kadar sure yavas doner
local YAVAS_PAY = 0.15      -- kule hizinin payi: 1,2 derece/sn
local KRANK_HIZ = 525      -- derece/sn: bant saniyede ~2,1 m (surum 38: +%25, kovadan gelen toprak onde birikiyordu)
local KRANK_KALKIS = 350
local KRANK_GERI = 20
local SICRAMA = 1          -- m: arac bir adimda bundan cok yer degistirirse yeniden dogmustur, acilar sifirdan olculur
local TEMIZLE = 30         -- sn: cark durunca bantlar bu kadar daha akar, ustleri bosalir
local OLC = 0.5            -- sn: basta payin olculdugu sure
local TAKIL = 1            -- sn: cark bu kadar dayanip kalirsa kendini kurtarmak icin geri doner
local KAC_SURE = 2         -- sn: geri donusun suresi
local KAC_HIZ = 15         -- derece/sn: geri donusun en cok hizi
local KAC_IVME = 30        -- derece/sn2: geri donus yavasca hizlanir ve yavaslar. Surum 33'e kadar cark birden 30 derece/sn
                           -- ters donuyor, bir saniye sonra birden ileri donuyordu: makine sarsiliyor, bantlardaki malzeme dokuluyordu
local KOL_YUMUSAK = 0.4    -- sn: kol pistonu kacista bu surede acilir ve kapanir
local SERBEST = 3          -- sn: cark bu kadar takilmadan donerse deneme sayisi sifirlanir
local HATA_EN = 20
-- Surum 27, asiri yuk korumasi (gercek kepceli ekskavatorlerdeki gibi): cark sikisinca kule durur; cark geri donerken kule yuzden
-- KULE_KACIS payi kadar hizla geri doner, kol KOL_KACIS payiyla kalkar. Surum 26'ya kadar kule itmeye devam ediyor, cark yigina gomulup kaliyordu.
local KULE_KACIS = 0.5     -- kule hizinin (KULE_HIZ) payi
local KOL_KACIS = 0.5      -- kol pistonunun hizinin payi: 1,5 derece/sn, bir geri donuste kol ucu ~0,3 m kalkar         -- bundan cok hata olursa betik gercekten durur

local function sar(a)
	return (a + 180) % 360 - 180
end

-- "alt" govdesinin "ust" govdesine gore acisi: arti = on taraf yukari
local function aci(u, alt)
	local on = alt:forward()
	return math.deg(math.atan2(vector.dot(on, u:up()), vector.dot(on, u:forward())))
end

-- kulenin alt govdeye gore donusu: arti = sola
local SASI = machine.body("undercarriage")
local KULE_HALKA = { "kule1", "kule2", "kule3" }
local KULE_RAM = { machine.ram("kule1_ram"), machine.ram("kule2_ram"), machine.ram("kule3_ram") }
local KULE_DUR = 168       -- derece: bir halka buraya gelince surme sirasi bir sonrakine gecer

local function eksen(ad, ust, alt, yon, kalkis, geri)
	return { eksen = machine.axis(ad), ust = machine.body(ust), alt = machine.body(alt), yon = yon, kalkis = kalkis, geri = geri, hiz = 0, hedef = 0, pay = 0,
		takili = 0, kac = 0, deneme = 0, serbest = 0 }
end

-- @KOLLAR@ toml_yaz.py olculer.py'den yazar, elle degistirme
local KRANK_R, KIZAK_HIZ = 0.39, 5.2
-- @KOLLAR_SON@

local cark = eksen("wheel.spin", "boom", "wheel", 1, CARK_KALKIS, CARK_GERI)
-- Tirmik iki kizakta: ust govdeye boyuna (z) kizak, ona dikey (y) kizak, ona tirmik. Faz f'de tirmik a dinlenmeye gore (z, y) =
-- R(-sin f, 1 - cos f), b'ninki R(sin f, cos f - 1); tirmik donmez, hep banda paralel. Kizaklar pompali pistonla surulur: konumlari oyunun
-- her oyuncuya gonderdigi durumdur. Surum 23'e kadar krank, 24'un ilk halinde kollar "set" ekseniyle donuyordu; izleyen oyunda set eksen
-- hep 0'da durdugundan baska oyuncu surerken tirmiklar savruluyor, toprak saciliyordu.
local KIZAK_P = 20         -- 1/sn: istenen yerden sapmayi duzeltme kazanci
local function tirmik(ust, ad, s)
	local r = ust .. "_rake_" .. ad
	return { s = s, govde = machine.body(r), z = machine.ram(r .. "_z_ram"), y = machine.ram(r .. "_ram"), jz = r .. "_z", jy = r }
end
local function hat(ust)
	local h = { krank = { hiz = 0, hedef = 0, kalkis = KRANK_KALKIS, geri = KRANK_GERI } }
	h.a, h.b = tirmik(ust, "a", 1), tirmik(ust, "b", -1)
	h.tirmik = { h.a, h.b }
	return h
end
local hatlar = { hat("boom"), hat("tail") }
local hepsi = { cark }
for i, h in hatlar do
	h.sira = i - 1
end

-- olculen faz: tirmik a'nin kizaklarindan
local function olculen_faz(h)
	local dz, dy = machine.joint(h.a.jz), machine.joint(h.a.jy)
	return math.deg(math.atan2(-dz, KRANK_R - dy))
end

-- kizagi istenen yere ve hiza surer
local function sur(ram, eklem, yer, hiz)
	ram:ask(math.clamp((hiz + KIZAK_P * (yer - machine.joint(eklem))) / KIZAK_HIZ, -1, 1), 1)
end

local tik = 0
local sure, kalan = 0, 0
local kule = { hiz = 0, yon = 0, kacis = false, yavas = 0 }
local KOL_RAM = machine.ram("boom_ram")
-- Surum 27, otomatik kazi derinligi: oyuncu "Hold grade" ile tutunca kol pistonu cark dibini tutulan yuzeyde tutar.
-- Kol kumandasina dokununca birakir. Cark sikisip geri cekilirken koruma onceliklidir.
local TESVIYE = machine.grade("hold")
local TESVIYE_K = 1.5      -- metre sapma basina kol pistonu hiz payi

-- Kule uc halka menteseyle doner; pompali pistonlar hizla istenir, aci hedefi yok. Bir yere dayaninca piston durur, istek
-- birikmez; birakinca hemen durur. Surum 35'e kadar "set" ekseni ve pompasiz tutma pistonuyla donuyordu: dayaninca istek
-- birikiyor, kule takiliyor ve silkiniyordu, arkadasin ekraninda da kule hep ayni yerde gorunuyordu (README 395).
local function kule_yurut(istenen, dt)
	if kule.hiz == 0 and istenen == 0 then
		return          -- pistonlar sorulmayinca yerinde tutar
	end
	local ivme = if istenen * kule.hiz < 0 or istenen == 0 then KULE_FREN else KULE_KALKIS
	kule.hiz += math.clamp(istenen - kule.hiz, -ivme * dt, ivme * dt)
	if math.abs(kule.hiz) < 0.05 and istenen == 0 then
		kule.hiz = 0
	end
	local surulen = 0
	if kule.hiz > 0 then
		for i, n in KULE_HALKA do
			if machine.joint(n) < KULE_DUR then
				surulen = i
				break
			end
		end
	elseif kule.hiz < 0 then
		for i, n in KULE_HALKA do
			if machine.joint(n) > -KULE_DUR then
				surulen = i
				break
			end
		end
	end
	for i, r in KULE_RAM do
		r:ask(if i == surulen then math.clamp(kule.hiz / KULE_HIZ, -1, 1) else 0, 1)
	end
	if kule.hiz ~= 0 and not kule.kacis then
		kule.yon = if kule.hiz > 0 then 1 else -1          -- son donus yonu: cark sikisinca buna ters kacilir
	end
end

-- Cark: takilip TAKIL saniye dayanirsa biraz geri doner, sonra yeniden dener (tas ya da sert toprak disin altindan ciksin).
-- Iki denemede de kurtulamazsa eksen kalici kaymis olabilir: o zaman pay geri donusun sonunda yeniden olculur.
local function yurut(e, istenen, dt)
	local a = aci(e.ust, e.alt)
	if e.hiz == 0 and e.kac <= 0 then
		e.pay = sar(a - e.hedef)
	end
	if istenen == 0 then
		e.kac, e.takili, e.deneme = 0, 0, 0
		if e.hiz == 0 then
			e.eksen:set(e.hedef, 0)
			return
		end
	end
	if e.kac > 0 then
		e.kac -= dt
		local h = math.min(KAC_HIZ, KAC_IVME * (KAC_SURE - e.kac), KAC_IVME * math.max(0, e.kac))
		e.hedef = sar(e.hedef - h * dt * e.yon)
		e.eksen:set(e.hedef, -h * e.yon)
		return          -- pay olculmez: tutma pistonunun esnemesi paya katilmasin (kule ile ayni ders)
	end
	e.hiz += math.clamp(istenen - e.hiz, -e.kalkis * dt, e.kalkis * dt)
	local geri = sar(e.hedef + e.pay - a) * e.yon
	if geri > e.geri then
		e.eksen:set(e.hedef, 0)          -- takildi: bekle, kendi gucuyle itsin
		e.takili += dt
		e.serbest = 0
		if e.takili > TAKIL and istenen ~= 0 then
			e.takili, e.kac, e.hiz = 0, KAC_SURE, 0.01
			e.deneme += 1
		end
		return
	end
	e.serbest += dt
	e.takili = math.max(0, e.takili - dt)
	if e.serbest > SERBEST then
		e.takili, e.deneme = 0, 0
	end
	e.hedef = sar(e.hedef + e.hiz * dt * e.yon)
	e.eksen:set(e.hedef, e.hiz * e.yon)
end

-- Tasima hatti: sanal krank (faz) doner, iki tirmik onun cemberini cizer, hep banda paralel kalir. Butun istekler yalniz ISTENEN fazdan
-- cikar, olculen aciya baglanmaz: baglandiginda (surum 8-11) arka bandin ucuna kamyon dayanip cekilince krank sonsuza dek titriyordu.
-- Pompasiz tutma pistonu yuk kalkinca yerine geri yaylanir; bu yuzden "pay" surekli duzeltilmez. Ama baska oyuncu araci devralinca ya da
-- arac yeniden dogunca eski pay yanlis kalir: surum 20'ye kadar krank "takildi" saniliyor, bant hic donmuyordu. Simdi bant kalkarken
-- ve uzun sure beklerse bir kez yeniden olculur.
local function hat_yurut(h, istenen, dt)
	local k = h.krank
	if k.hiz == 0 and istenen == 0 then
		return          -- duruyor: pistonlar sorulmadikca yerinde tutar
	end
	k.hiz += math.clamp(istenen - k.hiz, -k.kalkis * dt, k.kalkis * dt)
	local hiz = k.hiz
	if tik % 2 == h.sira then          -- iki hat sirayla olculur: her adimda biri
		h.geride = sar(k.hedef - olculen_faz(h)) > k.geri
	end
	if h.geride then
		hiz = 0          -- takildi ya da motor durdu: istek bekler, piston kendi gucuyle iter
	end
	k.hedef = sar(k.hedef + hiz * dt)
	local f, w = math.rad(k.hedef), math.rad(hiz)
	for _, t in h.tirmik do
		local s = t.s
		sur(t.z, t.jz, -s * KRANK_R * math.sin(f), -s * KRANK_R * math.cos(f) * w)
		sur(t.y, t.jy, s * KRANK_R * (1 - math.cos(f)), s * KRANK_R * math.sin(f) * w)
	end
end

local yer = nil
local function calis(dt)
	tik += 1
	local simdi = SASI:position()
	if yer and vector.magnitude(simdi - yer) > SICRAMA then          -- yeniden dogdu: oyun butun eksenleri sifira aldi
		sure, kalan = 0, 0
		kule.hiz, kule.yon = 0, 0
		for _, e in hepsi do
			e.hiz, e.hedef, e.takili, e.kac, e.deneme, e.serbest = 0, 0, 0, 0, 0, 0
		end
		for _, h in hatlar do
			h.krank.hiz, h.krank.hedef, h.geride = 0, 0, false
		end
	end
	yer = simdi
	if sure < OLC then
		for _, e in hepsi do
			if sure == 0 then
				e.hedef = 0          -- okudugu mentese ("sabit") hep 0
			end
			e.eksen:set(e.hedef, 0)
			e.pay = sar(aci(e.ust, e.alt) - e.hedef)
		end
		sure += dt
		return
	end
	local acik = machine.occupied() and machine.lever("dig") > 0.5
	kalan = if acik then TEMIZLE else math.max(0, kalan - dt)
	local don = if machine.occupied() then KULE_HIZ * machine.lever("slew") else 0
	-- hicbir sey donmuyor ve istenmiyorsa hesap yok: oyun betige saniyede sinirli sure taniyor, asan betik arac yeniden gelene dek durur
	if not acik and kalan <= 0 and don == 0 and not TESVIYE:engaged() and cark.hiz == 0 and kule.hiz == 0 and hatlar[1].krank.hiz == 0 and hatlar[2].krank.hiz == 0 and tik % 15 ~= 0 then
		return
	end
	kule.kacis = acik and cark.kac > 0          -- kacarken son yon degismez, yoksa kule ileri geri sallanir
	if kule.kacis then          -- cark geri donuyor: yuzden kac, kolu kaldir
		don = -KULE_HIZ * KULE_KACIS * kule.yon
		KOL_RAM:ask(KOL_KACIS * math.min(1, (KAC_SURE - cark.kac) / KOL_YUMUSAK, cark.kac / KOL_YUMUSAK), 1)
	elseif acik and cark.takili > 0 and don * kule.yon > 0 then          -- cark sikisti: kule yuze dogru itmez
		don = 0
	end
	-- kacistan sonra kule yuze YAVAS doner: surum 34'e kadar tam hizla geri gelip yuze carpiyor, makine silkiniyordu
	if kule.kacis then
		kule.yavas = YAVAS_SURE
	elseif kule.yavas > 0 then
		kule.yavas -= dt
		if don * kule.yon > 0 then
			don = math.clamp(don, -KULE_HIZ * YAVAS_PAY, KULE_HIZ * YAVAS_PAY)
		end
	end
	if TESVIYE:engaged() then
		if math.abs(machine.lever("boom")) > 0.1 then
			TESVIYE:let_go()
		elseif not kule.kacis then
			KOL_RAM:ask(math.clamp(TESVIYE_K * TESVIYE:error(), -1, 1), 1)
		end
	end
	kule_yurut(don, dt)
	yurut(cark, if acik then CARK_HIZ else 0, dt)
	for _, h in hatlar do
		hat_yurut(h, if kalan > 0 and machine.occupied() then KRANK_HIZ else 0, dt)
	end
end

-- Yakalanmayan tek bir hata betigi kalici durdurur: cark, kule ve bantlar arac silinip yeniden getirilene dek kilitlenir.
-- Burada hata gunluge yazilir, hareket sifirdan baslar ve betik surer.
local hata = 0
function step(dt)
	local ok, neden = pcall(calis, dt)
	if ok then
		return
	end
	hata += 1
	if hata > HATA_EN then
		error(neden)
	end
	print("bagger288_cark hata " .. hata .. ": " .. tostring(neden))
	cark.hiz, cark.kac, kule.hiz = 0, 0, 0
	for _, h in hatlar do
		h.krank.hiz = 0
	end
end

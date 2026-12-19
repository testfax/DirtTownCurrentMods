-- Disaridan gorunen hareketler: tasima bantlari, kol silindirleri, ve kova sesi. Yalniz goruntu ve ses,
-- surusu ve kaziyi etkilemez. XL (buyut.py yazar, elle degistirme); XL kopyasini buyut.py yazar. denetle_bagger.py karsilastirir.
local KAYMA = 13            -- gorunmez kolun boyu, m
local UST_Y, UST_Z = -0.676, 3.38       -- ust silindir pimi, kol mentesesine gore
local ALT_Y, ALT_Z = -1.625, 0.026      -- alt silindir pimi, kol mentesesine gore
local SIL_ACI = 15.799      -- silindirin dinlenme egimi, derece

local DIS_ARA = 0.845        -- tasima bandindaki citalarin araligi, m
local BANT_TUR = 1.56        -- krankin bir turunda bandin yolu, m
local TAMBUR_R = 0.2041

local kova, kova_aci = nil, nil

local function dondur(ad, aci)
	machine.part(ad):turn(aci)
end

-- ic ice iki ters donus = duz kayma: kol aci kadar doner, ucundaki bant ayni aciyla geri doner
local function kaydir(ad, x, parca)
	local a = math.deg(math.asin(x / KAYMA))
	dondur("kayar_" .. ad, a)
	dondur((parca or "palet_") .. ad, -a)
end

-- palet pabuclari ve makaralari oyunun rig dosyasi (bagger288_rig.toml) dondurur

local function silindirler()
	local kol = machine.joint("boom_lift")
	local s, c = math.sin(math.rad(kol)), math.cos(math.rad(kol))
	local y, z = UST_Y * c + UST_Z * s, UST_Z * c - UST_Y * s
	local egim = math.deg(math.atan2(y - ALT_Y, z - ALT_Z)) - SIL_ACI
	dondur("silindir_govde_l", -egim)
	dondur("silindir_govde_r", -egim)
	dondur("silindir_mil_l", kol - egim)
	dondur("silindir_mil_r", kol - egim)
end

local function aci(ust, alt)
	local u, on = machine.body(ust), machine.body(alt):forward()
	return math.deg(math.atan2(vector.dot(on, u:up()), vector.dot(on, u:forward())))
end

-- @KOLLAR@ toml_yaz.py olculer.py'den yazar, elle degistirme
local KRANK_R, KIZAK_HIZ = 0.3, 4
-- @KOLLAR_SON@

-- tirmiklarin fazi: tirmik a'nin kizaklarindan (adim betigindeki olculen_faz ile ayni)
local function faz(ust)
	local dz, dy = machine.joint(ust .. "_rake_a_z"), machine.joint(ust .. "_rake_a")
	return math.deg(math.atan2(-dz, KRANK_R - dy))
end

-- tasima bandi (surum 45): tirmiklardan bagimsiz, sabit hizla akar. Tirmiklar yalniz "calisiyor mu, hangi yone" sorusuna
-- cevap verir; bant YUMUSAK sn'de hizlanip yavaslar. Siyah bant sabittir, yalniz citalar kayar. Yalniz goruntu.
local YUMUSAK = 0.6         -- sn: kalkis ve durus
local BANT_V = 525 / 360 * BANT_TUR    -- m/sn: krank tam hizdayken bandin hizi
local bant = { b = { ust = "boom", yol = 0, tam = 0, hiz = 0, olcu = 0, acik = 0, yon = 0 }, t = { ust = "tail", yol = 0, tam = 0, hiz = 0, olcu = 0, acik = 0, yon = 0 } }
local function tasima(ad, b, dt)
	local a = faz(b.ust)
	local d = if b.eski then (a - b.eski + 180) % 360 - 180 else 0
	b.eski = a
	b.acik += d
	if dt <= 0 then
		return
	end
	local v = b.acik / 360 * BANT_TUR / dt     -- m/sn, tirmiklarin bu karedeki hizi (titrek)
	b.acik = 0
	b.olcu += (v - b.olcu) * (1 - math.exp(-dt / 0.3))
	local o = math.abs(b.olcu)
	if o > BANT_V * 0.3 then
		b.yon = math.sign(b.olcu)
	elseif o < BANT_V * 0.1 then
		b.yon = 0
	end
	b.hiz += (b.yon * BANT_V - b.hiz) * (1 - math.exp(-dt / YUMUSAK))
	local y = b.hiz * dt
	b.yol = (b.yol + y) % DIS_ARA
	b.tam = (b.tam - math.deg(y / TAMBUR_R)) % 360
	local x = b.yol
	if x > DIS_ARA / 2 then
		x = x - DIS_ARA
	end
	kaydir(ad .. "_ust", -x, "bant_")
	kaydir(ad .. "_alt", x, "bant_")
	dondur("tambur_" .. ad .. "_on", b.tam)
	dondur("tambur_" .. ad .. "_arka", b.tam)
end

-- cark 45 derece dondukce bir kova bosalir: kova sesi
local function cark_sesi(dt)
	local a = aci("boom", "wheel")
	local n = math.floor((a + 22.5) / 45) % 8
	if kova ~= nil and dt > 0 then
		local hiz = math.abs((a - kova_aci + 180) % 360 - 180) / dt
		if n ~= kova and hiz > 6 then
			machine.voice("kova"):hit(math.clamp(hiz / 20, 0.3, 1))
		end
	end
	kova, kova_aci = n, a
end

function render(dt)
	silindirler()
	tasima("b", bant.b, dt)
	tasima("t", bant.t, dt)
	cark_sesi(dt)
end

-- Disaridan gorunen hareketler: palet bantlari, makaralar, tasima bantlari, kol silindirleri, ve kova sesi. Yalniz goruntu ve ses,
-- surusu ve kaziyi etkilemez. Sayilar olculer.py ile ayni; denetle_bagger.py karsilastirir.
local PABUC = 0.364286      -- pabuc adimi, m: bant deseni bu kadar yolda basa sarar
local KAYMA = 10            -- gorunmez kolun boyu, m
local BANT_R = 0.465        -- uc yayin hesap yaricapi
local UC_R = 0.465
local MAKARA_R = 0.21
local UST_Y, UST_Z = -0.52, 2.6       -- ust silindir pimi, kol mentesesine gore
local ALT_Y, ALT_Z = -1.25, 0.02      -- alt silindir pimi, kol mentesesine gore
local SIL_ACI = 15.799      -- silindirin dinlenme egimi, derece

local DIS_ARA = 0.65        -- tasima bandindaki citalarin araligi, m
local BANT_TUR = 1.2        -- krankin bir turunda bandin yolu, m
local TAMBUR_R = 0.157

local yol = { l = 0, r = 0 }
local makara = { l = 0, r = 0 }
local uc = { l = 0, r = 0 }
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

local function palet(yan, v, dt)
	local d = v * dt
	yol[yan] = (yol[yan] + d) % PABUC
	makara[yan] = (makara[yan] + math.deg(d / MAKARA_R)) % 360
	uc[yan] = (uc[yan] + math.deg(d / UC_R)) % 360
	local x = yol[yan]
	if x > PABUC / 2 then
		x = x - PABUC
	end
	kaydir(yan .. "_ust", x)
	kaydir(yan .. "_alt", -x)
	local a = math.deg(yol[yan] / BANT_R)
	dondur("palet_" .. yan .. "_on", a)
	dondur("palet_" .. yan .. "_arka", a)
	for i = 0, 6 do
		if i == 0 or i == 6 then
			dondur("makara_" .. yan .. "_" .. i, uc[yan])
		else
			dondur("makara_" .. yan .. "_" .. i, makara[yan])
		end
	end
end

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

-- tasima bandi: topragi iten krankin gercek donusuyle akar
local bant = { b = { ust = "boom", alt = "boom_crank", yol = 0 }, t = { ust = "tail", alt = "tail_crank", yol = 0 } }
local function tasima(ad, b)
	local a = aci(b.ust, b.alt)
	local d = if b.eski then (b.eski - a + 180) % 360 - 180 else 0
	b.eski = a
	b.yol = (b.yol + d / 360 * BANT_TUR) % (DIS_ARA * 100)
	local x = b.yol % DIS_ARA
	if x > DIS_ARA / 2 then
		x = x - DIS_ARA
	end
	kaydir(ad .. "_ust", -x, "bant_")
	kaydir(ad .. "_alt", x, "bant_")
	local t = -math.deg(b.yol / TAMBUR_R) % 360
	dondur("tambur_" .. ad .. "_on", t)
	dondur("tambur_" .. ad .. "_arka", t)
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
	local sol, sag = machine.track_speed()
	palet("l", sol, dt)
	palet("r", sag, dt)
	silindirler()
	tasima("b", bant.b)
	tasima("t", bant.t)
	cark_sesi(dt)
end

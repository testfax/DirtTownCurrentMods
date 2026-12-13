-- Liebherr R 9350 : montee en pression douce des quatre verins (rotation, fleche, bras, godet).
-- Dans le format 2 le verin suit la commande a pleine vitesse des qu'on appuie. La pelle d'origine adoucit ses leviers
-- ([keys.arm] ramp_s 0,5 a la montee, release_s 0,25 au relachement, et pump_s 0,5 de l'ancien R9350) : ce script
-- limite la vitesse a laquelle la commande peut monter ou retomber, puis la donne au verin a la place de la touche.

local rams = {
	{ ram = machine.ram("slew_ram"), lever = "swing", v = 0 },
	{ ram = machine.ram("boom_ram"), lever = "boom", v = 0 },
	{ ram = machine.ram("stick_ram"), lever = "stick", v = 0 },
	{ ram = machine.ram("bucket_ram"), lever = "bucket", v = 0 },
}

function step(dt)
	for _, r in ipairs(rams) do
		local want = machine.lever(r.lever)
		local v = r.v
		-- a l'arret, en sens inverse ou en baisse : on retombe vite ; sinon on monte doucement
		local rate = 1 / tune.ramp_s
		if want == 0 or want * v < 0 or math.abs(want) < math.abs(v) then
			rate = 1 / tune.release_s
		end
		local d = want - v
		local move = rate * dt
		if d > move then
			v = v + move
		elseif d < -move then
			v = v - move
		else
			v = want
		end
		r.v = v
		r.ram:ask(v)
	end
end

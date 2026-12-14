-- 627F scraper step script: grade hold on the bowl.
-- While the hold is on, the bowl ram is driven by the edge's height error.
-- A positive ask raises the bowl, the same as the I key.
-- When the hold is off the ram is left alone, so K / I work as normal.
local bowl = machine.ram("bowl_ram")
local hold = machine.grade("grade")

local GAIN = 8      -- full speed at about 12 cm off grade
local RELEASE = 0.1 -- moving the bowl lever this far drops the hold

function step(dt: number)
	if hold:engaged() and math.abs(machine.lever("lift")) > RELEASE then
		hold:let_go()
	end
	if hold:engaged() then
		bowl:ask(math.clamp(hold:error() * GAIN, -1, 1), 1)
	end
end

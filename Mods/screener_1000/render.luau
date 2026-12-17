-- Each short rubber splice circulates around a closed path.
-- The two invisible links position its centre. Only the splice has geometry.
-- All three turns have a local _axis marker along that section's drum shaft.
local beds = machine.part("screen_beds")
local left = machine.part("ecc_left")
local right = machine.part("ecc_right")
local routes = {}
local pi = math.pi
local function pose(line, s)
    local length, r, half = line.length, line.radius, line.half
    local y, z, turn = r, s, 0
    if s >= 2*length + half then
        turn = pi + (s - 2*length - half)/r
        y, z = r*math.cos(turn), r*math.sin(turn)
    elseif s >= length + half then
        y, z, turn = -r, 2*length + half - s, pi
    elseif s >= length then
        turn = (s - length)/r
        y, z = r*math.cos(turn), length + r*math.sin(turn)
    end
    local rise, run = y + length*0.31, z - length*0.5
    local bearing = math.atan(run/rise)
    local spread = math.acos(math.min(1, math.sqrt(rise*rise + run*run)/(length*0.72)))
    return math.deg(bearing-spread), math.deg(2*spread), math.deg(turn-bearing-spread)
end

local runningRadius = {feed=0.13025, main=0.11425, finish=0.11425, soil=0.10725, soil_end=0.10725}
local function route(name, length, radius, count)
    local lap = 2*length + 2*pi*radius
    local line = {length=length, radius=radius, half=pi*radius, lap=lap, travel=0, pieces={}}
    for k=1,count do
        local distance = (k-1+0.37)*lap/count
        local key = name.."_"..k
        local a, b, c = pose(line, distance)
        line.pieces[k] = {
            start=distance, a=a, b=b, c=c,
            root=machine.part(key.."_root"),
            link=machine.part(key.."_link"),
            rib=machine.part(key.."_rib")
        }
    end
    line.motor = machine.part("motor_"..name)
    line.radiusM = runningRadius[name]
    line.phase = 0
    table.insert(routes, line)
end
route("feed", 6.076973, 0.13025, 8)
route("main", 3.21, 0.11425, 5)
route("finish", 2.635, 0.11425, 4)
route("soil", 3.395, 0.10725, 6)
route("soil_end", 2.155, 0.10725, 5)

-- The drive supplies both track speeds to the native track voice.
-- The one scripted impact voice belongs to the screen only.
local diesel = machine.voice("diesel")
local shaker = machine.voice("shaker")
local shakeTime = 1.88
local function sound(advance, rate)
    local demand = (machine.drive_load() or 0) + 0.16*rate
    diesel:load(math.min(1, math.max(0, demand)))
    if rate > 0.01 then
        shakeTime = shakeTime + 6.5*advance
        if shakeTime >= 2 then
            shakeTime = shakeTime % 2
            shaker:hit(0.82*rate)
        end
    else
        shakeTime = 1.88
    end
end

local rate, shaft = 0, 0
local engaged = false
function render(dt)
    local selector = machine.joint("selector_pin") or 0
    if selector > 36 then engaged = true end
    if selector < 24 then engaged = false end
    local elapsed = math.max(0, math.min(0.1, dt))
    local previous = rate
    if engaged then
        rate = math.min(1, rate + elapsed/0.85)
    else
        rate = math.max(0, rate - elapsed/1.2)
    end
    local advance = 0.5*(previous+rate)*elapsed
    shaft = (shaft + 360*6.5*advance) % 360
    left:turn(shaft)
    right:turn(shaft)
    beds:turn(0.26*rate*math.sin(math.rad(shaft)))
    for _, line in ipairs(routes) do
        local stroke = 1.5*advance
        line.travel = (line.travel + stroke) % line.lap
        line.phase = (line.phase + math.deg(stroke/line.radiusM)) % 360
        line.motor:turn(line.phase)
        for _, p in ipairs(line.pieces) do
            local a, b, c = pose(line, (p.start + line.travel) % line.lap)
            p.root:turn(a-p.a)
            p.link:turn(b-p.b)
            p.rib:turn((c-p.c+180)%360-180)
        end
    end
    sound(advance, rate)
end

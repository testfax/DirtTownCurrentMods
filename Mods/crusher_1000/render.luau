-- Crusher-1000. Each short rubber splice circulates around a closed path.
-- The two invisible links position its centre. Only the splice has geometry.
-- All three turns have a local _axis marker along that section's drum shaft.
local pitman = machine.part("pitman")
local left = machine.part("flywheel_l")
local right = machine.part("flywheel_r")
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

local runningRadius = {feed=0.13025, main=0.11425, finish=0.11425}
local function route(name, length, radius, count)
    local lap = 2*length + 2*pi*radius
    local line = {speed=name=="feed" and 0.65 or 1.50, length=length, radius=radius, half=pi*radius, lap=lap, travel=0, pieces={}}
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

-- The drive supplies both track speeds to the native track voice.
-- The one scripted impact voice belongs to the jaw only.
local diesel = machine.voice("diesel")
local jaw = machine.voice("jaw")
local shakeTime = 1.88
local function sound(advance, rate)
    local demand = (machine.drive_load() or 0) + 0.16*rate
    diesel:load(math.min(1, math.max(0, demand)))
    if rate > 0.01 then
        shakeTime = shakeTime + (280/60)*advance
        if shakeTime >= 2 then
            shakeTime = shakeTime % 2
            jaw:hit(0.82*rate)
        end
    else
        shakeTime = 1.88
    end
end

-- Adjacent sections carry a single bed of broken stone.
-- The controller alone owns all measured transfers.
-- Render only reads per-machine, recent pose samples. Unused sizes park
-- under the opaque power cover, well below the belt.
local stones, soles = {}, {0.102,0.147,0.177,0.212}
for i=1,9 do
    local carrier = {sizes={}}
    for j=1,4 do
        local id = "ore"..i.."_"..j
        carrier.sizes[j] = {base=machine.part(id.."_base"),
            arm=machine.part(id.."_arm"),stone=machine.part(id.."_stone")}
    end
    stones[i] = carrier
end
local function solveStone(y,z)
    local h,d = y-0.74,z+2.15
    local a = math.atan(d/h)
    local b = math.acos(math.min(1,math.sqrt(h*h+d*d)/6.40))
    return math.deg(a-b), math.deg(2*b)
end
local parkA,parkB = solveStone(1.82,-1.405)
local function park(row)
    if row.active then
        row.active.base:turn(0)
        row.active.arm:turn(0)
        row.active.stone:turn(0)
        row.active = nil
    end
end
local function moveStone(row,size,t)
    -- Carry the full width of each row without rolling the fragments
    -- through the apron, then let it pitch into the moving jaw.
    local y,z,spin = 0,0,0
    local height = soles[size]
    if t < 6.60 then
        local d = 0.65*(6.60-t)
        y = 3.996384-d*0.388351+height*0.921511
        z = -0.377476-d*0.921511-height*0.388351
        spin = -22.852
    elseif t < 7.60 then
        local a = (t-6.60)/1.00
        local b = math.min(1,a*3)
        spin = -22.852+39.482*b
        local radians = math.rad(spin)
        y = 3.996384-0.295304*a+height*math.cos(radians)
        z = -0.377476+0.983772*a+height*math.sin(radians)
    else
        -- Roll over the lip, fall against the teeth and let the jaw
        -- draw the last part down in two bites. Retain the chipped face.
        local a = math.min(1,(t-7.60)/1.00)
        local drop = math.min(1,a/0.40)
        local bite = math.max(0,(a-0.40)/0.60)
        local draw = bite-math.sin(4*pi*bite)/(4*pi)
        local tilt = math.rad(16.63)
        y = 3.70108+height*math.cos(tilt)-0.095*drop-0.305*drop*drop-0.64*draw
        local lip = 0.606296+height*math.sin(tilt)
        z = lip+(1.038-lip)*(drop*1.28-0.28*drop*drop)+0.076*draw
        spin = 16.63+34*drop+13*draw
    end
    local item = row.sizes[size]
    if row.active ~= item then park(row) end
    local a,b = solveStone(y,z)
    a,b = a-parkA,b-parkB
    item.base:turn(a)
    item.arm:turn(b)
    item.stone:turn(spin-a-b)
    row.active = item
end
local viewSlot, viewTick, viewFailed = nil,nil,false
local function showStones()
    local tick = world.tick()
    if tick == viewTick then return end
    viewTick = tick
    if not viewSlot then
        if crusher_rocks.session() ~= 0 then return end
        local p = machine.body("frame"):position()
        local entry,dist = world.nearest(p,"crusher1000")
        if not entry or not dist or dist > 3 then return end
        local name,prefix = entry.name,"s"
        if string.sub(name,1,10) == "delivered_" then
            name,prefix = string.sub(name,11),"d"
        end
        local id = string.match(name,"^crusher1000_(%d+)$")
        if not id and name ~= "crusher1000" then return end
        viewSlot = crusher_rocks.open("c1v"..prefix..(id or "x"))
        if not viewSlot then return end
    end
    local note = crusher_rocks.stash(viewSlot) or ""
    local stamp = tonumber(string.match(note,"^V1|(%d+)|") or "-100")
    if math.abs(tick-stamp) > 6 then note = "" end
    for i,row in ipairs(stones) do
        local band,age = string.match(note,"|"..i..",([1-4]),(%d+)|")
        if age then moveStone(row,tonumber(band),tonumber(age)/1000)
        else park(row) end
    end
end
local function rockDisplay(enabled)
    if viewFailed or not (enabled or viewSlot) then return end
    if type(crusher_rocks) ~= "table" or type(world) ~= "table" then return end
    local ok,reason = pcall(showStones)
    if not ok then
        viewFailed = true
        for _,row in ipairs(stones) do park(row) end
        print("C1000 rock display unavailable "..tostring(reason))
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
    shaft = (shaft + 360*(280/60)*advance) % 360
    left:turn(shaft)
    right:turn(shaft)
    pitman:turn(1.6*rate*math.sin(math.rad(shaft)))
    for _, line in ipairs(routes) do
        local stroke = line.speed*advance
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
    rockDisplay(engaged)
    sound(advance, rate)
end

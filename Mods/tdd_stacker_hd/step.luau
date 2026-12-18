-- TDD Industries. Private MP test 1. Solo transfer remains in step.
local frame = machine.body("frame")
local feet = {
    {id="fl", label="front left", side=1, endSign=1},
    {id="fr", label="front right", side=-1, endSign=1},
    {id="rl", label="rear left", side=1, endSign=-1},
    {id="rr", label="rear right", side=-1, endSign=-1},
}
local arms = {"nose","race","slew","middle","tip"}
local rams = {}
local function attach(name)
    rams[name] = machine.ram(name .. "_ram")
end
for _, name in ipairs(arms) do attach(name) end
for _, f in ipairs(feet) do
    attach("leg_" .. f.id)
    attach("pad_" .. f.id)
    f.pad = machine.body("pad_" .. f.id)
end
local function angle(name)
    return machine.joint(name .. "_pin") or 0
end
local function limit(x)
    return math.max(-1, math.min(1, x))
end
local function toward(err, scale)
    if math.abs(err) < 0.16 then return 0 end
    return limit(err * scale)
end
-- Some versions expose a non-boolean touching result. Preserve uncertainty.
-- Never require a sensor reading to begin lowering the physical outriggers.
local function contact(body)
    local ok, value = pcall(function() return body:touching() end)
    if ok and type(value) == "boolean" then return value end
    return nil
end
local function tilt()
    return -frame:right().y, frame:forward().y
end
local surveyFeasible = false
local legMode, selected, elapsed, quiet = nil, 1, 0, 0
local leverWarning = false
local function rawLever(name)
    local ok, value = pcall(machine.lever, name)
    if ok and type(value) == "number" then return limit(value) end
    if not leverWarning then
        leverWarning = true
        print("Stacker-HD seat axis reading unavailable for " .. name)
    end
    return 0
end

-- Native layer axes return zero in travel. Arrows are independent.
local parked = false
local function lever(name)
    if name=="nose_height" then
        local arrow = rawLever(name)
        if math.abs(arrow)>0.03 then return arrow end
        return rawLever("left_height")
    end
    if name=="reach" then
        local arrow = rawLever(name)
        if math.abs(arrow)>0.03 then return arrow end
        return rawLever("reach_keys")
    end
    if name=="belt_x" then
        local horizontal = rawLever("belt_x")
        if math.abs(horizontal)>0.03 then return horizontal end
        if parked then return rawLever("steer") end
        return 0
    end
    return rawLever(name)
end

-- Angles are degrees relative to the mesh pose. Rates and stops mirror the
-- native hinges. Keep the command in the joint frame, independent of site grade.
local axes = {
    middle = {lo=0,hi=5.5,rate=0.32,linear=true},
    tip = {lo=0,hi=5.5,rate=0.32,linear=true},
    race = {lo=-92, hi=92, rate=5},
    slew = {lo=-92, hi=92, rate=5},
    nose        = {lo=0, hi=22,  rate=3},
}
local function bound(a, v)
    return math.max(a.lo, math.min(a.hi, v))
end
local function readAxes(dt)
    for _, name in ipairs(arms) do
        local a = axes[name]
        local pos = angle(name)
        local speed = machine.joint_speed(name .. "_pin") or 0
        a.pos = pos
        -- Reject contact spikes and low-pass the rate before applying opposing flow.
        local measured = limit(speed / (2*a.rate)) * (2*a.rate)
        a.speed = (a.speed or 0) + (measured - (a.speed or 0)) * (dt / (0.055 + dt))
        if a.goal == nil then
            a.goal = bound(a, pos)
            a.ask = 0
        end
    end
end
local function manual(a, stick, dt)
    if math.abs(stick) > 0.03 then
        if not a.manual then a.goal = bound(a, a.pos) end
        a.manual = true
        -- A blocked belt may not accumulate a long stroke of pending motion.
        local ahead = 0.32 * a.rate
        local requested = a.goal + stick * a.rate * dt
        a.goal = bound(a, math.max(a.pos-ahead, math.min(a.pos+ahead, requested)))
    elseif a.manual then
        a.manual = false
        a.goal = bound(a, a.pos)
    end
end
local function controlRam(name, dt)
    local a = axes[name]
    local err = a.goal-a.pos
    local flow = limit((4.0*err - 0.32*a.speed) / a.rate)
    if math.abs(err) < (a.linear and 0.002 or 0.055) and math.abs(a.speed) < (a.linear and 0.012 or 0.16) then flow = 0 end
    -- Ramp valve demand over 0.20 s. Release faster when braking or reversing.
    local stepSize = dt * ((flow*a.ask <= 0 or math.abs(flow)<math.abs(a.ask)) and 10 or 5)
    a.ask = a.ask + math.max(-stepSize, math.min(stepSize, flow-a.ask))
    if (a.pos <= a.lo and a.ask < 0) or (a.pos >= a.hi and a.ask > 0) then a.ask = 0 end
    rams[name]:ask(a.ask)
end
local stage = nil
local centring = false
-- The two slew pins are in series. Give them the same manual velocity request.
-- Neutral closes the valves without a spring back to the stick-release angle.
local function swivelValve(name, stick, cap, dt)
    local a = axes[name]
    local target = stick*cap
    if centring then
        -- Only explicit centre uses position feedback. Ease in over the last degrees.
        target = math.max(-cap,math.min(cap,(-a.pos*2.1-a.speed*0.42)/a.rate))
        if math.abs(a.pos)<0.025 and math.abs(a.speed)<0.08 then target = 0 end
    end
    local margin = a.hi-a.pos
    if target<0 then margin = a.pos-a.lo end
    local stop = math.max(0,math.min(1,margin/(a.rate*0.25)))
    target = math.max(-stop,math.min(stop,target))
    -- Pass through neutral on reversal and limit acceleration at long reach.
    if target*a.ask<0 then target = 0 end
    local ramp = 0.30
    if math.abs(target)<math.abs(a.ask) then ramp = 0.12 end
    local delta = dt*cap/ramp
    a.ask = a.ask+math.max(-delta,math.min(delta,target-a.ask))
    if (a.pos<=a.lo and a.ask<0) or (a.pos>=a.hi and a.ask>0) then a.ask=0 end
    rams[name]:ask(a.ask)
end
local function swivel(dt)
    local swing = -lever("belt_x")
    if machine.pressed("centre") then centring = not centring end
    if math.abs(swing)<=0.06 then
        swing = 0
    else
        centring = false
        if swing>0 then swing=(swing-0.06)/0.94 else swing=(swing+0.06)/0.94 end
    end
    if centring and math.abs(axes.race.pos)<0.025 and math.abs(axes.slew.pos)<0.025
        and math.abs(axes.race.speed)<0.08 and math.abs(axes.slew.speed)<0.08 then
        centring = false
    end
    local extra = math.max(0,math.min(11,axes.middle.pos+axes.tip.pos))
    local cap = 0.80/(1+0.60*extra/11)
    swivelValve("race",swing,cap,dt)
    swivelValve("slew",swing,cap,dt)
end

local function conveyors(dt)
    dt = math.min(0.05, math.max(0,dt))
    readAxes(dt)
    local a = axes.nose
    local stick = lever("nose_height")
    if machine.pressed("stow") then
        a.manual = false
        if stage == "raise" or (not stage and a.pos > 1) then
            stage = "lower"
            a.goal = 0
        else
            stage = "raise"
            a.goal = 18
        end
        machine.toast(stage == "raise" and "Raising to 18 degrees" or "Lowering for travel")
    end
    if math.abs(stick) > 0.03 then stage = nil end
    if stage and math.abs(a.pos-a.goal) < 0.1 then stage = nil end
    if not stage then manual(a,stick,dt) end
    local slide = lever("reach")
    manual(axes.middle,slide,dt)
    manual(axes.tip,slide,dt)
    swivel(dt)
    controlRam("nose",dt)
    controlRam("middle",dt)
    controlRam("tip",dt)
end

local transferState, requested = nil, nil
local retryDelay, setupWarning, lastSeat = 0, nil, false
local restoring = true
local slow = nil
-- Metres from the frame origin. Machine +X is left. Use the bodies for
-- orientation only. The hopper follows slew only.
local function offset(p, v, s)
    return {x=p.x+v.x*s, y=p.y+v.y*s, z=p.z+v.z*s}
end
local function localPoint(x,y,z)
    local p = offset(frame:position(), frame:right(), -x)
    return offset(offset(p, frame:up(), y), frame:forward(), z)
end

-- Mesh coordinates use a horizontal bind pose. Both pickup and discharge
-- follow the actual body basis, even on a slope or during height adjustment.
local function path()
    local a = machine.body("nose")
    local along,up = a:forward(),a:up()
    local dir,n = along,up
    -- The new lift pivot is 2.88 m forward of the tail drum.
    local deck = machine.body("slew")
    local pivot = offset(localPoint(0,1.12,0),deck:forward(),1.87)
    local pin = offset(pivot,deck:forward(),-2.88)
    local a1,a2 = machine.joint("middle_pin"),machine.joint("tip_pin")
    if not a1 or not a2 or not (a1>=-0.05 and a1<=5.55 and a2>=-0.05 and a2<=5.55) then
        error("invalid slide reading")
    end
    local drum = offset(pivot,along,8.12+a1+a2)
    -- Start in the hopper. Match the intersection of the level and
    -- lifting belt surfaces used by web() and pose() in render.
    local foot = offset(offset(pin,deck:forward(),1.05),deck:up(),0.151)
    local bend = 0.151*math.tan(math.rad(angle("nose"))*0.5)
    local knee = offset(offset(pivot,deck:forward(),-bend),deck:up(),0.151)
    local outlet = offset(offset(drum,n,0.092),dir,0.141)
    return {origin=pin,u=deck:up(),f=deck:forward(),foot=foot,
        knee=knee,head=outlet,normal=n}
end

-- One plugin path per material, using the family's real pouring belt 0.
-- 21.09 m at 4.6 m/s carries about 573 L at rated flow.
-- Keep one continuous real belt per ID. No periodic batch or transfer timer.
local FAST = 4.6
local BELT_SPEED = FAST
local RATE,GRAIN,CAP,EPS = 0.125,0.00125,0.760,0.000000001
local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
end

local function newFlow()
    return {clock=0,credit=0,input=0,stock=0,held=0,out=0,ids={},requests=0,
        open=true,status="armed",logTime=0,nextLog=0,nextCheck=0,zone=1}
end
-- The plugin and loader must both cover the build. A driver change can
-- restart step() without transferring its in-flight material or tickets.
local function solo()
    if type(loader) ~= "table" or type(loader.session) ~= "function" then
        error("enable Extended Luau in Dirt Town Mod Loader")
    end
    local id = loader.game_id
    if id ~= "25c710534b58" then
        error("unsupported game build " .. tostring(id))
    end
    local api = crusher_rocks
    for _,k in ipairs({"session","open","stash","grains","belt","material"}) do
        if type(api) ~= "table" or type(api[k]) ~= "function" then error("missing crusher_rocks." .. k) end
    end
    local on = api.session()
    local session = loader.session()
    if on ~= 0 or not session or session.online ~= false or session.host ~= true then error("need a ready solo site") end
    return api
end
-- Match the same item and instance names accepted for a seated driver.
local function instanceKey(name)
    if type(name) ~= "string" then return nil end
    local prefix, item = "s", name
    if string.sub(name,1,10) == "delivered_" then
        prefix, item = "d", string.sub(name,11)
    end
    if item == "stackerhd" then return prefix .. "x" end
    local suffix = string.match(item,"^stackerhd_(%d+)$")
    if suffix then return prefix .. suffix end
    return nil
end

local function atFrame(p,r)
    if not p or not r then return false end
    local x,y,z = p.x-r.x,p.y-r.y,p.z-r.z
    return x*x+y*y+z*z <= 9
end

local function verifyMachine(name)
    local record = world.find(name)
    if not record or not atFrame(frame:position(),record.position) then
        error("machine position mismatch " .. tostring(name))
    end
end

local function localInstance(seated)
    if seated then return loader.controlled() end
    -- The player can be in another machine. Do not borrow its plugin slots.
    local p, found = frame:position(), nil
    for _,record in ipairs(world.machines()) do
        if instanceKey(record.name) and atFrame(p,record.position) then
            if found then error("multiple matching machines at frame") end
            found = record.name
        end
    end
    if not found then error("waiting for machine at frame") end
    return found
end


local function reserve(s)
    local key = s.prefix .. "_" .. tostring(#s.slots+1)
    local slot = s.api.open(key)
    if not slot then error("no plugin slot for " .. key) end
    local note = s.api.stash(slot)
    if note and note ~= "" then error("occupied plugin slot " .. key) end
    -- A short volatile ownership tag. Never import or replay inventory.
    s.api.stash(slot,key)
    if s.api.stash(slot) ~= key then error("cannot verify slot " .. key) end
    table.insert(s.slots,{token=slot,key=key})
    return slot
end
local function initTransfer(seated)
    local api = solo()
    local name = localInstance(seated)
    local key = instanceKey(name)
    if not key then error("unexpected machine " .. tostring(name)) end
    verifyMachine(name)
    local s = newFlow()
    s.api, s.name, s.slots = api, name, {}
    local tick = world.tick()
    if not finite(tick) then error("site tick unavailable") end
    s.prefix = "hd" .. key .. "_" .. tostring(tick)
    s.rockId = api.material("rock")
    s.main = reserve(s)
    print("HDS armed " .. name .. " slot " .. s.prefix .. " | solo, session only")
    return s
end

-- The box and fan are relative to the moving tail pin. Search the throat
-- first and the seams only on an empty result, at most one request per tick.
local pockets = {{lo=0.056,hi=2.38,top=0.412},{lo=0.32,hi=1.86,top=0.59}}
for i=0,3 do
    table.insert(pockets,{lo=0.056+i*0.56,hi=math.min(2.38,0.68+i*0.56),top=0.412})
end
local function takeLoose(s,points,count)
    local p,u,f = points.origin,points.u,points.f
    local b = pockets[s.zone]
    s.requests = s.requests+1
    -- Argument 24 is the mouth in local Z. Start at the rear of this
    -- pocket so its entire existing throat is eligible, in a single draw.
    local name,id,v = s.api.grains(s.main,p.x,p.y,p.z,u.x,u.y,u.z,f.x,f.y,f.z,
        -0.476,0.139,b.lo,0.476,b.top,b.hi,1.036,-1.268,-0.41,1.268,2.367,0.312,count,b.lo)
    if name == nil and (v == nil or v == 0) then
        s.zone = s.zone%#pockets+1
        return
    end
    if not finite(v) or v <= 0 then error("invalid loose receipt") end
    s.input,s.stock = s.input+v,s.stock+v
    if not s.firstIn then s.firstIn = s.clock end
    local valid = false
    if type(name) == "string" and name ~= "rock" and id ~= s.rockId and
        finite(id) and id >= 0 and math.floor(id) == id and
        (not s.ids[id] or s.ids[id].name == name) then
        local ok,expected = pcall(s.api.material,name)
        valid = ok and expected == id
    end
    if not valid then
        s.held,s.reject,s.open = s.held+v,true,false
        print("HDS HELD " .. tostring(name) .. " id=" .. tostring(id) .. " m3=" .. tostring(v))
        return
    end
    local row = s.ids[id]
    if not row then
        row = {id=id,name=name,input=0,belt=0,out=0,excess=0}
        s.ids[id] = row
    end
    row.input = row.input+v
    s.pending = {row=row,left=v}
    if not row.slot then
        if #s.slots == 1 and not s.assigned then
            row.slot,s.assigned = s.main,true
        else row.slot = reserve(s) end
    end
end

local function accepted(value, asked)
    if not finite(value) or value < 0 or value > asked + EPS then
        error("ambiguous belt receipt " .. tostring(value) .. "/" .. tostring(asked))
    end
    if value > 0 and math.abs(value-asked) <= asked*0.00000006 then return asked end
    return math.min(value,asked)
end

local function advanceBelt(s,row,p,want,dt)
    local a,b,n,k = p.foot,p.head,p.normal,p.knee
    local material = want > 0 and row.id or -1
    local got,_,waiting,poured = s.api.belt(row.slot,0,
        a.x,a.y,a.z,b.x,b.y,b.z,n.x,n.y,n.z,0.421,BELT_SPEED,dt,
        1,material,want,0.01,0.055,k.x,k.y,k.z)
    if got == nil and want == 0 then got = 0 end
    local add = accepted(got,want)
    if add > 0 then
        row.belt = row.belt+add
        s.pending.left = s.pending.left-add
        if s.pending.left <= 0 then s.pending = nil end
    end
    waiting,poured = waiting or 0,poured or 0
    if not finite(waiting) or waiting < 0 or not finite(poured) or poured < 0 then error("invalid belt result") end
    row.waiting = waiting > 40
    if row.waiting then s.blocked = true end
    row.excess = row.excess+math.max(0,poured-row.belt)
    if row.excess > EPS+row.input*0.0000002 then error("unmatched pour id "..tostring(row.id)) end
    local out = math.min(poured,row.belt)
    if out > 0 and not s.firstOut then s.firstOut = s.clock end
    row.belt,row.out = row.belt-out,row.out+out
    s.out,s.stock = s.out+out,s.stock-out
end

local function checkVolume(s)
    local carried,total = s.held,0
    for _,row in pairs(s.ids) do
        local left = row.belt
        if s.pending and s.pending.row == row then left = left+s.pending.left end
        if math.abs(row.input-left-row.out) > EPS+row.input*1e-9 then error("ID balance "..tostring(row.id)) end
        carried,total = carried+left,total+row.out
    end
    local tol = EPS+s.input*1e-9
    if math.abs(total-s.out)>tol or math.abs(carried-s.stock)>tol or math.abs(s.input-total-carried)>tol then
        error("stock balance")
    end
    s.onboard,s.gap = carried,s.input-total-carried
end
local function advanceFlow(s,elapsed)
    local dt = math.min(0.05,elapsed)
    if dt <= 0 then return end
    s.clock = s.clock+dt
    local budget = s.credit+dt*RATE
    local count = math.floor(budget/GRAIN+EPS)
    s.credit = budget-count*GRAIN
    local limit = math.min(count,math.floor((CAP-s.stock)/GRAIN+EPS))
    local p = path()
    if s.open and not s.blocked and not s.pending and limit>0 then takeLoose(s,p,limit) end
    -- A blocked path must keep ticking, even with zero accepted stock.
    -- Never bank missed draws or put another ID in its slot.
    local suspended = s.blocked
    s.blocked = false
    for _,row in pairs(s.ids) do
        local want = 0
        if not suspended and s.pending and s.pending.row == row then
            -- Do not split a single-precision grain receipt over a rounding bit.
            want = math.min(s.pending.left,math.ceil(dt*RATE/GRAIN)*GRAIN+EPS)
        end
        if want>0 or row.belt>0 or row.waiting then advanceBelt(s,row,p,want,dt) end
    end
    checkVolume(s)
end

local function reportFlow(s,details)
    print(string.format("HDS %s %s L in=%.5f out=%.5f onboard=%.5f held=%.5f gap=%.6f",
        s.prefix,s.status,s.input*1000,s.out*1000,math.max(0,s.stock)*1000,s.held*1000,(s.gap or 0)*1000))
    if details then
        for _,row in pairs(s.ids) do
            print(string.format("HDS %s id=%d L in=%.5f belt=%.5f out=%.5f left=%.5f",
                row.name,row.id,row.input*1000,row.belt*1000,row.out*1000,(row.input-row.out)*1000))
        end
        if s.firstOut then print(string.format("HDS first pour %.2f running seconds",s.firstOut-s.firstIn)) end
        if s.fault then print("HDS STOP "..s.fault) end
    end
    s.lastInput,s.lastOut,s.lastStatus = s.input,s.out,s.status
    s.nextLog = s.logTime+2
end
local function runTransfer(s,dt,seated)
    if solo() ~= s.api then error("plugin changed") end
    for _,slot in ipairs(s.slots) do
        if s.api.stash(slot.token) ~= slot.key then error("lost slot " .. slot.key) end
    end
    if seated and loader.controlled() ~= s.name then error("seated identity changed") end
    if s.logTime >= s.nextCheck then
        verifyMachine(s.name)
        s.nextCheck = s.logTime+1
    end
    s.logTime = s.logTime+dt
    local selector = angle("selector")
    local low = selector < 45
    BELT_SPEED = low and 2.2 or FAST
    RATE = low and 0.060 or 0.125
    local run = requested and selector >= 15 and (not seated or machine.running())
    if run then
        if not s.meter then s.meter = {time=s.clock,input=s.input,out=s.out,peak=0,stall=0} end
        advanceFlow(s,dt)
        local m = s.meter
        local span = s.clock-m.time
        m.peak = math.max(m.peak,s.stock)
        if s.pending or s.blocked then m.stall = m.stall+math.min(0.05,dt) end
        if span >= 5 then
            if s.input > m.input or s.out > m.out then
                print(string.format("HDS rate %.2f s in=%.3f out=%.3f L/s peak=%.2f L stalled=%.3f s",
                    span,(s.input-m.input)*1000/span,(s.out-m.out)*1000/span,m.peak*1000,m.stall))
            end
            s.meter = nil
        end
    else s.meter = nil end
    if not run then s.status = "paused"
    elseif s.reject then s.status = "held"
    elseif s.blocked then s.status = "waiting"
    elseif CAP-s.stock < GRAIN then s.status = "full"
    elseif seated then s.status = "running"
    else s.status = "unseated" end
    if s.logTime >= s.nextLog and (s.lastInput ~= s.input or s.lastOut ~= s.out or s.lastStatus ~= s.status) then
        reportFlow(s,false)
    end
end
-- TDD Quarry private multiplayer test 1. Session state is local to this PC.
local function mpRole()
    if type(loader)~="table" or loader.game_id~="25c710534b58"
        or type(crusher_rocks)~="table" or type(crusher_rocks.session)~="function"
        or type(world)~="table" or type(world.tick)~="function" then return nil end
    local on, who = crusher_rocks.session()
    if on == 0 then return false end
    if on ~= 1 or type(who)~="number" or who < 0 or who%1~=0 then return nil end
    -- A positive guest report from either API vetoes host rock removal.
    -- Some loader builds report offline before bindings are ready.
    if who==0 and type(loader.session)=="function" then
        local info=loader.session()
        if info and info.online and (info.host==false or (info.player and info.player~=0)) then return nil end
    end
    return true, who
end
-- Keep only the physical controls here when online. The render state on each
-- PC stays alive during changes of driver and owns that PC's entire queue.
local mpWasSeated, mpLastTick, mpIsOnline, mpReady = false, nil, false, false
local function beforeControls(seated)
    local online = mpRole()
    mpReady = online ~= nil
    if online == nil then
        mpLastTick = nil
        return
    end
    mpIsOnline = online
    if not online then return end
    local tick = world.tick()
    if not tick then return end
    if not mpLastTick or tick < mpLastTick or tick-mpLastTick>4 or (seated and not mpWasSeated) then
        -- A dormant step state must not move the machine to the old driver's targets.
        local lever = angle("selector")
        requested = lever >= 15
        slow = requested and lever < 45
        restoring = false
        stage,legMode = nil,nil
        centring = false
        for _,name in ipairs(arms) do
            local a = axes[name]
            a.goal,a.manual,a.ask,a.speed,a.waitForRelease = nil,false,0,0,false
        end
    end
    mpLastTick,mpWasSeated = tick,seated
end
-- K reads this PC's short-lived diagnostic note, never the material slots.
local function localStatus()
    local key = instanceKey(loader.controlled())
    local tick = world.tick()
    if not key or not tick then return "MP | Waiting for machine" end
    local slot = crusher_rocks.open("HDS_K_"..key)
    if slot == nil then return "MP | No status slot" end
    local mark, message = string.match(crusher_rocks.stash(slot) or "", "^Q1|(%d+)|(.+)$")
    if mark and tick>=tonumber(mark) and tick-tonumber(mark)<90 then return message end
    return "MP | Waiting for local status"
end
local function transferStep(dt,seated)
    if mpIsOnline or not mpReady then return end
    -- A paused, empty machine does not need a slot until boarded.
    -- Retry site discovery while loading, never an existing transfer.
    if not transferState then
        if not seated and not requested then return end
        retryDelay = math.max(0,retryDelay-dt)
        if retryDelay > 0 then return end
        local ok, value = pcall(initTransfer,seated)
        if not ok then
            retryDelay = 1
            local reason = tostring(value)
            if setupWarning ~= reason then
                setupWarning = reason
                print("HDS intake unavailable " .. reason)
                if seated then machine.toast("Intake unavailable. Check HDS log.") end
            end
            return
        end
        if not seated then print("HDS resumed " .. value.name .. " from selector") end
        transferState = value
        transferState.nextCheck = 0
    end
    if not transferState or transferState.fault then return end
    local ok, reason = pcall(runTransfer,transferState,dt,seated)
    if not ok then
        -- A call may have committed before returning an error. Never replay it.
        transferState.fault, transferState.status, transferState.open = tostring(reason), "fault", false
        print("HDS STOP uncertain transfer. No retry. " .. transferState.fault)
        reportFlow(transferState,false)
        if seated then machine.toast("Transfer stopped. Check HDS log.") end
    end
end

local recording = nil
-- Two independently driven slider axes per corner, both in metres.
-- Resting sole depth below the frame. Both ends reach 1.28 m at full stroke.
local BEAM,STROKE = 1.80,0.73
local function spanX(f)
    return 1.87+0.60*angle("leg_"..f.id)
end
local function station(f)
    return f.endSign*(3.90+0.80*angle("leg_"..f.id))
end
local function surface(p)
    local h = terrain.height(p.x,p.z)
    if not finite(h) then error("terrain unavailable") end
    return h
end
local function soleReading(f,extension)
    if not terrain or type(terrain.height) ~= "function" then return nil end
    local x = spanX(f)*f.side
    local z = station(f)
    local foot = localPoint(x,-0.550-extension,z)
    local high = surface(foot)
    local gap = foot.y-high
    for _,a in ipairs({-0.60,0.60}) do
        for _,b in ipairs({-0.60,0.60}) do
            local p = localPoint(x+a,-0.550-extension,z+b)
            local h = surface(p)
            high = math.max(high,h)
            gap = math.min(gap,p.y-h)
        end
    end
    return {gap=gap,surface=high,x=foot.x,y=foot.y,z=foot.z}
end
local function footReading(f,extension)
    local ok,r = pcall(soleReading,f,extension)
    if ok then return r end
    return nil
end
local function reportFeet()
    local line = "HDS pads gap/stroke mm/contact"
    for _,f in ipairs(feet) do
        local r = footReading(f,angle("pad_"..f.id))
        local value = "n/a"
        if r then value = string.format("%.0f",1000*r.gap) end
        line = line .. " " .. f.id .. "=" .. value .. string.format("/%.0f/",1000*angle("pad_"..f.id)) .. tostring(contact(f.pad))
    end
    print(line)
end
-- Two-second peak-to-peak ranges. Separate swivel input, chassis rotation
-- and side displacement within the telescope. Only sampled after K or Keypad 1.
local function spread(s,key,value)
    local sample = s[key]
    if sample==nil then
        sample = {lo=value,hi=value}
        s[key]=sample
    end
    sample.lo = math.min(sample.lo,value)
    sample.hi = math.max(sample.hi,value)
    return sample.hi-sample.lo
end
-- Project onto the supporting body's vertical so a fixed slope cancels
-- even with the boom pointing across the tracks.
local function tiltDegrees(v,up)
    return math.deg(math.asin(limit(v.x*up.x+v.y*up.y+v.z*up.z)))
end
local function motionSample(dt)
    if recording==nil then return end
    local s = recording
    local deck = machine.body("slew")
    local tip = machine.body("tip")
    local f = frame:forward()
    local side = deck:right()
    local p = frame:position()
    local t = tip:position()
    local h = path().head
    if s.right==nil then
        s.right = frame:right()
        s.side = side
    end
    local frameYaw = spread(s,"frameYaw",math.deg(math.asin(limit(f.x*s.right.x+f.y*s.right.y+f.z*s.right.z))))
    local lateral = spread(s,"lateral",(t.x-p.x)*side.x+(t.y-p.y)*side.y+(t.z-p.z)*side.z)
    local outlet = spread(s,"outlet",(h.x-p.x)*s.side.x+(h.y-p.y)*s.side.y+(h.z-p.z)*s.side.z)
    local yaw = spread(s,"yaw",axes.race.pos+axes.slew.pos)
    local lift = spread(s,"lift",axes.nose.pos)
    local up = frame:up()
    local front = deck:forward()
    local deckPitch = spread(s,"deckPitch",tiltDegrees(front,up))
    local deckRoll = spread(s,"deckRoll",tiltDegrees(side,up))
    local upperPitch = spread(s,"upperPitch",tiltDegrees(front,machine.body("race"):up()))
    local framePitch = spread(s,"framePitch",math.deg(math.asin(limit(f.y))))
    local frameRoll = spread(s,"frameRoll",math.deg(math.asin(limit(frame:right().y))))
    local tipHeight = spread(s,"tipHeight",(t.x-p.x)*up.x+(t.y-p.y)*up.y+(t.z-p.z)*up.z)
    s.demand = math.max(s.demand or 0,math.abs(axes.race.ask),math.abs(axes.slew.ask))
    s.time = s.time+dt
    if s.time>=2 then
        print(string.format("HDS motion 2s yaw=%.4f deg frame=%.4f deg lift=%.4f deg outlet=%.1f mm tipRel=%.1f mm peakSwivel=%.3f",
            yaw,frameYaw,lift,1000*outlet,1000*lateral,s.demand))
        print(string.format("HDS rock 2s deckPitch=%.4f deckRoll=%.4f upperPitch=%.4f framePitch=%.4f frameRoll=%.4f lift=%.4f deg tipHeight=%.1f mm",
            deckPitch,deckRoll,upperPitch,framePitch,frameRoll,lift,1000*tipHeight))
        reportFeet()
        if transferState then reportFlow(transferState,true) end
        recording = nil
    end
end

local function intakeStatus()
    if not mpReady then
        if not loader then return "Enable Extended Luau" end
        if loader.game_id~="25c710534b58" then return "Requires public build 27366926" end
        if not crusher_rocks then return "Install Tracked Crusher 1.6 on this PC" end
        return "Waiting for site or player ID"
    end
    if mpIsOnline then
        local ok, status = pcall(localStatus)
        return ok and status or "MP | Check plugin and game log"
    end
    local s = transferState
    if not s then return "Intake unavailable" end
    if s.fault then return "Transfer fault. Check HDS log." end
    if s.reject then return string.format("Intake locked | %.3f L held",1000*s.held) end
    if s.stock > 0.0000001 then
        return string.format("%s | %.3f L onboard",s.status,1000*s.stock)
    end
    return s.status .. " | Path clear"
end

local function probe()
    print(string.format("BELT input parked=%s engine=%s stage=%s steer=%.2f LSx=%.2f LSy=%.2f RSx=%.2f RSy=%.2f arrows=%.2f lift=%.2f ask=%.2f",
        tostring(parked),tostring(machine.running()),tostring(stage),rawLever("steer"),rawLever("belt_x"),
        rawLever("left_height"),rawLever("reach_keys"),rawLever("look_y_lock"),rawLever("nose_height"),lever("nose_height"),axes.nose.ask or 0))
    recording = {time=0}
    local ok = mpIsOnline or pcall(solo)
    local status = intakeStatus()
    local l,p = tilt()
    print(string.format("HDS v2.0.5 %s span=%.2f yaw=%.2f lift=%.2f pitch=%.2f roll=%.2f tipY=%.2f",
        stage or status,11+angle("middle")+angle("tip"),angle("race")+angle("slew"),angle("nose"),math.deg(math.asin(limit(p))),
        math.deg(math.asin(limit(l))),path().head.y))
    print(string.format("HDS %s %s legs=%s feasible=%s",slow and "slow" or "fast","open",legMode or "stowed",tostring(surveyFeasible)))
    reportFeet()
    if transferState then reportFlow(transferState,true) end
    machine.toast((ok and "Loose 1:1 | " or "Check build and plugin | ") .. status)
end

-- Extend outriggers first. Survey both track runs and all four pads
-- before loading the ground. Keep that datum while the frame moves.
local function trackFloor()
    local high = -math.huge
    for _,side in ipairs({-1,1}) do
        for i=0,7 do
            for _,x in ipairs({1.08,1.49,1.90}) do
                local p = localPoint(side*x,-1,-1.75+i*0.5)
                high = math.max(high,surface(p))
            end
        end
    end
    return high
end
local function trimError(f,l,p)
    return -f.side*spanX(f)*l-station(f)*p
end
local function survey()
    local ok,ground = pcall(trackFloor)
    local measured = ok
    -- Intersect the allowable frame heights of all four jacks with the
    -- track clearance. Spend the spare 50 mm of lift before clipping a pad.
    local minimum = ok and ground+1.005 or 0
    local ceiling, limiting = math.huge, "?"
    local base = ok and ground+1.055 or 0
    local l,p = tilt()
    local rise = 1.86*math.abs(l)+1.75*math.abs(p)
    for _,f in ipairs(feet) do
        local r = footReading(f,f.extension)
        if r then
            f.floor = r.surface
            minimum = math.max(minimum,f.floor+0.560)
            if f.floor+0.550+STROKE < ceiling then
                ceiling,limiting = f.floor+0.550+STROKE,f.id
            end
        else measured = false end
    end
    if measured then
        base = math.max(minimum,math.min(base,ceiling))
        print(string.format("HDS jack height window %.0f mm limiting=%s track lift=%.0f mm",
            (ceiling-minimum)*1000,limiting,(base-ground-1)*1000))
    end
    local feasible = measured
    for _,f in ipairs(feet) do
        local h = 0.505+rise+trimError(f,l,p)
        if measured then h = base-0.550-f.floor end
        if h > STROKE+0.000001 or h < -0.000001 then feasible = false end
        f.plan = math.max(0,math.min(STROKE,h))
        f.correction = 0
        f.reading = nil
    end
    surveyFeasible = feasible
    print("HDS leg survey terrain="..tostring(measured).." within stroke="..tostring(feasible))
    if not feasible then machine.toast("Stroke limit "..limiting..". Check K or move to flatter ground.") end
end
local function valve(goal,read)
    local errorM = goal-read
    if math.abs(errorM)<0.0015 then return 0 end
    return limit(errorM*20)
end
local sampleTimer = 0
local function supports(dt,seated)
    local trim,toggle = 0,false
    if seated then
        trim = lever("trim")
        toggle = machine.pressed("level")
        if machine.pressed("choose") then
            selected = selected%4+1
            machine.toast("Manual trim "..feet[selected].label)
        end
    end
    local any,open,closed,clear = false,true,true,true
    for _,f in ipairs(feet) do
        f.beam = angle("leg_"..f.id)
        f.extension = angle("pad_"..f.id)
        if f.beam > 0.012 or f.extension > 0.012 then any = true end
        if f.beam < BEAM-0.006 then open = false end
        if f.beam > 0.006 then closed = false end
        if f.extension > 0.006 then clear = false end
    end
    if toggle then
        if legMode == "up" or legMode == "in" then
            legMode = clear and "spread" or "up"
        elseif any or legMode then legMode = "up"
        else legMode = "spread" end
        quiet,elapsed,sampleTimer = 0,0,0
        machine.toast(legMode=="up" and "Raising pads before retraction" or "Extending outriggers")
    end
    if math.abs(trim)>0.03 and open and legMode ~= "up" then legMode = "trim" end
    if legMode == "spread" and open then
        survey()
        if surveyFeasible then
            legMode,elapsed = "down",0
        else
            legMode,elapsed = "blocked",0
            machine.toast("Pads up. Check terrain or stroke with K. J retracts.")
        end
    elseif legMode == "up" and clear then legMode,elapsed = "in",0
    elseif legMode == "in" and closed then
        legMode = nil
        machine.toast("Outriggers stowed")
    end
    local l,p = tilt()
    local flat = l*l+p*p <= math.sin(math.rad(0.5))*math.sin(math.rad(0.5))
    local done = flat and surveyFeasible
    local confirmed = true
    elapsed = elapsed+dt
    sampleTimer = sampleTimer-dt
    local sample = sampleTimer<=0
    if sample then sampleTimer=0.12 end
    for i,f in ipairs(feet) do
        local lateral,down = 0,0
        if legMode=="spread" and clear then lateral=valve(BEAM,f.beam)
        elseif legMode=="in" and clear then lateral=valve(0,f.beam)
        elseif legMode=="up" then down=valve(0,f.extension)
        elseif legMode=="trim" and i==selected then down=0.30*trim
        elseif legMode=="down" or legMode=="hold" then
            if sample then
                f.reading=footReading(f,f.extension)
                f.touch=contact(f.pad)
            end
            if f.touch~=true then
                confirmed = false
                if f.touch==false or not f.reading or math.abs(f.reading.gap)>0.010 then done=false end
            end
            local gap = f.reading and f.reading.gap or 0
            local err = trimError(f,l,p)
            if elapsed>1.7 and math.abs(f.plan+f.correction-f.extension)<0.040 then
                local adjust = 0
                if not flat then adjust = math.max(-0.055,math.min(0.055,err*0.82)) end
                if gap>0.024 then adjust=math.max(adjust,math.min(0.048,gap*0.65)) end
                if f.touch==false and gap>=-0.005 then adjust=math.max(adjust,0.008) end
                if gap < -0.060 then adjust=math.min(adjust,-0.025) end
                f.correction = math.max(-f.plan,-0.160,math.min(STROKE-f.plan,0.160,f.correction+math.min(dt,0.05)*adjust))
            end
            local target = math.max(0,math.min(STROKE,f.plan+f.correction))
            down=valve(target,f.extension)
            if gap < -0.080 then down=math.min(down,0) end
            if math.abs(target-f.extension)>0.008 or gap>0.026 or gap < -0.058 then done=false end
        end
        if f.extension>=STROKE and down>0 or f.extension<=0 and down<0 then down=0 end
        rams["leg_"..f.id]:ask(lateral)
        rams["pad_"..f.id]:ask(down)
    end
    if legMode=="down" then
        quiet = done and quiet+dt or 0
        if quiet>0.75 or elapsed>18 then
            legMode = "hold"
            if quiet>0.75 then
                machine.toast(confirmed and "Level within 0.5 deg. Four pads touching." or "Tilt within 0.5 deg. Verify pad contact.")
            else
                machine.toast("Level unconfirmed. K checks tilt and pads.")
                reportFeet()
            end
        end
    end
end
-- This real panel selector has its own valve and detents. Its angle carries
-- the work setting across seat changes and into the render state.
local clutch = machine.ram("selector_ram")
-- Work request is shared with the transfer controller above.
local function setWork(seated)
    local leverAngle = machine.joint("selector_pin") or 0
    if restoring then
        requested = leverAngle >= 15
        slow = requested and leverAngle < 45
    end
    if seated and machine.pressed("belt_speed") and (not mpIsOnline or machine.running()) then
        slow = not slow
        machine.toast(slow and "Slow 2.2 m/s | 60 L/s" or "Fast 4.6 m/s | 125 L/s")
    end
    if seated or requested then restoring = false end
    if seated and not lastSeat then
        retryDelay, setupWarning = 0, nil
    end
    lastSeat = seated
    if seated and (machine.pressed("work_cycle") or machine.pressed("belt_zero")) then
        if mpIsOnline and not machine.running() then
            machine.toast("Start engine to move selector")
            clutch:ask(0)
            return
        end
        requested = not requested
        if requested then
            if not transferState then retryDelay = 0
            elseif transferState.fault or transferState.reject then machine.toast("Intake locked. Check HDS log.")
            else machine.toast("Belts running. K shows material status.") end
        else
            machine.toast("Stopping belts. Transfer paused.")
        end
    end
    local flow = 0
    if machine.running() then
        local target = requested and (slow and 30 or 60) or 0
        flow = toward(target-leverAngle,0.20)
    end
    clutch:ask(flow)
end

local active = false
function step(dt)
    local seated = machine.occupied()
    beforeControls(seated)
    local brake = seated and rawLever("brake") > 0.5
    if seated and brake ~= parked then
        machine.toast(brake and "Parking brake on" or "Parking brake off")
    end
    parked = brake
    setWork(seated)
    if seated and (machine.pressed("screen") or machine.pressed("pad_check")) then probe() end
    if not seated or not machine.running() then
        transferStep(dt,seated)
        recording = nil
        centring = false
        if active then
            for _, ram in pairs(rams) do ram:ask(0) end
            for _, name in ipairs(arms) do
                axes[name].ask, axes[name].speed = 0, 0
            end
            active = false
        end
        if legMode and machine.running() then supports(dt,false) end
        return
    end
    active = true
    conveyors(dt)
    transferStep(dt,seated)
    motionSample(dt)
    supports(dt,true)
end

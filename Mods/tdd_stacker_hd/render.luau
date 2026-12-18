-- Private MP test 1. The original render below drives the machine animation.
-- Each client runs only its own loose material. Only the host calls ask().
-- There is no second real pump in step, including on a driver handoff.
local mp = {}
do
local frame = machine.body("frame")
local function angle(part)
    return machine.joint(part.."_pin") or 0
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

local function reserve(s)
    local key = s.prefix .. "_" .. tostring(#s.slots+1) .. (s.viewOnly and "~" or "")
    if #key>=63 or (s.viewOnly and string.sub(key,-1)~="~") then error("invalid slot label") end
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
local function newStream(api, name, key, tick, who, view)
    local s = newFlow()
    s.api, s.name, s.slots = api, name, {}
    s.viewOnly, s.who = view, who
    s.prefix = "HDS_" .. key .. "_" .. tostring(tick)
    s.requests,s.nextCheck=0,0
    s.open,s.logTime,s.nextLog,s.lastInput,s.lastOut=true,0,0,0,0
    s.status = "armed"
    s.rockId=api.material("rock")
    s.main=reserve(s)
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

-- A sum of nominal whole particles can land an ulp below the DLL's
-- 0.00125 m3 threshold. A channel can use at most 1e-12 m3 of rounding
-- tolerance over its entire lifetime. Never credit this as additional stock.
local function outletOffer(s,token,index,want)
    if want<=0 then return want end
    s.rounded=s.rounded or {}
    local key=token*3+index
    if s.rounded[key] then return want end
    return want+1e-12
end
local function advanceBelt(s,row,p,want,dt)
    local a,b,n,k = p.foot,p.head,p.normal,p.knee
    local material = want > 0 and row.id or -1
    local got,_,waiting,poured = s.api.belt(row.slot,0,
        a.x,a.y,a.z,b.x,b.y,b.z,n.x,n.y,n.z,0.421,BELT_SPEED,dt,
        1,material,outletOffer(s,row.slot,0,want),0.01,0.055,k.x,k.y,k.z)
    if got == nil and want == 0 then got = 0 end
    local add = accepted(got,want)
    if want>0 and got>want then s.rounded[row.slot*3]=true end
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

local function pump(s,dt,run,who)
    if s.who~=who or s.api~=crusher_rocks then error("session or plugin changed") end
    for _,slot in ipairs(s.slots) do
        if s.api.stash(slot.token)~=slot.key then error("lost slot "..slot.key) end
    end
    s.logTime=s.logTime+dt
    local low=angle("selector") < 45
    BELT_SPEED = low and 2.2 or FAST
    RATE = low and 0.060 or 0.125
    if run then advanceFlow(s,dt) end
    if not run then s.status="paused"
    elseif s.reject then s.status="held"
    elseif s.blocked then s.status="waiting"
    elseif CAP-s.stock < GRAIN then s.status="full"
    else s.status="running" end
end
local function readSwitch(pos,tick)
    return pos>=15
end
-- Stream tags are local to this process. A trailing ~ is the plugin's
-- non-physical view of remote grains, including EVERY auxiliary channel.
-- Do not feed a remote sample through a real slot.
local lastTick, nextLookup, nextReport = nil,0,0
local machineName, machineKey, blocked, role = nil,nil,nil,nil
local lastMessage, nextLog = nil,0
local function writeStatus(tick, msg)
    if not machineKey then return end
    local slot = crusher_rocks.open("HDS_K_"..machineKey)
    if slot~=nil then crusher_rocks.stash(slot,"Q1|"..tostring(tick).."|"..msg) end
end
local function status(tick)
    if tick < nextReport then return end
    nextReport=tick+15
    local s=mp.real
    local text="MP | Local | Off"
    if blocked or (s and s.fault) then text="MP STOP | Check HDS log"
    elseif s then
        local stock=math.max(0,s.stock)
        local state=s.status
        if s.reject then state="held" elseif s.ticket then state="rock pending" end
        local amount = stock>0.0000001 and string.format("%.3f L",stock*1000) or "empty"
        text="MP | Local "..state.." | "..amount
        if mp.running then text=text..(BELT_SPEED==FAST and " | fast" or " | slow") end
        if mp.view and mp.view.fault then text=text.." | view off" end
        if tick>=nextLog and (s.input~=s.loggedIn or s.stock~=s.loggedStock or state~=lastMessage) then
            print(string.format("HDS MP %s player=%d %s in=%.3f out=%.3f local=%.3f L",
                s.name,s.who,state,s.input*1000,(s.out)*1000,stock*1000))
            s.loggedIn,s.loggedStock,lastMessage=s.input,s.stock,state
            nextLog=tick+120
        end
    end
    writeStatus(tick,text)
end
local function locate(tick)
    if machineName then
        local record=world.find(machineName)
        return record and atFrame(frame:position(),record.position)
    end
    if tick<nextLookup then return false end
    nextLookup=tick+30
    local p, found=frame:position(),nil
    for _,record in ipairs(world.machines()) do
        if instanceKey(record.name) and atFrame(p,record.position) then
            if found then return false end
            found=record.name
        end
    end
    if not found then return false end
    machineName,machineKey=found,instanceKey(found)
    print("HDS MP "..found.." player="..tostring(role).." ready")
    return true
end
local function doPump(s,dt,run,who)
    if not s or s.fault then return end
    local ok,reason=pcall(pump,s,dt,run,who)
    if not ok then
        -- Never retry a transaction after a potentially committed call.
        s.fault,s.open=tostring(reason),false
        print("HDS MP "..(s.viewOnly and "VIEW" or "REAL").." STOP "..s.fault)
        nextReport=0
    end
end
local checkAt,validAtFrame=0,false
local function tickPump(tick,dt,who)
    if role==nil then role=who end
    if role~=who then error("player role changed, restart site") end
    if not validAtFrame or tick>=checkAt then
        if tick<checkAt then return end
        validAtFrame=locate(tick)
        checkAt=tick+(validAtFrame and 30 or 15)
        if not validAtFrame then
            if machineKey then writeStatus(tick,"MP | Waiting for position") end
            return
        end
    end
    local pos=machine.joint("selector_pin")
    if not finite(pos) then return end
    local run=readSwitch(pos,tick)
    mp.running=run
    if run and not mp.real then
        mp.real=newStream(crusher_rocks,machineName,machineKey,tick,who,false)
        local ok,value=pcall(newStream,crusher_rocks,machineName,machineKey,tick,who,true)
        if ok then mp.view=value
        else
            mp.view={fault=tostring(value)}
            print("HDS MP VIEW STOP "..tostring(value))
        end
    end
    doPump(mp.real,dt,run,who)
    doPump(mp.view,dt,run,who)
    status(tick)
end
function mp.update(dt)
    if dt<=0 then return end
    local online,who=mpRole()
    if not online then return end
    local tick=world.tick()
    if not finite(tick) or tick==lastTick then return end
    local delta=lastTick and tick-lastTick or 1
    lastTick=tick
    if delta<0 then blocked="site clock reset" end
    if blocked then
        if tick>=nextReport then
            nextReport=tick+30
            pcall(writeStatus,tick,"MP STOP | Check HDS log")
        end
        return
    end
    -- One submission per site tick, independent of monitor refresh.
    -- Never replay missed ticks after a hitch or while the site is paused.
    local ok,why=pcall(tickPump,tick,math.min(delta,3)/60,who)
    if not ok then
        blocked=tostring(why)
        print("HDS MP STOP "..blocked)
    end
end
end

-- Stacker-HD v2.0.4. Open head. Distances measured from tail.
local routes = {}
local pi = math.pi
local function web(s,a,b,index)
    if index>32 then
        local bottom = index<=37
        local j=(index-33)%5
        local left=3.5+a+(bottom and b or 0)
        local right=10.7+(bottom and a or 0)
        return (bottom and -0.169 or -0.009)-0.001*j,left+0.76+(right-left-1.52)*j/4,0
    end
    local head=11+a+b
    if s<head then return 0.151,s,0 end
    s=s-head
    if s<0.2*pi then
        local t=s/0.2
        return -0.049+0.2*math.cos(t),head+0.2*math.sin(t),t
    end
    s=s-0.2*pi
    for i=0,1 do
        local left=3.5+a+(i==0 and b or 0)
        local right=10.7+(i==0 and a or 0)
        local y=-0.249+0.16*i
        local back=i==0 and 7.5 or 7.2
        if s<back then return y,left+back-s,pi end
        s=s-back
        if s<0.04*pi then
            local t=pi+s/0.04
            return y+0.04+0.04*math.cos(t),left+0.04*math.sin(t),t
        end
        s=s-0.04*pi
        if s<right-left then return y+0.08,left+s,0 end
        s=s-right+left
        if s<0.04*pi then
            local t=-s/0.04
            return y+0.12-0.04*math.cos(t),right-0.04*math.sin(t),t
        end
        s=s-0.04*pi
    end
    if s<10.7 then return 0.071,10.7-s,pi end
    local t=pi+(s-10.7)/0.04
    return 0.111+0.04*math.cos(t),0.04*math.sin(t),t
end
local pitch = 0
local function pose(line,s,d1,d2,index)
    local y,z,turn=web(s,d1,d2,index)
    -- Inverse of the nose lift. Keep both tail runs on the turntable.
    local bend = y*math.tan(pitch*0.5)
    if z < 2.88 then
        local c,t = math.cos(pitch),math.sin(pitch)
        local dz = z-2.88-bend*math.max(0,1-(2.88-z)/0.5)
        y,z,turn = y*c-dz*t,2.88+y*t+dz*c,turn+pitch
    elseif z<3.38 then
        z=z+bend*(1-(z-2.88)/0.5)
    end
    local rise,run=y+5,z-11
    local bearing=math.atan(run/rise)
    local spread=math.acos(math.min(1,math.sqrt(rise*rise+run*run)/12.8))
    return math.deg(bearing-spread), math.deg(2*spread), math.deg(turn-bearing-spread)
end
local runningRadius = {web=0.2}
local function route(name, length, radius, count)
    local lap = length + 10*pi*radius
    local line = {length=length, radius=radius, half=pi*radius, lap=lap, travel=0, pieces={}}
    for k=1,count do
        local distance = (k-1+0.37)*lap/32
        local key = name.."_"..k
        local a, b, c = pose(line,distance,0,0,k)
        line.pieces[k] = {
            index=k,start=distance, a=a, b=b, c=c,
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
route("web", 50.8, 0.04, 42)
local diesel = machine.voice("diesel")
local rate = 0
local engaged = false
function render(dt)
    mp.update(dt)
    pitch = math.rad(machine.joint("nose_pin") or 0)
    local selector = machine.joint("selector_pin") or 0
    engaged = selector >= 15
    local speed = selector < 45 and 2.2 or 4.6
    local elapsed = math.max(0, math.min(0.1, dt))
    -- Follow the same selector thresholds and time cap as the transfer.
    if engaged then
        rate = math.min(1, rate + elapsed/0.85)
    else
        rate = math.max(0, rate - elapsed/1.2)
    end
    local advance = engaged and math.min(0.05,elapsed) or 0
    diesel:load(math.min(1, math.max(0, (machine.drive_load() or 0)+0.16*rate)))
    local d1=math.max(0,math.min(5.5,machine.joint("middle_pin") or 0))
    local d2=math.max(0,math.min(5.5,machine.joint("tip_pin") or 0))
    for _, line in ipairs(routes) do
        local stroke = speed*advance
        line.travel = (line.travel + stroke) % line.lap
        line.phase = (line.phase + math.deg(stroke/line.radiusM)) % 360
        line.motor:turn(line.phase)
        for _, p in ipairs(line.pieces) do
            local a, b, c = pose(line, (p.start + line.travel) % line.lap,d1,d2,p.index)
            p.root:turn(a-p.a)
            p.link:turn(b-p.b)
            p.rib:turn((c-p.c+180)%360-180)
        end
    end
end

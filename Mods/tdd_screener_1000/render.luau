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
-- Front and right are different. Twelve choices at either end of the
-- synchronized 60-degree lever. Default gravel / dirt stays at 0 or 60.
local pairsByStop = {{4,2},{4,1},{4,3},{1,3},{1,2},{1,4},
                     {2,4},{2,1},{2,3},{3,2},{3,1},{3,4}}
local function decodeRoute(pos)
    local up = pos >= 30
    local dist = up and (60-pos) or pos
    local ix = math.max(0,math.min(11,math.floor(dist/2.25+0.5)))
    local pair = pairsByStop[ix+1]
    return up,pair[1],pair[2],math.abs(dist-ix*2.25)<=0.82
end
local groupNames = {"Ores", "Dirt", "Sand", "Gravel"}
local frontGroup, rightGroup = 4, 2
local groups = {
    rusty_ore=1, rusty_ore_2=1, blue_ore_2=1, quartz=1, quartz_gravel=1,
    dirt=2, sand=3, gravel=4,
    topsoil=0, clay=0, moraine=0, duff=0, rock=0, concrete=0,
    roadmix=0, asphalt=0, snow=0, ice=0,
}
local function offset(p, v, s)
    return {x=p.x+v.x*s, y=p.y+v.y*s, z=p.z+v.z*s}
end
local function localPoint(x,y,z)
    local p = offset(frame:position(), frame:right(), -x)
    return offset(offset(p, frame:up(), y), frame:forward(), z)
end
local function slope(body, side)
    local travel = body:forward()
    local pitch = math.rad(17)
    if side then
        travel = body:right()
        pitch = math.rad(14)
    end
    local up = body:up()
    local c, s = math.cos(pitch), math.sin(pitch)
    local zero = {x=0, y=0, z=0}
    return offset(offset(zero,travel,c),up,s), offset(offset(zero,up,c),travel,-s)
end
local function outletPath(side)
    local pin, lift, outer, base, reach, height, skin, inset, width
    if side then
        pin = localPoint(-2.767325,0.456114,3.53)
        lift, outer = machine.body("right_lift"), machine.body("right_tip")
        base, reach, height = 2.42, 2.28, 0.260
        skin, inset, width = 0.125, 1.10, 0.29
    else
        pin = localPoint(0,0.34,4.23)
        lift, outer = machine.body("nose"), machine.body("tip")
        base, reach, height = 3.32, 2.745, 0.245
        skin, inset, width = 0.132, 0, 0.45
    end
    local a, b = slope(lift,side)
    local d, n = slope(outer,side)
    local hinge = offset(offset(pin,a,base),b,height)
    local drum = offset(offset(hinge,n,-height),d,reach)
    -- Peel off around the moving head. The collision box ends at its axis.
    return {foot=offset(offset(pin,a,-inset),b,skin), knee=offset(hinge,b,skin-height),
        head=offset(offset(drum,n,skin*0.70),d,0.105), normal=n, width=width}
end
-- The inclined belt reaches the deflector at its knee. The final descent
-- ends on the upper grate, at the beginning of the front-only run.
local function deckStart()
    return localPoint(0,2.512,0.14)
end
local function feedPath()
    local length = math.sqrt(5.60*5.60 + 2.36*2.36)
    local n = offset(offset({x=0,y=0,z=0},frame:up(),5.60/length),frame:forward(),-2.36/length)
    return {foot=offset(localPoint(0,0.50,-5.92),n,0.148),
        knee=offset(localPoint(0,2.86,-0.32),n,0.148),
        head=deckStart(),normal=n,width=0.47}
end
local function chuteLip()
    return localPoint(0,0.775,4.65)
end
local function topPath()
    local angle = math.rad(16)
    local n = offset(offset({x=0,y=0,z=0},frame:up(),math.cos(angle)),frame:forward(),math.sin(angle))
    return {foot=deckStart(),knee=localPoint(0,1.49,3.715),
        head=chuteLip(),normal=n,width=0.44}
end
local function frontLanding()
    -- Deployed only. The lift sets the landing point. Both hinge
    -- transforms still set the discharge head on the outer section.
    local path = outletPath(false)
    local d = slope(machine.body("nose"),false)
    path.knee = offset(path.foot,d,0.64)
    path.foot = chuteLip()
    return path
end

-- Travel from the loading zone to deckStart is about 4.10 seconds.
-- The last 4.9 m across the grate and chute take about 1.90 seconds.
local TOP_SECONDS = 1.90
local TOP_SPEED = 2.56

-- Measured volumes are m3. The grain size sets the intake request budget
-- only. Credit the returned volume, never the request or a visual belt.
-- Match the stock wheeled crusher's hopper draw. Each outlet can carry
-- the whole draw. A mixed window divides that one flow between them.
local RATE, GRAIN, DECK = 0.120, 0.00125, 0.80
-- Reserve a separate 4.5 seconds of combined stock for outlet travel.
local CAP = DECK+RATE*4.5
local function freeVolume(s)
    local rear = s.stock-(s.onBelts or 0)
    return math.min(CAP-s.stock,DECK-rear)
end
-- Accommodate single-precision plugin receipts. Limit cumulative excess
-- per ID and never credit a larger pour than confirmed belt inventory.
local EPS = 0.000000001
local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < math.huge
end
local function newFlow()
    return {clock=0, credit=0, stock=0, input=0, held=0, wetUntil=0,
        lines={{queue={},channels={},out=0},{queue={},channels={},out=0}}, ids={}}
end
local function batch()
    return {lots={}, total=0, sent=0}
end
local function seal(s)
    local w = s.window
    if not w then return end
    for i,q in ipairs(w.sides) do
        if q.total > 0 then
            q.rate = RATE * q.total / w.total
            -- The visual feed has no delivery receipt. Allow time for the
            -- loaded climb, both decks and chutes before either outlet.
            q.ready = w.start + 6
            table.insert(s.lines[i].queue,q)
        end
    end
    s.window = nil
end
local function measure(s, name, id, volume, side)
    if not finite(volume) or volume <= 0 then error("invalid intake volume") end
    if not s.firstIn then s.firstIn = s.clock end
    s.input = s.input + volume
    s.stock = s.stock + volume
    if not side then
        s.held = s.held + volume
        s.reject = {name=name,id=id,volume=volume}
        return
    end
    local row = s.ids[id]
    if not row then
        row = {name=name, id=id, input=0, out={0,0}, transit={0,0}, excess={0,0}}
        s.ids[id] = row
    end
    row.input = row.input + volume
    s.pending = {id=id,side=side,left=volume}
end
local function accepted(value, asked)
    if not finite(value) or value < 0 or value > asked + EPS then
        error("ambiguous belt receipt " .. tostring(value) .. "/" .. tostring(asked))
    end
    if value > 0 and math.abs(value-asked) <= asked*0.00000006 then return asked end
    return math.min(value,asked)
end
local function runFeed(s, dt, move)
    local p = s.pending
    if not p and s.clock > s.wetUntil then return end
    local amount = 0
    -- The inlet requests whole grains. Send a complete metered packet even
    -- on ticks carrying the fractional grain from the previous step.
    if p then amount = math.min(p.left,GRAIN*math.ceil(RATE*dt/GRAIN)) end
    local got = move(0,p and p.id or -1,amount,dt)
    local a = accepted(got,amount)
    if a <= 0 then return end
    if not s.window then s.window = {start=s.clock,total=0,sides={batch(),batch()}} end
    local w = s.window
    local q = w.sides[p.side]
    local lot = q.lots[p.id]
    if not lot then
        lot = {id=p.id,total=0,sent=0}
        q.lots[p.id] = lot
    end
    lot.total = lot.total+a
    q.total = q.total+a
    w.total = w.total+a
    p.left = p.left-a
    if p.left <= 0 then s.pending = nil end
    s.wetUntil = s.clock + 4.40
end
local function offer(q,dt)
    local budget = q.rate*dt
    local best, gap = nil, -math.huge
    for _,item in pairs(q.lots) do
        if item.sent < item.total then
            local deficit = (q.sent+budget)*item.total - item.sent*q.total
            if deficit > gap or (deficit == gap and item.id < best.id) then
                best, gap = item, deficit
            end
        end
    end
    if not best then return nil,0 end
    local remaining = best.total-best.sent
    if remaining <= budget+q.total*0.0000001 then return best,remaining end
    return best,budget
end
-- A readout of each sealed front window. These values pace only the
-- plugin's non-pouring feed animation. The original lots stay on the
-- deck ledger until the real front belt issues an acceptance receipt.
local function crossing(q)
    local view = {lots={},total=q.total,sent=0,rate=q.rate}
    for id,item in pairs(q.lots) do
        view.lots[id] = {id=id,total=item.total,sent=0}
    end
    return view
end
local function showTop(s,dt,move)
    if s.noTop then return end
    local item, amount, view = nil, 0, nil
    for _,q in ipairs(s.lines[1].queue) do
        if s.clock+EPS < q.ready-TOP_SECONDS then break end
        if not q.view then q.view = crossing(q) end
        if q.view.sent < q.total-EPS then
            view = q.view
            item,amount = offer(view,dt)
            break
        end
    end
    if not item and s.clock > (s.topUntil or 0) then return end
    local got,_,poured = move(3,item and item.id or -1,amount,dt)
    if poured ~= 0 then error("unexpected top deck pour") end
    if not item or s.noTop then return end
    local shown = accepted(got,amount)
    if shown > 0 then
        item.sent = item.sent+shown
        view.sent = view.sent+shown
        s.topUntil = s.clock+TOP_SECONDS+0.20
    end
end
local function runOutlet(s,side,dt,move)
    local line = s.lines[side]
    local q = line.queue[1]
    local chosen, amount = nil, 0
    if q and s.clock+EPS >= q.ready and not line.blocked then
        chosen, amount = offer(q,dt)
        if chosen then line.channels[chosen.id] = true end
    end
    -- One ID per plugin belt channel for its whole lifetime. Keep advancing
    -- previously loaded channels even when the next offer goes elsewhere.
    line.blocked = false
    for id,_ in pairs(line.channels) do
        local row = s.ids[id]
        local want = 0
        if chosen and id == chosen.id then want = amount end
        if want > 0 or row.transit[side] > 0 then
            local got, waiting, poured = move(side,id,want,dt)
            local a = accepted(got,want)
            if a > 0 then
                if not line.firstAccepted then line.firstAccepted = s.clock end
                chosen.sent = chosen.sent+a
                q.sent = q.sent+a
                row.transit[side] = row.transit[side]+a
            end
            if not finite(poured) or poured < 0 then error("invalid belt pour") end
            row.excess[side] = row.excess[side] + math.max(0,poured-row.transit[side])
            if row.excess[side] > EPS+row.input*0.0000002 then
                error("unmatched pour " .. tostring(poured) .. " id " .. tostring(id))
            end
            local out = math.min(poured,row.transit[side])
            if out > 0 and not line.firstPour then line.firstPour = s.clock end
            row.transit[side] = row.transit[side]-out
            row.out[side] = row.out[side]+out
            line.out = line.out+out
            s.stock = s.stock-out
            if not finite(waiting) or waiting < 0 then error("invalid waiting count") end
            if waiting > 40 then line.blocked = true end
        end
    end
    if q and q.sent >= q.total-EPS then
        -- A partial final acceptance stays queued, even if very small.
        for _,item in pairs(q.lots) do
            if item.sent < item.total then return end
        end
        table.remove(line.queue,1)
    end
end
-- Recount stock from physical stages independently of the running balance.
-- Feed mode 0 is visual only. Only outlet pour receipts leave the machine.
local function checkVolume(s)
    for _,r in pairs(s.ids) do r.queued = 0 end
    if s.pending then s.ids[s.pending.id].queued = s.pending.left end
    local function countDeck(q)
        for id,lot in pairs(q.lots) do
            local left = lot.total-lot.sent
            if left < -EPS then error("overdrawn deck id " .. tostring(id)) end
            s.ids[id].queued = s.ids[id].queued+left
        end
    end
    for i,line in ipairs(s.lines) do
        if s.window then countDeck(s.window.sides[i]) end
        for _,q in ipairs(line.queue) do countDeck(q) end
    end
    local held = s.reject and s.reject.volume or 0
    local onboard, hopper, frontOut, rightOut = held, held, 0, 0
    s.onBelts = 0
    for id,r in pairs(s.ids) do
        local inside = r.queued+r.transit[1]+r.transit[2]
        local gap = r.input-r.out[1]-r.out[2]-inside
        if not finite(gap) or math.abs(gap) > EPS or r.transit[1] < -EPS or r.transit[2] < -EPS then
            error("volume mismatch id " .. tostring(id) .. " m3=" .. tostring(gap))
        end
        onboard = onboard+inside
        s.onBelts = s.onBelts+r.transit[1]+r.transit[2]
        hopper = hopper+r.input
        frontOut = frontOut+r.out[1]
        rightOut = rightOut+r.out[2]
    end
    local combined = s.lines[1].out+s.lines[2].out
    local gap = s.input-combined-onboard
    if not finite(gap) or math.abs(gap) > EPS or math.abs(hopper-s.input) > EPS or
        math.abs(frontOut-s.lines[1].out) > EPS or math.abs(rightOut-s.lines[2].out) > EPS or
        math.abs(onboard-s.stock) > EPS or math.abs(held-s.held) > EPS then
        error("hopper / outlet balance fault m3=" .. tostring(gap))
    end
    s.onboard = onboard
end
local function advanceFlow(s, elapsed, intake, move, enabled, frontOpen, rightOpen)
    local dt = math.min(0.05,elapsed)
    if dt <= 0 then return end
    s.clock = s.clock+dt
    if s.window and s.clock-s.window.start >= 1-EPS then seal(s) end
    -- Only the fractional grain credit survives a tick. Never bank unused
    -- throughput while off, refused, full or waiting for material.
    local budget = s.credit+dt*RATE
    local count = math.floor(budget/GRAIN+0.000000001)
    s.credit = budget-count*GRAIN
    if enabled and not s.reject and not s.pending and count > 0 then
        local limit = math.min(count,math.floor(freeVolume(s)/GRAIN))
        if limit > 0 then intake(s,limit) end
    end
    runFeed(s,dt,move)
    if frontOpen then
        showTop(s,dt,move)
        runOutlet(s,1,dt,move)
    else
        for _,q in ipairs(s.lines[1].queue) do q.ready = q.ready+dt end
    end
    if rightOpen then runOutlet(s,2,dt,move) end
    if s.firstIn then checkVolume(s) end
end

local function instanceKey(name)
    if type(name) ~= "string" then return nil end
    local prefix, item = "s", name
    if string.sub(name,1,10) == "delivered_" then
        prefix, item = "d", string.sub(name,11)
    end
    if item == "screener1000" then return prefix .. "x" end
    local suffix = string.match(item,"^screener1000_(%d+)$")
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
    s.prefix = "S1000_" .. key .. "_" .. tostring(tick)
    s.requests,s.nextCheck=0,0
    s.open,s.logTime,s.nextLog,s.lastInput,s.lastOut=true,0,0,0,0
    s.status = "armed"
    s.channel={{},{}}
    s.main=reserve(s)
    return s
end
-- Stay inside the hopper. Keep the proven throat for flowing bulk.
-- When it empties, sweep overlapping bands along the inclined floor,
-- including the rear seam, both guard edges and the foot of the gate.
-- A single request per tick keeps the same grain and volume budget.
local pockets = {
    {lo=-5.72,hi=-4.70,base=0.64,top=1.25,half=0.54,back=-6.18,lip=-2.66,low=0.95},
}
for i=0,5 do
    local z0 = -5.96+i*0.56
    local z1 = math.min(-2.555,z0+0.64)
    local floor = 0.661+(z0+5.92)*(2.36/5.60)
    local last = 0.661+(z1+5.92)*(2.36/5.60)
    table.insert(pockets,{lo=z0,hi=z1,base=floor-0.035,top=math.min(2.26,last+0.20),
        half=0.603,back=math.max(-6.30,z0-0.35),lip=math.min(-2.55,z1+0.20),low=floor+0.15})
end
-- If the throat and floor miss, try the loose bed above them. Use the
-- six actual liner planes (front limit, centre height, angle in degrees).
-- End each cut before the next overlapping panel. Keep each upper box
-- inside the inclined rear plate and below the rim, even when tilted.
local floorZones = #pockets
local liners = {
    {-5.82,1.514,60.530194}, {-5.17,1.613643,57.043601},
    {-4.52,1.740847,51.392562}, {-3.88,1.868051,43.898064},
    {-3.23,1.995254,33.907730}, {-2.62,2.122458,20.910832}
}
for j=0,15 do
    local y = math.min(2.23,(1130+75*j)/1000)
    local rear = -5.735-(y-0.723)*0.437+0.075
    local width = 1.30
    for _,panel in ipairs(liners) do
        local a = math.rad(panel[3])
        local inside = 0.9785+((y-panel[2])*math.cos(a)-0.087)/math.sin(a)
        width = math.min(width,inside-0.008)
        if width >= 0.48 and panel[1]-rear > 0.06 then
            table.insert(pockets,{lo=rear,hi=panel[1],base=y,top=2.27,half=width,
                back=rear,lip=panel[1],low=y+0.01,outer=width})
        end
    end
end
local function takeLoose(s, maxGrains)
    local p,u,f = frame:position(),frame:up(),frame:forward()
    local i = s.zone or 1
    -- Recheck the feeder during a long empty scan without losing our place.
    local retry = i > floorZones and (s.misses or 0) >= 4
    if retry then i = 1 end
    local b = pockets[i]
    local outer = b.outer or 1.33
    s.requests = s.requests+1
    -- Argument 24 is the mouth in local Z. Start at the rear of this
    -- pocket so its entire existing throat is eligible, in a single draw.
    local name,id,v = s.api.grains(s.main,p.x,p.y,p.z,u.x,u.y,u.z,f.x,f.y,f.z,
        -b.half,b.base,b.lo, b.half,b.top,b.hi, 2.29,-outer,b.back,outer,b.lip, b.low,maxGrains,b.lo)
    if name == nil and (v == nil or v == 0) then
        if retry then
            s.misses = 0
        else
            s.zone = i%#pockets+1
            s.misses = (s.misses or 0)+1
            if s.zone == 1 then s.scans = (s.scans or 0)+1 end
        end
        return
    end
    s.zone,s.misses = i,0
    if i > floorZones and finite(v) then
        s.upper = (s.upper or 0)+v
    elseif i > 1 and finite(v) then
        s.swept = (s.swept or 0)+v
    end
    local side = nil
    if type(name) == "string" and name ~= "rock" and groups[name] ~= nil and
        finite(id) and id >= 0 and id == math.floor(id) and
        (not s.ids[id] or s.ids[id].name == name) then
        local ok, expected = pcall(s.api.material,name)
        if ok and expected == id then
            side = 2
            if groups[name] == frontGroup then side = 1 end
        end
    end
    measure(s,name,id,v,side)
    if not side then
        s.open = false
        print("S1000 HELD " .. tostring(name) .. " id=" .. tostring(id) .. " m3=" .. tostring(v) .. " intake locked")
    end
end
local function channel(s,side,id)
    local map = s.channel[side]
    if not map[id] then
        -- Line 0 and line 1 are independent. Additional IDs on the same
        -- outlet need independent aggregate pour receipts, even mid-travel.
        if next(map) == nil then map[id] = s.main else map[id] = reserve(s) end
    end
    return map[id]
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
local function transport(s,side,id,amount,dt)
    local token,index,mode,speed = s.main,2,0,1.5
    local low,high = 0.52,0.76
    local path
    if side == 0 then
        path = feedPath()
    elseif side == 3 then
        if not s.topSlot then
            local ok,result = pcall(reserve,s)
            if not ok then
                s.noTop = true
                print("S1000 deck display unavailable " .. tostring(result))
                return 0,0,0
            end
            s.topSlot = result
        end
        token,speed,low,high = s.topSlot,TOP_SPEED,0.01,0.08
        path = topPath()
    else
        token,index,mode = channel(s,side,id),side-1,1
        if side == 1 then
            low,high = 0.01,0.055
            path = frontLanding()
        else
            low,high = 0.08,0.48
            path = outletPath(true)
        end
    end
    local a,b,n,k = path.foot,path.head,path.normal,path.knee
    local material = id
    if amount <= 0 then material = -1 end
    local got,_,waiting,poured = s.api.belt(token,index,
        a.x,a.y,a.z,b.x,b.y,b.z,n.x,n.y,n.z,path.width,speed,dt,
        mode,material,mode==1 and outletOffer(s,token,index,amount) or amount,low,high,k.x,k.y,k.z)
    if got == nil and amount == 0 then got = 0 end
    if mode==1 and amount>0 and got and got>amount then s.rounded[token*3+index]=true end
    return got, waiting or 0, poured or 0
end
local function pump(s,dt,run,who)
    if s.who~=who or s.api~=crusher_rocks then error("session or plugin changed") end
    for _,slot in ipairs(s.slots) do
        if s.api.stash(slot.token)~=slot.key then error("lost slot "..slot.key) end
    end
    s.logTime=s.logTime+dt
    local tip,elbow,lift = machine.joint("tip_pin"),machine.joint("right_tip_pin"),machine.joint("right_lift_pin")
    local frontOpen=finite(tip) and math.abs(tip)<=5
    local rightOpen=finite(elbow) and finite(lift) and math.abs(elbow)<=5 and lift<=5.5
    local both=frontOpen and rightOpen
    if run then
        local function move(side,id,amount,seconds) return transport(s,side,id,amount,seconds) end
        advanceFlow(s,dt,takeLoose,move,s.open and both,frontOpen,rightOpen)
    end
    if not run then s.status="paused"
    elseif not both then s.status="fold"
    elseif s.reject then s.status="held"
    elseif s.lines[1].blocked or s.lines[2].blocked then s.status="waiting"
    elseif freeVolume(s)<GRAIN then s.status="full"
    else s.status="running" end
end
local candidate, since, candidatePos = nil,0,0
local function readSwitch(pos,tick)
    local up,f,r,valid=decodeRoute(pos)
    local number=f*10+r+(up and 100 or 0)
    -- Do not sort on an intermediate stop when the lever crosses it.
    if not valid then candidate=nil return false end
    if candidate~=number or math.abs(candidatePos-pos)>0.4 then
        candidate,since,candidatePos=number,tick,pos
        return false
    end
    if tick-since<10 then return false end
    if f~=frontGroup or r~=rightGroup then
        if mp.real and not mp.real.fault then seal(mp.real) end
        if mp.view and not mp.view.fault then seal(mp.view) end
        frontGroup,rightGroup=f,r
    end
    return up
end
-- Stream tags are local to this process. A trailing ~ is the plugin's
-- non-physical view of remote grains, including EVERY auxiliary channel.
-- Do not feed a remote sample through a real slot.
local lastTick, nextLookup, nextReport = nil,0,0
local machineName, machineKey, blocked, role = nil,nil,nil,nil
local lastMessage, nextLog = nil,0
local function writeStatus(tick, msg)
    if not machineKey then return end
    local slot = crusher_rocks.open("S1000_K_"..machineKey)
    if slot~=nil then crusher_rocks.stash(slot,"Q1|"..tostring(tick).."|"..msg) end
end
local function status(tick)
    if tick < nextReport then return end
    nextReport=tick+15
    local s=mp.real
    local text="MP | Local | Off"
    if blocked or (s and s.fault) then text="MP STOP | Check S1000 log"
    elseif s then
        local stock=math.max(0,s.stock)
        local state=s.status
        if s.reject then state="held" elseif s.ticket then state="rock pending" end
        local amount = stock>0.0000001 and string.format("%.3f L",stock*1000) or "empty"
        text="MP | Local "..state.." | "..amount
        text=text.." | F "..groupNames[frontGroup].." R "..groupNames[rightGroup]
        if mp.view and mp.view.fault then text=text.." | view off" end
        if tick>=nextLog and (s.input~=s.loggedIn or s.stock~=s.loggedStock or state~=lastMessage) then
            print(string.format("S1000 MP %s player=%d %s in=%.3f out=%.3f local=%.3f L",
                s.name,s.who,state,s.input*1000,(s.lines[1].out+s.lines[2].out)*1000,stock*1000))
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
    print("S1000 MP "..found.." player="..tostring(role).." ready")
    return true
end
local function doPump(s,dt,run,who)
    if not s or s.fault then return end
    local ok,reason=pcall(pump,s,dt,run,who)
    if not ok then
        -- Never retry a transaction after a potentially committed call.
        s.fault,s.open=tostring(reason),false
        print("S1000 MP "..(s.viewOnly and "VIEW" or "REAL").." STOP "..s.fault)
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
            print("S1000 MP VIEW STOP "..tostring(value))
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
            pcall(writeStatus,tick,"MP STOP | Check S1000 log")
        end
        return
    end
    -- One submission per site tick, independent of monitor refresh.
    -- Never replay missed ticks after a hitch or while the site is paused.
    local ok,why=pcall(tickPump,tick,math.min(delta,3)/60,who)
    if not ok then
        blocked=tostring(why)
        print("S1000 MP STOP "..blocked)
    end
end
end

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
    mp.update(dt)
    local selector = machine.joint("selector_pin") or 0
    if selector > 36 then engaged = true end
    if selector < 24 then engaged = false end
    if mp.running~=nil then engaged=mp.running end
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

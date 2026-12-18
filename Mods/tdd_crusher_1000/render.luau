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
local function slope(body)
    local travel = body:forward()
    local pitch = math.rad(17)
    local up = body:up()
    local c, s = math.cos(pitch), math.sin(pitch)
    local zero = {x=0, y=0, z=0}
    return offset(offset(zero,travel,c),up,s), offset(offset(zero,up,c),travel,-s)
end
local function outletPath()
    local pin, lift, outer, base, reach, height, skin, inset, width
    pin = localPoint(0,0.34,4.23)
    lift, outer = machine.body("nose"), machine.body("tip")
    base, reach, height = 3.32, 2.745, 0.245
    skin, inset, width = 0.132, 0, 0.45
    local a, b = slope(lift)
    local d, n = slope(outer)
    local hinge = offset(offset(pin,a,base),b,height)
    local drum = offset(offset(hinge,n,-height),d,reach)
    -- Peel off around the moving head. The collision box ends at its axis.
    return {foot=offset(offset(pin,a,-inset),b,skin), knee=offset(hinge,b,skin-height),
        head=offset(offset(drum,n,skin*0.70),d,0.105), normal=n, width=width}
end
-- Loose material uses feed mode 0. Moving boulders use separate mesh
-- parts until the jaw receives them. Only the front drum can pour.
local function jawMouth()
    -- Top of the fixed apron, 60 mm past the moving tooth line.
    return localPoint(0,2.701080,0.606296)
end
local function feedPath()
    local length = math.sqrt(5.60*5.60 + 2.36*2.36)
    local n = offset(offset({x=0,y=0,z=0},frame:up(),5.60/length),frame:forward(),-2.36/length)
    return {foot=offset(localPoint(0,0.50,-5.92),n,0.148),
        knee=offset(localPoint(0,2.86,-0.32),n,0.148),
        head=jawMouth(),normal=n,width=0.47}
end
local function chuteLip()
    return localPoint(0,0.775,4.65)
end
local function topPath()
    local n = offset(frame:up(),frame:forward(),0.15)
    -- Finished material appears below the jaw tips and lands on the pan.
    return {foot=localPoint(0,1.495,1.149),knee=localPoint(0,1.284,1.268),
        head=chuteLip(),normal=n,width=0.43}
end
local function frontLanding()
    -- Deployed only. The lift sets the landing point. Both hinge
    -- transforms still set the discharge head on the outer section.
    local path = outletPath()
    local d = slope(machine.body("nose"))
    path.knee = offset(path.foot,d,0.64)
    path.foot = chuteLip()
    return path
end

-- The 7.10 m loose feeder runs at 0.65 m/s. Allow 0.517 seconds for
-- loose material inside the jaw before the separate 3.66 m pan path.
local INCLINE = 0.65
local FEED_TIME = 7.104/INCLINE
local TOP_SECONDS = 1.431
local TOP_SPEED = 2.56
local RATE, GRAIN, SWELL = 0.120, 0.00125, 2
local DECK = 1.80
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
    return {clock=0, feedClock=0, credit=0, stock=0, input=0, held=0, wetUntil=0,
        lines={{queue={},channels={},out=0}}, ids={}, rock=0, loose=0, rawFeed=0, flight={}, loads=0, lastCarrier=0, throat=0, carried=0, crushed=0}
end
local function batch()
    return {lots={}, total=0, sent=0}
end
local function seal(s)
    local w = s.window
    if not w then return end
    local q = w.sides[1]
    -- Each batch has the same product rate. Only the raw rock draw
    -- is halved. Output from rock and loose shares this single line.
    q.rate = RATE
    q.ready = w.start + (w.solid and 0.15 or FEED_TIME+0.517) + TOP_SECONDS
    table.insert(s.lines[1].queue,q)
    s.window = nil
end
local function measure(s, name, id, volume, side)
    if s.pending then error("overlapping receipts") end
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
        row = {name=name, id=id, input=0, out={0}, transit={0}, excess={0}}
        s.ids[id] = row
    end
    row.input = row.input + volume
    s.pending = {id=id,left=volume,source=id,factor=1}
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
    if p then
        -- An indivisible rock may exceed the receiving bin. Never
        -- advance more than one tick of it, even after a blockage.
        local budget = RATE*dt/p.factor
        if p.factor == 1 then budget = GRAIN*math.ceil(budget/GRAIN) end
        local room = DECK - (s.stock-p.left-(s.onBelts or 0))
        amount = math.max(0,math.min(p.left/p.factor,budget,room/p.factor))
        -- Consume floating-point residue along with the final solid slice.
        if p.factor == SWELL and amount > 0 and p.left-amount*p.factor < 1e-12 then
            amount = p.left/p.factor
        end
    end
    local solid = p and p.factor == SWELL
    local raw = 0
    if solid then raw = amount end
    if not solid or s.clock <= s.wetUntil then
        local offerVolume = solid and 0 or amount
        local got,_,poured = move(0,offerVolume > 0 and p.source or -1,offerVolume,dt)
        if poured ~= 0 then error("unexpected feeder pour") end
        if not solid then raw = accepted(got,amount) end
    end
    if raw <= 0 then return end
    local a = raw*p.factor
    if s.window and s.window.solid ~= solid then seal(s) end
    if not s.window then s.window = {start=s.clock,raw=0,solid=solid,sides={batch()}} end
    local w = s.window
    w.raw = w.raw+raw
    s.rawFeed = s.rawFeed+raw
    if solid then s.rockFeed=(s.rockFeed or 0)+raw end
    local q = w.sides[1]
    local lot = q.lots[p.id]
    if not lot then
        lot = {id=p.id,total=0,sent=0}
        q.lots[p.id] = lot
    end
    lot.total = lot.total+a
    q.total = q.total+a
    p.left = p.left-a
    if p.left <= 0 then s.pending = nil end
    if not solid then s.wetUntil = s.clock + FEED_TIME+0.40 end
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
-- product ledger until the real front belt issues an acceptance receipt.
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
    if poured ~= 0 then error("unexpected jaw display pour") end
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
        if want > 0 or row.transit[side] > 0 or row.waiting then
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
            -- Keep polling a full outlet even if it refused its first load.
            row.waiting = waiting > 40
            if row.waiting then line.blocked = true end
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
    local travelling = s.throat
    for _,piece in ipairs(s.flight) do travelling = travelling+piece.v end
    if math.abs(s.rock-s.crushed-travelling) > EPS or math.abs(travelling-s.carried) > EPS then
        error("raw rock balance")
    end
    for _,r in pairs(s.ids) do r.queued = 0 end
    if s.pending then s.ids[s.pending.id].queued = s.pending.left end
    local function countDeck(q)
        for id,lot in pairs(q.lots) do
            local left = lot.total-lot.sent
            if left < -EPS then error("overdrawn product id " .. tostring(id)) end
            s.ids[id].queued = s.ids[id].queued+left
        end
    end
    for i,line in ipairs(s.lines) do
        if s.window then countDeck(s.window.sides[i]) end
        for _,q in ipairs(line.queue) do countDeck(q) end
    end
    local held = s.reject and s.reject.volume or 0
    local onboard, hopper, frontOut = held, held, 0
    s.onBelts = 0
    for id,r in pairs(s.ids) do
        local inside = r.queued+r.transit[1]
        local gap = r.input-r.out[1]-inside
        if not finite(gap) or math.abs(gap) > EPS or r.transit[1] < -EPS then
            error("volume mismatch id " .. tostring(id) .. " m3=" .. tostring(gap))
        end
        onboard = onboard+inside
        s.onBelts = s.onBelts+r.transit[1]
        hopper = hopper+r.input
        frontOut = frontOut+r.out[1]
    end
    local combined = s.lines[1].out
    local gap = s.input-combined-onboard
    if not finite(gap) or math.abs(gap) > EPS or math.abs(hopper-s.input) > EPS or
        math.abs(frontOut-s.lines[1].out) > EPS or math.abs(s.loose+s.crushed*SWELL-s.input) > EPS or
        math.abs(onboard-s.stock) > EPS or math.abs(held-s.held) > EPS then
        error("hopper / outlet balance fault m3=" .. tostring(gap))
    end
    s.onboard = onboard
end
-- A continuous bed advances one 0.65 m section per second. Up to nine
-- sections cover the hopper, incline, apron and jaw together. Each full
-- section carries exactly one second of the existing raw jaw draw.
local TRAVEL = 6.60 + 1.00 + 1.00
local ROW_TIME = 1.00
local ROW_RAW = RATE*ROW_TIME/SWELL
local PICKUP = 2*ROW_TIME
local function rockBand(v)
    if v > 0.240 then return 4 end
    if v > 0.130 then return 3 end
    if v > 0.060 then return 2 end
    return 1
end
local function newRow(s,start,v)
    s.lastCarrier=s.lastCarrier%9+1
    s.loads=s.loads+1
    local r={load=s.loads,index=s.lastCarrier,band=rockBand(v),start=start,v=v}
    table.insert(s.flight,r)
    return r
end
local function sendRock(s,body,v)
    local rear = s.flight[#s.flight]
    local start = s.feedClock-PICKUP
    if rear and rear.start+ROW_TIME >= start-EPS then
        -- Join the moving bed at the hopper without resetting its clock.
        rear.v=rear.v+v
    else
        rear=newRow(s,start,v)
    end
    s.carried=s.carried+v
    s.rock=s.rock+v
    print(string.format("C1000 pickup body=%s raw L=%.5f moving row=%d",tostring(body),v*1000,rear.load))
end
local function spreadBed(s)
    local rear = s.flight[#s.flight]
    -- Only the moving tail may carry more than one section. Split off
    -- the excess as belt space opens. Never create stock or fill a gap
    -- after the last piece has already travelled beyond the hopper.
    for i=1,3 do
        if not rear or rear.v <= ROW_RAW+EPS or rear.start+ROW_TIME > s.feedClock+EPS or #s.flight >= 9 then break end
        local extra = rear.v-ROW_RAW
        rear.v=ROW_RAW
        rear=newRow(s,rear.start+ROW_TIME,extra)
    end
end
local function crushAtJaw(s)
    local r = s.flight[1]
    if r and s.feedClock-r.start+EPS >= TRAVEL then
        table.remove(s.flight,1)
        s.throat = s.throat+r.v
        print(string.format("C1000 jaw load=%d arrived L=%.5f waiting L=%.5f",r.load,r.v*1000,s.throat*1000))
    end
    -- Hold the remaining fragments as raw material at the jaw. Only
    -- the jaw is rate limited, independently of the grouping on the belt.
    if s.throat <= 0 or s.pending then return end
    if s.window and not s.window.solid then seal(s) end
    local v = s.throat
    s.throat = 0
    s.carried = math.max(0,s.carried-v)
    s.crushed = s.crushed+v
    measure(s,"gravel",s.gravelId,v*SWELL,1)
    s.pending.factor = SWELL
end
local function advanceFlow(s, elapsed, intake, move, enabled)
    local dt = math.min(0.05,elapsed)
    if dt <= 0 then return end
    s.clock = s.clock+dt
    if s.window and s.clock-s.window.start >= (s.window.solid and 0.10 or 1)-EPS then seal(s) end
    s.feedClock = s.feedClock+dt
    crushAtJaw(s)
    spreadBed(s)
    -- Only the fractional grain credit survives a tick. Never bank unused
    -- throughput while off, refused, full or waiting for material.
    local budget = s.credit+dt*RATE
    local count = math.floor(budget/GRAIN+0.000000001)
    s.credit = budget-count*GRAIN
    if enabled and not s.lines[1].blocked and not s.reject and not s.pending and not s.ticket and count > 0 then
        local limit = math.min(count,math.floor((freeVolume(s)-s.carried*SWELL)/GRAIN))
        if limit > 0 then intake(s,limit) end
    end
    runFeed(s,dt,move)
    showTop(s,dt,move)
    runOutlet(s,1,dt,move)
    if s.firstIn or s.rock > 0 then checkVolume(s) end
end

local function instanceKey(name)
    if type(name) ~= "string" then return nil end
    local prefix, item = "s", name
    if string.sub(name,1,10) == "delivered_" then
        prefix, item = "d", string.sub(name,11)
    end
    if item == "crusher1000" then return prefix .. "x" end
    local suffix = string.match(item,"^crusher1000_(%d+)$")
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
    s.prefix = "C1000_" .. key .. "_" .. tostring(tick)
    s.requests,s.nextCheck=0,0
    s.open,s.logTime,s.nextLog,s.lastInput,s.lastOut=true,0,0,0,0
    s.status = "armed"
    s.channel={{}}
    s.rockId,s.gravelId=api.material("rock"),api.material("gravel")
    s.solidReady=who==0 and not view and finite(s.rockId) and s.rockId>=0 and math.floor(s.rockId)==s.rockId
        and finite(s.gravelId) and s.gravelId>=0 and math.floor(s.gravelId)==s.gravelId and s.rockId~=s.gravelId
    if who==0 and not view and not s.solidReady then print("C1000 MP loose only: check rock/gravel IDs") end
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
    -- A loose ID must resolve to itself. A bedrock token is not pourable.
    if type(name) == "string" and name ~= "rock" and id ~= s.rockId and
        finite(id) and id >= 0 and id == math.floor(id) and
        (not s.ids[id] or s.ids[id].name == name) then
        local ok, expected = pcall(s.api.material,name)
        if ok and expected == id then
            side = 1
        end
    end
    if not finite(v) or v <= 0 then error("invalid loose receipt") end
    s.loose = s.loose+v
    measure(s,name,id,v,side)
    if not side then
        s.open = false
        print("C1000 HELD " .. tostring(name) .. " id=" .. tostring(id) .. " m3=" .. tostring(v) .. " intake locked")
    end
end

-- One reply behind. A scan never asks the plugin to take or fracture a body.
-- Use the last identified body on the next request. No timed dwell.
-- The previous command and its receipt are matched even on pause or drain.
-- Split in the hopper. The installed extension can report a volume
-- and a body ID but cannot give the script the body's shape or orientation.
local BREAK_OVER = 0.400
local SINGLE_LIMIT = 0.520
local function rockStep(s,enabled)
    local old = s.ticket
    if not enabled and not old then
        s.seen = nil
        return
    end
    local target = -1
    local seen = s.seen
    local big = seen and seen.v > BREAK_OVER and not seen.single
    local room = seen and (seen.v+s.carried)*SWELL <= freeVolume(s)+EPS
    if enabled and not s.lines[1].blocked and not old and seen and (big or room) then
        if s.api.material("gravel") ~= s.gravelId or s.api.material("rock") ~= s.rockId then
            error("rock definitions changed")
        end
        target = seen.body
        seen.breaking = big
        s.ticket = seen
        s.seen = nil
    end
    local p,u,f = frame:position(),frame:up(),frame:forward()
    local body,name,id,v,done = s.api.ask(s.main,p.x,p.y,p.z,u.x,u.y,u.z,f.x,f.y,f.z,
        -1.02,0.67,-6.06,1.02,2.87,-2.62,target,big and BREAK_OVER or 1e9,s.skipBody or -1)
    if done == 2 then
        if not old or not old.breaking or body ~= old.body then error("unmatched sizing reply") end
        -- A fracture leaves its daughters in the world. Only individual
        -- later removals can create raw receipts. Do not replay this hit.
        s.ticket,s.seen = nil,nil
        s.lastHit,s.hitVolume = body,old.v
        print(string.format("C1000 size body=%s %.4f L before split | no intake",tostring(body),old.v*1000))
        return
    end
    if done == 1 then
        if not old or body ~= old.body or name ~= "rock" or id ~= s.rockId or
            not finite(v) or v <= 0 or math.abs(v-old.v) > EPS+old.v*0.00001 then
            error("unmatched solid receipt "..tostring(body).." "..tostring(name).." m3="..tostring(v))
        end
        s.ticket,s.seen = nil,nil
        sendRock(s,body,v)
        checkVolume(s)
        return
    end
    if done ~= nil and done ~= 0 then error("unexpected solid response "..tostring(done)) end
    if old then
        -- A miss or a non-removal is never credited. Require fresh scans.
        s.ticket,s.seen = nil,nil
        return
    end
    if s.ticket then return end
    if done == 0 and finite(body) and body >= 0 and name == "rock" and id == s.rockId and finite(v) and v > 0 then
        local unchanged = body == s.lastHit and v > BREAK_OVER and v >= s.hitVolume*0.95
        if unchanged and v > SINGLE_LIMIT then
            s.skipBody,s.seen = body,nil
            print("C1000 unsplit body left whole "..tostring(body))
            return
        end
        -- A small piece that resisted the breaker gets its own feed slot.
        -- Still require a matched removal before admitting any volume.
        if not seen or seen.body ~= body or seen.v ~= v then
            s.seen = {body=body,v=v,single=unchanged}
        end
    else
        s.seen = nil
        if body and body ~= s.ignored then
            s.ignored = body
            print("C1000 solid skipped "..tostring(body).." "..tostring(name).." id="..tostring(id))
        end
    end
end
local function channel(s,side,id)
    local map = s.channel[side]
    if not map[id] then
        -- Each product needs an independent receipt stream.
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
        speed = INCLINE
    elseif side == 3 then
        if not s.topSlot then
            local ok,result = pcall(reserve,s)
            if not ok then
                s.noTop = true
                print("C1000 jaw display unavailable " .. tostring(result))
                return 0,0,0
            end
            s.topSlot = result
        end
        token,speed,low,high = s.topSlot,TOP_SPEED,0.01,0.08
        path = topPath()
    else
        if side ~= 1 then error("invalid outlet") end
        token,index,mode = channel(s,1,id),0,1
        low,high = 0.01,0.055
        path = frontLanding()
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
    local tip = machine.joint("tip_pin")
    if not finite(tip) or math.abs(tip)>11 then s.deployed=false
    elseif math.abs(tip)<=9 then s.deployed=true end
    local ready = s.deployed
    if not s.viewOnly and who==0 then
        -- A pending removal must still be read if the selector was stopped.
        rockStep(s,s.solidReady and run and ready and s.open and not s.reject and dt>0)
    end
    if run and ready then
        local function move(side,id,amount,seconds) return transport(s,side,id,amount,seconds) end
        advanceFlow(s,dt,takeLoose,move,s.open)
    end
    if not run then s.status="paused"
    elseif not ready then s.status="fold"
    elseif s.reject then s.status="held"
    elseif s.lines[1].blocked then s.status="waiting"
    elseif freeVolume(s)<GRAIN then s.status="full"
    else s.status="running" end
end
local function readSwitch(pos,tick)
    return pos>36
end
-- Stream tags are local to this process. A trailing ~ is the plugin's
-- non-physical view of remote grains, including EVERY auxiliary channel.
-- Do not feed a remote sample through a real slot.
local lastTick, nextLookup, nextReport = nil,0,0
local machineName, machineKey, blocked, role = nil,nil,nil,nil
local lastMessage, nextLog = nil,0
local function writeStatus(tick, msg)
    if not machineKey then return end
    local slot = crusher_rocks.open("C1000_K_"..machineKey)
    if slot~=nil then crusher_rocks.stash(slot,"Q1|"..tostring(tick).."|"..msg) end
end
local function status(tick)
    if tick < nextReport then return end
    nextReport=tick+15
    local s=mp.real
    local text="MP | Local | Off"
    if blocked or (s and s.fault) then text="MP STOP | Check C1000 log"
    elseif s then
        local stock=math.max(0,s.stock)+s.carried
        local state=s.status
        if s.reject then state="held" elseif s.ticket then state="rock pending" end
        local amount = stock>0.0000001 and string.format("%.3f L",stock*1000) or "empty"
        text="MP | Local "..state.." | "..amount
        if s.who==0 and not s.solidReady then text=text.." | loose only" end
        if mp.view and mp.view.fault then text=text.." | view off" end
        if tick>=nextLog and (s.input~=s.loggedIn or s.stock~=s.loggedStock or state~=lastMessage) then
            print(string.format("C1000 MP %s player=%d %s in=%.3f out=%.3f local=%.3f L",
                s.name,s.who,state,s.input*1000,(s.lines[1].out)*1000,stock*1000))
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
    print("C1000 MP "..found.." player="..tostring(role).." ready")
    return true
end
local function doPump(s,dt,run,who)
    if not s or s.fault then return end
    local ok,reason=pcall(pump,s,dt,run,who)
    if not ok then
        -- Never retry a transaction after a potentially committed call.
        s.fault,s.open=tostring(reason),false
        print("C1000 MP "..(s.viewOnly and "VIEW" or "REAL").." STOP "..s.fault)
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
            print("C1000 MP VIEW STOP "..tostring(value))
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
            pcall(writeStatus,tick,"MP STOP | Check C1000 log")
        end
        return
    end
    -- One submission per site tick, independent of monitor refresh.
    -- Never replay missed ticks after a hitch or while the site is paused.
    local ok,why=pcall(tickPump,tick,math.min(delta,3)/60,who)
    if not ok then
        blocked=tostring(why)
        print("C1000 MP STOP "..blocked)
    end
end
end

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
    if crusher_rocks.session()==1 then
        -- Only host-confirmed pickups have solid feeder rows on this PC.
        local s = mp.real
        if not s or s.who~=0 then return end
        for i,row in ipairs(stones) do
            local visible=false
            for _,r in ipairs(s.flight) do
                if r.index==i then
                    moveStone(row,r.band,math.min(8.60,s.feedClock-r.start))
                    visible=true
                    break
                end
            end
            if not visible then park(row) end
        end
        return
    end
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
    if viewFailed or not (enabled or viewSlot or mp.real) then return end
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

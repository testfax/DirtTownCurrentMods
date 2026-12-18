-- TDD Industries. Private MP test 1. Solo transfer remains in step.
local frame = machine.body("frame")
local feet = {
    {id="fl", label="front left", side=1, endSign=1},
    {id="fr", label="front right", side=-1, endSign=1},
    {id="rl", label="rear left", side=1, endSign=-1},
    {id="rr", label="rear right", side=-1, endSign=-1},
}
local arms = {"nose", "tip"}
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
local folding, legMode, selected, elapsed, quiet = nil, nil, 1, 0, 0
local leverWarning = false
local function rawLever(name)
    local ok, value = pcall(machine.lever, name)
    if ok and type(value) == "number" then return limit(value) end
    if not leverWarning then
        leverWarning = true
        print("Screener-1000 seat axis reading unavailable for " .. name)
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
    return rawLever(name)
end

-- Angles are degrees relative to the mesh pose. Rates and stops mirror the
-- native hinges. Keep the command in the joint frame, independent of site grade.
local axes = {
    nose        = {lo=-12, hi=9,   rate=5},
    tip         = {lo=0,   hi=150, rate=13},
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
            if name=="tip" and math.abs(pos)<4 then a.goal=0 end
            a.ask = 0
        end
    end
end
local function holdHere()
    for _, name in ipairs(arms) do
        local a = axes[name]
        a.goal = bound(a, a.pos)
        a.manual = false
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
    if math.abs(err) < 0.055 and math.abs(a.speed) < 0.16 then flow = 0 end
    -- Ramp valve demand over 0.20 s. Release faster when braking or reversing.
    local stepSize = dt * ((flow*a.ask <= 0 or math.abs(flow)<math.abs(a.ask)) and 10 or 5)
    a.ask = a.ask + math.max(-stepSize, math.min(stepSize, flow-a.ask))
    if (a.pos <= a.lo and a.ask < 0) or (a.pos >= a.hi and a.ask > 0) then a.ask = 0 end
    rams[name]:ask(a.ask)
end
local stage = nil
local front = {lift=axes.nose, tip=axes.tip}
local function nearGoal(a)
    local tolerance = 0.45
    if stage == "deploy" and a.goal == 0 then
        local isTip = a == axes.tip
        tolerance = isTip and 2.5 or 1.0
    end
    return math.abs(a.pos - a.goal) <= tolerance
end
local function beginFold()
    holdHere()
    front.lift.goal = front.lift.lo
    if folding then
        front.tip.goal = front.tip.hi
        front.phase = "tuck"
        stage = "fold"
        machine.toast("Folding front conveyor")
    else
        front.tip.goal = front.tip.lo
        front.phase = "extend"
        stage = "deploy"
        machine.toast("Deploying front conveyor")
    end
end
local function advanceFront()
    if front.phase == "tuck" then
        if nearGoal(front.tip) and nearGoal(front.lift) then front.phase = "done" end
    elseif front.phase == "extend" then
        if nearGoal(front.tip) then
            front.lift.goal = 0
            front.phase = "raise"
        end
    elseif front.phase == "raise" then
        if nearGoal(front.lift) then front.phase = "done" end
    end
end
local function heightInput(axis, name)
    local value = lever(name)
    if stage or axis.waitForRelease then
        axis.waitForRelease = math.abs(value) > 0.03
        return 0
    end
    return value
end
local function conveyors(dt)
    dt = math.min(0.05, math.max(0,dt))
    readAxes(dt)
    if machine.pressed("stow") then
        if folding == nil then
            -- Resume deployment from an interrupted or reloaded partial fold.
            folding = axes.tip.pos <= 11
        else
            folding = not folding
        end
        beginFold()
    end
    local a = heightInput(axes.nose,"nose_height")
    if stage then
        advanceFront()
        if front.phase == "done" then
            if folding then
                machine.toast("Front belt folded")
            else
                machine.toast("Front belt deployed")
            end
            folding, stage = nil, nil
        end
    else
        manual(axes.nose,a,dt)
        -- Lift the outer section for a higher handoff above the receiving rim.
        if axes.tip.pos<=11 then axes.tip.goal=math.max(0,math.min(6,(axes.nose.goal-5)*1.50)) end
    end
    for _, name in ipairs(arms) do controlRam(name,dt) end
end

local transferState, requested = nil, nil
local retryDelay, setupWarning, lastSeat = 0, nil, false
local restoring = true

-- Metres from the frame origin. Machine +X is left. Use the bodies for
-- orientation only. The lift pin is fixed, the knee moves with the lift.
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
local function showVolume(s,details)
    if s.fault or (not s.firstIn and s.rock == 0) then return end
    local total = s.lines[1].out
    local gap = s.loose+s.rock*SWELL-total-s.onboard-s.carried*SWELL
    print(string.format("C1000 volume L solid=%.5f onFeedRaw=%.5f loose=%.5f product=%.5f front=%.5f onboard=%.5f gap=%.6f",
        s.rock*1000,s.carried*1000,s.loose*1000,s.input*1000,total*1000,s.onboard*1000,gap*1000))
    if details then
        machine.toast(string.format("Jaw %.2f L x2 + loose %.2f L | Front %.2f L | Product inside %.2f L | Raw %.2f L",
            s.crushed*1000,s.loose*1000,total*1000,s.onboard*1000,s.carried*1000))
    end
end
local function beginRateSample(s)
    if not s.meter then s.meter = {time=0, raw=s.rawFeed,rockRaw=s.rockFeed or 0, front=s.lines[1].out} end
end
local function sampleRates(s,dt)
    local m = s.meter
    m.time = m.time+dt
    if m.time+EPS < 1 then return end
    local scale = 1000/m.time
    local feed = (s.rawFeed-m.raw)*scale
    local rock = ((s.rockFeed or 0)-m.rockRaw)*scale
    local a = (s.lines[1].out-m.front)*scale
    if feed > 0 or a > 0 then
        print(string.format("C1000 rate %s %.2fs L/s rawFeed=%.2f solid=%.2f loose=%.2f front=%.2f",s.prefix,m.time,feed,rock,feed-rock,a))
    end
    s.meter = nil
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
local function publishFlight(s)
    if s.noView or (#s.flight == 0 and not s.didView) then return end
    local tick = world.tick()
    if #s.flight > 0 and tick == s.lastView then return end
    if not s.view then
        local slot = s.api.open(s.viewKey)
        if not slot then error("no display slot") end
        for _,entry in ipairs(s.slots) do
            if slot == entry.token then error("display key collision") end
        end
        local saved = s.api.stash(slot)
        if saved and saved ~= "" and string.sub(saved,1,3) ~= "V1|" then error("occupied display") end
        s.view = slot
    end
    local note = "V1|" .. tostring(tick) .. "|"
    for _,r in ipairs(s.flight) do
        local age = math.min(TRAVEL,s.feedClock-r.start)
        note = note .. string.format("%d,%d,%d|",r.index,r.band,math.floor(age*1000+0.5))
    end
    s.api.stash(s.view,note)
    s.didView,s.lastView = #s.flight > 0,tick
end
local function advanceFlow(s, elapsed, intake, move, enabled)
    local dt = math.min(0.05,elapsed)
    if dt <= 0 then return end
    beginRateSample(s)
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
    sampleRates(s,elapsed)
end

-- Automatic intake, single-player only. Never called by render.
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
    for _,k in ipairs({"session","open","stash","grains","belt","material","ask"}) do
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
    s.rockId, s.gravelId = api.material("rock"),api.material("gravel")
    s.solidReady = finite(s.rockId) and s.rockId >= 0 and math.floor(s.rockId) == s.rockId and
        finite(s.gravelId) and s.gravelId >= 0 and math.floor(s.gravelId) == s.gravelId and
        s.rockId ~= s.gravelId
    if not s.solidReady then print("C1000 no valid rock/gravel pair. Loose intake only.") end
    local tick = world.tick()
    if not finite(tick) then error("site tick unavailable") end
    s.prefix = "c1" .. key .. "_" .. tostring(tick)
    s.viewKey = "c1v" .. key
    s.requests = 0
    s.main = reserve(s)
    s.channel = {{}}
    s.open, s.logTime, s.nextLog, s.lastInput, s.lastOut = true, 0, 0, 0, 0
    s.status = "armed"
    print("C1000 armed " .. name .. " slot " .. s.prefix .. " | solo, session only")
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
        mode,material,amount,low,high,k.x,k.y,k.z)
    if got == nil and amount == 0 then got = 0 end
    return got, waiting or 0, poured or 0
end
local function litres(m3)
    return math.max(0,m3)*1000
end
local function reportFlow(s,details)
    showVolume(s,details)
    if details then
        print(string.format("C1000 pickup open=%s calls=%d scans=%d upper=%.3f L loose=%.3f L last solid=%s",
            tostring(s.open),s.requests,s.scans or 0,(s.upper or 0)*1000,s.loose*1000,tostring(s.seen and s.seen.body)))
    end
    local a = s.lines[1].out
    print(string.format("C1000 %s %s L rawFeed=%.4f belt=%.4f front=%.4f held=%.4f stock=%.4f",
        s.prefix,s.status,s.rawFeed*1000,litres(s.onBelts or 0),a*1000,s.held*1000,litres(s.stock)))
    if details then
        for _,r in pairs(s.ids) do
            print(string.format("C1000 %s id=%d L product=%.5f front=%.5f stock=%.5f",
                r.name,r.id,r.input*1000,r.out[1]*1000,litres(r.input-r.out[1])))
        end
        if s.fault then print("C1000 STOP " .. s.fault) end
    end
    s.lastInput,s.lastOut,s.lastStatus = s.input,a,s.status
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
    local selector = machine.joint("selector_pin") or 0
    if selector > 36 then s.engaged = true end
    if selector < 24 then s.engaged = false end
    local run = requested and s.engaged and (not seated or machine.running())
    local tip = machine.joint("tip_pin")
    -- Keep flowing through small tip deflections. Any commanded fold
    -- closes immediately. The outer section rises up to 6 degrees in work.
    if stage or not finite(tip) or math.abs(tip)>11 then s.deployed=false
    elseif math.abs(tip)<=9 then s.deployed=true end
    local ready = s.deployed
    rockStep(s,s.solidReady and run and ready and s.open and not s.reject and dt > 0)
    if run and ready then
        local function move(side,id,amount,seconds)
            return transport(s,side,id,amount,seconds)
        end
        advanceFlow(s,dt,takeLoose,move,s.open)
    else
        s.meter = nil
    end
    if not s.noView and (#s.flight > 0 or s.didView) then
        local visible,reason = pcall(publishFlight,s)
        if not visible then
            s.noView = true
            print("C1000 feeder display unavailable "..tostring(reason))
        end
    end
    if not run then s.status = "paused"
    elseif not ready then s.status = "fold"
    elseif s.reject then s.status = "held"
    elseif s.lines[1].blocked then s.status = "waiting"
    elseif freeVolume(s) < GRAIN then s.status = "full"
    elseif seated then s.status = "running"
    else s.status = "unseated" end
    if s.logTime >= s.nextLog and (s.lastInput ~= s.input or s.lastOut ~= s.lines[1].out
        or s.lastStatus ~= s.status) then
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
        requested = lever >= 30
        restoring = false
        stage,legMode = nil,nil
        folding = nil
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
    local slot = crusher_rocks.open("C1000_K_"..key)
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
                print("C1000 intake unavailable " .. reason)
                if seated then machine.toast("Intake unavailable. Check C1000 log.") end
            end
            return
        end
        if not seated then print("C1000 resumed " .. value.name .. " from selector") end
        transferState = value
        transferState.nextCheck = 0
        if seated and not transferState.solidReady then machine.toast("Loose only. Check rock and gravel IDs with K.") end
    end
    if not transferState or transferState.fault then return end
    local ok, reason = pcall(runTransfer,transferState,dt,seated)
    if not ok then
        -- A call may have committed before returning an error. Never replay it.
        transferState.fault, transferState.status, transferState.open = tostring(reason), "fault", false
        print("C1000 STOP uncertain transfer. No retry. " .. transferState.fault)
        reportFlow(transferState,false)
        if seated then machine.toast("Transfer stopped. Check C1000 log.") end
    end
end
local function preview()
    return "Front only | solid rock to gravel x2 | loose x1"
end

-- K also measures a two-second span. The first and last instantaneous
-- samples alone can land at the same point of the rocking cycle.
local recording = nil
local sampleNames = arms
-- Two independently driven slider axes per corner, both in metres.
-- Top of the shoe socket at rest is y=-0.44, sole y=-0.60.
local BEAM,STROKE = 0.64,1.23
local function station(f)
    if f.endSign > 0 then return 2.590 end
    return -3.240
end
local function surface(p)
    local h = terrain.height(p.x,p.z)
    if not finite(h) then error("terrain unavailable") end
    return h
end
local function soleReading(f,extension)
    if not terrain or type(terrain.height) ~= "function" then return nil end
    local x = (1.290+angle("leg_"..f.id))*f.side
    local z = station(f)
    local foot = localPoint(x,-0.600-extension,z)
    local high = surface(foot)
    local gap = foot.y-high
    for _,a in ipairs({-0.37,0,0.37}) do
        for _,b in ipairs({-0.37,0,0.37}) do
            local p = localPoint(x+a,-0.600-extension,z+b)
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
    local line = "C1000 pad min gap mm"
    for _,f in ipairs(feet) do
        local r = footReading(f,angle("pad_"..f.id))
        local value = "n/a"
        if r then value = string.format("%.0f",1000*r.gap) end
        line = line .. " " .. f.id .. "=" .. value
    end
    if transferState then line = line .. string.format(" sweep=%.3f L",1000*(transferState.swept or 0)) end
    print(line)
end
local function motionSample(dt)
    if recording == nil then return end
    local s = recording
    for _, name in ipairs(sampleNames) do
        local a = axes[name]
        local p = a.pos
        local m = s[name]
        if m == nil then
            m = {lo=p, hi=p, flow=0}
            s[name] = m
        end
        m.lo = math.min(m.lo,p)
        m.hi = math.max(m.hi,p)
        m.flow = math.max(m.flow, math.abs(a.ask))
    end
    s.time = s.time + dt
    if s.time >= 2 then
        print(string.format("C1000 span 2s deg front %.3f tip %.3f peak lift demand %.3f",
            s.nose.hi-s.nose.lo,s.tip.hi-s.tip.lo,s.nose.flow))
        reportFeet()
        if transferState then reportFlow(transferState,true) end
        local names = not transferState and s.apiNames or ""
        for i=1,#names,150 do print("C1000 API " .. string.sub(names,i,i+149)) end
        recording = nil
    end
end

-- Runs only on K. Query site definitions. Never open a machine slot.
local function reportSite()
    local api = crusher_rocks
    local fields = {"material", "grains", "ask", "belt", "open", "session", "stash"}
    local missing = {}
    for _, key in ipairs(fields) do
        if type(api) ~= "table" or type(api[key]) ~= "function" then
            table.insert(missing, key)
        end
    end
    local visible = #fields - #missing
    local summary = "crusher_rocks " .. visible .. "/" .. #fields
    if #missing > 0 then summary = summary .. " missing " .. table.concat(missing, ",") end
    print("C1000 v1.0.2 " .. summary)

    -- Only the name lookup may run. Zero can be a number returned by the site.
    local function readID(key)
        if type(api) ~= "table" or type(api.material) ~= "function" then return "n/a" end
        local ok, id = pcall(api.material, key)
        if not ok then return "error" end
        if id == nil then return "nil" end
        if type(id) ~= "number" then return "unexpected" end
        return tostring(id)
    end

    print("C1000 site rock=" .. readID("rock") .. " gravel=" .. readID("gravel"))
    return "Plugin " .. visible .. "/" .. #fields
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
    if s.fault then return "Transfer fault. Check C1000 log." end
    if s.reject then return string.format("Intake locked | %.3f L held",1000*s.held) end
    if s.ticket then return "Checking rock pickup" end
    if s.carried > 0.0000001 then
        return string.format("%s | %.3f L rock on feeder | %.3f L onboard",s.status,1000*s.carried,1000*math.max(0,s.stock))
    end
    if s.stock > 0.0000001 then
        return string.format("%s | %.3f L onboard",s.status,1000*s.stock)
    end
    return s.status .. " | Path clear"
end

local function probe()
    print(string.format("BELT input parked=%s engine=%s stage=%s steer=%.2f LSx=%.2f LSy=%.2f RSx=%.2f RSy=%.2f arrows=%.2f lift=%.2f ask=%.2f",
        tostring(parked),tostring(machine.running()),tostring(stage),rawLever("steer"),rawLever("belt_x"),
        rawLever("left_height"),rawLever("look_x_lock"),rawLever("look_y_lock"),rawLever("nose_height"),lever("nose_height"),axes.nose.ask or 0))
    recording = {time=0}
    print("C1000 " .. preview())
    local checked, result = pcall(reportSite)
    if not checked then
        result = "Plugin check failed"
        print("C1000 site check failed. No payload operation.")
    end
    print(string.format("C1000 selector %.1f deg (0 off, 60 on), engine %s", machine.joint("selector_pin") or 0, tostring(machine.running())))
    local keys = {}
    local ok = pcall(function()
        for k,v in pairs(machine) do
            if type(v) == "function" then table.insert(keys, tostring(k)) end
        end
    end)
    table.sort(keys)
    -- The game drops lines after ten prints per second and truncates long lines.
    local l, p = tilt()
    local status = "hold"
    if stage then status = front.phase end
    print(string.format("C1000 v1.0.2 speed %.2f m/s, pitch %.2f deg, left rise %.2f deg, stage %s",
        machine.forward_speed(), math.deg(math.asin(limit(p))), math.deg(math.asin(limit(l))), status))
    for i=1,#arms,2 do
        local line = "C1000 deg / target / deg per s"
        for j=i,i+1 do
            local name = arms[j]
            local a = axes[name]
            line = line .. string.format("  %s %.2f / %.2f / %.2f",name,angle(name),a.goal or angle(name),
                machine.joint_speed(name.."_pin") or 0)
        end
        print(line)
    end
    local pads = "C1000 beam m / jack m / touching"
    for _, f in ipairs(feet) do
        pads = pads .. string.format("  %s %.2f / %.2f / %s",f.id,angle("leg_"..f.id),angle("pad_"..f.id),tostring(contact(f.pad)))
    end
    print(pads)
    local names = ok and table.concat(keys,", ") or "enumeration unavailable"
    recording.apiNames = names
    machine.toast(intakeStatus() .. " | Rock x2 | " .. result)
end

-- Keep the tracks loaded. Measure each pad independently at the current slope.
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
        for _,f in ipairs(feet) do
            f.reading,f.stop,f.seated = nil,nil,nil
        end
        sampleTimer = 0
        legMode,elapsed = "down",0
    elseif legMode == "up" and clear then legMode,elapsed = "in",0
    elseif legMode == "in" and closed then
        legMode = nil
        machine.toast("Outriggers stowed")
    end
    local done = true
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
                f.reading = footReading(f,f.extension)
                if f.reading then
                    local gap = f.reading.gap
                    -- Hold the measured stroke after seating. No common datum,
                    -- tilt correction or continual jacking into soft terrain.
                    if not f.stop and gap <= 0.005 then
                        f.stop = math.max(0,f.extension+gap+0.004)
                        f.seated = f.stop
                    elseif f.stop and gap > 0.012 then
                        -- Follow small settling movements without chasing a lifted track.
                        f.stop = math.min(STROKE, f.seated+0.040, f.extension+gap)
                    elseif f.stop and gap < -0.028 then
                        f.stop = math.max(0,f.extension+gap+0.008)
                    end
                end
            end
            if f.stop then
                down = valve(f.stop,f.extension)
                if math.abs(f.stop-f.extension)>0.006 then done=false end
            elseif f.reading and legMode=="down" then
                down = math.min(1,math.max(0.07,f.reading.gap*6))
                done=false
            else
                done=false
            end
            if not f.reading or f.reading.gap>0.015 then done=false end
        end
        if f.extension>=STROKE and down>0 or f.extension<=0 and down<0 then down=0 end
        rams["leg_"..f.id]:ask(lateral)
        rams["pad_"..f.id]:ask(down)
    end
    if legMode=="down" then
        quiet = done and quiet+dt or 0
        if quiet>0.75 or elapsed>18 then
            legMode = "hold"
            if quiet>0.75 then machine.toast("Pads seated. Holding slope.")
            else machine.toast("Support incomplete. K checks gaps. N selects manual trim.") end
        end
    end
end
-- This real panel selector has its own valve and detents. Its angle carries
-- the work setting across seat changes and into the render state.
local clutch = machine.ram("selector_ram")
-- Work request is shared with the transfer controller above.
local function setWork(seated)
    local leverAngle = machine.joint("selector_pin") or 0
    if restoring then requested = leverAngle >= 30 end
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
            elseif transferState.fault or transferState.reject then machine.toast("Intake locked. Check C1000 log.")
            else machine.toast("Belts running. K shows material status.") end
        else
            machine.toast("Stopping jaw and belts. Transfer paused.")
        end
    end
    local flow = 0
    if machine.running() then
        if requested and leverAngle < 59 then flow = 1 end
        if not requested and leverAngle > 1 then flow = -1 end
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
    if seated and machine.pressed("screen") then probe() end
    if not seated or not machine.running() then
        transferStep(dt,seated)
        recording = nil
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

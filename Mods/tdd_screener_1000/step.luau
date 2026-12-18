-- TDD Industries. Private MP test 1. Solo transfer remains in step.
local frame = machine.body("frame")
local feet = {
    {id="fl", label="front left", side=1, endSign=1},
    {id="fr", label="front right", side=-1, endSign=1},
    {id="rl", label="rear left", side=1, endSign=-1},
    {id="rr", label="rear right", side=-1, endSign=-1},
}
local arms = {"nose", "tip", "right_lift", "right_tip"}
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
    if name=="soil_height" then
        local arrow = rawLever(name)
        if math.abs(arrow)>0.03 then return arrow end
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
    nose        = {lo=-12, hi=9,   rate=5},
    tip         = {lo=0,   hi=150, rate=13},
    right_tip   = {lo=0,   hi=175, rate=13},
    right_lift  = {lo=-8,  hi=76,  rate=5},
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
            if (name=="tip" or name=="right_tip") and math.abs(pos)<4 then a.goal=0 end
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
-- Both lifts are pinned directly to the chassis. The front folds on itself.
-- The right hinge lifts the doubled belt only after the tip has tucked.
local stage = nil
local front = {lift=axes.nose, tip=axes.tip}
local starboard = {lift=axes.right_lift, tip=axes.right_tip}
local function nearGoal(a)
    local tolerance = 0.45
    if stage == "deploy" and a.goal == 0 then
        local isTip = a == axes.tip or a == axes.right_tip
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
        starboard.tip.goal = starboard.tip.hi
        starboard.phase = "tuck"
        stage = "fold"
        machine.toast("Folding tips, then raising the right conveyor")
    else
        front.tip.goal = front.tip.lo
        front.phase = "extend"
        starboard.lift.goal = 0
        starboard.phase = "lower"
        stage = "deploy"
        machine.toast("Lowering the right conveyor before extending")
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
local function advanceRight()
    local lift = starboard.lift
    local tip = starboard.tip
    if starboard.phase == "tuck" then
        if tip.pos >= 174.5 then
            lift.goal = lift.hi
            starboard.phase = "upright"
        end
    elseif starboard.phase == "upright" then
        if nearGoal(lift) and nearGoal(tip) then starboard.phase = "done" end
    elseif starboard.phase == "lower" then
        if nearGoal(lift) then
            tip.goal = tip.lo
            starboard.phase = "extend"
            print(string.format("S1000 right extend, lift %.2f, tip %.2f -> 0", lift.pos, tip.pos))
        end
    elseif starboard.phase == "extend" then
        if nearGoal(tip) and nearGoal(lift) then starboard.phase = "done" end
    end
end
-- A height input used to cancel both sequences and capture both tip angles.
-- L owns the motion until completion or reversal. Never replay a held key.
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
            folding = math.max(axes.tip.pos,axes.right_tip.pos) <= 5 and axes.right_lift.pos <= 5.5
        else
            folding = not folding
        end
        beginFold()
    end
    local a = heightInput(axes.nose,"nose_height")
    local c = heightInput(axes.right_lift,"soil_height")
    if stage then
        advanceFront()
        advanceRight()
        if front.phase == "done" and starboard.phase == "done" then
            if folding then
                machine.toast("Conveyors folded")
            else
                machine.toast("Conveyors deployed")
            end
            folding, stage = nil, nil
        end
    else
        manual(axes.nose,a,dt)
        manual(axes.right_lift,c,dt)
        -- Above the normal working arc the return must stay doubled.
        if axes.right_lift.manual and axes.right_tip.pos < 174.5 then
            axes.right_lift.goal = math.min(4,axes.right_lift.goal)
        end
    end
    for _, name in ipairs(arms) do controlRam(name,dt) end
end

-- Selections apply only to new receipts. Zero is a valid site ID.
local groupNames = {"Ores", "Dirt", "Sand", "Gravel"}
local frontGroup, rightGroup = 4, 2
local groups = {
    rusty_ore=1, rusty_ore_2=1, blue_ore_2=1, quartz=1, quartz_gravel=1,
    dirt=2, sand=3, gravel=4,
    topsoil=0, clay=0, moraine=0, duff=0, rock=0, concrete=0,
    roadmix=0, asphalt=0, snow=0, ice=0,
}
local function destination(id)
    local g = groups[id]
    if g == nil then return "unknown" end
    if g == frontGroup then return "front" end
    if g == rightGroup then return "right" end
    return "right (other)"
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
local function showVolume(s,details)
    if s.fault or not s.firstIn then return end
    local a,b = s.lines[1].out,s.lines[2].out
    local total = a+b
    local gap = s.input-total-s.onboard
    print(string.format("S1000 volume L hopper=%.5f front=%.5f right=%.5f combined=%.5f onboard=%.5f gap=%.6f",
        s.input*1000,a*1000,b*1000,total*1000,s.onboard*1000,gap*1000))
    if details then
        machine.toast(string.format("Taken %.3f L | Out %.3f + %.3f = %.3f L | On board %.3f L",
            s.input*1000,a*1000,b*1000,total*1000,s.onboard*1000))
    end
end

-- Log actual volumes per running second, including grain and pour timing.
-- Clear an interrupted interval on pause. Do not use these readings as stock.
local function beginRateSample(s)
    if not s.meter then
        s.meter = {time=0, input=s.input, front=s.lines[1].out, right=s.lines[2].out}
    end
end
local function sampleRates(s,dt)
    local m = s.meter
    m.time = m.time+dt
    if m.time+EPS < 1 then return end
    local scale = 1000/m.time
    local hopper = (s.input-m.input)*scale
    local a = (s.lines[1].out-m.front)*scale
    local b = (s.lines[2].out-m.right)*scale
    if hopper > 0 or a+b > 0 then
        print(string.format("S1000 rate %s %.2fs L/s hopper=%.2f front=%.2f right=%.2f combined=%.2f capacity=%.2f",
            s.prefix,m.time,hopper,a,b,a+b,RATE*1000))
    end
    s.meter = nil
end
local function advanceFlow(s, elapsed, intake, move, enabled, frontOpen, rightOpen)
    local dt = math.min(0.05,elapsed)
    if dt <= 0 then return end
    beginRateSample(s)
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
    s.prefix = "s1" .. key .. "_" .. tostring(tick)
    s.requests = 0
    s.main = reserve(s)
    s.channel = {{},{}}
    s.open, s.logTime, s.nextLog, s.lastInput, s.lastOut = true, 0, 0, 0, 0
    s.status = "armed"
    print("S1000 armed " .. name .. " slot " .. s.prefix .. " | solo, session only")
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
        mode,material,amount,low,high,k.x,k.y,k.z)
    if got == nil and amount == 0 then got = 0 end
    return got, waiting or 0, poured or 0
end
local function litres(m3)
    return math.max(0,m3)*1000
end
local function reportFlow(s,details)
    showVolume(s,details)
    local on = 0
    for _,r in pairs(s.ids) do on = on+r.transit[1]+r.transit[2] end
    local a,b = s.lines[1].out,s.lines[2].out
    print(string.format("S1000 %s %s L in=%.4f feed+decks=%.4f belts=%.4f front=%.4f right=%.4f held=%.4f stock=%.4f",
        s.prefix,s.status,1000*s.input,litres(s.stock-on-s.held),1000*on,1000*a,1000*b,1000*s.held,litres(s.stock)))
    if details then
        print(string.format("S1000 seat=%s engine=%s lever=%.1f work=%.2fs slots=%d intakeCalls=%d",
            tostring(machine.occupied()),tostring(machine.running()),machine.joint("selector_pin") or 0,s.clock,#s.slots,s.requests))
        if s.firstIn then
            local function since(t)
                if not t then return "-" end
                return string.format("%.2f",t-s.firstIn)
            end
            print("S1000 seconds from first intake, belt entry/pour F " .. since(s.lines[1].firstAccepted) ..
                "/" .. since(s.lines[1].firstPour) .. " R " .. since(s.lines[2].firstAccepted) ..
                "/" .. since(s.lines[2].firstPour))
        end
        for _,r in pairs(s.ids) do
            print(string.format("S1000 %s id=%d L in=%.5f onF=%.5f onR=%.5f outF=%.5f outR=%.5f stock=%.5f",
                r.name,r.id,r.input*1000,r.transit[1]*1000,r.transit[2]*1000,r.out[1]*1000,r.out[2]*1000,
                litres(r.input-r.out[1]-r.out[2])))
        end
        if s.fault then print("S1000 STOP " .. s.fault) end
    end
    s.lastInput,s.lastOut,s.lastStatus = s.input,a+b,s.status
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
    local tip, elbow, lift = machine.joint("tip_pin"),machine.joint("right_tip_pin"),machine.joint("right_lift_pin")
    local frontOpen = finite(tip) and math.abs(tip) <= 5
    local rightOpen = finite(elbow) and finite(lift) and math.abs(elbow) <= 5 and lift <= 5.5
    local both = not stage and frontOpen and rightOpen
    if run then
        local function move(side,id,amount,seconds)
            return transport(s,side,id,amount,seconds)
        end
        advanceFlow(s,dt,takeLoose,move,s.open and both,frontOpen and not stage,rightOpen and not stage)
    end
    if not run then
        s.meter = nil
        s.status = "paused"
    elseif not both then s.status = "fold"
    elseif s.reject then s.status = "held"
    elseif s.lines[1].blocked or s.lines[2].blocked then s.status = "waiting"
    elseif freeVolume(s) < GRAIN then s.status = "full"
    elseif seated then s.status = "running"
    else s.status = "unseated" end
    if s.logTime >= s.nextLog and (s.lastInput ~= s.input or s.lastOut ~= s.lines[1].out+s.lines[2].out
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
local function routeTarget(on)
    for k,pair in ipairs(pairsByStop) do
        if pair[1]==frontGroup and pair[2]==rightGroup then
            local distance=(k-1)*2.25
            return on and (60-distance) or distance
        end
    end
    error("invalid route pair")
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
        requested,frontGroup,rightGroup = decodeRoute(lever)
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
    local slot = crusher_rocks.open("S1000_K_"..key)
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
                print("S1000 intake unavailable " .. reason)
                if seated then machine.toast("Intake unavailable. Check S1000 log.") end
            end
            return
        end
        if not seated then print("S1000 resumed " .. value.name .. " from selector") end
        transferState = value
        transferState.nextCheck = 0
    end
    if not transferState or transferState.fault then return end
    local ok, reason = pcall(runTransfer,transferState,dt,seated)
    if not ok then
        -- A call may have committed before returning an error. Never replay it.
        transferState.fault, transferState.status, transferState.open = tostring(reason), "fault", false
        print("S1000 STOP uncertain transfer. No retry. " .. transferState.fault)
        reportFlow(transferState,false)
        if seated then machine.toast("Transfer stopped. Check S1000 log.") end
    end
end

local function preview()
    return "Front " .. groupNames[frontGroup] .. ", right " ..
        groupNames[rightGroup] .. " + other known"
end
local function chooseGroups()
    local changed = false
    if machine.pressed("front_group") then
        local old = frontGroup
        frontGroup = frontGroup % 4 + 1
        if frontGroup == rightGroup then rightGroup = old end
        changed = true
    end
    if machine.pressed("right_group") then
        local old = rightGroup
        rightGroup = rightGroup % 4 + 1
        if rightGroup == frontGroup then frontGroup = old end
        changed = true
    end
    if changed then
        if transferState then seal(transferState) end
        machine.toast(preview())
    end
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
    local line = "S1000 pad min gap mm"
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
        print(string.format("S1000 span 2s deg front %.3f right %.3f tips %.3f/%.3f peak lift demand %.3f/%.3f",
            s.nose.hi-s.nose.lo, s.right_lift.hi-s.right_lift.lo,
            s.tip.hi-s.tip.lo, s.right_tip.hi-s.right_tip.lo, s.nose.flow, s.right_lift.flow))
        reportFeet()
        if transferState then reportFlow(transferState,true) end
        local names = not transferState and s.apiNames or ""
        for i=1,#names,150 do print("S1000 API " .. string.sub(names,i,i+149)) end
        recording = nil
    end
end

-- Runs only on K. Query site definitions. Never open a machine slot.
local function reportSite()
    local api = crusher_rocks
    local fields = {"material", "grains", "belt", "open", "session", "stash"}
    local missing = {}
    for _, key in ipairs(fields) do
        if type(api) ~= "table" or type(api[key]) ~= "function" then
            table.insert(missing, key)
        end
    end
    local visible = #fields - #missing
    local summary = "crusher_rocks " .. visible .. "/" .. #fields
    if #missing > 0 then summary = summary .. " missing " .. table.concat(missing, ",") end
    print("S1000 v1.0.2 " .. summary)

    -- Only the name lookup may run. Zero can be a number returned by the site.
    local function readID(key)
        if type(api) ~= "table" or type(api.material) ~= "function" then return "n/a" end
        local ok, id = pcall(api.material, key)
        if not ok then return "error" end
        if id == nil then return "nil" end
        if type(id) ~= "number" then return "unexpected" end
        return tostring(id)
    end

    local ores = {}
    for _, key in ipairs({"rusty_ore", "rusty_ore_2", "blue_ore_2", "quartz", "quartz_gravel"}) do
        table.insert(ores, key .. "=" .. readID(key))
    end
    print("S1000 site Ores -> " .. destination("rusty_ore") .. " | " .. table.concat(ores, " "))
    local bulk = {}
    for _, key in ipairs({"dirt", "gravel", "sand"}) do
        table.insert(bulk, key .. "=" .. readID(key) .. " -> " .. destination(key))
    end
    print("S1000 site " .. table.concat(bulk, " | "))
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
    if s.fault then return "Transfer fault. Check S1000 log." end
    if s.reject then return string.format("Intake locked | %.3f L held",1000*s.held) end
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
    if transferState then
        print(string.format("S1000 pickup open=%s taken=%.2f L floor=%.2f L upper=%.2f L scans=%d calls=%d",
            tostring(transferState.open),1000*transferState.input,1000*(transferState.swept or 0),1000*(transferState.upper or 0),transferState.scans or 0,transferState.requests))
    end
    print("S1000 " .. preview())
    local checked, result = pcall(reportSite)
    if not checked then
        result = "Plugin check failed"
        print("S1000 site check failed. No payload operation.")
    end
    print(string.format("S1000 selector %.1f deg (0 off, 60 on), engine %s", machine.joint("selector_pin") or 0, tostring(machine.running())))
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
    if stage then status = front.phase.."/"..starboard.phase end
    print(string.format("S1000 v1.0.2 speed %.2f m/s, pitch %.2f deg, left rise %.2f deg, stage %s",
        machine.forward_speed(), math.deg(math.asin(limit(p))), math.deg(math.asin(limit(l))), status))
    for i=1,#arms,2 do
        local line = "S1000 deg / target / deg per s"
        for j=i,i+1 do
            local name = arms[j]
            local a = axes[name]
            line = line .. string.format("  %s %.2f / %.2f / %.2f",name,angle(name),a.goal or angle(name),
                machine.joint_speed(name.."_pin") or 0)
        end
        print(line)
    end
    local pads = "S1000 beam m / jack m / touching"
    for _, f in ipairs(feet) do
        pads = pads .. string.format("  %s %.2f / %.2f / %s",f.id,angle("leg_"..f.id),angle("pad_"..f.id),tostring(contact(f.pad)))
    end
    print(pads)
    local names = ok and table.concat(keys,", ") or "enumeration unavailable"
    recording.apiNames = names
    machine.toast(intakeStatus() .. " | " .. groupNames[frontGroup] .. " front, " .. groupNames[rightGroup] .. " + others right")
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
            elseif transferState.fault or transferState.reject then machine.toast("Intake locked. Check S1000 log.")
            else machine.toast("Belts running. K shows material status.") end
        else
            machine.toast("Stopping screen and belts. Transfer paused.")
        end
    end
    local flow = 0
    if mpIsOnline then
        if seated and machine.running() then chooseGroups() end
        if machine.running() then flow = toward(routeTarget(requested)-leverAngle,0.20) end
        clutch:ask(flow)
        return
    end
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
    if seated and not mpIsOnline then chooseGroups() end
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

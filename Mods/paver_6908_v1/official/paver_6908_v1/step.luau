-- PAVER 6908 V2.1 | Dirt Town Mod Loader 4.0.1 | Public 25c710534b58 (Steam 27366926)
-- Native paving with host-authoritative multiplayer.

local hopper_m3 = 0.0
local thickness = 0.10
local asphalt_mat_id = 3
local last_pave_x = nil
local last_pave_z = nil
local last_lx = nil
local last_lz = nil
local last_rx = nil
local last_rz = nil
local last_target_y = nil
local last_slope_f = 0.0
local target_roll_deg = 0.0
local was_grade_active = false
local lift_override_s = 0.0
local tick_counter = 0
local was_occupied = false
local was_pave_on = false
local pave_count = 0
local fallback_notified = false

local function notify(msg)
    if #msg > 62 then msg = string.sub(msg, 1, 62) end
    if machine.toast then machine.toast(msg) end
end

local function get_money()
    if paver and paver.money then
        local v = paver.money()
        if v ~= nil then return v end
    end
    if world and world.money then return world.money() end
    return nil
end

local function add_money(delta)
    if paver and paver.add_money then
        local v = paver.add_money(delta)
        if v ~= nil then return v end
    end
    if world and world.add_money then return world.add_money(delta) end
    return nil
end

-- Fallback asphalt strip via optional `terrain` API (if bridge DLL is blocked/unavailable)

-- Check both shoulders two ticks after placement. Terrain writes are deferred.
local seams = {}
local function pavement(x,z,h)
    if not h or not terrain.material then return false end
    local name = terrain.material(x,h-0.008,z)
    return name == "asphalt"
end
local function finishEdge(x,z,ux,uz,dy)
    local h = terrain.height(x,z)
    if not pavement(x,z,h) then return end
    local a,b = terrain.height(x-ux,z-uz),terrain.height(x+ux,z+uz)
    if not a or not b or math.abs(b-a-2*dy)>0.018 then return end
    local goal = (a+b)*0.5
    if h-goal < 0.006 or h-goal > 0.045 then return end
    if pavement(x-ux,z-uz,a) and pavement(x+ux,z+uz,b) then
        terrain.flatten(x,z,0.19,goal)
    end
end
local function finishSeams(guest)
    for i=#seams,1,-1 do
        local q=seams[i]
        if guest or tick_counter>=q.due then
            table.remove(seams,i)
            if not guest and terrain and terrain.height and terrain.material and terrain.flatten then
                finishEdge(q.x,q.z,q.u,q.v,q.dy)
                finishEdge(q.l,q.r,q.u,q.v,q.dy)
            end
        end
    end
end
local function queueSeam(x,z,l,r,fx,fz,yr,yl)
    if not (terrain and terrain.material and terrain.flatten and terrain.height) then return end
    local dx,dz=l-x,r-z
    local span=math.sqrt(dx*dx+dz*dz)
    if span<0.2 then return end
    local t=0.40/span
    table.insert(seams,{due=tick_counter+2,x=x-fx*0.18,z=z-fz*0.18,l=l-fx*0.18,r=r-fz*0.18,u=dx*t,v=dz*t,dy=(yl-yr)*t})
end
local function pave_strip_fallback(rx, rz, lx, lz, fx, fz, step_len, target_y_r, thick, target_y_l)
    if not (terrain and terrain.fill and terrain.flatten and terrain.height) then return 0.0 end
    local ux, uz = lx - rx, lz - rz
    local span = math.sqrt(ux * ux + uz * uz)
    if span < 0.2 or span > 10.0 then return 0.0 end
    local steps = math.max(4, math.ceil(span / 0.42))
    local vol = 0.0
    for i = 0, steps do
        local t = i / steps
        local wx = rx + ux * t - fx * 0.18
        local wz = rz + uz * t - fz * 0.18
        local ty = target_y_r + (target_y_l - target_y_r) * t
        local cur_y = terrain.height(wx, wz)
        if cur_y ~= nil then
            local want_y = math.max(cur_y-0.15, math.min(ty, cur_y + thick + 0.12))
            local need = want_y-cur_y
            local existing = pavement(wx,wz,cur_y)
            if not existing or need > 0.006 then
                local add_h = existing and math.min(0.25,need) or math.max(0.06,math.min(0.25,need+0.04))
                local added = terrain.fill(wx,wz,0.34,add_h,asphalt_mat_id) or 0.0
                if added > 0 then
                    terrain.flatten(wx,wz,0.34,want_y)
                    vol = vol + added
                end
            end
        end
    end
    return vol
end

local lastRoll=nil
local lastDown=nil
local anchorX,anchorZ,anchorY,anchorMode,roadSlope
local lastGoal,lastMode,lastDepth=nil,nil,nil
local sentL,sentR,sendTick,pending=nil,nil,-100,false
local function publishWidth(occupied,l,r,tick,force,body,box,hold,err,depth,screed_deg)
    if not occupied then anchorX=nil;roadSlope=nil; sentL=nil; sentR=nil;pending=false;return end
    if type(l)~="number" or type(r)~="number" or not body then return end
    local left=math.clamp(math.floor(l*1000+0.5),0,1070)
    local right=math.clamp(math.floor(r*1000+0.5),0,1070)
    local changed=not sentL or math.abs(left-sentL)>=5 or math.abs(right-sentR)>=5
    local fp,fwd,up=body:position(),body:forward(),body:up()
    local br=box and box:right()
    if not fp or not fwd or not up then return end
    local rad=math.rad(screed_deg)
    local cs,sn=math.cos(rad),math.sin(rad)
    local loc_z = -0.19 - 1.67 * cs - 0.14 * sn
    local loc_y_org = -0.48 + 1.67 * sn - 0.14 * cs
    local cy = fp.y + fwd.y * loc_z + up.y * loc_y_org - 0.28
    local goal=(hold and (cy+err) or cy)-0.01
    local mode=hold and 1 or 0
    local roll=math.floor(math.clamp(hold and math.sin(math.rad(target_roll_deg)) or (br and br.y or 0),-.35,.35)*1000+.5)
    -- Estimate grade over distance along the machine, including reverse motion.
    if not anchorX or mode~=anchorMode or (lastDepth and math.abs(depth*1000-lastDepth)>1) then
        anchorX,anchorZ,anchorY,anchorMode=fp.x,fp.z,goal,mode
        roadSlope=nil
    end
    local ds=(fp.x-anchorX)*fwd.x+(fp.z-anchorZ)*fwd.z
    if math.abs(ds)>=0.45 then
        local rise=(goal-anchorY)/ds
        if math.abs(rise)<=0.35 then
            roadSlope=roadSlope and (0.35*roadSlope+0.65*rise) or rise
        end
        anchorX,anchorZ,anchorY=fp.x,fp.z,goal
    end
    local incline=roadSlope or fwd.y/math.max(0.8,math.sqrt(fwd.x*fwd.x+fwd.z*fwd.z))
    local mm=math.floor(depth*1000+0.5)
    pending=pending or force or not lastRoll or math.abs(roll-lastRoll)>2 or mode~=lastMode or mm~=lastDepth or (lastGoal and math.abs(goal-lastGoal)>.005)
    local down = (screed_deg <= 16.0 and up.y >= 0.90) and 1 or 0
    if not force and lastDown==down and tick-sendTick<12 then return end
    lastDown=down
    local f=body:forward()
    local b=body:right()
    if not f or not b then return end
    local side=(f.z*b.x-f.x*b.z)>0 and 1 or -1
    print(string.format("P %.2f L%d R%d %d %d %d T%d G%d %.3f %d %d A%d",(2440+left+right)/1000,left,right,math.floor(f.x*1000+.5),math.floor(f.z*1000+.5),side,mm,mode,goal,roll,math.floor(incline*1000+.5),down))
    lastRoll=roll
    lastMode,lastGoal,lastDepth=mode,goal,mm
    sentL,sentR,sendTick,pending=left,right,tick,false
end

function start()
    seams = {}
    thickness = (tune and tune.pave_thickness) or 0.10
    hopper_m3 = 0.0
    if loader and loader.log then
        local rdy = (paver and paver.ready and paver.ready()) and true or false
        local has_terr = (terrain and terrain.fill) and true or false
        loader.log("PAVER 6908 V2.1 started | paver.ready=", tostring(rdy), "terrain_fallback=", tostring(has_terr), "thickness=", thickness)
    end
end

function step(dt)
    local d = (dt and dt > 0.001) and dt or 0.0167
    tick_counter = tick_counter + 1

    local cap_m3 = (tune and tune.hopper_cap_m3) or 40.0
    local refill_cost = (tune and tune.refill_cost) or 1.0
    local step_m = (tune and tune.pave_step_m) or 0.22

    local sess = loader and loader.session and loader.session()
    local is_guest = (sess and sess.online and not sess.host) and true or false
    finishSeams(is_guest)

    local frame_body = machine.body("frame")
    local occupied = machine.occupied()
    if occupied and not was_occupied then
        -- Show measured width on entry.
    end
    was_occupied = occupied

    -- 1. Thickness offset (PageUp/U, PageDown/Delete)
    if machine.pressed("offset_up") then
        thickness = math.min(0.30, thickness + 0.02)
        notify(string.format("Asphalt thickness: %d cm", math.floor(thickness * 100 + 0.5)))
    end
    if machine.pressed("offset_down") then
        thickness = math.max(0.04, thickness - 0.02)
        notify(string.format("Asphalt thickness: %d cm", math.floor(thickness * 100 + 0.5)))
    end

    -- 2. Hopper refill ($1 virtual mix) on [L] / Pad X / Right Stick Btn 3
    if machine.pressed("refill_hopper") then
        if hopper_m3 < cap_m3 - 0.05 then
            if is_guest then
                hopper_m3 = cap_m3
                notify(string.format("Hopper refilled (%.0f m3 virtual mix)", cap_m3))
            else
                local bal = get_money()
                if bal ~= nil then
                    if bal >= refill_cost then
                        local nb = add_money(-refill_cost)
                        hopper_m3 = cap_m3
                        notify(string.format("Hopper refilled (%.0f m3 virtual mix) - $%.0f", cap_m3, refill_cost))
                        if loader and loader.log then
                            loader.log(string.format("PAVER 6908 V2.1 hopper refilled: %.1f m3 | bal %.2f -> %.2f", cap_m3, bal, nb or bal))
                        end
                    else
                        notify("Insufficient funds to refill hopper!")
                    end
                else
                    hopper_m3 = cap_m3
                    notify(string.format("Hopper refilled (%.0f m3 virtual mix)", cap_m3))
                end
            end
        else
            notify("Hopper is already full!")
        end
    end

    -- 3. Physical dump-truck grain refill into front hopper
    if tick_counter % 15 == 0 and frame_body and hopper_m3 < cap_m3 then
        local contacts = frame_body:contacts()
        if contacts then
            for _, c in ipairs(contacts) do
                if c.kind == "grain" then
                    hopper_m3 = math.min(cap_m3, hopper_m3 + 0.20)
                    break
                end
            end
        end
    end

    -- 4. Active World-Horizon Self-Leveling Screed + Grade Hold Servo (`screed_lift`)
    local screed_deg = machine.joint("screed_lift") or 0.0
    local ext_l_m = math.max(0.0, machine.joint("ext_l") or 0.0)
    local ext_r_m = math.max(0.0, machine.joint("ext_r") or 0.0)
    local total_width = 2.44 + ext_l_m + ext_r_m

    local box_body = machine.body("screed_box")
    local pitch_deg = 0.0
    local roll_deg = 0.0

    local ram_pitch = machine.ram("ram_pitch")
    if ram_pitch and box_body then
        local bf = box_body:forward()
        if bf then
            local bfy = math.max(-0.99, math.min(0.99, bf.y))
            pitch_deg = math.deg(math.asin(bfy))
            local pask = 0.0
            if math.abs(pitch_deg) > 0.15 then
                pask = math.max(-1.0, math.min(1.0, pitch_deg / 8.0))
            end
            ram_pitch:ask(pask)
        end
    end

    local tilt_in = machine.lever("tilt") or 0.0
    if math.abs(tilt_in) > 0.15 then
        target_roll_deg = math.max(-12.0, math.min(12.0, target_roll_deg + tilt_in * 10.0 * d))
    end
    local ram_roll = machine.ram("ram_roll")
    if ram_roll and box_body then
        local br = box_body:right()
        if br then
            local bry = math.max(-0.99, math.min(0.99, br.y))
            roll_deg = math.deg(math.asin(bry))
            local rerr = roll_deg - target_roll_deg
            local rask = 0.0
            if math.abs(rerr) > 0.15 then
                rask = math.max(-1.0, math.min(1.0, rerr / 8.0))
            end
            ram_roll:ask(rask)
        end
    end

    local lift_in = machine.lever("lift") or 0.0
    local ram_lift = machine.ram("ram_lift")
    local grade = machine.grade("grade")
    local grade_active = grade and grade:engaged()
    local grade_err = 0.0

    if grade_active and not was_grade_active then
        target_roll_deg = 0.0
        lift_override_s = 0.0
    end
    was_grade_active = grade_active and true or false

    -- Require deliberate manual lift (> 0.35 held for >= 0.18 s) to disengage Grade Hold
    -- so controller/joystick stick drift NEVER turns off Grade Hold!
    if grade_active then
        if math.abs(lift_in) > 0.35 then
            lift_override_s = lift_override_s + d
            if lift_override_s >= 0.18 then
                grade:let_go()
                grade_active = false
                lift_override_s = 0.0
            end
        else
            lift_override_s = 0.0
        end
    else
        lift_override_s = 0.0
    end

    local lift_cmd = lift_in
    if grade_active then
        grade_err = (grade:error() or 0.0) + thickness
        lift_cmd = 0.0
        if math.abs(grade_err) > 0.004 then
            lift_cmd = math.max(-1.0, math.min(1.0, grade_err * 3.0))
            if (lift_cmd < 0 and screed_deg <= -1.5) or (lift_cmd > 0 and screed_deg >= 31.5) then
                lift_cmd = 0.0
            end
        end
    end
    if ram_lift then
        ram_lift:ask(lift_cmd)
    end

    -- 5. Smooth Rectangular Asphalt Ribbon Deposition (Bridge DLL + Automatic Terrain Fallback + Safe MP Relay)
    local bridge_ok = (paver and paver.pave_strip and paver.ready and paver.ready()) and true or false
    local fallback_ok = (not bridge_ok) and (terrain and terrain.fill and terrain.flatten and terrain.height) and true or false

    local pave_on = (machine.lever("pave_toggle") or 0) > 0.5
    publishWidth(occupied,machine.joint("ext_l"),machine.joint("ext_r"),tick_counter,pave_on~=was_pave_on,frame_body,box_body,grade_active,grade_err,thickness,screed_deg)
    if pave_on ~= was_pave_on then
        was_pave_on = pave_on
        if pave_on then
            if is_guest then
                if hopper_m3 <= 0.01 then
                    notify("Paving ON - Press [L] to refill hopper")
                else
                    notify(string.format("Asphalt Paving ON (%.2f m | %d cm) - Drive forward", total_width, math.floor(thickness * 100 + 0.5)))
                end
            else
                if not bridge_ok and not fallback_ok then
                    notify("Paving armed - lower screed and drive")
                elseif hopper_m3 <= 0.01 then
                    notify("Paving ON - Press [L] to refill hopper ($1)")
                elseif fallback_ok then
                    notify(string.format("Paving ON (%.2f m | %d cm | Loader fallback)", total_width, math.floor(thickness * 100 + 0.5)))
                else
                    notify(string.format("Asphalt Paving ON (%.2f m | %d cm)", total_width, math.floor(thickness * 100 + 0.5)))
                end
            end
        else
            notify("Paving OFF")
        end
    end

    local spd = (machine.forward_speed and machine.forward_speed()) or 0.0
    local screed_lowered = (screed_deg <= 16.0)
    local can_pave_local = (not is_guest) and (bridge_ok or fallback_ok)

    -- Multiplayer Guest -> Host sync joint (`pave_sync`):
    -- A local operator publishes intent. Only the server acts on remote copies.
    -- Encodes `thickness` (0.04..0.30 m) whenever the operator drives with paving ON!
    local ram_sync = machine.ram("ram_pave_sync")
    if ram_sync then
        local cur_sync = machine.joint("pave_sync") or 0.0
        local guest_moving_fwd = occupied and pave_on and screed_lowered and (is_guest or not sess)
        local want_sync = guest_moving_fwd and thickness or 0.0
        local serr = want_sync - cur_sync
        if math.abs(serr) > 0.003 then
            ram_sync:ask(math.max(-1.0, math.min(1.0, serr * 15.0)))
        else
            ram_sync:ask(0.0)
        end
    end

    local can_pave_guest = is_guest and occupied

    if pave_on and (can_pave_local or can_pave_guest) and frame_body and hopper_m3 > 0.01 and screed_lowered then
        local fp  = frame_body:position()
        local fwd = frame_body:forward()
        local rgt = frame_body:right()
        local up  = frame_body:up()
        if fp and fwd and rgt and up and up.y >= 0.80 then
            local rad = math.rad(screed_deg)
            local cs = math.cos(rad)
            local sn = math.sin(rad)
            local loc_z = -0.19 - 1.67 * cs - 0.14 * sn
            local loc_y_org = -0.48 + 1.67 * sn - 0.14 * cs

            local cx = fp.x + fwd.x * loc_z + up.x * loc_y_org
            local cy = fp.y + fwd.y * loc_z + up.y * loc_y_org - 0.28
            local cz = fp.z + fwd.z * loc_z + up.z * loc_y_org

            local fx, fz = fwd.x, fwd.z
            local flen = math.sqrt(fx * fx + fz * fz)
            local lx, lz = -rgt.x, -rgt.z
            local llen = math.sqrt(lx * lx + lz * lz)

            if flen > 0.2 and llen > 0.2 then
                fx, fz = fx / flen, fz / flen
                lx, lz = lx / llen, lz / llen

                local left_reach  = 1.22 + ext_l_m
                local right_reach = 1.22 + ext_r_m
                local rx_end = cx - lx * right_reach
                local rz_end = cz - lz * right_reach
                local lx_end = cx + lx * left_reach
                local lz_end = cz + lz * left_reach

                local target_y = (grade_active and (cy + grade_err) or cy) - 0.01

                -- Prime position on first tick while stationary so turning [K] ON never dumps a stationary pile!
                if not last_pave_x or not last_pave_z then
                    last_pave_x = cx
                    last_pave_z = cz
                    last_lx, last_lz = lx_end, lz_end
                    last_rx, last_rz = rx_end, rz_end
                    last_target_y = target_y
                    last_slope_f = math.max(-0.35, math.min(0.35, fwd.y))
                else
                    local dx = cx - last_pave_x
                    local dz = cz - last_pave_z
                    local dc = math.sqrt(dx * dx + dz * dz)
                    local dl = last_lx and math.sqrt((lx_end - last_lx)^2 + (lz_end - last_lz)^2) or dc
                    local dr = last_rx and math.sqrt((rx_end - last_rx)^2 + (rz_end - last_rz)^2) or dc
                    local dist_moved = math.max(dc, dl, dr)

                    local ds_fwd = dx * fx + dz * fz
                    if ds_fwd >= step_m and dist_moved >= step_m and spd >= 0.04 then
                        local slope_f = math.max(-0.35, math.min(0.35, fwd.y))
                        if last_target_y then
                            if math.abs(ds_fwd) >= 0.10 then
                                local raw_slope = math.max(-0.35, math.min(0.35, (target_y - last_target_y) / ds_fwd))
                                last_slope_f = last_slope_f * 0.35 + raw_slope * 0.65
                                slope_f = last_slope_f
                            else
                                slope_f = last_slope_f
                            end
                        end

                        last_pave_x = cx
                        last_pave_z = cz
                        last_lx, last_lz = lx_end, lz_end
                        last_rx, last_rz = rx_end, rz_end
                        last_target_y = target_y

                        local vol_used = 0.0
                        local br = box_body and box_body:right() or nil
                        if can_pave_local then
                            local slope_r = br and math.max(-0.35, math.min(0.35, br.y)) or 0.0
                            local target_y_r = target_y + slope_r * right_reach
                            local target_y_l = target_y - slope_r * left_reach

                            if bridge_ok then
                                vol_used = paver.pave_strip(
                                    rx_end, rz_end,
                                    lx_end, lz_end,
                                    fx, fz,
                                    math.min(1.05, math.max(step_m, dist_moved)),
                                    target_y_r,
                                    thickness,
                                    1,
                                    asphalt_mat_id,
                                    target_y_l,
                                    slope_f
                                ) or 0.0
                            elseif fallback_ok then
                                if not fallback_notified and loader and loader.log then
                                    fallback_notified = true
                                    loader.log("PAVER 6908 V2.1: paving via Mod Loader terrain fallback (bridge DLL inactive)")
                                end
                                vol_used = pave_strip_fallback(
                                    rx_end, rz_end,
                                    lx_end, lz_end,
                                    fx, fz,
                                    math.min(1.05, math.max(step_m, dist_moved)),
                                    target_y_r,
                                    thickness,
                                    target_y_l
                                )
                            end
                        else
                            -- Guest: host's render.luau executes pave_strip while guest moves forward
                            if spd >= 0.05 then
                                vol_used = math.min(1.05, dist_moved) * total_width * thickness
                            end
                        end

                        if vol_used > 0.0 and vol_used < math.huge then
                            if can_pave_local then
                                local edge = math.max(-0.35,math.min(0.35,br and br.y or 0))
                                queueSeam(rx_end,rz_end,lx_end,lz_end,fx,fz,target_y+edge*right_reach,target_y-edge*left_reach)
                            end
                            hopper_m3 = math.max(0.0, hopper_m3 - vol_used)
                            pave_count = pave_count + 1
                            if hopper_m3 <= 0.01 then
                                notify(is_guest and "Hopper empty! Press [L] to refill" or "Hopper empty! Press [L] to refill ($1)")
                            end
                        end
                    end
                end
            end
        end
    else
        last_pave_x = nil
        last_pave_z = nil
        last_lx, last_lz = nil, nil
        last_rx, last_rz = nil, nil
        last_target_y = nil
    end

    -- 6. Periodic telemetry log (every 2 s while driving)
    if loader and loader.log and occupied and tick_counter % 120 == 0 and frame_body then
        local fp = frame_body:position()
        loader.log(string.format("PAVER 6908 V2.1: pos=(%.2f,%.2f,%.2f) spd=%.2f lift=%.1fdeg pitch=%.1fdeg roll=%.1fdeg ext=(%.2f,%.2f) grade=%s(err=%.3fm) hop=%.2f pave=%s paved=%d guest=%s bridge=%s",
            fp.x, fp.y, fp.z, spd, screed_deg, pitch_deg, roll_deg, ext_l_m, ext_r_m, tostring(grade_active), grade_err, hopper_m3, tostring(pave_on), pave_count, tostring(is_guest), tostring(bridge_ok)))
    end
end


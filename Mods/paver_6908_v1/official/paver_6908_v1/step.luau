-- PAVER 6908 V2.4 | Dirt Town Mod Loader 4.0.5 | Public 25c710534b58 + Staging3 a6b08be93651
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
local grade_on_sticks = false
local manual_tilt_override = false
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

-- Fallback asphalt strip via optional `terrain.fill` API (only if bridge DLL is unavailable).
-- NOTE: NEVER call Mod Loader `terrain.flatten`! Mod Loader 4.0.x `terrain.flatten` sums th[0..3]
-- without adding `cell.base` (-70 m on real maps), which punches -70 m holes to the bottom of the map!
local function pavement(x,z,h)
    if not h or not terrain.material then return false end
    local name = terrain.material(x,h-0.008,z)
    return name == "asphalt"
end
local function pave_strip_fallback(rx, rz, lx, lz, fx, fz, step_len, target_y_r, thick, target_y_l)
    if not (terrain and terrain.fill and terrain.height) then return 0.0 end
    local ux, uz = lx - rx, lz - rz
    local span = math.sqrt(ux * ux + uz * uz)
    if span < 0.2 or span > 10.0 then return 0.0 end
    local steps = math.max(4, math.ceil(span / 0.44))
    local vol = 0.0
    for i = 0, steps do
        local t = i / steps
        local wx = rx + ux * t - fx * 0.24
        local wz = rz + uz * t - fz * 0.24
        local ty = target_y_r + (target_y_l - target_y_r) * t
        local cur_y = terrain.height(wx, wz)
        if cur_y ~= nil then
            local existing = pavement(wx, wz, cur_y)
            local want_y = math.min(ty, cur_y + thick + 0.02)
            local need = want_y - cur_y
            if (not existing and need > -0.02) or need > 0.012 then
                local add_h = math.max(0.02, math.min(thick + 0.02, math.max(0.03, need)))
                local added = terrain.fill(wx, wz, 0.24, add_h, asphalt_mat_id) or 0.0
                if added > 0 then
                    vol = vol + added
                end
            end
        end
    end
    return vol
end

local lastRoll=nil
local lastDown=nil
local anchorX,anchorZ,anchorY,anchorMode,anchorHx,anchorHz,roadSlope,lastPavePub,lastDsSign
local lastGoal,lastMode,lastDepth=nil,nil,nil
local sentL,sentR,sendTick,pending=nil,nil,-100,false
local function publishWidth(occupied,l,r,tick,force,body,box,hold,err,depth,screed_deg,on_sticks,auto_cross,pave_on)
    if not occupied then anchorX=nil;roadSlope=nil;lastDsSign=nil; sentL=nil; sentR=nil;pending=false;return end
    if type(l)~="number" or type(r)~="number" or not body then return end
    local left=math.clamp(math.floor(l*1000+0.5),0,1070)
    local right=math.clamp(math.floor(r*1000+0.5),0,1070)
    local changed=not sentL or math.abs(left-sentL)>=5 or math.abs(right-sentR)>=5
    local fp,fwd,up=body:position(),body:forward(),body:up()
    local bc=box and box:com()
    local bu=box and box:up()
    local bf=box and box:forward()
    local br=box and box:right()
    if not fp or not fwd or not up then return end
    local hlen=math.max(0.50,math.sqrt(fwd.x*fwd.x+fwd.z*fwd.z))
    local ux,uz=fwd.x/hlen,fwd.z/hlen
    local sx,sz,cy,back_m
    if bc and bu and bf then
        -- Exact Jolt world position of screed_box center (bc) and lowest sole corner (cy),
        -- matching the exact point where [[grade_hold]] evaluates grade:error()!
        sx, sz = bc.x, bc.z
        cy = bc.y - 0.28 * math.abs(bu.y) - 0.14 * math.abs(bf.y)
        back_m = math.clamp((fp.x - sx) * ux + (fp.z - sz) * uz, 1.05, 2.25)
    else
        local rad=math.rad(screed_deg)
        local cs,sn=math.cos(rad),math.sin(rad)
        local loc_z = -0.19 - 1.67 * cs - 0.14 * sn
        local loc_y_org = -0.48 + 1.67 * sn - 0.14 * cs
        sx = fp.x + fwd.x * loc_z + up.x * loc_y_org
        sz = fp.z + fwd.z * loc_z + up.z * loc_y_org
        cy = fp.y + fwd.y * loc_z + up.y * loc_y_org - 0.28
        back_m = math.clamp((-loc_z)*hlen, 1.05, 2.25)
    end
    local goal = hold and (cy + err) or (cy - 0.01)
    local mode=hold and 1 or 0
    local roll_val = (hold and not auto_cross) and math.sin(math.rad(target_roll_deg)) or (br and br.y or 0)
    local roll=math.floor(math.clamp(roll_val,-.22,.22)*1000+.5)
    local back_mm = math.floor(back_m*1000+0.5)
    local turned=anchorHx and ((ux*anchorHx+uz*anchorHz)<0.70)
    if not anchorX or mode~=anchorMode or turned or (pave_on and not lastPavePub) or (lastDepth and math.abs(depth*1000-lastDepth)>1) then
        anchorX,anchorZ,anchorY,anchorMode,anchorHx,anchorHz,lastDsSign=sx,sz,goal,mode,ux,uz,nil
        roadSlope=nil
    end
    lastPavePub=pave_on
    local ds=(sx-anchorX)*ux+(sz-anchorZ)*uz
    if math.abs(ds)>=0.10 then
        local dsign = ds > 0 and 1 or -1
        if lastDsSign and dsign ~= lastDsSign then
            -- Reversed direction: re-anchor cleanly so slope never takes the wrong sign!
            anchorX,anchorZ,anchorY,anchorHx,anchorHz=sx,sz,goal,ux,uz
            lastDsSign=dsign
            ds=0
        else
            lastDsSign=dsign
        end
    end
    if math.abs(ds)>=0.20 then
        local rise=math.clamp((goal-anchorY)/ds,-0.75,0.75)
        local alpha = hold and 0.85 or 0.65
        roadSlope=roadSlope and ((1.0-alpha)*roadSlope+alpha*rise) or rise
        anchorX,anchorZ,anchorY,anchorHx,anchorHz=sx,sz,goal,ux,uz
    end
    local incline=roadSlope or math.clamp(fwd.y/hlen,-0.75,0.75)
    local mm=math.floor(depth*1000+0.5)
    pending=pending or force or not lastRoll or math.abs(roll-lastRoll)>2 or mode~=lastMode or mm~=lastDepth or (lastGoal and math.abs(goal-lastGoal)>.005)
    local down = (screed_deg <= 16.0 and up.y >= 0.65) and 1 or 0
    -- Strictly <= 7.5 Hz (8 ticks) so Dirt Town's 10 print/sec rate limiter NEVER drops telemetry lines!
    local minPeriod = pave_on and 8 or 12
    if not force and lastDown==down and tick-sendTick<minPeriod then return end
    lastDown=down
    local f=body:forward()
    local b=body:right()
    if not f or not b then return end
    local side=(f.z*b.x-f.x*b.z)>0 and 1 or -1
    print(string.format("P %.2f L%d R%d %d %d %d T%d G%d %.3f %d %d A%d K%d B%d X%.3f Z%.3f",(2440+left+right)/1000,left,right,math.floor(f.x*1000+.5),math.floor(f.z*1000+.5),side,mm,mode,goal,roll,math.floor(incline*1000+.5),down,pave_on and 1 or 0,back_mm,sx,sz))
    lastRoll=roll
    lastMode,lastGoal,lastDepth=mode,goal,mm
    sentL,sentR,sendTick,pending=left,right,tick,false
end

function start()
    thickness = (tune and tune.pave_thickness) or 0.10
    hopper_m3 = 0.0
    if loader and loader.log then
        local rdy = (paver and paver.ready and paver.ready()) and true or false
        local has_terr = (terrain and terrain.fill) and true or false
        loader.log("PAVER 6908 V2.4 started | paver.ready=", tostring(rdy), "terrain_fallback=", tostring(has_terr), "thickness=", thickness)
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
                            loader.log(string.format("PAVER 6908 V2.4 hopper refilled: %.1f m3 | bal %.2f -> %.2f", cap_m3, bal, nb or bal))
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
            if math.abs(pitch_deg) > 0.45 then
                pask = math.max(-0.65, math.min(0.65, pitch_deg / 14.0))
            end
            ram_pitch:ask(pask)
        end
    end

    local tilt_in = machine.lever("tilt") or 0.0
    local lift_in = machine.lever("lift") or 0.0
    local ram_lift = machine.ram("ram_lift")
    local grade = machine.grade("grade")
    local grade_active = grade and grade:engaged()
    local grade_err = 0.0
    local raw_grade_err = 0.0

    if grade_active and not was_grade_active then
        target_roll_deg = 0.0
        manual_tilt_override = false
        lift_override_s = 0.0
        local init_err = (grade and grade:error()) or 0.0
        local is_locked = (grade and grade.locked and grade:locked()) and true or false
        grade_on_sticks = is_locked or (math.abs(init_err) >= 0.005)
    elseif not grade_active then
        grade_on_sticks = false
        manual_tilt_override = false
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
                grade_on_sticks = false
                manual_tilt_override = false
                lift_override_s = 0.0
            end
        else
            lift_override_s = 0.0
        end
    else
        lift_override_s = 0.0
    end

    if math.abs(tilt_in) > 0.15 then
        manual_tilt_override = true
        target_roll_deg = math.max(-12.0, math.min(12.0, target_roll_deg + tilt_in * 10.0 * d))
    end

    local grade_locked = grade_active and grade and grade.locked and grade:locked() and true or false
    if grade_locked then
        grade_on_sticks = true
    end
    local auto_cross = grade_locked and grade_on_sticks and (not manual_tilt_override) and (grade.cross_error ~= nil)

    local ram_roll = machine.ram("ram_roll")
    if ram_roll and box_body then
        local br = box_body:right()
        if br then
            local bry = math.max(-0.99, math.min(0.99, br.y))
            roll_deg = math.deg(math.asin(bry))
            local rask = 0.0
            if auto_cross then
                local cerr = grade:cross_error() or 0.0
                if cerr == cerr and math.abs(cerr) > 0.008 then
                    rask = math.max(-0.70, math.min(0.70, cerr * 2.5))
                    if (rask > 0 and roll_deg <= -12.0) or (rask < 0 and roll_deg >= 12.0) then
                        rask = 0.0
                    end
                end
                target_roll_deg = math.max(-12.0, math.min(12.0, roll_deg))
            else
                local rerr = roll_deg - target_roll_deg
                if math.abs(rerr) > 0.45 then
                    rask = math.max(-0.65, math.min(0.65, rerr / 14.0))
                end
            end
            ram_roll:ask(rask)
        end
    end

    local lift_cmd = lift_in
    if grade_active then
        raw_grade_err = math.max(-2.0, math.min(2.0, grade:error() or 0.0))
        -- With screed_box shape placed at item-frame [0, -0.62, -1.86], its lowest corner IS the screed sole (y = -0.90).
        -- grade:error() directly equals (held_surface + offset) - sole_y for both Grade Sticks and Free Grade Hold (verified live to +/-0.4 mm).
        grade_err = raw_grade_err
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
    local fallback_ok = (not bridge_ok) and (terrain and terrain.fill and terrain.height) and true or false

    local pave_on = (machine.lever("pave_toggle") or 0) > 0.5
    publishWidth(occupied,machine.joint("ext_l"),machine.joint("ext_r"),tick_counter,pave_on~=was_pave_on,frame_body,box_body,grade_active,grade_err,thickness,screed_deg,grade_on_sticks,auto_cross,pave_on)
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
        if fp and fwd and rgt and up and up.y >= 0.65 then
            local bc = box_body and box_body:com()
            local bu = box_body and box_body:up()
            local bf = box_body and box_body:forward()
            local cx, cy, cz
            if bc and bu and bf then
                cx = bc.x
                cy = bc.y - 0.28 * math.abs(bu.y) - 0.14 * math.abs(bf.y)
                cz = bc.z
            else
                local rad = math.rad(screed_deg)
                local cs = math.cos(rad)
                local sn = math.sin(rad)
                local loc_z = -0.19 - 1.67 * cs - 0.14 * sn
                local loc_y_org = -0.48 + 1.67 * sn - 0.14 * cs
                cx = fp.x + fwd.x * loc_z + up.x * loc_y_org
                cy = fp.y + fwd.y * loc_z + up.y * loc_y_org - 0.28
                cz = fp.z + fwd.z * loc_z + up.z * loc_y_org
            end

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

                local target_y = grade_active and (cy + grade_err) or (cy - 0.01)

                -- Prime position on first tick while stationary so turning [K] ON never dumps a stationary pile!
                if not last_pave_x or not last_pave_z then
                    last_pave_x = cx
                    last_pave_z = cz
                    last_lx, last_lz = lx_end, lz_end
                    last_rx, last_rz = rx_end, rz_end
                    last_target_y = target_y
                    last_slope_f = math.max(-0.75, math.min(0.75, fwd.y / flen))
                else
                    local dx = cx - last_pave_x
                    local dz = cz - last_pave_z
                    local dc = math.sqrt(dx * dx + dz * dz)
                    local dl = last_lx and math.sqrt((lx_end - last_lx)^2 + (lz_end - last_lz)^2) or dc
                    local dr = last_rx and math.sqrt((rx_end - last_rx)^2 + (rz_end - last_rz)^2) or dc
                    local dist_moved = math.max(dc, dl, dr)

                    local ds_fwd = dx * fx + dz * fz
                    if ds_fwd >= step_m and dist_moved >= step_m and spd >= 0.04 then
                        local slope_f = math.max(-0.75, math.min(0.75, fwd.y / flen))
                        if last_target_y then
                            if math.abs(ds_fwd) >= 0.10 then
                                local raw_slope = math.max(-0.75, math.min(0.75, (target_y - last_target_y) / ds_fwd))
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
                            elseif fallback_ok and screed_deg <= 8.0 and up.y >= 0.88 then
                                if not fallback_notified and loader and loader.log then
                                    fallback_notified = true
                                    loader.log("PAVER 6908 V2.4: paving via Mod Loader terrain fallback (bridge DLL inactive)")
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
        loader.log(string.format("PAVER 6908 V2.4: pos=(%.2f,%.2f,%.2f) spd=%.2f lift=%.1fdeg pitch=%.1fdeg roll=%.1fdeg ext=(%.2f,%.2f) grade=%s(sticks=%s,raw=%.3fm,err=%.3fm) hop=%.2f pave=%s paved=%d guest=%s bridge=%s",
            fp.x, fp.y, fp.z, spd, screed_deg, pitch_deg, roll_deg, ext_l_m, ext_r_m, tostring(grade_active), tostring(grade_on_sticks), raw_grade_err, grade_err, hopper_m3, tostring(pave_on), pave_count, tostring(is_guest), tostring(bridge_ok)))
    end
end


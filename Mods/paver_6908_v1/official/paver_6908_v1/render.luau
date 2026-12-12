-- PAVER 6908 V1.4 - Render Script (render.luau)
-- 1. Smoothly animates both operator joysticks (with live IK driver hands!) in 1st & 3rd person.
-- 2. Multiplayer Host-Authoritative Guest Paving Relay:
--    When a guest drives PAVER 6908 V1.4 in multiplayer, the guest's step.luau signals active
--    paving + thickness via the synced `pave_sync` joint (0.04..0.30 m). The host's render(dt)
--    reads that synced joint and executes paver.pave_strip() authoritatively on the host so the
--    newly paved asphalt replicates cleanly to the guest and every player in the session!
local sm_lx = 0.0
local sm_ly = 0.0
local sm_rx = 0.0
local sm_ry = 0.0
local prev_fx = nil
local prev_fz = nil

-- Host-side multiplayer guest paving state (active ONLY when online + host + guest paving!)
local mp_last_x = nil
local mp_last_z = nil
local mp_last_lx = nil
local mp_last_lz = nil
local mp_last_rx = nil
local mp_last_rz = nil
local mp_last_target_y = nil
local mp_last_slope_f = 0.0
local mp_asphalt_mat_id = 3

local function clear_mp_state()
    mp_last_x = nil
    mp_last_z = nil
    mp_last_lx = nil
    mp_last_lz = nil
    mp_last_rx = nil
    mp_last_rz = nil
    mp_last_target_y = nil
end

function render(dt)
    local d = (dt and dt > 0.001) and dt or 0.016
    local a = math.min(1.0, d * 14.0)

    -- 1. Left joystick: Forward/reverse drive + yaw steering rate
    local spd = (machine.forward_speed and machine.forward_speed()) or 0.0
    local drive_v = math.max(-1.0, math.min(1.0, spd / 1.8))

    local turn_v = 0.0
    local fb = machine.body and machine.body("frame") or nil
    if fb and fb.forward then
        local fwd = fb:forward()
        if fwd then
            if prev_fx and prev_fz then
                local cross_y = prev_fz * fwd.x - prev_fx * fwd.z
                turn_v = math.max(-1.0, math.min(1.0, (cross_y / d) / 0.45))
            end
            prev_fx = fwd.x
            prev_fz = fwd.z
        end
    end

    -- 2. Right joystick: Screed lift/lower speed + cross-slope tilt / extension speed
    local lift_spd = (machine.joint_speed and machine.joint_speed("screed_lift")) or 0.0
    local lift_v = math.max(-1.0, math.min(1.0, lift_spd / 12.0))

    local tilt_v = 0.0
    if machine.joint_speed then
        local r_spd = machine.joint_speed("screed_pitch.roll") or 0.0
        local el_spd = machine.joint_speed("ext_l") or 0.0
        local er_spd = machine.joint_speed("ext_r") or 0.0
        if math.abs(el_spd - er_spd) > 0.04 then
            tilt_v = math.max(-1.0, math.min(1.0, (el_spd - er_spd) / 0.40))
        elseif math.abs(r_spd) > 0.3 then
            tilt_v = math.max(-1.0, math.min(1.0, r_spd / 12.0))
        end
    end

    sm_lx = sm_lx + (drive_v - sm_lx) * a
    sm_ly = sm_ly + (turn_v  - sm_ly) * a
    sm_rx = sm_rx + (lift_v  - sm_rx) * a
    sm_ry = sm_ry + (tilt_v  - sm_ry) * a

    local jl = machine.part and machine.part("joy_l") or nil
    local jr = machine.part and machine.part("joy_r") or nil
    if jl then jl:turn(sm_lx * 18.0, -sm_ly * 18.0) end
    if jr then jr:turn(-sm_rx * 18.0, -sm_ry * 18.0) end

    -- 3. Multiplayer Host-Authoritative Relay for Guest Drivers
    --    Strictly skipped in single-player and whenever the host drives (host's step.luau keeps pave_sync = 0).
    local sess = loader and loader.session and loader.session()
    if sess and sess.online and sess.host and paver and paver.pave_strip and paver.ready and paver.ready() then
        local sync_thick = (machine.joint and machine.joint("pave_sync")) or 0.0
        local screed_deg = (machine.joint and machine.joint("screed_lift")) or 0.0
        if sync_thick >= 0.03 and screed_deg <= 16.0 and fb then
            local thickness = math.max(0.04, math.min(0.30, sync_thick))
            local step_m = (tune and tune.pave_step_m) or 0.22
            local ext_l_m = math.max(0.0, (machine.joint and machine.joint("ext_l")) or 0.0)
            local ext_r_m = math.max(0.0, (machine.joint and machine.joint("ext_r")) or 0.0)

            local fp  = fb:position()
            local fwd = fb:forward()
            local rgt = fb:right()
            local up  = fb:up()
            local bb  = machine.body and machine.body("screed_box") or nil

            if fp and fwd and rgt and up then
                local cx, cy, cz
                local bp = bb and bb:position() or nil
                if bp then
                    cx, cy, cz = bp.x, bp.y - 0.28, bp.z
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

                    local dist_moved = step_m
                    local moved = true
                    if mp_last_x and mp_last_z then
                        local dx = cx - mp_last_x
                        local dz = cz - mp_last_z
                        local dc = math.sqrt(dx * dx + dz * dz)
                        local dl = mp_last_lx and math.sqrt((lx_end - mp_last_lx)^2 + (lz_end - mp_last_lz)^2) or dc
                        local dr = mp_last_rx and math.sqrt((rx_end - mp_last_rx)^2 + (rz_end - mp_last_rz)^2) or dc
                        dist_moved = math.max(dc, dl, dr)
                        moved = (dist_moved >= step_m)
                    end

                    if moved then
                        local target_y = cy - 0.01
                        local slope_f = math.max(-0.35, math.min(0.35, fwd.y))
                        if mp_last_x and mp_last_z and mp_last_target_y then
                            local ds_fwd = (cx - mp_last_x) * fx + (cz - mp_last_z) * fz
                            if math.abs(ds_fwd) >= 0.10 then
                                local raw_slope = math.max(-0.35, math.min(0.35, (target_y - mp_last_target_y) / ds_fwd))
                                mp_last_slope_f = mp_last_slope_f * 0.35 + raw_slope * 0.65
                                slope_f = mp_last_slope_f
                            else
                                slope_f = mp_last_slope_f
                            end
                        else
                            mp_last_slope_f = slope_f
                        end

                        mp_last_x = cx
                        mp_last_z = cz
                        mp_last_lx, mp_last_lz = lx_end, lz_end
                        mp_last_rx, mp_last_rz = rx_end, rz_end
                        mp_last_target_y = target_y

                        local br = bb and bb:right() or nil
                        local slope_r = br and math.max(-0.35, math.min(0.35, br.y)) or 0.0
                        local target_y_r = target_y + slope_r * right_reach
                        local target_y_l = target_y - slope_r * left_reach

                        paver.pave_strip(
                            rx_end, rz_end,
                            lx_end, lz_end,
                            fx, fz,
                            math.min(1.05, math.max(step_m, dist_moved)),
                            target_y_r,
                            thickness,
                            1,
                            mp_asphalt_mat_id,
                            target_y_l,
                            slope_f
                        )
                    end
                end
            end
        else
            clear_mp_state()
        end
    else
        clear_mp_state()
    end
end

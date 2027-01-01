-- Run on published simulation frames in both cartridge configurations.
return function(memory, sym, key, on_mode, on_dock)
    local station = sym.objects + sym.OBJ_SIZE
    local function read(name) return memory:read_u8(sym[name]) end
    local function write(name, value) memory:write_u8(sym[name], value) end
    local function word(address, value) memory:write_u16(address, value % 65536) end
    local function tally() return memory:read_u16(sym.dock_count) end
    local function depth() return memory:read_u16(sym.ship_pos + 4) / 256 end
    local function roll(down) key(0, 0x10, down) end -- D
    local function fine(down) key(0, 0x40, down) end -- F
    local function toggle(down) key(2, 0x04, down) end -- R

    local function setup(x, y, z, speed, camera)
        for i = 0, 8 do
            word(station + sym.OBJ_MATRIX + 2*i, i % 4 == 0 and sym.Q14_ONE or 0)
            word(sym.camera_matrix + 2*i, camera[i+1] * sym.Q14_ONE)
        end
        for i, value in ipairs({x, y, z}) do
            word(station + sym.OBJ_POS + 2*(i-1), 0)
            word(sym.ship_pos + 2*(i-1), value*256)
            word(sym.system_pos + 3*(i-1) + 1, value*256)
            memory:write_u8(sym.system_pos + 3*(i-1), value < 0 and 255 or 0)
        end
        write("camera_dirty", 0x80)
        write("impact_frames", 0)
        write("dock_frames", 0)
        write("shield_fwd", 27)
        write("shield_aft", 26)
        write("laser_energy", 19)
        write("throttle", speed)
    end

    local inbound = {1,0,0, 0,-1,0, 0,0,-1} -- half-turn of the slot's up axis
    local wrong_heading = {1,0,0, 0,1,0, 0,0,1}
    local mouth = sym.DOCK_FACE_Z + sym.DOCK_RANGE
    local inner = sym.DOCK_INNER_Z
    local phase, elapsed, steps, dock_depth = "init", 0, 0, nil
    local previous_shield, previous_rate = 27, nil
    local match_rate = 256 - sym.STATION_ROLL_RATE
    local tap = memory:install_write_tap(sym.dock_count+1, sym.dock_count+1,
        "docking depth", function() dock_depth = depth() end)

    local function recharge()
        return read("flight_step") & 7 == 0 and 1 or 0
    end

    local function bounce(reason, prior)
        assert(tally() == 0 and read("shield_fwd") == (prior or 27) - 12 + recharge()
               and read("impact_frames") == 5
               and depth() > mouth, "Missing docking bounce: " .. reason)
    end

    local function feather()
        local step = read("flight_step") & sym.TURN_DAMP_MASK
        local rate = 256 - read("roll_rate")
        -- Press across the damping tick, allowing a frame for MAME input polling.
        local camera_up = sym.camera_matrix + 6
        local station_up = station + sym.OBJ_MATRIX + 6
        local lag = (memory:read_i16(camera_up) * memory:read_i16(station_up+2)
                   - memory:read_i16(camera_up+2) * memory:read_i16(station_up)) / sym.Q14_ONE^2
        local target = sym.STATION_ROLL_RATE
        if lag > 0.04 then target = target + 1 end
        if lag < -0.04 then target = target - 1 end
        roll(rate < target or (rate == target and step >= 2))
    end

    local function start_transit(easy)
        setup(3, 2, mouth + 0.5, 1, inbound)
        steps = 0
        if not easy then feather() end
    end

    local function verify_transit(easy)
        steps = steps + 1
        local label = easy and "Easy + F+D" or "Normal feathering"
        local expected = easy and 2 or 1
        local predicted_depth = mouth + 0.5 - steps*0.25
        if predicted_depth > inner then
            assert(tally() == expected-1 and read("impact_frames") == 0
                   and depth() == predicted_depth and (not easy or read("roll_rate") == match_rate),
                   string.format("%s: step %d, z=%.4f, rate=%d, shield=%d, tally=%d",
                       label, read("flight_step"), depth(), read("roll_rate"), read("shield_fwd"), tally()))
            local up_dot = 0
            for i = 6, 10, 2 do
                local a = memory:read_i16(sym.camera_matrix + i)
                local b = memory:read_i16(station + sym.OBJ_MATRIX + i)
                up_dot = up_dot + a*b
            end
            assert(up_dot < -(easy and 0.999 or 0.98)*sym.Q14_ONE^2, label .. ": lost half-turn roll alignment")
            if not easy then feather() end
            return false
        end
        assert(tally() == expected and dock_depth == predicted_depth,
               label .. ": crossing the inner plane did not dock")
        assert(read("shield_fwd") == sym.SHIELD_MAX and read("shield_aft") == sym.SHIELD_MAX
               and read("laser_energy") == sym.ENERGY_MAX and read("dock_frames") == sym.DOCK_FLASH_STEPS,
               "Dock services or feedback missing")
        assert(depth() == sym.DOCK_RETRY_Z and memory:read_u16(sym.system_pos+7) == sym.DOCK_RETRY_Z*256
               and read("throttle") == 0 and memory:read_i16(sym.camera_matrix+16) == -sym.Q14_ONE,
               "Dock did not reset to the inbound approach")
        if on_dock then on_dock() end
        print(string.format("Docking %s: %d steps to z=%.1f, dock_count=%d", label, steps, dock_depth, tally()))
        roll(false)
        return true
    end

    return function()
        elapsed = elapsed + 1
        assert(elapsed < 200, "Docking verification timed out in " .. phase)
        if phase == "init" then
            assert(read("easy_mode") == 0 and tally() == 0, "Incorrect initial docking state")
            for _, object in ipairs({sym.objects, station + sym.OBJ_SIZE}) do
                memory:write_u8(object + sym.OBJ_FLAGS, sym.RESPAWNING)
                memory:write_u8(object + sym.OBJ_RESPAWN, 255)
            end
            for bolt = sym.bolts, sym.bolts_end-1, sym.BOLT_SIZE do
                memory:write_u8(bolt + sym.BOLT_TTL, 0)
            end
            write("roll_rate", 0)
            write("pitch_rate", 0)
            setup(8, 3, mouth + 0.5, 1, inbound)
            phase = "stationary"
        elseif phase == "stationary" then
            steps = steps + 1
            assert(read("roll_rate") == 0 and tally() == 0, "Unrolled approach should never dock")
            if read("impact_frames") == 0 then
                assert(depth() == mouth + 0.5 - steps*0.25 and depth() > inner
                       and read("shield_fwd") == previous_shield + recharge(), string.format("Unrolled approach: step %d, depth %.4f, FWD shield %d", steps, depth(), read("shield_fwd")))
                previous_shield = read("shield_fwd")
                return
            end
            assert(steps > 2, "Unrolled approach never entered the mouth")
            local up = station + sym.OBJ_MATRIX + 6
            local local_y = (8*memory:read_i16(up) + 3*memory:read_i16(up+2)) / sym.Q14_ONE
            assert(math.abs(local_y) > sym.DOCK_HALF_HEIGHT, "Unrolled approach missed the rotating wall")
            bounce("rotating slot wall", previous_shield)
            print(string.format("Docking unrolled: entered the mouth, bounced on step %d, FWD shield %d -> %d, dock_count=0",
                steps, previous_shield, read("shield_fwd")))
            setup(0, 0, mouth + 0.5, 1, inbound)
            previous_shield, steps = 27, 0
            phase = "stationary_centered"
        elseif phase == "stationary_centered" then
            steps = steps + 1
            assert(read("roll_rate") == 0 and tally() == 0, "Unrolled centered approach docked")
            if read("impact_frames") == 0 then
                assert(depth() == mouth + 0.5 - steps*0.25 and depth() > inner,
                       "Unrolled centered approach did not advance through the mouth")
                previous_shield = read("shield_fwd")
                return
            end
            local up_dot = math.abs(memory:read_i16(station + sym.OBJ_MATRIX + 8))
            assert(steps > 2 and up_dot < sym.DOCK_ALIGN_COS, "Centered approach bounced before losing roll alignment")
            bounce("rotating slot misalignment", previous_shield)
            print(string.format("Docking unrolled and centered: lost roll alignment on step %d, FWD shield %d -> %d, dock_count=0",
                steps, previous_shield, read("shield_fwd")))
            setup(0, 0, mouth, 0, inbound)
            phase = "stopped"
        elseif phase == "stopped" then
            bounce("zero throttle")
            setup(0, 0, mouth - 2, 4, wrong_heading)
            phase = "wrong_heading"
        elseif phase == "wrong_heading" then
            assert(tally() == 0 and read("shield_aft") == 14 + recharge() and read("impact_frames") == 5,
                   "Missing docking bounce for outward heading")
            setup(0, 0, mouth, 9, inbound)
            phase = "excess_speed"
        elseif phase == "excess_speed" then
            bounce("excess speed")
            setup(0, 0, mouth, 4, {0,-1,0, -1,0,0, 0,0,-1})
            phase = "wrong_roll"
        elseif phase == "wrong_roll" then
            bounce("roll misalignment")
            setup(0, 0, mouth + 5, 0, inbound)
            roll(true)
            phase = "normal_acquire"
        elseif phase == "normal_acquire" then
            if read("roll_rate") ~= match_rate then return end
            start_transit(false)
            phase = "normal_transit"
        elseif phase == "normal_transit" then
            if not verify_transit(false) then return end
            toggle(true)
            phase = "enable_easy"
        elseif phase == "enable_easy" then
            if read("easy_mode") == 0 then return end
            if on_mode then on_mode(true) end
            toggle(false)
            roll(true)
            phase = "easy_full"
        elseif phase == "easy_full" then
            if read("roll_rate") ~= 256 - sym.MAX_TURN_RATE then return end
            fine(true)
            previous_rate = read("roll_rate")
            phase = "easy_cap"
        elseif phase == "easy_cap" then
            local capped = read("engine_key_latch") & sym.FINE_ROLL_KEY ~= 0
            local rate = read("roll_rate")
            local expected = previous_rate
            if capped and read("flight_step") & sym.TURN_RAMP_MASK ~= 0 then
                expected = math.min(previous_rate + 1, match_rate)
            end
            assert(rate == expected, "Easy fine roll did not ease down toward the cap")
            previous_rate = rate
            if rate ~= match_rate then return end
            start_transit(true)
            phase = "easy_transit"
        elseif phase == "easy_transit" then
            if not verify_transit(true) then return end
            fine(false)
            toggle(true)
            phase = "restore_normal"
        elseif phase == "restore_normal" then
            if read("easy_mode") == 1 then return end
            if on_mode then on_mode(false) end
            toggle(false)
            tap:remove()
            return true
        end
    end
end


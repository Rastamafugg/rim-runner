local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces["program"])
local screen = assert(machine.screens[":screen"])

local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end

local function r8(name) return memory:read_u8(assert(sym[name], name)) end
local function r16(name) return memory:read_u16(assert(sym[name], name)) end
local function w8(name, value) memory:write_u8(assert(sym[name], name), value) end
local function w16(address, value) memory:write_u16(address, value % 65536) end
local function signed(word) return word < 32768 and word or word - 65536 end
local function delta(a, b) return (b - a) % 65536 end

local function key(row, mask, down)
    local port = assert(machine.ioport.ports[":row" .. row])
    for _, field in pairs(port.fields) do
        if field.mask == mask then
            if down then field:set_value(1) else field:clear_value() end
            return
        end
    end
    error(string.format("Missing keyboard row %d mask $%02X", row, mask))
end

local function flight_keys(down)
    key(2, 0x80, down) -- W
    key(0, 0x10, down) -- D
    key(2, 0x02, down) -- Q
end

local cobra = sym.objects
local station = cobra + sym.OBJ_SIZE
local viper = station + sym.OBJ_SIZE

local function attr(object, name)
    return memory:read_u8(object + sym[name])
end

local function basis(address)
    local elements = {}
    for i = 0, 8 do elements[i + 1] = signed(memory:read_u16(address + 2 * i)) end
    return elements
end

local function identity(address)
    for i = 0, 8 do w16(address + 2 * i, i % 4 == 0 and 16384 or 0) end
end

local function position(address)
    return {signed(memory:read_u16(address)), signed(memory:read_u16(address + 2)),
            signed(memory:read_u16(address + 4))}
end

local function put_position(address, x, y, z)
    w16(address, x * 256)
    w16(address + 2, y * 256)
    w16(address + 4, z * 256)
end

local function place(object, x, y, z, hp, cooldown)
    identity(object + sym.OBJ_MATRIX)
    put_position(object + sym.OBJ_POS, x, y, z)
    put_position(object + sym.OBJ_VEL, 0, 0, 0)
    memory:write_u8(object + sym.OBJ_FLAGS, sym.HOSTILE)
    memory:write_u8(object + sym.OBJ_HP, hp)
    memory:write_u8(object + sym.OBJ_AI, cooldown)
    memory:write_u8(object + sym.OBJ_SWEEP, 0)
    memory:write_u8(object + sym.OBJ_RESPAWN, 0)
end

local function different(a, b)
    for i, v in ipairs(a) do if b[i] ~= v then return true end end
    return false
end

local failures = {}
local function check(ok, message)
    if not ok then failures[#failures + 1] = message end
end

-- Verify the actual 32 pixels in the rendered back buffer, which is the next
-- front buffer. Shield borders share a byte with the beginning of each bar.
local function bar_width(y)
    local base = r16("back_buf") + 32 * y
    local width = 0
    for x = 212, 243 do
        if memory:read_u8(base + (x // 8)) & (0x80 >> (x % 8)) ~= 0 then
            width = width + 1
        end
    end
    return width
end

local function active(object)
    return attr(object, "OBJ_FLAGS") & (sym.EXPLODING | sym.RESPAWNING) == 0
end

local worst_basis = 0
local function sample_basis(address)
    local m = basis(address)
    for row = 0, 2 do
        for other = row, 2 do
            local dot = 0
            for col = 1, 3 do dot = dot + m[row*3+col] * m[other*3+col] end
            dot = dot / 16384^2
            local err = row == other and math.abs(math.sqrt(dot) - 1) or math.abs(dot)
            worst_basis = math.max(worst_basis, err)
        end
    end
end

local phase = "boot"
local updates = 0
local snapshots = {}
local captures = 0
local perf_start, perf_frames, fps
local start_position, start_camera, start_cobra, start_viper, start_station
local saw_controls, lock_seen, hit_seen = 0, false, false
local kill_start, explosion_steps, near_count, forward_width, aft_width
local respawned, recharged, reset_seen
local dac_writes, frame_samples = 0, 0
local dac_tap = memory:install_write_tap(0xFF20, 0xFF20, "sample_dac", function()
    dac_writes = dac_writes + 1
end)

local function queue_snapshot(name)
    snapshots[#snapshots + 1] = {name, r16("frame_count")}
end

local function verify_sort()
    local previous = 32767
    local seen = {}
    for i = 0, 2 do
        local index = memory:read_u8(sym.object_order + i)
        local depth = signed(memory:read_u16(sym.object_centers + 6 * index + 4))
        check(index <= 2 and not seen[index] and depth <= previous, "invalid depth order")
        seen[index] = true
        previous = depth
    end
end

local function on_publish()
    frame_samples, dac_writes = dac_writes, 0
    updates = updates + 1
    if phase == "report" then return end
    sample_basis(sym.camera_matrix)
    sample_basis(cobra + sym.OBJ_MATRIX)
    sample_basis(station + sym.OBJ_MATRIX)
    sample_basis(viper + sym.OBJ_MATRIX)
    verify_sort()

    if phase == "boot" then
        if updates < 3 then return end
        check(active(cobra) and active(station) and active(viper), "boot arena objects are inactive")
        check(attr(station, "OBJ_FLAGS") == sym.STATION, "boot station is not neutral")
        check(r8("scanner_contacts") == 3, "boot scanner has fewer than three contacts")
        check(r8("shield_fwd") == 32 and r8("shield_aft") == 32, "boot shields are not full")
        check(bar_width(169) == 32 and bar_width(179) == 32, "boot shield pixels are not full")
        queue_snapshot("verify_boot.png")
        start_position = position(sym.ship_pos)
        start_camera = basis(sym.camera_matrix)
        start_cobra = position(cobra + sym.OBJ_POS)
        start_viper = position(viper + sym.OBJ_POS)
        start_station = basis(station + sym.OBJ_MATRIX)
        flight_keys(true)
        phase = "flight"
    elseif phase == "flight" then
        saw_controls = saw_controls | r8("keys")
        if updates == 8 then
            check(saw_controls & 0x19 == 0x19 and r8("throttle") > 1, "W/D/Q flight input failed")
            check(different(start_position, position(sym.ship_pos)), "player did not translate")
            check(different(start_camera, basis(sym.camera_matrix)), "camera did not rotate")
            check(position(cobra + sym.OBJ_POS)[3] < start_cobra[3] and
                  position(viper + sym.OBJ_POS)[3] < start_viper[3], "hostiles are not pursuing")
            check(different(start_station, basis(station + sym.OBJ_MATRIX)), "station did not rotate")
            queue_snapshot("verify_flight.png")
            flight_keys(false)
        end
        if not fps then return end

        -- Set reproducible encounters at publication. All combat transitions
        -- after each setup are performed by the cartridge CPU.
        identity(sym.camera_matrix)
        w8("camera_dirty", 0x80)
        put_position(sym.ship_pos, 0, 0, 0)
        w8("throttle", 0)
        w8("laser_energy", 32)
        place(cobra, 0, 0, 61, 2, 120)
        place(viper, 26, 9, 87, 2, 120)
        kill_start = r16("kills")
        key(3, 0x80, true) -- Space
        phase = "laser"
    elseif phase == "laser" then
        lock_seen = lock_seen or r8("target_lock") == 1
        if not hit_seen and attr(cobra, "OBJ_HP") == 1 then
            hit_seen = true
            check(r8("hit_flash") > 0 and r8("laser_timer") >= 4 and r8("laser_energy") < 32, "hit pulse feedback failed")
            check(frame_samples >= 18, "hit DAC writes missing")
            queue_snapshot("verify_laser.png")
        end
        if r16("kills") ~= kill_start then
            key(3, 0x80, false)
            check(lock_seen and hit_seen and delta(kill_start, r16("kills")) == 1, "lock/hit/kill sequence failed")
            check(attr(cobra, "OBJ_FLAGS") & sym.EXPLODING ~= 0, "kill did not start explosion")
            check(r8("scanner_contacts") == 2, "destroyed hostile still on scanner")
            check(frame_samples >= 48, "explosion DAC writes missing")
            explosion_steps = 1
            phase = "explosion"
        end
    elseif phase == "explosion" then
        local flags = attr(cobra, "OBJ_FLAGS")
        if flags & sym.EXPLODING ~= 0 then
            explosion_steps = explosion_steps + 1
            if explosion_steps == 9 then queue_snapshot("verify_combat.png") end
        elseif active(cobra) then
            respawned = attr(cobra, "OBJ_HP") == 2 and r8("scanner_contacts") == 3
                and position(cobra + sym.OBJ_POS)[3] > 0
            check(respawned, "hostile failed to respawn ahead")
            check(explosion_steps == sym.EXPL_FRAMES, "explosion has incorrect duration")
            place(cobra, -31, 0, 20, 2, 1)
            place(viper, 12, 0, -18, 2, 1)
            w16(viper + sym.OBJ_VEL + 4, -256)
            w8("shield_fwd", 32)
            w8("shield_aft", 32)
            phase = "shields"
        end
    elseif phase == "shields" then
        near_count = r8("near_clip_count")
        check(near_count > 0, "close pass emitted no clipped 3D edges")
        check(attr(viper, "OBJ_FLAGS") & sym.PEELING ~= 0
              and position(viper + sym.OBJ_POS)[3] < -18 * 256,
              "near hostile did not bank and depart aft")
        forward_width, aft_width = bar_width(169), bar_width(179)
        check(r8("shield_fwd") == 24 and r8("shield_aft") == 24, "front/aft damage routed incorrectly")
        check(forward_width == 24 and aft_width == 24, "shield pixels did not drain")
        check(frame_samples >= 32 and r8("enemy_flash") > 0, "incoming laser feedback missing")
        queue_snapshot("verify_shields.png")
        phase = "recharge"
    elseif phase == "recharge" then
        if r8("shield_fwd") > 24 and r8("shield_aft") > 24 then
            recharged = bar_width(169) == r8("shield_fwd") and bar_width(179) == r8("shield_aft")
            check(recharged, "shield recharge pixels do not match values")
            place(cobra, 7, 0, 55, 2, 1)
            place(viper, 27, 0, -82, 2, 100)
            w8("shield_fwd", 1)
            phase = "drain"
        end
    elseif phase == "drain" then
        check(r8("shield_fwd") == 0 and r8("hull_breach") == 0, "first hit at low shield triggered breach")
        memory:write_u8(cobra + sym.OBJ_AI, 1)
        phase = "breach"
    elseif phase == "breach" then
        check(r8("hull_breach") > 0 and frame_samples >= 48, "hit on empty shield did not trigger breach and sound")
        phase = "reset"
    elseif phase == "reset" then
        if r8("hull_breach") ~= 0 then return end
        reset_seen = r8("shield_fwd") == 32 and r8("shield_aft") == 32
            and r8("scanner_contacts") == 3 and delta(kill_start, r16("kills")) == 1
        check(reset_seen, "breach reset did not restore the arena and preserve the tally")
        phase = "report"
    end
end

local swap_tap = memory:install_write_tap(sym.swap_req, sym.swap_req, "verify_publications",
    function(_, value)
        if value == 1 then on_publish() end
    end)

local finished = false
emu.register_frame_done(function()
    if finished then return end
    local jiffies, frames = r16("jiffy_tick"), r16("frame_count")
    for i = #snapshots, 1, -1 do
        local capture = snapshots[i]
        if capture[3] then
            local err = screen:snapshot(capture[1])
            check(err == nil, string.format("snapshot %s failed: %s", capture[1], tostring(err)))
            table.remove(snapshots, i)
            captures = captures + 1
        elseif delta(capture[2], frames) > 0 then
            -- Wait one more video callback for scanout of the swapped page.
            capture[3] = true
        end
    end

    if phase == "flight" and not fps then
        if perf_start == nil then
            perf_start, perf_frames = jiffies, frames
        elseif delta(perf_start, jiffies) >= 120 then
            local elapsed = delta(perf_start, jiffies)
            local presented = delta(perf_frames, frames)
            fps = presented * 60 / elapsed
            check(elapsed == 120 and fps >= 8, "performance below 8 FPS or sample window missed")
            print(string.format("Flight performance: %d frames across %d jiffies, %.2f FPS", presented, elapsed, fps))
        end
    end

    if phase == "report" or jiffies > 1500 then
        check(phase == "report", "timed out at " .. phase)
        check(worst_basis < 0.001, "matrix basis error reached 0.1%")
        check(captures == 5, "missing snapshots")
        print(string.format("Boot: 3 objects, 3 contacts, full FWD/AFT bars; basis error %.4f%%", worst_basis * 100))
        print(string.format("Combat: lock=%s hit=%s kills=%d explosion_frames=%s respawn=%s near_clips=%s",
            tostring(lock_seen), tostring(hit_seen), r16("kills"), tostring(explosion_steps),
            tostring(respawned), tostring(near_count)))
        print(string.format("Shields: FWD=%s AFT=%s pixels after damage; recharge=%s breach_reset=%s",
            tostring(forward_width), tostring(aft_width), tostring(recharged), tostring(reset_seen)))
        for _, failure in ipairs(failures) do print("VERIFY FAILURE: " .. failure) end
        print(#failures == 0 and "VERIFY RESULT: PASS" or "VERIFY RESULT: FAIL")
        swap_tap:remove()
        dac_tap:remove()
        finished = true
        machine:exit()
    end
end)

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

local function point_at_player(object)
    local p = position(object + sym.OBJ_POS)
    local x, y, z = -p[1], -p[2], -p[3]
    local length = math.sqrt(x*x + y*y + z*z)
    x, y, z = x/length, y/length, z/length
    local horizontal = math.sqrt(x*x + z*z)
    local rx, rz = z/horizontal, -x/horizontal
    local axes = {rx, 0, rz, y*rz, z*rx - x*rz, -y*rx, x, y, z}
    for i, value in ipairs(axes) do
        w16(object + sym.OBJ_MATRIX + 2*(i-1), math.floor(value*16384 + 0.5))
    end
end

local function heading_alignment(object)
    local p, player = position(object + sym.OBJ_POS), position(sym.ship_pos)
    local axes = basis(object + sym.OBJ_MATRIX)
    local x, y, z = signed(delta(p[1], player[1])), signed(delta(p[2], player[2])), signed(delta(p[3], player[3]))
    return (axes[7]*x + axes[8]*y + axes[9]*z) / (16384 * math.sqrt(x*x + y*y + z*z))
end

local function live_bolts()
    local live = {}
    for i = 0, sym.BOLT_COUNT - 1 do
        local slot = sym.bolts + i * sym.BOLT_SIZE
        if memory:read_u8(slot + sym.BOLT_TTL) > 0 then live[#live + 1] = slot end
    end
    return live
end

local function pixel(x, y)
    if x < 0 or x > 255 or y < 0 or y >= sym.VIEW_H then return false end
    return memory:read_u8(r16("back_buf") + 32*y + x//8) & (0x80 >> (x%8)) ~= 0
end

local function nearby_pixel(x, y)
    for dy = -1, 1 do
        for dx = -1, 1 do
            if pixel(x+dx, y+dy) then return true end
        end
    end
    return false
end

local function different(a, b)
    for i, v in ipairs(a) do if b[i] ~= v then return true end end
    return false
end

local failures = {}
local function check(ok, message)
    if not ok then failures[#failures + 1] = message end
end

local function verify_celestials()
    local player = position(sym.ship_pos)
    local bodies = {{-85, -43, 117, 20}, {-116, -28, 122, 6}, {88, 48, 124, 10}}
    for i, body in ipairs(bodies) do
        local x, y, z = body[1] - player[1]/256, body[2] - player[2]/256, body[3] - player[3]/256
        local cx = math.floor(sym.CX + 100*x/z + 0.5)
        local cy = math.floor(sym.CY - 100*y/z + 0.5)
        local r = math.max(4, math.floor(100*body[4]/z + 0.5))
        check(nearby_pixel(cx+r, cy) and nearby_pixel(cx-r, cy) and
              nearby_pixel(cx, cy+r) and nearby_pixel(cx, cy-r),
              "celestial outline not in framebuffer for body " .. i)
        if i == 1 then
            check(pixel(cx, cy+r//4), "planet equator missing")
        elseif i == 3 then
            check(nearby_pixel(cx+r+5, cy) and nearby_pixel(cx-r-5, cy) and
                  nearby_pixel(cx, cy+r+5) and nearby_pixel(cx, cy-r-5), "sun flares missing")
        end
    end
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
local short_start, short_frames, short_fps
local start_position, start_camera, start_cobra, start_viper, start_station
local saw_controls, lock_seen, hit_seen = 0, false, false
local kill_start, explosion_steps, near_count, forward_width, aft_width
local respawned, recharged, reset_seen
local phase_start, start_heading, heading_seen, bank_seen, peel_seen
local front_slot, front_head, aft_slot
local front_hit, aft_hit, streak_seen, dodge_seen = false, false, false, false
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
        check(r8("disk_present") == 0 and r8("cmdr_loaded") == 0 and r16("objects") == sym.cobra_mesh,
            "standalone boot did not retain ROM meshes")
        check(active(cobra) and active(station) and active(viper), "boot arena objects are inactive")
        check(attr(station, "OBJ_FLAGS") == sym.STATION, "boot station is not neutral")
        check(r8("scanner_contacts") == 3, "boot scanner has fewer than three contacts")
        check(r8("shield_fwd") == 32 and r8("shield_aft") == 32, "boot shields are not full")
        check(bar_width(169) == 32 and bar_width(179) == 32, "boot shield pixels are not full")
        verify_celestials()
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
            local station_basis = basis(station + sym.OBJ_MATRIX)
            check(different(start_station, station_basis), "station did not rotate")
            for i = 7, 9 do
                check(math.abs(start_station[i] - station_basis[i]) < 8, "station moved its local Z axis")
            end
            queue_snapshot("verify_flight.png")
            flight_keys(false)
        end
        for _, object in ipairs({cobra, viper}) do
            if attr(object, "OBJ_FLAGS") & sym.PEELING ~= 0 then
                local v = position(object + sym.OBJ_VEL)
                local m = basis(object + sym.OBJ_MATRIX)
                local agreement = (m[7]*v[1] + m[8]*v[2] + m[9]*v[3]) /
                    (16384 * math.sqrt(v[1]*v[1] + v[2]*v[2] + v[3]*v[3]))
                peel_seen = peel_seen or agreement > 0.95
            end
        end
        if not fps then return end
        check(peel_seen, "hostile nose did not align with its peel-off velocity")

        -- Set reproducible encounters at publication. All combat transitions
        -- after each setup are performed by the cartridge CPU.
        identity(sym.camera_matrix)
        w8("camera_dirty", 0x80)
        put_position(sym.ship_pos, 0, 0, 0)
        w8("throttle", 0)
        w8("laser_energy", 32)
        place(cobra, 16, 13, -76, 2, 1)
        -- Put the nose along -Z, away from the player behind this ship.
        w16(cobra + sym.OBJ_MATRIX, -16384)
        w16(cobra + sym.OBJ_MATRIX + 16, -16384)
        place(viper, 26, 9, 87, 2, 120)
        start_heading = heading_alignment(cobra)
        phase_start = updates
        phase = "heading"
    elseif phase == "heading" then
        local alignment = heading_alignment(cobra)
        if updates == phase_start + 1 then
            check(#live_bolts() == 0, "hostile fired while its nose faced away")
            memory:write_u8(cobra + sym.OBJ_AI, 120)
        end
        bank_seen = bank_seen or math.abs(basis(cobra + sym.OBJ_MATRIX)[2]) > 1024
        if alignment < 0.98 and updates < phase_start + 48 then return end
        check(start_heading < -0.9 and alignment >= 0.98 and bank_seen, "hostile did not bank and align nose")
        heading_seen = alignment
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
            place(cobra, -22, 4, 62, 2, 1)
            point_at_player(cobra)
            place(viper, 10, -2, -61, 2, 1)
            point_at_player(viper)
            w8("shield_fwd", 32)
            w8("shield_aft", 32)
            phase = "spawn"
        end
    elseif phase == "spawn" then
        local live = live_bolts()
        check(#live == 2, "aligned hostiles did not spawn two bolts")
        front_slot, aft_slot = live[1], live[2]
        if not aft_slot then phase = "report"; return end
        front_head = position(front_slot)
        for i, object in ipairs({cobra, viper}) do
            local origin = position(object + sym.OBJ_POS)
            local muzzle = position(live[i])
            local matrix = basis(object + sym.OBJ_MATRIX)
            local nose = i == 1 and 20 or 22
            for axis = 1, 3 do
                check(math.abs(muzzle[axis] - origin[axis] - nose*256*matrix[axis+6]/16384) < 2,
                      "bolt did not start on the model nose")
            end
        end
        check(r8("shield_fwd") == 32 and r8("shield_aft") == 32, "spawn instantly damaged shields")
        phase = "travel"
    elseif phase == "travel" then
        local head = position(front_slot)
        local velocity = position(front_slot + sym.BOLT_VEL)
        if not streak_seen and memory:read_u8(front_slot + sym.BOLT_TTL) > 0 then
            local last = front_head
            local ttl = memory:read_u8(front_slot + sym.BOLT_TTL)
            local tail_steps = math.min(2, sym.BOLT_LIFE - ttl)
            for axis = 1, 3 do
                check(head[axis] - last[axis] == velocity[axis], "bolt did not advance in world coordinates")
            end
            local function projected(record)
                return signed(memory:read_u16(record)), signed(memory:read_u16(record + 2))
            end
            local x, y = projected(sym.spark_head)
            local tx, ty = projected(sym.spark_tail)
            local cx = sym.CX + 100*head[1]/head[3]
            local cy = sym.CY - 100*head[2]/head[3]
            local tail_x = head[1] - velocity[1]*tail_steps
            local tail_y = head[2] - velocity[2]*tail_steps
            local tail_z = head[3] - velocity[3]*tail_steps
            local tcx = sym.CX + 100*tail_x/tail_z
            local tcy = sym.CY - 100*tail_y/tail_z
            check(math.abs(x-cx) < 1 and math.abs(y-cy) < 1 and
                  math.abs(tx-tcx) < 1 and math.abs(ty-tcy) < 1, "bolt endpoints do not match perspective")
            if math.abs(x-tx) + math.abs(y-ty) >= 2 then
                streak_seen = pixel(x, y) and pixel(tx, ty)
                check(streak_seen, "projected bolt endpoints not drawn")
                queue_snapshot("verify_bolts.png")
            end
            front_head = head
        end
        near_count = math.max(near_count or 0, r8("near_clip_count"))
        if r8("shield_fwd") < 32 and not front_hit then
            front_hit = true
            forward_width = bar_width(169)
            check(r8("shield_fwd") == 24 and forward_width == 24 and
                  memory:read_u8(front_slot + sym.BOLT_TTL) == 0 and
                  r8("shield_flash") ~= 0 and frame_samples >= 16,
                  "forward hit did not drain shield, despawn bolt, flash, and play DAC")
            queue_snapshot("verify_shields.png")
        end
        if r8("shield_aft") < 32 and not aft_hit then
            aft_hit = true
            aft_width = bar_width(179)
            check(r8("shield_aft") == 24 and aft_width == 24 and
                  memory:read_u8(aft_slot + sym.BOLT_TTL) == 0 and
                  frame_samples >= 16, "aft hit did not drain shield, despawn bolt, and play DAC")
        end
        if #live_bolts() > 0 then return end
        check(front_hit and aft_hit and streak_seen, "bolt travel, streak, or shield hit not observed")
        check(near_count > 0, "bolt encounter emitted no near-plane intersections")
        phase = "recharge"
    elseif phase == "recharge" then
        if r8("shield_fwd") > 24 and r8("shield_aft") > 24 then
            recharged = bar_width(169) == r8("shield_fwd") and bar_width(179) == r8("shield_aft")
            check(recharged, "shield recharge pixels do not match values")
            place(cobra, -16, 0, 74, 2, 1)
            point_at_player(cobra)
            place(viper, 27, 0, -82, 2, 120)
            w8("shield_fwd", 32)
            phase = "dodge_spawn"
        end
    elseif phase == "dodge_spawn" then
        local live = live_bolts()
        check(#live == 1, "dodge fixture did not spawn a bolt")
        if #live == 0 then phase = "report"; return end
        front_slot = live[1]
        local head, vel = position(front_slot), position(front_slot + sym.BOLT_VEL)
        local intercept_x = head[1] - head[3]*vel[1]/vel[3]
        -- Slide and accelerate in reverse to move away from the shot's path.
        local right = intercept_x < 0
        key(1, right and 0x10 or 0x04, true) -- L or J
        key(1, 0x02, true) -- I
        front_head = {position(sym.ship_pos), right}
        w8("throttle", 252)
        memory:write_u8(cobra + sym.OBJ_AI, 120)
        phase = "dodge"
    elseif phase == "dodge" then
        if #live_bolts() > 0 then return end
        key(1, front_head[2] and 0x10 or 0x04, false)
        key(1, 0x02, false)
        dodge_seen = different(front_head[1], position(sym.ship_pos)) and r8("shield_fwd") == 32
        check(dodge_seen, "player slide did not dodge an in-flight bolt")
        put_position(sym.ship_pos, 0, 0, 0)
        w8("throttle", 0)
        place(cobra, 7, 0, 56, 2, 1)
        point_at_player(cobra)
        w8("shield_fwd", 1)
        phase = "drain"
    elseif phase == "drain" then
        if r8("shield_fwd") ~= 0 then return end
        check(r8("hull_breach") == 0, "first hit at low shield triggered breach")
        w8("flight_step", r8("flight_step") & 0xF8)
        place(cobra, 7, 0, 56, 2, 1)
        point_at_player(cobra)
        phase = "breach"
    elseif phase == "breach" then
        if r8("hull_breach") == 0 then return end
        check(frame_samples >= 48, "hit on empty shield did not trigger breach and sound")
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

    if phase == "flight" and not short_fps then
        if short_start == nil then
            short_start, short_frames = jiffies, frames
        elseif delta(short_start, jiffies) >= 120 then
            local elapsed = delta(short_start, jiffies)
            local presented = delta(short_frames, frames)
            short_fps = presented * 60 / elapsed
            print(string.format("First flight sample: %d frames across %d jiffies, %.2f FPS", presented, elapsed, short_fps))
        end
    end

    -- Measure a longer stretch after releasing the input-test keys so the
    -- result includes normal pursuit and peel-off over the steady workload.
    if phase == "flight" and updates >= 8 and not fps then
        if perf_start == nil then
            perf_start, perf_frames = jiffies, frames
        elseif delta(perf_start, jiffies) >= 480 then
            local elapsed = delta(perf_start, jiffies)
            local presented = delta(perf_frames, frames)
            fps = presented * 60 / elapsed
            check(elapsed == 480 and fps >= 8, "performance below 8 FPS or sample window missed")
            print(string.format("Steady-state flight: %d frames across %d jiffies, %.2f FPS", presented, elapsed, fps))
        end
    end

    if phase == "report" or jiffies > 1500 then
        check(phase == "report", "timed out at " .. phase)
        check(worst_basis < 0.001, "matrix basis error reached 0.1%")
        check(captures == 6, "missing snapshots")
        print(string.format("Boot: 3 objects, 3 contacts, full FWD/AFT bars; basis error %.4f%%", worst_basis * 100))
        print(string.format("Combat: lock=%s hit=%s kills=%d explosion_frames=%s respawn=%s near_clips=%s",
            tostring(lock_seen), tostring(hit_seen), r16("kills"), tostring(explosion_steps),
            tostring(respawned), tostring(near_count)))
        print(string.format("Heading: nose alignment %.3f, bank=%s peel=%s; bolts: streak=%s dodge=%s",
            heading_seen or 0, tostring(bank_seen), tostring(peel_seen), tostring(streak_seen), tostring(dodge_seen)))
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

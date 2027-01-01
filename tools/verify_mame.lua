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
local function signed_byte(byte) return byte < 128 and byte or byte - 256 end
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

local function point_at_player(object, lateral_offset)
    local p = position(object + sym.OBJ_POS)
    local x, y, z = (lateral_offset or 0)*256 - p[1], -p[2], -p[3]
    local length = math.sqrt(x*x + y*y + z*z)
    x, y, z = x/length, y/length, z/length
    local horizontal = math.sqrt(x*x + z*z)
    local rx, rz = z/horizontal, -x/horizontal
    local axes = {rx, 0, rz, y*rz, z*rx - x*rz, -y*rx, x, y, z}
    for i, value in ipairs(axes) do
        w16(object + sym.OBJ_MATRIX + 2*(i-1), math.floor(value*16384 + 0.5))
    end
end

local function nose_velocity(object)
    local v = position(object + sym.OBJ_VEL)
    local m = basis(object + sym.OBJ_MATRIX)
    local magnitude = math.sqrt(v[1]^2 + v[2]^2 + v[3]^2)
    if magnitude == 0 then return 0 end
    return (m[7]*v[1] + m[8]*v[2] + m[9]*v[3]) / (16384 * magnitude)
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
    if x < 0 or x > 255 or y < 0 or y >= 192 then return false end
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

local function q8_long(address)
    local value = memory:read_u8(address) * 65536 + memory:read_u16(address+1)
    return (value >= 0x800000 and value-0x1000000 or value) / 256
end

local function verify_celestials()
    local suns, planets, moons = 0, 0, 0
    for i = 0, sym.N_BODIES-1 do
        local body = sym.celestial_bodies + i * sym.BODY_SIZE
        local kind = memory:read_u8(body + sym.BODY_KIND)
        if kind ~= 0 then
            local x = q8_long(body) - q8_long(sym.system_pos)
            local y = q8_long(body+3) - q8_long(sym.system_pos+3)
            local z = q8_long(body+6) - q8_long(sym.system_pos+6)
            local cx = math.floor(sym.CX + 100*x/z + 0.5)
            local cy = math.floor(sym.CY - 100*y/z + 0.5)
            local r = math.max(2, math.floor(100*memory:read_u16(body+sym.BODY_RADIUS)/z + 0.5))
            check(nearby_pixel(cx+r, cy) and nearby_pixel(cx-r, cy) and
                  nearby_pixel(cx, cy+r) and nearby_pixel(cx, cy-r),
                  "celestial outline not in framebuffer for body " .. i)
            if kind == sym.BODY_SUN then
                suns = suns + 1
                check(nearby_pixel(cx+r+5, cy) and nearby_pixel(cx-r-5, cy) and
                      nearby_pixel(cx, cy+r+5) and nearby_pixel(cx, cy-r-5), "sun flares missing")
            elseif kind == sym.BODY_PLANET then
                planets = planets + 1
                check(nearby_pixel(cx, cy+r//4), "planet chord missing")
            else
                moons = moons + 1
            end
        end
    end
    check(suns == 2 and planets == 2 and moons == 1, "wrong opening orbital layout")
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
local dust_start, turn_start, collision_depth, rear_before, key_frame
local front_slot, front_head, aft_slot
local front_hit, aft_hit, streak_seen, dodge_seen = false, false, false, false
local dac_writes, frame_samples = 0, 0
local dac_tap = memory:install_write_tap(0xFF20, 0xFF20, "sample_dac", function()
    dac_writes = dac_writes + 1
end)

local composed_objects = {}
local last_matrix_byte = sym.combined_matrix + 17
local matrix_tap = memory:install_write_tap(last_matrix_byte, last_matrix_byte, "verify_model_view",
    function(_, low_byte)
        local object = r16("object_ptr")
        if object ~= cobra and object ~= station and object ~= viper or composed_objects[object] then return end
        local model = basis(object + sym.OBJ_MATRIX)
        local camera = basis(sym.camera_matrix)
        local combined = basis(sym.combined_matrix)
        combined[9] = signed(memory:read_u8(last_matrix_byte-1)*256 + low_byte)
        for i = 0, 2 do
            for j = 0, 2 do
                local dot = 0
                for axis = 1, 3 do dot = dot + camera[3*i+axis]*model[3*j+axis] end
                check(combined[3*i+j+1] == (dot+8192)//16384,
                    string.format("$%04X matrix [%d,%d]: got %d, expected %d",
                        object, i, j, combined[3*i+j+1], (dot+8192)//16384))
            end
        end
        composed_objects[object] = true
    end)

local function queue_snapshot(name)
    snapshots[#snapshots + 1] = {name, r16("frame_count")}
end

local detail_reads, detail_taps = {}, {}
local detail_models = {"cobra_mesh", "station_mesh", "viper_mesh"}
for _, name in ipairs(detail_models) do
    local mesh = sym[name]
    local first = mesh + 3 + 3*memory:read_u8(mesh) + 5*memory:read_u8(mesh+1) + 4*memory:read_u8(mesh+2)
    local count = memory:read_u8(first)
    detail_taps[#detail_taps+1] = memory:install_read_tap(first+1, first+3*count, name .. "_details",
        function(address)
            local pc = cpu.state.PC.value
            local model = detail_reads[name]
            if model and pc >= sym.cache_visible_edge and pc < sym.mark_next and (address-first)%3 == 1 then
                model[memory:read_u8(address+2)] = true
            end
        end)
end

local function setup_details(nose_visible)
    local direction = nose_visible and -1 or 1
    local cant = 9830
    local level = 13107
    local function pose(object, heading)
        local m = {heading*16384, 0, 0, 0, level, -cant, 0, cant*heading, level*heading}
        for i, element in ipairs(m) do w16(object + sym.OBJ_MATRIX + 2*(i-1), element) end
    end
    put_position(sym.ship_pos, 0, 0, 0)
    place(cobra, -16, -6, 48, 2, 120)
    place(viper, 22, 11, 49, 2, 120)
    pose(cobra, direction)
    pose(viper, direction)
    put_position(station+sym.OBJ_POS, -62, 22, 80)
    identity(station + sym.OBJ_MATRIX)
    w16(station+sym.OBJ_MATRIX, direction*16384)
    w16(station+sym.OBJ_MATRIX+16, direction*16384)
    for _, name in ipairs(detail_models) do detail_reads[name] = {} end
    w8("lod_level", 1)
end

local verify_docking = assert(loadfile(assert(os.getenv("RIMRUNNER_VERIFY_DOCKING"))))()
local dock_step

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
        check(r8("hw_flags") == 0 and r8("lod_level") == 0, "Incorrect stock hardware flags or LOD")
        check(r8("easy_mode") == 0 and r8("roll_rate") == 0 and r16("dock_count") == 0,
              "Incorrect initial difficulty, rate, or dock tally")
        local forward = basis(station+sym.OBJ_MATRIX)
        local p = position(station+sym.OBJ_POS)
        check(-(p[1]*forward[7] + p[2]*forward[8] + p[3]*forward[9]) >
              0.99*16384*math.sqrt(p[1]^2+p[2]^2+p[3]^2), "Spawn does not face the docking corridor")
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
                check(start_station[i] == station_basis[i], "station moved its local Z axis")
            end
            queue_snapshot("verify_flight.png")
            flight_keys(false)
        end
        for _, object in ipairs({cobra, viper}) do
            local agreement = nose_velocity(object)
            check(agreement > 0.999, "fighter velocity drifted away from its nose")
            if attr(object, "OBJ_FLAGS") & sym.PEELING ~= 0 then
                peel_seen = peel_seen or agreement > 0.997
            end
        end
        if not fps then return end
        check(peel_seen, "hostile nose did not align with its peel-off velocity")

        -- Set reproducible encounters at publication. All combat transitions
        -- after each setup are performed by the cartridge CPU.
        w8("roll_rate", 0)
        w8("pitch_rate", 0)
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
            place(cobra, -22, 4, 66, 2, 1)
            point_at_player(cobra, 4) -- offset the shot within the shield to expose its streak
            place(viper, 10, -2, -61, 2, 1)
            point_at_player(viper)
            w8("shield_fwd", 32)
            w8("shield_aft", 32)
            phase = "spawn"
        end
    elseif phase == "spawn" then
        local live = live_bolts()
        check(#live == 2, "aligned hostiles did not spawn two bolts")
        check(frame_samples >= 28, "enemy fire did not emit the DAC chirps")
        local x = signed(memory:read_u16(sym.spark_head))
        local y = signed(memory:read_u16(sym.spark_head+2))
        check(pixel(x-3, y-3) and pixel(x+3, y-3), "gun port muzzle flash missing")
        queue_snapshot("verify_muzzle.png")
        front_slot, aft_slot = live[1], live[2]
        if not aft_slot then phase = "report"; return end
        front_head = position(front_slot)
        for i, object in ipairs({cobra, viper}) do
            local origin = position(object + sym.OBJ_POS)
            local muzzle = position(live[i])
            local velocity = position(live[i] + sym.BOLT_VEL)
            local matrix = basis(object + sym.OBJ_MATRIX)
            local nose = i == 1 and 20 or 22
            for axis = 1, 3 do
                check(math.abs(muzzle[axis] - origin[axis] - nose*256*matrix[axis+6]/16384) < 2,
                      "bolt did not start on the model nose")
                check(velocity[axis] == matrix[axis+6] // 8, "bolt did not follow the nose axis")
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
            local tail_steps = math.min(3, sym.BOLT_LIFE - ttl)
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
        key(1, right and 0x10 or 0x20, true) -- L or M
        key(1, 0x02, true) -- I
        front_head = {position(sym.ship_pos), right}
        w8("throttle", 252)
        memory:write_u8(cobra + sym.OBJ_AI, 120)
        phase = "dodge"
    elseif phase == "dodge" then
        if #live_bolts() > 0 then return end
        key(1, front_head[2] and 0x10 or 0x20, false)
        key(1, 0x02, false)
        dodge_seen = different(front_head[1], position(sym.ship_pos)) and r8("shield_fwd") == 32
        check(dodge_seen, "player slide did not dodge an in-flight bolt")
        w8("throttle", 0)
        phase = "dodge_release"
    elseif phase == "dodge_release" then
        -- Wait for the released strafe keys to clear the projectile lead.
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
        w16(sym.game_minute, 0)
        w8("impulse_status", 0)
        key(1, 0x04, true) -- J from the opening arena
        key_frame = updates
        phase = "boot_impulse"
    elseif phase == "boot_impulse" then
        if r8("impulse_frames") == 0 and updates < key_frame+4 then return end
        check(r8("impulse_status") == 3 and r8("impulse_frames") == 6, "Opening arena blocked impulse")
        check(frame_samples >= 49, "Impulse sweep was not sent to the DAC")
        check(r16("game_minute") == 90, "Opening impulse charged incorrect time")
        for _, object in ipairs({cobra, viper}) do
            local p = position(object + sym.OBJ_POS)
            local player = position(sym.ship_pos)
            check(math.abs(signed(delta(p[3], player[3]))) > 94*256, "Impulse left a hostile in the local bubble")
        end
        queue_snapshot("verify_impulse.png")
        key(1, 0x04, false)
        key(6, 0x80, true) -- Shift
        key_frame = updates
        phase = "shift_hold"
    elseif phase == "shift_hold" then
        if updates < key_frame+2 then return end
        check(r8("yaw_mode") == 0, "Shift toggled before release")
        key(6, 0x80, false)
        key_frame = updates
        phase = "shift_release"
    elseif phase == "shift_release" then
        if r8("yaw_mode") == 0 and updates < key_frame+4 then return end
        check(r8("yaw_mode") == 1 and pixel(62, 172), "Shift release did not enable the yaw marker")
        turn_start = basis(sym.camera_matrix)
        key(0, 0x10, true) -- D
        key_frame = updates
        phase = "yaw_control"
    elseif phase == "yaw_control" then
        local basis_now = basis(sym.camera_matrix)
        if not different(basis_now, turn_start) and updates < key_frame+4 then return end
        check(math.abs(basis_now[7]-turn_start[7]) > 800 and basis_now[2] == turn_start[2],
              "D did not yaw in yaw mode")
        key(0, 0x10, false)
        key(6, 0x80, true)
        key(5, 0x08, true) -- semicolon
        key_frame = updates
        phase = "plus_hold"
    elseif phase == "plus_hold" then
        if updates < key_frame+4 then return end
        check(r8("throttle") > 1, "Shift-semicolon did not increase throttle")
        key(5, 0x08, false)
        phase = "plus_release_semi"
    elseif phase == "plus_release_semi" then
        key(6, 0x80, false)
        phase = "plus_release_shift"
    elseif phase == "plus_release_shift" then
        check(r8("yaw_mode") == 1, "Shift-semicolon changed yaw mode")
        key(6, 0x80, true)
        key_frame = updates
        phase = "roll_switch"
    elseif phase == "roll_switch" then
        if updates < key_frame+2 then return end
        key(6, 0x80, false)
        key_frame = updates
        phase = "roll_ready"
    elseif phase == "roll_ready" then
        if r8("yaw_mode") ~= 0 and updates < key_frame+4 then return end
        check(r8("yaw_mode") == 0 and not pixel(62, 172), "Roll mode left a stale yaw marker")
        turn_start = basis(sym.camera_matrix)
        key(0, 0x10, true)
        key_frame = updates
        phase = "roll_control"
    elseif phase == "roll_control" then
        if updates < key_frame+5 then return end
        local basis_now = basis(sym.camera_matrix)
        check(different(basis_now, turn_start) and
              math.abs(basis_now[7]-turn_start[7]) <= 4,
              "D did not roll in roll mode")
        key(0, 0x10, false)
        identity(sym.camera_matrix)
        w8("camera_dirty", 0x80)
        w8("roll_rate", 0)
        w8("throttle", 4)
        dust_start = {}
        for i = 0, sym.DUST_COUNT-1 do
            dust_start[i] = memory:read_u8(sym.dust_particles+i*sym.DUST_SIZE+2)
        end
        phase = "dust"
    elseif phase == "dust" then
        local moving = 0
        for i = 0, sym.DUST_COUNT-1 do
            local depth = memory:read_u8(sym.dust_particles+i*sym.DUST_SIZE+2)
            if depth == dust_start[i]-4 then moving = moving + 1 end
        end
        check(moving >= 4, "Foreground dust did not flow with forward thrust")
        local p = position(sym.ship_pos)
        put_position(station+sym.OBJ_POS, p[1]/256, p[2]/256, p[3]/256+20)
        collision_depth = p[3]+20*256
        rear_before = r8("shield_aft")
        w8("throttle", 0)
        phase = "collision"
    elseif phase == "collision" then
        check(r8("shield_fwd") == 20 and r8("shield_aft") == rear_before, "Collision damaged the wrong shield")
        check(r8("impact_frames") == 5 and frame_samples >= 30, "Collision feedback timer or hull thud missing")
        check(pixel(8,10) and pixel(247,10) and pixel(8,133) and pixel(247,133), "Collision corners missing")
        check(math.abs(collision_depth-position(sym.ship_pos)[3]) > 25*256, "Station collision did not separate")
        queue_snapshot("verify_collision.png")
        key(1, 0x04, true)
        key_frame = updates
        phase = "blocked_impulse"
    elseif phase == "blocked_impulse" then
        if r8("impulse_frames") == 0 and updates < key_frame+4 then return end
        check(r8("impulse_status") == 1 and r8("impulse_frames") == 6, "Mass lock feedback timer missing")
        check(frame_samples >= 23 and pixel(sym.CX-10,sym.CY-10) and pixel(sym.CX+10,sym.CY+10),
              "Mass lock buzz or reticle flash missing")
        queue_snapshot("verify_mass_lock.png")
        key(1, 0x04, false)
        setup_details(true)
        phase = "details_front"
    elseif phase == "details_front" then
        check(detail_reads.station_mesh[5], "Coriolis docking bay face was not visible")
        for _, name in ipairs({"cobra_mesh", "viper_mesh"}) do
            local seen = detail_reads[name]
            check(seen[4] and seen[255] and not seen[3], name .. " front canopy, barrel, or exhaust culling")
        end
        queue_snapshot("verify_details_front.png")
        setup_details(false)
        phase = "details_rear"
    elseif phase == "details_rear" then
        check(not detail_reads.station_mesh[5], "Coriolis docking slot was drawn from behind")
        for _, name in ipairs({"cobra_mesh", "viper_mesh"}) do
            check(detail_reads[name][3], name .. " rear exhausts did not draw")
        end
        queue_snapshot("verify_details_rear.png")
        w8("throttle", 0)
        w8("roll_rate", 0)
        w8("pitch_rate", 0)
        key(0, 0x10, true) -- D
        key(2, 0x80, true) -- W
        key_frame = updates
        key(0, 0x40, true) -- F is ignored on Normal
        rear_before = nil
        phase = "rate_ramp"
    elseif phase == "rate_ramp" then
        if rear_before == nil then
            if r8("keys") & 9 ~= 9 or r8("engine_key_latch") & sym.FINE_ROLL_KEY == 0 then return end
            key_frame, rear_before = updates-1, (r8("flight_step")-1) % 256
        end
        local period = sym.TURN_RAMP_MASK + 1
        local ramp = math.min(((rear_before+1) % period + updates-key_frame)//period, sym.MAX_TURN_RATE)
        check(signed_byte(r8("roll_rate")) == -ramp and r8("pitch_rate") == ramp,
              string.format("Normal ramp: frame %d, step %d, keys $%02x, wanted %d, roll %d, pitch %d", updates-key_frame, r8("flight_step"), r8("keys"), ramp, signed_byte(r8("roll_rate")), r8("pitch_rate")))
        if updates < key_frame + period*sym.MAX_TURN_RATE then return end
        key(0, 0x10, false)
        key(0, 0x40, false)
        key(2, 0x80, false)
        rear_before = nil
        phase = "rate_damp"
    elseif phase == "rate_damp" then
        if rear_before == nil then
            if r8("keys") & 9 ~= 0 then return end
            key_frame, rear_before = updates-1, (r8("flight_step")-1) % 256
        end
        local period = sym.TURN_DAMP_MASK + 1
        local rate = math.max(0, sym.MAX_TURN_RATE - ((rear_before % period + updates-key_frame)//period))
        check(signed_byte(r8("roll_rate")) == -rate and r8("pitch_rate") == rate,
              string.format("Damp: frame %d, step %d, keys $%02x, wanted %d, roll %d, pitch %d", updates-key_frame, r8("flight_step"), r8("keys"), rate, signed_byte(r8("roll_rate")), r8("pitch_rate")))
        if updates < key_frame + period*sym.MAX_TURN_RATE then return end
        dock_step = verify_docking(memory, sym, key, function(easy)
            check(pixel(36,172) == easy and pixel(37,173) == easy, "Difficulty marker did not follow R")
            check(frame_samples >= 9, "Difficulty toggle click missing")
        end, function()
            check(pixel(sym.CX-17,sym.CY-12) and frame_samples >= 53, "Docking flash or chime missing")
        end)
        phase = "docking"
    elseif phase == "docking" then
        local ok, done = pcall(dock_step)
        check(ok, tostring(done))
        if not ok or done then phase = "report" end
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

    if (phase == "report" and #snapshots == 0) or jiffies > 4200 then
        check(phase == "report", "timed out at " .. phase)
        check(worst_basis < 0.001, "matrix basis error reached 0.1%")
        check(composed_objects[cobra] and composed_objects[station] and composed_objects[viper],
              "missing runtime model-view basis samples")
        check(captures == 12, "missing snapshots")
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
        matrix_tap:remove()
        for _, tap in ipairs(detail_taps) do tap:remove() end
        finished = true
        machine:exit()
    end
end)

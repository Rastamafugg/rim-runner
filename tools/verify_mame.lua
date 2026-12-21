local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"], "CoCo 6809 CPU is unavailable")
local memory = assert(cpu.spaces["program"], "CoCo program address space is unavailable")
local screen = assert(machine.screens[":screen"], "CoCo video screen is unavailable")

local addresses = {
    jiffy_tick = 0x0200,
    frame_count = 0x0202,
    keys = 0x0209,
    throttle = 0x020B,
    flight_step = 0x020C,
    laser_energy = 0x020D,
    laser_timer = 0x020E,
    camera_matrix = 0x0300,
    objects = 0x0336,
    ship_pos = 0x0267,
    swap_req = 0x0208
}

local matrix_size = 18
local object_size = 2 + matrix_size
local cobra_matrix = addresses.objects + 2
local station_matrix = cobra_matrix + object_size

local function read8(address)
    return memory:read_u8(address)
end

local function read16(address)
    return memory:read_u16(address)
end

local function counter_delta(start_value, end_value)
    return (end_value - start_value) % 65536
end

local function copy_bytes(address, count)
    local result = {}
    for index = 0, count - 1 do
        result[index + 1] = read8(address + index)
    end
    return result
end

local function bytes_differ(first, second)
    for index = 1, #first do
        if first[index] ~= second[index] then
            return true
        end
    end
    return false
end

local function read_ship_position()
    return { read16(addresses.ship_pos), read16(addresses.ship_pos + 2), read16(addresses.ship_pos + 4) }
end

local function position_changed(first, second)
    for index = 1, 3 do
        if first[index] ~= second[index] then
            return true
        end
    end
    return false
end

local function has_bit(value, mask)
    return math.floor(value / mask) % 2 == 1
end

local function set_key(row, mask, down)
    local port = assert(machine.ioport.ports[":row" .. tostring(row)], "Missing CoCo keyboard row " .. tostring(row))
    local matched = 0
    for _, field in pairs(port.fields) do
        if field.mask == mask then
            if down then
                field:set_value(1)
            else
                field:clear_value()
            end
            matched = matched + 1
        end
    end
    assert(matched > 0, string.format("No MAME keyboard field for row %d mask $%02X", row, mask))
end

local function pixel_metrics()
    local lit = 0
    local hash = 0
    local background = screen:pixel(0, 0)
    for y = 0, screen.height - 1 do
        for x = 0, screen.width - 1 do
            local color = screen:pixel(x, y)
            if color ~= background then
                lit = lit + 1
            end
            hash = (hash * 33 + color) % 4294967291
        end
    end
    return lit, hash
end

local failures = {}
local function check(condition, message)
    if not condition then
        failures[#failures + 1] = message
    end
end

local function capture(name)
    local error_text = screen:snapshot(name)
    if error_text ~= nil then
        failures[#failures + 1] = string.format("snapshot %s failed: %s", name, tostring(error_text))
    end
    return pixel_metrics()
end

local function bool_text(value)
    return value and "yes" or "no"
end

local phase = "boot"
local phase_frame = 0
local metrics = {}
local worst_basis_error = 0
local bases_sampled = 0

local function sample_basis(address)
    local rows = {}
    for row = 1, 3 do
        rows[row] = {}
        for col = 1, 3 do
            local value = read16(address + 6 * (row - 1) + 2 * (col - 1))
            rows[row][col] = (value >= 32768 and value - 65536 or value) / 16384
        end
    end
    for row = 1, 3 do
        for other = row, 3 do
            local dot = 0
            for col = 1, 3 do
                dot = dot + rows[row][col] * rows[other][col]
            end
            local error = row == other and math.abs(math.sqrt(dot) - 1) or math.abs(dot)
            worst_basis_error = math.max(worst_basis_error, error)
        end
    end
    bases_sampled = bases_sampled + 1
end

-- Sample at publication so an IRQ between rendering and frame_done
-- cannot hide the completed update.
local swap_tap = memory:install_write_tap(
    addresses.swap_req, addresses.swap_req, "sample_published_bases",
    function(_, value)
        if value == 1 then
            sample_basis(addresses.camera_matrix)
            sample_basis(cobra_matrix)
            sample_basis(station_matrix)
        end
    end
)

local boot_scene_started = false
local boot_ready_frames = 0
local boot_counter_last = read16(addresses.frame_count)
local boot_presented_updates = 0

-- src/input.asm maps W to row 2/$80, D to row 0/$10, Q to row 2/$02,
-- and SPACE to row 3/$80 on the MAME coco2b keyboard matrix.
local function flight_keys_down()
    set_key(2, 0x80, true)
    set_key(0, 0x10, true)
    set_key(2, 0x02, true)
end

local function flight_keys_up()
    set_key(2, 0x80, false)
    set_key(0, 0x10, false)
    set_key(2, 0x02, false)
end

local function counter_keys(down)
    set_key(2, 0x08, down)
    set_key(0, 0x02, down)
    set_key(0, 0x20, down)
end

local function print_report()
    swap_tap:remove()
    check(metrics.boot_jiffy ~= nil and metrics.boot_jiffy > 0, "boot jiffy counter did not advance")
    check(metrics.boot_frame ~= nil and metrics.boot_frame > 0, "boot presented-frame counter did not advance")
    check(metrics.boot_pixels ~= nil and metrics.boot_pixels > 0, "boot screen has no non-zero pixels")
    check(metrics.flight_pixels ~= nil and metrics.flight_pixels > 0, "flight screen has no non-zero pixels")
    check(metrics.flight_pitch_seen, "W pitch input was not observed")
    check(metrics.flight_roll_seen, "D roll input was not observed")
    check(metrics.flight_throttle_seen, "Q throttle input was not observed")
    check(metrics.flight_throttle_capture > metrics.throttle_start, "throttle did not increase during powered flight")
    check(metrics.attitude_at_capture, "camera attitude did not change under pitch and roll")
    check(metrics.flight_position_changed, "ship position did not change under throttle")
    check(metrics.laser_pixels ~= nil and metrics.laser_pixels > 0, "laser screen has no non-zero pixels")
    check(metrics.laser_energy_end < metrics.laser_energy_start, "laser energy did not drain")
    check(metrics.laser_visible, "laser screenshot was not captured during a visible pulse")
    check(metrics.laser_hash ~= metrics.flight_hash, "laser screenshot did not change from the flight screenshot")
    check(metrics.orbit_pixels ~= nil and metrics.orbit_pixels > 0, "orbit screen has no non-zero pixels")
    check(metrics.orbit_frame_delta > 0 and metrics.orbit_jiffy_delta > 0, "orbit counters did not advance")
    check(metrics.cobra_rotated, "Cobra model did not rotate during free flight")
    check(metrics.station_rotated, "Coriolis station model did not rotate during free flight")

    check(bases_sampled > 0, "no published orientation matrices were sampled")
    check(worst_basis_error < 0.001, "orientation length or orthogonality error reached 0.1%")

    local fps = 0
    if metrics.orbit_jiffy_delta > 0 then
        fps = metrics.orbit_frame_delta * 60.0 / metrics.orbit_jiffy_delta
    end

    print("MAME verification report (coco2b, 16 KB RAM)")
    print(string.format("Boot: jiffy=%d frame_count=%d nonzero_pixels=%d", metrics.boot_jiffy or 0, metrics.boot_frame or 0, metrics.boot_pixels or 0))
    print(string.format("Flight: W+D+Q=45 frames, counter-steer S+A+E=45, keys_seen=$%02X throttle=%d->%d->%d attitude_changed=%s ship_changed=%s nonzero_pixels=%d", metrics.flight_keys_seen or 0, metrics.throttle_start or 0, metrics.flight_throttle_capture or 0, metrics.throttle_end or 0, bool_text(metrics.attitude_at_capture), bool_text(metrics.flight_position_changed), metrics.flight_pixels or 0))
    print(string.format("Laser: energy=%d->%d throttle=%d->%d visible_timer=%d nonzero_pixels=%d", metrics.laser_energy_start or 0, metrics.laser_energy_end or 0, metrics.throttle_end or 0, metrics.laser_throttle_end or 0, metrics.laser_timer or 0, metrics.laser_pixels or 0))
    print(string.format("Orbit: delta_frames=%d delta_jiffies=%d measured_FPS=%.3f Cobra_rotated=%s station_rotated=%s nonzero_pixels=%d", metrics.orbit_frame_delta or 0, metrics.orbit_jiffy_delta or 0, fps, bool_text(metrics.cobra_rotated), bool_text(metrics.station_rotated), metrics.orbit_pixels or 0))
    print(string.format("Orientation: %d matrices sampled, worst basis error=%.4f%%", bases_sampled, worst_basis_error * 100))
    print("Screenshots: verify_boot.png, verify_flight.png, verify_laser.png, verify_orbit.png")
    if #failures == 0 then
        print("VERIFY RESULT: PASS")
    else
        for _, message in ipairs(failures) do
            print("VERIFY FAILURE: " .. message)
        end
        print("VERIFY RESULT: FAIL")
    end
end

emu.register_frame_done(function()
    phase_frame = phase_frame + 1

    if phase == "boot" then
        local current_frame = read16(addresses.frame_count)
        if current_frame ~= boot_counter_last then
            boot_presented_updates = boot_presented_updates + 1
            boot_counter_last = current_frame
            if boot_presented_updates >= 5 then
                boot_scene_started = true
            end
        end
        if boot_scene_started then
            boot_ready_frames = boot_ready_frames + 1
        end
        if boot_ready_frames >= 90 then
            metrics.boot_jiffy = read16(addresses.jiffy_tick)
            metrics.boot_frame = read16(addresses.frame_count)
            metrics.boot_pixels, metrics.boot_hash = capture("verify_boot.png")
            metrics.camera_start = copy_bytes(addresses.camera_matrix, matrix_size)
            metrics.flight_pos_start = read_ship_position()
            metrics.throttle_start = read8(addresses.throttle)

            flight_keys_down()
            phase = "flight"
            phase_frame = 0
        end
    elseif phase == "flight" then
        local key_value = read8(addresses.keys)
        metrics.flight_keys_seen = metrics.flight_keys_seen or 0
        if has_bit(key_value, 0x01) then
            metrics.flight_pitch_seen = true
            metrics.flight_keys_seen = metrics.flight_keys_seen + (metrics.flight_pitch_counted and 0 or 0x01)
            metrics.flight_pitch_counted = true
        end
        if has_bit(key_value, 0x08) then
            metrics.flight_roll_seen = true
            metrics.flight_keys_seen = metrics.flight_keys_seen + (metrics.flight_roll_counted and 0 or 0x08)
            metrics.flight_roll_counted = true
        end
        if has_bit(key_value, 0x10) then
            metrics.flight_throttle_seen = true
            metrics.flight_keys_seen = metrics.flight_keys_seen + (metrics.flight_throttle_counted and 0 or 0x10)
            metrics.flight_throttle_counted = true
        end

        if phase_frame == 45 then
            metrics.flight_throttle_capture = read8(addresses.throttle)
            metrics.attitude_at_capture = bytes_differ(metrics.camera_start, copy_bytes(addresses.camera_matrix, matrix_size))
            metrics.flight_pixels, metrics.flight_hash = capture("verify_flight.png")
            -- Counter-steer for the second half so both models remain in view at the orbit checkpoint.
            flight_keys_up()
            counter_keys(true)
        end

        if phase_frame >= 90 then
            metrics.throttle_end = read8(addresses.throttle)
            metrics.attitude_changed = bytes_differ(metrics.camera_start, copy_bytes(addresses.camera_matrix, matrix_size))
            metrics.flight_position_changed = position_changed(metrics.flight_pos_start, read_ship_position())
            flight_keys_up()
            counter_keys(false)
            set_key(3, 0x80, true)
            metrics.laser_energy_start = read8(addresses.laser_energy)
            metrics.laser_captured = false
            phase = "laser"
            phase_frame = 0
        end
    elseif phase == "laser" then
        local energy = read8(addresses.laser_energy)
        local timer = read8(addresses.laser_timer)
        local current_frame = read16(addresses.frame_count)
        if not metrics.laser_captured and not metrics.laser_candidate_frame and
            energy < metrics.laser_energy_start and timer >= 4 then
            metrics.laser_candidate_frame = current_frame
            metrics.laser_energy_at_capture = energy
            metrics.laser_timer = timer
        end
        if not metrics.laser_captured and metrics.laser_candidate_frame and
            current_frame ~= metrics.laser_candidate_frame and timer >= 4 then
            if metrics.laser_presented_once then
                metrics.laser_pixels, metrics.laser_hash = capture("verify_laser.png")
                metrics.laser_visible = true
                metrics.laser_captured = true
            else
                metrics.laser_presented_once = true
            end
        end

        if phase_frame >= 25 then
            if not metrics.laser_captured then
                metrics.laser_energy_at_capture = energy
                metrics.laser_timer = timer
                metrics.laser_pixels, metrics.laser_hash = capture("verify_laser.png")
                metrics.laser_visible = timer >= 4
                metrics.laser_captured = true
            end
            set_key(3, 0x80, false)
            metrics.laser_energy_end = read8(addresses.laser_energy)
            metrics.laser_throttle_end = read8(addresses.throttle)
            metrics.orbit_start_jiffy = read16(addresses.jiffy_tick)
            metrics.orbit_start_frame = read16(addresses.frame_count)
            metrics.orbit_start_flight_step = read8(addresses.flight_step)
            metrics.orbit_start_pos = read_ship_position()
            metrics.cobra_start = copy_bytes(cobra_matrix, matrix_size)
            metrics.station_start = copy_bytes(station_matrix, matrix_size)
            phase = "orbit"
            phase_frame = 0
        end
    elseif phase == "orbit" and phase_frame >= 120 then
        metrics.orbit_end_jiffy = read16(addresses.jiffy_tick)
        metrics.orbit_end_frame = read16(addresses.frame_count)
        metrics.orbit_frame_delta = counter_delta(metrics.orbit_start_frame, metrics.orbit_end_frame)
        metrics.orbit_jiffy_delta = counter_delta(metrics.orbit_start_jiffy, metrics.orbit_end_jiffy)
        metrics.orbit_end_step = read8(addresses.flight_step)
        metrics.cobra_rotated = bytes_differ(metrics.cobra_start, copy_bytes(cobra_matrix, matrix_size))
        metrics.station_rotated = bytes_differ(metrics.station_start, copy_bytes(station_matrix, matrix_size))
        metrics.orbit_pixels, metrics.orbit_hash = capture("verify_orbit.png")
        print_report()
        phase = "done"
    end
end)

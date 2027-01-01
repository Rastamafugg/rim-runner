local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces["program"])
local screen = assert(machine.screens[":screen"])
local mode = assert(os.getenv("RIMRUNNER_SCENARIO_MODE"))
local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end

local script_dir = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local framebuffer = dofile(script_dir .. "mame_framebuffer.lua")(memory, sym)
local function r8(name) return memory:read_u8(assert(sym[name], name)) end
local function r16(name) return memory:read_u16(assert(sym[name], name)) end
local function object(slot) return sym.objects + slot * sym.OBJ_SIZE end
local function attr(slot, field) return memory:read_u8(object(slot) + sym[field]) end
local function hull(slot, id)
    local row = sym.MESH_TABLE + 6 * id
    local mesh = sym.OVERLAY_BASE + memory:read_u16(row + 2)
    local descriptor = mesh + memory:read_u16(row + 4) - sym.HULL_SIZE
    assert(memory:read_u16(object(slot)) == mesh, "Wrong mesh in slot " .. slot)
    assert(memory:read_u16(object(slot) + sym.OBJ_HULL) == descriptor, "Wrong descriptor in slot " .. slot)
end

local function position(base, x, y, z)
    for i, value in ipairs({x, y, z}) do
        assert(memory:read_u16(base + 2*(i-1)) == (math.tointeger(value * 256) & 0xffff),
               string.format("Wrong position at $%04X axis %d", base, i))
    end
end

local function signed(value, bits)
    local sign = 1 << (bits-1)
    return (value ~ sign) - sign
end

local function camera_pos()
    local values = {}
    for i = 0, 2 do
        local base = sym.system_pos+3*i
        values[i+1] = signed(memory:read_u8(base)*65536 + memory:read_u16(base+1), 24) / 256
    end
    return values
end

local function camera_basis()
    local values = {}
    for i = 0, 8 do
        values[i+1] = signed(memory:read_u16(sym.camera_matrix+2*i), 16) / 16384
    end
    return values
end

local function place_camera(x, y, z)
    for i, value in ipairs({x, y, z}) do
        local arena = sym.ship_pos+2*(i-1)
        local world = sym.system_pos+3*(i-1)
        local fixed = value * 256
        memory:write_u16(arena, fixed & 0xffff)
        memory:write_u8(world, (fixed >> 16) & 255)
        memory:write_u16(world+1, fixed & 0xffff)
    end
end

local function equal(first, second)
    for i, value in ipairs(first) do
        if value ~= second[i] then return false end
    end
    return true
end

local function dot(a, b)
    return a[1]*b[1] + a[2]*b[2] + a[3]*b[3]
end

local function screen_center(slot)
    local base = sym.object_centers+6*slot
    local x = signed(memory:read_u16(base), 16)
    local y = signed(memory:read_u16(base+2), 16)
    local z = signed(memory:read_u16(base+4), 16)
    return math.floor(sym.CX + 100*x/z + 0.5), math.floor(r8("view_cy") - 100*y/z + 0.5), z/16
end

local function pixel(x, y)
    return framebuffer.with_page(r16("back_buf"), function(base)
        return framebuffer.read_pixel(base, x, y) ~= 0
    end)
end

local function viewport(height)
    assert(r8("view_h") == height and r8("view_cy") == height/2, "Wrong viewport height or center")
end

local function page_is_blank(page)
    framebuffer.with_page(page, function(base)
        for address = base, base + sym.FB_SIZE - 1 do
            assert(memory:read_u8(address) == 0, "Observer page was not fully cleared")
        end
    end)
end

local function dashboard_dividers(page, visible)
    -- The static dashboard has two solid horizontal rules at its top.
    framebuffer.with_page(page, function(base)
        for _, row in ipairs({144, 146}) do
            local solid = true
            for byte = 0, framebuffer.stride - 1 do
                solid = solid and memory:read_u8(base + row*framebuffer.stride + byte) == framebuffer.cyan
            end
            assert(solid == visible, "Wrong cockpit divider visibility on row " .. row)
        end
    end)
end

local function observer_view()
    viewport(sym.FB_H)
    local page = r16("back_buf")
    framebuffer.with_page(page, function(base)
        local marker = sym.FB_WINDOW and 0xff or 0xf0
        assert(memory:read_u8(base) & marker == marker, "Observer corner tick is missing")
    end)
    dashboard_dividers(page, false)
end

local function restored_dashboard()
    viewport(sym.VIEW_H)
    local front, back = r16("front_buf"), r16("back_buf")
    dashboard_dividers(front, true)
    dashboard_dividers(back, true)
    -- The front page is freshly decoded. Every static pixel must also
    -- survive the first instrument update on the back page.
    local source = framebuffer.with_page(front, function(base)
        local bytes = {}
        for offset = sym.VIEW_SIZE, sym.FB_SIZE - 1 do
            bytes[offset] = memory:read_u8(base + offset)
        end
        return bytes
    end)
    framebuffer.with_page(back, function(base)
        for offset = sym.VIEW_SIZE, sym.FB_SIZE - 1 do
            local actual = memory:read_u8(base + offset)
            assert(actual & source[offset] == source[offset], string.format(
                "Restored cockpit pixel at offset $%04X: front $%02X, back $%02X", offset, source[offset], actual))
        end
    end)
end

local function overview()
    local basis = camera_basis()
    assert(math.abs(basis[2]) < 0.001 and basis[8] < -0.48 and basis[8] > -0.52,
           "Overview is not level and pitched down 30 degrees")
    assert(math.abs(basis[7]) > 0.85 and math.abs(basis[9]) < 0.001,
           "Overview is not perpendicular to the scenario flight axis")
    for slot = 0, sym.N_OBJECTS-1 do
        if attr(slot, "OBJ_FLAGS") & sym.INACTIVE == 0 then
            local x, y, z = screen_center(slot)
            assert(z > sym.NEAR_Z and x >= 8 and x < 248 and y >= 8 and y < r8("view_h")-8,
                   string.format("Overview did not frame slot %d at %d,%d,%.1f", slot, x, y, z))
        end
    end
end

local function same_bytes(first, second, length, message)
    for i = 0, length - 1 do
        assert(memory:read_u8(first + i) == memory:read_u8(second + i), message)
    end
end

local function key(row, mask, down)
    for _, field in pairs(assert(machine.ioport.ports[":row" .. row]).fields) do
        if field.mask == mask then
            if down then field:set_value(1) else field:clear_value() end
            return
        end
    end
    error("Missing keyboard field")
end

local state = "boot"
local boot, finished, failure, screenshot_frame = false, false, nil, nil
local fired, damaged = {}, {}
local steps, held = 0, 0
local release_position, release_basis
local sfx_writes, sfx_before = 0, 0
local sfx_tap = mode == "qship" and memory:install_write_tap(sym.PIA1_A, sym.PIA1_A, "scenario SFX",
    function() sfx_writes = sfx_writes + 1 end)
local function observer_safe()
    assert(r8("throttle") == 0 and r8("pitch_rate") == 0 and r8("roll_rate") == 0,
           "Observer inherited throttle or cockpit turn rate")
    assert(r8("shield_fwd") == 32 and r8("shield_aft") == 32 and r8("hull_breach") == 0,
           "Observer took damage")
    assert(r16("dock_count") == 0, "Observer docked")
    assert(r8("laser_timer") == 0 and r8("laser_energy") == 32, "Observer fired the player laser")
end

local function boot_check()
    assert(r8("disk_present") == 1 and r8("cmdr_loaded") == 1, "Hybrid boot failed")
    assert(r8("scenario_jiffies") == 0 and r8("scenario_seconds") == 0)
    assert(r8("scenario_events_fired") == (mode == "qship" and 1 or 0) and r8("scenario_result") == 0)
    assert(r8("scenario_v2_loaded") == (mode == "qship" and 1 or 0))
    if mode == "qship" then
        assert(r8("scenario_active") == 1 and r8("pilot_slot") == 2 and r8("god_mode") == 0)
        hull(0, 6)
        hull(2, 0)
        assert(attr(0, "OBJ_SIDE") == 0 and attr(1, "OBJ_FLAGS") == sym.EMPTY)
        assert(memory:read_u8(sym.EVENT_RUNNER_BASE) == 0x16, "Event runner entry is missing")
        state = "possess-sfx"
    elseif mode == "bad-checksum" or mode == "bad-runner" then
        assert(r8("scenario_active") == 0 and r8("god_mode") == 0 and r8("pilot_slot") == 255)
        viewport(sym.VIEW_H)
        dashboard_dividers(sym.FB0, true)
        dashboard_dividers(sym.FB1, true)
        hull(0, sym.KRAIT_ID)
        print("Bad " .. mode .. " rejected. Hybrid arena retained.")
        finished = true
    elseif mode == "possessed" then
        assert(r8("scenario_active") == 1 and r8("god_mode") == 0 and r8("pilot_slot") == 2)
        viewport(sym.VIEW_H)
        dashboard_dividers(sym.FB0, true)
        dashboard_dividers(sym.FB1, true)
        assert(r8("player_side") == 2 and r8("throttle") == 254)
        assert(attr(0, "OBJ_FLAGS") == sym.EMPTY and attr(1, "OBJ_FLAGS") == sym.EMPTY)
        assert(attr(2, "OBJ_FLAGS") & sym.POSSESSED ~= 0 and attr(2, "OBJ_HP") == 5)
        hull(2, 0)
        position(sym.ship_pos, 4, -7, 56)
        same_bytes(sym.camera_matrix, object(2) + sym.OBJ_MATRIX, sym.MAT_SIZE, "Boot possession basis")
        print("Boot possession, reverse throttle, empty slots, and HP override verified.")
        finished = true
    else
        assert(r8("scenario_active") == 1 and r8("god_mode") == 1 and r8("pilot_slot") == 255)
        assert(r8("select_slot") == 255 and r8("player_side") == 1 and r8("throttle") == 0)
        viewport(sym.FB_H)
        page_is_blank(sym.FB0)
        page_is_blank(sym.FB1)
        if mode == "camera" then
            state = "control-start"
            return
        end
        position(object(0) + sym.OBJ_POS, 0, 0, 15)
        position(object(1) + sym.OBJ_POS, 0, 0, 95)
        position(object(2) + sym.OBJ_POS, -47, 14, 98)
        hull(0, 4)
        hull(1, 0)
        hull(2, 8)
        assert(attr(0, "OBJ_SIDE") == 1 and attr(0, "OBJ_HP") == 2)
        assert(attr(1, "OBJ_SIDE") == 2 and attr(1, "OBJ_HP") == 1)
        assert(attr(2, "OBJ_SIDE") == 0 and attr(2, "OBJ_FLAGS") == sym.STATION)
        state = "duel"
    end
end

local function down(mask) return r8("engine_key_latch") & mask ~= 0 end

local controls = {
    {"W", 2, 0x80, "forward", 1}, {"S", 2, 0x08, "forward", -1},
    {"A", 0, 0x02, "strafe", -1}, {"D", 0, 0x10, "strafe", 1},
    {"I", 1, 0x02, "elevate", 1}, {"K", 1, 0x08, "elevate", -1},
    {"Q", 2, 0x02, "zoom", 1}, {"E", 0, 0x20, "zoom", -1},
    {"Z", 3, 0x04, "yaw", -1}, {"X", 3, 0x01, "yaw", 1},
    {"M", 1, 0x20, "tilt", 1}, {"L", 1, 0x10, "tilt", -1},
    {"Up", 3, 0x08, "forward", 1}, {"Down", 3, 0x10, "forward", -1},
    {"Left", 3, 0x20, "strafe", -1}, {"Right", 3, 0x40, "strafe", 1},
    {"+", 5, 0x08, "zoom", 1}, {"-", 5, 0x20, "zoom", -1},
}
local control_index = 1
local start_pos, start_basis
local function control_key(pressed)
    local entry = controls[control_index]
    if entry[1] == "+" then key(6, 0x80, pressed) end
    key(entry[2], entry[3], pressed)
end

local function control_down()
    local entry = controls[control_index]
    local direction = entry[4]
    local extra = direction == "elevate" or direction == "yaw" or direction == "tilt"
    local base = ({
        forward = sym.PITCH_UP, strafe = sym.ROLL_LEFT, zoom = sym.THROTTLE_UP,
        elevate = sym.SLIDE_UP, yaw = sym.YAW_LEFT, tilt = sym.SLIDE_LEFT,
    })[direction]
    local second = direction == "strafe" or direction == "yaw"
    if (entry[5] == 1) == second then base = base << 1 end
    return r8(extra and "keys_extra" or "keys") & base ~= 0
end

local function check_motion()
    local entry = controls[control_index]
    local direction, sign = entry[4], entry[5]
    local p, m = camera_pos(), camera_basis()
    local delta = {p[1]-start_pos[1], p[2]-start_pos[2], p[3]-start_pos[3]}
    local right = {start_basis[1], 0, start_basis[3]}
    local forward = {start_basis[7], start_basis[8], start_basis[9]}
    local flat = {-right[3], 0, right[1]}
    local changed
    if direction == "forward" then
        changed = dot(delta, flat)*sign > 0.9 and delta[2] == 0
    elseif direction == "strafe" then
        changed = dot(delta, right)*sign > 0.9 and delta[2] == 0
    elseif direction == "elevate" then
        changed = delta[1] == 0 and delta[3] == 0 and delta[2]*sign == 1
    elseif direction == "zoom" then
        changed = dot(delta, forward)*sign > 0.9 and math.abs(delta[2]) > 0.4
    elseif direction == "yaw" then
        changed = equal(start_pos, p) and math.abs(m[2]) < 0.001 and
                  math.abs(m[8]-start_basis[8]) < 0.001 and
                  dot({m[7], m[8], m[9]}, right)*sign > 0.01
    else
        changed = equal(start_pos, p) and (m[8]-start_basis[8])*sign > 0.01 and
                  math.abs(m[2]) < 0.001
    end
    assert(changed, string.format("%s did not move the observer in the expected direction (delta %.4f, %.4f, %.4f; keys $%02X, input %02X/%02X/%02X)",
        entry[1], delta[1], delta[2], delta[3], r8("keys"), r8("move_input"),
        memory:read_u8(sym.move_input+1), memory:read_u8(sym.move_input+2)))
    if direction ~= "yaw" and direction ~= "tilt" then
        assert(equal(start_basis, m), entry[1] .. " rotated the observer")
    end
    start_pos, start_basis = p, m
end

-- First depths below the 14, 3 and 2 px radius thresholds, in 1/16-unit steps.
local lod_hulls = {
    {slot = 0, name = "Viper", hull_only = 100.0625, marker = 466.6875, glint = 699.1875},
    {slot = 1, name = "Cobra", hull_only = 171.3125, marker = 800.1875, glint = math.huge},
    {slot = 2, name = "Coriolis", hull_only = 178.4375, marker = 834.4375, glint = math.huge},
}
local depths = {40, 180, 254, 255, 256, 300, 350, 480, 500, 510, 511, 512, 550, 750, 1020}
for _, hull in ipairs(lod_hulls) do
    for _, boundary in ipairs({hull.hull_only, hull.marker, hull.glint}) do
        if boundary <= 1020 then
            depths[#depths+1] = boundary - 1/16
            depths[#depths+1] = boundary
        end
    end
end
table.sort(depths)

local depth_index, mesh_edges, projected = 1, {}, {}
local far_radius_address, far_radius_original
local edge_tap = memory:install_write_tap(sym.visible_end, sym.visible_end, "LOD mesh edges",
    function()
        if state ~= "lod" and state ~= "far-hull" then return end
        local pc = cpu.state.PC.value
        if pc < sym.cache_visible_edge or pc >= sym.mark_next then return end
        local slot = r8("object_index")
        local edge = r8("mesh_edge_step")
        mesh_edges[slot] = (mesh_edges[slot] or 0) | (edge == 3 and 2 or 1)
    end)

local vertex_tap = memory:install_write_tap(sym.screen_vertices, sym.face_flags-1, "LOD projected vertices",
    function(_, status)
        if (state ~= "lod" and state ~= "far-hull") or status ~= 1 then return end
        local pc = cpu.state.PC.value
        if pc < sym.store_vertex_status or pc >= sym.store_vertex_hidden then return end
        local slot = r8("object_index")
        projected[slot] = (projected[slot] or 0) + 1
    end)

local function place_lod_camera(depth)
    local spacing = depth < 120 and 25 or 64
    for slot = 0, 2 do
        local base = object(slot)+sym.OBJ_POS
        memory:write_u16(base, ((slot-1)*spacing*256) & 0xffff)
        memory:write_u16(base+2, 0)
        memory:write_u16(base+4, 0)
    end
    place_camera(0, 0, -depth)
end

local function init_lod()
    local q = 16384
    for _, entry in ipairs({{sym.camera_matrix, {q,0,0,0,q,0,0,0,q}},
        {object(0)+sym.OBJ_MATRIX, {-q,0,0,0,13107,-9830,0,-9830,-13107}},
        {object(1)+sym.OBJ_MATRIX, {-q,0,0,0,13107,-9830,0,-9830,-13107}},
        {object(2)+sym.OBJ_MATRIX, {-q,0,0,0,q,0,0,0,-q}}}) do
        for j, value in ipairs(entry[2]) do
            memory:write_u16(entry[1]+2*(j-1), value & 0xffff)
        end
    end
    memory:write_u8(sym.camera_dirty, 128)
    place_lod_camera(depths[depth_index])
end

local function verify_lod()
    local depth = depths[depth_index]
    for _, hull in ipairs(lod_hulls) do
        local slot = hull.slot
        local x, y, z = screen_center(slot)
        local sample = string.format("%s at z=%.4f", hull.name, depth)
        assert(z == depth, string.format("%s projected at unexpected depth %.4f", sample, z))
        local edges = mesh_edges[slot] or 0
        if depth < hull.hull_only then
            assert(edges == 3, sample .. " is missing hull or detail edges")
        elseif depth < hull.marker then
            assert(edges == 1, sample .. " is missing the hull or still drawing surface details")
            assert((projected[slot] or 0) >= 3, sample .. " did not project a hull polygon into the viewport")
        elseif depth < hull.glint then
            assert(edges == 0 and pixel(x, y-1) and pixel(x, y+1) and
                   pixel(x-1, y) and pixel(x+1, y), sample .. " is missing the compact marker")
            if slot == 0 then assert(pixel(x, y), sample .. " is missing the cross center") end
        else
            assert(edges == 0 and pixel(x, y), sample .. " is missing the centered glint")
            assert(not pixel(x-1, y) and not pixel(x+1, y), sample .. " still drew marker arms")
        end
    end
    depth_index = depth_index + 1
    if depth_index > #depths then
        print(string.format("Viper, Cobra and Coriolis LOD boundaries and projected hulls passed at %d depths through 1020.", #depths))
        -- A radius allowed by the descriptor format keeps this mesh in hull LOD
        -- at the draw limit. Its center x also exceeds the unscaled Q5 range.
        far_radius_address = memory:read_u16(object(2) + sym.OBJ_HULL) + sym.HULL_RADIUS
        far_radius_original = memory:read_u8(far_radius_address)
        memory:write_u8(far_radius_address, 32)
        mesh_edges, projected = {}, {}
        place_camera(-1050, 0, -1020)
        state = "far-hull"
    else
        mesh_edges, projected = {}, {}
        place_lod_camera(depths[depth_index])
    end
end

local function camera_checks()
    observer_safe()
    observer_view()
    if state == "control-start" then
        overview()
        start_pos, start_basis = camera_pos(), camera_basis()
        control_key(true)
        state = "control-press"
    elseif state == "control-press" then
        if not control_down() then return end
        check_motion()
        control_key(false)
        state = "control-stop"
    elseif state == "control-stop" then
        if control_down() then
            start_pos, start_basis = camera_pos(), camera_basis()
            return
        end
        assert(equal(start_pos, camera_pos()) and equal(start_basis, camera_basis()),
               controls[control_index][1] .. " continued moving after release")
        control_index = control_index + 1
        if control_index <= #controls then
            control_key(true)
            state = "control-press"
        else
            place_camera(350, 200, -400)
            key(3, 0x80, true)
            state = "reframe"
        end
    elseif state == "reframe" then
        if r8("keys") & sym.FIRE == 0 then return end
        overview()
        start_pos = camera_pos()
        state = "reframe-held"
    elseif state == "reframe-held" then
        assert(equal(start_pos, camera_pos()), "Held Space moved the overview")
        key(3, 0x80, false)
        print("Observer controls and aliases passed, including instant stop, level yaw and Space reframe.")
        init_lod()
        state = "lod"
    elseif state == "lod" then
        verify_lod()
    elseif state == "far-hull" then
        local x, _, z = screen_center(2)
        assert(x > 230 and x < 250 and z == 1020, "Far hull fixture is at the wrong screen position")
        assert(mesh_edges[2] == 1 and (projected[2] or 0) >= 3,
               "Off-axis hull did not project at the draw limit")
        memory:write_u8(far_radius_address, far_radius_original)
        print("Off-axis hull-only projection passed at z=1020.")
        place_camera(0, 855, -900)
        state = "bottom-markers"
    elseif state == "bottom-markers" then
        for _, hull in ipairs(lod_hulls) do
            local x, y = screen_center(hull.slot)
            local drawn = hull.slot == 0 and pixel(x, y) or
                (hull.slot ~= 0 and pixel(x-1, y) and pixel(x+1, y))
            assert(y == 191 and drawn,
                   string.format("%s did not reach row 191 (projected %d,%d)", hull.name, x, y))
        end
        -- Dirty the other page to check its next normal frame clear.
        framebuffer.with_page(r16("front_buf"), function(base)
            local bottom = base + 191*framebuffer.stride
            for byte = 0, framebuffer.stride - 1 do memory:write_u8(bottom + byte, 255) end
        end)
        place_camera(0, 35, -40)
        state = "bottom-star"
    elseif state == "bottom-star" then
        -- From (0,35,-40), the first star (24,-16,27) projects to (164,172).
        local found = false
        for y = 171, 173 do
            for x = 163, 165 do found = found or pixel(x, y) end
        end
        assert(found, "Star projection did not reach the lower viewport")
        framebuffer.with_page(r16("back_buf"), function(base)
            assert(memory:read_u8(base + 191*framebuffer.stride) ~= 255, "Normal observer frame did not clear the last row")
        end)
        print("Observer drew a glint and hull markers on row 191 and a star below row 143, and cleared the last row on reuse.")
        finished = true
    end
end

local function qship_checks()
    local count = r8("scenario_events_fired")
    if state == "possess-sfx" then
        assert(count == 1 and sfx_writes > 0 and r8("scenario_result") == 0)
        place_camera(127, 0, -105)
        state = "reinforcement"
    elseif state == "reinforcement" then
        assert(attr(0, "OBJ_SIDE") == 0, "Zone accepted coordinates across the signed boundary")
        if r8("scenario_seconds") < 2 then
            assert(count == 1 and attr(1, "OBJ_FLAGS") == sym.EMPTY)
            return
        end
        assert(r8("scenario_seconds") == 2 and ((r16("jiffy_tick") - r16("scenario_jiffies")) & 0xffff) < 60)
        hull(1, 4)
        position(object(1) + sym.OBJ_POS, 22, 4, 72)
        assert(count == 2 and attr(1, "OBJ_SIDE") == 1 and attr(1, "OBJ_AI_ROLE") == 3)
        assert(attr(1, "OBJ_HP") == memory:read_u8(memory:read_u16(object(1) + sym.OBJ_HULL) + sym.HULL_HP))
        sfx_before = sfx_writes
        place_camera(-105, 0, -105)
        state = "ambush"
    elseif state == "ambush" then
        assert(count == 5 and attr(0, "OBJ_SIDE") == 2 and attr(0, "OBJ_AI_ROLE") == 4)
        assert(sfx_writes > sfx_before, "Slot-based zone entry did not play its effect")
        place_camera(4, -7, 0)
        memory:write_u8(object(1) + sym.OBJ_HP, 1)
        state = "low-hp"
    elseif state == "low-hp" then
        assert(count == 6 and attr(1, "OBJ_AI_ROLE") == 0 and attr(1, "OBJ_FLAGS") == sym.STATION)
        sfx_before = sfx_writes
        memory:write_u16(sym.dock_count, 1)
        state = "docked"
    elseif state == "docked" then
        assert(count == 7 and sfx_writes > sfx_before, "Dock action did not play its effect")
        state = "held-dock"
    elseif state == "held-dock" then
        assert(count == 7, "Repeatable rule fired while its trigger stayed true")
        memory:write_u16(sym.dock_count, 0)
        state = "undocked"
    elseif state == "undocked" then
        assert(count == 7)
        memory:write_u16(sym.dock_count, 1)
        state = "redocked"
    elseif state == "redocked" or state == "steering" then
        assert(count == 8 and r8("scenario_result") == 0, "Repeatable rule failed to re-arm")
        state = "steering"
        local pos = object(0) + sym.OBJ_POS
        if signed(memory:read_u16(pos), 16) < 256 or signed(memory:read_u16(pos + 2), 16) <= 0 then return end
        assert(memory:read_u16(pos + 4) > 60*256, "Waypoint has no forward travel")
        sfx_before = sfx_writes
        memory:write_u8(object(0) + sym.OBJ_FLAGS, sym.EXPLODING)
        memory:write_u8(object(0) + sym.OBJ_RESPAWN, 18)
        state = "victory"
    elseif state == "victory" then
        assert(count == 9 and r8("scenario_result") == 1 and sfx_writes > sfx_before)
        assert(pixel(sym.CX - 17, sym.CY - 12), "Completion marker was not drawn")
        state = "completed"
    elseif state == "completed" then
        assert(count == 9 and r8("scenario_result") == 1, "Completion did not persist")
        print("RRSN v2 passed all six triggers and actions, repeat arming, waypoint motion and completion.")
        finished = true
    end
end

local function publish()
    steps = steps + 1
    if mode == "qship" then return qship_checks() end
    assert(steps < 150, "Scenario timed out in " .. state)
    if mode == "camera" then return camera_checks() end
    if state == "duel" then
        observer_safe()
        observer_view()
        for bolt = sym.bolts, sym.bolts_end - 1, sym.BOLT_SIZE do
            if memory:read_u8(bolt + sym.BOLT_TTL) > 0 then
                local side = memory:read_u8(bolt + sym.BOLT_SIDE)
                assert(side == 1 or side == 2, "Invalid AI bolt side")
                if not fired[side] then
                    assert(memory:read_u16(bolt + sym.BOLT_VEL + 4) ~= 0, "Stationary AI bolt")
                    fired[side] = true
                end
            end
        end
        if steps == 1 then
            assert(memory:read_u16(object(0) + sym.OBJ_POS + 4) > 15 * 256 and
                   memory:read_u16(object(1) + sym.OBJ_POS + 4) < 95 * 256, "AI ships did not approach")
            overview()
            key(2, 0x10, true) -- T
        elseif down(sym.SELECT_KEY) and held < 2 then
            assert(r8("select_slot") == 0, "T did not select slot 0 exactly once")
            held = held + 1
            if held == 2 then
                local x, y = screen_center(0)
                for _, dy in ipairs({-9, 9}) do
                    local marked = false
                    for offset = -1, 1 do marked = marked or pixel(x, y+dy+offset) end
                    assert(marked, "Selected fighter is missing a bracket")
                end
                key(2, 0x10, false)
                screenshot_frame = r16("frame_count") + 1
            end
        end
        damaged[1] = damaged[1] or attr(0, "OBJ_HP") < 2
        damaged[2] = damaged[2] or attr(1, "OBJ_FLAGS") & sym.EXPLODING ~= 0
        if damaged[1] and damaged[2] and held == 2 and not down(sym.SELECT_KEY) then
            assert(fired[1] and fired[2] and r16("kills") == 0, "AI duel did not own its shots and kill")
            key(2, 0x10, true)
            state = "second-selection"
        end
    elseif state == "second-selection" then
        if not down(sym.SELECT_KEY) then return end
        assert(r8("select_slot") == 2, "T did not cycle past the unavailable fighter")
        key(2, 0x10, false)
        state = "cycle-wrap"
    elseif state == "cycle-wrap" then
        if down(sym.SELECT_KEY) then return end
        key(2, 0x10, true)
        state = "wrap-selected"
    elseif state == "wrap-selected" then
        if not down(sym.SELECT_KEY) then return end
        assert(r8("select_slot") == 0, "T did not wrap to the friendly fighter")
        key(2, 0x10, false)
        key(0, 0x80, true) -- G
        state = "possess"
    elseif state == "possess" then
        if not down(sym.GOD_KEY) then return end
        assert(r8("god_mode") == 0 and r8("pilot_slot") == 0 and r8("player_side") == 1)
        restored_dashboard()
        assert(attr(0, "OBJ_FLAGS") & sym.POSSESSED ~= 0, "Possessed flag not set")
        same_bytes(sym.ship_pos, object(0) + sym.OBJ_POS, 6, "Possession did not copy position")
        same_bytes(sym.camera_matrix, object(0) + sym.OBJ_MATRIX, sym.MAT_SIZE, "Possession did not copy basis")
        assert(r8("scanner_contacts") == 1, "Possessed ship appears on scanner")
        state = "hold-g"
    elseif state == "hold-g" then
        assert(r8("god_mode") == 0, "Held G toggled twice")
        key(0, 0x80, false)
        state = "release-key"
    elseif state == "release-key" then
        if down(sym.GOD_KEY) then return end
        release_position, release_basis = {}, {}
        for i = 0, 4, 2 do release_position[i] = memory:read_u16(sym.ship_pos+i) end
        for i = 0, 16, 2 do release_basis[i] = memory:read_u16(sym.camera_matrix+i) end
        key(0, 0x80, true)
        state = "release"
    elseif state == "release" then
        if not down(sym.GOD_KEY) then return end
        assert(r8("god_mode") == 1 and r8("pilot_slot") == 255 and r8("select_slot") == 0)
        observer_view()
        page_is_blank(r16("front_buf"))
        assert(attr(0, "OBJ_FLAGS") & sym.POSSESSED == 0, "Released ship is still possessed")
        assert(r8("scanner_contacts") == 2, "Released ship is missing from the scanner")
        assert(r16("ship_pos") ~= release_position[0] or
               memory:read_u16(sym.ship_pos+4) ~= release_position[4], "Camera did not move back")
        for i = 0, 16, 2 do
            assert(memory:read_u16(object(0) + sym.OBJ_MATRIX + i) == release_basis[i],
                   "Released ship did not inherit camera orientation")
        end
        for i = 0, 4, 2 do
            local p = object(0) + sym.OBJ_POS
            local velocity = memory:read_u16(object(0) + sym.OBJ_VEL + i)
            assert((memory:read_u16(p + i) - velocity) & 0xffff == release_position[i],
                   "Released ship did not resume AI movement from the camera position")
        end
        observer_safe()
        overview()
        key(0, 0x80, false)
        local station = object(2) + sym.OBJ_POS
        place_camera(signed(memory:read_u16(station),16)/256,
                     signed(memory:read_u16(station+2),16)/256,
                     signed(memory:read_u16(station+4),16)/256)
        state = "station-overlap"
    elseif state == "station-overlap" then
        observer_safe()
        same_bytes(sym.ship_pos, object(2) + sym.OBJ_POS, 6, "Station obstructed observer")
        if down(sym.GOD_KEY) then return end
        memory:write_u8(sym.select_slot, 255)
        memory:write_u8(sym.target_lock, 0)
        key(0, 0x80, true)
        state = "fallback"
    elseif state == "fallback" then
        if not down(sym.GOD_KEY) then return end
        assert(r8("god_mode") == 0 and r8("pilot_slot") == 0, "G did not choose the nearest active ship")
        key(0, 0x80, false)
        print("Both sides pursued, fired moving bolts and damaged their opponent. AI kill played an explosion.")
        print("Elevated framing, T cycling and brackets, G possession, station overlap, fallback, and AI release verified.")
        print("Both pages switched from full-screen observer to Pilot HUD and back.")
        finished = true
    end
end

local start_tap = memory:install_write_tap(sym.flight_step, sym.flight_step, "scenario startup",
    function(_, value)
        if boot or value ~= 1 then return end
        boot = true
        local ok, message = pcall(boot_check)
        if not ok then failure = message end
    end)
local publish_tap = memory:install_write_tap(sym.swap_req, sym.swap_req, "scenario frame",
    function(_, value)
        if value ~= 1 or not boot or finished or failure then return end
        local ok, message = pcall(publish)
        if not ok then failure = message end
    end)

local captured, callbacks = false, 0
emu.register_frame_done(function()
    callbacks = callbacks + 1
    if screenshot_frame and not captured and r16("frame_count") >= screenshot_frame then
        local problem = screen:snapshot(os.getenv("RIMRUNNER_SCENARIO_SCREENSHOT") or "verify_god_mode.png")
        if problem then failure = tostring(problem) end
        captured = true
    end
    local complete = finished and (mode ~= "observer" or captured)
    if not complete and not failure and callbacks < 1400 then return end
    if failure or not complete then print("SCENARIO FAILURE: " .. (failure or "timeout in " .. state)) end
    print(complete and not failure and "SCENARIO RESULT: PASS" or "SCENARIO RESULT: FAIL")
    start_tap:remove()
    publish_tap:remove()
    edge_tap:remove()
    vertex_tap:remove()
    if sfx_tap then sfx_tap:remove() end
    machine:exit()
end)

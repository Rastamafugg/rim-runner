local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces["program"])
local screen = assert(machine.screens[":screen"])
local target = machine.system.name

local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end
local script_dir = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local framebuffer = dofile(script_dir .. "mame_framebuffer.lua")(memory, sym)
local function r8(name) return memory:read_u8(assert(sym[name], name)) end
local function r16(name) return memory:read_u16(assert(sym[name], name)) end
local function w16(name, value) memory:write_u16(assert(sym[name], name), value) end

local function raw_position(address)
    local v = memory:read_u8(address) * 65536 + memory:read_u16(address+1)
    return v >= 0x800000 and v-0x1000000 or v
end

local function put_position(axis, value)
    local address = sym.system_pos + 3*axis
    memory:write_u8(address, (value >> 16) & 255)
    memory:write_u16(address+1, value & 65535)
    memory:write_u16(sym.ship_pos + 2*axis, value & 65535)
end

local function key(column, down)
    local port = assert(machine.ioport.ports[":row1"])
    for _, field in pairs(port.fields) do
        if field.mask == 1 << column then
            if down then field:set_value(1) else field:clear_value() end
            return
        end
    end
    error("Missing matrix key")
end

local function pixel(x, y)
    return framebuffer.with_page(r16("front_buf"), function(base)
        return framebuffer.read_pixel(base, x, y) ~= 0
    end)
end

local function sun_center()
    local sun = sym.celestial_bodies
    local z = raw_position(sun+6) - raw_position(sym.system_pos+6)
    local cx = math.floor(sym.CX + 100*(raw_position(sun)-raw_position(sym.system_pos))/z + 0.5)
    local cy = math.floor(sym.CY - 100*(raw_position(sun+3)-raw_position(sym.system_pos+3))/z + 0.5)
    return cx, cy
end

local function check_solid_sun()
    local cx, cy = sun_center()
    for dy = -2, 2 do
        for dx = -2, 2 do
            assert(pixel(cx+dx, cy+dy), "Sun's center is not filled")
        end
    end
end

local function solar_rim()
    local cx, cy = sun_center()
    local bits = {}
    for dy = -8, 8 do
        for dx = -9, 9 do
            bits[#bits+1] = pixel(cx+dx, cy+dy) and "1" or "0"
        end
    end
    return table.concat(bits)
end

local flags = {coco3 = 6, coco3h = 7, coco2bh = 1}
local lod = target == "coco2bh" and 1 or 2
local fast_write = false
local clock_tap = memory:install_write_tap(0xFFD9, 0xFFD9, "clock",
    function() fast_write = true end)
local state, callbacks = "boot", 0
local begin_jiffy, begin_frame, action_frame
local sun_before, solar_start, rim_before, shimmer_seen

local function tick()
    local jiffies, frames = r16("jiffy_tick"), r16("frame_count")
    assert(callbacks < 1100, "Timed out in " .. state)
    if state == "boot" then
        if frames < 3 or frames > 20 or r16("front_buf") ~= sym.FB0 and r16("front_buf") ~= sym.FB1 then return end
        assert(r8("hw_flags") == flags[target], "Incorrect hardware capability flags")
        assert(r8("lod_level") == lod, "Incorrect default LOD")
        assert(fast_write == (lod == 2), "Incorrect flight clock programming")
        if cpu.state.MD then assert(cpu.state.MD.value & 1 == (flags[target] & 1), "Incorrect CPU mode") end
        assert(raw_position(sym.celestial_bodies) == 282624, "Unexpected binary sun epoch position")
        if lod == 2 then
            check_solid_sun()
            rim_before = solar_rim()
        end
        assert(screen:snapshot("verify_enhanced_" .. target .. ".png") == nil, "Screenshot failed")
        begin_jiffy, begin_frame = jiffies, frames
        state = "benchmark"
    elseif state == "benchmark" then
        if rim_before and frames > begin_frame and frames <= begin_frame+3 then
            shimmer_seen = shimmer_seen or solar_rim() ~= rim_before
        end
        if jiffies - begin_jiffy < 480 then return end
        local presented, elapsed = frames - begin_frame, jiffies - begin_jiffy
        assert(presented > 0, "No frames presented")
        if lod == 2 then assert(shimmer_seen, "Solar rim stayed fixed across adjacent frames") end
        print(string.format("%s hw_flags=$%02X LOD=%d: %d/%d frames/jiffies, %.3f FPS",
            target, r8("hw_flags"), r8("lod_level"), presented, elapsed, presented*60/elapsed))
        assert(raw_position(sym.celestial_bodies) == 282624, "Orbit changed during ordinary flight")
        key(7, true) -- O
        action_frame = frames
        state = "hold"
    elseif state == "hold" then
        if frames < action_frame+3 then return end
        assert(r8("lod_level") == (lod+1)%sym.LOD_LEVELS, "LOD key repeated while held")
        key(7, false)
        action_frame = frames
        state = "release"
    elseif state == "release" then
        if frames < action_frame+2 then return end
        key(7, true)
        action_frame = frames
        state = "cycle"
    elseif state == "cycle" then
        if frames < action_frame+2 then return end
        assert(r8("lod_level") == (lod+2)%sym.LOD_LEVELS, "LOD did not cycle after release")
        key(7, false)
        for i = 0, sym.N_OBJECTS-1 do
            local object = sym.objects+i*sym.OBJ_SIZE
            memory:write_u8(object+sym.OBJ_FLAGS, sym.RESPAWNING)
            memory:write_u8(object+sym.OBJ_RESPAWN, 200)
        end
        memory:write_u8(sym.throttle, 0)
        for i = 0, 8 do memory:write_u16(sym.camera_matrix+2*i, i%4 == 0 and 16384 or 0) end
        memory:write_u8(sym.camera_dirty, 0x80)
        for i = 0, 2 do put_position(i, 0) end
        w16("game_day", 7)
        w16("game_minute", 1390)
        sun_before = raw_position(sym.celestial_bodies)
        key(2, true) -- J
        action_frame = frames
        state = "impulse"
    elseif state == "impulse" then
        if frames < action_frame+3 then return end
        assert(r8("impulse_status") == 3, "Unobstructed impulse did not complete")
        assert(r16("game_day") == 8 and r16("game_minute") == 40, "Impulse clock did not roll over")
        local distance = raw_position(sym.system_pos+6)
        assert(distance > 62*256 and distance <= 64*256, "Incorrect fixed-point impulse displacement")
        assert(raw_position(sym.celestial_bodies) ~= sun_before, "Impulse left stale orbital positions")
        key(2, false)
        action_frame = frames
        state = "solar_setup"
    elseif state == "solar_setup" then
        if frames < action_frame+2 then return end
        local sun = sym.celestial_bodies
        for i = 0, 1 do put_position(i, raw_position(sun+3*i)) end
        solar_start = raw_position(sun+6) - (memory:read_u16(sun+sym.BODY_RADIUS)+24)*256
        put_position(2, solar_start)
        key(2, true)
        action_frame = frames
        state = "solar"
    elseif state == "solar" then
        if frames < action_frame+3 then return end
        assert(r8("impulse_status") == 2, "Solar hazard did not interrupt the sweep")
        assert(raw_position(sym.system_pos+6) == solar_start, "Solar hazard moved the player")
        assert(r16("game_day") == 8 and r16("game_minute") == 40, "Solar hazard charged time")
        key(2, false)
        action_frame = frames
        state = "mass_setup"
    elseif state == "mass_setup" then
        if frames < action_frame+2 then return end
        for i = 0, 2 do put_position(i, 0) end
        local station = sym.objects+sym.OBJ_SIZE
        memory:write_u8(station+sym.OBJ_FLAGS, sym.STATION)
        memory:write_u16(station+sym.OBJ_POS, 0)
        memory:write_u16(station+sym.OBJ_POS+2, 0)
        memory:write_u16(station+sym.OBJ_POS+4, 72*256)
        key(2, true)
        action_frame = frames
        state = "mass"
    elseif state == "mass" then
        if frames < action_frame+3 then return end
        assert(r8("impulse_status") == 1, "Obstacle did not mass-lock the sweep")
        assert(raw_position(sym.system_pos+6) == 0, "Mass lock moved the player")
        assert(r16("game_day") == 8 and r16("game_minute") == 40, "Mass lock charged time")
        key(2, false)
        print("LOD cycling, impulse rollover, swept solar hazard and mass lock passed.")
        return true
    end
end

local done = false
emu.register_frame_done(function()
    if done then return end
    callbacks = callbacks+1
    local ok, result = pcall(tick)
    if ok and not result then return end
    done = true
    if not ok then print("ENHANCED FAILURE: " .. result) end
    print(ok and "ENHANCED RESULT: PASS" or "ENHANCED RESULT: FAIL")
    clock_tap:remove()
    machine:exit()
end)

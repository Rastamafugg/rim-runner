-- Run with the CoCo 3 GMC cartridge and a disk containing omega-fleet-showcase.
local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces["program"])
local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end

local function r8(name) return memory:read_u8(assert(sym[name], name)) end
local function word(address) return memory:read_u16(address) end
local function r16(name) return word(assert(sym[name], name)) end
local function object(slot) return sym.objects + slot * sym.OBJ_SIZE end
local function vector(address)
    return {memory:read_i16(address), memory:read_i16(address + 2), memory:read_i16(address + 4)}
end
local function place(slot, x, y, z)
    for i, value in ipairs({x, y, z}) do
        memory:write_u16(object(slot) + sym.OBJ_POS + 2 * (i - 1), (value * 256) & 0xffff)
    end
end
local function heading(slot, direction)
    local basis = object(slot) + sym.OBJ_MATRIX
    for i = 0, 8 do
        local value = i % 4 == 0 and (i == 4 and 16384 or direction * 16384) or 0
        memory:write_u16(basis + 2 * i, value & 0xffff)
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

local taps, parts = {}, {}
local function hook_meshes()
    assert(r8("disk_pack_count") == 14, "CoCo 3 did not load the full pack")
    for id = 11, 13 do
        local row = sym.MESH_TABLE + 6 * id
        local base = sym.OVERLAY_BASE + word(row + 2)
        local count = memory:read_u8(row + 1)
        assert(count == (id == 12 and 6 or 5), "Unexpected part count")
        for index = 0, count - 1 do
            local header = base + 6 * index
            local geometry = base + word(header + 4)
            local part = {hits = 0, rotating = memory:read_u8(header + 3) ~= 0}
            parts[#parts + 1] = part
            taps[#taps + 1] = memory:install_read_tap(geometry, geometry, "RRM3 part", function()
                local pc = cpu.state.PC.value
                if pc >= sym.mesh_format_ready and pc < sym.render_face then
                    part.hits = part.hits + 1
                end
            end)
        end
    end
end

local state, last, start, speed = "showcase", 0, 0, nil
local jiffies, phase, clipped, flipped
local function tick(frame)
    if state == "showcase" then
        assert(r8("god_mode") == 1 and r8("scenario_active") == 1, "Showcase did not start in God View")
        clipped = (clipped or 0) + r8("near_clip_count")
        if frame == 2 then
            jiffies = r16("jiffy_tick")
            phase = {r16("OBJ_SPIN"), word(sym.OBJ_SPIN + 2)}
        elseif frame == 32 then
            assert(clipped == 0, "Showcase crossed the near clip plane")
            assert(r16("OBJ_SPIN") ~= phase[1] and word(sym.OBJ_SPIN + 2) ~= phase[2],
                   "Both rotor phases must advance")
            for _, part in ipairs(parts) do
                assert(part.hits >= (part.rotating and 20 or 1), "A sub-part was not drawn")
            end
            assert(word(sym.formation_leader + 4) == object(0), "Starfury did not acquire its ward")
            for offset = 0, sym.MAT_SIZE - 2, 2 do
                assert(word(object(2) + sym.OBJ_MATRIX + offset) == word(object(0) + sym.OBJ_MATRIX + offset),
                       "Escort did not copy the ward's world matrix")
            end
            assert(memory:read_u8(sym.formation_valid) == 1 and memory:read_u8(sym.formation_valid + 2) == 0,
                   "Escort should share the ward's camera-matrix cache entry")
            local path = assert(os.getenv("RIMRUNNER_RRM3_SCREENSHOT"))
            assert(not machine.screens[":screen"]:snapshot(path))
            print(string.format("16 parts, two live rotors, zero near clips and shared formation matrix. %.2f FPS.",
                                30 * 60 / ((r16("jiffy_tick") - jiffies) & 0xffff)))
            for _, tap in ipairs(taps) do tap:remove() end
            start, state = frame, "select"
            key(2, 16, true) -- T
        end
    elseif state == "select" then
        local elapsed = frame - start
        if elapsed < 6 then
            key(2, 16, elapsed % 2 == 0)
        else
            assert(r8("select_slot") == 2, "T did not select the Starfury")
            key(0, 128, true) -- G
            state = "possess"
        end
    elseif state == "possess" then
        key(0, 128, false)
        assert(r8("pilot_slot") == 2 and r8("rcs_mode") == 1, "Possession did not enable RCS")
        place(0, 100, 100, 100)
        place(1, -100, 100, -100)
        key(2, 2, true) -- Q
        start, state = frame, "accelerate"
    elseif state == "accelerate" and frame - start == 14 then
        key(2, 2, false)
        speed = vector(sym.ship_vel_world)
        assert(speed[1] == 0 and speed[2] == 0 and speed[3] > 350 and speed[3] <= 55 * 8,
               "Starfury did not accelerate up to its hull speed limit")
        key(2, 128, true) -- W
        start, state = frame, "flip"
    elseif state == "flip" then
        local current = vector(sym.ship_vel_world)
        for i = 1, 3 do assert(current[i] == speed[i], "Attitude change altered world velocity") end
        assert(frame - start < 88, "Pitch never reversed the nose")
        if memory:read_i16(sym.camera_matrix + 16) < -16000 then
            key(2, 128, false)
            key(3, 128, true) -- Space
            state = "fire"
        end
    elseif state == "fire" then
        key(3, 128, false)
        assert(r8("laser_timer") == 5 and memory:read_i16(sym.ship_vel_world + 4) == speed[3],
               "The reversed Starfury could not fire while coasting")
        key(0, 8, true) -- C
        flipped = frame
        state = "recouple"
    elseif state == "recouple" then
        assert(r8("rcs_mode") == 0, "C did not toggle or retriggered while held")
        if frame - flipped == 1 then
            assert(memory:read_i16(sym.ship_vel_world + 4) > 0 and r8("rcs_blend") > 0,
                   "Recoupling snapped the velocity instead of blending")
        elseif frame - flipped == 12 then
            assert(memory:read_i16(sym.ship_vel_world + 4) < 0, "Velocity did not turn toward the nose")
            key(0, 8, false)
            state = "rearm"
        end
    elseif state == "rearm" then
        key(0, 8, true)
        state = "strafe_key"
    elseif state == "strafe_key" then
        key(0, 8, false)
        assert(r8("rcs_mode") == 1, "C did not toggle after release")
        speed = vector(sym.ship_vel_world)
        key(1, 16, true) -- L
        key(1, 2, true)  -- I
        state = "lateral"
    elseif state == "lateral" then
        key(1, 16, false)
        key(1, 2, false)
        local current = vector(sym.ship_vel_world)
        assert(current[1] > speed[1] and current[2] ~= speed[2], "Lateral or vertical RCS had no effect")
        key(0, 128, true)
        state = "ai_setup"
        print("Starfury possession, capped thrust, aft fire while coasting, C edges and recoupling passed.")
    elseif state == "ai_setup" then
        key(0, 128, false)
        assert(r8("god_mode") == 1)
        place(0, 0, 0, 40)
        place(1, 100, 100, -100)
        place(2, 0, 0, 0)
        heading(2, 1)
        memory:write_u8(object(0) + sym.OBJ_SIDE, 2)
        start, state = frame, "intercept"
    elseif state == "intercept" then
        assert(word(sym.formation_leader + 4) == 0, "Escort held formation inside hostile range")
        assert(memory:read_i16(object(2) + sym.OBJ_VEL + 4) > 0, "Escort did not intercept")
        memory:write_u8(object(2) + sym.OBJ_AI_ROLE, 3)
        start, state = frame, "circle"
    elseif state == "circle" and frame - start == 16 then
        local velocity = vector(object(2) + sym.OBJ_VEL)
        local nose = vector(object(2) + sym.OBJ_MATRIX + 12)
        assert(velocity[1] > 100 and math.abs(velocity[2]) > 20 and nose[1] < -2000 and nose[3] > 14000,
               "Circle-Strafe did not flank while turning its nose inward")
        place(0, 10, 0, 40)
        place(1, 0, 0, -100)
        place(2, 0, 0, 0)
        heading(2, -1)
        memory:write_u8(object(2) + sym.OBJ_AI_ROLE, 4)
        start, state = frame, "trader"
    elseif state == "trader" and frame - start == 16 then
        local velocity = vector(object(2) + sym.OBJ_VEL)
        assert(velocity[3] < 0 and memory:read_i16(object(2) + sym.OBJ_MATRIX + 16) < -14000,
               "Defensive trader did not flee toward the station")
        print("Escort interception, inward-facing Circle-Strafe and trader escape passed.")
        print("RRM3 RESULT: PASS")
        machine:exit()
    end
end

local function verify()
    if r8("disk_present") ~= 1 then return end
    if #parts == 0 and r8("disk_present") == 1 then hook_meshes() end
    if r8("scenario_active") ~= 1 then return end
    local frame = r16("frame_count")
    if frame > 0 and frame ~= last then
        last = frame
        tick(frame)
    end
end

emu.register_frame_done(function()
    local ok, problem = pcall(verify)
    if not ok then
        print("RRM3 RESULT: FAIL " .. problem)
        machine:exit()
    end
end)

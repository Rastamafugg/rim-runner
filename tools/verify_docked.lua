local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces.program)
local screen = assert(machine.screens[":screen"])
local prefix = assert(os.getenv("RIMRUNNER_DOCK_PREFIX"))
local stage = assert(os.getenv("RIMRUNNER_DOCK_STAGE"))
local check_path = assert(os.getenv("RIMRUNNER_DOCK_CHECK"))
local symbols = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then symbols[name] = tonumber(value, 16) end
end

local function r8(name) return memory:read_u8(assert(symbols[name], name)) end
local function r16(name) return memory:read_u16(assert(symbols[name], name)) end
local function w8(name, value) memory:write_u8(assert(symbols[name], name), value) end
local function word(address, value) memory:write_u16(address, value & 0xffff) end
local function bytes(address, length)
    local data = {}
    for i = 0, length - 1 do data[i + 1] = memory:read_u8(address + i) end
    return string.char(table.unpack(data))
end

local keyboard = {
    ["1"] = {4, 0x02}, ["2"] = {4, 0x04}, ["3"] = {4, 0x08},
    ["4"] = {4, 0x10}, ["5"] = {4, 0x20}, ["6"] = {4, 0x40},
    a = {0, 0x02}, b = {0, 0x04}, d = {0, 0x10},
    j = {1, 0x04}, enter = {6, 0x01},
}
local held, release
local tick_count = 0
local function press(name)
    assert(not held, "Overlapping keyboard input")
    local row, mask = table.unpack(assert(keyboard[name]))
    for _, field in pairs(assert(machine.ioport.ports[":row" .. row]).fields) do
        if field.mask == mask then
            held = field
            release = tick_count + 10
            field:set_value(1)
            return
        end
    end
    error("No keyboard binding for " .. name)
end

local function screenshot(name)
    assert(not screen:snapshot(prefix .. "_" .. name .. ".png"))
end

-- Position the player just before the slot's inner plane. The normal flight
-- integrator and station-contact test must perform the final crossing.
local function approach()
    local station = symbols.objects + symbols.OBJ_SIZE
    for i = 0, 8 do
        local axis = i % 4 == 0
        word(station + symbols.OBJ_MATRIX + 2 * i, axis and symbols.Q14_ONE or 0)
        word(symbols.camera_matrix + 2 * i,
            axis and (i == 0 and symbols.Q14_ONE or -symbols.Q14_ONE) or 0)
    end
    for i = 0, 2 do
        local pos = i == 2 and symbols.DOCK_INNER_Z * 256 + 128 or 0
        word(station + symbols.OBJ_POS + 2 * i, 0)
        word(symbols.ship_pos + 2 * i, pos)
        word(symbols.system_pos + 3 * i + 1, pos)
        memory:write_u8(symbols.system_pos + 3 * i, 0)
    end
    for _, object in ipairs({symbols.objects, station + symbols.OBJ_SIZE}) do
        memory:write_u8(object + symbols.OBJ_FLAGS, symbols.RESPAWNING)
        memory:write_u8(object + symbols.OBJ_RESPAWN, 255)
    end
    w8("camera_dirty", 0x80)
    w8("impact_frames", 0)
    w8("roll_rate", 0)
    w8("pitch_rate", 0)
    w8("throttle", 4)
end

local function credits() return memory:read_u32(symbols.cmdr_credits) end
local state, since, frame_at, presented_at = stage == "play" and "boot" or "reload", 0, 0, nil
local function next_state(name)
    state, since, frame_at = name, tick_count, r16("frame_count")
    presented_at = nil
end
local function presented()
    if held or r16("frame_count") == frame_at then return false end
    if r8("docked_mode") ~= 0 then
        local pc = cpu.state.PC.value
        if memory:read_u8(0xc000) ~= 0x7e
            or not ((pc >= symbols.poll_input and pc < symbols.dock_key_map)
                or (pc >= symbols.dock_wait_key and pc < symbols.dock_lobby)) then return false end
    end
    presented_at = presented_at or tick_count
    return tick_count >= presented_at + 4
end

local funds, stock, fuel, day, system, expected, older
local war_pair

-- Prime an actual border just below the declaration threshold. The jump
-- must discover the border and initiate the war without a forced status bit.
local function prime_war()
    local owners, ports, borders = {}, {0, 0, 0, 0}, {}
    for id = 0, 63 do
        local owner = (memory:read_u8(symbols.galaxy_state + id * 4) & 7) + 1
        assert(owner <= 5, "Invalid generated owner")
        owners[id] = owner
        if owner < 5 then ports[owner] = ports[owner] + 1 end
    end
    local function border(a, b)
        local low, high = math.min(owners[a], owners[b]), math.max(owners[a], owners[b])
        if low ~= high and high < 5 then borders[low * 8 + high] = true end
    end
    for id = 0, 63 do
        if id % 8 < 7 then border(id, id + 1) end
        if id < 56 then border(id, id + 8) end
    end
    local index = 0
    for first = 1, 3 do
        for second = first + 1, 4 do
            if ports[first] >= 3 and ports[second] >= 3 and borders[first * 8 + second] then
                war_pair = symbols.war_pairs + index * 3
                memory:write_u8(war_pair + 1, 23)
                return
            end
            index = index + 1
        end
    end
    error("Seeded galaxy has no eligible border")
end

local function commander()
    return bytes(symbols.cmdr_credits, 4) .. bytes(symbols.cmdr_cargo, 16)
        .. string.char(r8("cmdr_modules"), r8("cmdr_system"), r8("cmdr_fuel"), r8("contract_type"))
        .. bytes(symbols.game_day, 2) .. bytes(symbols.galaxy_state, 256)
        .. bytes(symbols.war_pairs, 18) .. bytes(symbols.market_stock, 16)
end

local function tick()
    tick_count = tick_count + 1
    if held and tick_count >= release then
        held:clear_value()
        held = nil
    end
    assert(tick_count - since < 1200,
        string.format("Timed out at %s (PC=%04x, disk=%02x, mode=%d, app=%d, key=%02x, error=%02x)",
            state, cpu.state.PC.value, r8("disk_status"), r8("docked_mode"), r8("active_overlay"),
            r8("dock_key"), r8("dock_error")))
    if state == "boot" and r16("frame_count") >= 2 and r16("frame_count") < 256 then
        assert(r8("docked_available") == 1 and r8("disk_present") == 1,
            string.format("Dock disk missing (dock=%d, disk=%d, status=%02x, PC=%04x)",
                r8("docked_available"), r8("disk_present"), r8("disk_status"), cpu.state.PC.value))
        assert(r8("disk_pack_count") == 14)
        assert(bytes(symbols.OVERLAY_BASE, 4) == "RRM3")
        -- A high-tech capital supports deterministic shipyard checks.
        w8("cmdr_system", 9)
        approach()
        next_state("lobby")
    elseif state == "lobby" and r8("docked_mode") == 1 and presented() then
        assert(r16("dock_count") == 1, "No manual slot crossing")
        screenshot("lobby")
        press("1")
        next_state("market")
    elseif state == "market" and r8("active_overlay") == 1 and presented() then
        assert(bytes(0x4000, 4) == "RRO1")
        funds, stock = credits(), r8("market_stock")
        assert(stock > 0, string.format(
            "Food stock is zero (PC=%04x, market=%d, tech=%d, credits=%d, stock bytes=%s)",
            cpu.state.PC.value, r8("market_system"), r8("dock_tech"), funds,
            (bytes(symbols.market_stock, 16):gsub(".", function(c) return string.format("%02x", c:byte()) end))))
        press("d")
        next_state("bought")
    elseif state == "bought" and presented() then
        assert(credits() < funds and r8("cmdr_cargo") == 1 and r8("market_stock") == stock - 1,
            "Market buy did not change credits, cargo and stock")
        screenshot("market")
        press("a")
        next_state("sold")
    elseif state == "sold" and presented() then
        assert(credits() < funds and r8("cmdr_cargo") == 0 and r8("market_stock") == stock,
            "Market sale did not restore stock and cargo")
        press("d")
        next_state("retained_cargo")
    elseif state == "retained_cargo" and presented() then
        assert(r8("cmdr_cargo") == 1, "No cargo to verify after reload")
        funds = credits()
        press("b")
        next_state("to_ship")
    elseif state == "to_ship" and r8("active_overlay") == 0 and presented() then
        press("2")
        next_state("ship")
    elseif state == "ship" and r8("active_overlay") == 2 and presented() then
        w8("dock_cursor", 7) -- Shield generator, first equipment-module row.
        press("enter")
        next_state("fitted")
    elseif state == "fitted" and presented() then
        assert(r8("cmdr_modules") & 1 == 1 and funds - credits() == 280, "Shield purchase failed")
        screenshot("shipyd")
        press("b")
        next_state("to_chart")
    elseif state == "to_chart" and r8("active_overlay") == 0 and presented() then
        press("3")
        next_state("chart")
    elseif state == "chart" and r8("active_overlay") == 3 and presented() then
        fuel, day, system = r8("cmdr_fuel"), r16("game_day"), r8("cmdr_system")
        press("d")
        next_state("chart_moved")
    elseif state == "chart_moved" and presented() then
        assert(r8("dock_cursor") == system + 1)
        screenshot("galaxy")
        prime_war()
        press("j")
        next_state("jump")
    elseif state == "jump" and r8("docked_mode") == 0 and presented() then
        assert(r8("cmdr_system") == system + 1 and r8("cmdr_fuel") < fuel and r16("game_day") == day + 1)
        assert(bytes(symbols.OVERLAY_BASE, 4) == "RRM3" and r8("disk_pack_count") == 14)
        assert(bytes(0x4000, 4) == "RRM3", "Flight pack was not staged at the overlay address")
        assert(memory:read_u8(war_pair) == 1, "The daily simulation did not declare war")
        -- An owned adjacent front makes an escort available now. War exists
        -- independently of the contract screen and the record persists in RRS1.
        local owner = memory:read_u8(symbols.galaxy_state + (system + 1) * 4) & 7
        local front = symbols.galaxy_state + system * 4
        memory:write_u8(front, (memory:read_u8(front) & 0x78) | owner | 0x80)
        memory:write_u8(front + 2, 0x08 | ((owner + 1) % 4))
        approach()
        next_state("redock")
    elseif state == "redock" and r8("docked_mode") == 1 and presented() then
        assert(r16("dock_count") == 2)
        press("4")
        next_state("war")
    elseif state == "war" and r8("active_overlay") == 4 and presented() then
        press("enter")
        next_state("contract")
    elseif state == "contract" and presented() then
        assert(r8("contract_type") == 2 and r8("contract_target") == system, "Escort acceptance failed")
        screenshot("war")
        press("b")
        next_state("to_save")
    elseif state == "to_save" and r8("active_overlay") == 0 and presented() then
        expected = commander()
        press("5")
        next_state("first_save")
    elseif state == "first_save" and presented() then
        assert(r8("dock_error") == 1, "First save did not verify")
        older = expected
        memory:write_u32(symbols.cmdr_credits, credits() + 31)
        expected = commander()
        press("5")
        next_state("second_save")
    elseif state == "second_save" and presented() then
        assert(r8("dock_error") == 1 and r16("dock_generation") == 1, "Second save did not verify")
        local file = assert(io.open(check_path, "wb"))
        assert(file:write(older .. expected))
        assert(file:close())
        print("DOCKED RESULT: SAVED")
        machine:exit()
    elseif state == "reload" and r8("docked_mode") == 0 and r16("frame_count") >= 2
        and r16("frame_count") < 256 then
        local generation = stage == "fallback" and 1 or 2
        assert(r8("cmdr_loaded") == 1 and r16("dock_generation") == generation, "Wrong save bank loaded")
        local file = assert(io.open(check_path, "rb"))
        local actual = commander()
        assert(file:seek("set", #actual * (generation - 1)))
        assert(actual == file:read(#actual), "Commander and galaxy differ after reloading")
        assert(file:close())
        if stage == "fallback" then
            print("DOCKED RESULT: FALLBACK")
            machine:exit()
            return
        end
        approach()
        next_state("after_reload")
    elseif state == "after_reload" and r8("docked_mode") == 1 and presented() then
        press("6")
        next_state("launch")
    elseif state == "launch" and r8("docked_mode") == 0 and presented() then
        assert(r8("active_overlay") == 0 and bytes(symbols.OVERLAY_BASE, 4) == "RRM3")
        assert(bytes(0x4000, 4) == "RRM3")
        assert(r8("disk_pack_count") == 14 and r8("flight_step") > 0)
        print("DOCKED RESULT: PASS")
        machine:exit()
    end
end

emu.register_frame_done(function()
    local ok, failure = pcall(tick)
    if not ok then
        print("DOCKED RESULT: FAIL: " .. tostring(failure))
        machine:exit()
    end
end)

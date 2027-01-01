local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces["program"])
local screen = assert(machine.screens[":screen"])
local driver = machine.system.name
local hardware = {
    coco2b = { flags = 0, lod = 0, clock = "address-dependent" },
    coco3 = { flags = 6, lod = 2, clock = "full-speed" },
    coco3h = { flags = 7, lod = 2, clock = "full-speed" },
}
local expected = assert(hardware[driver])
local mode = assert(os.getenv("RIMRUNNER_HYBRID_MODE"))

local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end
local script_dir = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local framebuffer = dofile(script_dir .. "mame_framebuffer.lua")(memory, sym)
local function r8(name) return memory:read_u8(assert(sym[name], name)) end
local function r16(name) return memory:read_u16(assert(sym[name], name)) end
local function key(row, mask, down)
    local port = assert(machine.ioport.ports[":row" .. row])
    for _, field in pairs(port.fields) do
        if field.mask == mask then
            if down then field:set_value(1) else field:clear_value() end
            return
        end
    end
    error("Missing key in row " .. row)
end

local original = assert(io.open(assert(os.getenv("RIMRUNNER_VERIFY_DISK")), "rb"))
assert(original:seek("set", 18 * 256))
local directory = assert(original:read(256))
local mesh_bytes = string.unpack(">I2", directory, 10)
local mesh_sectors = directory:byte(7)
local mesh_count = 11
if driver ~= "coco2b" and directory:sub(17, 20) == "RRM3" then
    local track, sector
    track, sector, mesh_sectors, mesh_bytes = string.unpack(">BBBI2", directory, 21)
    assert(original:seek("set", (track * 18 + sector - 1) * 256))
    mesh_count = 14
end
local meshes = assert(original:read(mesh_bytes))
original:close()

local phase, finished = "boot", false
local callbacks, writes = 0, 0
local begin_frame, begin_jiffy, screenshot_frame
local captured = false
local dock_tap, dock_result, dock_error
local krait_read, krait_tap = false, nil
local credits, kills = 0x01020304, 0x1234
local day, minute = 0x0123, 1439
local commander_fields = string.char(3, 0x85, 42) .. string.rep(string.char(7), 16)
    .. string.char(0xE9, 12, 0, 127, 0x80)

local sam, slot = "unknown", nil
local bank, bank_changes, disk_returns = 0, 0, 0
local pending_bank_reset = false
local sam_tap = memory:install_write_tap(0xFFD6, 0xFFD9, "hybrid SAM", function(address)
    if address == 0xFFD8 then
        sam = "rate bit 1 clear"
    elseif address == 0xFFD6 then
        sam = sam == "rate bit 1 clear" and "single" or "unknown"
    elseif address == 0xFFD7 then
        sam = sam == "rate bit 1 clear" and "address-dependent" or "unknown"
    else
        sam = "full-speed"
    end
end)
local mpi_tap = memory:install_write_tap(0xFF7F, 0xFF7F, "hybrid MPI", function(_, value)
    if sym.GMC_BANK and slot == 0x33 and value & 0x33 == 0 then pending_bank_reset = true end
    slot = value & 0x33
    if slot == 0x33 and sam ~= "single" then sam = "invalid disk speed" end
end)
local bank_tap
if sym.GMC_BANK then
    bank_tap = memory:install_write_tap(sym.GMC_BANK, sym.GMC_BANK, "hybrid GMC", function(_, value)
        if slot == 0x33 then return end -- $FF40 is the FDC latch in Slot 4.
        bank = value
        if value == 1 then bank_changes = bank_changes + 1 end
        if pending_bank_reset and value == 0 then
            disk_returns = disk_returns + 1
            pending_bank_reset = false
        end
    end)
end
local bad_disk_clock = false
local fdc_tap = memory:install_write_tap(0xFF48, 0xFF48, "hybrid FDC", function(_, value)
    local pc = cpu.state.PC.value
    if pc >= sym.DISK_RAM and pc < sym.disk_ram_end then
        if sam ~= "single" or slot ~= 0x33 then
            if not bad_disk_clock then
                print(string.format("Unexpected FDC write $%02X at $%04X (SAM=%s, slot=%s)",
                    value, pc, sam, tostring(slot)))
            end
            bad_disk_clock = true
        end
        if value == sym.FDC_WRITE then writes = writes + 1 end
    end
end)

local function check_bytes(address, expected)
    for i = 1, #expected do
        assert(memory:read_u8(address + i - 1) == expected:byte(i),
            string.format("Byte mismatch at $%04X", address + i - 1))
    end
end

local function verify_pack()
    assert(r8("disk_present") == 1, string.format("Hybrid boot status $%02X", r8("disk_status")))
    assert(directory:sub(1, 4) == "RIM1" and meshes:sub(1, 4) == "RRM3")
    assert(meshes:byte(5) == mesh_count)
    check_bytes(sym.DISK_DIRECTORY, directory)
    check_bytes(sym.OVERLAY_BASE, meshes)
    for i = mesh_bytes, mesh_sectors * 256 - 1 do
        assert(memory:read_u8(sym.OVERLAY_BASE + i) == 0, "Bad mesh sector padding")
    end
    local offset = string.unpack(">I2", meshes, 11 + 6 * sym.KRAIT_ID)
    local krait = sym.OVERLAY_BASE + offset
    assert(r16("objects") == krait and r16("disk_hull") == krait, "Arena mesh did not bind to Krait")
    local vertices, faces, edges = meshes:byte(offset + 1, offset + 3)
    local edge_start = krait + 3 + vertices * 3 + faces * 5
    local detail_start = edge_start + edges * 4
    local detail_count = memory:read_u8(detail_start)
    assert(detail_count > 0 and memory:read_u16(sym.objects + sym.OBJ_HULL) == detail_start + 1 + detail_count * 3,
        "Arena descriptor did not bind to disk Krait")
    krait_tap = memory:install_read_tap(detail_start + 1, detail_start + detail_count * 3,
        "render Krait details", function()
            local pc = cpu.state.PC.value
            if pc >= sym.cache_visible_edge and pc < sym.mark_next then krait_read = true end
        end)
    print(string.format("RIM1 and all %d mesh bytes verified at $%04X. Krait at $%04X.",
        mesh_bytes, sym.OVERLAY_BASE, krait))
end

local function verify_bank1()
    assert(bank_changes == 2, "Boot did not switch to Bank 1 for both the RAM image and cockpit")
    assert(disk_returns > 0, "Disk shim did not restore Bank 0")
    local cart = assert(io.open(assert(os.getenv("RIMRUNNER_VERIFY_CART")), "rb"))
    assert(cart:seek("set", 16384 + sym.bank1_image - sym.bank1_start))
    check_bytes(sym.bank1_ram_start, assert(cart:read(sym.bank1_ram_end - sym.bank1_ram_start)))
    cart:close()
    local border = string.rep(string.rep(string.char(framebuffer.cyan), framebuffer.stride)
        .. string.rep("\0", framebuffer.stride), 2)
    for _, page in ipairs({sym.FB0, sym.FB1}) do
        framebuffer.with_page(page, function(base)
            check_bytes(base + sym.VIEW_SIZE, border)
        end)
    end
    print("Bank 1 RAM image and both decoded cockpit borders verified.")
end

local function check_flight_speed()
    assert(r8("hw_flags") == expected.flags and r8("lod_level") == expected.lod,
        string.format("Incorrect hybrid hardware flags or LOD: flags=$%02X LOD=%d PC=$%04X",
            r8("hw_flags"), r8("lod_level"), cpu.state.PC.value))
    if cpu.state.MD then
        assert(cpu.state.MD.value & 1 == (expected.flags & 1), "Incorrect CPU mode")
    end
    assert(sam == expected.clock and slot == 0 and not bad_disk_clock,
        string.format("Wrong disk or flight clock (SAM=%s, slot=%s, bad I/O clock=%s)",
            sam, tostring(slot), tostring(bad_disk_clock)))
    assert(memory:read_u8(0xFF7F) & 0x33 == 0, "MPI did not return to Slot 1")
    assert(bank == 0 and not pending_bank_reset, "Flight did not return to Bank 0")
end

local function check_record(address)
    check_bytes(address, "CMDR" .. string.char(1) .. string.pack(">I4I2", credits, kills)
        .. commander_fields .. string.pack(">I2I2", day, minute))
    local checksum = 0
    for i = 0, 253 do checksum = checksum + memory:read_u8(address + i) end
    assert(checksum & 0xFFFF == memory:read_u16(address + 254), "Invalid Commander checksum")
end

-- The CoCo 2 boots from up to 30 additional sectors before gameplay starts.
local callback_limit = sym.FAR_FRAME and 3500 or 2100
local function tick()
    local frames, jiffies = r16("frame_count"), r16("jiffy_tick")
    assert(callbacks < callback_limit, string.format("Timeout in %s (disk_status=$%02X, writes=%d)",
        phase, r8("disk_status"), writes))
    if phase == "boot" then
        if frames < 2 or frames > 20 or (r16("front_buf") ~= sym.FB0 and r16("front_buf") ~= sym.FB1) then
            return
        end
        check_flight_speed()
        if sym.GMC_BANK then verify_bank1() end
        if mode == "no-media" then
            assert(r8("disk_present") == 0 and r8("cmdr_loaded") == 0)
            assert(r16("objects") == sym.cobra_mesh, "Missing media did not preserve ROM mesh")
            print(string.format("No media: normal ROM flight, disk status $%02X", r8("disk_status")))
            return true
        end
        verify_pack()
        assert(memory:read_u32(sym.cmdr_credits) == 600 and r16("kills") == 0)
        if mode == "bad-save" then
            assert(r8("cmdr_loaded") == 0 and r8("disk_status") == sym.DISK_FORMAT,
                "Corrupt record was accepted")
            print("Bad Commander checksum rejected. Starter state and disk meshes intact.")
            return true
        end
        assert(r8("cmdr_loaded") == 1 and r8("disk_status") == 0, "Starter Commander did not load")
        begin_frame, begin_jiffy = frames, jiffies
        phase = "flight"
    elseif phase == "flight" then
        if krait_read and not screenshot_frame then
            screenshot_frame = frames
        elseif screenshot_frame and not captured and frames >= screenshot_frame + 2 then
            assert(screen:snapshot(os.getenv("RIMRUNNER_HYBRID_SCREENSHOT") or "verify_hybrid_mesh.png") == nil, "Screenshot failed")
            captured = true
            print("ROM renderer drew face-attached Krait edges directly from overlay RAM.")
        end
        if jiffies - begin_jiffy < 480 then return end
        assert(krait_read and captured, "Disk mesh rendering was not captured")
        local elapsed, presented = jiffies - begin_jiffy, frames - begin_frame
        assert(presented > 0, "Flight stopped")
        print(string.format("%s hybrid steady-state flight: %d frames across %d jiffies, %.2f FPS",
            driver, presented, elapsed, presented * 60 / elapsed))
        memory:write_u32(sym.cmdr_credits, credits)
        memory:write_u16(sym.kills, kills)
        memory:write_u16(sym.game_day, day)
        memory:write_u16(sym.game_minute, minute)
        for i = 1, #commander_fields do
            memory:write_u8(sym.cmdr_ship_class + i - 1, commander_fields:byte(i))
        end
        key(2, 0x40, true) -- V
        phase = "save"
    elseif phase == "save" then
        if writes == 0 or slot ~= 0 then return end
        check_flight_speed()
        assert(r8("disk_status") == 0, string.format("Save status $%02X", r8("disk_status")))
        check_record(sym.DISK_READBACK)
        key(2, 0x40, false)
        memory:write_u32(sym.cmdr_credits, 0)
        memory:write_u16(sym.kills, 0)
        memory:write_u16(sym.game_day, 0)
        memory:write_u16(sym.game_minute, 0)
        for i = 0, #commander_fields - 1 do memory:write_u8(sym.cmdr_ship_class + i, 0) end
        key(1, 0x40, true) -- N
        phase = "reload"
    elseif phase == "reload" then
        if memory:read_u32(sym.cmdr_credits) == 0 or r8("cmdr_loaded") == 0 then return end
        key(1, 0x40, false)
        check_flight_speed()
        assert(writes == 1 and r8("disk_status") == 0, "Unexpected I/O during Commander round-trip")
        assert(memory:read_u32(sym.cmdr_credits) == credits and r16("kills") == kills)
        check_bytes(sym.cmdr_ship_class, commander_fields)
        assert(r16("game_day") == day and r16("game_minute") == minute, "Clock did not survive reload")
        check_record(sym.DISK_BUFFER)
        print(string.format("V saved and N reloaded credits $%08X and kills $%04X. All Commander fields matched.",
            credits, kills))
        local verify_docking = assert(loadfile(assert(os.getenv("RIMRUNNER_VERIFY_DOCKING"))))()
        local dock_step = verify_docking(memory, sym, key)
        dock_tap = memory:install_write_tap(sym.swap_req, sym.swap_req, "hybrid docking",
            function(_, value)
                if value ~= 1 or dock_result or dock_error then return end
                local ok, result = pcall(dock_step)
                if ok then dock_result = result else dock_error = result end
            end)
        phase = "docking"
    elseif phase == "docking" then
        assert(not dock_error, dock_error)
        if not dock_result then return end
        check_flight_speed()
        return true
    end
end

emu.register_frame_done(function()
    if finished then return end
    callbacks = callbacks + 1
    local ok, result = pcall(tick)
    if ok and not result then return end
    finished = true
    if not ok then print("HYBRID FAILURE: " .. tostring(result)) end
    print(ok and "HYBRID RESULT: PASS" or "HYBRID RESULT: FAIL")
    if dock_tap then dock_tap:remove() end
    if krait_tap then krait_tap:remove() end
    sam_tap:remove()
    mpi_tap:remove()
    fdc_tap:remove()
    if bank_tap then bank_tap:remove() end
    machine:exit()
end)

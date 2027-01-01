-- Run with coco2b, 32K RAM, the MPI in slot 1 and rimrunner.dsk mounted.
local machine = manager.machine
local cpu = assert(machine.devices[":maincpu"])
local memory = assert(cpu.spaces.program)
local screen = assert(machine.screens[":screen"])
local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end

local function byte(name) return memory:read_u8(assert(sym[name], name)) end
local function word(name) return memory:read_u16(assert(sym[name], name)) end

local last, start = 0, 0
local function timing(name, first, final)
    local times, started = {}, nil
    local begin_tap = memory:install_read_tap(sym[first], sym[first], name .. " start", function()
        started = machine.time:as_double()
    end)
    local end_tap = memory:install_read_tap(sym[final], sym[final], name .. " end", function()
        if started then
            times[#times + 1] = 1000 * (machine.time:as_double() - started)
            started = nil
        end
    end)
    return function()
        begin_tap:remove()
        end_tap:remove()
        assert(#times > 0, "No timing samples for " .. name)
        table.sort(times)
        print(string.format("%s (n=%d), median %.3f ms, maximum %.3f ms.",
                            name, #times, times[(#times + 1) // 2], times[#times]))
    end
end

local center_timing = timing("Camera-space centers", "far_center", "far_center_done")
local perspective_timing = timing("Perspective projections", "far_project", "far_project_done")

local function verify(frame)
    assert(byte("disk_present") == 1 and byte("far_fleet_loaded") == 1, "RRSP did not load")
    assert(byte("far_fleet_drawn") == 5, "Expected five visible silhouettes")
    assert(byte("scanner_contacts") == 8, "Expected eight Pilot scanner contacts")
    assert(byte("far_fleet_small") > 0 and byte("far_fleet_large") > 0, "Expected both sprite sizes")
    if frame == 2 then
        assert(memory:read_u16(sym.objects) == word("disk_hull"), "Expected Krait at startup")
        start = word("jiffy_tick")
    elseif frame == 32 then
        local adder = sym.OVERLAY_BASE + memory:read_u16(sym.MESH_TABLE + 6 + 2)
        assert(word("far_promotions") > 0, "Default approach did not promote")
        assert(memory:read_u16(sym.objects) == adder, "Adder did not occupy the former Krait slot")
        assert(memory:read_u8(sym.far_pool + 3 * sym.FAR_SIZE) == 2, "Krait did not demote")
        assert(byte("undo_overflow") ~= 0, "The page was not marked for a clear")
        local path = assert(os.getenv("RIMRUNNER_FAR_SCREENSHOT"))
        assert(not screen:snapshot(path))
        local ticks = (word("jiffy_tick") - start) & 0xffff
        print(string.format("Five sprites (%d small, %d large), eight scanner contacts, %d promotion(s).",
                            byte("far_fleet_small"), byte("far_fleet_large"), word("far_promotions")))
        print(string.format("30 presented frames / %d jiffies, %.2f FPS.", ticks, 1800 / ticks))
        center_timing()
        perspective_timing()
        print("FAR FLEET RESULT: PASS")
        machine:exit()
    end
end

emu.register_frame_done(function()
    local frame = word("frame_count")
    if frame == 0 or frame == last then return end
    last = frame
    local ok, message = pcall(verify, frame)
    if not ok then
        print("FAR FLEET RESULT: FAIL " .. message)
        machine:exit()
    end
end)

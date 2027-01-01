-- Set RIMRUNNER_MOVIE_FRAMES to the raw output of render_movie.cjs.
-- Use a native MAME build whose banked CoCo cartridge region is at least
-- 512 KiB (the matching Retro Studio patch is in mame-wasm/apply_patch.py).
local machine = manager.machine
local cpu = machine.devices[":maincpu"]
local memory = cpu.spaces["program"]
local screen = machine.screens[":screen"]
local input = assert(io.open(assert(os.getenv("RIMRUNNER_MOVIE_FRAMES")), "rb"))
local expected = input:read("*a")
input:close()
local bytes_per_frame, frames = 6144, 540
assert(#expected == bytes_per_frame * frames)
local callbacks, last, last_tick, late, first_tick = 0, 0, nil, 0, nil
local should_capture = os.getenv("RIMRUNNER_MOVIE_SCREENSHOTS") == "1"

local function read16(address)
    return (memory:read_u8(address) << 8) | memory:read_u8(address + 1)
end

local function check()
    callbacks = callbacks + 1
    if last == 0 then
        assert(callbacks < 400, ("Boot timeout at PC %04X"):format(cpu.state["PC"].value))
        if memory:read_u8(0x010C) ~= 0x7E or read16(0x010D) < 0x0400
            or read16(0x010D) >= 0x0600 then return false end
    end
    local count = read16(0x84)
    if count == last or count == 0 then
        assert(callbacks < 4000, "Movie stalled or failed to boot")
        return false
    end
    assert(count == last + 1, ("Frame counter skipped from %d to %d"):format(last, count))
    local tick = read16(0x8D)
    if last_tick and tick - last_tick ~= 5 then
        late = late + 1
        print(("Frame %d interval %d VSYNCs (decoder misses %d)")
            :format(count, tick - last_tick, read16(0x8F)))
    end
    first_tick = first_tick or tick
    last, last_tick = count, tick

    local address = memory:read_u8(0x83) == 0 and 0x1000 or 0x2800
    local offset = ((count - 1) % frames) * bytes_per_frame
    for i = 0, bytes_per_frame - 1 do
        assert(memory:read_u8(address + i) == expected:byte(offset + i + 1),
            ("Frame %d differs at byte %d; bank %d PC %04X")
                :format(count, i, memory:read_u8(0x80), cpu.state["PC"].value))
    end
    if count % 120 == 0 then print(("Verified frame %d at VSYNC %d"):format(count, tick)) end
    if should_capture then
        local name = count == 210 and "verify_movie_fleet.png" or
            count == 514 and "verify_movie_dock.png"
        if name then assert(not screen:snapshot(name), "Could not save " .. name) end
    end
    return count == frames + 5
end

emu.register_frame_done(function()
    local ok, complete = pcall(check)
    if not ok then
        print("MOVIE RESULT: FAIL " .. tostring(complete))
        machine:exit()
    elseif complete then
        print(("MOVIE RESULT: PASS %d exact frames, %d VSYNCs between first and last, %d late presentations")
            :format(last, last_tick - first_tick, late))
        machine:exit()
    end
end)

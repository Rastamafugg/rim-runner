local machine = manager.machine
local cpu = machine.devices[":maincpu"]
local mem = cpu.spaces.program
local sym = {}
for line in io.lines(assert(os.getenv("RIMRUNNER_VERIFY_SYMBOLS"))) do
    local name, value = line:match("^(%w[%w_]*) EQU %$(%x+)")
    if name then sym[name] = tonumber(value, 16) end
end
local script_dir = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local framebuffer = dofile(script_dir .. "mame_framebuffer.lua")(mem, sym)
local function r8(name) return mem:read_u8(assert(sym[name], name)) end
local function r16(name) return mem:read_u16(assert(sym[name], name)) end
local function w8(name, v) mem:write_u8(assert(sym[name], name), v) end
local function w16(name, v) mem:write_u16(assert(sym[name], name), v) end
local function set_u(down)
    for _, field in pairs(machine.ioport.ports[":row2"].fields) do
        if field.mask == 32 then
            if down then field:set_value(1) else field:clear_value() end
            return
        end
    end
    error("U key not found")
end
local cases = {
    {0,255,0,143}, {24,231,12,131}, {48,207,24,119}, {0,255,0,143},
}
local mode, state, last, firstFrame, firstTick = 1, "boot", 0
local call_pc, check_call, expected = 0x0af0
local function call(name)
    mem:write_u16(call_pc+3, assert(sym[name],name))
    mem:write_u8(call_pc+1,0)
end
local page, page_base, tested_pages
local function start_page(p)
    page=p
    w16("back_buf",page)
    page_base=framebuffer.map(page)
    for offset=0,sym.VIEW_SIZE-1 do mem:write_u8(page_base+offset,0) end
    expected={}
    if r8("ram_32k")~=0 then
        local list=sym.UNDO_BASE+(page==sym.FB1 and 256 or 0)
        w16("undo_ptr",list)
        mem:write_u16(list,0)
        w8("undo_overflow",0)
    end
end
local lines = {
    {0,0,255,0}, {255,143,0,143}, {0,143,255,0}, {255,0,0,143},
    {10,83,143,101}, {66,97,175,80}, {37,139,65,5}, {90,1,66,139},
    {127,72,127,72}, {2,8,2,142}, {250,140,250,1}, {15,30,16,29},
    {4,5,14,6}, {4,6,14,5}, {250,143,255,142},
}
local function expected_line(e, color)
    local x0,y0,x1,y1 = table.unpack(e)
    if x0>x1 then x0,y0,x1,y1=x1,y1,x0,y0 end
    local dx,dy,dir=x1-x0,math.abs(y1-y0),y1<y0 and -1 or 1
    local x,y,major=x0,y0,math.max(dx,dy)
    local err=major//2
    for i=0,major do
        expected[y*256+x]=color
        if dx>=dy then
            x=x+1; err=err-dy
            if err<0 then y=y+dir; err=err+dx end
        else
            y=y+dir; err=err-dx
            if err<0 then x=x+1; err=err+dy end
        end
    end
end
local function check_bitmap()
    for y=0,143 do
        for x=0,255 do
            assert(framebuffer.read_pixel(page_base,x,y) == (expected[y*256+x] or 0),
                string.format("framebuffer mismatch at %d,%d",x,y))
        end
    end
end
local line_index=0
local function run_manual()
    local pc=cpu.state.PC.value
    if pc<call_pc or pc>call_pc+2 or mem:read_u8(call_pc+1)~=0xfe then return end
    if not page then start_page(r16("back_buf")) end
    if check_call then check_call() end
    line_index=line_index+1
    local e=lines[line_index]
    if e then
        local color=sym.draw_color and (line_index%3+1) or 1
        if sym.draw_color then w8("draw_color",0x55*color) end
        expected_line(e,color)
        w16("draw_x1",e[1]*256+e[2])
        w16("draw_x2",e[3]*256+e[4])
        check_call=check_bitmap
        call("draw_line")
    elseif line_index==#lines+1 then
        local color=sym.draw_color and 2 or 1
        if sym.draw_color then w8("draw_color",0x55*color) end
        expected[72*256+35]=color
        cpu.state.A.value=35
        cpu.state.B.value=72
        check_call=check_bitmap
        call("draw_pixel")
    elseif line_index==#lines+2 then
        if r8("ram_32k")~=0 then
            local list=r16("undo_ptr")
            assert(mem:read_u8(list)==#lines and mem:read_u8(list+1)==1,
                "Sparse page did not record line and point endpoints")
        end
        expected={}
        check_call=check_bitmap
        call("clear_viewport")
    elseif line_index==#lines+3 then
        if r8("ram_32k")~=0 then
            assert(r8("undo_overflow")==0,"Replay did not reopen the list")
            if tested_pages==1 then
                tested_pages=2
                start_page(page==sym.FB0 and sym.FB1 or sym.FB0)
                line_index=0
                check_call=nil
                return
            end
            print("Hybrid undo replay erased every tested line and point on both pages.")
        end
        print("Bresenham matched the pixel reference in every octant, including reversed endpoints.")
        w8("god_mode",0)
        w8("view_size_mode",2)
        check_call=nil
        call("sync_view_mode")
    elseif line_index==#lines+4 then
        -- z=512, x=512 projects to x=228, outside compact including the bound.
        local obj=sym.objects
        local center=sym.object_centers
        local combined=sym.combined_matrix
        mem:write_u8(obj+sym.OBJ_FLAGS,0)
        mem:write_u16(center,512*16)
        mem:write_u16(center+2,0)
        mem:write_u16(center+4,512*16)
        mem:write_u16(combined,0xdead)
        cpu.state.A.value=0
        check_call=function()
            assert(mem:read_u16(combined)==0xdead,"Off-screen ship entered matrix composition")
        end
        call("render_object")
    else
        print("Compact frustum rejected the off-screen ship before matrix composition.")
        print("VIEWPORT RESULT: PASS")
        return true
    end
end
local function tick()
    if state=="manual" then return run_manual() end
    local frame, tick=r16("frame_count"),r16("jiffy_tick")
    if frame==last and (state~="bench" or mode==4 or tick-firstTick<480) then return end
    last=frame
    if state=="boot" then
        if frame<4 or mem:read_u8(sym.IRQ_HOOK)~=0x7e or mem:read_u16(sym.IRQ_HOOK+1)~=sym.irq_handler then
            return
        end
        local disk=os.getenv("RIMRUNNER_EXPECT_DISK")
        if disk then assert(r8("disk_present")==tonumber(disk),"Unexpected disk state") end
        local z=12
        while z<=255 do
            assert(mem:read_u16(sym.reciprocal_z+2*z)==(409600+z//2)//z, "Reciprocal mismatch")
            z=z+1
        end
        firstFrame,firstTick,state=frame,tick,"bench"
    end
    if state=="bench" then
        local b=cases[mode]
        assert(r8("view_left")==b[1] and r8("view_right")==b[2] and
            r8("view_top")==b[3] and r8("view_bottom")==b[4],"Viewport bounds are incorrect")
        if mode==2 or mode==3 then
            for _,p in ipairs({sym.FB0,sym.FB1}) do
                framebuffer.with_page(p, function(base)
                    for _,x in ipairs({b[1]-1,b[2]+1}) do
                        for y=b[3]-1,b[4]+1 do
                            assert(framebuffer.read_pixel(base,x,y)==1,"Vertical border is broken")
                        end
                    end
                    for _,y in ipairs({b[3]-1,b[4]+1}) do
                        for x=b[1]-1,b[2]+1 do
                            assert(framebuffer.read_pixel(base,x,y)==1,"Horizontal border is broken")
                        end
                    end
                end)
            end
        end
        if mode==4 then
            state="manual"
            mem:write_u16(call_pc,0x20fe) -- BRA to the command latch
            mem:write_u8(call_pc+2,0xbd) -- JSR to the chosen primitive
            mem:write_u16(call_pc+5,0x86fe) -- LDA #$FE
            mem:write_u8(call_pc+7,0xb7) -- STA the latch operand
            mem:write_u16(call_pc+8,call_pc+1)
            mem:write_u16(call_pc+10,0x20f4) -- BRA back to the latch
            mem:write_u16(call_pc+12,0x1a50) -- ORCC #$50
            mem:write_u8(call_pc+14,0x10) -- LDS #$0200
            mem:write_u16(call_pc+15,0xce02)
            mem:write_u8(call_pc+17,0)
            mem:write_u16(call_pc+18,0x8602) -- LDA #2
            mem:write_u16(call_pc+20,0x1f8b) -- TFR A,DP
            mem:write_u16(call_pc+22,0x20e8) -- BRA to the latch
            tested_pages=1
            mem:write_u16(sym.IRQ_HOOK+1,call_pc+12)
        elseif tick-firstTick>=480 then
            print(string.format("%s %dx%d: %d/%d frames/jiffies, %.6f FPS",
                machine.system.name,b[2]-b[1]+1,b[4]-b[3]+1,
                frame-firstFrame,tick-firstTick,60*(frame-firstFrame)/(tick-firstTick)))
            set_u(true)
            state="press"
        end
    elseif state=="press" and r8("view_size_mode")==mode%3 then
        set_u(false)
        mode,firstFrame,firstTick,state=mode+1,frame,tick,"bench"
    end
end
local done=false
emu.register_frame_done(function()
    if done then return end
    local ok,result=pcall(tick)
    if ok and not result then return end
    done=true
    if not ok then print("VIEWPORT FAILURE: "..result); print("VIEWPORT RESULT: FAIL") end
    machine:exit()
end)

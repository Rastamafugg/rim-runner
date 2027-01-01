-- Read or write framebuffer pages in MAME without disturbing the running
-- game's back-page mapping. CoCo 3 page IDs are GIME offsets, not CPU addresses.
return function(memory, sym)
    local stride = sym.FB_STRIDE
    local window = sym.FB_WINDOW
    local function map(page)
        if not window then return page end
        local block = page >> 10
        memory:write_u8(0xffa4, block)
        memory:write_u8(0xffa5, block + 1)
        return window
    end
    local function with_page(page, callback)
        local mmu = window and memory:read_u16(0xffa4) & 0x3f3f
        local result = callback(map(page))
        if window then memory:write_u16(0xffa4, mmu) end
        return result
    end
    local function read_pixel(base, x, y)
        if window then
            return (memory:read_u8(base + y*stride + x//4) >> (6-2*(x%4))) & 3
        end
        return (memory:read_u8(base + y*stride + x//8) >> (7-x%8)) & 1
    end
    return {
        map = map,
        with_page = with_page,
        read_pixel = read_pixel,
        stride = stride,
        cyan = window and 0x55 or 0xff
    }
end

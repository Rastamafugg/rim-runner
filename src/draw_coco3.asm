; Inclusive Bresenham. X-major lines accumulate a mask of pixel pairs and
; commit only when crossing a byte or scanline, or at the last pixel.
        LDD     <draw_x1
        LBSR    draw_address
        STB     <draw_mask
        LDB     <line_dx
        CMPB    <line_dy
        BLO     color_y_setup
        LSRB
        TFR     B,A
        LDB     <line_dx
        INCB
        STB     <clip_code
        CLRB
color_x_pixel:
        ORB     <draw_mask
        DEC     <clip_code
        LBEQ    color_plot
        LSR     <draw_mask
        LSR     <draw_mask
        BEQ     color_x_next_byte
        SUBA    <line_dy
        BHS     color_x_pixel
        LBSR    color_plot
        CLRB
        BRA     color_x_next_row
color_x_next_byte:
        LBSR    color_plot
        LDB     #$C0
        STB     <draw_mask
        CLRB
        LEAX    1,X
        SUBA    <line_dy
        BHS     color_x_pixel
color_x_next_row:
        ADDA    <line_dx
        LDB     <line_rows
        LEAX    B,X
        CLRB
        BRA     color_x_pixel

color_y_setup:
        LDB     <line_dy
        LSRB
        TFR     B,A
        LDB     <line_dy
        INCB
        STB     <clip_code
color_y_pixel:
        LDB     <draw_mask
        LBSR    color_plot
        DEC     <clip_code
        BEQ     color_line_done
        LDB     <line_rows
        LEAX    B,X
        SUBA    <line_dx
        BHS     color_y_pixel
        ADDA    <line_dy
        LSR     <draw_mask
        LSR     <draw_mask
        BNE     color_y_pixel
        LDB     #$C0
        STB     <draw_mask
        LEAX    1,X
        BRA     color_y_pixel
color_line_done:
        RTS

color_pixel_masks:
        FCB     $C0,$30,$0C,$03
color_left_masks:
        FCB     $FF,$3F,$0F,$03
color_right_masks:
        FCB     $C0,$F0,$FC,$FF

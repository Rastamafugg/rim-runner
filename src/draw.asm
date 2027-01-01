; D = packed x,y. Return X = target byte, B = pixel mask.
; Dashboard line primitives accept already bounded framebuffer coordinates.
draw_address:
        PSHS    A
        LDA     #FB_STRIDE
        MUL
        IF TARGET_COCO3
        ADDD    #FB_WINDOW
        ELSE
        ADDD    <back_buf
        ENDC
        TFR     D,X
        PULS    A
        TFR     A,B
        LSRA
        LSRA
        IFEQ TARGET_COCO3
        LSRA
        ENDC
        LEAX    A,X
        ANDB    #(8/HUD_BYTE_SCALE)-1
        IF TARGET_COCO3
        LDU     #color_pixel_masks
        ELSE
        LDU     #pixel_masks
        ENDC
        LDB     B,U
        RTS

draw_pixel:
        CMPA    <view_left
        BLO     pixel_done
        CMPA    <view_right
        BHI     pixel_done
        CMPB    <view_top
        BLO     pixel_done
        CMPB    <view_bottom
        BHI     pixel_done
        TST     <undo_overflow
        BNE     pixel_set
        PSHS    D
        LDU     undo_ptr
        LEAX    UNDO_POINTS,U
        LDB     1,U
        ASLB
        LEAX    B,X
        PULS    D
        STD     ,X
        INC     1,U
        LDA     1,U
        CMPA    #UNDO_PTS
        BLO     pixel_recorded
        JSR     undo_flag
pixel_recorded:
        LDD     ,X
pixel_set:
        BSR     draw_address
        IF TARGET_COCO3
        BRA     color_plot
raster_pixel:
        BSR     draw_address
; B selects the pixel pairs to replace. Preserve A for the line residual.
color_plot:
        STB     <clip_count
        LDB     ,X
        EORB    <draw_color
        ANDB    <clip_count
        EORB    ,X
        STB     ,X
        RTS
        ELSE
        ORB     ,X
        STB     ,X
        RTS
raster_pixel:
        BSR     draw_address
        COMB
        ANDB    ,X
        STB     ,X
        ENDC
pixel_done:
        RTS

; Midpoint circle. The center is signed, the radius is 0..48. Each
; mirrored pair clips its shared row once and clips both x coordinates.
draw_circle:
        JSR     undo_flag
        ; Translate viewport limits once to signed offsets from the center.
        ; Saturation is safe because the midpoint walk stays within +/-48.
        CLRA
        LDB     <view_left
        SUBD    <circle_center
        BSR     circle_limit
        STB     <clip_p0
        CLRA
        LDB     <view_right
        SUBD    <circle_center
        BSR     circle_limit
        STB     <clip_p0+1
        CLRA
        LDB     <view_top
        SUBD    <circle_center+2
        BSR     circle_limit
        STB     <clip_p0+2
        CLRA
        LDB     <view_bottom
        SUBD    <circle_center+2
        BSR     circle_limit
        STB     <clip_p0+3
        IF TARGET_COCO3
        LDY     #color_pixel_masks
        ELSE
        LDY     #pixel_masks
        ENDC
        CLR     <circle_x
        LDB     <circle_radius
        STB     <circle_y
        NEGB
        INCB
        STB     <circle_error   ; 1 - radius
circle_octant:
        LDA     <circle_x
        LDB     <circle_y
        BSR     circle_pair
        LDA     <circle_x
        BEQ     circle_swapped
        NEGA
        LDB     <circle_y
        BSR     circle_pair
circle_swapped:
        LDA     <circle_y
        CMPA    <circle_x
        LBEQ    circle_pair_done
        LDB     <circle_x
        BSR     circle_pair
        LDA     <circle_y
        NEGA
        LDB     <circle_x
        BSR     circle_pair
        INC     <circle_x
        LDB     <circle_error
        BMI     circle_increase
        DEC     <circle_y
        LDB     <circle_x
        SUBB    <circle_y
        BRA     circle_update_error
circle_increase:
        LDB     <circle_x
circle_update_error:
        ASLB
        INCB
        ADDB    <circle_error
        STB     <circle_error
        LDA     <circle_x
        CMPA    <circle_y
        BLS     circle_octant
        RTS

circle_limit:
        CMPD    #127
        BLE     circle_limit_low
        LDB     #127
        RTS
circle_limit_low:
        CMPD    #-128
        BGE     circle_pair_done
        LDB     #-128
        RTS

circle_pair:
        CMPA    <clip_p0+2
        BLT     circle_pair_done
        CMPA    <clip_p0+3
        BGT     circle_pair_done
        STB     <circle_dx
        ADDA    <circle_center+3
        TFR     A,B
        LDA     #FB_STRIDE
        MUL
        IF TARGET_COCO3
        ADDD    #FB_WINDOW
        ELSE
        ADDD    <back_buf
        ENDC
        TFR     D,U
        LDB     <circle_dx
        CMPB    <clip_p0
        BLT     circle_left
        CMPB    <clip_p0+1
        BGT     circle_left
        ADDB    <circle_center+1
        BSR     circle_plot
circle_left:
        LDB     <circle_dx
        BEQ     circle_pair_done
        NEGB
        CMPB    <clip_p0
        BLT     circle_pair_done
        CMPB    <clip_p0+1
        BGT     circle_pair_done
        ADDB    <circle_center+1
circle_plot:
        TFR     B,A
        LSRA
        LSRA
        IFEQ TARGET_COCO3
        LSRA
        ENDC
        ANDB    #(8/HUD_BYTE_SCALE)-1
        LDB     B,Y
        IF TARGET_COCO3
        LEAX    A,U
        LBRA    color_plot
        ELSE
        ORB     A,U
        STB     A,U
        ENDC
circle_pair_done:
        RTS

draw_hline:
        LDA     <draw_x1
        CMPA    <draw_x2
        BLS     hline_ordered
        LDB     <draw_x2
        STA     <draw_x2
        STB     <draw_x1
hline_ordered:
        IF TARGET_COCO3
        LDA     #FB_STRIDE
        LDB     <draw_y1
        MUL
        ADDD    #FB_WINDOW
        TFR     D,X
        LDA     <draw_x1
        TFR     A,B
        ANDA    #3
        LDU     #color_left_masks
        LDA     A,U
        STA     <draw_mask
        LSRB
        LSRB
        LEAY    B,X
        STB     <line_dx
        LDB     <draw_x2
        TFR     B,A
        ANDA    #3
        LDU     #color_right_masks
        LDA     A,U
        LSRB
        LSRB
        ABX
        SUBB    <line_dx
        BNE     color_hline_multi
        TFR     A,B
        ANDB    <draw_mask
        LBRA    color_plot
color_hline_multi:
        PSHS    B
        TFR     A,B
        LBSR    color_plot
        TFR     Y,X
        LDB     <draw_mask
        LBSR    color_plot
        LEAY    1,Y
        PULS    B
        DECB
        LDA     <draw_color
        LSRB
        BCC     color_hline_even
        STA     ,Y+
color_hline_even:
        ; A word store assembles to two bytes. Jump into the tail of the stores.
        ASLB
        NEGB
        LDX     #hline_done
        LEAX    B,X
        TFR     A,B
        JMP     ,X
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        STD     ,Y++
        ELSE
        LDA     #FB_STRIDE
        LDB     <draw_y1
        MUL
        IF TARGET_COCO3
        ADDD    #FB_WINDOW
        ELSE
        ADDD    <back_buf
        ENDC
        TFR     D,X
        LDA     <draw_x1
        TFR     A,B
        ANDA    #7
        LDU     #left_masks
        LDA     A,U
        STA     <draw_mask
        LSRB
        LSRB
        LSRB
        LEAY    B,X
        STB     <line_dx
        LDB     <draw_x2
        TFR     B,A
        ANDA    #7
        LDU     #right_masks
        LDA     A,U
        LSRB
        LSRB
        LSRB
        ABX
        SUBB    <line_dx
        BNE     hline_multi
        ANDA    <draw_mask
        ORA     ,X
        STA     ,X
        RTS
hline_multi:
        ORA     ,X
        STA     ,X
        LDA     <draw_mask
        ORA     ,Y
        STA     ,Y+
        DECB
        LDA     #$FF
        TSTB
        BEQ     hline_done
hline_fill:
        STA     ,Y+
        DECB
        BNE     hline_fill
        ENDC
hline_done:
        RTS

draw_vline:
        LDA     <draw_y1
        CMPA    <draw_y2
        BLS     vline_ordered
        LDB     <draw_y2
        STA     <draw_y2
        STB     <draw_y1
vline_ordered:
        LDD     <draw_x1
        JSR     draw_address
        STB     <draw_mask
        LDB     <draw_y2
        SUBB    <draw_y1
        INCB
        IF TARGET_COCO3
        STB     <clip_code
vline_pixel:
        LDB     <draw_mask
        LBSR    color_plot
        LEAX    FB_STRIDE,X
        DEC     <clip_code
        BNE     vline_pixel
        RTS
        ELSE
vline_pixel:
        LDA     ,X
        ORA     <draw_mask
        STA     ,X
        LEAX    32,X
        DECB
        BNE     vline_pixel
        RTS

        ENDC

line_horizontal:
        TST     <line_dx
        LBNE    hline_ordered
        LDD     <draw_x1
        JMP     pixel_set

; Inclusive major-axis Bresenham. Order by x so the mask only shifts
; right. Track the residual with unsigned borrow and keep X in the bitmap.
draw_line:
        IF TARGET_COCO3
        JSR     rrm3_capture_line
        ENDC
        TST     <undo_overflow
        BNE     raster_line
        LDU     undo_ptr
        LDB     ,U
        ASLB
        ASLB
        CLRA
        LEAX    2,U
        LEAX    D,X
        LDD     <draw_x1
        STD     ,X
        LDD     <draw_x2
        STD     2,X
        INC     ,U
        LDA     ,U
        CMPA    #UNDO_MAX
        BLO     raster_line
        JSR     undo_flag
raster_line:
        LDD     <draw_x2
        CMPA    <draw_x1
        BHS     line_ordered
        LDX     <draw_x1
        STD     <draw_x1
        STX     <draw_x2
        TFR     X,D
line_ordered:
        SUBA    <draw_x1
        STA     <line_dx
        SUBB    <draw_y1
        LDA     #FB_STRIDE
        BHS     line_rows_set
        NEGB
        LDA     #-FB_STRIDE
line_rows_set:
        STB     <line_dy
        STA     <line_rows
        IFEQ TARGET_COCO3
        TST     <undo_erase
        BNE     line_address
        ENDC
        TSTB
        BEQ     line_horizontal
        TST     <line_dx
        IF TARGET_COCO3
        LBEQ    draw_vline
        ELSE
        BEQ     draw_vline
        ENDC
; Keep the residual in A. Each slope direction has a constant row stride.
line_x_loop MACRO
\1_pixel:
        LDB     <draw_mask
        IF \3
        COMB
        ANDB    ,X
        ELSE
        ORB     ,X
        ENDC
        STB     ,X
        DEC     <clip_code
        BEQ     line_x_done
        LSR     <draw_mask
        BNE     \1_row
        ROR     <draw_mask
        LEAX    1,X
\1_row:
        SUBA    <line_dy
        BHS     \1_pixel
        ADDA    <line_dx
        IF \3
        LDB     <line_rows
        ENDC
        LEAX    \2,X
        BRA     \1_pixel
        ENDM

line_y_loop MACRO
\1_pixel:
        LDB     ,X
        ORB     <draw_mask
        STB     ,X
        DEC     <clip_code
        BEQ     line_done
        LEAX    \2,X
        SUBA    <line_dx
        BHS     \1_pixel
        ADDA    <line_dy
        LSR     <draw_mask
        BNE     \1_pixel
        ROR     <draw_mask
        LEAX    1,X
        BRA     \1_pixel
        ENDM

line_address:
        IF TARGET_COCO3
        INCLUDE "draw_coco3.asm"
        ELSE
        LDD     <draw_x1
        LBSR    draw_address
        STB     <draw_mask
        LDB     <line_dx
        CMPB    <line_dy
        BLO     line_y_setup
        INCB
        STB     <clip_code
        DECB
        LSRB
        TFR     B,A
        TST     <undo_erase
        BNE     line_x_undo_pixel
        TST     <line_rows
        BMI     line_x_up_pixel
        line_x_loop line_x_down,32,0
        line_x_loop line_x_up,-32,0
        line_x_loop line_x_undo,B,1
line_x_done:
        RTS

line_y_setup:
        LDB     <line_dy
        INCB
        STB     <clip_code
        DECB
        LSRB
        TFR     B,A
        TST     <undo_erase
        BNE     line_y_erase
        TST     <line_rows
        BMI     line_y_up_pixel
        line_y_loop line_y_down,32
        line_y_loop line_y_up,-32
line_y_erase:
        LDB     <draw_mask
        COMB
        ANDB    ,X
        STB     ,X
        DEC     <clip_code
        BEQ     line_done
        LDB     <line_rows
        LEAX    B,X
        SUBA    <line_dx
        BHS     line_y_erase
        ADDA    <line_dy
        LSR     <draw_mask
        BNE     line_y_erase
        ROR     <draw_mask
        LEAX    1,X
        BRA     line_y_erase
line_done:
        RTS

        ENDC

; Check packed endpoints for effects defined in full-screen coordinates.
clip_packed_line:
        LDX     #clip_p0
        LDU     #draw_x1
        LDB     #4
packed_coord:
        CLR     ,X+
        LDA     ,U+
        STA     ,X+
        DECB
        BNE     packed_coord

; Cohen-Sutherland on clip_p0/clip_p1, in signed 16-bit screen coordinates.
; Outcode bits: left 1, right 2, top 4, bottom 8.
clip_draw_line:
        LDX     #clip_p0
        BSR     clip_outcode
        STA     <clip_code
        LDX     #clip_p1
        BSR     clip_outcode
clip_classify:
        STA     <draw_y2        ; second endpoint's outcode stays valid
        BITA    <clip_code
        BNE     clip_done
        ORA     <clip_code
        BEQ     clip_accept
        LDA     <clip_code
        BNE     clip_select
        LDD     <clip_p0
        LDX     <clip_p1
        STX     <clip_p0
        STD     <clip_p1
        LDD     <clip_p0+2
        LDX     <clip_p1+2
        STX     <clip_p0+2
        STD     <clip_p1+2
        BRA     clip_draw_line
clip_select:
        LDX     #clip_p0
        LDY     #clip_p0+2
        BITA    #3
        BEQ     clip_y
        LDB     <view_right
        BITA    #2
        BNE     clip_x_bound
        LDB     <view_left
clip_x_bound:
        CLRA
        BRA     clip_intersect
clip_y:
        EXG     X,Y
        LDB     <view_bottom
        BITA    #8
        BNE     clip_y_bound
        LDB     <view_top
clip_y_bound:
        CLRA
clip_intersect:
        BSR     clip_interpolate
        LDX     #clip_p0
        BSR     clip_outcode
        STA     <clip_code
        LDA     <draw_y2
        BRA     clip_classify
clip_accept:
        LDA     <clip_p0+1
        LDB     <clip_p0+3
        STD     <draw_x1
        LDA     <clip_p1+1
        LDB     <clip_p1+3
        STD     <draw_x2
        JMP     draw_line
clip_done:
        RTS

clip_outcode:
        ; Full and God share x=0..255 and start at row zero.
        TST     <view_left
        BNE     clip_outcode_axes
        LDA     ,X
        ORA     2,X
        BNE     clip_outcode_axes
        LDB     3,X
        CMPB    <view_bottom
        BLS     clip_outcode_inside
        LDA     #8
clip_outcode_inside:
        RTS
clip_outcode_axes:
        LDD     ,X
        BSR     view_test_x
        PSHS    A
        LDD     2,X
        BSR     view_test_y
        ASLA
        ASLA
        ORA     ,S+
        RTS

; Return A=1 below, 2 above, or 0 inside this screen axis.
view_test_x:
        TSTA
        BMI     axis_low
        BNE     axis_high
        CMPB    <view_left
        BLO     axis_low
        CMPB    <view_right
        BLS     axis_inside
        BRA     axis_high
view_test_y:
        TSTA
        BMI     axis_low
        BNE     axis_high
        CMPB    <view_top
        BLO     axis_low
        CMPB    <view_bottom
        BHI     axis_high
axis_inside:
        TSTA
        RTS
axis_low:
        LDA     #1
        RTS
axis_high:
        LDA     #2
        RTS

; At X is the clipped axis, at Y the other. Endpoint B is at +4.
; X = bound; Y += (otherB-otherA)*abs(bound-axisA)/abs(axisB-axisA).
; Use an unsigned 32-bit product and 16-bit restoring division only
; for crossing edges. The projected coordinate envelope is +/-4096.
clip_interpolate:
        STD     <clip_bound
        SUBD    ,X
        BPL     clip_dist_abs
        COMA
        COMB
        ADDD    #1
clip_dist_abs:
        STD     <clip_dist
        LDD     4,X
        SUBD    ,X
        BPL     clip_span_abs
        COMA
        COMB
        ADDD    #1
clip_span_abs:
        STD     <clip_span
        LDD     4,Y
        SUBD    ,Y
        BEQ     clip_store_axis
        STA     <clip_neg
        BPL     clip_delta_abs
        COMA
        COMB
        ADDD    #1
clip_delta_abs:
        ; Both magnitudes are positive signed words in the clip envelope.
        STD     <clip_mag
        LDA     <clip_dist
        ORA     <clip_mag
        BNE     clip_multiply_wide
        LDA     <clip_dist+1
        LDB     <clip_mag+1
        MUL
        STD     <wide_product+2
        CLR     <wide_product+1
        CLR     <wide_product
        BRA     clip_multiply_done
clip_multiply_wide:
        LDD     <clip_dist
        STD     <q14_factor
        LDD     <clip_mag
        JSR     multiply_q14
clip_multiply_done:
        IF TARGET_COCO3
        TST     <native_math
        BNE     clip_divide_native
        ENDC
        LDD     <wide_product+2
        STD     <clip_product+2
        TST     <wide_product
        BNE     clip_divide_setup
        LDD     <wide_product+1
        CMPD    <clip_span
        BHS     clip_divide_setup
        ; The upper eight quotient bits are zero. Skip their divide steps.
        LDB     <clip_product+3
        STB     <clip_product+2
        CLR     <clip_product+3
        LDA     #8
        STA     <clip_count
        LDD     <wide_product+1
        BRA     clip_divide
clip_divide_setup:
        LDA     #16
        STA     <clip_count
        LDD     <wide_product
clip_divide:
        ASL     <clip_product+3
        ROL     <clip_product+2
        ROLB
        ROLA
        CMPD    <clip_span
        BLO     clip_divide_next
        SUBD    <clip_span
        INC     <clip_product+3
clip_divide_next:
        DEC     <clip_count
        BNE     clip_divide
        LDD     <clip_product+2
        IF TARGET_COCO3
        BRA     clip_apply_sign
clip_divide_native:
        PRAGMA 6309
        LDQ     <wide_product
        DIVQ    <clip_span
        TFR     W,D
        PRAGMA 6809
clip_apply_sign:
        ENDC
        TST     <clip_neg
        BPL     clip_store
        COMA
        COMB
        ADDD    #1
clip_store:
        ADDD    ,Y
        STD     ,Y
clip_store_axis:
        LDD     <clip_bound
        STD     ,X
        RTS

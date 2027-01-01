; D = packed x,y. Return X = target byte, B = pixel mask.
; Dashboard line primitives accept already bounded framebuffer coordinates.
draw_address:
        PSHS    A
        LDA     #32
        MUL
        ADDD    <back_buf
        TFR     D,X
        PULS    A
        TFR     A,B
        LSRA
        LSRA
        LSRA
        LEAX    A,X
        ANDB    #7
        LDU     #pixel_masks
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
        ORB     ,X
        STB     ,X
        RTS
raster_pixel:
        BSR     draw_address
        COMB
        ANDB    ,X
        STB     ,X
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
        LDY     #pixel_masks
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
        LDA     #32
        MUL
        ADDD    <back_buf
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
        LSRA
        ANDB    #7
        LDB     B,Y
        ORB     A,U
        STB     A,U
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
        LDA     #32
        LDB     <draw_y1
        MUL
        ADDD    <back_buf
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
        IF TARGET_COCO3
        LSRB
        BCC     hline_even
        STA     ,Y+
hline_even:
        ASLB
        NEGB
        LDX     #hline_done
        LEAX    B,X
        LDB     #$FF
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
        ELSE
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
vline_pixel:
        LDA     ,X
        ORA     <draw_mask
        STA     ,X
        LEAX    32,X
        DECB
        BNE     vline_pixel
        RTS

line_horizontal:
        TST     <line_dx
        LBNE    hline_ordered
        LDD     <draw_x1
        JMP     pixel_set

; Inclusive major-axis Bresenham. Order by x so the mask only shifts
; right. Track the residual with unsigned borrow and keep X in the bitmap.
draw_line:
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
        LDA     #32
        BHS     line_rows_set
        NEGB
        LDA     #-32
line_rows_set:
        STB     <line_dy
        STA     <line_rows
        TST     <undo_erase
        BNE     line_address
        TSTB
        BEQ     line_horizontal
        TST     <line_dx
        BEQ     draw_vline
line_address:
        IF TARGET_COCO3
        TST     <undo_erase
        LBEQ    line_fast_setup
        ENDC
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
        IFEQ TARGET_COCO3
        TST     <undo_erase
        BNE     line_x_undo_pixel
        TST     <line_rows
        BMI     line_x_up_pixel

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

        IFEQ TARGET_COCO3
        line_x_loop line_x_down,32,0
        line_x_loop line_x_up,-32,0
        ENDC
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
        IFEQ TARGET_COCO3
        TST     <undo_erase
        BNE     line_y_erase
        TST     <line_rows
        BMI     line_y_up_pixel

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

        line_y_loop line_y_down,32
        line_y_loop line_y_up,-32
        ENDC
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

        IF TARGET_COCO3
; The bit position is encoded in the entry address. Each step advances
; to the next bit's code instead of shifting a mask in direct-page RAM.
line_fast_setup:
        LDD     <draw_x1
        LBSR    draw_address
        LDB     <line_dx
        CMPB    <line_dy
        BLO     line_fast_y
        LDY     #line_fast_x_down
        TST     <line_rows
        BPL     line_fast_count
        LDY     #line_fast_x_up
        BRA     line_fast_count
line_fast_y:
        LDB     <line_dy
        LDY     #line_fast_y_down
        TST     <line_rows
        BPL     line_fast_count
        LDY     #line_fast_y_up
line_fast_count:
        INCB
        STB     <clip_code
        DECB
        LSRB
        TFR     B,A
        LDB     <draw_x1
        ANDB    #7
        ASLB
        LDY     B,Y
        JMP     ,Y

line_fast_bits MACRO
\1:
        FDB     \1_0,\1_1,\1_2,\1_3,\1_4,\1_5,\1_6,\1_7
        ENDM

line_fast_x_bit MACRO
\1:
        LDB     #\2
        ORB     ,X
        STB     ,X
        DEC     <clip_code
        BEQ     line_fast_done\4
        SUBA    <line_dy
        BHS     \1_row
        ADDA    <line_dx
        LEAX    \3,X
\1_row:
        ENDM

line_fast_y_bit MACRO
\1:
        LDB     #\2
        ORB     ,X
        STB     ,X
        DEC     <clip_code
        BEQ     line_fast_done\4
        LEAX    \3,X
        SUBA    <line_dx
        BHS     \1
        ADDA    <line_dy
        ENDM

        line_fast_bits line_fast_x_down
        line_fast_x_bit line_fast_x_down_0,128,32,_xd0
        line_fast_x_bit line_fast_x_down_1,64,32,_xd0
        line_fast_x_bit line_fast_x_down_2,32,32,_xd0
        line_fast_x_bit line_fast_x_down_3,16,32,_xd0
        BRA     line_fast_x_down_4
line_fast_done_xd0:
        RTS
        line_fast_x_bit line_fast_x_down_4,8,32,_xd1
        line_fast_x_bit line_fast_x_down_5,4,32,_xd1
        line_fast_x_bit line_fast_x_down_6,2,32,_xd1
        line_fast_x_bit line_fast_x_down_7,1,32,_xd1
        LEAX    1,X
        LBRA    line_fast_x_down_0
line_fast_done_xd1:
        RTS
        line_fast_bits line_fast_x_up
        line_fast_x_bit line_fast_x_up_0,128,-32,_xu0
        line_fast_x_bit line_fast_x_up_1,64,-32,_xu0
        line_fast_x_bit line_fast_x_up_2,32,-32,_xu0
        line_fast_x_bit line_fast_x_up_3,16,-32,_xu0
        BRA     line_fast_x_up_4
line_fast_done_xu0:
        RTS
        line_fast_x_bit line_fast_x_up_4,8,-32,_xu1
        line_fast_x_bit line_fast_x_up_5,4,-32,_xu1
        line_fast_x_bit line_fast_x_up_6,2,-32,_xu1
        line_fast_x_bit line_fast_x_up_7,1,-32,_xu1
        LEAX    1,X
        LBRA    line_fast_x_up_0
line_fast_done_xu1:
        RTS
        line_fast_bits line_fast_y_down
        line_fast_y_bit line_fast_y_down_0,128,32,_yd0
        line_fast_y_bit line_fast_y_down_1,64,32,_yd0
        line_fast_y_bit line_fast_y_down_2,32,32,_yd0
        line_fast_y_bit line_fast_y_down_3,16,32,_yd0
        BRA     line_fast_y_down_4
line_fast_done_yd0:
        RTS
        line_fast_y_bit line_fast_y_down_4,8,32,_yd1
        line_fast_y_bit line_fast_y_down_5,4,32,_yd1
        line_fast_y_bit line_fast_y_down_6,2,32,_yd1
        line_fast_y_bit line_fast_y_down_7,1,32,_yd1
        LEAX    1,X
        LBRA    line_fast_y_down_0
line_fast_done_yd1:
        RTS
        line_fast_bits line_fast_y_up
        line_fast_y_bit line_fast_y_up_0,128,-32,_yu0
        line_fast_y_bit line_fast_y_up_1,64,-32,_yu0
        line_fast_y_bit line_fast_y_up_2,32,-32,_yu0
        line_fast_y_bit line_fast_y_up_3,16,-32,_yu0
        BRA     line_fast_y_up_4
line_fast_done_yu0:
        RTS
        line_fast_y_bit line_fast_y_up_4,8,-32,_yu1
        line_fast_y_bit line_fast_y_up_5,4,-32,_yu1
        line_fast_y_bit line_fast_y_up_6,2,-32,_yu1
        line_fast_y_bit line_fast_y_up_7,1,-32,_yu1
        LEAX    1,X
        LBRA    line_fast_y_up_0
line_fast_done_yu1:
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

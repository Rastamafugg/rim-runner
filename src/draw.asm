; D = packed x,y. Return X = target byte, B = pixel mask.
; Raster primitives accept already bounded inputs (dashboard or viewport).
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
        JSR     draw_address
        ORB     ,X
        STB     ,X
        RTS

; Midpoint circle. The center is signed, the radius is 0..48. Each
; mirrored pair clips its shared row once and clips both x coordinates.
draw_circle:
        LDA     #1
        STA     <circle_clipped
        CLRA
        LDB     <circle_radius
        CMPD    <circle_center
        BGT     circle_setup
        CMPD    <circle_center+2
        BGT     circle_setup
        ADDD    <circle_center+2
        CMPD    #VIEW_H-1
        BHI     circle_setup
        CLRA
        LDB     <circle_radius
        ADDD    <circle_center
        CMPD    #255
        BHI     circle_setup
        CLR     <circle_clipped
circle_setup:
        LDY     #pixel_masks
        CLR     <circle_x
        CLRA
        LDB     <circle_radius
        STB     <circle_y
        COMA
        COMB
        ADDD    #2
        STD     <circle_error   ; 1 - radius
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
        LDD     <circle_error
        BMI     circle_increase
        PSHS    D
        DEC     <circle_y
        CLRA
        LDB     <circle_y
        ASLB
        STD     <circle_error
        CLRA
        LDB     <circle_x
        ASLB
        ADDD    #1
        SUBD    <circle_error
        ADDD    ,S++
        BRA     circle_save
circle_increase:
        CLRA
        LDB     <circle_x
        ASLB
        INCB
        ADDD    <circle_error
circle_save:
        STD     <circle_error
        LDA     <circle_x
        CMPA    <circle_y
        BLS     circle_octant
        RTS

circle_pair:
        STB     <circle_dx
        TST     <circle_clipped
        BNE     circle_pair_clipped
        ADDA    <circle_center+3
        TFR     A,B
        LDA     #32
        MUL
        ADDD    <back_buf
        TFR     D,U
        LDB     <circle_center+1
        ADDB    <circle_dx
        TST     <circle_dx
        BEQ     circle_plot
        BSR     circle_plot
        LDB     <circle_center+1
        SUBB    <circle_dx
        BRA     circle_plot
circle_pair_clipped:
        TFR     A,B
        SEX
        ADDD    <circle_center+2
        CMPD    #VIEW_H-1
        BHI     circle_pair_done
        LDA     #32
        MUL
        ADDD    <back_buf
        TFR     D,U
        CLRA
        LDB     <circle_dx
        BEQ     circle_center_pixel
        ADDD    <circle_center
        CMPD    #255
        BHI     circle_left
        BSR     circle_plot
circle_left:
        LDD     <circle_center
        SUBB    <circle_dx
        SBCA    #0
        BRA     circle_checked_plot
circle_center_pixel:
        LDD     <circle_center
circle_checked_plot:
        CMPD    #255
        BHI     circle_pair_done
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
        LDD     <draw_x1
        JSR     draw_address
        STX     <span_start
        LDA     <draw_x1
        ANDA    #7
        LDU     #left_masks
        LDB     A,U
        STB     <draw_mask
        LDA     <draw_x2
        LDB     <draw_y1
        JSR     draw_address
        STX     <span_end
        LDA     <draw_x2
        ANDA    #7
        LDU     #right_masks
        LDA     A,U
        LDX     <span_start
        CMPX    <span_end
        BNE     hline_multi
        ANDA    <draw_mask
        ORA     ,X
        STA     ,X
        RTS
hline_multi:
        LDB     <draw_mask
        ORB     ,X
        STB     ,X+
        LDB     #$FF
hline_fill:
        CMPX    <span_end
        BEQ     hline_last
        STB     ,X+
        BRA     hline_fill
hline_last:
        ORA     ,X
        STA     ,X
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

; Inclusive major-axis Bresenham. Order by x so the mask only shifts
; right. Track the residual with unsigned borrow and keep X in the bitmap.
draw_line:
        LDD     <draw_x1
        CMPA    <draw_x2
        BLS     line_ordered
        LDX     <draw_x2
        STX     <draw_x1
        STD     <draw_x2
line_ordered:
        LDA     <draw_x2
        SUBA    <draw_x1
        BEQ     draw_vline
        STA     <line_dx
        LDA     <draw_y2
        SUBA    <draw_y1
        LBEQ    draw_hline
        LDB     #32
        BHS     line_rows_set
        NEGA
        LDB     #-32
line_rows_set:
        STA     <line_dy
        STB     <line_rows
        LDD     <draw_x1
        LBSR    draw_address
        STB     <draw_mask
        LDA     <line_dx
        CMPA    <line_dy
        BLO     line_y_setup
        STA     <line_count
        INC     <line_count
        LSRA
        TST     <line_rows
        BMI     line_x_up_pixel

; Keep the error in A and specialize the stride for each direction.
line_x_loop MACRO
\1_pixel:
        LDB     ,X
        ORB     <draw_mask
        STB     ,X
        DEC     <line_count
        BEQ     line_done
        LSR     <draw_mask
        BNE     \1_row
        ROR     <draw_mask
        LEAX    1,X
\1_row:
        SUBA    <line_dy
        BHS     \1_pixel
        ADDA    <line_dx
        LEAX    \2,X
        BRA     \1_pixel
        ENDM

        line_x_loop line_x_down,32
        line_x_loop line_x_up,-32
line_y_setup:
        LDA     <line_dy
        STA     <line_count
        INC     <line_count
        LSRA
        TST     <line_rows
        BMI     line_y_up_pixel

line_y_loop MACRO
\1_pixel:
        LDB     ,X
        ORB     <draw_mask
        STB     ,X
        DEC     <line_count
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
line_done:
        RTS

; Cohen-Sutherland on clip_p0/clip_p1, in signed 16-bit screen coordinates.
; Outcode bits: left 1, right 2, top 4, bottom 8.
clip_draw_line:
        LDX     #clip_p0
        BSR     clip_outcode
        STA     <clip_code
        LDX     #clip_p1
        BSR     clip_outcode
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
        LDB     #255
        BITA    #2
        BNE     clip_x_bound
        CLRB
clip_x_bound:
        CLRA
        BRA     clip_intersect
clip_y:
        EXG     X,Y
        LDB     #VIEW_H-1
        BITA    #8
        BNE     clip_y_bound
        CLRB
clip_y_bound:
        CLRA
clip_intersect:
        BSR     clip_interpolate
        BRA     clip_draw_line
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
        CLRA
        LDY     ,X
        BMI     clip_out_left
        CMPY    #255
        BLS     clip_out_y
        LDA     #2
        BRA     clip_out_y
clip_out_left:
        LDA     #1
clip_out_y:
        LDY     2,X
        BMI     clip_out_top
        CMPY    #VIEW_H-1
        BLS     clip_out_done
        ORA     #8
        RTS
clip_out_top:
        ORA     #4
clip_out_done:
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
        STA     <clip_neg
        BPL     clip_delta_abs
        COMA
        COMB
        ADDD    #1
clip_delta_abs:
        STD     <clip_mag
        LDD     <clip_dist
        STD     <clip_addend+2
        LDD     #0
        STD     <clip_addend
        STD     <clip_product
        STD     <clip_product+2
clip_multiply:
        LDD     <clip_mag
        BEQ     clip_divide_setup
        LSRA
        RORB
        STD     <clip_mag
        BCC     clip_shift_addend
        LDD     <clip_product+2
        ADDD    <clip_addend+2
        STD     <clip_product+2
        LDD     <clip_product
        ADCB    <clip_addend+1
        ADCA    <clip_addend
        STD     <clip_product
clip_shift_addend:
        ASL     <clip_addend+3
        ROL     <clip_addend+2
        ROL     <clip_addend+1
        ROL     <clip_addend
        BRA     clip_multiply
clip_divide_setup:
        LDA     #16
        STA     <clip_count
        LDD     <clip_product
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
        TST     <clip_neg
        BPL     clip_store
        COMA
        COMB
        ADDD    #1
clip_store:
        ADDD    ,Y
        STD     ,Y
        LDD     <clip_bound
        STD     ,X
        RTS

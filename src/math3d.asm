; Signed D times unsigned mul_hi. Return the upper word in D, low byte
; in mul_lo. The low-byte partial is unsigned; the high partial is signed.
mul_word_u8:
        STA     <mul_scratch
        LDA     <mul_hi
        MUL
        STB     <mul_lo
        STA     <mul_scratch+1
        LDA     <mul_scratch
        LDB     <mul_hi
        MUL
        TST     <mul_scratch
        BPL     mul_word_merge
        SUBA    <mul_hi
mul_word_merge:
        ADDB    <mul_scratch+1
        ADCA    #0
        RTS

; Correct the high byte of the unsigned product for signed operands.
; Read the two original operands in place instead of saving them on S.
dot_byte MACRO
        LDA     \1,X
        BEQ     \3
        LDB     \1,Y
        MUL
        TST     \1,X
        BPL     \2_y
        SUBA    \1,Y
\2_y:
        TST     \1,Y
        BPL     \2_done
        SUBA    \1,X
\2_done:
        ENDM

; Dot of three signed bytes at X,Y. A unit Q1.7 row gives |dot| < 28400
; for a signed-byte vector. X and Y are preserved.
dot3:
        dot_byte 0,dot_x,dot_x_zero
        BRA     dot_x_store
dot_x_zero:
        CLRB
dot_x_store:
        STD     <dot_sum
        dot_byte 1,dot_y,dot_z_term
        ADDD    <dot_sum
        STD     <dot_sum
dot_z_term:
        dot_byte 2,dot_z,dot_z_zero
        ADDD    <dot_sum
        RTS
dot_z_zero:
        LDD     <dot_sum
        RTS

; Round a Q7 numerator and return a signed word.
round_q7:
        ADDD    #64
        ASLB
        TFR     A,B
        SEX
        ROLB
        ROLA
        RTS

; Transpose row-major X[9] into Y[9]. Preserve base pointers.
transpose3:
        LDA     ,X
        LDB     3,X
        STD     ,Y
        LDA     6,X
        LDB     1,X
        STD     2,Y
        LDA     4,X
        LDB     7,X
        STD     4,Y
        LDA     2,X
        LDB     5,X
        STD     6,Y
        LDA     8,X
        STA     8,Y
        RTS

clamp_word:
        CMPD    #127
        BLE     clamp_word_low
        LDB     #127
        RTS
clamp_word_low:
        CMPD    #-127
        BGE     clamp_word_done
        LDB     #-127
clamp_word_done:
        RTS

; Round nine Q1.14 words at X to symmetric Q1.7 bytes at Y.
matrix_to_q7:
        LDA     #9
        STA     <math_iter
matrix_to_q7_element:
        LDD     ,X++
        BSR     round_q7
        BSR     clamp_word
        STB     ,Y+
        DEC     <math_iter
        BNE     matrix_to_q7_element
        RTS

; Signed D times signed q14_factor, with the full result in wide_product.
; Merge the four unsigned byte products. Each negative operand requires
; subtracting the other operand from the high word.
multiply_q14:
        IF TARGET_COCO3
        TST     <native_math
        BNE     multiply_q14_native
        ENDC
        STD     <word_input
        LDA     <q14_factor+1
        BEQ     multiply_q14_aligned
        MUL
        STD     <wide_product+2
        LDA     <word_input
        LDB     <q14_factor+1
        MUL
        ADDB    <wide_product+2
        ADCA    #0
        STD     <wide_product+1
multiply_q14_cross:
        LDA     <q14_factor
        LDB     <word_input+1
        MUL
        ADDD    <wide_product+1
        STD     <wide_product+1
        LDA     #0              ; keep carry out of the middle bytes
        ROLA
        STA     <wide_product
        LDA     <word_input
        LDB     <q14_factor
        MUL
        ADDD    <wide_product
        TST     <word_input
        BPL     multiply_q14_factor_sign
        SUBD    <q14_factor
multiply_q14_factor_sign:
        TST     <q14_factor
        BPL     multiply_q14_store
        SUBD    <word_input
multiply_q14_store:
        STD     <wide_product
        RTS
multiply_q14_aligned:
        CLRB
        STD     <wide_product+2
        STD     <wide_product+1
        BRA     multiply_q14_cross
        IF TARGET_COCO3
multiply_q14_native:
        PRAGMA 6309
        MULD    <q14_factor
        STQ     <wide_product
        RTS
        PRAGMA 6809
        ENDC

wide_seed MACRO
        LDD     <wide_product
        STD     <wide_sum
        LDD     <wide_product+2
        STD     <wide_sum+2
        ENDM

wide_accumulate MACRO
        LDD     <wide_product+2
        ADDD    <wide_sum+2
        STD     <wide_sum+2
        LDD     <wide_product
        ADCB    <wide_sum+1
        ADCA    <wide_sum
        STD     <wide_sum
        ENDM

wide_start:
        wide_seed
        RTS

wide_add:
        wide_accumulate
        RTS

wide_subtract:
        LDD     <wide_sum+2
        SUBD    <wide_product+2
        STD     <wide_sum+2
        LDD     <wide_sum
        SBCB    <wide_product+1
        SBCA    <wide_product
        STD     <wide_sum
        RTS

; Return (wide_sum + 8192) >> 14 as a signed word.
round_q14_sum:
        LDD     <wide_sum+2
        ADDD    #8192
        STA     <wide_sum+2
        LDD     <wide_sum
        ADCB    #0
        ADCA    #0
        ASL     <wide_sum+2
        ROLB
        ROLA
        ASL     <wide_sum+2
        ROLB
        ROLA
        RTS

q14_scale MACRO
        LDD     \2
        STD     <q14_factor
        LDD     ,\1
        LBSR    multiply_q14
        ENDM

q14_pair MACRO
        LDD     \2,\3
        STD     <q14_factor
        LDD     \1,X
        LBSR    multiply_q14
        ENDM

; Rotate rows X and Y with the saved Q1.14 sine and cosine. Accumulate
; both products before rounding and keep the old pair until both are used.
rotate_rows:
        LDA     #3
        STA     <math_iter
rotate_component:
        q14_scale X,<rot_cos
        BSR     wide_start
        q14_scale Y,<rot_sin
        BSR     wide_subtract
        BSR     round_q14_sum
        STD     <rot_x

        q14_scale Y,<rot_cos
        BSR     wide_start
        q14_scale X,<rot_sin
        BSR     wide_add
        BSR     round_q14_sum
        STD     ,Y++
        LDD     <rot_x
        STD     ,X++
        DEC     <math_iter
        BNE     rotate_component
        RTS

; Dot two Q1.14 rows at X and Y, preserving both base pointers.
dot_q14:
        IF TARGET_COCO3
        TST     <native_math
        LBNE    dot_q14_native
        ENDC
        LDD     #0
        STD     <wide_sum
        STD     <wide_sum+2
        LDD     ,Y
        BEQ     dot_q14_second
        STD     <q14_factor
        LDD     ,X
        BSR     dot_q14_product
dot_q14_second:
        LDD     2,Y
        BEQ     dot_q14_third
        STD     <q14_factor
        LDD     2,X
        BSR     dot_q14_product
dot_q14_third:
        LDD     4,Y
        BEQ     dot_q14_rounded
        STD     <q14_factor
        LDD     4,X
        BSR     dot_q14_product
dot_q14_rounded:
        JMP     round_q14_sum
dot_q14_product:
        BEQ     dot_q14_skip
        LBSR    multiply_q14
        LBRA    wide_add
dot_q14_skip:
        RTS

; Transpose the nine words at X into Y, preserving both pointers.
transpose_words:
        LDD     ,X
        STD     ,Y
        LDD     6,X
        STD     2,Y
        LDD     12,X
        STD     4,Y
        LDD     2,X
        STD     6,Y
        LDD     8,X
        STD     8,Y
        LDD     14,X
        STD     10,Y
        LDD     4,X
        STD     12,Y
        LDD     10,X
        STD     14,Y
        LDD     16,X
        STD     16,Y
        RTS

; Transform the Q4 words at Y through the Q1.14 matrix at X into Q4 at U.
; The same 14-bit rescale used for Q1.14 dots preserves the input scale.
transform_q4_words:
        BSR     dot_q14
        STD     ,U
        LEAX    6,X
        BSR     dot_q14
        STD     2,U
        LEAX    6,X
        BSR     dot_q14
        STD     4,U
        RTS

; Transform the signed mesh bytes at Y through the Q1.14 matrix at X.
; Keep one fractional bit beyond Q4 until projection.
transform_mesh_q5:
        BSR     mesh_dot_q5
        STD     ,U
        LEAX    6,X
        BSR     mesh_dot_q5
        STD     2,U
        LEAX    6,X
        BSR     mesh_dot_q5
        STD     4,U
        RTS

; Multiply the low bytes unsigned and correct both signs in the upper word.
mesh_term MACRO
        LDA     \1,Y
        BEQ     \3
        LDB     \2+1,X
        MUL
        ADDB    <vertex_sum+2
        STB     <vertex_sum+2
        ADCA    #0
        STA     <mul_lo
        LDA     \2,X
        LDB     \1,Y
        MUL
        TST     \2,X
        BPL     \3_row_signed
        SUBA    \1,Y
\3_row_signed:
        TST     \1,Y
        BPL     \3_point_signed
        SUBD    \2,X
\3_point_signed:
        ADDB    <mul_lo
        ADCA    #0
        ADDD    <vertex_sum
        STD     <vertex_sum
\3:
        ENDM

; Seed the 24-bit sum with 256 so discarding nine bits rounds to Q5.
mesh_dot_q5:
        IF TARGET_COCO3
        TST     <native_math
        LBNE    mesh_dot_native
        ENDC
        LDD     #1
        STD     <vertex_sum
        CLR     <vertex_sum+2
        mesh_term 0,0,mesh_dot_y
        mesh_term 1,2,mesh_dot_z
        mesh_term 2,4,mesh_dot_round
        LDD     <vertex_sum
        ASRA
        RORB
        RTS

        IF TARGET_COCO3
        PRAGMA 6309
mesh_term_native MACRO
        LDB     \1,Y
        SEX
        MULD    \2,X
        ADDW    <vertex_sum+1
        ADCB    <vertex_sum
        STW     <vertex_sum+1
        STB     <vertex_sum
        ENDM

mesh_dot_native:
        LDB     ,Y
        SEX
        MULD    ,X
        ADDW    #256
        ADCB    #0
        STW     <vertex_sum+1
        STB     <vertex_sum
        mesh_term_native 1,2
        LDB     2,Y
        SEX
        MULD    4,X
        ADDW    <vertex_sum+1
        ADCB    <vertex_sum
        TFR     B,A
        TFR     E,B
        ASRA
        RORB
        RTS
        PRAGMA 6809
        ENDC

        IF TARGET_COCO3
        PRAGMA 6309
dot_q14_native:
        LDD     ,X
        MULD    ,Y
        STQ     <wide_sum
        LDD     2,X
        MULD    2,Y
        ADDW    <wide_sum+2
        ADCD    <wide_sum
        STQ     <wide_sum
        LDD     4,X
        MULD    4,Y
        ADDW    <wide_sum+2
        ADCD    <wide_sum
        STQ     <wide_sum
        JMP     round_q14_sum
        PRAGMA 6809
        ENDC

; Apply one Newton correction for 1/sqrt(dot(row,row)) to a near-unit row.
; X advances past the row.
normalize_row:
        TFR     X,Y
        LBSR    dot_q14
        STD     <norm_factor
        LDD     #Q14_ONE
        SUBD    <norm_factor
        ASRA
        RORB
        STD     <norm_factor
        LDA     #3
        STA     <math_iter
normalize_component:
        q14_scale X,<norm_factor
        LBSR    wide_start
        LBSR    round_q14_sum
        ADDD    ,X
        STD     ,X++
        DEC     <math_iter
        BNE     normalize_component
        RTS

cross_q14 MACRO
        q14_pair \1,\2,X
        LBSR    wide_start
        q14_pair \3,\4,X
        LBSR    wide_subtract
        LBSR    round_q14_sum
        STD     \5,X
        ENDM

; Normalize row 0, orthogonalize and normalize row 1, then rebuild row 2
; with the right-handed cross product of the repaired rows.
repair_basis:
        STX     <norm_row
        BSR     normalize_row
        TFR     X,Y
        LDX     <norm_row
        LBSR    orthogonalize_row
        LDX     <norm_row
        LEAX    6,X
        BSR     normalize_row
        LDX     <norm_row
        cross_q14 2,10,4,8,12
        cross_q14 4,6,0,10,14
        cross_q14 0,8,2,6,16
        RTS

; Retain the station's forward row exactly. Repair right against forward
; and rebuild up as forward cross right.
repair_roll_basis:
        PSHS    X
        TFR     X,Y
        LEAX    12,X
        BSR     orthogonalize_row
        LDX     ,S
        LBSR    normalize_row
        PULS    X
        cross_q14 14,4,16,2,6
        cross_q14 16,0,12,4,8
        cross_q14 12,2,14,0,10
        RTS

; Remove the projection onto row X from row Y.
orthogonalize_row:
        LBSR    dot_q14
        STD     <norm_factor
        LDA     #3
        STA     <math_iter
repair_component:
        q14_scale X++,<norm_factor
        LBSR    wide_start
        LBSR    round_q14_sum
        STD     <rot_x
        LDD     ,Y
        SUBD    <rot_x
        STD     ,Y++
        DEC     <math_iter
        BNE     repair_component
        RTS

; Project a camera-space point. Carry set on near-plane rejection. Distant vectors are scaled in place.
; Camera points are signed Q5, reciprocal entries unsigned Q12.
        IF COLD_PASS
        INCLUDE "reciprocal_init.asm"
        ENDC

project_point:
        LDD     <project_vec+4
        BMI     project_rejected
project_front:
        CMPD    #255*32
        BLO     project_depth
        BSR     project_scale_vector
project_depth:
        CMPD    #NEAR_Z*32-16
        BLO     project_rejected
        BSR     project_inverse_depth
        STD     <project_recip
project_xy_with_reciprocal:
        LDD     <project_vec
        LBSR    project_component
        ADDD    #CX
        STD     <project_xy
        LDD     <project_vec+2
        LBSR    project_component
        JSR     project_view_y
        STD     <project_xy+2
        ANDCC   #$FE
        RTS
project_rejected:
        ORCC    #1
        RTS

; The caller has already computed project_recip at the scaled depth.
project_scaled_xy:
        CMPD    #255*32
        BLO     project_xy_with_reciprocal
        BSR     project_scale_vector
        BRA     project_xy_with_reciprocal

project_scale_vector:
        LDX     #project_vec
project_scale:
        ASR     ,X
        ROR     1,X
        ASR     2,X
        ROR     3,X
        ASRA
        RORB
        ADCB    #0              ; round scaled depth to the nearest Q5 tick
        ADCA    #0
        CMPD    #255*32
        BHS     project_scale
        STD     4,X
        RTS

; Return Q12 focal length / depth for a Q5 depth in the reciprocal table range.
project_inverse_depth:
        STB     <project_recip+1
        ADDD    #16
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        TFR     A,B             ; valid rounded depth fits in eight bits
        LDX     #reciprocal_z
        ABX
        ABX
        ; Use the Q5 fraction to avoid a reciprocal step at each rounded
        ; depth boundary. At the two table ends, clamp to the last valid word.
        LDA     <project_recip+1
        ANDA    #$1F
        BEQ     project_reciprocal
        CMPA    #16
        BLO     project_deeper
        CMPB    #NEAR_Z
        BEQ     project_reciprocal
        NEGA
        ADDA    #32
        STA     <mul_hi
        LDD     -2,X
        BRA     project_interpolate
project_deeper:
        CMPB    #255
        BEQ     project_reciprocal
        STA     <mul_hi
        LDD     2,X
project_interpolate:
        SUBD    ,X
        TSTA
        BEQ     project_interp_positive
        INCA
        BNE     project_interp_wide_restore
        TSTB
        BEQ     project_interp_wide_restore
        LDA     <mul_hi
        MUL
        SUBA    <mul_hi
        BRA     project_interp_narrow
project_interp_positive:
        LDA     <mul_hi
        MUL
project_interp_narrow:
        ADDD    #16
        ; Three left shifts extract the rounded word / 32. The actual
        ; reciprocal table has no positive difference of 255.
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        TFR     A,B
        SEX
        ADDD    ,X
        RTS
project_interp_wide_restore:
        DECA
        LBSR    mul_word_u8
        ; Drop five low bits of the signed 24-bit product, then round.
        ASL     <mul_lo
        ROLB
        ROLA
        ASL     <mul_lo
        ROLB
        ROLA
        ASL     <mul_lo
        ROLB
        ROLA
        ASL     <mul_lo
        ADCB    #0
        ADCA    #0
        ADDD    ,X
        RTS
project_reciprocal:
        LDD     ,X
        RTS

; Screen Y = viewport center minus the projected vertical component.
project_view_y:
        NEGA
        NEGB
        SBCA    #0
        ADDB    <view_cy
        ADCA    #0
        RTS

; Signed D * unsigned project_recip. Return (product + $10000) >> 17.
; Only the high word survives the final shift. Compute it from the four
; unsigned byte products, correct the input sign, and add the rounding bias.
project_component:
        IF TARGET_COCO3
        TST     <native_math
        BNE     project_component_native
        ENDC
        STD     <word_input
        LDA     <project_recip+1
        MUL
        STA     <project_partial
        LDA     <word_input
        LDB     <project_recip+1
        MUL
        ADDB    <project_partial
        ADCA    #0
        STD     <project_partial
        LDA     <project_recip
        LDB     <word_input+1
        MUL
        ADDD    <project_partial
        TFR     A,B
        LDA     #0
        ROLA
        STD     <project_partial
        LDA     <project_recip
        LDB     <word_input
        MUL
        ADDD    <project_partial
        ADDD    #1
        TST     <word_input
        BPL     project_component_done
        SUBD    <project_recip
project_component_done:
        ASRA
        RORB
        RTS

        IF TARGET_COCO3
project_component_native:
        TST     <project_recip
        BMI     project_component_unsigned
        PRAGMA 6309
        MULD    <project_recip
        PRAGMA 6809
        ADDD    #1
        BRA     project_component_done
project_component_unsigned:
        STD     <word_input
        PRAGMA 6309
        MULD    <project_recip
        PRAGMA 6809
        ADDD    <word_input
        ADDD    #1
        BRA     project_component_done
        ENDC

; Save the original camera endpoint even if it cannot be projected.
; U points to the vertex record and survives. Status 0 is behind the plane,
; 1 is in the viewport, and other front endpoints carry their outcode
; above bit 0. Cache it for all edges incident to the vertex.
store_vertex:
        LDD     <project_vec
        STD     VERT_CAM,U
        LDD     <project_vec+2
        STD     VERT_CAM+2,U
        LDD     <project_vec+4
        STD     VERT_CAM+4,U
project_vertex:
        CMPD    #NEAR_Z*32
        BLT     store_vertex_hidden
        JSR     project_front
        LDD     <project_xy
        STD     ,U
        LDD     <project_xy+2
        STD     2,U
        CLRA
        TST     frustum_inside
        BNE     store_vertex_status
        TFR     U,X
        JSR     clip_outcode
        ASLA
store_vertex_status:
        INCA
        STA     VERT_STATUS,U
        RTS
store_vertex_hidden:
        CLR     VERT_STATUS,U
        RTS

; Draw an edge between records Y and U. Camera-space intersection precedes
; the signed screen-space clipper. Keep shared vertices intact.
draw_projected_edge:
        LDA     VERT_STATUS,Y
        BNE     edge_test_other
        TST     VERT_STATUS,U
        LBEQ    projected_edge_done
        BRA     edge_crossing
edge_test_other:
        TST     VERT_STATUS,U
        BEQ     edge_reverse
        ORA     VERT_STATUS,U
        CMPA    #1
        BNE     edge_screen_codes
draw_inside_edge:
        LDA     1,Y
        LDB     3,Y
        STD     <draw_x1
        LDA     1,U
        LDB     3,U
        STD     <draw_x2
        JMP     draw_line
edge_screen_codes:
        LDA     VERT_STATUS,Y
        ANDA    VERT_STATUS,U
        DECA
        BNE     projected_edge_done
        LDD     ,Y
        STD     <clip_p0
        LDD     2,Y
        STD     <clip_p0+2
        LDD     ,U
        STD     <clip_p1
        LDD     2,U
        STD     <clip_p1+2
        LDA     VERT_STATUS,Y
        LSRA
        STA     <clip_code
        LDA     VERT_STATUS,U
        LSRA
        JMP     clip_classify
edge_clip_front:
        LDD     ,U
        STD     <clip_p1
        LDD     2,U
        STD     <clip_p1+2
        JMP     clip_draw_line
edge_reverse:
        EXG     Y,U
edge_crossing:
        ; Only an endpoint behind the near plane can cross it.
        LDD     VERT_CAM+4,Y
        CMPD    #NEAR_Z*32
        BGE     projected_edge_done
        LDD     VERT_CAM+4,U
        CMPD    #NEAR_Z*32
        BEQ     edge_same_point
        SUBD    VERT_CAM+4,Y
        STD     <clip_span
        LDD     #NEAR_Z*32
        SUBD    VERT_CAM+4,Y
        BSR     fraction_q8
        STA     <mul_hi
        LDD     VERT_CAM,U
        SUBD    VERT_CAM,Y
        JSR     mul_word_u8
        ADDD    VERT_CAM,Y
        STD     <project_vec
        LDA     <near_fraction
        STA     <mul_hi
        LDD     VERT_CAM+2,U
        SUBD    VERT_CAM+2,Y
        JSR     mul_word_u8
        ADDD    VERT_CAM+2,Y
        STD     <project_vec+2
        LDD     #NEAR_Z*32
        STD     <project_vec+4
        JSR     project_point
        INC     <near_clip_count
        LDD     <project_xy
        STD     <clip_p0
        LDD     <project_xy+2
        STD     <clip_p0+2
        BRA     edge_clip_front
edge_same_point:
        LDA     VERT_STATUS,U
        CMPA    #1
        BNE     projected_edge_done
        TFR     U,Y
        LBRA    draw_inside_edge
projected_edge_done:
        RTS

; Unsigned fraction in A. D is less than clip_span, both below $8000.
fraction_q8:
        CLR     <near_fraction
        LDX     #8
near_divide:
        ASLB
        ROLA
        CMPD    <clip_span
        BLO     near_clear_bit
        SUBD    <clip_span
        ORCC    #1
        BRA     near_next_bit
near_clear_bit:
        ANDCC   #$FE
near_next_bit:
        ROL     <near_fraction
        LEAX    -1,X
        BNE     near_divide
        LDA     <near_fraction
        RTS

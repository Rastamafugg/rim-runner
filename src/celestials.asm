        IF COLD_PASS
; Phase is (180*day + floor(minute/8))*rate + 17*system + epoch, mod 256.
; The binary shares a rate and has opposite phases. A moon orbits its
; already placed parent. Coordinates and orbit additions stay signed 16.8.
ORBIT_EPOCH     EQU 0
ORBIT_RATE      EQU 1
ORBIT_X         EQU 2
ORBIT_Z         EQU 3
ORBIT_PARENT    EQU 4
ORBIT_ANCHOR    EQU 5
ORBIT_RADIUS    EQU 11
ORBIT_KIND      EQU 13
ORBIT_SIZE      EQU 14
BODY_MOON       EQU 1
BODY_PLANET     EQU 3

orbits:
        FCB     64,1,128,128,$FF
        FDB     850,480,1488,112
        FCB     BODY_SUN
        FCB     192,1,128,128,$FF
        FDB     850,480,1488,62
        FCB     BODY_SUN
        FCB     0,3,190,145,$FF
        FDB     -1020,-516,1261,240
        FCB     BODY_PLANET
        FCB     0,11,15,15,2
        FDB     -372,180,45,72
        FCB     BODY_MOON
        FCB     64,2,125,100,$FF
        FDB     -220,770,2560,148
        FCB     BODY_PLANET
        ZMB     3*ORBIT_SIZE

place_celestials:
        LDY     #orbits
        LDU     #celestial_bodies
place_body:
        LDA     ORBIT_KIND,Y
        STA     BODY_KIND,U
        BEQ     place_empty
        LDD     ORBIT_RADIUS,Y
        STD     BODY_RADIUS,U
        LDA     game_day+1
        LDB     #180
        MUL
        STB     body_phase
        LDD     game_minute
        LSRA
        RORB
        LSRA
        RORB
        LSRA
        RORB
        ADDB    body_phase
        LDA     ORBIT_RATE,Y
        MUL
        ADDB    ORBIT_EPOCH,Y
        STB     body_phase
        LDA     cmdr_system_id
        LDB     #17
        MUL
        ADDB    body_phase
        STB     body_phase
        LDA     ORBIT_PARENT,Y
        BMI     place_root
        LDB     #BODY_SIZE
        MUL
        LDX     #celestial_bodies
        ABX
        LDD     ,X
        STD     ,U
        LDD     2,X
        STD     2,U
        LDD     4,X
        STD     4,U
        LDD     6,X
        STD     6,U
        LDA     8,X
        STA     8,U
        BRA     place_anchor
place_empty:
place_root:
        LDD     #0
        STD     ,U
        STD     2,U
        STD     4,U
        STD     6,U
        STA     8,U
        STD     BODY_RADIUS,U
        TST     BODY_KIND,U
        BEQ     place_next
        LDD     ORBIT_RADIUS,Y
        STD     BODY_RADIUS,U
place_anchor:
        LDD     ORBIT_ANCHOR,Y
        ADDD    ,U
        STD     ,U
        LDD     ORBIT_ANCHOR+2,Y
        ADDD    3,U
        STD     3,U
        LDD     ORBIT_ANCHOR+4,Y
        ADDD    6,U
        STD     6,U

        LDA     body_phase
        LDB     ORBIT_X,Y
        BSR     orbit_displacement
        LDD     <vertex_sum+1
        ADDD    1,U
        STD     1,U
        LDA     <vertex_sum
        ADCA    ,U
        STA     ,U

        LDA     body_phase
        ADDA    #64
        LDB     ORBIT_Z,Y
        BSR     orbit_displacement
        LDD     <vertex_sum+1
        ADDD    7,U
        STD     7,U
        LDA     <vertex_sum
        ADCA    6,U
        STA     6,U
place_next:
        LEAY    ORBIT_SIZE,Y
        LEAU    BODY_SIZE,U
        CMPU    #celestial_bodies+N_BODIES*BODY_SIZE
        LBLO    place_body
        RTS

; A = phase, B = unsigned amplitude. Sample at the middle of each
; 1/256-turn bin. Reflect six index bits and apply the half-wave sign.
orbit_displacement:
        PSHS    A,B
        BITA    #64
        BEQ     orbit_quadrant
        COMA
orbit_quadrant:
        ANDA    #63
        LDX     #orbit_sine
        LDA     A,X
        MUL
        CLR     <vertex_sum
        ASLB
        ROLA
        ROL     <vertex_sum
        ASLB
        ROLA
        ROL     <vertex_sum
        TST     ,S
        BPL     orbit_signed
        COM     <vertex_sum
        COMA
        COMB
        ADDD    #1
        BCC     orbit_signed
        INC     <vertex_sum
orbit_signed:
        STD     <vertex_sum+1
        LEAS    2,S
        RTS

        ENDC
        IF HOT_PASS
; Add each frame's signed Q8.8 motion to the long-range coordinates.
advance_system_pos:
        LDX     #system_pos
        LDY     #ship_vel
system_move_axis:
        LDD     ,Y++
        BEQ     system_move_next
        TSTA
        BPL     system_move_add
        DEC     ,X
system_move_add:
        ADDD    1,X
        STD     1,X
        BCC     system_move_next
        INC     ,X
system_move_next:
        LEAX    3,X
        CMPX    #system_pos+9
        BLO     system_move_axis
        RTS

; X identifies the body. Take the 24-bit difference before discarding
; any bits. All axes and the radius use the same power-of-two scale.
body_delta MACRO
        LDD     \1+1,X
        SUBD    system_pos+\1+1
        STD     body_relative+\1+1
        LDA     \1,X
        SBCA    system_pos+\1
        STA     body_relative+\1
        ENDM

load_body_delta:
        body_delta 0
        body_delta 3
        body_delta 6
        LDD     BODY_RADIUS,X
        STD     body_relative+9
        CLR     body_relative+11
        RTS

scale_body:
        LDX     #body_relative
body_check_range:
        LDD     ,X
        CMPD    #-1024
        BLT     body_shift_more
        CMPD    #1023
        BGT     body_shift_more
        LEAX    3,X
        CMPX    #body_relative+9
        BLO     body_check_range
        LDX     #body_relative
        LDY     #body_scaled
body_copy_scaled:
        LDD     ,X
        ASL     2,X
        ROLB
        ROLA
        ASL     2,X
        ROLB
        ROLA
        STD     ,Y++
        LEAX    3,X
        CMPX    #body_relative+12
        BLO     body_copy_scaled
        RTS
body_shift_more:
        LDX     #body_relative
body_shift_axis:
        ASR     ,X
        ROR     1,X
        ROR     2,X
        LEAX    3,X
        CMPX    #body_relative+12
        BLO     body_shift_axis
        BRA     scale_body

; Split each signed Q5 word into a signed high byte and a signed
; residual. Rotate depth first so off-axis bodies avoid two more dots.
body_split MACRO
        LDD     body_scaled+\1
        STB     <star_fraction+\2
        ASLB
        ADCA    #0
        STA     <star_relative+\2
        ENDM

rotate_body:
        body_split 0,0
        body_split 2,1
        body_split 4,2
        LDX     #camera_matrix_q7+6
        BSR     rotate_body_axis
        STD     <project_vec+4
        CMPD    #NEAR_Z*32-16
        BLT     rotate_body_reject
        LDX     #camera_matrix_q7
        BSR     rotate_body_axis
        STD     <project_vec
        LEAX    3,X
        BSR     rotate_body_axis
        STD     <project_vec+2
        ANDCC   #$FE
        RTS
rotate_body_reject:
        ORCC    #1
        RTS

rotate_body_axis:
        LDY     #star_relative
        JSR     dot3
        ASLB
        ROLA
        PSHS    D
        LDY     #star_fraction
        JSR     dot3
        JSR     round_q7
        ADDD    ,S++
        RTS

render_celestials:
        LDX     #celestial_bodies
render_body:
        PSHS    X
        TST     BODY_KIND,X
        LBEQ    body_next
        JSR     load_body_delta
        LBSR    scale_body
        JSR     rotate_body
        IF TARGET_COCO3
        LBCS    body_next
        ELSE
        BCS     body_next
        ENDC
        JSR     project_point
        IF TARGET_COCO3
        LBCS    body_next
        ELSE
        BCS     body_next
        ENDC
        LDD     body_scaled+6
        JSR     project_component
        CMPD    #2
        BHS     body_max_radius
        LDB     #2
body_max_radius:
        CMPD    #48
        BLS     body_store_radius
        LDB     #48
body_store_radius:
        STB     <circle_radius
        LDD     <project_xy
        STD     <circle_center
        LDD     <project_xy+2
        STD     <circle_center+2
        CLRA
        LDB     <circle_radius
        ADDD    #8
        STD     <circle_error
        ADDD    <circle_center
        JSR     view_test_x
        DECA
        BEQ     body_next
        LDD     <circle_center
        SUBD    <circle_error
        JSR     view_test_x
        CMPA    #2
        BEQ     body_next
        LDD     <circle_center+2
        ADDD    <circle_error
        JSR     view_test_y
        DECA
        BEQ     body_next
        LDD     <circle_center+2
        SUBD    <circle_error
        JSR     view_test_y
        CMPA    #2
        BEQ     body_next
        IF TARGET_COCO3
        LDX     ,S
        LDA     BODY_KIND,X
        LDB     #COLOR_WHITE
        CMPA    #BODY_MOON
        BEQ     body_outline_color
        LDB     #COLOR_CYAN
        CMPA    #BODY_SUN
        BNE     body_outline_color
        LDB     #COLOR_ORANGE
        STB     <draw_color
        LDA     <lod_level
        CMPA    #2
        BNE     body_outline
        JSR     filled_sun
        BRA     body_flare
body_outline_color:
        STB     <draw_color
body_outline:
        ENDC
        JSR     draw_circle
        LDX     ,S
        LDA     BODY_KIND,X
        CMPA    #BODY_MOON
        BEQ     body_next
        CMPA    #BODY_SUN
        BNE     body_planet
body_flare:
        JSR     celestial_flares
        BRA     body_next
body_planet:
        BSR     planet_detail
body_next:
        PULS    X
        LEAX    BODY_SIZE,X
        CMPX    #celestial_bodies+N_BODIES*BODY_SIZE
        LBLO    render_body
        RTS

planet_detail:
        LDA     <lod_level
        BEQ     planet_latitude
        IF TARGET_COCO3
        CMPA    #2
        BEQ     planet_meridian
        ENDC
        LDA     <circle_radius
        CMPA    #10
        BLO     planet_latitude
planet_meridian:
        ; The outline has already installed center-relative clip limits
        ; and disabled undo recording. Reuse its mirrored pixel writer.
        BSR     draw_meridian
planet_latitude:
        CLRA
        LDB     <circle_radius
        DECB
        PSHS    D
        ADDD    <circle_center
        STD     <clip_p1
        LDD     <circle_center
        SUBD    ,S++
        STD     <clip_p0
        CLRA
        LDB     <circle_radius
        LSRB
        LSRB
        ADDD    <circle_center+2
        STD     <clip_p0+2
        STD     <clip_p1+2
        JMP     clip_draw_line

draw_meridian:
        ; Draw an ellipse inside the limb. The circle's midpoint loop
        ; supplies the latitude and the horizontal extent.
        IF TARGET_COCO3
        CLRA
        BRA     body_circle_setup
filled_sun:
        JSR     undo_flag
        LDA     #2
body_circle_setup:
        STA     <circle_clipped
        ENDC
        CLR     <circle_x
        LDA     <circle_radius
        STA     <circle_y
        CLRA
        LDB     <circle_radius
        NEGB
        INCB
        SEX
        STD     <circle_error
        ; Emit each row once. Inner rows use (x,y); outer rows use
        ; (y,x) immediately before the midpoint walk lowers y.
body_circle_step:
        LDA     <circle_x
        LDB     <circle_y
        BSR     body_circle_rows
        INC     <circle_x
        LDD     <circle_error
        BMI     body_circle_inner
        LDA     <circle_y
        LDB     <circle_x
        DECB
        CMPA    <circle_x
        BLO     body_circle_lower
        BSR     body_circle_rows
body_circle_lower:
        DEC     <circle_y
        CLRA
        LDB     <circle_x
        SUBB    <circle_y
        SEX
        BRA     body_circle_error
body_circle_inner:
        CLRA
        LDB     <circle_x
body_circle_error:
        ASLB
        ROLA
        ADDD    #1
        ADDD    <circle_error
        STD     <circle_error
        LDA     <circle_x
        CMPA    <circle_y
        BLS     body_circle_step
        RTS

; A is row offset, B is half-width. Clip both spans and ellipse pixels.
body_circle_rows:
        PSHS    A,B
        BSR     body_circle_row
        PULS    A,B
        TSTA
        BEQ     body_row_done
        NEGA
body_circle_row:
        IF TARGET_COCO3
        TST     <circle_clipped
        BEQ     meridian_row
        STB     <circle_dx
        TFR     A,B
        SEX
        ADDD    <circle_center+2
        JSR     view_test_y
        BNE     body_row_done
        STB     <draw_y1
        EORB    <flight_step
        ANDB    #3
        BNE     sun_row_extent
        INC     <circle_dx
sun_row_extent:
        LDD     <circle_center
        ADDB    <circle_dx
        ADCA    #0
        BMI     body_row_done
        BNE     sun_row_clamp_end
        CMPB    <view_left
        BLO     body_row_done
        CMPB    <view_right
        BLS     sun_row_end
sun_row_clamp_end:
        LDB     <view_right
sun_row_end:
        STB     <draw_x2
        LDD     <circle_center
        SUBB    <circle_dx
        SBCA    #0
        BMI     sun_row_clamp_start
        BNE     body_row_done
        CMPB    <view_right
        BHI     body_row_done
        CMPB    <view_left
        BHS     sun_row_start
sun_row_clamp_start:
        LDB     <view_left
sun_row_start:
        STB     <draw_x1
        JMP     hline_ordered
        ENDC
meridian_row:
        LSRB
        JMP     circle_pair
body_row_done:
        RTS

        ENDC
        IF COLD_PASS
; Sweep 16 four-unit intervals. Samples use axis-aligned volumes expanded
; by four units, which covers every point between consecutive samples.
; Keep the original position and clock if any interval is blocked.
impulse_cruise:
        TST     impulse_step
        LBEQ    impulse_done
        LDX     #system_pos
        LDY     #impulse_origin
impulse_backup:
        LDA     ,X+
        STA     ,Y+
        CMPX    #system_pos+9
        BLO     impulse_backup
        LDA     #16
        STA     impulse_step
        LDD     #0
        STD     <move_input
        STA     <move_input+2
        LDA     #16
        STA     <move_input+2
        LDX     #transpose
        LDY     #move_input
        LDU     #impulse_velocity
impulse_direction:
        JSR     dot3
        ASRA
        RORB
        STD     ,U++
        LEAX    3,X
        CMPU    #impulse_velocity+6
        BLO     impulse_direction
impulse_sample:
        LDA     #1
        STA     impulse_status
        LDU     #objects
impulse_test_object:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE
        BNE     impulse_next_object
        LDX     OBJ_HULL,U
        CLRA
        LDB     HULL_RADIUS,X
        ADDB    #20
        STD     <plane_dot
        JSR     negate_word
        STD     <dot_sum
        LEAY    OBJ_POS,U
        LDX     #system_pos
impulse_object_axis:
        LDD     ,Y++
        SUBD    1,X
        ; Take the signed whole-unit part of the wrapping local delta.
        TFR     A,B
        SEX
        CMPD    <plane_dot
        BGT     impulse_next_object
        CMPD    <dot_sum
        BLT     impulse_next_object
        LEAX    3,X
        CMPX    #system_pos+9
        BLO     impulse_object_axis
        LBRA    impulse_abort
impulse_next_object:
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     impulse_test_object

        LDX     #celestial_bodies
impulse_test_body:
        LDA     BODY_KIND,X
        BEQ     impulse_next_body
        PSHS    A
        JSR     load_body_delta
        LDD     BODY_RADIUS,X
        ADDD    #12
        STD     <plane_dot
        JSR     negate_word
        STD     <dot_sum
        LDY     #body_relative
impulse_body_axis:
        LDD     ,Y
        CMPD    <plane_dot
        BGT     impulse_miss_body
        CMPD    <dot_sum
        BLT     impulse_miss_body
        LEAY    3,Y
        CMPY    #body_relative+9
        BLO     impulse_body_axis
        PULS    A
        CMPA    #BODY_SUN
        LBNE    impulse_abort
        INC     impulse_status
        LBRA    impulse_abort
impulse_miss_body:
        LEAS    1,S
impulse_next_body:
        LEAX    BODY_SIZE,X
        CMPX    #celestial_bodies+N_BODIES*BODY_SIZE
        BLO     impulse_test_body
        ; Test the start, all interior samples, and the final position.
        TST     impulse_step
        BEQ     impulse_commit
        LDX     #system_pos
        LDY     #impulse_velocity
        JSR     system_move_axis
        DEC     impulse_step
        LBRA    impulse_sample
impulse_commit:
        LDD     system_pos+1
        STD     <ship_pos
        LDD     system_pos+4
        STD     <ship_pos+2
        LDD     system_pos+7
        STD     <ship_pos+4
        LDA     #3
        STA     impulse_status
        LDD     #90
        JSR     advance_game_minutes
        JSR     place_celestials
        JSR     clear_bolts
        LDU     #objects
        JSR     respawn_hostile
        LDU     #objects+2*OBJ_SIZE
        JSR     respawn_hostile
        ; The 24-bit jump can fold into the local signed Q8.8 sector.
        ; If the station wrapped nearby, keep it outside the new arena.
        LDX     #objects+OBJ_SIZE+OBJ_POS
        LDY     #ai_delta
        JSR     relative_vector
        LDD     <ai_delta
        ADDD    #64*16
        CMPD    #128*16
        BHI     impulse_departed
        LDD     <ai_delta+2
        ADDD    #64*16
        CMPD    #128*16
        BHI     impulse_departed
        LDD     <ai_delta+4
        ADDD    #64*16
        CMPD    #128*16
        BHI     impulse_departed
        LDD     <ship_pos
        ADDD    #99*256
        STD     ,X
impulse_departed:
        LDA     #6
        STA     impulse_frames
        JMP     impulse_sound
impulse_abort:
        CLR     impulse_step
        LDX     #impulse_origin
        LDY     #system_pos
impulse_restore:
        LDA     ,X+
        STA     ,Y+
        CMPX    #impulse_origin+9
        BLO     impulse_restore
        LDA     #6
        STA     impulse_frames
        JMP     mass_lock_sound
impulse_done:
        RTS

; Add unsigned D minutes, spilling into the 16-bit day counter. Avoid
; overflow even for a caller that passes a full 16-bit duration.
advance_game_minutes:
        CMPD    #1440
        BLO     clock_add_minute
        INC     game_day+1
        BNE     clock_whole_day
        INC     game_day
clock_whole_day:
        SUBD    #1440
        BRA     advance_game_minutes
clock_add_minute:
        ADDD    game_minute
        CMPD    #1440
        BLO     clock_store_minute
        SUBD    #1440
        INC     game_day+1
        BNE     clock_store_minute
        INC     game_day
clock_store_minute:
        STD     game_minute
        IF TARGET_COCO3
        JSR     dock_sync_clock
        ENDC
        RTS

        ENDC

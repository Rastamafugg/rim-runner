scene_init:
        LDX     #identity_matrix
        LDU     #camera_matrix
scene_init_matrix:
        LDD     ,X++
        STD     ,U++
        CMPU    #camera_matrix+MAT_SIZE
        BLO     scene_init_matrix
        LDX     #initial_objects
        LDU     #objects
scene_init_objects:
        LDA     ,X+
        STA     ,U+
        CMPU    #objects+N_OBJECTS*OBJ_SIZE
        BLO     scene_init_objects
        LDD     disk_hull
        BEQ     scene_init_heading
        STD     objects         ; retain the disk-loaded Krait on arena reset
scene_init_heading:
        LDX     #objects+OBJ_MATRIX
        JSR     reverse_heading
        LDX     #objects+2*OBJ_SIZE+OBJ_MATRIX
        JSR     reverse_heading
        LDX     #bolts+BOLT_TTL
scene_init_bolts:
        CLR     ,X
        LEAX    BOLT_SIZE,X
        CMPX    #bolts_end
        BLO     scene_init_bolts
        LDD     #0
        STD     <ship_pos
        STD     <ship_pos+2
        STD     <ship_pos+4
        CLR     <hit_flash
        CLR     <shield_flash
        CLR     <laser_timer
        LDA     #SHIELD_MAX
        STA     <shield_fwd
        STA     <shield_aft
        LDA     #$80            ; build the Q7 movement and star rows
        STA     <camera_dirty
        LDA     #ENERGY_MAX
        STA     <laser_energy
        LDA     #1
        STA     <throttle
        RTS

; Three rotations plus three independent local translations. Elapsed
; simulation time is one fixed step per published frame.
scene_update:
        TST     <hull_breach
        BEQ     scene_fly
        DEC     <hull_breach
        BEQ     scene_restart
        RTS
scene_restart:
        JSR     scene_init
scene_fly:
        INC     <flight_step
        LDD     #CAMERA_COS
        STD     <rot_cos
        LDA     <keys
        ANDA    #PITCH_UP+PITCH_DOWN
        LDB     #CAMERA_SIN/256
        CMPA    #PITCH_UP
        BEQ     update_pitch
        NEGB
        CMPA    #PITCH_DOWN
        BNE     update_roll_keys
update_pitch:
        STB     <rot_sin
        CLR     <rot_sin+1
        LDX     #camera_matrix+6
        LDY     #camera_matrix+12
        JSR     rotate_camera
update_roll_keys:
        LDA     <keys
        ANDA    #ROLL_LEFT+ROLL_RIGHT
        LDB     #CAMERA_SIN/256
        CMPA    #ROLL_LEFT
        BEQ     update_roll
        NEGB
        CMPA    #ROLL_RIGHT
        BNE     update_yaw_keys
update_roll:
        STB     <rot_sin
        CLR     <rot_sin+1
        LDX     #camera_matrix
        LDY     #camera_matrix+6
        JSR     rotate_camera
update_yaw_keys:
        LDA     <keys_extra
        ANDA    #YAW_LEFT+YAW_RIGHT
        LDB     #CAMERA_SIN/256
        CMPA    #YAW_RIGHT
        BEQ     update_yaw
        NEGB
        CMPA    #YAW_LEFT
        BNE     update_repair
update_yaw:
        STB     <rot_sin
        CLR     <rot_sin+1
        LDX     #camera_matrix
        LDY     #camera_matrix+12
        JSR     rotate_camera
update_repair:
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPA    #CAMERA_REPAIR
        BNE     update_throttle
        LDA     <camera_dirty
        BITA    #1
        BEQ     update_throttle
        LDA     #$80
        STA     <camera_dirty
        LDX     #camera_matrix
        JSR     repair_basis

update_throttle:
        LDA     <flight_step
        ANDA    #3
        BNE     update_translation
        LDA     <keys
        ANDA    #THROTTLE_UP+THROTTLE_DOWN
        CMPA    #THROTTLE_UP
        BEQ     throttle_faster
        CMPA    #THROTTLE_DOWN
        BNE     update_translation
        LDA     <throttle
        CMPA    #-4
        BLE     update_translation
        DEC     <throttle
        BRA     update_translation
throttle_faster:
        LDA     <throttle
        CMPA    #8
        BGE     update_translation
        INC     <throttle

update_translation:
        LDA     <keys_extra
        ANDA    #SLIDE_LEFT+SLIDE_RIGHT
        CLRB
        CMPA    #SLIDE_LEFT
        BNE     slide_right_key
        LDB     #-4
slide_right_key:
        CMPA    #SLIDE_RIGHT
        BNE     slide_x_store
        LDB     #4
slide_x_store:
        STB     <move_input
        LDA     <keys_extra
        ANDA    #SLIDE_UP+SLIDE_DOWN
        CLRB
        CMPA    #SLIDE_UP
        BNE     slide_down_key
        LDB     #4
slide_down_key:
        CMPA    #SLIDE_DOWN
        BNE     slide_y_store
        LDB     #-4
slide_y_store:
        STB     <move_input+1
        LDA     <throttle
        STA     <move_input+2
        LDA     <camera_dirty
        BPL     move_setup
        ANDA    #1
        STA     <camera_dirty
        LDX     #camera_matrix
        LDY     #camera_matrix_q7
        JSR     matrix_to_q7
        LDX     #camera_matrix_q7
        LDY     #transpose
        JSR     transpose3
move_setup:
        LDX     #transpose
        LDY     #move_input
        LDU     #ship_pos
move_axis:
        JSR     dot3
        ASRA
        RORB
        STD     <ship_vel-ship_pos,U
        ADDD    ,U
        STD     ,U++
        LEAX    3,X
        CMPU    #ship_pos+6
        BLO     move_axis

        JSR     update_arena
        JSR     update_centers
        JSR     update_combat
        TST     <hull_breach
        BNE     laser_update_done

laser_update:
        TST     <laser_timer
        BEQ     laser_ready
        DEC     <laser_timer
        BNE     laser_recharge
laser_ready:
        LDA     <keys
        BITA    #FIRE
        BEQ     laser_recharge
        LDA     <laser_energy
        CMPA    #8
        BLO     laser_recharge
        SUBA    #8
        STA     <laser_energy
        LDA     #5
        STA     <laser_timer
        JMP     laser_fire
laser_recharge:
        LDA     <flight_step
        BITA    #3
        BNE     laser_update_done
        LDA     <laser_energy
        CMPA    #ENERGY_MAX
        BHS     laser_update_done
        INC     <laser_energy
laser_update_done:
        RTS

rotate_camera:
        LDA     #$81            ; refresh Q7 now and repair Q14 at its slot
        STA     <camera_dirty
        JMP     rotate_rows

relative_axis MACRO
        LDD     \1,X
        SUBD    <ship_pos+\2
        ADDD    #15             ; round up to Q4 and keep the sector wrap
        BSR     shift_q4
        STD     \2,Y
        ENDM

; Convert a world position at X to signed Q4 at Y, wrapping each axis.
relative_vector:
        relative_axis 0,0
        relative_axis 2,2
        relative_axis 4,4
        RTS

shift_q4:
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        RTS

star_origin_axis MACRO
        LDD     <ship_pos+\1
        STB     <star_fraction+\2
        ADDD    #128
        STA     <star_origin+\2
        ENDM

; The rounded ship origin gives signed-byte sector deltas. Rotate the
; common fractional residual once to retain sub-unit translation.
render_stars:
        star_origin_axis 0,0
        star_origin_axis 2,1
        star_origin_axis 4,2
        LDX     #camera_matrix_q7
        LDY     #star_fraction
        LDU     #star_correction
star_fraction_axis:
        JSR     dot3
        TFR     A,B
        SEX
        STD     ,U++
        LEAX    3,X
        CMPU    #star_correction+6
        BLO     star_fraction_axis
        LDX     #star_world
        STX     <loop_ptr
        LDA     #N_STARS
        STA     <loop_count
render_star:
        LDX     <loop_ptr
        LDD     ,X++
        SUBA    <star_origin
        SUBB    <star_origin+1
        STD     <star_relative
        LDA     ,X+
        SUBA    <star_origin+2
        STA     <star_relative+2
        STX     <loop_ptr
        LDY     #star_relative
        LDX     #camera_matrix_q7+6
        JSR     dot3
        SUBD    <star_correction+4
        JSR     round_q7
        CMPD    #NEAR_Z
        BLT     star_next       ; unit Q7 rows keep depth below 256
        LDX     #reciprocal_z
        ABX
        ABX
        LDD     ,X
        ASLB
        ADCA    #0              ; rounded high byte, unsigned Q4
        STA     <mul_hi
        LDX     #camera_matrix_q7
        JSR     dot3
        SUBD    <star_correction
        BSR     project_star_component
        ADDD    #CX
        CMPD    #255
        BHI     star_next
        STB     <project_xy+1
        LDX     #camera_matrix_q7+3
        JSR     dot3
        SUBD    <star_correction+2
        BSR     project_star_component
        COMA
        COMB
        ADDD    #CY+1
        CMPD    #VIEW_H-1
        BHI     star_next
        LDA     <project_xy+1
        JSR     draw_pixel
star_next:
        DEC     <loop_count
        BNE     render_star
        RTS

; Q7 numerator times Q4 reciprocal, rounded from the upper product word.
project_star_component:
        JSR     mul_word_u8
        ADDD    #4
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        RTS

; Fixed whole-unit world positions and radii. The starfield already
; calculated the wrapped eye origin and its fractional camera correction.
celestials:
        FCB -85,-43,117,20,1    ; planet
        FCB -116,-28,122,6,0    ; moon
        FCB 88,48,124,10,2      ; sun
celestials_end:

celestial_axis MACRO
        JSR     dot3
        SUBD    <star_correction+\1
        ASRA
        RORB
        ASRA
        RORB
        STD     <project_vec+\1
        LEAX    3,X
        ENDM

render_celestials:
        LDX     #celestials
celestial_loop:
        PSHS    X
        LDD     ,X
        SUBA    <star_origin
        SUBB    <star_origin+1
        STD     <star_relative
        LDA     2,X
        SUBA    <star_origin+2
        STA     <star_relative+2
        LDY     #star_relative
        LDX     #camera_matrix_q7
        celestial_axis 0
        celestial_axis 2
        celestial_axis 4
        JSR     project_point
        LBCS    celestial_next
        LDX     ,S
        LDA     3,X
        LDB     #32
        MUL
        JSR     project_component
        CMPD    #4
        BHS     celestial_radius_max
        LDB     #4
celestial_radius_max:
        CMPD    #48
        BLS     celestial_radius_set
        LDB     #48
celestial_radius_set:
        STB     <circle_radius
        LDD     <project_xy
        STD     <circle_center
        LDD     <project_xy+2
        STD     <circle_center+2
        ; Include the flare margin when rejecting offscreen centers.
        CLRA
        LDB     <circle_radius
        ADDD    #8
        STD     <circle_error
        ADDD    <circle_center
        BMI     celestial_next
        LDD     <circle_center
        SUBD    <circle_error
        CMPD    #255
        BGT     celestial_next
        LDD     <circle_center+2
        ADDD    <circle_error
        BMI     celestial_next
        LDD     <circle_center+2
        SUBD    <circle_error
        CMPD    #VIEW_H-1
        BGT     celestial_next
        JSR     draw_circle
        LDX     ,S
        LDA     4,X
        BEQ     celestial_next
        CMPA    #1
        BEQ     celestial_equator
        LBSR    celestial_flares
        BRA     celestial_next

celestial_equator:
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
        JSR     clip_draw_line
celestial_next:
        PULS    X
        LEAX    5,X
        CMPX    #celestials_end
        LBLO    celestial_loop
        RTS

celestial_flare MACRO
        LDD     <circle_center+\1
        STD     <clip_p0+\1
        STD     <clip_p1+\1
        CLRA
        LDB     <circle_radius
        ADDD    #8
        PSHS    D
        LDD     <circle_center+\2
        \3     ,S++
        STD     <clip_p0+\2
        \4     #5
        STD     <clip_p1+\2
        JSR     clip_draw_line
        ENDM

celestial_flares:
        celestial_flare 0,2,SUBD,ADDD
        celestial_flare 0,2,ADDD,SUBD
        celestial_flare 2,0,SUBD,ADDD
        celestial_flare 2,0,ADDD,SUBD
        RTS

; Cache world-relative and camera-relative positions for this frame.
update_centers:
        LDX     #objects+OBJ_POS
        LDU     #object_centers
        LDY     #object_relative
center_loop:
        JSR     relative_vector
        LEAX    OBJ_SIZE,X
        PSHS    X
        LDX     #camera_matrix
        JSR     transform_q4_words
        PULS    X
        LEAY    6,Y
        LEAU    6,U
        CMPU    #object_centers+N_OBJECTS*6
        BLO     center_loop
        RTS

; Three compare-and-swaps produce a stable far-to-near order.
scene_render:
        CLR     <near_clip_count
        JSR     render_stars
        JSR     render_celestials
        LDD     #1
        STD     object_order
        LDA     #2
        STA     object_order+2
        LDX     #object_order
        BSR     sort_pair
        LEAX    1,X
        BSR     sort_pair
        LEAX    -1,X
        BSR     sort_pair
        LDX     #object_order
object_draw_loop:
        LDA     ,X+
        PSHS    X
        BSR     render_object
        PULS    X
        CMPX    #object_order+N_OBJECTS
        BLO     object_draw_loop

        JSR     render_bolts
        JSR     render_combat_flash
        LDA     <laser_timer
        CMPA    #4
        BLO     scene_done
        LDD     #3*256+(VIEW_H-3)
        STD     <draw_x1
        LDD     #CX*256+CY
        STD     <draw_x2
        JSR     draw_line
        LDD     #252*256+(VIEW_H-3)
        STD     <draw_x1
        LDD     #CX*256+CY
        STD     <draw_x2
        JMP     draw_line
scene_done:
        RTS

sort_pair:
        LDY     #object_centers+4
        LDA     ,X
        LDB     #6
        MUL
        LDD     B,Y
        PSHS    D
        LDA     1,X
        LDB     #6
        MUL
        LDD     B,Y
        CMPD    ,S++
        BLE     sort_pair_done
        LDD     ,X
        EXG     A,B
        STD     ,X
sort_pair_done:
        RTS

; Copy a Q4 camera vector to the projector's Q5 input.
load_project_center:
        LDD     ,X
        ASLB
        ROLA
        STD     <project_vec
        LDD     2,X
        ASLB
        ROLA
        STD     <project_vec+2
        LDD     4,X
        ASLB
        ROLA
        STD     <project_vec+4
        RTS

render_object:
        STA     <object_index
        LDB     #OBJ_SIZE
        MUL
        LDX     #objects
        ABX
        STX     <object_ptr
        LDA     OBJ_FLAGS,X
        BITA    #RESPAWNING
        LBNE    render_object_done
        LDD     ,X
        STD     <mesh_ptr
        LDA     <object_index
        LDB     #6
        MUL
        LDX     #object_centers
        ABX
        STX     <center_ptr
        LDY     <object_ptr
        LDA     OBJ_FLAGS,Y
        BITA    #EXPLODING
        LBNE    render_explosion
        ; Mesh radii are below 36 units. Skip wholly behind the near plane.
        LDD     4,X
        CMPD    #(NEAR_Z-36)*16
        LBLT    render_object_done

        LDX     <object_ptr
        LEAX    2,X
        LDY     #transpose_q14
        JSR     transpose_words
        LDA     <object_index
        LDB     #6
        MUL
        LDY     #object_relative
        LEAY    B,Y
        LDX     #transpose_q14
        LDU     #world_camera
        JSR     transform_q4_words
        ; Face plane constants use whole mesh units.
        LDD     ,U
        ADDD    #8
        LBSR    shift_q4
        STD     ,U
        LDD     2,U
        ADDD    #8
        LBSR    shift_q4
        STD     2,U
        LDD     4,U
        ADDD    #8
        LBSR    shift_q4
        STD     4,U

        ; Matrix composition: each camera row dots the model's columns.
        LDY     #camera_matrix
        LDU     #combined_matrix
compose_row:
        LDX     #transpose_q14
compose_element:
        JSR     dot_q14
        STD     ,U++
        LEAX    6,X
        CMPX    #transpose_q14+MAT_SIZE
        BLO     compose_element
        LEAY    6,Y
        CMPU    #combined_matrix+MAT_SIZE
        BLO     compose_row

        LDX     <mesh_ptr
        LDA     ,X+
        STA     <vertex_count
        LDA     ,X+
        STA     <face_count
        LDA     ,X+
        STA     <edge_count
        STX     <vertex_ptr
        LDU     #screen_vertices
        STU     <vertex_dst
render_vertex:
        LDY     <vertex_ptr
        LEAX    3,Y
        STX     <vertex_ptr
        LDX     #combined_matrix
        LDU     #project_vec
        JSR     transform_mesh_q5
        LDX     <center_ptr
        LDD     ,X
        ASLB
        ROLA
        ADDD    <project_vec
        STD     <project_vec
        LDD     2,X
        ASLB
        ROLA
        ADDD    <project_vec+2
        STD     <project_vec+2
        LDD     4,X
        ASLB
        ROLA
        ADDD    <project_vec+4
        STD     <project_vec+4
        LDU     <vertex_dst
        JSR     store_vertex
        LEAU    VERT_SIZE,U
        STU     <vertex_dst
        DEC     <vertex_count
        BNE     render_vertex

        ; Outward plane n dot p = d. The eye is at -world_camera in
        ; mesh coordinates, so the near side has n dot world_camera + d < 0.
        LDX     <vertex_ptr
        LDY     #face_flags
render_face:
        LDD     3,X
        STD     <plane_dot
        CLRB
        TSTA
        BPL     face_sign
        DECB
face_sign:
        STB     <plane_dot_hi
        LDA     ,X
        LDU     <world_camera
        BSR     face_term
        LDA     1,X
        LDU     <world_camera+2
        BSR     face_term
        LDA     2,X
        LDU     <world_camera+4
        BSR     face_term
        CLRA
        TST     <plane_dot_hi
        BPL     face_store
        INCA
face_store:
        STA     ,Y+
        LEAX    5,X
        DEC     <face_count
        BNE     render_face
        STX     <edge_ptr
        BRA     render_edge

face_term:
        TSTA
        BEQ     face_term_done
        CMPA    #1
        BEQ     face_unit_add
        CMPA    #-1
        BEQ     face_unit_subtract
        PSHS    A
        TSTA
        BPL     face_magnitude
        NEGA
face_magnitude:
        STA     <mul_hi
        TFR     U,D
        JSR     mul_word_u8
        TFR     B,A
        LDB     <mul_lo
        TST     ,S+
        BPL     face_add
        COMA
        COMB
        ADDD    #1
face_add:
        TSTA
        BMI     face_add_negative
        ADDD    <plane_dot
        STD     <plane_dot
        BCC     face_term_done
        INC     <plane_dot_hi
        RTS
face_add_negative:
        ADDD    <plane_dot
        STD     <plane_dot
        BCS     face_term_done
        DEC     <plane_dot_hi
face_term_done:
        RTS
face_unit_add:
        TFR     U,D
        BRA     face_add
face_unit_subtract:
        TFR     U,D
        COMA
        COMB
        ADDD    #1
        BRA     face_add

render_edge:
        LDX     <edge_ptr
        LEAY    4,X
        STY     <edge_ptr
        LDU     #face_flags
        LDB     2,X
        LDA     B,U
        LDB     3,X
        ORA     B,U
        BEQ     edge_next
        ; Mesh indices are byte offsets. ABX zero-extends B, unlike B,X.
        LDU     #screen_vertices
        LDB     ,X
        PSHS    X
        TFR     U,X
        ABX
        TFR     X,Y
        LDX     ,S++
        LDB     1,X
        TFR     U,X
        ABX
        TFR     X,U
        JSR     draw_projected_edge
edge_next:
        DEC     <edge_count
        BNE     render_edge
render_object_done:
        RTS

        INCLUDE "combat.asm"


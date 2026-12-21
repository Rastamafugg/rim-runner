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
        LDD     ,X++
        STD     ,U++
        CMPU    #objects+N_OBJECTS*OBJ_SIZE
        BLO     scene_init_objects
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
        ADDD    ,U
        STD     ,U++
        LEAX    3,X
        CMPU    #ship_pos+6
        BLO     move_axis

        ; Animate the two rigid bodies about different local axes.
        LDD     #COBRA_COS
        STD     <rot_cos
        LDD     #COBRA_SIN
        STD     <rot_sin
        LDX     #objects+2
        LDY     #objects+14
        JSR     rotate_rows
        LDD     #STATION_COS
        STD     <rot_cos
        LDD     #STATION_SIN
        STD     <rot_sin
        LDX     #objects+OBJ_SIZE+8
        LDY     #objects+OBJ_SIZE+14
        JSR     rotate_rows
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPA    #COBRA_REPAIR
        BNE     update_station_repair
        LDX     #objects+2
        JSR     repair_basis
        BRA     laser_update
update_station_repair:
        CMPA    #STATION_REPAIR
        BNE     laser_update
        LDX     #objects+OBJ_SIZE+2
        JSR     repair_basis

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
        JMP     laser_sound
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
        LDA     \1,X
        CLRB
        SUBD    <ship_pos+\2
        ADDD    #15             ; subtract the Q8.8 position truncated to Q4
        BSR     shift_q4
        STD     \2,Y
        ENDM

; Convert a world position at X to signed Q4 at Y, wrapping each axis.
relative_vector:
        relative_axis 0,0
        relative_axis 1,2
        relative_axis 2,4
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

; Calculate camera centers once for depth sorting and the scanner.
scene_render:
        CLR     <target_lock
        JSR     render_stars
        LDX     #world_centers
        LDU     #object_centers
        LDY     #object_relative
center_loop:
        JSR     relative_vector
        LEAX    3,X
        PSHS    X
        LDX     #camera_matrix
        JSR     transform_q4_words
        PULS    X
        LEAY    6,Y
        LEAU    6,U
        CMPU    #object_centers+N_OBJECTS*6
        BLO     center_loop
        LDA     #0
        LDB     #1
        LDX     object_centers+4
        CMPX    object_centers+10
        BGE     object_draw_order
        EXG     A,B
object_draw_order:
        STD     object_order
        LDA     object_order
        BSR     render_object
        LDA     object_order+1
        BSR     render_object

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

; Promote a Q4 camera vector at U to the projector's Q5 input.
promote_project_vec:
        ASL     1,U
        ROL     ,U
        ASL     3,U
        ROL     2,U
        ASL     5,U
        ROL     4,U
        RTS

render_object:
        STA     <object_index
        LDB     #OBJ_SIZE
        MUL
        LDX     #objects
        ABX
        STX     <object_ptr
        LDD     ,X
        STD     <mesh_ptr
        LDA     <object_index
        LDB     #6
        MUL
        LDX     #object_centers
        ABX
        STX     <center_ptr
        ; Mesh radii are below 36 units. Skip wholly behind the near plane.
        LDD     4,X
        CMPD    #(NEAR_Z-36)*16
        LBLT    render_object_done

        LDD     ,X
        STD     <project_vec
        LDD     2,X
        STD     <project_vec+2
        LDD     4,X
        STD     <project_vec+4
        LDU     #project_vec
        BSR     promote_project_vec
        JSR     project_point
        BCS     object_prepare
        LDD     <project_xy
        SUBD    #CX-9
        CMPD    #18
        BHI     object_prepare
        LDD     <project_xy+2
        SUBD    #CY-9
        CMPD    #18
        BHI     object_prepare
        INC     <target_lock

object_prepare:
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
        JSR     project_point
        LDX     <vertex_dst
        BCS     vertex_invalid
        LDD     <project_xy
        STD     ,X
        LDD     <project_xy+2
        STD     2,X
        CMPD    #VIEW_H-1
        BHI     vertex_clipped
        LDD     ,X
        CMPD    #255
        BHI     vertex_clipped
        LDA     #1
        BRA     vertex_store
vertex_clipped:
        LDA     #2              ; valid depth, viewport clipping required
vertex_store:
        STA     4,X
        BRA     vertex_next
vertex_invalid:
        CLR     4,X
vertex_next:
        LEAX    5,X
        STX     <vertex_dst
        DEC     <vertex_count
        BNE     render_vertex

        ; Outward plane n dot p = d. The eye is at -world_camera in
        ; mesh coordinates, so the near side has n dot world_camera + d < 0.
        LDX     <vertex_ptr
        LDY     #face_flags
render_face:
        LDD     3,X
        STD     <plane_dot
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
        TST     <plane_dot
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
        ADDD    <plane_dot
        STD     <plane_dot
face_term_done:
        RTS
face_unit_add:
        TFR     U,D
        BRA     face_add
face_unit_subtract:
        STU     <dot_sum
        LDD     <plane_dot
        SUBD    <dot_sum
        STD     <plane_dot
        RTS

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
        LDU     #screen_vertices
        LDB     ,X
        LEAY    B,U
        LDB     1,X
        LEAU    B,U
        LDA     4,Y
        BEQ     edge_next
        TST     4,U
        BEQ     edge_next
        ORA     4,U
        CMPA    #1              ; both endpoints in the viewport
        BNE     edge_clip
        LDA     1,Y
        LDB     3,Y
        STD     <draw_x1
        LDA     1,U
        LDB     3,U
        STD     <draw_x2
        JSR     draw_line
        BRA     edge_next
edge_clip:
        LDD     ,Y
        STD     <clip_p0
        LDD     2,Y
        STD     <clip_p0+2
        LDD     ,U
        STD     <clip_p1
        LDD     2,U
        STD     <clip_p1+2
        JSR     clip_draw_line
edge_next:
        DEC     <edge_count
        BNE     render_edge
render_object_done:
        RTS


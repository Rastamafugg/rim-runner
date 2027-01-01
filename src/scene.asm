        IF COLD_PASS
scene_init:
        IF TARGET_COCO3
        JSR     rcs_reset
        CLR     PART_CACHE_0
        CLR     PART_CACHE_1
        CLR     PART_CACHE_2
        CLR     part_capture
        CLR     part_capture+1
        LDX     #OBJ_SPIN
        LDY     #formation_cache
        JSR     clear_track2_range
        LDX     #ai_alert
        LDY     #ai_alert+N_OBJECTS
        JSR     clear_track2_range
        ENDC
        LDX     #identity_matrix
        LDY     #camera_matrix
        LDB     #MAT_SIZE
        JSR     copy_bytes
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
        LDD     disk_hull_desc
        STD     objects+OBJ_HULL
scene_init_heading:
        LDX     objects+OBJ_HULL
        LDA     HULL_HP,X
        STA     objects+OBJ_HP
        LDX     objects+2*OBJ_SIZE+OBJ_HULL
        LDA     HULL_HP,X
        STA     objects+2*OBJ_SIZE+OBJ_HP
        LDX     #objects+OBJ_MATRIX
        JSR     reverse_heading
        LDX     #objects+2*OBJ_SIZE+OBJ_MATRIX
        JSR     reverse_heading
        JSR     clear_bolts
        JSR     init_dust
        CLR     impact_frames
        CLR     impulse_frames
        CLR     dock_frames
        CLR     <roll_rate
        CLR     <pitch_rate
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
        LDX     #system_pos
        LDD     #0
        STD     ,X
        STD     2,X
        STD     4,X
        STD     6,X
        STA     8,X
        JSR     place_celestials
        JSR     scenario_init
        JMP     sync_view_mode

; Three rotations plus three independent local translations. Elapsed
; simulation time is one fixed step per published frame.
        ENDC
        IF HOT_PASS
clear_bolts:
        LDX     #bolts+BOLT_TTL
clear_bolt:
        CLR     ,X
        LEAX    BOLT_SIZE,X
        CMPX    #bolts_end
        BLO     clear_bolt
        RTS

scene_update:
        TST     scenario_v2_loaded
        BEQ     scene_update_timers
        JSR     EVENT_RUNNER_BASE
scene_update_timers:
        TST     impact_frames
        BEQ     scene_impulse_timer
        DEC     impact_frames
scene_impulse_timer:
        TST     impulse_frames
        BEQ     scene_dock_timer
        DEC     impulse_frames
scene_dock_timer:
        TST     dock_frames
        BEQ     scene_update_hull
        DEC     dock_frames
scene_update_hull:
        TST     <hull_breach
        BEQ     scene_fly
        DEC     <hull_breach
        BEQ     scene_restart
        RTS
scene_restart:
        JSR     scene_init
scene_fly:
        INC     <flight_step
        TST     god_mode
        LBNE    god_update
        LDA     <keys
        ANDA    #PITCH_UP+PITCH_DOWN
        LDB     #MAX_TURN_RATE
        LDX     #pitch_rate
        BSR     update_turn_rate
        BEQ     update_roll_keys
        LDX     #camera_matrix+6
        LDY     #camera_matrix+12
        LBSR    rotate_camera_rate
update_roll_keys:
        LDB     #MAX_TURN_RATE
        TST     <easy_mode
        BEQ     update_roll_rate
        LDA     engine_key_latch
        BITA    #FINE_ROLL_KEY
        BEQ     update_roll_rate
        LDB     #STATION_ROLL_RATE
update_roll_rate:
        LDA     <keys
        ANDA    #ROLL_LEFT+ROLL_RIGHT
        LSRA
        LSRA
        LDX     #roll_rate
        BSR     update_turn_rate
        BEQ     update_yaw_keys
        LDX     #camera_matrix
        LDY     #camera_matrix+6
        LBSR    rotate_camera_rate
update_yaw_keys:
        LDA     <keys_extra
        ANDA    #YAW_LEFT+YAW_RIGHT
        LDB     #MAX_TURN_RATE
        CMPA    #YAW_RIGHT
        BEQ     update_yaw
        NEGB
        CMPA    #YAW_LEFT
        BNE     update_repair
update_yaw:
        TFR     B,A
        LDX     #camera_matrix
        LDY     #camera_matrix+12
        LBSR    rotate_camera_rate
        BRA     update_repair

; A holds the direction bits normalized to 1 and 2. B is the cap.
; Approach the signed target by one step, including when the cap drops.
update_turn_rate:
        CMPA    #1
        BEQ     turn_ramp
        CMPA    #2
        BEQ     turn_negative
        CLRB
        LDA     #TURN_DAMP_MASK
        BITA    <flight_step
        BRA     turn_tick
turn_negative:
        NEGB
turn_ramp:
        LDA     <flight_step
        COMA                    ; held input ramps on odd steps
        BITA    #TURN_RAMP_MASK
turn_tick:
        BNE     turn_skip
        LDA     ,X
        PSHS    B
        CMPA    ,S+
        BEQ     turn_skip
        BGT     turn_decrement
        INCA
        BRA     turn_store
turn_decrement:
        DECA
turn_store:
        STA     ,X
        RTS
turn_skip:
        LDA     ,X
        RTS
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
        IF TARGET_COCO3
        TST     rcs_mode
        LBNE    update_translation
        ENDC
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
        IF TARGET_COCO3
        TST     rcs_mode
        LBNE    rcs_thrust
        ENDC
        LDA     <throttle
        STA     <move_input+2
        STA     dust_velocity+2
        LDD     <move_input
        STD     dust_velocity
update_move_basis:
        LDA     <camera_dirty
        BPL     move_setup
        LBSR    refresh_camera_q7
move_setup:
        LDX     #transpose
        LDY     #move_input
        LDU     #ship_pos
move_axis:
        JSR     dot3
        ASRA
        RORB
        IF TARGET_COCO3
        JSR     rcs_coupled_axis
        ENDC
        CMPU    #ship_pos+2
        BNE     move_store
        TST     god_mode
        BEQ     move_store
        ADDA    god_elevation
move_store:
        STD     <ship_vel-ship_pos,U
        ADDD    ,U
        STD     ,U++
        LEAX    3,X
        CMPU    #ship_pos+6
        BLO     move_axis

translation_done:
        IF TARGET_COCO3
        TST     rcs_blend
        BEQ     translation_advance
        DEC     rcs_blend
translation_advance:
        ENDC
        JSR     advance_system_pos
        TST     god_mode
        BEQ     update_pilot_physics
        JSR     god_limit_position
        CLR     impulse_step
        JSR     update_arena
        BRA     update_view
update_pilot_physics:
        JSR     impulse_cruise
        JSR     update_arena
        JSR     update_collisions
update_view:
        JSR     update_centers
        LDA     dock_frames
        CMPA    #DOCK_FLASH_STEPS
        BEQ     laser_update_done
        JSR     update_combat
        TST     god_mode
        BNE     laser_update_done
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

refresh_camera_q7:
        IF TARGET_COCO3
        CLR     constellation_end
        ENDC
        LDA     <camera_dirty
        ANDA    #1
        STA     <camera_dirty
        LDX     #camera_matrix
        LDY     #camera_matrix_q7
        JSR     matrix_to_q7
        LDX     #camera_matrix_q7
        LDY     #transpose
        JSR     transpose3
        TST     god_mode
        BEQ     camera_q7_done
        ; Observer middle input moves on the horizontal plane. Its basis
        ; is the right row rotated 90 degrees about world up.
        LDD     ,X
        STA     7,Y
        LDA     2,X
        NEGA
        STA     1,Y
        CLR     4,Y
camera_q7_done:
        RTS

rotate_camera_rate:
        JSR     set_turn_rate
        LDA     #$81            ; refresh Q7 now and repair Q14 at its slot
        STA     <camera_dirty
        JMP     rotate_rows

; Load an exact pair for the signed rate in A, preserving both row pointers.
set_turn_rate:
        PSHS    A,X
        TSTA
        BPL     turn_rate_index
        NEGA
turn_rate_index:
        ASLA
        ASLA
        LDX     #turn_rates
        LEAX    A,X
        LDD     ,X
        STD     <rot_cos
        LDD     2,X
        TST     ,S
        BPL     turn_rate_sine
        JSR     negate_word
turn_rate_sine:
        STD     <rot_sin
        PULS    A,X,PC

; Q1.14 sin = rate/128, cos rounded from sqrt(1 - sin^2).
turn_rates:
        FDB     16384,0
        FDB     16383,128
        FDB     STATION_ROLL_COS,STATION_ROLL_SIN
        FDB     16379,384
        FDB     16376,512
        FDB     16371,640
        FDB     16366,768
        FDB     16359,896
        FDB     CAMERA_COS,CAMERA_SIN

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
        CLR     constellation_mode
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
        TST     constellation_mode
        BNE     render_constellation
        LDX     <loop_ptr
        LDD     ,X++
        SUBA    <star_origin
        SUBB    <star_origin+1
        STD     <star_relative
        LDA     ,X+
        SUBA    <star_origin+2
        STA     <star_relative+2
        LDY     #star_relative
        BRA     star_rotate
render_constellation:
        LDY     <loop_ptr
        LEAX    3,Y
star_rotate:
        STX     <loop_ptr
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
        JSR     project_view_y
        CMPD    <view_limit
        BHS     star_next
        LDA     <project_xy+1
        IF TARGET_COCO3
        TST     constellation_mode
        BEQ     star_draw
        LDX     constellation_end
        STD     ,X++
        STX     constellation_end
star_draw:
        ENDC
        JSR     draw_pixel
star_next:
        DEC     <loop_count
        BNE     render_star
        TST     <lod_level
        BEQ     stars_done
        TST     constellation_mode
        BNE     stars_done
        IF TARGET_COCO3
        TST     constellation_end
        BNE     constellation_replay
        LDX     #constellation_cache
        STX     constellation_end
        ENDC
        INC     constellation_mode
        LDX     #constellation_world
        STX     <loop_ptr
        LDA     #24
        STA     <loop_count
        LDD     #0
        STD     <star_correction
        STD     <star_correction+2
        STD     <star_correction+4
        LBRA    render_star
stars_done:
        RTS

        IF TARGET_COCO3
; The constellation has no parallax. Screen coordinates are valid until
; the Q7 camera or viewport changes. Use the normal pixel/undo writer.
constellation_replay:
        LDX     #constellation_cache
constellation_replay_next:
        CMPX    constellation_end
        BEQ     stars_done
        LDD     ,X++
        PSHS    X
        JSR     draw_pixel
        PULS    X
        BRA     constellation_replay_next
        ENDC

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

; Render against a signed arena position. The observer can move beyond the
; signed Q8.8 sector, so include the high byte of its Q16.8 camera position.
; Physics and starfield callers retain their wrapping sector deltas.
render_relative:
        PSHS    U,X,Y
        TFR     Y,U
        LDY     #ship_pos
render_relative_axis:
        LDB     ,X
        SEX
        PSHS    A
        LDD     ,X++
        SUBD    ,Y++
        PSHS    D
        LDA     2,S
        SBCA    god_pages-ship_pos-2,Y
        ASLA
        ASLA
        ASLA
        ASLA
        STA     2,S
        PULS    D
        LBSR    shift_q4
        ANDA    #$0F
        ORA     ,S+
        STD     ,U++
        CMPY    #ship_pos+6
        BLO     render_relative_axis
        PULS    U,X,Y,PC

; Cache world-relative and camera-relative positions for this frame.
update_centers:
        ; The stock CoCo has no fast 16-bit multiply. Skip the exact
        ; identity product while the camera is aligned to world axes.
        CLR     camera_identity
        LDX     #camera_matrix
        LDY     #identity_matrix
center_check_identity:
        LDD     ,X++
        CMPD    ,Y++
        BNE     center_check_done
        CMPX    #camera_matrix+MAT_SIZE
        BLO     center_check_identity
        INC     camera_identity
center_check_done:
        LDX     #ship_pos
        LDY     #god_pages
        LDU     #system_pos
center_camera_page:
        LDB     ,X++
        SEX
        TST     god_mode
        BEQ     center_store_page
        LDA     ,U
center_store_page:
        STA     ,Y++
        LEAU    3,U
        CMPX    #ship_pos+6
        BLO     center_camera_page
        LDX     #objects+OBJ_POS
        LDU     #object_centers
        LDY     #object_relative
center_loop:
        BSR     render_relative
        LEAX    OBJ_SIZE,X
        TST     camera_identity
        BEQ     center_rotate
        LDD     ,Y
        STD     ,U
        LDD     2,Y
        STD     2,U
        LDD     4,Y
        STD     4,U
        BRA     center_advance
center_rotate:
        PSHS    X
        LDX     #camera_matrix
        JSR     transform_q4_words
        PULS    X
center_advance:
        LEAY    6,Y
        LEAU    6,U
        CMPU    #object_centers+N_OBJECTS*6
        BLO     center_loop
        RTS

; Three compare-and-swaps produce a stable far-to-near order.
scene_render:
        IF TARGET_COCO3
        CLR     formation_valid
        CLR     formation_valid+1
        CLR     formation_valid+2
        LDA     #COLOR_WHITE
        STA     <draw_color
        ENDC
        CLR     <near_clip_count
        JSR     render_stars
        JSR     render_dust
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

        CLR     frustum_inside
        JSR     render_bolts
        TST     god_mode
        BEQ     scene_pilot_feedback
        TST     scenario_result
        LBNE    render_flight_feedback
        RTS
scene_pilot_feedback:
        IF TARGET_COCO3
        LDA     #COLOR_WHITE
        STA     <draw_color
        ENDC
        JSR     render_flight_feedback
        JSR     render_combat_flash
        LDA     <laser_timer
        CMPA    #4
        BLO     scene_done
        LDD     #3*256+(VIEW_H-3)
        STD     <draw_x1
        LDD     #CX*256+CY
        STD     <draw_x2
        JSR     clip_packed_line
        LDD     #252*256+(VIEW_H-3)
        STD     <draw_x1
        LDD     #CX*256+CY
        STD     <draw_x2
        JMP     clip_packed_line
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
        IF TARGET_COCO3
        CLR     part_base
        CLR     part_base+1
        ENDC
        CLR     frustum_inside
        STA     <object_index
        LDB     #OBJ_SIZE
        MUL
        LDX     #objects
        ABX
        STX     <object_ptr
        LDA     OBJ_FLAGS,X
        BITA    #RESPAWNING+POSSESSED+EMPTY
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
        IF TARGET_COCO3
        LDB     #COLOR_CYAN
        BITA    #STATION
        BNE     object_color
        LDA     OBJ_SIDE,Y
        CMPA    #SIDE_HOSTILE
        BNE     object_color
        LDB     #COLOR_ORANGE
object_color:
        STB     <draw_color
        TFR     Y,U
        JSR     rrm3_object_row
        BCC     object_single
        JMP     rrm3_render
object_single:
        LDX     <center_ptr
        ENDC
render_part_bounds:
        LDD     4,X
        CMPD    #(NEAR_Z-33)*16
        LBLT    render_object_done
        CMPD    #LOD_LIMIT_Z*16
        LBGT    render_object_done
        CMPD    #64*16
        BLT     hull_near_bounds
        ; Test a conservative screen-space envelope before doing mesh work.
        ; At any viewport edge, |f*dx - slope*f*dz| <= 228*33. Divide
        ; by center depth, rounding the radius upward by depth bucket.
        ; This bounds any visible point and any crossing of the rectangle.
        LDB     #128
hull_bound_radius:
        CMPA    #8
        BLO     hull_bound_project
        LSRA
        LSRB
        BRA     hull_bound_radius
hull_bound_project:
        STB     <bolt_span+1
        CLR     <bolt_span
        LBSR    project_center
        LBCS    render_object_done
        INC     frustum_inside
        LDX     #view_left
        LDD     <project_xy
        LBSR    hull_bound_axis
        LBCS    render_object_done
        LDD     <project_xy+2
        LBSR    hull_bound_axis
        LBCS    render_object_done
        BRA     hull_lod
hull_near_axis:
        ADDD    #160*16
        CMPD    #320*16
        RTS

hull_near_bounds:
        ; A hull nearer than 64 cannot meet any viewport ray beyond
        ; +/-160 world units, including the full mesh extent.
        LDD     ,X
        BSR     hull_near_axis
        LBHI    render_object_done
        LDD     2,X
        BSR     hull_near_axis
        LBHI    render_object_done
hull_lod:
        LDX     <center_ptr
        LDA     #1
        STA     mesh_has_detail
        LDD     4,X
        CMPD    #NEAR_Z*16
        BLT     render_mesh
        LBSR    projected_hull_radius
        CMPD    #LOD_HULL_RADIUS
        LBLO    render_hull_marker
        CMPD    #LOD_DETAIL_RADIUS
        BHS     render_mesh
        CLR     mesh_has_detail
render_mesh:
        IF TARGET_COCO3
        LDD     part_base
        LBNE    rrm3_mesh_basis
        ENDC
        LDA     <object_index
        LDB     #6
        MUL
        LDY     #object_relative
        LEAY    B,Y
        LDX     <object_ptr
        LEAX    OBJ_MATRIX,X
        STX     <model_basis
mesh_eye_transform:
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

        LDX     <mesh_ptr
        CMPX    #$C000
        BHS     mesh_format_ready
        LDA     disk_detail_format
        ANDA    mesh_has_detail
        STA     mesh_has_detail
mesh_format_ready:
        LDA     ,X+
        STA     <vertex_count
        LDA     ,X+
        STA     <face_count
        LDA     ,X+
        STA     <edge_count
        STX     <vertex_ptr
        ; Outward plane n dot p = d. The eye is at -world_camera in
        ; mesh coordinates, so the near side has n dot world_camera + d < 0.
        LDA     <vertex_count
        LDB     #3
        MUL
        LDX     <vertex_ptr
        ABX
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
        BEQ     face_y
        LDU     <world_camera
        LBSR    face_term
face_y:
        LDA     1,X
        BEQ     face_z
        LDU     <world_camera+2
        LBSR    face_term
face_z:
        LDA     2,X
        BEQ     face_visible
        LDU     <world_camera+4
        LBSR    face_term
face_visible:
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
        LDY     #screen_vertices+VERT_STATUS
vertex_clear:
        CLR     ,Y
        LEAY    VERT_SIZE,Y
        CMPY    #face_flags+VERT_STATUS
        BLO     vertex_clear
        LDY     #visible_edges
        STY     visible_end
        LBSR    mesh_edges_begin
mark_edge:
        LBSR    edge_visible
        BEQ     mark_next
cache_visible_edge:
        LDY     visible_end
        LDD     ,X
        STD     ,Y++
        STY     visible_end
        TFR     A,B
        LDY     #screen_vertices+VERT_STATUS
        CLRA
        LEAU    D,Y
        LDA     #-1
        STA     ,U
        LDB     1,X
        CLRA
        LEAU    D,Y
        LDA     #-1
        STA     ,U
mark_next:
        LBSR    mesh_edge_advance
        BNE     mark_edge

        ; Each camera row dots the world-space right, up and forward rows.
        ; This composes camera_matrix * OBJ_MATRIX transpose.
        IF TARGET_COCO3
        LDD     part_base
        LBNE    rrm3_mesh_camera
        JSR     formation_compose
        BRA     compose_done
compose_object:
        ENDC
        TST     camera_identity
        BEQ     compose_general
        LDX     <model_basis
        LDY     #combined_matrix
        JSR     transpose_words
        IF TARGET_COCO3
        RTS
        ELSE
        BRA     compose_done
        ENDC
compose_general:
        LDY     #camera_matrix
        LDU     #combined_matrix
compose_row:
        LDX     <model_basis
        JSR     dot_q14
        STD     ,U++
        LEAX    6,X
        JSR     dot_q14
        STD     ,U++
        LEAX    6,X
        JSR     dot_q14
        STD     ,U++
        LEAY    6,Y
        CMPU    #combined_matrix+MAT_SIZE
        BLO     compose_row
        IF TARGET_COCO3
        RTS
        ENDC

compose_done:
        LDX     <center_ptr
        LDD     4,X
        CMPD    #HULL_SCALE_Z*16
        BLT     mesh_center_near
        ; Halve the vertex transform and use the Q4 center as a scaled
        ; Q5 vector, keeping the entire distant frustum in signed words.
        LDY     #combined_matrix
mesh_scale_basis:
        ASR     ,Y
        ROR     1,Y
        LEAY    2,Y
        CMPY    #combined_matrix+MAT_SIZE
        BLO     mesh_scale_basis
        LBSR    load_project_center_q4
        BRA     mesh_center_ready
mesh_center_near:
        JSR     load_project_center
mesh_center_ready:
        LDD     <project_vec
        STD     <world_camera
        LDD     <project_vec+2
        STD     <world_camera+2
        LDD     <project_vec+4
        STD     <world_camera+4
        LDU     #screen_vertices
render_vertex:
        LDY     <vertex_ptr
        LEAX    3,Y
        STX     <vertex_ptr
        TST     VERT_STATUS,U
        BEQ     vertex_next
        LDX     #combined_matrix
        ; Store the endpoints for near clipping as each camera row is evaluated.
        LBSR    mesh_dot_q5
        ADDD    <world_camera
        STD     <project_vec
        STD     VERT_CAM,U
        LEAX    6,X
        LBSR    mesh_dot_q5
        ADDD    <world_camera+2
        STD     <project_vec+2
        STD     VERT_CAM+2,U
        LEAX    6,X
        LBSR    mesh_dot_q5
        ADDD    <world_camera+4
        STD     <project_vec+4
        STD     VERT_CAM+4,U
        JSR     project_vertex
vertex_next:
        LEAU    VERT_SIZE,U
        DEC     <vertex_count
        BNE     render_vertex

        LBRA    render_mesh_edges

hull_bound_axis:
        SUBD    <bolt_span
        BSR     hull_bound_compare
        CMPA    #2
        BEQ     hull_bound_outside
        PSHS    A
        LDD     <plane_dot
        ADDD    <bolt_span
        ADDD    <bolt_span
        BSR     hull_bound_compare
        LEAX    2,X
        CMPA    #1
        BEQ     hull_bound_pop
        ORA     ,S+
        BEQ     hull_bound_pass
        CLR     frustum_inside
hull_bound_pass:
        ANDCC   #$FE
        RTS
hull_bound_pop:
        LEAS    1,S
hull_bound_outside:
        ORCC    #1
        RTS

hull_bound_compare:
        STD     <plane_dot
        TSTA
        BMI     hull_bound_low
        BNE     hull_bound_high
        CMPB    ,X
        BLO     hull_bound_low
        CMPB    1,X
        BHI     hull_bound_high
        RTS
hull_bound_low:
        LDA     #1
        RTS
hull_bound_high:
        LDA     #2
        RTS

mesh_edges_begin:
        LDA     #4
        STA     mesh_edge_step
        LDA     <edge_count
        STA     mesh_edge_left
        LDX     <edge_ptr
        RTS

mesh_edge_advance:
        LDB     mesh_edge_step
        ABX
        DEC     mesh_edge_left
        BNE     mesh_edges_done
        CMPB    #4
        BNE     mesh_no_edges
        TST     mesh_has_detail
        BEQ     mesh_edges_done
        LDA     #3
        STA     mesh_edge_step
        LDA     ,X+
        STA     mesh_edge_left
mesh_edges_done:
        RTS
mesh_no_edges:
        CLRA
        RTS

edge_visible:
        LDU     #face_flags
        LDB     2,X
        CMPB    #$FF
        BEQ     edge_always
        LDA     B,U
        LDB     mesh_edge_step
        CMPB    #4
        BNE     edge_detail_flag
        LDB     3,X
        ORA     B,U
        RTS
edge_always:
        LDA     #1
edge_detail_flag:
        TSTA
        RTS

face_term:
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

render_mesh_edges:
        LDX     #visible_edges
render_edge:
        CMPX    visible_end
        BEQ     render_object_done
        ; These projected vertex offsets are unsigned, including slots 12 through 23.
        LDB     ,X+
        CLRA
        LDY     #screen_vertices
        LEAY    D,Y
        LDB     ,X+
        LDU     #screen_vertices
        LEAU    D,U
        PSHS    X
        TST     frustum_inside
        BEQ     render_clipped_edge
        JSR     draw_inside_edge
        BRA     render_next_edge
render_clipped_edge:
        JSR     draw_projected_edge
render_next_edge:
        PULS    X
        BRA     render_edge
render_object_done:
        RTS

; Project the exact center. At long range Q4 is already a scaled Q5
; vector, and retains the full horizontal field of view in signed words.
project_center:
        BSR     load_scaled_center
        BCC     project_center_ready
        RTS
project_center_ready:
        JMP     project_point

load_scaled_center:
        LDD     4,X
        CMPD    #LOD_LIMIT_Z*16
        BGT     marker_outside
        CMPD    #256*16
        BLO     project_center_near
load_project_center_q4:
        LDD     ,X
        STD     <project_vec
        LDD     2,X
        STD     <project_vec+2
        LDD     4,X
        STD     <project_vec+4
center_loaded:
        ANDCC   #$FE
        RTS
project_center_near:
        LDD     ,X
        ADDD    #512*16
        CMPD    #1024*16
        BHS     marker_outside
        LDD     2,X
        ADDD    #512*16
        CMPD    #1024*16
        BHS     marker_outside
        LBSR    load_project_center
        BRA     center_loaded

marker_outside:
        ORCC    #1
        RTS

; Normalize the center reciprocal to an 8-bit mantissa so one MUL
; gives the projected radius. Y counts the binary places in the product.
projected_hull_radius:
        LDY     #4              ; Q12 reciprocal reduced to its top byte
        ASLB
        ROLA
hull_radius_scale_depth:
        CMPD    #255*32
        BLO     hull_radius_lookup
        LSRA
        RORB
        ADCB    #0
        ADCA    #0
        LEAY    1,Y
        BRA     hull_radius_scale_depth
hull_radius_lookup:
        LBSR    project_inverse_depth
        STD     <project_recip
hull_radius_normalize:
        TSTA
        BMI     hull_radius_multiply
        ASLB
        ROLA
        LEAY    1,Y
        BRA     hull_radius_normalize
hull_radius_multiply:
        ; Round the mantissa, saturating if it would round up to 256.
        ASLB
        ADCA    #0
        BCC     hull_radius_rounded
        DECA
hull_radius_rounded:
        LDX     <object_ptr
        LDX     OBJ_HULL,X
        LDB     HULL_RADIUS,X
        MUL
hull_radius_pixels:
        LSRA
        RORB
        LEAY    -1,Y
        BNE     hull_radius_pixels
        RTS

render_hull_marker:
        IF TARGET_COCO3
        JSR     rrm3_uncached_marker
        ENDC
        PSHS    B
        LDX     <center_ptr
        BSR     load_scaled_center
        BCS     marker_discard_radius
        LBSR    project_scaled_xy
marker_discard_radius:
        PULS    B
        BCS     marker_done
        CMPB    #LOD_MARKER_RADIUS
        BLO     marker_center
        LDU     <object_ptr
        LDA     OBJ_FLAGS,U
        BITA    #STATION
        BNE     marker_diamond
        LDX     OBJ_HULL,U
        LDA     HULL_RADIUS,X
        CMPA    #20
        BHS     marker_diamond
        BSR     marker_center
marker_diamond:
        LDD     <project_xy+2
        SUBD    #1
        BSR     marker_y
        LDD     <project_xy+2
        ADDD    #1
        BSR     marker_y
        LDD     <project_xy
        SUBD    #1
        STD     <project_xy
        BSR     marker_center
        LDD     <project_xy
        ADDD    #2
        STD     <project_xy
marker_center:
        LDD     <project_xy+2
marker_y:
        CMPD    <view_limit
        BHS     marker_done
        LDA     <project_xy
        BNE     marker_done
        LDA     <project_xy+1
        JMP     draw_pixel
marker_done:
        RTS

        INCLUDE "combat.asm"

        ENDC
        IF COLD_PASS
; Foreground grains are local Q6.2 coordinates. Their displacement is the
; inverse of the pilot's quarter-unit translation. Impulse accelerates
; the same nearby grains and draws each as a short dash.
init_dust:
        LDX     #dust_seeds
        LDU     #dust_particles
dust_init_particle:
        LDD     ,X++
        STD     ,U++
        LDA     ,X+
        STA     ,U+
        CMPU    #dust_particles+DUST_COUNT*DUST_SIZE
        BLO     dust_init_particle
        RTS

render_dust:
        CLR     <spark_age
        LDA     impulse_frames
        BEQ     dust_combat
        LDA     impulse_status
        CMPA    #3
        BNE     dust_combat
        LDA     #30
        STA     <spark_age
        BRA     dust_start
dust_combat:
        LDA     dust_velocity+2
        ORA     dust_velocity+1
        ORA     dust_velocity
        LBEQ    dust_done
dust_start:
        LDU     #dust_particles
        LDX     #dust_seeds
dust_particle:
        PSHS    X,U
        LDA     ,U
        SUBA    dust_velocity
        LBVS    dust_recycle
        STA     ,U
        LDA     1,U
        SUBA    dust_velocity+1
        LBVS    dust_recycle
        STA     1,U
        CLRA
        LDB     2,U
        STD     <rot_x
        LDB     <spark_age
        BNE     dust_depth_step
        LDB     dust_velocity+2
dust_depth_step:
        SEX
        STD     <bolt_span
        LDD     <rot_x
        SUBD    <bolt_span
        CMPD    #48
        BLO     dust_recycle
        CMPD    #255
        BHI     dust_recycle
        STB     2,U
        ADDD    #2
        LSRA
        RORB
        LSRA
        RORB
        LDX     #reciprocal_z
        ABX
        ABX
        LDD     ,X
        STD     <project_recip
        LDB     ,U
        SEX
        JSR     dust_q5
        JSR     project_component
        ADDD    #CX
        CMPD    #255
        BHI     dust_recycle
        STB     <project_xy+1
        LDB     1,U
        SEX
        JSR     dust_q5
        JSR     project_component
        JSR     project_view_y
        CMPD    <view_limit
        BHS     dust_recycle
        LDA     <project_xy+1
        TST     <spark_age
        BEQ     dust_pixel
        CMPA    #8
        BLO     dust_pixel
        CMPA    #247
        BHI     dust_pixel
        CMPB    #5
        BLO     dust_pixel
        ADDB    #5
        CMPB    <view_h
        BHS     dust_edge_pixel
        SUBB    #5
        STD     <draw_x1
        SUBA    #CX
        ASRA
        ASRA
        ASRA
        ASRA
        ADDA    <draw_x1
        PSHS    A
        TFR     B,A
        SUBA    <view_cy
        ASRA
        ASRA
        ASRA
        ASRA
        ADDA    <draw_y1
        TFR     A,B
        PULS    A
        STD     <draw_x2
        JSR     clip_packed_line
        BRA     dust_next
dust_edge_pixel:
        SUBB    #5
dust_pixel:
        JSR     draw_pixel
        BRA     dust_next
dust_recycle:
        LDX     ,S
        LDD     ,X
        TST     <spark_age
        BNE     dust_far
        TST     dust_velocity+2
        BMI     dust_near
dust_far:
        STD     ,U
        LDA     2,X
        ORA     #$C0
        BRA     dust_reset
dust_near:
        ASRA
        ASRB
        STD     ,U
        LDA     2,X
        ANDA    #$0F
        ADDA    #48
dust_reset:
        STA     2,U
dust_next:
        PULS    X,U
        LEAX    3,X
        LEAU    DUST_SIZE,U
        CMPU    #dust_particles+DUST_COUNT*DUST_SIZE
        LBLO    dust_particle
dust_done:
        RTS

dust_q5:
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        RTS

dust_seeds:
        FCB     -35,11,56,24,-29,80,46,9,98,-88,-29,121
        FCB     83,53,153,-49,69,183,25,-89,212,-121,-52,248

render_flight_feedback:
        LDB     scenario_result
        BNE     render_status_lines
        LDA     dock_frames
        BEQ     render_impact_feedback
        LDB     #4
render_status_lines:
        LDX     #dock_flash_lines
        JSR     draw_feedback_lines
render_impact_feedback:
        LDA     impact_frames
        BEQ     render_impulse_feedback
        LDX     #impact_lines
        BITA    #1
        BEQ     impact_draw
        LEAX    16,X
impact_draw:
        LDB     #4
        JSR     draw_feedback_lines
render_impulse_feedback:
        LDA     impulse_frames
        BEQ     flight_feedback_done
        LDB     impulse_status
        CMPB    #3
        BEQ     flight_feedback_done
        LDX     #mass_lock_lines
        LDB     #2
        BRA     draw_feedback_lines
flight_feedback_done:
        RTS

draw_feedback_lines:
        PSHS    B
feedback_line:
        LDD     ,X++
        STD     <draw_x1
        LDD     ,X++
        STD     <draw_x2
        PSHS    X
        JSR     clip_packed_line
        PULS    X
        DEC     ,S
        BNE     feedback_line
        PULS    B,PC

impact_lines:
        FCB     4,4,24,17,251,4,231,17,4,139,24,126,251,139,231,126
        FCB     8,10,31,26,247,10,224,26,8,133,31,117,247,133,224,117
mass_lock_lines:
        FCB     CX-10,CY-10,CX+10,CY+10,CX+10,CY-10,CX-10,CY+10
dock_flash_lines:
        FCB     CX-17,CY-12,CX+17,CY-12,CX-17,CY+12,CX+17,CY+12
        FCB     CX-17,CY-12,CX-17,CY+12,CX+17,CY-12,CX+17,CY+12
        ENDC

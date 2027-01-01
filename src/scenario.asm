; Track 2, sector 1. Keep the validated sector for arena resets.
disk_read_scenario:
        LDD     #$0201
        LDX     #SCENARIO_BUFFER
        JSR     disk_read_sector
        BCS     scenario_done
        LDD     SCENARIO_BUFFER
        CMPD    #$5252
        BNE     scenario_done
        LDD     SCENARIO_BUFFER+2
        CMPD    #$534E
        BNE     scenario_done
        LDD     SCENARIO_BUFFER+4
        DECA
        CMPA    #1
        BHI     scenario_done
        BITB    #2
        BEQ     scenario_done
        TST     disk_desc_size
        BEQ     scenario_done
        LDX     #SCENARIO_BUFFER
        LDY     #254
        JSR     disk_checksum
        CMPD    ,X
        BNE     scenario_done
        LDA     SCENARIO_BUFFER+4
        LSRA
        BCS     scenario_enable
        LDA     #3
        STA     disk_mesh_left
        LDD     #$0202
        LDX     #EVENT_STAGE
        JSR     disk_read_run
        BCS     scenario_done
        LDX     #EVENT_STAGE
        LDY     #EVENT_RUNNER_END-EVENT_RUNNER_BASE-2
        JSR     disk_checksum
        EORA    #$45            ; distinguish overlay from unformatted sectors
        CMPD    ,X
        BNE     scenario_done
        LDA     #TARGET_COCO3
        JSR     EVENT_INSTALL
        INC     scenario_v2_loaded
scenario_enable:
        INC     scenario_active
scenario_done:
        RTS

scenario_init:
        IF TARGET_COCO3
        CLR     tactics_enabled
        ENDC
        LDD     #$FFFF
        STD     pilot_slot
        LDD     #SIDE_FRIENDLY
        STA     god_mode
        STA     god_space
        STB     player_side
        TST     scenario_active
        BEQ     scenario_done
        IF TARGET_COCO3
        LDA     SCENARIO_BUFFER+5
        ANDA    #SCENARIO_TACTICS
        STA     tactics_enabled
        ENDC
        TST     scenario_v2_loaded
        BEQ     scenario_camera
        JSR     EVENT_RESET
scenario_camera:
        LDX     #SCENARIO_BUFFER+8
        JSR     observer_place
        LDA     ,X
        STA     <throttle
        LDA     SCENARIO_BUFFER+7
        STA     player_side
        LDU     #objects
        LDX     #SCENARIO_BUFFER+16
scenario_slot:
        BSR     scenario_bind_slot
        LEAX    16,X
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     scenario_slot
        LDA     SCENARIO_BUFFER+5
        ANDA    #1
        STA     god_mode
        LBNE    god_frame_battlefield
        LDA     SCENARIO_BUFFER+6
        IF TARGET_COCO3
        LBSR    observer_slot
        ELSE
        BSR     observer_slot
        ENDC
        LBNE    scenario_done
        LBRA    observer_take

; X is a packed scenario slot record, U is the destination object.
scenario_bind_slot:
        LDA     #EMPTY
        STA     OBJ_FLAGS,U
        LDA     ,X
        IF TARGET_COCO3
        CMPA    disk_pack_count
        LBHS    scenario_next
        ELSE
        CMPA    #HULL_COUNT
        BHS     scenario_next
        ENDC
        PSHS    X
        IF TARGET_COCO3
        PSHS    A
        ENDC
        LDB     #6
        MUL
        LDX     #MESH_TABLE
        ABX
        LDD     2,X
        ADDD    #OVERLAY_BASE
        STD     ,U
        ADDD    4,X
        IF TARGET_COCO3
        ; Use the descriptor at the end of the selected record.
        PSHS    D
        LDA     2,S
        CMPA    #HULL_COUNT
        PULS    D
        BLO     scenario_legacy_descriptor
        SUBD    #HULL_EXT_SIZE-HULL_SIZE
scenario_legacy_descriptor:
        LEAS    1,S
        ENDC
        SUBD    #HULL_SIZE
        STD     OBJ_HULL,U
        TFR     D,Y
        IF TARGET_COCO3
        PSHS    Y
        JSR     arena_slot_index
        LDX     #ai_alert
        CLR     A,X
        LDX     #formation_leader
        ASLA
        LEAX    A,X
        CLR     ,X
        CLR     1,X
        LDX     #OBJ_SPIN
        LEAX    A,X
        CLR     ,X
        CLR     1,X
        PULS    Y
        ENDC
        LDX     ,S
        LDA     3,X
        BNE     scenario_hp
        LDA     HULL_HP,Y
scenario_hp:
        STA     OBJ_HP,U
        LDD     1,X
        STD     OBJ_SIDE,U
        CLRA
        TSTB
        BNE     scenario_flags
        INCA                    ; STATION
scenario_flags:
        STA     OBJ_FLAGS,U
        CLR     OBJ_AI,U
        CLR     OBJ_SWEEP,U
        LDX     #identity_matrix
        LEAY    OBJ_MATRIX,U
        LDB     #MAT_SIZE
        BSR     copy_bytes
        LDA     OBJ_SIDE,U
        CMPA    #SIDE_HOSTILE
        BNE     scenario_position
        LEAX    OBJ_MATRIX,U
        JSR     reverse_heading
scenario_position:
        LDX     ,S
        LEAX    4,X
        LEAY    OBJ_POS,U
        LDB     #6
        BSR     copy_bytes
        PULS    X,PC
scenario_next:
        RTS

; X source, Y destination, B byte count.
copy_bytes:
        LDA     ,X+
        STA     ,Y+
        DECB
        BNE     copy_bytes
        RTS

; A slot index. On Z, U points to an active object and A still holds its index.
observer_slot:
        CMPA    #N_OBJECTS
        BHS     observer_slot_invalid
        PSHS    A
        LDB     #OBJ_SIZE
        MUL
        LDU     #objects
        LEAU    D,U
        LDB     OBJ_FLAGS,U
        BITB    #INACTIVE
        PULS    A,PC
observer_slot_invalid:
        TSTA
observer_slot_done:
        RTS

observer_input:
        TST     god_mode
        LBEQ    observer_leave_key
        PSHS    A
        BITA    #SELECT_KEY
        BEQ     observer_join_key
        LDA     select_slot
        LDB     #N_OBJECTS
        PSHS    B
observer_cycle:
        INCA
        CMPA    #N_OBJECTS
        BLO     observer_check
        CLRA
observer_check:
        BSR     observer_slot
        BEQ     observer_select
        DEC     ,S
        BNE     observer_cycle
        LDA     #$FF
observer_select:
        LEAS    1,S
        STA     select_slot
observer_join_key:
        PULS    A
        BITA    #GOD_KEY
        BEQ     observer_slot_done
        LDA     select_slot
        BSR     observer_slot
        BEQ     observer_take_idle
        LDX     <lock_ptr
        TST     <target_lock
        BNE     observer_fallback_index
        LDU     #0
        JSR     choose_target
        BEQ     observer_slot_done
        LEAX    -OBJ_POS,X
observer_fallback_index:
        CLRA
        CMPX    #objects
        BEQ     observer_fallback_check
        INCA
        CMPX    #objects+OBJ_SIZE
        BEQ     observer_fallback_check
        INCA
observer_fallback_check:
        BSR     observer_slot
        BNE     observer_slot_done
observer_take_idle:
        CLR     <throttle
        BSR     observer_take
        ; The pilot now occupies the object's signed arena coordinate.
        LDX     #system_pos
        LDY     #ship_pos
observer_pilot_page:
        LDD     ,Y++
        STD     1,X
        TFR     A,B
        SEX
        STA     ,X
        LEAX    3,X
        CMPY    #ship_pos+6
        BLO     observer_pilot_page
        JMP     sync_view_mode
observer_take:
        CLR     <roll_rate
        CLR     <pitch_rate
        STA     pilot_slot
        LDA     OBJ_FLAGS,U
        ORA     #POSSESSED
        ANDA    #255-PEELING
        STA     OBJ_FLAGS,U
        CLR     OBJ_SWEEP,U
        LDA     OBJ_SIDE,U
        STA     player_side
        CLR     god_mode
        IF TARGET_COCO3
        JSR     rcs_possess
        ENDC
        LDX     #camera_matrix
        LEAY    OBJ_MATRIX,U
        EXG     X,Y
        LDB     #MAT_SIZE
        LBSR    copy_bytes
        LDA     #$80
        STA     <camera_dirty
        ; X now points to OBJ_POS.
observer_place:
        LDY     #ship_pos
observer_place_axis:
        LDD     ,X
        SUBD    ,Y
        STD     <ship_vel-ship_pos,Y
        LDD     ,X++
        STD     ,Y++
        CMPY    #ship_pos+6
        BLO     observer_place_axis
        PSHS    X
        JSR     advance_system_pos
        PULS    X,PC

observer_leave_key:
        BITA    #GOD_KEY
        LBEQ    observer_slot_done
        INC     god_mode
        CLR     <laser_timer
        CLR     <hull_breach
        CLR     <throttle
        LDA     pilot_slot
        BMI     observer_release_done
        STA     select_slot
        LDB     #OBJ_SIZE
        MUL
        LDU     #objects
        LEAU    D,U
        LDA     OBJ_FLAGS,U
        ANDA    #255-POSSESSED
        STA     OBJ_FLAGS,U
        LDX     #camera_matrix
        LEAY    OBJ_MATRIX,U
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LDX     #ship_pos
        LDB     #6
        JSR     copy_bytes
        IF TARGET_COCO3
        LDX     #ship_vel
        LDB     #6
        JSR     copy_bytes
        ENDC
observer_release_done:
        IF TARGET_COCO3
        JSR     rcs_reset
        ENDC
        LDA     #$FF
        STA     pilot_slot
        CLR     god_space
        BSR     god_frame_battlefield
        JMP     sync_view_mode

; Average the active centers at whole-unit precision, and measure the
; largest axis span. Increase the setback when a hull approaches the
; horizontal or vertical field of view.
god_frame_battlefield:
        CLR     <throttle
        CLR     <roll_rate
        CLR     <pitch_rate
        LDD     #0
        STD     frame_span
        LDY     #frame_center
god_frame_axis:
        TFR     Y,D
        SUBD    #frame_center
        LDX     #objects+OBJ_POS
        LEAX    D,X
        LDU     #objects
        CLR     frame_distance
        LDD     #0
        PSHS    D
        LDD     #$7F80
        PSHS    D
god_frame_slot:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE
        BNE     god_frame_next
        INC     frame_distance
        LDB     ,X
        CMPB    ,S
        BGE     god_frame_max
        STB     ,S
god_frame_max:
        CMPB    1,S
        BLE     god_frame_sum
        STB     1,S
god_frame_sum:
        SEX
        ADDD    2,S
        STD     2,S
god_frame_next:
        LEAX    OBJ_SIZE,X
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     god_frame_slot
        TST     frame_distance
        LBEQ    god_frame_empty
        CLRA
        LDB     1,S
        SUBB    ,S
        CMPD    frame_span
        BLS     god_frame_mean
        STD     frame_span
god_frame_mean:
        LEAS    2,S
        PULS    D
        DEC     frame_distance
        BEQ     god_frame_save
        DEC     frame_distance
        BEQ     god_frame_half
        ; A signed sum of three whole-unit coordinates is at most 384.
        PSHS    A
        JSR     abs_word
        PSHS    D
        LDA     #171
        STA     <mul_hi
        PULS    D
        JSR     mul_word_u8
        LSRA
        RORB
        TST     ,S+
        BPL     god_frame_save
        JSR     negate_word
        BRA     god_frame_save
god_frame_half:
        ASRA
        RORB
god_frame_save:
        STD     ,Y++
        CMPY    #frame_center+6
        LBLO    god_frame_axis
        LDD     frame_span
        ASRA
        RORB
        ADDD    frame_span
        CMPD    #110
        BHS     god_fit_start
        LDD     #110
god_fit_start:
        STD     frame_distance
        LDX     #objects
god_fit_slot:
        LDA     OBJ_FLAGS,X
        BITA    #INACTIVE
        BNE     god_fit_next
        PSHS    X
        LDY     #world_camera
god_fit_axis:
        LDB     OBJ_POS,X
        SEX
        SUBD    frame_center-world_camera,Y
        STD     ,Y++
        LEAX    2,X
        CMPY    #world_camera+6
        BLO     god_fit_axis
        LDY     #world_camera
        LDX     #god_basis
        LDU     #project_vec
        JSR     transform_q4_words
        LDD     ,U
        JSR     abs_word
        ADDD    #52
        BSR     god_fit_depth
        LDD     2,U
        JSR     abs_word
        STD     <plane_dot
        ASRA
        RORB
        ADDD    <plane_dot
        ADDD    #74
        BSR     god_fit_depth
        PULS    X
god_fit_next:
        LEAX    OBJ_SIZE,X
        CMPX    #object_centers
        BLO     god_fit_slot
        LDD     frame_distance
        STD     <q14_factor
        LDX     #god_basis+12
        LDY     #frame_center
        LDU     #system_pos
god_frame_place:
        LDD     ,X++
        JSR     multiply_q14
        JSR     wide_start
        JSR     round_q14_sum
        PSHS    D
        LDD     ,Y
        SUBD    ,S++
        STD     ,U
        CLR     2,U
        TFR     B,A
        CLRB
        STD     ship_pos-frame_center,Y
        LEAY    2,Y
        LEAU    3,U
        CMPU    #system_pos+9
        BLO     god_frame_place
        BRA     god_frame_basis
god_frame_empty:
        LEAS    4,S
god_frame_basis:
        LDX     #god_basis
        LDY     #camera_matrix
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LDA     #$80
        STA     <camera_dirty
        RTS

god_fit_depth:
        SUBD    4,U
        CMPD    frame_distance
        BLE     god_fit_ok
        STD     frame_distance
god_fit_ok:
        RTS

; From +X and +Y, looking 30 degrees down toward the centroid.
god_basis:
        FDB     0,0,16384,-8192,14189,0,-14189,-8192,0

god_update:
        LDA     <keys
        ANDA    #FIRE
        LDB     god_space
        STA     god_space
        TSTB
        BNE     god_turn_keys
        TSTA
        BEQ     god_turn_keys
        JSR     god_frame_battlefield
god_turn_keys:
        LDX     #god_steps
        LDA     <keys_extra
        LBSR    god_pair
        PSHS    A
        TSTB
        BEQ     god_tilt_keys
        TFR     B,A
        JSR     set_turn_rate
        LDX     #camera_matrix
        LDY     #combined_matrix
        JSR     transpose_words
        LDX     #combined_matrix
        LDY     #combined_matrix+12
        JSR     rotate_rows
        LDX     #combined_matrix
        LDY     #camera_matrix
        JSR     transpose_words
        LDA     #$81
        STA     <camera_dirty
god_tilt_keys:
        PULS    A
        LDX     #god_steps
        LBSR    god_pair
        PSHS    A
        TSTB
        BEQ     god_motion_keys
        BMI     god_tilt_down
        LDA     camera_matrix+14
        CMPA    #2
        BGE     god_motion_keys
        BRA     god_tilt
god_tilt_down:
        LDA     camera_matrix+14
        CMPA    #-62
        BLE     god_motion_keys
god_tilt:
        TFR     B,A
        LDX     #camera_matrix+6
        LDY     #camera_matrix+12
        JSR     rotate_camera_rate
god_motion_keys:
        LDA     <camera_dirty
        BPL     god_motion_ready
        LDA     <flight_step
        BITA    #REPAIR_MASK
        BNE     god_motion_ready
        LDX     #camera_matrix
        JSR     repair_basis
god_motion_ready:
        PULS    A
        LDX     #god_steps
        LBSR    god_pair
        ASRB
        ASRB
        STB     god_elevation
        LDA     <keys
        LBSR    god_pair
        STB     <move_input+1
        LBSR    god_pair
        NEGB
        STB     <move_input
        LBSR    god_pair
        STB     <move_input+2
        LDX     #dust_velocity
        CLR     ,X+
        CLR     ,X+
        CLR     ,X
        JMP     update_move_basis

god_pair:
        PSHS    A
        ANDA    #3
        LDB     A,X
        PULS    A
        LSRA
        LSRA
        RTS
god_steps:
        FCB     0,4,-4,0

; Keep all arena-to-camera vectors representable after rotation into Q4.
god_limit_position:
        LDX     #system_pos
        LDY     #ship_pos
god_limit_axis:
        LDA     ,X
        CMPA    #4
        BLT     god_limit_low
        LDD     #$03FF
        STB     2,X
        BRA     god_limit_store
god_limit_low:
        CMPA    #-4
        BGE     god_limit_next
        LDD     #$FC00
        CLR     2,X
god_limit_store:
        STD     ,X
        LDA     2,X
        EXG     A,B
        STD     ,Y
god_limit_next:
        LEAX    3,X
        LEAY    2,Y
        CMPY    #ship_pos+6
        BLO     god_limit_axis
        RTS

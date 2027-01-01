shift_signed MACRO
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        IFGT    \1-3
        ASRA
        RORB
        ENDC
        IFGT    \1-4
        ASRA
        RORB
        ENDC
        IFGT    \1-5
        ASRA
        RORB
        ENDC
        IFGT    \1-6
        ASRA
        RORB
        ENDC
        ENDM

; Step the rotating station, both hostile state machines, and the wraparound
; world positions before calculating any camera-space centers.
update_arena:
        IF TARGET_COCO3
        LDX     #formation_leader
        LDY     #formation_cache
        JSR     clear_track2_range
        JSR     tactics_age_alerts
        ENDC
        LDU     #objects
arena_object:
        BSR     update_object
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     arena_object
        IF TARGET_COCO3
        JMP     formation_finish
        ENDC
arena_done:
        RTS

update_object:
        LDA     OBJ_FLAGS,U
        BITA    #EMPTY+POSSESSED
        BNE     arena_done
        BITA    #INACTIVE
        LBNE    update_inactive
        IF TARGET_COCO3
        JSR     rrm3_step_spin
        LDA     OBJ_FLAGS,U
        ENDC
        BITA    #STATION
        BEQ     update_hostile
        IF TARGET_COCO3
        ; Compound station collars use the fixed parent attitude.
        BCS     arena_done
        ENDC
        LEAX    OBJ_MATRIX,U
        LEAY    6,X
        BSR     rotate_station_rows
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPA    #STATION_REPAIR
        BNE     arena_done
        LEAX    OBJ_MATRIX,U
        JMP     repair_roll_basis

; Same rounded rotation as rotate_rows with cos=16382 and sin=256.
; Removing the identity term leaves (-2*a +/- 256*b + 8192) / 16384.
; Divide the numerator by 2, then take two arithmetic shifts around the b
; term to keep the entire correction in a signed word.
        IFNE    STATION_ROLL_COS-16382
        ERROR   STATION_ROLL_COS mismatch
        ENDC
        IFNE    STATION_ROLL_SIN-256
        ERROR   STATION_ROLL_SIN mismatch
        ENDC
rotate_station_rows:
        LDA     #3
        STA     <math_iter
station_roll_component:
        LDD     #4096
        SUBD    ,X
        shift_signed 7
        SUBD    ,Y
        shift_signed 6
        ADDD    ,X
        STD     <rot_x
        LDD     #4096
        SUBD    ,Y
        shift_signed 7
        ADDD    ,X
        shift_signed 6
        ADDD    ,Y
        STD     ,Y++
        LDD     <rot_x
        STD     ,X++
        DEC     <math_iter
        BNE     station_roll_component
        RTS

update_hostile:
        TST     OBJ_MUZZLE,U
        BEQ     hostile_role
        DEC     OBJ_MUZZLE,U
hostile_role:
        LDA     OBJ_AI_ROLE,U
        IF TARGET_COCO3
        TST     tactics_enabled
        LBNE    tactics_role
hostile_legacy_role:
        ENDC
        CMPA    #ROLE_WAYPOINT
        BNE     hostile_normal_role
        TST     scenario_v2_loaded
        BNE     hostile_waypoint
        RTS
hostile_waypoint:
        JMP     EVENT_STEER
hostile_normal_role:
        CMPA    #ROLE_COMBAT
        BEQ     hostile_combat
        CMPA    #ROLE_ESCORT
        LBNE    arena_done
        BRA     hostile_target
hostile_combat:
        TST     OBJ_SIDE,U
        BEQ     hostile_coast
hostile_target:
        LBSR    choose_target
        BEQ     hostile_coast
        LBSR    target_delta
        TST     OBJ_SWEEP,U
        BNE     hostile_peel
        LDY     #ai_delta
        LDB     #38
        LBSR    hostile_box
        BHI     hostile_pursue
        ; Hold a departure heading about 80 degrees across the approach.
        ; Choose the side opposite the player in the fighter's local frame.
        JSR     measure_heading
        LDA     OBJ_FLAGS,U
        ORA     #PEELING
        STA     OBJ_FLAGS,U
        LDA     #90
        STA     OBJ_SWEEP,U
        LEAX    OBJ_MATRIX+6,U
        PSHS    X
        LEAX    -6,X
        LEAY    OBJ_ESCAPE,U
hostile_escape_axis:
        LDD     ,X
        TST     <aim_yaw
        BMI     hostile_escape_right
        JSR     negate_word
hostile_escape_right:
        ASRA
        RORB
        STD     <rot_x
        LDD     12,X
        shift_signed 3
        ADDD    <rot_x
        STA     ,Y+
        LEAX    2,X
        CMPX    ,S
        BNE     hostile_escape_axis
        LEAS    2,S
        BRA     hostile_steer
hostile_coast:
        CLR     <aim_forward
        LBRA    hostile_integrate

hostile_peel:
        DEC     OBJ_SWEEP,U
        BEQ     hostile_reengage
        LDY     #ai_delta
        LDB     #82
        LBSR    hostile_box
        BLS     hostile_steer
hostile_reengage:
        CLR     OBJ_SWEEP,U
        LDA     OBJ_FLAGS,U
        ANDA    #255-PEELING
        STA     OBJ_FLAGS,U
hostile_pursue:
        ; Aim above or below the player for a fly-by. Keep the actual
        ; player position for break-off and when the nose gun can fire.
        LDA     OBJ_AI,U
        CMPA    #1
        BHI     hostile_pass
        LDY     #ai_delta
        LDB     #76
        LBSR    hostile_box
        BLS     hostile_steer
hostile_pass:
        LDA     <ai_delta+2
        BMI     hostile_pass_below
        SUBA    #12
        BRA     hostile_pass_store
hostile_pass_below:
        ADDA    #12
hostile_pass_store:
        STA     <ai_delta+2
hostile_steer:
        JSR     measure_heading
        LDD     <aim_forward
        BLE     heading_behind
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        STD     <rot_x          ; fast turn above 1/8 of the forward component
        ASRA
        RORB
        ASRA
        RORB
        BRA     heading_threshold
heading_behind:
        CLR     <rot_x
        CLR     <rot_x+1
        LDD     #0
heading_threshold:
        STD     <bank_target    ; reuse as the small-turn dead band
        LDD     <aim_yaw
        JSR     abs_word
        PSHS    D
        LDD     <aim_pitch
        JSR     abs_word
        CMPD    ,S++
        BHI     heading_pitch
        LDD     <aim_yaw
        LEAX    OBJ_MATRIX,U
        BRA     heading_choose
heading_pitch:
        LDD     <aim_pitch
        LEAX    OBJ_MATRIX+6,U
heading_choose:
        PSHS    D
        JSR     abs_word
        CMPD    <bank_target
        BHI     heading_rate
        LDD     <aim_forward
        BPL     heading_no_turn
        ; A precisely rearward target has no preferred side. Start yawing.
        LEAX    OBJ_MATRIX,U
        LDD     #256
        STD     ,S
heading_rate:
        ; Forward' = s*right/up + c*forward, so s follows the aim error.
        CMPD    <rot_x
        LDB     ,S
        STB     <rot_sin
        LEAY    OBJ_MATRIX+12,U
        BCS     heading_trim
        JSR     hull_turn
        BRA     heading_no_turn
heading_trim:
        JSR     fighter_trim
heading_no_turn:
        LEAS    2,S

        ; Ease toward a bank on yawing turns, and level out as yaw settles.
        ; The right row's vertical component is the signed bank indicator.
        LDA     <flight_step
        LSRA
        BCS     hostile_repair_slot
        LDD     #0
        STD     <bank_target
        LDD     <aim_forward
        BLE     bank_threshold
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
bank_threshold:
        STD     <rot_x
        LDD     <aim_yaw
        JSR     abs_word
        CMPD    <rot_x
        BLS     bank_compare
        LDD     #Q14_ONE/3
        TST     <aim_yaw
        BMI     bank_store
        LDD     #-Q14_ONE/3
bank_store:
        STD     <bank_target
bank_compare:
        LDD     OBJ_MATRIX+2,U
        TST     OBJ_MATRIX+8,U
        BPL     bank_error
        ; If a pitch-over inverted the ship, roll toward upright.
        TSTA
        BRA     bank_direction
bank_error:
        SUBD    <bank_target
        CMPD    #512
        BGT     bank_positive
        CMPD    #-512
        BGE     hostile_repair_slot
        TSTA
bank_direction:
        BMI     bank_negative
bank_positive:
        CLRA
        BRA     bank_rotate
bank_negative:
        LDA     #-1
bank_rotate:
        STA     <rot_sin
        LEAX    OBJ_MATRIX,U
        LEAY    OBJ_MATRIX+6,U
        JSR     fighter_bank
hostile_repair_slot:
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPU    #objects
        BNE     hostile_viper_repair
        CMPA    #COBRA_REPAIR
        BRA     hostile_repair
hostile_viper_repair:
        CMPA    #VIPER_REPAIR
hostile_repair:
        BNE     hostile_integrate
        LEAX    OBJ_MATRIX,U
        JSR     repair_basis
hostile_integrate:
        IF TARGET_COCO3
        TST     tactics_enabled
        BEQ     hostile_nose_drive
        LDA     OBJ_AI_ROLE,U
        CMPA    #ROLE_CIRCLE
        LBEQ    tactics_strafe_move
hostile_nose_drive:
        ENDC
        ; Scale the repaired forward row directly into wrapping Q8.8 velocity.
        LDX     OBJ_HULL,U
        LDA     HULL_SPEED,X
        TST     OBJ_SWEEP,U
        BNE     hostile_throttle
        TST     <aim_forward
        BPL     hostile_throttle
        LSRA                   ; slow down while turning back onto the run
hostile_throttle:
        STA     <mul_hi
        LEAX    OBJ_MATRIX+MAT_SIZE,U
        PSHS    X
        LEAX    -6,X
        LEAY    OBJ_POS,U
hostile_move_axis:
        LDD     ,X++
        JSR     mul_word_u8
        ADDD    #4
        shift_signed 3
        STD     OBJ_VEL-OBJ_POS,Y
        ADDD    ,Y
        STD     ,Y++
        CMPX    ,S
        BNE     hostile_move_axis
        PULS    X,PC

; U is the ship, or zero to search from the observer for any ship.
; Squared distances use all 16 bits of each wrapping Q8.8 delta.
choose_target:
        ; The stock arena's two fighters share a side.
        LDA     scenario_active
        ORA     god_mode
        BNE     target_search
        LDA     player_side
        CMPA    #SIDE_FRIENDLY
        BNE     target_search
        LDX     #ship_pos
        RTS
target_search:
        PSHS    U
        CLR     <object_index
        LDX     #ship_pos
        CMPU    #0
        BEQ     target_origin
        LDD     OBJ_SIDE,U
        STA     <hud_value
        STB     <object_index
        LEAX    OBJ_POS,U
target_origin:
        STX     <vertex_ptr
        LDD     #$FFFF
        STD     <world_camera
        STD     <world_camera+2
        LDX     #0
        STX     <mesh_ptr
        TST     <object_index
        BEQ     target_objects
        TST     god_mode
        BNE     target_objects
        LDA     player_side
        BSR     target_side_match
        BEQ     target_objects
        LDX     #ship_pos
        BSR     target_distance
target_objects:
        LDU     #objects
target_object:
        CMPU    ,S
        BEQ     target_next
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE
        BNE     target_next
        BITA    #STATION
        BEQ     target_check_side
        LDA     <object_index
        CMPA    #ROLE_ESCORT
        BNE     target_next
target_check_side:
        TST     <object_index
        BEQ     target_candidate
        LDA     OBJ_SIDE,U
        BSR     target_side_match
        BEQ     target_next
target_candidate:
        LEAX    OBJ_POS,U
        BSR     target_distance
target_next:
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     target_object
        LDX     <mesh_ptr
        PULS    U,PC

; Escort engages the fly-by steering around a friendly contact.
target_side_match:
        IF TARGET_COCO3
        TST     tactics_enabled
        BNE     target_opposes
        ENDC
        LDB     <object_index
        CMPB    #ROLE_ESCORT
        BNE     target_opposes
        CMPA    <hud_value
        BNE     target_match
        CLRA
        RTS
target_match:
        LDA     #1
        RTS

target_opposes:
        TSTA
        BEQ     target_side_done
        CMPA    <hud_value
target_side_done:
        RTS

target_distance:
        LDB     #3
        PSHS    B,X
        LDY     <vertex_ptr
        LDD     #0
        STD     <wide_sum
        STD     <wide_sum+2
target_distance_axis:
        LDD     ,X++
        SUBD    ,Y++
        STD     <q14_factor
        JSR     multiply_q14
        JSR     wide_add
        DEC     ,S
        BNE     target_distance_axis
        CMPD    <world_camera
        BHI     target_distance_done
        BNE     target_nearer
        LDD     <wide_sum+2
        CMPD    <world_camera+2
        BHS     target_distance_done
target_nearer:
        LDD     <wide_sum
        STD     <world_camera
        LDD     <wide_sum+2
        STD     <world_camera+2
        LDD     1,S
        STD     <mesh_ptr
target_distance_done:
        PULS    B,X,PC

target_delta:
        LEAY    OBJ_POS,U
world_delta:
        PSHS    U
        LDU     #ai_delta
world_delta_axis:
        LDD     ,X++
        SUBD    ,Y++
        STD     ,U++
        CMPU    #ai_delta+6
        BLO     world_delta_axis
        PULS    U,PC

; Return higher if any signed whole-unit delta is outside +/- B.
hostile_box:
        LDA     ,Y
        BPL     hostile_box_x
        NEGA
hostile_box_x:
        PSHS    B
        CMPA    ,S
        BHI     hostile_box_done
        LDA     2,Y
        BPL     hostile_box_y
        NEGA
hostile_box_y:
        CMPA    ,S
        BHI     hostile_box_done
        LDA     4,Y
        BPL     hostile_box_z
        NEGA
hostile_box_z:
        CMPA    ,S
hostile_box_done:
        PULS    B,PC

; Q1.14 plane rotation using three shears. For t = tan(angle/2), the
; shifts implement x -= t*y, y += sin(angle)*x, x -= t*y. The middle
; coefficient is 2*t minus its first correction for the larger turn.
fighter_shear MACRO
        LDD     ,Y
        ADDD    #\2
        shift_signed \1
        TST     <rot_sin
        BMI     \3_add
        STD     <rot_x
        LDD     ,X
        SUBD    <rot_x
        BRA     \3_store
\3_add:
        ADDD    ,X
\3_store:
        STD     ,X
        ENDM

fighter_rotate MACRO
\1:
        LDA     #3
        STA     <math_iter
\1_component:
        fighter_shear \2,\4,\1_first
        LDD     ,X
        ADDD    #\4/2
        shift_signed \2-1
        IFGT    \3
        STD     <rot_x
        LDA     ,X
        IFGT    \3-3
        ADDA    #32
        ASRA
        ASRA
        ASRA
        ELSE
        ADDA    #4
        ENDC
        ASRA
        ASRA
        ASRA
        TFR     A,B
        SEX
        STD     <q14_factor
        LDD     <rot_x
        SUBD    <q14_factor
        ENDC
        TST     <rot_sin
        BMI     \1_middle_negative
        ADDD    ,Y
        BRA     \1_middle_store
\1_middle_negative:
        STD     <rot_x
        LDD     ,Y
        SUBD    <rot_x
\1_middle_store:
        STD     ,Y
        fighter_shear \2,\4,\1_last
        LEAX    2,X
        LEAY    2,Y
        DEC     <math_iter
        BNE     \1_component
        RTS
        ENDM

hull_turn:
        PSHS    X
        LDX     OBJ_HULL,U
        LDB     HULL_TURN,X
        CMPB    #5
        BEQ     hull_turn_shear
        ASLB
        ASLB
        LDX     #hull_turn_table
        ABX
        LDD     ,X
        STD     <rot_cos
        LDD     2,X
        TST     <rot_sin
        BPL     hull_turn_store
        JSR     negate_word
hull_turn_store:
        STD     <rot_sin
        PULS    X
        JMP     rotate_rows
hull_turn_shear:
        PULS    X
        fighter_rotate fighter_turn,4,3,8
        fighter_rotate fighter_bank,5,6,16
        fighter_rotate fighter_trim,6,0,32

abs_word:
        TSTA
        BPL     abs_done
negate_word:
        COMA
        COMB
        ADDD    #1
abs_done:
        RTS

; The steering controller only needs relative aim errors. A pursuit
; vector uses whole units; a peel vector retains four fraction bits.
measure_heading:
        LDA     OBJ_FLAGS,U
        BITA    #PEELING
        BNE     heading_velocity
        LDA     <ai_delta
        STA     <bolt_vector
        LDA     <ai_delta+2
        STA     <bolt_vector+1
        LDA     <ai_delta+4
        STA     <bolt_vector+2
        BRA     heading_transform
heading_velocity:
        LEAY    OBJ_ESCAPE,U
        BRA     heading_project
heading_transform:
        LDY     #bolt_vector
heading_project:
        LEAX    OBJ_MATRIX,U
        PSHS    U
        LDU     #aim_yaw
        JSR     transform_mesh_q5
        PULS    U,PC

; Project a Q8.8 world direction onto the current local axes. Round it
; down to Q4 so a diagonal spanning the sector cannot overflow a dot.
measure_aim:
        LDX     #bolt_vector
measure_axis:
        LDD     ,Y++
        JSR     shift_q4
        STD     ,X++
        CMPX    #bolt_vector+6
        BLO     measure_axis
        LDY     #bolt_vector
        LEAX    OBJ_MATRIX,U
        PSHS    U
        LDU     #aim_yaw
        JSR     transform_q4_words
        PULS    U,PC

update_inactive:
        DEC     OBJ_RESPAWN,U
        BNE     inactive_done
        BITA    #EXPLODING
        BEQ     respawn_hostile
        TST     scenario_active
        BEQ     inactive_respawn
        LDA     #EMPTY
        STA     OBJ_FLAGS,U
        RTS
inactive_respawn:
        ANDA    #255-EXPLODING-PEELING
        ORA     #RESPAWNING
        STA     OBJ_FLAGS,U
        LDA     #6
        STA     OBJ_RESPAWN,U
inactive_done:
        RTS

respawn_hostile:
        ANDA    #255-RESPAWNING
        STA     OBJ_FLAGS,U
        LDX     OBJ_HULL,U
        LDA     HULL_HP,X
        STA     OBJ_HP,U
        LDA     #24
        STA     OBJ_AI,U
        CLRA
        CLRB
        STD     OBJ_VEL,U
        STD     OBJ_VEL+2,U
        STD     OBJ_VEL+4,U
        STA     OBJ_SWEEP,U
        LDB     #9
        CMPU    #objects
        BEQ     respawn_flank
        LDB     #-9
respawn_flank:
        LDA     <flight_step
        ANDA    #$10
        BNE     respawn_right
        LDA     #-25
        BRA     respawn_position
respawn_right:
        LDA     #29
respawn_position:
        STD     <move_input
        LDA     #101
        STA     <move_input+2
        LDX     #transpose
        LDY     #move_input
respawn_axis MACRO
        JSR     dot3
        ASLB
        ROLA
        ADDD    <ship_pos+\1
        STD     OBJ_POS+\1,U
        LEAX    3,X
        ENDM
        respawn_axis 0
        respawn_axis 2
        respawn_axis 4
        LDX     #camera_matrix
        LEAY    OBJ_MATRIX,U
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LEAX    OBJ_MATRIX,U
        JMP     reverse_heading

; A half-turn about local up. This preserves a right-handed basis.
reverse_heading:
reverse_axis MACRO
        LDD     \1,X
        JSR     negate_word
        STD     \1,X
        ENDM
        reverse_axis 0
        reverse_axis 2
        reverse_axis 4
        reverse_axis 12
        reverse_axis 14
        reverse_axis 16
        RTS

; A conservative collision sphere uses the station radius or three quarters
; of a fighter's target radius. Push on the largest separating axis.
update_collisions:
        LDU     #objects
collision_object:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE
        LBNE    collision_next
        LDX     OBJ_HULL,U
        LDA     HULL_RADIUS,X
        LDB     OBJ_FLAGS,U
        BITB    #STATION
        BNE     collision_set_radius
        LDB     #3
        MUL
        LSRB
        LSRB
        TFR     B,A
collision_set_radius:
        INCA
        STA     collision_radius
        LDB     #6
        STB     collision_offset
        LDD     #0
        STD     <bolt_span
        STD     <bank_target
collision_probe:
        DEC     collision_offset
        DEC     collision_offset
        LDB     collision_offset
        LEAY    OBJ_POS,U
        LDD     B,Y
        LDX     #ship_pos
        PSHS    D
        LDB     collision_offset
        LDD     B,X
        SUBD    ,S++
        JSR     abs_word
        CMPA    collision_radius
        LBHS    collision_next
        CMPD    <bank_target
        BLT     collision_square
        STD     <bank_target
        LDB     collision_offset
        STB     <bolt_vector
collision_square:
        TFR     A,B
        MUL
        ADDD    <bolt_span
        STD     <bolt_span
        TST     collision_offset
        BNE     collision_probe
        LDA     collision_radius
        TFR     A,B
        MUL
        CMPD    <bolt_span
        LBLS    collision_next

        LDA     OBJ_FLAGS,U
        BITA    #STATION
        IF TARGET_COCO3
        BEQ     collision_bounce
        TST     rcs_mode
        BNE     collision_bounce
        JSR     rrm3_object_row
        BCS     collision_bounce
        LBRA    station_contact
        ELSE
        LBNE    station_contact
        ENDC
collision_bounce:
        LDB     <bolt_vector
        STB     collision_offset
        LEAX    OBJ_POS,U
        LDY     #ai_delta
        JSR     relative_vector
        LDX     #camera_matrix+12
        JSR     dot_q14
        LDX     #shield_fwd
        TSTA
        BPL     collision_damage
        LEAX    1,X
collision_damage:
        LDA     #12
        JSR     apply_shield_damage
        LDA     #5
        STA     impact_frames
        PSHS    U
        JSR     collision_sound
        PULS    U

        ; Carry the same shove into local and system position. The station
        ; stays anchored and the player's thrust vector is preserved.
        LDD     #0
        STD     <ai_delta
        STD     <ai_delta+2
        STD     <ai_delta+4
        LDB     collision_offset
        LDX     #ship_pos
        LEAY    OBJ_POS,U
        LDD     B,X
        PSHS    D
        LDB     collision_offset
        LDD     B,Y
        SUBD    ,S
        BMI     collision_positive
        LDA     collision_radius
        ADDA    #3
        NEGA
        BRA     collision_add
collision_positive:
        LDA     collision_radius
        ADDA    #3
collision_add:
        CLRB
        LDB     collision_offset
        LEAX    B,X
        LEAY    B,Y
        CLRB
        ADDD    ,Y
        STD     ,X
        SUBD    ,S++
        PSHS    D
        LDX     #ai_delta
        LDB     collision_offset
        LEAX    B,X
        PULS    D
        STD     ,X
        LDX     #system_pos
        LDY     #ai_delta
        JSR     system_move_axis
collision_next:
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        LBLO    collision_object
        RTS

        IF COLD_PASS
        INCLUDE "docking.asm"
        ENDC

; Select the nearest active hostile in the aiming window, independently of
; draw order. A cooldown expires in simulation frames, then waits for range.
update_combat:
        CLR     <target_lock
        LDD     #$7FFF
        STD     <lock_depth
        TST     <hit_flash
        BEQ     combat_shield_timer
        DEC     <hit_flash
combat_shield_timer:
        TST     <shield_flash
        BEQ     combat_recharge
        BMI     combat_aft_timer
        DEC     <shield_flash
        BRA     combat_recharge
combat_aft_timer:
        INC     <shield_flash
combat_recharge:
        LDA     <flight_step
        BITA    #7
        BNE     combat_targets
        LDA     <shield_fwd
        CMPA    #SHIELD_MAX
        BHS     recharge_aft
        INC     <shield_fwd
recharge_aft:
        LDA     <shield_aft
        CMPA    #SHIELD_MAX
        BHS     combat_targets
        INC     <shield_aft
combat_targets:
        JSR     update_bolts
        TST     <hull_breach
        LBNE    combat_done
        LDU     #objects
        LDX     #object_centers
combat_object:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE+STATION
        BNE     combat_next
        TST     god_mode
        BNE     combat_object_lock
        LDA     OBJ_SIDE,U
        BEQ     combat_object_fire
        CMPA    player_side
        BEQ     combat_object_fire
combat_object_lock:
        BSR     combat_lock
combat_object_fire:
        PSHS    X
        BSR     combat_range
        PULS    X
combat_next:
        LEAX    6,X
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     combat_object
        RTS

; The center pointer survives projection so its original Q4 depth is kept.
combat_lock:
        PSHS    X
        LDD     4,X
        CMPD    #NEAR_Z*16
        BLE     combat_lock_done
        CMPD    <lock_depth
        BGE     combat_lock_done
        JSR     project_center
        BCS     combat_lock_done
        LDX     OBJ_HULL,U
        LDA     HULL_RADIUS,X
        LDB     #32
        MUL
        JSR     project_component
        CMPD    #10
        BHS     target_radius_ready
        LDD     #10
target_radius_ready:
        STD     <bolt_span
        LDD     <project_xy
        SUBD    #CX
        JSR     abs_word
        CMPD    <bolt_span
        BHI     combat_lock_done
        LDD     <project_xy+2
        SUBD    #CY
        JSR     abs_word
        CMPD    <bolt_span
        BHI     combat_lock_done
        LDX     ,S
        LDD     4,X
        STD     <lock_depth
        STU     <lock_ptr
        LDA     #1
        STA     <target_lock
combat_lock_done:
        PULS    X,PC
combat_range:
        LDA     OBJ_AI_ROLE,U
        IF TARGET_COCO3
        TST     tactics_enabled
        BEQ     combat_stock_role
        CMPA    #ROLE_CIRCLE
        BEQ     combat_role_ready
        CMPA    #ROLE_ESCORT
        BNE     combat_stock_role
        PSHS    X
        JSR     formation_pointer
        LDD     ,X
        PULS    X
        BNE     combat_skip
        BRA     combat_role_ready
combat_stock_role:
        ENDC
        CMPA    #ROLE_COMBAT
        BNE     combat_skip
        IF TARGET_COCO3
combat_role_ready:
        ENDC
        TST     OBJ_AI,U
        BEQ     combat_engage
        DEC     OBJ_AI,U
        BEQ     combat_engage
combat_skip:
        RTS
combat_engage:
        STX     <center_ptr
        LDA     OBJ_SIDE,U
        BEQ     combat_skip
        JSR     choose_target
        BEQ     combat_skip
        CMPX    #ship_pos
        BNE     combat_aim_delta
        LDY     <center_ptr
        LDD     4,Y
        ADDD    #76*16
        CMPD    #152*16
        BHI     combat_done
        LDD     ,Y
        ADDD    #49*16
        CMPD    #98*16
        BHI     combat_done
        LDD     2,Y
        ADDD    #38*16
        CMPD    #76*16
        BHI     combat_done
        JSR     target_delta
        LDY     #ai_delta
        BRA     combat_measure
combat_aim_delta:
        JSR     target_delta
        LDY     #ai_delta
        LDB     #76
        JSR     hostile_box
        BHI     combat_done
combat_measure:
        JSR     measure_aim
        LDD     <aim_forward
        CMPD    #26*16          ; leave room for the nose in front of the center
        BLT     combat_done
        LDD     <aim_yaw
        JSR     abs_word
        PSHS    D
        LDD     <aim_pitch
        JSR     abs_word
        ADDD    ,S++
        CMPD    #5*16           ; keep the nose-gun line inside the shield radius
        BHI     combat_done
        JMP     spawn_bolt

; X points to the impacted shield. The flash and DAC are emitted on
; contact, even if the hit drains the bar to zero.
combat_damage:
        LDA     #8
        BSR     apply_shield_damage
        TST     <hull_breach
        LBNE    explosion_sound
        JMP     shield_sound
apply_shield_damage:
        LDB     ,X
        BEQ     combat_breach
        PSHS    A
        SUBB    ,S+
        BCC     combat_store_shield
        CLRB
combat_store_shield:
        STB     ,X
        RTS
combat_breach:
        LDA     #12
        STA     <hull_breach
        CLR     <laser_timer
        CLR     <target_lock
        RTS
combat_done:
        RTS

; Allocate before resetting the cooldown; a full pool defers the shot.
spawn_bolt:
        LDX     #bolts
spawn_find_slot:
        TST     BOLT_TTL,X
        BEQ     spawn_slot
        LEAX    BOLT_SIZE,X
        CMPX    #bolts_end
        BLO     spawn_find_slot
        RTS
spawn_slot:
        STX     <bolt_ptr
        LDA     #24
        CMPU    #objects
        BEQ     spawn_cooldown
        LDA     #29
spawn_cooldown:
        STA     OBJ_AI,U
        LEAX    OBJ_MATRIX,U
        LDY     #transpose_q14
        JSR     transpose_words
        LDX     #transpose_q14
        LDY     OBJ_HULL,U
        LDA     HULL_GUN,Y
        CLRB
        STD     <bolt_vector
        LDA     HULL_GUN+1,Y
        STD     <bolt_vector+2
        LDA     HULL_GUN+2,Y
        STD     <bolt_vector+4
        LDY     #bolt_vector
        PSHS    U
        LDU     #aim_yaw
        JSR     transform_q4_words
        PULS    U
        LDY     <bolt_ptr
spawn_nose_axis MACRO
        LDD     aim_yaw+\1
        ADDD    OBJ_POS+\1,U
        STD     \1,Y
        LDD     OBJ_MATRIX+12+\1,U
        shift_signed 3          ; Q1.14 forward to Q8.8 at eight units/step
        STD     BOLT_VEL+\1,Y
        ENDM
        spawn_nose_axis 0
        spawn_nose_axis 2
        spawn_nose_axis 4

        LDA     OBJ_SIDE,U
        STA     BOLT_SIDE,Y
        LDA     #BOLT_LIFE
        STA     BOLT_TTL,Y
        LDA     #2
        STA     OBJ_MUZZLE,U
        JMP     enemy_laser_sound

update_bolts:
        LDU     #bolts
bolt_update:
        TST     BOLT_TTL,U
        LBEQ    bolt_update_next
        DEC     BOLT_TTL,U
        LBEQ    bolt_update_next
        STU     <bolt_ptr
        TFR     U,X
        LEAY    BOLT_VEL,U
        PSHS    Y
bolt_move_axis:
        LDD     ,X
        ADDD    ,Y++
        STD     ,X++
        CMPX    ,S
        BLO     bolt_move_axis
        LEAS    2,S
        LDA     BOLT_SIDE,U
        STA     <hud_value
        TST     god_mode
        BNE     bolt_objects
        LDA     player_side
        JSR     target_opposes
        BEQ     bolt_objects
        LDX     #ship_pos
        LDY     #ship_vel
        BSR     bolt_test
        LBCC    bolt_player_impact
bolt_objects:
        LDX     #objects
bolt_object:
        LDA     OBJ_FLAGS,X
        BITA    #INACTIVE+STATION
        BNE     bolt_object_next
        LDA     OBJ_SIDE,X
        JSR     target_opposes
        BEQ     bolt_object_next
        PSHS    X
        LEAY    OBJ_VEL,X
        LEAX    OBJ_POS,X
        BSR     bolt_test
        PULS    X
        BCS     bolt_object_next
        CLR     BOLT_TTL,U
        LBSR    damage_object
        LBNE    bolt_update_next
        JSR     explosion_sound
        LBRA    bolt_update_next
bolt_object_next:
        LEAX    OBJ_SIZE,X
        CMPX    #object_centers
        BLO     bolt_object
        LBRA    bolt_update_next

; Test against position X and velocity Y, keeping the bolt in U.
bolt_test:
        PSHS    Y
        TFR     X,Y
        TFR     U,X
        JSR     world_delta
        LDY     #ai_delta
        LDB     #20
        JSR     hostile_box
        PULS    X
        LBHI    bolt_missed
        LDY     #bolt_vector
bolt_half_axis:
        LDD     BOLT_VEL,U
        SUBD    ,X++
        ASRA
        RORB
        STD     ,Y++
        LEAU    2,U
        CMPY    #bolt_vector+6
        BLO     bolt_half_axis
        LDA     #3              ; sample head, midpoint, and previous head
        STA     <bank_target
bolt_collision:
        LDX     #ai_delta
        CLRA
        CLRB
        STD     <bolt_span
bolt_hit_axis:
        LDD     ,X++
        ADDD    #8
        JSR     shift_q4
        ADDD    #6*16
        CMPD    #12*16
        BHI     bolt_rewind
        SUBB    #6*16
        BPL     bolt_hit_square
        NEGB
bolt_hit_square:
        TFR     B,A
        MUL
        ADDD    <bolt_span
        CMPD    #6*16*6*16
        BHI     bolt_rewind
        STD     <bolt_span
        CMPX    #ai_delta+6
        BLO     bolt_hit_axis
        LDU     <bolt_ptr
        ANDCC   #$FE
        RTS
bolt_player_impact:
        CLR     BOLT_TTL,U
        LEAY    BOLT_VEL,U
        LDX     #bolt_vector
bolt_impact_velocity:
        LDD     ,Y++
        JSR     shift_q4
        STD     ,X++
        CMPX    #bolt_vector+6
        BLO     bolt_impact_velocity
        LDY     #bolt_vector
        LDX     #camera_matrix+12
        JSR     dot_q14
        LDX     #shield_fwd
        TSTA
        BMI     bolt_impact_front
        LEAX    1,X             ; positive camera depth velocity comes from aft
        LDA     #-3
        BRA     bolt_impact_side
bolt_impact_front:
        LDA     #3
bolt_impact_side:
        STA     <shield_flash
        JSR     combat_damage
        TST     <hull_breach
        BNE     bolt_update_done
        BRA     bolt_no_hit
bolt_rewind:
        DEC     <bank_target
        BEQ     bolt_missed
        LDX     #ai_delta
        LDY     #bolt_vector
bolt_rewind_axis:
        LDD     ,X
        SUBD    ,Y++
        STD     ,X++
        CMPX    #ai_delta+6
        BLO     bolt_rewind_axis
        LBRA    bolt_collision
bolt_missed:
        LDU     <bolt_ptr
        ORCC    #1
        RTS
bolt_no_hit:
        LDU     <bolt_ptr
bolt_update_next:
        LEAU    BOLT_SIZE,U
        CMPU    #bolts_end
        LBLO    bolt_update
bolt_update_done:
        RTS

; Build both camera-space endpoints with the same pipeline used for meshes.
; Extend the tail by up to three simulation steps in camera space. Computing
; it from the velocity avoids a discontinuity at a sector wrap.
render_bolts:
        LDX     #bolts
render_bolt:
        LDA     BOLT_TTL,X
        LBEQ    render_bolt_next
        STX     <bolt_ptr
        NEGA
        ADDA    #BOLT_LIFE
        CMPA    #3
        BLS     bolt_store_age
        LDA     #3
bolt_store_age:
        STA     <bank_target
        IF TARGET_COCO3
        LDB     #COLOR_WHITE
        LDA     BOLT_SIDE,X
        CMPA    #SIDE_HOSTILE
        BNE     bolt_color
        LDB     #COLOR_ORANGE
bolt_color:
        STB     <draw_color
        ENDC
        LDY     #bolt_vector
        JSR     render_relative
        LDX     #camera_matrix
        LDU     #bolt_camera
        JSR     transform_q4_words
        LDD     4,U
        CMPD    #(NEAR_Z-42)*16
        LBLT    render_bolt_reload
        TFR     U,X
        JSR     load_project_center
        LDU     #spark_head
        JSR     store_vertex
        TST     <bank_target
        BEQ     bolt_muzzle_head
        LDX     <bolt_ptr
        LEAX    BOLT_VEL,X
        LDY     #bolt_vector
bolt_render_velocity:
        LDD     ,X++
        JSR     shift_q4
        STD     ,Y++
        CMPY    #bolt_vector+6
        BLO     bolt_render_velocity
        LDY     #bolt_vector
        LDX     #camera_matrix
        LDU     #bolt_camera
        JSR     transform_q4_words
        LDY     #spark_head+VERT_CAM
        LDX     #project_vec
bolt_tail_axis:
        LEAU    2,U
        LDA     <bank_target
        STA     <mul_hi
        ; mul_word_u8 returns the middle word and the low product byte.
        LDD     -2,U
        JSR     mul_word_u8
        TFR     B,A
        LDB     <mul_lo
        ASLB
        ROLA
        STD     ,X
        LDD     ,Y++
        SUBD    ,X
        STD     ,X++
        CMPX    #project_vec+6
        BLO     bolt_tail_axis
        LDU     #spark_tail
        JSR     store_vertex
        LDY     #spark_head
        LDU     #spark_tail
        JSR     draw_projected_edge
        LDA     <bank_target
        DECA
        BNE     render_bolt_reload
        LDU     #spark_tail
        BRA     bolt_draw_muzzle
bolt_muzzle_head:
        LDU     #spark_head
bolt_draw_muzzle:
        LDA     VERT_STATUS,U
        CMPA    #1
        BNE     render_bolt_reload
        LDA     1,U
        SUBA    #3
        CMPA    #249
        BHI     render_bolt_reload
        LDB     3,U
        ADDB    #3
        CMPB    <view_h
        BHS     render_bolt_reload
        SUBB    #6
        BCS     render_bolt_reload
        STD     <draw_x1
        ADDD    #6*256+6
        STD     <draw_x2
        PSHS    D
        JSR     clip_packed_line
        PULS    D
        SUBA    #6
        STD     <draw_x1
        ADDA    #6
        SUBB    #6
        STD     <draw_x2
        JSR     clip_packed_line
render_bolt_reload:
        LDX     <bolt_ptr
render_bolt_next:
        LEAX    BOLT_SIZE,X
        CMPX    #bolts_end
        LBLO    render_bolt
        RTS

laser_fire:
        TST     <target_lock
        BEQ     laser_miss
        LDX     <lock_ptr
        LDA     #3
        STA     <hit_flash
        BSR     damage_object
        BNE     laser_hit
        LDD     <kills
        ADDD    #1
        STD     <kills
        CLR     <target_lock
        JMP     explosion_sound

damage_object:
        IF TARGET_COCO3
        TST     tactics_enabled
        BEQ     damage_apply
        JSR     tactics_record_hit
damage_apply:
        ENDC
        TST     OBJ_HP,X
        BEQ     object_destroyed
        DEC     OBJ_HP,X
        BNE     object_damaged
object_destroyed:
        LDA     OBJ_FLAGS,X
        ORA     #EXPLODING
        STA     OBJ_FLAGS,X
        LDA     #EXPL_FRAMES
        STA     OBJ_RESPAWN,X
        CLRA
object_damaged:
        RTS
laser_hit:
        JMP     hit_sound
laser_miss:
        JMP     laser_sound

        IF COLD_PASS
        INCLUDE "combat_effects.asm"
        ENDC

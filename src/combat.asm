; Step the rotating station, both hostile state machines, and the wraparound
; world positions before calculating any camera-space centers.
update_arena:
        LDU     #objects
        JSR     update_hostile
        LDU     #objects+OBJ_SIZE*2
        JSR     update_hostile
        LDA     #-1
        STA     <rot_sin
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX
        LDY     #objects+OBJ_SIZE+OBJ_MATRIX+6
        JSR     fighter_trim
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPA    #STATION_REPAIR
        BNE     arena_done
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX
        JMP     repair_basis
arena_done:
        RTS

update_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        LBNE    update_inactive
        LDD     <ship_pos
        SUBD    OBJ_POS,U
        STD     <ai_delta
        LDD     <ship_pos+2
        SUBD    OBJ_POS+2,U
        STD     <ai_delta+2
        LDD     <ship_pos+4
        SUBD    OBJ_POS+4,U
        STD     <ai_delta+4
        TST     OBJ_SWEEP,U
        BNE     hostile_peel
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue
        LDD     <ai_delta
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue
        LDD     <ai_delta+2
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue

        ; Hold a lateral departure course and the approach's depth sign
        ; through the pass, even after the player moves to the other side.
        LDA     #PEELING+HOSTILE
        STA     OBJ_FLAGS,U
        LDA     #36
        STA     OBJ_SWEEP,U
        LDD     #$0180
        TST     <ai_delta
        BMI     hostile_set_lateral
        LDD     #-$0180
hostile_set_lateral:
        STD     OBJ_VEL,U
        LDD     #$0040
        STD     OBJ_VEL+2,U
        LDD     #-$0140
        TST     OBJ_VEL+4,U
        BMI     hostile_set_depth
        LDD     #$0140
hostile_set_depth:
        STD     OBJ_VEL+4,U
hostile_peel:
        DEC     OBJ_SWEEP,U
        BNE     hostile_integrate
        LDA     #HOSTILE
        STA     OBJ_FLAGS,U
        BRA     hostile_integrate

hostile_pursue:
        ; Proportional world-space steering. Limit the desired velocity
        ; before easing one quarter of the way toward it each frame.
        LDX     #ai_delta
        LEAY    OBJ_VEL,U
        JSR     steer_axis
        JSR     steer_axis
        JSR     steer_axis
hostile_integrate:
        LDD     OBJ_POS,U
        ADDD    OBJ_VEL,U
        STD     OBJ_POS,U
        LDD     OBJ_POS+2,U
        ADDD    OBJ_VEL+2,U
        STD     OBJ_POS+2,U
        LDD     OBJ_POS+4,U
        ADDD    OBJ_VEL+4,U
        STD     OBJ_POS+4,U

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
        CMPD    <rot_x
        LDB     ,S
        STB     <rot_sin
        LEAY    OBJ_MATRIX+12,U
        BCS     heading_trim
        JSR     fighter_turn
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
        BNE     hostile_done
        LEAX    OBJ_MATRIX,U
        JMP     repair_basis
hostile_done:
        RTS

; Q1.14 plane rotation using three shears. For t = tan(angle/2), the
; shifts implement x -= t*y, y += sin(angle)*x, x -= t*y. The middle
; coefficient is 2*t minus its first correction for the larger turn.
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
        ENDM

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
        LEAX    OBJ_VEL,U
        LDY     #bolt_vector
heading_velocity_axis:
        LDD     ,X++
        JSR     shift_q4
        STB     ,Y+
        CMPY    #bolt_vector+3
        BLO     heading_velocity_axis
heading_transform:
        LDY     #bolt_vector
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

steer_axis:
        LDD     ,X++
        JSR     shift_q4
        CMPD    #$0130
        BLE     steer_lower_limit
        LDD     #$0130
steer_lower_limit:
        CMPD    #-$0130
        BGE     steer_ease
        LDD     #-$0130
steer_ease:
        SUBD    ,Y
        ASRA
        RORB
        ASRA
        RORB
        ADDD    ,Y
        STD     ,Y++
        RTS

update_inactive:
        DEC     OBJ_RESPAWN,U
        BNE     inactive_done
        BITA    #EXPLODING
        BEQ     respawn_hostile
        LDA     #HOSTILE+RESPAWNING
        STA     OBJ_FLAGS,U
        LDA     #6
        STA     OBJ_RESPAWN,U
inactive_done:
        RTS

respawn_hostile:
        LDA     #HOSTILE
        STA     OBJ_FLAGS,U
        LDA     #2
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
        LDA     #83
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
respawn_basis:
        LDD     ,X++
        STD     ,Y++
        CMPX    #camera_matrix+MAT_SIZE
        BLO     respawn_basis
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
        BSR     combat_hostile
        TST     <hull_breach
        LBNE    combat_done
        LDU     #objects+OBJ_SIZE*2
        LDX     #object_centers+12
        BRA     combat_hostile

combat_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        LBNE    combat_done
        BSR     combat_lock
        BRA     combat_range

; The center pointer survives projection so its original Q4 depth is kept.
combat_lock:
        PSHS    X
        LDD     4,X
        CMPD    #NEAR_Z*16
        BLE     combat_lock_done
        CMPD    <lock_depth
        BGE     combat_lock_done
        JSR     load_project_center
        JSR     project_point
        BCS     combat_lock_done
        LDD     <project_xy
        SUBD    #CX-10
        CMPD    #20
        BHI     combat_lock_done
        LDD     <project_xy+2
        SUBD    #CY-10
        CMPD    #20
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
        TST     OBJ_AI,U
        BEQ     combat_engage
        DEC     OBJ_AI,U
        LBNE    combat_done
combat_engage:
        LDD     4,X
        ADDD    #76*16
        CMPD    #152*16
        BHI     combat_done
        LDD     ,X
        ADDD    #49*16
        CMPD    #98*16
        BHI     combat_done
        LDD     2,X
        ADDD    #38*16
        CMPD    #76*16
        BHI     combat_done
        LEAX    OBJ_POS,U
        LDY     #ai_delta
shot_delta:
        LDD     ,X++
        JSR     negate_word
        ADDD    <ship_pos-ai_delta,Y
        STD     ,Y++
        CMPY    #ai_delta+6
        BLO     shot_delta
        LDY     #ai_delta
        JSR     measure_aim
        LDD     <aim_forward
        CMPD    #26*16          ; leave room for the nose in front of the center
        BLT     combat_done
        ASRA
        RORB
        STD     <bolt_span
        LDD     <aim_yaw
        JSR     abs_word
        PSHS    D
        LDD     <aim_pitch
        JSR     abs_word
        ADDD    ,S++
        CMPD    <bolt_span
        BHI     combat_done
        JMP     spawn_bolt

; X points to the impacted shield. The flash and DAC are emitted on
; contact, even if the hit drains the bar to zero.
combat_damage:
        LDA     ,X
        BEQ     combat_breach
        SUBA    #8
        BCC     combat_store_shield
        CLRA
combat_store_shield:
        STA     ,X
        JMP     shield_sound
combat_breach:
        LDA     #12
        STA     <hull_breach
        CLR     <laser_timer
        CLR     <target_lock
        JMP     explosion_sound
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
        LDB     #20             ; Cobra nose edge midpoint, local (0,0,+20)
        CMPU    #objects
        BEQ     spawn_nose
        LDA     #29
        LDB     #22             ; Viper nose edge midpoint
spawn_nose:
        STA     OBJ_AI,U
        STB     <q14_factor
        CLR     <q14_factor+1
        LEAX    OBJ_MATRIX+12,U
        LEAY    OBJ_MATRIX+18,U
        PSHS    Y
        LDY     <bolt_ptr
spawn_nose_axis:
        LDD     ,X++
        JSR     multiply_q14
        JSR     wide_start
        JSR     round_q14_sum
        ; X has advanced past this component of the forward row.
        ADDD    OBJ_POS-OBJ_MATRIX-14,X
        STD     ,Y++
        CMPX    ,S
        BLO     spawn_nose_axis
        LEAS    2,S

        ; Estimate flight time at eight units per step and lead the last
        ; player movement. Slightly alternate the horizontal aim offset.
        LDX     <bolt_ptr
        LDY     #bolt_vector
        JSR     relative_vector
        JSR     bolt_max_axis
        LDD     <bolt_span
        ASLB
        ROLA
        INCA
        STA     <bank_target    ; estimated travel in simulation steps
        LDY     #bolt_vector
        LDX     #ship_vel
spawn_lead_axis:
        LDA     <bank_target
        STA     <mul_hi
        LDD     ,X++
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        JSR     mul_word_u8
        SUBD    ,Y
        STD     ,Y++
        CMPX    #ship_vel+6
        BLO     spawn_lead_axis
        LDA     <flight_step
        BITA    #8
        BEQ     spawn_spread_right
        LDD     #-3*16
        BRA     spawn_spread
spawn_spread_right:
        LDD     #3*16
spawn_spread:
        ADDD    <bolt_vector
        STD     <bolt_vector
        JSR     bolt_max_axis
        LDD     <bolt_span
        STD     <clip_span
        LBEQ    bolt_update_done
        LDU     <bolt_ptr
        LEAU    BOLT_VEL,U
        LDY     #bolt_vector
spawn_velocity_axis:
        LDD     ,Y++
        JSR     abs_word
        CMPD    <clip_span
        BEQ     spawn_full_axis
        JSR     fraction_q8
        TFR     A,B
        CLRA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        BRA     spawn_velocity_sign
spawn_full_axis:
        LDD     #8*256
spawn_velocity_sign:
        TST     -2,Y
        BPL     spawn_velocity_store
        JSR     negate_word
spawn_velocity_store:
        STD     ,U++
        CMPY    #bolt_vector+6
        BLO     spawn_velocity_axis
        LDA     #BOLT_LIFE
        STA     ,U
        RTS

bolt_max_axis:
        CLR     <bolt_span
        CLR     <bolt_span+1
        LDX     #bolt_vector
bolt_max_next:
        LDD     ,X++
        JSR     abs_word
        CMPD    <bolt_span
        BLS     bolt_max_test
        STD     <bolt_span
bolt_max_test:
        CMPX    #bolt_vector+6
        BLO     bolt_max_next
        RTS

update_bolts:
        LDU     #bolts
bolt_update:
        TST     BOLT_TTL,U
        LBEQ    bolt_update_next
        DEC     BOLT_TTL,U
        LBEQ    bolt_update_next
        STU     <bolt_ptr
bolt_move_axis MACRO
        LDD     \1,U
        ADDD    BOLT_VEL+\1,U
        STD     \1,U
        SUBD    <ship_pos+\1
        STD     <ai_delta+\1
        ENDM
        bolt_move_axis 0
        bolt_move_axis 2
        bolt_move_axis 4
        ; A segment can only intersect if its head is within the combined
        ; projectile step, player step, and six-unit radius on all axes.
        LDA     <ai_delta
        ADDA    #20
        CMPA    #40
        LBHI    bolt_update_next
        LDA     <ai_delta+2
        ADDA    #20
        CMPA    #40
        LBHI    bolt_update_next
        LDA     <ai_delta+4
        ADDA    #20
        CMPA    #40
        LBHI    bolt_update_next
        LDX     #ship_vel
        LDY     #bolt_vector
bolt_half_axis:
        LDD     BOLT_VEL,U
        SUBD    ,X++
        ASRA
        RORB
        STD     ,Y++
        LEAU    2,U
        CMPX    #ship_vel+6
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
        BRA     bolt_impact_side
bolt_rewind:
        DEC     <bank_target
        BEQ     bolt_no_hit
        LDX     #ai_delta
        LDY     #bolt_vector
bolt_rewind_axis:
        LDD     ,X
        SUBD    ,Y++
        STD     ,X++
        CMPX    #ai_delta+6
        BLO     bolt_rewind_axis
        BRA     bolt_collision
bolt_impact_side:
        STA     <shield_flash
        JSR     combat_damage
        TST     <hull_breach
        BNE     bolt_update_done
bolt_no_hit:
        LDU     <bolt_ptr
bolt_update_next:
        LEAU    BOLT_SIZE,U
        CMPU    #bolts_end
        LBLO    bolt_update
bolt_update_done:
        RTS

; Build both camera-space endpoints with the same pipeline used for meshes.
; Extend the tail by up to two simulation steps in camera space. Computing
; it from the velocity avoids a discontinuity at a sector wrap.
render_bolts:
        LDX     #bolts
render_bolt:
        LDA     BOLT_TTL,X
        LBEQ    render_bolt_next
        CMPA    #BOLT_LIFE
        LBEQ    render_bolt_next
        STX     <bolt_ptr
        STA     <bank_target
        LDY     #bolt_vector
        JSR     relative_vector
        LDX     #camera_matrix
        LDU     #bolt_camera
        JSR     transform_q4_words
        LDD     4,U
        CMPD    #(NEAR_Z-28)*16
        BLT     render_bolt_reload
        TFR     U,X
        JSR     load_project_center
        LDU     #spark_head
        JSR     store_vertex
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
        LDD     ,U++
        ASLB
        ROLA
        STD     ,X
        LDA     <bank_target
        CMPA    #BOLT_LIFE-1
        BEQ     bolt_tail_subtract
        ASL     1,X
        ROL     ,X
bolt_tail_subtract:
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
        DEC     OBJ_HP,X
        BNE     laser_hit
        LDA     #HOSTILE+EXPLODING
        STA     OBJ_FLAGS,X
        LDA     #EXPL_FRAMES
        STA     OBJ_RESPAWN,X
        LDD     <kills
        ADDD    #1
        STD     <kills
        CLR     <target_lock
        LDD     #$7FFF
        STD     <lock_depth
        LDU     #objects+OBJ_SIZE*2
        CMPX    #objects
        BEQ     laser_other_hostile
        LDU     #objects
laser_other_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        BNE     laser_kill_sound
        LDX     #object_centers
        CMPU    #objects
        BEQ     laser_other_center
        LEAX    12,X
laser_other_center:
        JSR     combat_lock
laser_kill_sound:
        JMP     explosion_sound
laser_hit:
        JMP     hit_sound
laser_miss:
        JMP     laser_sound

render_combat_flash:
        TST     <hull_breach
        BNE     render_breach
        LDA     <shield_flash
        BEQ     render_hit_flash
        BMI     render_aft_impact
        LDD     #116*256+3
        LDX     #140*256+3
        BRA     render_shield_impact
render_aft_impact:
        LDD     #116*256+(VIEW_H-4)
        LDX     #140*256+(VIEW_H-4)
render_shield_impact:
        STD     <draw_x1
        STX     <draw_x2
        JSR     draw_hline
render_hit_flash:
        TST     <hit_flash
        BEQ     combat_flash_done
        LDD     #(CX-4)*256+(CY-4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY+4)
        STD     <draw_x2
        JSR     draw_line
        LDD     #(CX-4)*256+(CY+4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY-4)
        STD     <draw_x2
        JMP     draw_line
render_breach:
        LDD     #26*256+18
        STD     <draw_x1
        LDD     #229*256+125
        STD     <draw_x2
        JSR     draw_line
        LDD     #229*256+18
        STD     <draw_x1
        LDD     #26*256+125
        STD     <draw_x2
        JMP     draw_line
combat_flash_done:
        RTS

; A fixed world-space burst. Each streak's head and tail move at the same
; rate, with a six-frame lag at the tail. Both use the normal edge pipeline.
render_explosion:
        LDD     4,X
        CMPD    #(NEAR_Z-30)*16
        BLT     combat_flash_done
        JSR     load_project_center
        LDD     <project_vec
        STD     <spark_origin
        LDD     <project_vec+2
        STD     <spark_origin+2
        LDD     <project_vec+4
        STD     <spark_origin+4
        LDA     #EXPL_FRAMES+2
        SUBA    OBJ_RESPAWN,Y
        STA     <spark_age
        LDX     #spark_directions
        STX     <spark_ptr
explosion_streak:
        LDY     <spark_ptr
        LDX     #camera_matrix_q7
        LDU     #spark_direction
explosion_axis:
        JSR     dot3
        STD     ,U++
        LEAX    3,X
        CMPU    #spark_direction+6
        BLO     explosion_axis
        LDA     <spark_age
        BSR     spark_endpoint
        LDU     #spark_head
        JSR     store_vertex
        LDA     <spark_age
        SUBA    #6
        BCC     explosion_tail
        CLRA
explosion_tail:
        BSR     spark_endpoint
        LDU     #spark_tail
        JSR     store_vertex
        LDY     #spark_head
        LDU     #spark_tail
        JSR     draw_projected_edge
        LDX     <spark_ptr
        LEAX    3,X
        STX     <spark_ptr
        CMPX    #spark_directions_end
        BLO     explosion_streak
        RTS

spark_endpoint:
        STA     <mul_hi
        LDX     #spark_origin
        LDY     #spark_direction
        LDU     #project_vec
spark_axis:
        LDD     ,Y++
        JSR     mul_word_u8
        ADDD    ,X++
        STD     ,U++
        CMPX    #spark_origin+6
        BLO     spark_axis
        RTS

spark_directions:
        FCB -38,-35,-17,31,-36,21,-41,35,14,34,39,-20
        FCB 0,55,10,4,-55,-15,-49,1,22,50,6,17
        FCB -24,-11,46,20,15,-48
spark_directions_end:

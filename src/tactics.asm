; The expanded roles are enabled by RRSN flag 2. Existing scenarios keep
; the original static slot and waypoint semantics.
tactics_role:
        CMPA    #ROLE_COMBAT
        LBEQ    hostile_legacy_role
        CMPA    #ROLE_ESCORT
        BEQ     tactics_escort
        CMPA    #ROLE_CIRCLE
        LBEQ    tactics_strafe
        CMPA    #ROLE_TRADER
        LBNE    arena_done
        TST     scenario_v2_loaded
        LBEQ    tactics_trader
        JSR     arena_slot_index
        ASLA
        ASLA
        LDX     #event_waypoints
        LEAX    A,X
        TST     3,X
        LBNE    hostile_waypoint
        LBRA    tactics_trader

; Formation links are assigned before a separate integration pass, so
; every wingman uses the ward's final matrix and position for this frame.
tactics_escort:
        LBSR    tactics_find_ward
        JSR     choose_target
        BEQ     tactics_hold
        PSHS    X
        JSR     arena_slot_index
        LDX     #ai_alert
        TST     A,X
        BNE     tactics_intercept
        LDX     ai_ward
        BEQ     tactics_intercept_range
        PSHS    U
        TFR     X,U
        JSR     arena_slot_index
        LDX     #ai_alert
        TST     A,X
        PULS    U
        BNE     tactics_intercept
tactics_intercept_range:
        LDX     ,S
        JSR     target_delta
        LDY     #ai_delta
        LDB     #52
        JSR     hostile_box
        PULS    X
        LBLS    hostile_target
        LDY     ai_ward
        BEQ     tactics_hold
        LEAY    OBJ_POS,Y
        JSR     world_delta
        LDY     #ai_delta
        LDB     #52
        JSR     hostile_box
        LBLS    hostile_target
        BRA     tactics_hold
tactics_intercept:
        LEAS    2,S
        JMP     hostile_target
tactics_hold:
        LDX     ai_ward
        LBEQ    tactics_stop
        LDA     OBJ_FLAGS,X
        BITA    #STATION
        BNE     tactics_orbit
        JSR     formation_pointer
        LDD     ai_ward
        STD     ,X
        CLR     OBJ_SWEEP,U
        LDA     OBJ_FLAGS,U
        ANDA    #255-PEELING
        STA     OBJ_FLAGS,U
        RTS
tactics_orbit:
        LEAX    OBJ_POS,X
        JSR     target_delta
        LDD     <ai_delta
        PSHS    D
        LDD     <ai_delta+4
        PSHS    D
        LDY     #ai_delta
        LDB     #48
        JSR     hostile_box
        BHI     tactics_orbit_tangent
        LDD     <ai_delta
        JSR     negate_word
        ASRA
        RORB
        STD     <ai_delta
        LDD     <ai_delta+4
        JSR     negate_word
        ASRA
        RORB
        STD     <ai_delta+4
tactics_orbit_tangent:
        PULS    D
        ADDD    <ai_delta
        STD     <ai_delta
        LDD     <ai_delta+4
        SUBD    ,S++
        STD     <ai_delta+4
        JMP     tactics_steer

tactics_find_ward:
        CLRA
        CLRB
        STD     ai_ward
        LDX     #objects
tactics_ward_next:
        LDA     OBJ_FLAGS,X
        BITA    #INACTIVE
        BNE     tactics_ward_advance
        BITA    #STATION
        BEQ     tactics_ward_ship
        STX     ai_ward
        BRA     tactics_ward_advance
tactics_ward_ship:
        LDA     OBJ_SIDE,X
        CMPA    OBJ_SIDE,U
        BNE     tactics_ward_advance
        LDA     OBJ_AI_ROLE,X
        CMPA    #ROLE_ESCORT   ; excludes self and prevents circular links
        BEQ     tactics_ward_advance
        STX     ai_ward
        RTS
tactics_ward_advance:
        LEAX    OBJ_SIZE,X
        CMPX    #object_centers
        BLO     tactics_ward_next
        RTS

formation_pointer:
        JSR     arena_slot_index
        ASLA
        LDX     #formation_leader
        LEAX    A,X
        RTS

formation_finish:
        TST     tactics_enabled
        BEQ     formation_finish_done
        LDU     #objects
formation_follow:
        JSR     formation_pointer
        LDX     ,X
        BEQ     formation_follow_next
        STX     ai_ward
        LEAX    OBJ_MATRIX,X
        LEAY    OBJ_MATRIX,U
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LEAX    OBJ_MATRIX,U
        LDY     #part_parent
        JSR     transpose_words
        LDD     #30*256
        CMPU    ai_ward
        BHI     formation_flank
        LDD     #-30*256
formation_flank:
        STD     ai_goal
        LDD     #4*256
        STD     ai_goal+2
        LDD     #-20*256
        STD     ai_goal+4
        LEAX    OBJ_POS,U
        PSHS    U,X
        LDX     #part_parent
        LDY     #ai_goal
        LDU     #part_relative
        JSR     transform_q4_words
        LDX     ai_ward
        LEAX    OBJ_POS,X
        LDY     ,S
formation_axis:
        LDD     ,U++
        ADDD    ,X
        SUBD    ,Y
        shift_signed 4
        ADDD    OBJ_VEL-OBJ_POS,X
        STD     OBJ_VEL-OBJ_POS,Y
        ADDD    ,Y
        STD     ,Y++
        LEAX    2,X
        CMPU    #part_relative+6
        BLO     formation_axis
        PULS    X,U
formation_follow_next:
        LEAU    OBJ_SIZE,U
        CMPU    #object_centers
        BLO     formation_follow
formation_finish_done:
        RTS

; Store the unscaled camera matrix per canonical object. An escort and its
; ward use the same entry even if the escort sorts before its ward.
formation_compose:
        LDU     <object_ptr
        LBSR    formation_pointer
        LDX     ,X
        BEQ     formation_cache_index
        TFR     X,U
formation_cache_index:
        JSR     arena_slot_index
        STA     formation_slot
        LDB     #MAT_SIZE
        MUL
        LDX     #formation_cache
        ABX
        PSHS    X
        LDA     formation_slot
        LDX     #formation_valid
        TST     A,X
        BEQ     formation_compose_new
        PULS    X
        LDY     #combined_matrix
        LDB     #MAT_SIZE
        JMP     copy_bytes
formation_compose_new:
        INC     A,X
        JSR     compose_object
        PULS    Y
        LDX     #combined_matrix
        LDB     #MAT_SIZE
        JMP     copy_bytes

tactics_strafe:
        JSR     choose_target
        LBEQ    tactics_stop
        JSR     target_delta
        CLR     ai_axis
        LDY     #ai_delta
        LDB     #44
        JSR     hostile_box
        BLS     tactics_strafe_close
        LDX     OBJ_HULL,U
        LDA     HULL_SPEED,X
        LSRA
        LSRA
        STA     ai_axis
        BRA     tactics_steer
tactics_strafe_close:
        LDB     #26
        JSR     hostile_box
        BHI     tactics_steer
        LDA     #-14
        STA     ai_axis
tactics_steer:
        CLR     OBJ_SWEEP,U
        LDA     OBJ_FLAGS,U
        ANDA    #255-PEELING
        STA     OBJ_FLAGS,U
        JMP     hostile_steer

tactics_strafe_move:
        LEAX    OBJ_MATRIX+6,U
        PSHS    X
        LEAX    OBJ_MATRIX,U
        LEAY    OBJ_POS,U
tactics_strafe_axis:
        LDA     #22
        STA     <mul_hi
        LDD     ,X
        JSR     mul_word_u8
        PSHS    D
        ; Add a small alternating vertical jet component.
        LDA     #5
        STA     <mul_hi
        LDA     <flight_step
        BITA    #64
        LDD     6,X
        BEQ     tactics_strafe_vertical
        JSR     negate_word
tactics_strafe_vertical:
        JSR     mul_word_u8
        ADDD    ,S++
        PSHS    D
        LDA     ai_axis
        BPL     tactics_strafe_forward
        NEGA
        STA     <mul_hi
        LDD     12,X
        JSR     negate_word
        BRA     tactics_strafe_radial
tactics_strafe_forward:
        STA     <mul_hi
        LDD     12,X
tactics_strafe_radial:
        JSR     mul_word_u8
        ADDD    ,S++
        shift_signed 3
        STD     OBJ_VEL-OBJ_POS,Y
        ADDD    ,Y
        STD     ,Y++
        LEAX    2,X
        CMPX    ,S
        BLO     tactics_strafe_axis
        PULS    X,PC

tactics_trader:
        JSR     choose_target
        BEQ     tactics_trader_station
        JSR     target_delta
        LDY     #ai_delta
        LDB     #72
        JSR     hostile_box
        BHI     tactics_trader_station
        LDX     #ai_delta
tactics_flee_axis:
        LDD     ,X
        JSR     negate_word
        STD     ,X++
        CMPX    #ai_delta+6
        BLO     tactics_flee_axis
        ; Weave by alternating which side of the escape line we aim for.
        LDD     <ai_delta
        shift_signed 3
        PSHS    D
        LDA     <flight_step
        BITA    #32
        PSHS    CC
        LDD     <ai_delta+4
        shift_signed 3
        PULS    CC
        BEQ     tactics_flee_weave
        JSR     negate_word
tactics_flee_weave:
        ADDD    <ai_delta
        STD     <ai_delta
        PULS    D
        PSHS    D
        LDA     <flight_step
        BITA    #32
        PULS    D
        BNE     tactics_flee_z
        JSR     negate_word
tactics_flee_z:
        ADDD    <ai_delta+4
        STD     <ai_delta+4
        JSR     tactics_station
        BEQ     tactics_flee_commit
        LEAX    OBJ_POS,X
        LEAY    OBJ_POS,U
        PSHS    U
        LDU     #ai_delta
tactics_station_bias:
        LDD     ,X++
        SUBD    ,Y++
        shift_signed 3
        ADDD    ,U
        STD     ,U++
        CMPU    #ai_delta+6
        BLO     tactics_station_bias
        PULS    U
tactics_flee_commit:
        JMP     tactics_steer
tactics_trader_station:
        BSR     tactics_station
        BEQ     tactics_stop
        LEAX    OBJ_POS,X
        JSR     target_delta
        LDY     #ai_delta
        LDB     #48
        JSR     hostile_box
        LBHI    tactics_steer
tactics_stop:
        LDD     #0
        STD     OBJ_VEL,U
        STD     OBJ_VEL+2,U
        STD     OBJ_VEL+4,U
        RTS
tactics_station:
        LDX     #objects
tactics_station_next:
        LDA     OBJ_FLAGS,X
        ANDA    #STATION+INACTIVE
        CMPA    #STATION
        BEQ     tactics_station_done
        LEAX    OBJ_SIZE,X
        CMPX    #object_centers
        BLO     tactics_station_next
        CLRA
        RTS
tactics_station_done:
        TSTA
        RTS

tactics_record_hit:
        PSHS    X,U
        TFR     X,U
        JSR     arena_slot_index
        LDX     #ai_alert
        LDB     #90
        STB     A,X
        PULS    X,U,PC

tactics_age_alerts:
        LDX     #ai_alert
tactics_age_next:
        TST     ,X
        BEQ     tactics_age_advance
        DEC     ,X
tactics_age_advance:
        LEAX    1,X
        CMPX    #ai_alert+N_OBJECTS
        BLO     tactics_age_next
        RTS

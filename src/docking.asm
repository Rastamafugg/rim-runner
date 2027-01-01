; Test the rotating slot inside the station's collision sphere.
station_contact:
        LEAX    OBJ_POS,U
        LDY     #ai_delta
        LDD     <ship_pos
        SUBD    ,X
        STD     ,Y
        LDD     <ship_pos+2
        SUBD    2,X
        STD     2,Y
        LDD     <ship_pos+4
        SUBD    4,X
        STD     4,Y
        LEAX    OBJ_MATRIX+12,U
        JSR     dot_q14
        LBLE    collision_bounce
        STD     <bank_target
        LEAX    OBJ_MATRIX,U
        JSR     dot_q14
        JSR     abs_word
        CMPD    #DOCK_HALF_WIDTH*256
        LBHI    collision_bounce
        LEAX    6,X
        JSR     dot_q14
        JSR     abs_word
        CMPD    #DOCK_HALF_HEIGHT*256
        LBHI    collision_bounce
        LDD     <bank_target
        CMPD    #(DOCK_FACE_Z+DOCK_RANGE)*256
        LBGT    collision_next

        ; Compare the commanded speed squared, including lateral thrust.
        LDA     <throttle
        LBLE    collision_bounce
        TFR     A,B
        MUL
        STD     <bolt_span
        LDA     <move_input
        BPL     dock_speed_x
        NEGA
dock_speed_x:
        TFR     A,B
        MUL
        ADDD    <bolt_span
        STD     <bolt_span
        LDA     <move_input+1
        BPL     dock_speed_y
        NEGA
dock_speed_y:
        TFR     A,B
        MUL
        ADDD    <bolt_span
        CMPD    #DOCK_SPEED_MAX*DOCK_SPEED_MAX
        LBHI    collision_bounce

        LDY     #camera_matrix+6
        LEAX    6,X
        LEAY    6,Y
        JSR     dot_q14
        CMPD    #-DOCK_ALIGN_COS
        LBGT    collision_bounce
        LEAX    -6,X
        LEAY    -6,Y
        JSR     dot_q14
        JSR     abs_word
        CMPD    #DOCK_ALIGN_COS
        LBLO    collision_bounce
        LDD     <bank_target
        CMPD    #DOCK_INNER_Z*256
        LBGT    collision_next

        ; Cross the inner plane from the mouth side on this step.
        LEAX    6,X
        LDY     #ship_vel
        JSR     dot_q14
        STD     <bolt_span
        LDD     <bank_target
        SUBD    <bolt_span
        CMPD    #DOCK_INNER_Z*256
        LBLE    collision_bounce
dock_ship:
        IF TARGET_COCO3
        TST     docked_available
        BEQ     dock_legacy
        TST     scenario_active
        BNE     dock_legacy
        JSR     dock_request
        LBCS    collision_bounce
dock_legacy:
        ENDC
        LDD     dock_count
        ADDD    #1
        STD     dock_count
        LDA     #SHIELD_MAX
        STA     <shield_fwd
        STA     <shield_aft
        LDA     #ENERGY_MAX
        STA     <laser_energy
        LDA     #DOCK_FLASH_STEPS
        STA     dock_frames
        CLR     impact_frames
        CLR     <shield_flash
        CLR     <hit_flash
        CLR     <laser_timer
        CLR     <target_lock
        CLR     <throttle
        CLR     <roll_rate
        CLR     <pitch_rate

        ; Put the ship on the same axis, facing the slot with thrust idle.
        LEAX    OBJ_MATRIX,U
        LDY     #camera_matrix
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LDX     #camera_matrix
        JSR     reverse_heading
        JSR     refresh_camera_q7
        LEAX    OBJ_MATRIX+12,U
        LEAY    OBJ_POS,U
        LDU     #ship_pos
dock_retry_axis:
        LDD     ,X++
        STD     <q14_factor
        LDD     #DOCK_RETRY_Z*256
        JSR     multiply_q14
        JSR     wide_start
        JSR     round_q14_sum
        ADDD    ,Y++
        PSHS    D
        SUBD    ,U
        STD     <ai_delta-ship_pos,U
        PULS    D
        STD     ,U++
        CMPU    #ship_pos+6
        BLO     dock_retry_axis
        LDX     #system_pos
        LDY     #ai_delta
        JSR     system_move_axis
        JMP     dock_sound


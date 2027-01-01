; C is column 3, row 0. Consume the edge even in observer mode.
rcs_input:
        LDB     #$F7
        STB     PIA0_B
        LDB     PIA0_A
        BITB    #1
        BNE     rcs_key_release
        TST     rcs_key_latch
        BNE     rcs_input_done
        INC     rcs_key_latch
        TST     god_mode
        BNE     rcs_input_done
        LDA     rcs_mode
        EORA    #1
        STA     rcs_mode
        BNE     rcs_input_decouple
        JSR     rcs_measure_speed
        LDX     #rcs_throttle_limits
        CLRA
rcs_recouple_speed:
        PSHS    A
        LDD     <wide_sum
        CMPD    ,X
        BNE     rcs_recouple_limit
        LDD     <wide_sum+2
        CMPD    2,X
rcs_recouple_limit:
        PULS    A
        BLO     rcs_recouple_throttle
        LEAX    4,X
        INCA
        CMPA    #8
        BLO     rcs_recouple_speed
rcs_recouple_throttle:
        STA     <throttle
        LDA     #48
        STA     rcs_blend
        RTS
rcs_input_decouple:
        CLR     rcs_blend
        RTS
rcs_key_release:
        CLR     rcs_key_latch
rcs_input_done:
        RTS

rcs_reset:
        CLR     rcs_mode
        CLR     rcs_blend
        LDD     #0
        STD     ship_vel_world
        STD     ship_vel_world+2
        STD     ship_vel_world+4
        LDD     #4              ; (2 * 256)^2 in Q16.16
        STD     rcs_speed_sq
        LDD     #0
        STD     rcs_speed_sq+2
        RTS

rcs_possess:
        JSR     rcs_reset
        LDX     OBJ_HULL,U
        LDA     HULL_SPEED,X
        BEQ     rcs_possess_drive
        TFR     A,B
        MUL
        ; Descriptors store speed in 1/32 world unit per frame.
        ; Scale speed squared by 64 into a doubleword.
        PSHS    D
        TFR     A,B
        CLRA
        LSRB
        LSRB
        STD     rcs_speed_sq
        PULS    D
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        STD     rcs_speed_sq+2
rcs_possess_drive:
        JSR     rrm3_object_row
        BCC     rcs_input_done
        LDX     OBJ_HULL,U
        LDA     HULL_CLASS_DRIVE,X
        ANDA    #$0C
        CMPA    #$04
        BNE     rcs_input_done
        INC     rcs_mode
        LDD     OBJ_VEL,U
        STD     ship_vel_world
        LDD     OBJ_VEL+2,U
        STD     ship_vel_world+2
        LDD     OBJ_VEL+4,U
        STD     ship_vel_world+4
        RTS

; D is the current nose-coupled target for the axis at U. Approach it over
; successive frames after the toggle, preserving the initial world velocity.
rcs_coupled_axis:
        TST     god_mode
        BNE     rcs_input_done
        TST     rcs_blend
        BEQ     rcs_store_coupled
        SUBD    ship_vel_world-ship_pos,U
        shift_signed 3
        ADDD    ship_vel_world-ship_pos,U
rcs_store_coupled:
        STD     ship_vel_world-ship_pos,U
        RTS

rcs_thrust:
        LDA     <keys
        ANDA    #THROTTLE_UP+THROTTLE_DOWN
        CLRB
        CMPA    #THROTTLE_UP
        BNE     rcs_reverse_key
        LDB     #4
rcs_reverse_key:
        CMPA    #THROTTLE_DOWN
        BNE     rcs_forward_ready
        LDB     #-4
rcs_forward_ready:
        STB     <move_input+2
        LDD     <move_input
        STD     dust_velocity
        LDA     <move_input+2
        STA     dust_velocity+2
        LDA     <camera_dirty
        BPL     rcs_basis_ready
        JSR     refresh_camera_q7
rcs_basis_ready:
        LDA     <move_input
        ORA     <move_input+1
        ORA     <move_input+2
        BEQ     rcs_integrate
        LDX     #transpose
        LDY     #move_input
        LDU     #ship_vel_world
rcs_thrust_axis:
        JSR     dot3
        shift_signed 3
        ADDD    ,U
        STD     ,U++
        LEAX    3,X
        CMPU    #ship_vel_world+6
        BLO     rcs_thrust_axis
rcs_speed_check:
        BSR     rcs_measure_speed
        LDD     <wide_sum
        CMPD    rcs_speed_sq
        BLO     rcs_integrate
        BHI     rcs_limit_speed
        LDD     <wide_sum+2
        CMPD    rcs_speed_sq+2
        BLS     rcs_integrate
rcs_limit_speed:
        ; Scale all three components together until the squared length fits.
        LDU     #ship_vel_world
rcs_limit_axis:
        LDD     ,U
        shift_signed 4
        PSHS    D
        LDD     ,U
        SUBD    ,S++
        STD     ,U++
        CMPU    #ship_vel_world+6
        BLO     rcs_limit_axis
        BRA     rcs_speed_check

rcs_measure_speed:
        LDX     #ship_vel_world
        LDD     ,X++
        STD     <q14_factor
        JSR     multiply_q14
        JSR     wide_start
rcs_speed_axis:
        LDD     ,X++
        STD     <q14_factor
        JSR     multiply_q14
        JSR     wide_add
        CMPX    #ship_vel_world+6
        BLO     rcs_speed_axis
        RTS
rcs_integrate:
        LDU     #ship_pos
rcs_move_axis:
        LDD     ship_vel_world-ship_pos,U
        STD     <ship_vel-ship_pos,U
        ADDD    ,U
        STD     ,U++
        CMPU    #ship_pos+6
        BLO     rcs_move_axis
        JMP     translation_done

; Squared halfway points between the classic throttle's Q8.8 speeds.
rcs_throttle_limits:
        FDB 0,1024,0,9216,0,25600,0,50176,1,17408,1,58368,2,41984,3,33792

; Zero the half-open range [X,Y).
clear_track2_range:
        CLR     ,X+
        PSHS    Y
        CMPX    ,S++
        BLO     clear_track2_range
        RTS

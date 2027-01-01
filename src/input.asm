input_scan:
        LDX     #flight_keys
        LBSR    scan_key_group
        STA     <keys
        LBSR    scan_key_group
        STA     <keys_extra
        LBSR    scan_key_group
        LDB     engine_key_latch
        STA     engine_key_latch
        COMB
        PSHS    B
        ANDA    ,S+
        PSHS    A
        JSR     observer_input
        PULS    A
        BITA    #EASY_MODE_KEY
        BEQ     input_impulse
        PSHS    A
        LDA     <easy_mode
        EORA    #1
        STA     <easy_mode
        JSR     easy_mode_sound
        PULS    A
input_impulse:
        BITA    #IMPULSE_KEY
        BEQ     input_lod
        INC     impulse_step
input_lod:
        BITA    #LOD_KEY
        BEQ     input_view
        PSHS    A
        INC     <lod_level
        LDA     <lod_level
        CMPA    #LOD_LEVELS
        BLO     input_lod_done
        CLR     <lod_level
input_lod_done:
        PULS    A
input_view:
        BITA    #VIEW_KEY
        BEQ     input_throttle_keys
        TST     god_mode
        BNE     input_throttle_keys
        INC     view_size_mode
        LDA     view_size_mode
        CMPA    #3
        BLO     input_sync_view
        CLR     view_size_mode
input_sync_view:
        JSR     sync_view_mode
input_throttle_keys:
        ; The CoCo maps plus to Shift-semicolon.
        LDB     #$DF            ; column 5, row 5: minus
        STB     PIA0_B
        LDB     PIA0_A
        BITB    #$20
        BNE     input_plus
        LDA     <keys
        ORA     #THROTTLE_DOWN
        STA     <keys
input_plus:
        LDB     #$7F            ; column 7, row 6: Shift
        STB     PIA0_B
        LDB     PIA0_A
        BITB    #$40
        BNE     input_shift_release
        LDB     #$F7            ; column 3, row 5: semicolon
        STB     PIA0_B
        LDB     PIA0_A
        BITB    #$20
        BNE     input_shift_alone
        LDA     #2              ; suppress the whole Shift-semicolon gesture
        STA     shift_latch
        LDA     <keys
        ORA     #THROTTLE_UP
        STA     <keys
        BRA     input_map_turn
input_shift_alone:
        TST     shift_latch
        BNE     input_map_turn
        INC     shift_latch
        BRA     input_map_turn
input_shift_release:
        LDA     shift_latch
        CLR     shift_latch
        CMPA    #1
        BNE     input_map_turn
        TST     god_mode
        BNE     input_map_turn
        LDA     yaw_mode
        EORA    #1
        STA     yaw_mode
input_map_turn:
        TST     god_mode
        BNE     input_done
        TST     yaw_mode
        BEQ     input_done
        LDB     <keys
        PSHS    B
        LDA     <keys_extra
        ANDA    #YAW_LEFT+YAW_RIGHT
        ASLA
        ASLA
        ANDB    #255-ROLL_LEFT-ROLL_RIGHT
        PSHS    B
        ORA     ,S+
        STA     <keys
        PULS    A
        ANDA    #ROLL_LEFT+ROLL_RIGHT
        LSRA
        LSRA
        LDB     <keys_extra
        ANDB    #255-YAW_LEFT-YAW_RIGHT
        PSHS    B
        ORA     ,S+
        STA     <keys_extra
input_done:
        IF TARGET_COCO3
        JSR     rcs_input
        ENDC
        LDB     #$FF
        STB     PIA0_B
        RTS

; Active-low column select, active-low row mask, action bit.
scan_key_group:
        CLRA
scan_key:
        LDB     ,X+
        BEQ     scan_done
        STB     PIA0_B
        LDB     PIA0_A
        BITB    ,X+
        BNE     scan_skip
        ORA     ,X
scan_skip:
        LEAX    1,X
        BRA     scan_key
scan_done:
        RTS

flight_keys:
        FCB $7F,$04,PITCH_UP,$F7,$08,PITCH_UP       ; W, Up
        FCB $F7,$04,PITCH_DOWN,$EF,$08,PITCH_DOWN   ; S, Down
        FCB $FD,$01,ROLL_LEFT,$DF,$08,ROLL_LEFT     ; A, Left
        FCB $EF,$01,ROLL_RIGHT,$BF,$08,ROLL_RIGHT   ; D, Right
        FCB $FD,$04,THROTTLE_UP,$DF,$01,THROTTLE_DOWN ; Q, E
        FCB $7F,$08,FIRE                           ; Space
        FCB 0
        FCB $FB,$08,YAW_LEFT,$FE,$08,YAW_RIGHT      ; Z, X
        FCB $DF,$02,SLIDE_LEFT,$EF,$02,SLIDE_RIGHT  ; M, L
        FCB $FD,$02,SLIDE_UP,$F7,$02,SLIDE_DOWN     ; I, K
        FCB $BF,$04,DISK_SAVE_KEY,$BF,$02,DISK_LOAD_KEY ; V, N
        FCB 0
        FCB $7F,$02,LOD_KEY,$FB,$02,IMPULSE_KEY ; O, J
        FCB $FB,$04,EASY_MODE_KEY,$BF,$01,FINE_ROLL_KEY ; R, F
        FCB $7F,$01,GOD_KEY,$EF,$04,SELECT_KEY ; G, T
        FCB $DF,$04,VIEW_KEY ; U
        FCB 0

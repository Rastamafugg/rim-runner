input_scan:
        LDX     #flight_keys
        BSR     scan_key_group
        STA     <keys
        BSR     scan_key_group
        STA     <keys_extra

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
        BNE     input_done
        LDB     #$F7            ; column 3, row 5: semicolon
        STB     PIA0_B
        LDB     PIA0_A
        BITB    #$20
        BNE     input_done
        LDA     <keys
        ORA     #THROTTLE_UP
        STA     <keys
input_done:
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
        FCB $FB,$02,SLIDE_LEFT,$EF,$02,SLIDE_RIGHT  ; J, L
        FCB $FD,$02,SLIDE_UP,$F7,$02,SLIDE_DOWN     ; I, K
        FCB $BF,$04,DISK_SAVE_KEY,$BF,$02,DISK_LOAD_KEY ; V, N
        FCB 0

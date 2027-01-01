wait_frame:
        PSHS    U
        LDY     #dock_present
        JSR     call_engine
        PULS    U,PC

dock_clear:
        PSHS    U
        LDU     #FB_WINDOW
        LDY     #clear_full_page
        JSR     call_engine
        PULS    U,PC

; Return the ABI directional/confirm/back mask and retain the raw key for UI.
poll_input:
        PSHS    U
        CLR     dock_key
        LDX     #dock_key_map
dock_scan_key:
        LDD     ,X++
        BEQ     dock_scan_release
        STA     PIA0_B
        BITB    PIA0_A
        BEQ     dock_scan_pressed
        LEAX    2,X
        BRA     dock_scan_key
dock_scan_pressed:
        LDA     ,X
        CMPA    dock_key_latch
        BEQ     dock_scan_held
        STA     dock_key_latch
        STA     dock_key
        LDA     1,X
        BRA     dock_scan_done
dock_scan_release:
        CLR     dock_key_latch
dock_scan_held:
        CLRA
dock_scan_done:
        LDB     #$FF
        STB     PIA0_B
        PULS    U,PC

dock_key_map:
        FCB $FD,$10,'1,0,$FB,$10,'2,0,$F7,$10,'3,0
        FCB $EF,$10,'4,0,$DF,$10,'5,0,$BF,$10,'6,0,$7F,$10,'7,0
        FCB $7F,$04,'W,1,$F7,$08,'W,1,$F7,$04,'S,2,$EF,$08,'S,2
        FCB $FD,$01,'A,4,$DF,$08,'A,4,$EF,$01,'D,8,$BF,$08,'D,8
        FCB $FE,$40,13,16,$7F,$08,32,16,$FB,$02,'J,16
        FCB $FB,$01,'B,32,$FB,$40,'B,32,$BF,$01,'F,0
        FDB 0

; Draw a zero-terminated string at pixel (A,B) in the back buffer.
draw_text:
        PSHS    U
        CMPB    #187
        BHI     text_done
        STA     dock_text_x
        LDA     #FB_STRIDE
        MUL
        ADDD    #FB_WINDOW
        TFR     D,U
text_char:
        LDB     ,X+
        BEQ     text_done
        SUBB    #32
        CMPB    #63
        BLS     text_index
        LDB     #'?-32
text_index:
        LDA     #6
        MUL
        LDY     #dock_font
        LEAY    D,Y
        PSHS    U,X
        LDA     #6
        STA     dock_glyph
        LDB     dock_text_x
        LSRB
        LSRB
        LEAU    B,U
text_row:
        LDB     ,Y+
        LDX     #text_nibbles
        LDA     B,X
        LDB     dock_color
        MUL                     ; encoded pixels use bit pairs 0,2,4,6
        TFR     B,A
        LDB     dock_text_x
        ANDB    #3
        BEQ     text_aligned
        PSHS    B
        CLRB
text_shift:
        LSRA
        RORB
        LSRA
        RORB
        DEC     ,S
        BNE     text_shift
        ORA     ,U
        STA     ,U
        LDA     dock_text_x
        CMPA    #252
        BHS     text_shift_done
        ORB     1,U
        STB     1,U
text_shift_done:
        LEAS    1,S
        BRA     text_next_row
text_aligned:
        ORA     ,U
        STA     ,U
text_next_row:
        LEAU    FB_STRIDE,U
        DEC     dock_glyph
        BNE     text_row
        PULS    U,X
        LDA     dock_text_x
        ADDA    #4
        BCS     text_done
        STA     dock_text_x
        BRA     text_char
text_done:
        PULS    U,PC

text_nibbles:
        FCB $00,$01,$04,$05,$10,$11,$14,$15,$40,$41,$44,$45,$50,$51,$54,$55
dock_font:
        FCB     0,0,0,0,0,0 ; ASCII 32
        FCB     4,4,4,4,0,4 ; ASCII 33
        FCB     10,10,10,0,0,0 ; ASCII 34
        FCB     10,14,10,14,10,0 ; ASCII 35
        FCB     4,14,12,6,14,4 ; ASCII 36
        FCB     10,2,10,8,10,8 ; ASCII 37
        FCB     4,10,14,12,10,12 ; ASCII 38
        FCB     4,4,0,0,0,0 ; ASCII 39
        FCB     2,4,4,4,4,2 ; ASCII 40
        FCB     8,4,4,4,4,8 ; ASCII 41
        FCB     0,10,4,10,0,0 ; ASCII 42
        FCB     0,4,14,4,0,0 ; ASCII 43
        FCB     0,0,0,4,4,8 ; ASCII 44
        FCB     0,0,14,0,0,0 ; ASCII 45
        FCB     0,0,0,0,4,0 ; ASCII 46
        FCB     2,2,4,4,8,8 ; ASCII 47
        FCB     4,10,10,10,10,4 ; ASCII 48
        FCB     4,12,4,4,4,14 ; ASCII 49
        FCB     4,10,2,4,8,14 ; ASCII 50
        FCB     12,2,2,2,10,12 ; ASCII 51
        FCB     10,10,14,2,2,2 ; ASCII 52
        FCB     14,8,12,2,2,12 ; ASCII 53
        FCB     4,8,12,10,10,4 ; ASCII 54
        FCB     14,2,2,4,8,8 ; ASCII 55
        FCB     4,10,4,10,10,4 ; ASCII 56
        FCB     4,10,10,6,2,4 ; ASCII 57
        FCB     0,0,4,0,4,0 ; ASCII 58
        FCB     0,0,4,0,4,8 ; ASCII 59
        FCB     2,4,8,8,4,2 ; ASCII 60
        FCB     0,14,0,14,0,0 ; ASCII 61
        FCB     8,4,2,2,4,8 ; ASCII 62
        FCB     4,10,2,4,0,4 ; ASCII 63
        FCB     4,10,14,12,8,4 ; ASCII 64
        FCB     4,10,10,14,10,10 ; ASCII 65
        FCB     12,10,10,12,10,12 ; ASCII 66
        FCB     6,8,8,8,8,6 ; ASCII 67
        FCB     12,10,10,10,10,12 ; ASCII 68
        FCB     14,8,12,8,8,14 ; ASCII 69
        FCB     14,8,12,8,8,8 ; ASCII 70
        FCB     6,8,10,10,10,6 ; ASCII 71
        FCB     10,10,10,14,10,10 ; ASCII 72
        FCB     14,4,4,4,4,14 ; ASCII 73
        FCB     2,2,2,10,10,4 ; ASCII 74
        FCB     10,10,12,10,10,10 ; ASCII 75
        FCB     8,8,8,8,8,14 ; ASCII 76
        FCB     10,14,14,10,10,10 ; ASCII 77
        FCB     10,14,14,14,10,10 ; ASCII 78
        FCB     4,10,10,10,10,4 ; ASCII 79
        FCB     12,10,10,12,8,8 ; ASCII 80
        FCB     4,10,10,10,14,6 ; ASCII 81
        FCB     12,10,10,12,10,10 ; ASCII 82
        FCB     6,8,12,2,2,12 ; ASCII 83
        FCB     14,4,4,4,4,4 ; ASCII 84
        FCB     10,10,10,10,10,14 ; ASCII 85
        FCB     10,10,10,10,10,4 ; ASCII 86
        FCB     10,10,10,14,14,10 ; ASCII 87
        FCB     10,10,4,10,10,10 ; ASCII 88
        FCB     10,10,10,4,4,4 ; ASCII 89
        FCB     14,2,2,4,8,14 ; ASCII 90
        FCB     6,4,4,4,4,6 ; ASCII 91
        FCB     8,8,4,4,2,2 ; ASCII 92
        FCB     12,4,4,4,4,12 ; ASCII 93
        FCB     4,10,0,0,0,0 ; ASCII 94
        FCB     0,0,0,0,0,14 ; ASCII 95
dock_font_end:

; Format unsigned D, signed A, or the four bytes at dock_number at (dock_pixel,dock_row).
draw_u16_dec:
        STD     dock_number+2
        CLRA
        CLRB
        STD     dock_number
        BRA     draw_u32_dec
draw_s8_dec:
        TSTA
        BPL     draw_u8_dec
        NEGA
        PSHS    A
        LDX     #dock_minus
        LDD     dock_pixel
        JSR     draw_text
        LDA     dock_pixel
        ADDA    #4
        STA     dock_pixel
        PULS    A
draw_u8_dec:
        TFR     A,B
        CLRA
        BRA     draw_u16_dec
draw_u32_dec:
        PSHS    U
        LDX     #dock_digits
        LDD     #$3030
        LDB     #5
dec_clear:
        STA     ,X+
        STA     ,X+
        DECB
        BNE     dec_clear
        CLR     ,X
        LDA     #32
        STA     dock_glyph
dec_bit:
        ASL     dock_number+3
        ROL     dock_number+2
        ROL     dock_number+1
        ROL     dock_number
        LDX     #dock_digits+10
dec_digit:
        LDA     ,-X
        ANDA    #15
        ROLA
        CMPA    #10
        BLO     dec_no_carry
        SUBA    #10
        ORCC    #1
        BRA     dec_save_carry
dec_no_carry:
        ANDCC   #$FE
dec_save_carry:
        TFR     CC,B
        ORA     #$30
        STA     ,X
        CMPX    #dock_digits
        BLS     dec_next
        TFR     B,CC
        BRA     dec_digit
dec_next:
        DEC     dock_glyph
        BNE     dec_bit
dec_skip:
        CMPX    #dock_digits+9
        BHS     dec_draw
        LDA     ,X+
        CMPA    #'0
        BEQ     dec_skip
        LEAX    -1,X
dec_draw:
        LDD     dock_pixel
        JSR     draw_text
        PULS    U,PC
dock_minus:
        FCC "-"
        FCB 0

; Clear the scratch area after validating the entire image before entry.
dock_run_overlay:
        LDX     #DOCK_OVERLAY
        LDD     ,X
        CMPD    #$5252
        BNE     dock_overlay_bad
        LDD     2,X
        CMPD    #$4F31
        BNE     dock_overlay_bad
        LDA     dock_pending_app
        DECA
        CMPA    4,X
        BNE     dock_overlay_bad
        LDA     5,X
        CMPA    #1
        BNE     dock_overlay_bad
        LDD     14,X
        BNE     dock_overlay_bad
        LDD     6,X
        CMPD    dock_app_bytes
        BNE     dock_overlay_bad
        CMPD    #17
        BLO     dock_overlay_bad
        CMPD    #18*256
        BHI     dock_overlay_bad
        SUBD    #1
        INCA
        CMPA    dock_saved_qty
        BNE     dock_overlay_bad
        LDD     8,X
        CMPD    #16
        BLO     dock_overlay_bad
        CMPD    6,X
        BHS     dock_overlay_bad
        LDD     6,X
        ADDD    #DOCK_OVERLAY
        ADDD    10,X
        BCS     dock_overlay_bad
        CMPD    #$8000
        BHI     dock_overlay_bad
        STD     dock_zero_end
        LDY     6,X
        LEAY    -16,Y
        LEAX    16,X
        CLRA
        CLRB
dock_overlay_checksum:
        ADDB    ,X+
        ADCA    #0
        LEAY    -1,Y
        BNE     dock_overlay_checksum
        CMPD    DOCK_OVERLAY+12
        BNE     dock_overlay_bad
dock_overlay_clear:
        CMPX    dock_zero_end
        BHS     dock_overlay_enter
        CLR     ,X+
        BRA     dock_overlay_clear
dock_overlay_enter:
        LDA     dock_pending_app
        STA     active_overlay
        LDD     DOCK_OVERLAY+8
        LDX     #DOCK_OVERLAY
        JSR     D,X
        RTS
dock_overlay_bad:
        LDA     #DISK_FORMAT
        STA     dock_error
        CLRA
        RTS

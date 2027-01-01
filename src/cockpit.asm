        IF ASSET_PASS
        IF TARGET_COCO3
cockpit_decode_both:
        ELSE
cockpit_init:
        ENDC
        LDU     #FB0+VIEW_SIZE
        BSR     cockpit_decode_page
        LDU     #FB1+VIEW_SIZE
        IF TARGET_COCO3
        BRA     cockpit_decode_page
        ELSE
        BSR     cockpit_decode_page
        LDA     #1
        STA     cockpit_capture
        LDX     #FB0
        LBRA    cockpit_copy
        ENDC
cockpit_decode_page:
        LDX     #cockpit_bitmap
        LDY     #cockpit_bitmap_end
cockpit_decode:
        LDB     ,X+
        CMPB    #$C0
        BHS     cockpit_match
        CMPB    #$80
        BHS     cockpit_repeat
        CMPB    #$40
        BHS     cockpit_zero
cockpit_literal:
        LDA     ,X+
        STA     ,U+
        DECB
        BPL     cockpit_literal
        BRA     cockpit_packet_end
cockpit_repeat:
        LDA     ,X+
        BRA     cockpit_run_setup
cockpit_zero:
        CLRA
cockpit_run_setup:
        ANDB    #$3F
cockpit_run:
        STA     ,U+
        DECB
        BPL     cockpit_run
        BRA     cockpit_packet_end
cockpit_match:
        PSHS    Y,B
        TFR     B,A
        ANDA    #3
        LDB     ,X+
        COMA
        COMB
        LEAY    D,U
        PULS    B
        ANDB    #$3C
        LSRB
        LSRB
        ADDB    #2
cockpit_match_copy:
        LDA     ,Y+
        STA     ,U+
        DECB
        BPL     cockpit_match_copy
        PULS    Y
cockpit_packet_end:
        PSHS    Y
        CMPX    ,S++
        BLO     cockpit_decode
        RTS

        ENDC
        IF HOT_PASS
cockpit_render:
        TST     god_mode
        LBNE    cockpit_scan
        LBSR    cockpit_restore
        LDA     #44
        STA     <draw_x1
        LDA     <throttle
        ASLA
        ADDA    <throttle
        ADDA    #44
        STA     <draw_x2
        LDA     #156
        STA     <draw_y1
        JSR     draw_hline

        LDA     camera_matrix_q7+5
        JSR     gauge_offset
        TFR     A,B
        LDA     #42
        STA     <draw_x1
        LDA     #44
        STA     <draw_x2
        STB     <draw_y1
        JSR     draw_hline
        LDA     camera_matrix_q7+3
        JSR     gauge_offset
        TFR     A,B
        LDA     #57
        STA     <draw_x1
        LDA     #59
        STA     <draw_x2
        STB     <draw_y1
        JSR     draw_hline

        TST     <easy_mode
        BEQ     cockpit_yaw_mode
        LDD     #36*256+172
        STD     <draw_x1
        LDA     #37
        STA     <draw_x2
        JSR     draw_hline
        LDD     #36*256+173
        STD     <draw_x1
        JSR     draw_hline
cockpit_yaw_mode:
        TST     yaw_mode
        BEQ     cockpit_energy
        LDD     #61*256+172
        STD     <draw_x1
        LDA     #63
        STA     <draw_x2
        JSR     draw_hline
        LDD     #61*256+173
        STD     <draw_x1
        JSR     draw_hline
cockpit_energy:
        LDA     <laser_energy
        BEQ     cockpit_radar
        ADDA    #211
        STA     <draw_x2
        LDA     #212
        LDB     #156
        STD     <draw_x1
        JSR     draw_hline

cockpit_radar:
        LDA     <shield_fwd
        LDB     #169
        BSR     shield_bar
        LDA     <shield_aft
        LDB     #179
        BSR     shield_bar
cockpit_scan:
        CLR     <scanner_contacts
        LDY     #object_centers
        LDU     #objects
scanner_loop:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE
        BNE     scanner_next
        INC     <scanner_contacts
        TST     god_mode
        BNE     scanner_next
        PSHS    U,Y
        LBSR    scanner_contact
        PULS    U,Y
scanner_next:
        LEAY    6,Y
        LEAU    OBJ_SIZE,U
        CMPU    #objects+N_OBJECTS*OBJ_SIZE
        BLO     scanner_loop
        TST     god_mode
        LBNE    reticle_observer
        JMP     cockpit_reticle

shield_bar:
        TSTA
        BEQ     shield_bar_done
        ADDA    #211
        STA     <draw_x2
        LDA     #212
        STD     <draw_x1
        JMP     draw_hline
shield_bar_done:
        RTS

; Restore only bytes touched by dynamic instruments. The static image in
; both pages remains intact, including the scanner grid under the contacts.
cockpit_restore:
        CLR     cockpit_capture
        LDX     <back_buf
cockpit_copy:
        LDU     #COCKPIT_RESTORE_RAM
        PSHS    X
        LEAX    156*32+4,X
        BSR     restore_bar
        LEAX    17,X
        BSR     restore_bar
        LEAX    13*32-5,X
        BSR     restore_bar
        LEAX    10*32-5,X
        BSR     restore_bar
        LDX     ,S
        LEAX    172*32+4,X
        BSR     restore_indicator
        LEAX    31,X
        BSR     restore_indicator
        LDX     ,S
        LEAX    171*32+5,X
restore_attitude:
        LDB     #3
        BSR     restore_run
        LEAX    29,X
        CMPU    #COCKPIT_RESTORE_RAM+46
        BLO     restore_attitude

        PULS    X
        LEAX    154*32+12,X
restore_scanner:
        TST     cockpit_capture
        BNE     capture_scanner
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        BRA     restore_scanner_next
capture_scanner:
        LDB     #8
        BSR     restore_run
restore_scanner_next:
        LEAX    24,X
        CMPU    #COCKPIT_RESTORE_RAM+COCKPIT_RESTORE_SIZE
        BLO     restore_scanner
        RTS

restore_bar:
        LDB     #5
        BRA     restore_run
restore_indicator:
        LDB     #1
restore_run:
        TST     cockpit_capture
        BNE     capture_byte
restore_byte:
        LDA     ,U+
        STA     ,X+
        DECB
        BNE     restore_byte
        RTS
capture_byte:
        LDA     ,X+
        STA     ,U+
        DECB
        BNE     capture_byte
        RTS

gauge_offset:
        ASRA
        ASRA
        ASRA
        ASRA
        ASRA
        ADDA    #175
        RTS

; Camera-space x/z map onto the scanner plane; camera-space y
; extends the stalk above or below the base contact.
scanner_contact:
        LDD     4,Y
        TFR     A,B             ; Q4 depth divided by 16 world units
        CMPB    #-7
        BGE     scanner_depth_upper
        LDB     #-7
scanner_depth_upper:
        CMPB    #7
        BLE     scanner_depth_set
        LDB     #7
scanner_depth_set:
        NEGB
        ADDB    #169
        STB     <draw_y1
        LDD     ,Y
        ; Clamp before scaling to keep distant contacts inside the ellipse.
        CMPD    #-120*16
        BGE     scanner_x_upper
        LDD     #-120*16
scanner_x_upper:
        CMPD    #120*16
        BLE     scanner_x_scale
        LDD     #120*16
scanner_x_scale:
        ASLB
        ROLA
        ASLB
        ROLA
        TFR     A,B             ; Q4 x divided by four world units
        ADDB    #128
        STB     <hud_value
        STB     <draw_x1
        LDD     2,Y
        ASLB
        ROLA
        TFR     A,B             ; Q4 y divided by eight world units
        SEX
        CMPD    #-8
        BGE     scanner_upper
        LDB     #-8
scanner_upper:
        CMPD    #8
        BLE     scanner_top
        LDB     #8
scanner_top:
        NEGB
        ADDB    <draw_y1
        STB     <draw_y2
        JSR     draw_vline
        ; draw_vline sorts endpoints; recover the head from the altitude.
        LDB     <draw_y1
        LDA     2,Y
        BPL     scanner_head
        LDB     <draw_y2
scanner_head:
        STB     <draw_y1
        LDA     <hud_value
        INCA
        STA     <draw_x2
        SUBA    #2
        STA     <draw_x1
        JMP     draw_hline
cockpit_reticle:
        LDX     #reticle_segments
reticle_segment:
        LDD     ,X++
        BEQ     reticle_lock
        STD     <draw_x1
        LDD     ,X++
        STD     <draw_x2
        PSHS    X
        JSR     draw_line
        PULS    X
        BRA     reticle_segment
reticle_lock:
        TST     <target_lock
        BEQ     reticle_done
        LDD     #(CX-10)*256+(CY-10)
        STD     <draw_x1
        LDA     #CX+10
        STA     <draw_x2
        JSR     draw_line
        LDD     #(CX-10)*256+(CY+10)
        STD     <draw_x1
        LDA     #CX+10
        STA     <draw_x2
        JMP     draw_line
reticle_observer:
        JSR     undo_flag
        ; Four pixels in the upper-left corner identify observer mode.
        LDX     <back_buf
        LDA     ,X
        ORA     #$F0
        STA     ,X
        LDA     select_slot
        JSR     observer_slot
        BNE     reticle_done
        LDB     #6
        MUL
        LDX     #object_centers
        ABX
        LDD     4,X
        CMPD    #NEAR_Z*16
        BLE     reticle_done
        JSR     project_center
        BCS     reticle_done
        LDD     <project_xy+2
        SUBD    #9
        BSR     observer_bracket
        LDD     <project_xy+2
        ADDD    #9
observer_bracket:
        STD     <clip_p0+2
        STD     <clip_p1+2
        LDD     <project_xy
        SUBD    #9
        STD     <clip_p0
        ADDD    #18
        STD     <clip_p1
        JMP     clip_draw_line
reticle_done:
        RTS

reticle_segments:
        FCB CX-7,CY,CX-3,CY
        FCB CX+3,CY,CX+7,CY
        FCB CX,CY-7,CX,CY-3
        FCB CX,CY+3,CX,CY+7
        FDB 0
        ENDC

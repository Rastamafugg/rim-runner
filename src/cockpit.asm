        IF ASSET_PASS
        IF TARGET_COCO3
cockpit_decode_both:
        LDA     #FB0/256
        JSR     map_video_page
        BSR     cockpit_decode_page
        LDA     #FB1/256
        JSR     map_video_page
        BSR     cockpit_decode_page
        LDA     <back_buf
        JMP     map_video_page
        ELSE
cockpit_init:
        LDU     #FB0+VIEW_SIZE
        BSR     cockpit_decode_page
        LDU     #FB1+VIEW_SIZE
        BSR     cockpit_decode_page
        LDA     #1
        STA     cockpit_capture
        LDX     #FB0
        LBRA    cockpit_copy
        ENDC
cockpit_decode_page:
        LDX     #cockpit_bitmap
        IF TARGET_COCO3
        LDU     #FB_WINDOW+VIEW_SIZE
        LDY     #cockpit_nibbles
        ELSE
        LDY     #cockpit_bitmap_end
        ENDC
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
        IF TARGET_COCO3
        PSHS    B
        BSR     cockpit_expand
        STD     ,U++
        PULS    B
        ELSE
        STA     ,U+
        ENDC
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
        IF TARGET_COCO3
        PSHS    B
        BSR     cockpit_expand
cockpit_color_run:
        STD     ,U++
        DEC     ,S
        BPL     cockpit_color_run
        LEAS    1,S
        BRA     cockpit_packet_end
        ELSE
cockpit_run:
        STA     ,U+
        DECB
        BPL     cockpit_run
        BRA     cockpit_packet_end
        ENDC
cockpit_match:
        PSHS    Y,B
        TFR     B,A
        ANDA    #3
        LDB     ,X+
        COMA
        COMB
        IF TARGET_COCO3
        ASLB
        ROLA
        ENDC
        LEAY    D,U
        PULS    B
        ANDB    #$3C
        LSRB
        LSRB
        ADDB    #2
cockpit_match_copy:
        IF TARGET_COCO3
        PSHS    B
        LDD     ,Y++
        STD     ,U++
        PULS    B
        ELSE
        LDA     ,Y+
        STA     ,U+
        ENDC
        DECB
        BPL     cockpit_match_copy
        PULS    Y
cockpit_packet_end:
        IF TARGET_COCO3
        CMPX    #cockpit_bitmap_end
        ELSE
        PSHS    Y
        CMPX    ,S++
        ENDC
        BLO     cockpit_decode
        RTS

        IF TARGET_COCO3
cockpit_expand:
        TFR     A,B
        LSRA
        LSRA
        LSRA
        LSRA
        ANDB    #15
        LDA     A,Y
        LDB     B,Y
        RTS
cockpit_nibbles:
        FCB     $00,$01,$04,$05,$10,$11,$14,$15
        FCB     $40,$41,$44,$45,$50,$51,$54,$55
        ENDC
        ENDC
        IF HOT_PASS
cockpit_render:
        IF TARGET_COCO3
        LDA     #COLOR_WHITE
        STA     <draw_color
        ENDC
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
        IF TARGET_COCO3
        LDX     #FB_WINDOW
        ELSE
        LDX     <back_buf
        ENDC
cockpit_copy:
        LDU     #COCKPIT_RESTORE_RAM
        PSHS    X
        LEAX    156*FB_STRIDE+4*HUD_BYTE_SCALE,X
        BSR     restore_bar
        LEAX    17*HUD_BYTE_SCALE,X
        BSR     restore_bar
        LEAX    13*FB_STRIDE-5*HUD_BYTE_SCALE,X
        BSR     restore_bar
        LEAX    10*FB_STRIDE-5*HUD_BYTE_SCALE,X
        BSR     restore_bar
        LDX     ,S
        LEAX    172*FB_STRIDE+4*HUD_BYTE_SCALE,X
        BSR     restore_indicator
        LEAX    FB_STRIDE-HUD_BYTE_SCALE,X
        BSR     restore_indicator
        LDX     ,S
        LEAX    171*FB_STRIDE+5*HUD_BYTE_SCALE,X
restore_attitude:
        LDB     #3*HUD_BYTE_SCALE
        BSR     restore_run
        LEAX    FB_STRIDE-3*HUD_BYTE_SCALE,X
        CMPU    #COCKPIT_RESTORE_RAM+46*HUD_BYTE_SCALE
        BLO     restore_attitude

        PULS    X
        LEAX    154*FB_STRIDE+12*HUD_BYTE_SCALE,X
restore_scanner:
        TST     cockpit_capture
        BNE     capture_scanner
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        IF TARGET_COCO3
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        PULU    D,Y
        STD     ,X++
        STY     ,X++
        ENDC
        BRA     restore_scanner_next
capture_scanner:
        LDB     #8*HUD_BYTE_SCALE
        BSR     restore_run
restore_scanner_next:
        LEAX    FB_STRIDE-8*HUD_BYTE_SCALE,X
        CMPU    #COCKPIT_RESTORE_RAM+COCKPIT_RESTORE_SIZE
        BLO     restore_scanner
        RTS

restore_bar:
        LDB     #5*HUD_BYTE_SCALE
        BRA     restore_run
restore_indicator:
        LDB     #HUD_BYTE_SCALE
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
        IF TARGET_COCO3
        LDA     #COLOR_ORANGE
        STA     <draw_color
        ENDC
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
        IF TARGET_COCO3
        LDA     #COLOR_WHITE
        STA     FB_WINDOW
        LDA     #COLOR_ORANGE
        STA     <draw_color
        ELSE
        LDX     <back_buf
        LDA     ,X
        ORA     #$F0
        STA     ,X
        ENDC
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

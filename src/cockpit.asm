cockpit_init:
        LDU     #FB0+FB_SIZE
        BSR     cockpit_copy_bitmap
        LDU     #FB1+FB_SIZE
cockpit_copy_bitmap:
        LDY     #cockpit_bitmap_end
cockpit_copy:
        LDX     ,--Y
        LDD     ,--Y
        PSHU    D,X
        CMPY    #cockpit_bitmap
        BHI     cockpit_copy
        RTS

cockpit_render:
        BSR     cockpit_restore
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

        LDA     <laser_energy
        BEQ     cockpit_radar
        ADDA    #211
        STA     <draw_x2
        LDA     #212
        LDB     #156
        STD     <draw_x1
        JSR     draw_hline

cockpit_radar:
        LDY     #object_centers
        BSR     scanner_contact
        LDY     #object_centers+6
        BSR     scanner_contact
        JMP     cockpit_reticle

; Restore only bytes touched by dynamic instruments. The static image in
; both pages remains intact, including the scanner grid under the contacts.
cockpit_restore:
        LDX     <back_buf
        LEAX    156*32,X
        LDU     #cockpit_bitmap+(156-VIEW_H)*32
        LDD     4,U
        STD     4,X
        LDD     6,U
        STD     6,X
        LDA     8,U
        STA     8,X
        LDD     26,U
        STD     26,X
        LDD     28,U
        STD     28,X
        LDA     30,U
        STA     30,X

        LDX     <back_buf
        LEAX    171*32+5,X
        LDU     #cockpit_bitmap+(171-VIEW_H)*32+5
restore_attitude:
        LDD     ,U
        STD     ,X
        LDA     2,U
        STA     2,X
        LEAU    32,U
        LEAX    32,X
        CMPU    #cockpit_bitmap+(179-VIEW_H)*32+5
        BLO     restore_attitude

        LDX     <back_buf
        LEAX    154*32+12,X
        LDU     #cockpit_bitmap+(154-VIEW_H)*32+12
restore_scanner:
        LDD     ,U++
        STD     ,X++
        LDD     ,U++
        STD     ,X++
        LDD     ,U++
        STD     ,X++
        LDD     ,U++
        STD     ,X++
        LEAU    24,U
        LEAX    24,X
        CMPU    #cockpit_bitmap+(185-VIEW_H)*32+12
        BLO     restore_scanner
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
        CMPD    #-112*16
        BLT     scanner_done
        CMPD    #112*16
        BGT     scanner_done
        TFR     A,B             ; Q4 depth divided by 16 world units
        NEGB
        ADDB    #169
        STB     <draw_y1
        LDD     ,Y
        CMPD    #-112*16
        BLT     scanner_done
        CMPD    #112*16
        BGT     scanner_done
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
scanner_done:
        RTS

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
        JSR     draw_hline
        LDD     #(CX-10)*256+(CY+10)
        STD     <draw_x1
        LDA     #CX+10
        STA     <draw_x2
        JMP     draw_hline
reticle_done:
        RTS

reticle_segments:
        FCB CX-7,CY,CX-3,CY
        FCB CX+3,CY,CX+7,CY
        FCB CX,CY-7,CX,CY-3
        FCB CX,CY+3,CX,CY+7
        FDB 0

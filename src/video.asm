        IF HOT_PASS
        IFEQ TARGET_COCO3
; Shared 1-bit framebuffer setup and SAM page selection.
init_sam_video:
        STA     SAM_V0_CLR
        STA     SAM_V1_SET
        STA     SAM_V2_SET
        STA     SAM_F0_CLR
        STA     SAM_F1_CLR
        STA     SAM_F5_CLR
        STA     SAM_F6_CLR
        LDA     #VDG_MODE
        STA     PIA1_B
sam_page0:
        STA     SAM_F2_CLR
        STA     SAM_F4_CLR
        STA     SAM_F3_SET
        RTS
sam_page1:
        STA     SAM_F3_CLR
        STA     SAM_F2_SET
        STA     SAM_F4_SET
        RTS

        ENDC

clear_48 MACRO
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        ENDM

        ENDC
        IF COLD_PASS
sync_view_mode:
        IF TARGET_COCO3
        CLR     constellation_end
        LDA     #COLOR_CYAN
        STA     <draw_color
        ENDC
        LDX     #pilot_bounds
        LDB     view_size_mode
        TST     god_mode
        BEQ     view_bounds
        LDB     #3
view_bounds:
        ASLB
        ASLB
        ABX
        LDD     ,X
        STD     <view_left
        LDD     2,X
        STD     <view_top
        INCB
        STB     <view_h
        LDA     #CY
        TST     <view_left
        BNE     view_center
        TFR     B,A
        LSRA
view_center:
        STA     <view_cy
        LDA     #1
        STA     <undo_overflow
        LDD     <back_buf
        PSHS    D
        LDD     #FB0
        BSR     reset_view_page
        LDD     #FB1
        BSR     reset_view_page
        PULS    D
        STD     <back_buf
        IF TARGET_COCO3
        JSR     map_video_page
        ENDC
        TST     god_mode
        BNE     view_reset_done
        JMP     cockpit_init
view_reset_done:
        RTS

pilot_bounds:
        FCB 0,255,0,143
        FCB 24,231,12,131
        FCB 48,207,24,119
        FCB 0,255,0,191

reset_view_page:
        STD     <back_buf
        IF TARGET_COCO3
        JSR     map_video_page
        LDU     #FB_WINDOW
        ELSE
        TFR     D,U
        ENDC
        LBSR    clear_full_page
        IF TARGET_COCO3
        LBSR    undo_select
        ELSE
        BSR     undo_select
        ENDC
        BCS     view_no_undo
        LDA     #$FF
        STA     ,U
view_no_undo:
        LDD     <view_left
        TSTA
        BEQ     view_reset_done
        DECA
        INCB
        STA     <draw_x1
        STB     <draw_x2
        LDA     <view_top
        DECA
        STA     <draw_y1
        JSR     draw_hline
        LDA     <view_bottom
        INCA
        STA     <draw_y1
        JSR     draw_hline
        LDA     <view_left
        DECA
        LDB     <view_top
        STD     <draw_x1
        LDB     <view_bottom
        STB     <draw_y2
        JSR     draw_vline
        LDA     <view_right
        INCA
        STA     <draw_x1
        JMP     draw_vline

        ENDC
        IF HOT_PASS
; A header stores the line and point counts. Negative line count means
; that the page needs a rectangle clear.
undo_select:
        TST     ram_32k
        BEQ     undo_unavailable
        LDA     <back_buf
        ANDA    #8              ; bit 3 distinguishes the two page IDs
        LSRA
        LSRA
        LSRA
        ORA     #UNDO_BASE/256
        CLRB
        STD     undo_ptr
        TFR     D,U
        RTS
undo_unavailable:
        ORCC    #1
        RTS

clear_viewport:
        BSR     undo_select
        BCS     clear_rect
        LDD     ,U
        BMI     undo_reset
        STA     undo_replay
        STB     undo_replay+1
        IF TARGET_COCO3
        CLR     <draw_color
        ELSE
        COM     <undo_erase
        ENDC
        LEAU    2,U
undo_lines:
        TST     undo_replay
        BEQ     undo_point_setup
        LDD     ,U++
        STD     <draw_x1
        LDD     ,U++
        STD     <draw_x2
        PSHS    U
        JSR     raster_line
        PULS    U
        DEC     undo_replay
        BRA     undo_lines
undo_point_setup:
        LDU     undo_ptr
        LEAU    UNDO_POINTS,U
undo_points:
        TST     undo_replay+1
        BEQ     undo_replayed
        LDD     ,U++
        PSHS    U
        JSR     raster_pixel
        PULS    U
        DEC     undo_replay+1
        BRA     undo_points
undo_replayed:
        IFEQ TARGET_COCO3
        CLR     <undo_erase
        ENDC
        BRA     undo_begin
undo_reset:
        BSR     clear_rect
undo_begin:
        LDU     undo_ptr
        LDD     #0
        STD     ,U
        STA     <undo_overflow
        RTS

undo_flag:
        TST     <undo_overflow
        BNE     undo_flag_done
        INC     <undo_overflow
        LDU     undo_ptr
        COM     ,U
undo_flag_done:
        RTS

clear_rect:
        IF TARGET_COCO3
        LDU     #FB_WINDOW
        ELSE
        LDU     <back_buf
        ENDC
        TST     <view_left
        BNE     clear_small
        TST     god_mode
        BNE     clear_full_page
        PSHS    U
        LEAU    VIEW_SIZE,U
        BRA     clear_page
clear_full_page:
        PSHS    U
        LEAU    FB_SIZE,U
clear_page:
        CLRA
        CLRB
        TFR     D,X
        TFR     D,Y
clear_view_loop:
        clear_48
        clear_48
        CMPU    ,S
        BNE     clear_view_loop
        PULS    U,PC

clear_small:
        IF TARGET_COCO3
        LDA     #FB_STRIDE
        LDB     <view_bottom
        MUL
        LEAU    D,U
        LDA     <view_right
        LSRA
        LSRA
        INCA
        LEAU    A,U
        LDA     <view_bottom
        SUBA    <view_top
        INCA
        STA     <clip_code
        CLRA
        CLRB
        TFR     D,X
        TFR     D,Y
        LDA     <view_left
        BITA    #8
        BEQ     clear_color_compact
        CLRA
clear_color_wide_row:
        clear_48
        PSHU    D,X
        LEAU    -12,U
        DEC     <clip_code
        BNE     clear_color_wide_row
        RTS
clear_color_compact:
        CLRA
clear_color_compact_row:
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D
        PSHU    D
        LEAU    -24,U
        DEC     <clip_code
        BNE     clear_color_compact_row
        RTS
        ELSE
        LDA     #32
        LDB     <view_bottom
        MUL
        LEAU    D,U
        LDA     <view_right
        LSRA
        LSRA
        LSRA
        INCA
        LEAU    A,U
        LDA     <view_bottom
        SUBA    <view_top
        INCA
        STA     <line_count
        CLRA
        CLRB
        TFR     D,X
        TFR     D,Y
clear_small_row:
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D,X,Y
        PSHU    D
        LDA     <view_left
        ; Bit 3 distinguishes the two byte-aligned left margins.
        BITA    #8
        BEQ     clear_small_compact
        CLRA
        PSHU    D,X,Y
        LEAU    -6,U
        BRA     clear_small_next
clear_small_compact:
        CLRA
        LEAU    -12,U
clear_small_next:
        DEC     <line_count
        BNE     clear_small_row
        RTS
        ENDC
        ENDC

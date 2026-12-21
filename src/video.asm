init_video:
        STA     SAM_V0_CLR
        STA     SAM_V1_SET
        STA     SAM_V2_SET
        STA     SAM_F0_CLR
        STA     SAM_F1_CLR
        STA     SAM_F5_CLR
        STA     SAM_F6_CLR
        LDA     #VDG_MODE
        STA     PIA1_B
        STA     $FFD8
        STA     $FFD7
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

; A 192-byte stride clears the 4608-byte viewport in 24 iterations.
clear_viewport:
        LDU     <back_buf
        LEAU    VIEW_SIZE,U
        LDD     #0
        LDX     #0
        LDY     #0
clear_view_loop:
        clear_48
        clear_48
        clear_48
        clear_48
        CMPU    <back_buf
        BNE     clear_view_loop
        RTS

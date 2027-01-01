LOD_LEVELS      EQU 3

platform_run_clock MACRO
        STA     $FFD9
        ENDM

GIME_INIT0      EQU $FF90
GIME_INIT1      EQU $FF91
GIME_VMODE      EQU $FF98
GIME_VRES       EQU $FF99
GIME_BORDER     EQU $FF9A
GIME_VOFFSET    EQU $FF9D
GIME_HOFFSET    EQU $FF9F
GIME_MMU        EQU $FFA0
GIME_PALETTE    EQU $FFB0
GMC_BANK        EQU $FF40

platform_init:
        platform_detect_6309
        LDA     hw_flags
        STA     <native_math
        ORA     #MACHINE_COCO3+CLOCK_FAST
        STA     hw_flags
        LDA     #2
        STA     <lod_level
        ; Task 0 with the default ROM and low RAM mapping.
        CLR     GIME_INIT1
        LDX     #GIME_MMU
        LDA     #$38
platform_mmu_init:
        STA     ,X+
        INCA
        CMPA    #$40
        BLO     platform_mmu_init
        ; Enable the MMU, standard cartridge I/O and constant vector RAM.
        LDA     #$CC
        STA     GIME_INIT0
        platform_run_clock
        RTS

install_bank1:
        LDX     #bank_switch
        LDU     #call_bank1
bank_switch_copy:
        LDA     ,X+
        STA     ,U+
        CMPX    #bank_switch_end
        BLO     bank_switch_copy
        LDX     #bank1_copy_image
        JMP     call_bank1

; Copy to RAM beside the disk shim. The IRQ handler resides in Bank 0.
bank_switch:
        PSHS    CC
        ORCC    #$50
        LDA     #1
        STA     GMC_BANK
        JSR     ,X
        CLR     GMC_BANK
        PULS    CC,PC
bank_map_video_page:
        LSRA
        LSRA
        TFR     A,B
        INCB
        STD     GIME_MMU+4
        RTS
; X points into Bank 2. Bank 0 and its IRQ handler are restored on return.
bank_call_docked:
        PSHS    CC
        ORCC    #$50
        LDA     #2
        STA     GMC_BANK
        JSR     ,X
        CLR     GMC_BANK
        PULS    CC,PC
; Called from Bank 2 with Y pointing to a Bank 0 or RAM routine.
bank_call_engine:
        CLR     GMC_BANK
        JSR     ,Y
        PSHS    D,CC
        LDA     #2
        STA     GMC_BANK
        PULS    CC,D,PC
bank_switch_end:

cockpit_init:
        LDX     #cockpit_decode_both
        JSR     call_bank1
        LDA     #1
        STA     cockpit_capture
        LDX     #FB_WINDOW
        JMP     cockpit_copy

init_video:
        LDD     #$8011          ; graphics, 1 scanline/row, 192 rows, 64 bytes/row, 2bpp
        STD     GIME_VMODE
        CLR     GIME_BORDER
        CLR     GIME_HOFFSET
        LDD     #$001B          ; black, cyan
        STD     GIME_PALETTE
        LDD     #$263F          ; red-orange, white
        STD     GIME_PALETTE+2
        BSR     present_page
        LDA     #$4C           ; enable native graphics with both pages initialized
        STA     GIME_INIT0
        RTS

present_page:
        LDD     <front_buf
        STD     GIME_VOFFSET
        LDA     <back_buf
        ; A is the high byte of the page ID. Divide by 4 for the block.
        JMP     map_video_page

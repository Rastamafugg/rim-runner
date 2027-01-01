LOD_LEVELS      EQU 3

platform_run_clock MACRO
        STA     $FFD9
        ENDM

GIME_INIT0      EQU $FF90
GIME_PALETTE    EQU $FFB0
GMC_BANK        EQU $FF40
GIME_RAM_VECTORS EQU $FEEE

platform_init:
        platform_detect_6309
        LDA     hw_flags
        STA     <native_math
        ORA     #MACHINE_COCO3+CLOCK_FAST
        STA     hw_flags
        LDA     #2
        STA     <lod_level
        ; CoCo display, fixed mapping, cartridge I/O and constant vector RAM.
        LDA     #$8C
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
bank_switch_end:

cockpit_init:
        LDX     #cockpit_decode_both
        JSR     call_bank1
        LDA     #1
        STA     cockpit_capture
        LDX     #FB0
        JMP     cockpit_copy

init_video:
        LDX     #platform_palette
        LDY     #GIME_PALETTE
platform_palette_next:
        LDD     ,X++
        STD     ,Y++
        CMPY    #GIME_PALETTE+16
        BLO     platform_palette_next
        JMP     init_sam_video

; Legacy color entries and black/white pairs for both CSS settings.
platform_palette:
        FCB     $12,$36,$09,$24,$3F,$1B,$2D,$26
        FCB     $00,$3F,$00,$3F,$00,$3F,$00,$3F

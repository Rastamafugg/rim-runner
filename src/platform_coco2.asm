LOD_LEVELS      EQU 2

platform_run_clock MACRO
        STA     $FFD8
        STA     $FFD7
        ENDM

platform_init:
        platform_detect_6309
        LDA     hw_flags
        STA     <lod_level
        platform_run_clock
        RTS

init_video:
        JMP     init_sam_video

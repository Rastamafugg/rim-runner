        INCLUDE "equates.asm"
HOT_PASS        SET 1
COLD_PASS       SET 1-TARGET_COCO3
ASSET_PASS      SET 1-TARGET_COCO3
        ORG $C000
entry:
        ORCC    #$50
        LDS     #STACK_TOP
        LDA     #$02
        TFR     A,DP
        LDX     #dp_start
        LDD     #0
clear_ram:
        STD     ,X++
        CMPX    #$4000
        BLO     clear_ram
        JSR     platform_init
        IF TARGET_COCO3
        JSR     install_bank1
        ENDC
        JSR     init_hardware
        LDD     #FB0
        STD     <front_buf
        LDD     #FB1
        STD     <back_buf
        JSR     init_reciprocals
        JSR     disk_init
        JSR     scene_init
        JSR     init_video
        JSR     install_irq
        ANDCC   #$EF

main_loop:
        JSR     input_scan
        JSR     disk_input
        JSR     scene_update
        JSR     clear_viewport
        JSR     scene_render
        JSR     cockpit_render
        INC     <swap_req
wait_swap:
        TST     <swap_req
        BNE     wait_swap
        BRA     main_loop

init_hardware:
        CLR     PIA0_CA
        CLR     PIA0_A
        LDA     #$34
        STA     PIA0_CA
        CLR     PIA0_CB
        LDA     #$FF
        STA     PIA0_B
        LDA     #$34
        STA     PIA0_CB
        LDA     #$FF
        STA     PIA0_B
        CLR     PIA1_CA
        LDA     #$FC
        STA     PIA1_A
        LDA     #$34
        STA     PIA1_CA
        LDA     #$80
        STA     PIA1_A
        CLR     PIA1_CB
        LDA     #$FA
        STA     PIA1_B
        LDA     #$3C
        STA     PIA1_CB
        RTS

        IF TARGET_COCO3
        INCLUDE "platform_coco3.asm"
        ELSE
        INCLUDE "platform_coco2.asm"
        ENDC
        INCLUDE "video.asm"
        INCLUDE "irq.asm"
        INCLUDE "draw.asm"
        INCLUDE "input.asm"
        INCLUDE "sound.asm"
        INCLUDE "disk.asm"
        IF COLD_PASS
        INCLUDE "scenario.asm"
        ENDC
        INCLUDE "math3d.asm"
        INCLUDE "scene.asm"
        INCLUDE "celestials.asm"
        INCLUDE "models.asm"
        INCLUDE "cockpit.asm"
        INCLUDE "tables.asm"
rom_end:
        IF TARGET_COCO3
        INCLUDE "bank1.asm"
        ENDC
        END entry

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
        IFEQ TARGET_COCO3
        LDX     #render_frame
        STX     far_frame_hook
        ENDC
        JSR     disk_init
        JSR     scene_init
        IF TARGET_COCO3
        JSR     docked_boot
        ENDC
        JSR     init_video
        JSR     install_irq
        ANDCC   #$EF

main_loop:
        IF TARGET_COCO3
        TST     docked_mode
        BEQ     main_flight
        JSR     docked_dispatch
        BRA     main_loop
main_flight:
        ENDC
        JSR     input_scan
        JSR     disk_input
        JSR     scene_update
        IF TARGET_COCO3
        TST     docked_mode
        BNE     main_loop
        ENDC
        JSR     clear_viewport
        IF TARGET_COCO3
        JSR     scene_render
        JSR     cockpit_render
        ELSE
        JSR     [far_frame_hook]
        ENDC
        INC     <swap_req
wait_swap:
        TST     <swap_req
        BNE     wait_swap
        BRA     main_loop

        IFEQ TARGET_COCO3
render_frame:
        JSR     scene_render
        JMP     cockpit_render
        ENDC

init_hardware:
        LDX     #PIA0_A
        CLR     PIA0_CA-PIA0_A,X
        CLR     ,X
        LDA     #$34
        STA     PIA0_CA-PIA0_A,X
        CLR     PIA0_CB-PIA0_A,X
        LDA     #$FF
        STA     PIA0_B-PIA0_A,X
        LDA     #$34
        STA     PIA0_CB-PIA0_A,X
        LDA     #$FF
        STA     PIA0_B
        LDX     #PIA1_A
        CLR     PIA1_CA-PIA1_A,X
        LDA     #$FC
        STA     ,X
        LDA     #$34
        STA     PIA1_CA-PIA1_A,X
        LDA     #$80
        STA     ,X
        CLR     PIA1_CB-PIA1_A,X
        LDA     #$FA
        STA     PIA1_B-PIA1_A,X
        LDA     #$3C
        STA     PIA1_CB-PIA1_A,X
        RTS

        IF TARGET_COCO3
        INCLUDE "platform_coco3.asm"
        INCLUDE "docked_engine.asm"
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
        INCLUDE "bank2.asm"
        ENDC
        END entry

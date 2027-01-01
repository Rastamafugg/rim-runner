install_irq:
        LDA     #$7E
        STA     IRQ_HOOK
        LDD     #irq_handler
        STD     IRQ_HOOK+1
        LDA     PIA0_B
        LDA     #$35            ; CB1 falling edge, IRQ enabled
        STA     PIA0_CB
        RTS

irq_handler:
        LDA     PIA0_B
        LDD     <jiffy_tick
        ADDD    #1
        STD     <jiffy_tick
        TST     <swap_req
        BEQ     irq_done
        LDD     <back_buf
        LDX     <front_buf
        STD     <front_buf
        STX     <back_buf
        IF TARGET_COCO3
        JSR     present_page
        ELSE
        CMPD    #FB0
        BEQ     irq_select_page0
        JSR     sam_page1
        BRA     irq_presented
irq_select_page0:
        JSR     sam_page0
irq_presented:
        ENDC
        LDD     <frame_count
        ADDD    #1
        STD     <frame_count
        CLR     <swap_req
irq_done:
        RTI

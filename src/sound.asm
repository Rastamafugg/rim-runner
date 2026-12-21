; A short descending square pulse, with IRQs enabled throughout.
laser_sound:
        LDB     #18
laser_wave:
        LDA     #$E0
        STA     PIA1_A
        LDX     #34
        BSR     laser_delay
        LDA     #$20
        STA     PIA1_A
        TFR     B,A
        NEGA
        ADDA    #40
        ASLA
        LDX     #0
        LEAX    A,X
        BSR     laser_delay
        DECB
        BNE     laser_wave
        LDA     #$80
        STA     PIA1_A
        RTS
laser_delay:
        LEAX    -1,X
        BNE     laser_delay
        RTS

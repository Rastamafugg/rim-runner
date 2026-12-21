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

; Short high-frequency hit, lower shield buzz, and a longer noise burst.
; A maximal-length 8-bit shift register drives the six DAC output bits.
hit_sound:
        LDB     #18
        LDY     #19
        LDA     #$D5
        BRA     noise_sound
shield_sound:
        LDB     #16
        LDY     #41
        LDA     #$97
        BRA     noise_sound
explosion_sound:
        LDB     #48
        LDY     #67
        LDA     #$E9
noise_sound:
        LSRA
        BCC     noise_sample
        EORA    #$B8
noise_sample:
        STA     PIA1_A
        TFR     Y,X
        BSR     laser_delay
        DECB
        BNE     noise_sound
        LDA     #$80
        STA     PIA1_A
        RTS

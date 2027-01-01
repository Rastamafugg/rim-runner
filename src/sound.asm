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
enemy_laser_sound:
        LDB     #13
        LDY     #12
        LDA     #$F3
        BRA     noise_sound
collision_sound:
        LDB     #29
        LDY     #155
        LDA     #$C7
        BRA     noise_sound
mass_lock_sound:
        LDB     #11
        LDX     #119
        CLRA
        BRA     warp_wave
easy_mode_sound:
        LDB     #4
        LDX     #65
        CLRA
        BRA     warp_wave
dock_sound:
        LDB     #26
        LDX     #237
        LDA     #6
        BRA     warp_wave
impulse_sound:
        LDB     #24
        LDX     #205
        LDA     #8
warp_wave:
        PSHS    A,X
        LDA     #$D0
        STA     PIA1_A
        BSR     laser_delay
        LDX     1,S
        LDA     #$30
        STA     PIA1_A
        BSR     laser_delay
        PULS    A,X
        NEGA
        LEAX    A,X
        NEGA
        DECB
        BNE     warp_wave
        LDA     #$80
        STA     PIA1_A
        RTS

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
        LBSR    laser_delay
        DECB
        BNE     noise_sound
        LDA     #$80
        STA     PIA1_A
        RTS

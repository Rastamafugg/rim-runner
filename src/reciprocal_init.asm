; Generate round(409600 / z) with the exact table used by the projector.
; The low numerator word doubles as the quotient during restoring division.
init_reciprocals:
        LDX     #reciprocal_z+2*NEAR_Z
        LDD     #NEAR_Z
        STD     <clip_span
reciprocal_entry:
        LDB     <clip_span+1
        LSRB
        LDA     #$40
        STD     <clip_mag
        LDD     #6
        LDY     #16
reciprocal_bit:
        ASL     <clip_mag+1
        ROL     <clip_mag
        ROLB
        ROLA
        CMPD    <clip_span
        BLO     reciprocal_next_bit
        SUBD    <clip_span
        INC     <clip_mag+1
reciprocal_next_bit:
        LEAY    -1,Y
        BNE     reciprocal_bit
        LDD     <clip_mag
        STD     ,X++
        INC     <clip_span+1
        BNE     reciprocal_entry
        RTS


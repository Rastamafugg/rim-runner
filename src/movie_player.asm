        pragma 6809

FB0             equ $1000
FB1             equ $2800
FRAME_BYTES     equ $1800
DICTIONARY      equ $0200
DICT_BYTES      equ 416
PACKET          equ $0600
IRQ_HOOK        equ $010C
BANK_SELECT     equ $FF40
STREAM_START    equ $C400
PIA_CRA         equ $FF01
PIA_B           equ $FF02
PIA_CRB         equ $FF03
VDG_B           equ $FF22
VDG_CRB         equ $FF23

        setdp $00
bank            equ $80
ticks           equ $81
ready           equ $82
front           equ $83
frame_count     equ $84
frame_index     equ $86
stream          equ $88
packet_end      equ $8A
run             equ $8C
vblanks         equ $8D
late_frames     equ $8F
continued       equ $91
loop_stream     equ $92

        org $C000
boot
        orcc #$50
        lds #$1000
        clra
        tfr a,dp
        ldb $FFB0
        lda #$15
        sta $FFB0
        lda $FFB0
        anda #$3F
        cmpa #$15
        bne slower_sam
        lda #$2A
        sta $FFB0
        lda $FFB0
        anda #$3F
        cmpa #$2A
        bne slower_sam
        stb $FFB0
        clr $FF92
        clr $FF93
        sta $FFD9
        bra configure_video
slower_sam
        sta $FFD8
        sta $FFD7
configure_video
        lda #$34
        sta PIA_CRA
        sta PIA_CRB
        clr VDG_CRB
        lda #$FA
        sta VDG_B
        lda #$3C
        sta VDG_CRB
        lda #$F8
        sta VDG_B
        sta $FFC0
        sta $FFC3
        sta $FFC5
        sta $FFC6
        sta $FFC8
        sta $FFD0
        sta $FFD2
        ldx #$C240
        ldy #DICTIONARY
copy_dictionary
        ldd ,x++
        std ,y++
        cmpy #DICTIONARY+DICT_BYTES
        blo copy_dictionary
        ldx #boot_end
        ldy #player
copy_player
        lda ,x+
        sta ,y+
        cmpy #player_end
        blo copy_player
        jmp player
boot_end

        org $0400
player
        ldx #bank
        clra
clear_state
        sta ,x+
        cmpx #loop_stream+2
        blo clear_state
        ldu #FB0
        lbsr clear_page
        ldu #FB1
        lbsr clear_page
        lda #1
        sta <front
        sta <ticks
        lbsr page_one
        lda #$7E
        sta IRQ_HOOK
        ldd #vsync
        std IRQ_HOOK+1
        lda PIA_B
        lda #$35
        sta PIA_CRB
        andcc #$EF
        clr <bank
        clr BANK_SELECT
        ldd #STREAM_START
        std <stream
next_frame
        ; Expand the next packet while VSYNC is waiting to present the
        ; completed page. The XOR stage waits for that page to become front.
        ldy #PACKET
        ldx <stream
        ldd ,x++
        bne load_packet
advance_bank
        inc <bank
        lda <bank
        sta BANK_SELECT
        ldx #$C000
        ldd ,x++
load_packet
        sta <continued
        anda #$7F
        leau d,x
        stu <packet_end
lz_command
        lda ,x+
        bmi lz_long
        bita #$40
        bne lz_short
        inca
lz_literals
        ldb ,x+
        stb ,y+
        deca
        bne lz_literals
        bra lz_next
lz_short
        tfr a,b
        lsra
        lsra
        lsra
        lsra
        anda #3
        adda #2
        sta <run
        andb #15
        comb
        lda #$FF
        bra lz_match
lz_long
        tfr a,b
        lsrb
        lsrb
        lsrb
        andb #15
        addb #3
        stb <run
        anda #7
        ldb ,x+
        coma
        comb
lz_match
        leau d,y
        lda <run
lz_copy
        ldb ,u+
        stb ,y+
        deca
        bne lz_copy
lz_next
        cmpx <packet_end
        blo lz_command
        tst <continued
        bmi advance_bank
        stx <stream

wait_flip
        tst <ready
        bne wait_flip
        ldu #FB0
        tst <front
        bne back_selected
        ldu #FB1
back_selected
        ldx #PACKET
        ldy #DICTIONARY
apply_delta
        clra
        ldb ,x+
        cmpb #208
        bhs raw_opcode
        lslb
        rola
        ldd d,y
        leau a,u
write_xor
        eorb ,u
        stb ,u+
        bra apply_delta
raw_opcode
        cmpb #254
        bhs special_opcode
        subb #208
        leau b,u
        ldb ,x+
        bra write_xor
special_opcode
        beq big_skip
        inc <ready
        ldd <frame_index
        addd #1
        std <frame_index
        cmpd #2
        bne check_movie_end
        ldx <stream
        stx <loop_stream
check_movie_end
        cmpd #MOVIE_FRAMES+2
        lblo next_frame
        clr <bank
        clr BANK_SELECT
        ldx <loop_stream
        stx <stream
        ldd #2
        std <frame_index
        lbra next_frame
big_skip
        ldd ,x++
        leau d,u
        ldb ,x+
        bra write_xor

clear_page
        pshs u
        leau FRAME_BYTES,u
        ldd #0
        tfr d,x
        tfr d,y
clear_row
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        pshu d,x,y
        cmpu ,s
        bhi clear_row
        puls u,pc

vsync
        lda PIA_B
        ldd <vblanks
        addd #1
        std <vblanks
        tst <ticks
        beq flip_due
        dec <ticks
        bne irq_done
        tst <ready
        bne flip
        ldd <late_frames
        addd #1
        std <late_frames
        bra irq_done
flip_due
        tst <ready
        beq irq_done
flip
        lda <front
        eora #1
        sta <front
        bne flip_one
        sta $FFCA
        sta $FFCD
        sta $FFCE
        bra presented
flip_one
        bsr page_one
presented
        ldd <frame_count
        addd #1
        std <frame_count
        lda #MOVIE_TICKS
        sta <ticks
        clr <ready
irq_done
        rti
page_one
        sta $FFCB
        sta $FFCC
        sta $FFCF
        rts
player_end

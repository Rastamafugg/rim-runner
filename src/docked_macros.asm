dock_text MACRO
        LDX     #\1
        LDD     #(\2)*256+(\3)
        JSR     draw_text
        ENDM
dock_at MACRO
        LDD     #(\1)*256+(\2)
        STD     dock_pixel
        ENDM
dock_byte MACRO
        dock_at \2,\3
        LDA     \1
        JSR     draw_u8_dec
        ENDM
dock_word MACRO
        dock_at \2,\3
        LDD     \1
        JSR     draw_u16_dec
        ENDM
dock_lookup MACRO
        LDX     #\1
        ASLB
        ABX
        LDX     ,X
        ENDM

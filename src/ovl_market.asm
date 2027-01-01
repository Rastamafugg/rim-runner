        INCLUDE "docked_imports.asm"
        INCLUDE "docked_macros.asm"
        ORG $4000
        FCC "RRO1"
        FCB 0,1
        FDB app_end-$4000,app_entry-$4000,app_zero_end-app_end,0,0
app_entry:
        CLR     dock_cursor
        JSR     market_initialize
market_screen:
        JSR     dock_clear
        JSR     dock_ink_cyan
        dock_text market_title,12,10
        dock_text market_columns,12,25
        dock_text market_controls,12,160
        dock_text market_return,12,184
        CLR     dock_index
        LDA     #37
        STA     market_y
market_row:
        LDA     dock_index
        STA     dock_item
        JSR     trade_quote
        BCS     market_next_row
        JSR     dock_ink_white
        LDA     dock_index
        CMPA    dock_cursor
        BNE     market_name
        JSR     dock_ink_cyan
        LDX     #market_arrow
        LDA     #4
        LDB     market_y
        JSR     draw_text
market_name:
        LDB     dock_index
        dock_lookup market_names
        LDA     #12
        LDB     market_y
        JSR     draw_text
        LDA     #104
        LDB     market_y
        STD     dock_pixel
        LDD     dock_quote+3
        JSR     draw_u16_dec
        LDA     #132
        LDB     market_y
        STD     dock_pixel
        LDD     dock_quote+5
        JSR     draw_u16_dec
        LDA     #164
        LDB     market_y
        STD     dock_pixel
        LDA     dock_quote+2
        JSR     draw_u8_dec
        LDA     #192
        LDB     market_y
        STD     dock_pixel
        LDX     #cmdr_cargo
        LDB     dock_index
        LDA     B,X
        JSR     draw_u8_dec
        LDB     dock_quote+1
        BEQ     market_law
        JSR     dock_ink_alert
        LDB     dock_quote+1
market_law:
        dock_lookup market_laws
        LDA     #224
        LDB     market_y
        JSR     draw_text
        LDA     market_y
        ADDA    #7
        STA     market_y
market_next_row:
        INC     dock_index
        LDA     dock_index
        CMPA    #16
        BLO     market_row
        JSR     dock_app_status
        JSR     wait_frame
market_input:
        JSR     dock_wait_key
        CMPA    #'B
        BEQ     market_leave
        CMPA    #32
        BEQ     market_leave
        CMPA    #'W
        BEQ     market_up
        CMPA    #'S
        BEQ     market_down
        CMPA    #'D
        BEQ     market_buy
        CMPA    #'A
        BEQ     market_sell
        CMPA    #'F
        BNE     market_input
        LDA     #6
        CLRB
        BRA     market_mutate
market_buy:
        CLRA
        BRA     market_order
market_sell:
        LDA     #1
market_order:
        LDB     dock_cursor
        STB     market_order_args
        LDB     #1
        STB     market_order_args+1
        LDB     #2
market_mutate:
        LDX     #market_order_args
        JSR     dock_mutate
        JSR     dock_app_result
        JMP     market_screen
market_up:
        LDA     #-1
        BRA     market_move
market_down:
        LDA     #1
market_move:
        STA     market_direction
        LDA     dock_cursor
market_find:
        ADDA    market_direction
        ANDA    #15
        STA     dock_item
        JSR     trade_good_row
        LDA     7,X
        CMPA    dock_tech
        BLS     market_selected
        LDA     dock_item
        BRA     market_find
market_selected:
        LDA     dock_item
        STA     dock_cursor
        CLR     dock_error
        JMP     market_screen
market_leave:
        CLR     dock_error
        CLRA
        RTS
market_names:
        FDB good0,good1,good2,good3,good4,good5,good6,good7
        FDB good8,good9,good10,good11,good12,good13,good14,good15
market_laws:
        FDB market_leg,market_rst,market_ban
market_title:
        FCC "COMMODITY MARKET"
        FCB 0
market_columns:
        FCC "COMMODITY              BUY    SELL    STOCK  HOLD    LAW"
        FCB 0
market_controls:
        FCC "W/S SELECT   D BUY   A SELL   F REFUEL"
        FCB 0
market_return:
        FCC "B / ESC / SPACE RETURN"
        FCB 0
market_arrow:
        FCC ">"
        FCB 0
market_leg:
        FCC "LEG"
        FCB 0
market_rst:
        FCC "RST"
        FCB 0
market_ban:
        FCC "BAN"
        FCB 0
good0:
        FCC "FOOD"
        FCB 0
good1:
        FCC "TEXTILES"
        FCB 0
good2:
        FCC "RADIOACTIVES"
        FCB 0
good3:
        FCC "SLAVES"
        FCB 0
good4:
        FCC "LIQUOR/WINES"
        FCB 0
good5:
        FCC "LUXURIES"
        FCB 0
good6:
        FCC "NARCOTICS"
        FCB 0
good7:
        FCC "COMPUTERS"
        FCB 0
good8:
        FCC "MACHINERY"
        FCB 0
good9:
        FCC "ALLOYS"
        FCB 0
good10:
        FCC "FIREARMS"
        FCB 0
good11:
        FCC "FURS"
        FCB 0
good12:
        FCC "MINERALS"
        FCB 0
good13:
        FCC "GOLD"
        FCB 0
good14:
        FCC "GEMS"
        FCB 0
good15:
        FCC "MEDICAL SUPPLIES"
        FCB 0
app_end:
market_y EQU app_end
market_direction EQU app_end+1
market_order_args EQU app_end+2
app_zero_end EQU app_end+4

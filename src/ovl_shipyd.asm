        INCLUDE "docked_imports.asm"
        INCLUDE "docked_macros.asm"
        ORG $4000
        FCC "RRO1"
        FCB 1,1
        FDB app_end-$4000,app_entry-$4000,app_zero_end-app_end,0,0
app_entry:
        CLR     dock_cursor
        LDA     cmdr_system
        JSR     gal_metadata
ship_screen:
        JSR     dock_clear
        JSR     dock_ink_cyan
        dock_text ship_title,12,10
        dock_text label_tech,120,10
        dock_byte dock_tech,144,10
        dock_text ship_columns,12,25
        dock_text ship_controls,12,184
        CLR     dock_index
        LDA     #37
        STA     ship_y
ship_row:
        JSR     dock_ink_white
        LDA     dock_index
        CMPA    dock_cursor
        BNE     ship_name
        JSR     dock_ink_cyan
        LDX     #ship_arrow
        LDA     #4
        LDB     ship_y
        JSR     draw_text
ship_name:
        LDB     dock_index
        dock_lookup ship_names
        LDA     #12
        LDB     ship_y
        JSR     draw_text
        LDB     dock_index
        CMPB    #4
        BHS     ship_equipment
        LDX     #trade_hull_tech
        LDA     B,X
        STA     ship_tech
        ASLB
        LDX     #trade_hull_price
        LDD     B,X
        STD     ship_price
        LDA     dock_index
        CMPA    cmdr_hull
        BEQ     ship_mark_fitted
        BRA     ship_display
ship_equipment:
        SUBB    #4
        ASLB
        ASLB
        LDX     #trade_equipment
        ABX
        LDD     ,X
        STD     ship_price
        LDA     2,X
        STA     ship_tech
        LDB     dock_index
        CMPB    #7
        BHS     ship_module_state
        SUBB    #3
        LDA     cmdr_weapons
        ANDA    #3
        PSHS    B
        CMPA    ,S+
        BEQ     ship_mark_fitted
        BRA     ship_display
ship_module_state:
        CMPB    #15
        BEQ     ship_missile_count
        SUBB    #7
        LDX     #trade_bits
        LDA     B,X
        BITA    cmdr_modules
        BEQ     ship_display
ship_mark_fitted:
        LDX     #ship_fitted
        LDA     #192
        LDB     ship_y
        JSR     draw_text
        BRA     ship_display
ship_missile_count:
        LDA     #192
        LDB     ship_y
        STD     dock_pixel
        LDA     cmdr_missiles
        JSR     draw_u8_dec
ship_display:
        LDA     #104
        LDB     ship_y
        STD     dock_pixel
        LDD     ship_price
        JSR     draw_u16_dec
        LDA     ship_tech
        CMPA    dock_tech
        BLS     ship_tech_ink
        JSR     dock_ink_alert
ship_tech_ink:
        LDA     #156
        LDB     ship_y
        STD     dock_pixel
        LDA     ship_tech
        JSR     draw_u8_dec
        LDA     ship_y
        ADDA    #8
        STA     ship_y
        INC     dock_index
        LDA     dock_index
        CMPA    #16
        LBLO    ship_row
        JSR     dock_app_status
        JSR     wait_frame
ship_input:
        JSR     dock_wait_key
        CMPA    #'B
        BEQ     ship_leave
        CMPA    #'W
        BEQ     ship_up
        CMPA    #'S
        BEQ     ship_down
        CMPA    #13
        BEQ     ship_buy
        CMPA    #32
        BNE     ship_input
ship_buy:
        LDB     dock_cursor
        LDA     #2
        CMPB    #4
        BLO     ship_order
        INCA
        CMPB    #7
        BHS     ship_order_module
        SUBB    #3
        BRA     ship_order
ship_order_module:
        INCA
        SUBB    #7
ship_order:
        STB     ship_arg
        LDX     #ship_arg
        LDB     #1
        JSR     dock_mutate
        JSR     dock_app_result
        JMP     ship_screen
ship_up:
        LDA     #-1
        BRA     ship_move
ship_down:
        LDA     #1
ship_move:
        ADDA    dock_cursor
        ANDA    #15
        STA     dock_cursor
        CLR     dock_error
        JMP     ship_screen
ship_leave:
        CLR     dock_error
        CLRA
        RTS
ship_names:
        FDB name_cobra,name_adder,name_krait,name_python
        FDB ship_pulse,ship_beam,ship_military,ship_shield,ship_cargo,ship_fuel
        FDB ship_scoop,ship_ecm,ship_docking,ship_pod,ship_thrusters,ship_missile
ship_title:
        FCC "SHIPYARD"
        FCB 0
ship_columns:
        FCC "HULL / EQUIPMENT       PRICE        TECH     FITTED"
        FCB 0
ship_controls:
        FCC "W/S SELECT   ENTER FIT / REMOVE   B / ESC RETURN"
        FCB 0
ship_arrow:
        FCC ">"
        FCB 0
ship_fitted:
        FCC "YES"
        FCB 0
ship_pulse:
        FCC "PULSE LASER"
        FCB 0
ship_beam:
        FCC "BEAM LASER"
        FCB 0
ship_military:
        FCC "MILITARY LASER"
        FCB 0
ship_shield:
        FCC "SHIELD GENERATOR"
        FCB 0
ship_cargo:
        FCC "CARGO EXPANSION"
        FCB 0
ship_fuel:
        FCC "FUEL TANK"
        FCB 0
ship_scoop:
        FCC "FUEL SCOOP"
        FCB 0
ship_ecm:
        FCC "ECM"
        FCB 0
ship_docking:
        FCC "DOCKING COMPUTER"
        FCB 0
ship_missile:
        FCC "MISSILES"
        FCB 0
ship_pod:
        FCC "ESCAPE POD"
        FCB 0
ship_thrusters:
        FCC "THRUSTERS"
        FCB 0
app_end:
ship_y EQU app_end
ship_tech EQU app_end+1
ship_price EQU app_end+2
ship_arg EQU app_end+4
app_zero_end EQU app_end+5

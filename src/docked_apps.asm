        INCLUDE "docked_macros.asm"

dock_ink_cyan:
        LDA     #1
        BRA     dock_ink
dock_ink_alert:
        LDA     #2
        BRA     dock_ink
dock_ink_white:
        LDA     #3
dock_ink:
        STA     dock_color
        RTS

dock_wait_key:
        JSR     poll_input
        LDA     dock_key
        BEQ     dock_wait_key
        RTS

dock_lobby:
        JSR     dock_catch_up
        LDA     cmdr_system
        CMPA    cmdr_last_dock
        BEQ     dock_lobby_screen
        STA     cmdr_last_dock
dock_lobby_screen:
        JSR     contract_delivery
        JSR     dock_clear
        JSR     dock_ink_cyan
        dock_text lobby_title,12,12
        JSR     dock_ink_white
        LDA     cmdr_system
        JSR     gal_system_name
        dock_text dock_name,12,27
        dock_text label_id,48,27
        dock_byte cmdr_system,64,27
        LDA     cmdr_system
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        STA     dock_local
        TFR     A,B
        dock_lookup faction_names
        LDD     #90*256+27
        JSR     draw_text
        LDA     cmdr_system
        JSR     gal_metadata
        LDB     dock_economy
        dock_lookup economy_names
        LDD     #12*256+38
        JSR     draw_text
        dock_text label_tech,90,38
        dock_byte dock_tech,112,38
        dock_text label_day,150,38
        dock_word game_day,168,38
        dock_text label_credits,12,53
        LDD     cmdr_credits
        STD     dock_number
        LDD     cmdr_credits+2
        STD     dock_number+2
        dock_at 48,53
        JSR     draw_u32_dec
        dock_text label_fuel,106,53
        dock_byte cmdr_fuel,130,53
        dock_text label_hull,163,53
        LDB     cmdr_hull
        dock_lookup hull_names
        LDD     #185*256+53
        JSR     draw_text
        dock_text label_cargo,12,65
        JSR     trade_capacity
        PSHS    D
        dock_at 40,65
        PULS    A
        JSR     draw_u8_dec
        dock_text label_slash,51,65
        dock_at 56,65
        PULS    A
        JSR     draw_u8_dec
        dock_text label_bounty,91,65
        dock_at 120,65
        LDB     dock_local
        ASLB
        LDX     #cmdr_bounty
        LDD     B,X
        JSR     draw_u16_dec
        dock_text label_standing,166,65
        dock_at 202,65
        LDB     dock_local
        LDX     #cmdr_reputation
        LDA     B,X
        JSR     draw_s8_dec
        dock_text label_integrity,12,75
        dock_byte cmdr_integrity,72,75
        JSR     dock_ink_cyan
        dock_text lobby_line1,12,86
        dock_text lobby_line2,12,98
        dock_text lobby_line3,12,110
        dock_text lobby_line4,12,122
        dock_text lobby_line5,12,134
        dock_text lobby_line6,12,146
        dock_text lobby_shore_leave,100,146
        dock_text lobby_line7,12,158
        LDA     dock_error
        BEQ     dock_lobby_present
        CMPA    #1
        BNE     dock_lobby_error
        JSR     dock_ink_white
        dock_text lobby_saved,12,176
        BRA     dock_lobby_present
dock_lobby_error:
        JSR     dock_ink_alert
        dock_text lobby_failed,12,176
        dock_byte dock_error,84,176
dock_lobby_present:
        JSR     wait_frame
dock_lobby_input:
        JSR     dock_wait_key
        CMPA    #'F
        BEQ     dock_lobby_fine
        CMPA    #'7
        BEQ     dock_lobby_wait_day
        SUBA    #'1
        CMPA    #5
        BHI     dock_lobby_input
        CLR     dock_error
        CMPA    #4
        BEQ     dock_lobby_save
        CMPA    #5
        BEQ     dock_lobby_launch
        ADDA    #3
        RTS
dock_lobby_save:
        LDA     #2
        RTS
dock_lobby_launch:
        LDA     #1
        RTS
dock_lobby_fine:
        JSR     trade_settle
        BCC     dock_lobby_screen
        STA     dock_error
        JMP     dock_lobby_screen
dock_lobby_wait_day:
        CLR     dock_error
        LDD     game_day
        ADDD    #1
        STD     game_day
        JSR     dock_catch_up
        JMP     dock_lobby_screen

; A raw selection error is kept across redraws in the app.
dock_app_result:
        BCS     dock_app_error
        CLRA
dock_app_error:
        STA     dock_error
        RTS
dock_app_status:
        LDA     dock_error
        BEQ     dock_app_status_done
        DECA
        CMPA    #3
        BHI     dock_app_status_done
        TFR     A,B
        dock_lookup error_names
        PSHS    X
        JSR     dock_ink_alert
        PULS    X
        LDD     #12*256+172
        JSR     draw_text
dock_app_status_done:
        RTS

faction_names:
        FDB name_fed,name_syn,name_guild,name_iron,name_anarchy
economy_names:
        FDB name_agri,name_ind,name_mine,name_tech,name_anarchy
hull_names:
        FDB name_cobra,name_adder,name_krait,name_python
error_names:
        FDB msg_invalid,msg_denied,msg_funds,msg_capacity
lobby_title:
        FCC "DOCK LOBBY"
        FCB 0
lobby_line1:
        FCC "1 MARKET"
        FCB 0
lobby_line2:
        FCC "2 SHIPYARD"
        FCB 0
lobby_line3:
        FCC "3 GALACTIC CHART"
        FCB 0
lobby_line4:
        FCC "4 WAR BULLETIN"
        FCB 0
lobby_line5:
        FCC "5 SAVE COMMANDER"
        FCB 0
lobby_line6:
        FCC "6 LAUNCH"
        FCB 0
lobby_line7:
        FCC "F SETTLE LOCAL BOUNTY"
        FCB 0
lobby_shore_leave:
        FCC "7 SHORE LEAVE (1 DAY)"
        FCB 0
lobby_failed:
        FCC "DISK OR ACTION ERROR"
        FCB 0
lobby_saved:
        FCC "COMMANDER SAVED"
        FCB 0
label_id:
        FCC "ID"
        FCB 0
label_tech:
        FCC "TECH"
        FCB 0
label_day:
        FCC "DAY"
        FCB 0
label_credits:
        FCC "CREDITS"
        FCB 0
label_fuel:
        FCC "FUEL"
        FCB 0
label_hull:
        FCC "HULL"
        FCB 0
label_cargo:
        FCC "CARGO"
        FCB 0
label_bounty:
        FCC "BOUNTY"
        FCB 0
label_standing:
        FCC "STANDING"
        FCB 0
label_integrity:
        FCC "HULL CONDITION"
        FCB 0
label_slash:
        FCC "/"
        FCB 0
name_fed:
        FCC "FEDERATION CORE"
        FCB 0
name_syn:
        FCC "RIM SYNDICATE"
        FCB 0
name_guild:
        FCC "FREE TRADERS GUILD"
        FCB 0
name_iron:
        FCC "IRON HEGEMONY"
        FCB 0
name_anarchy:
        FCC "ANARCHY"
        FCB 0
name_agri:
        FCC "AGRICULTURAL"
        FCB 0
name_ind:
        FCC "INDUSTRIAL"
        FCB 0
name_mine:
        FCC "MINING"
        FCB 0
name_tech:
        FCC "HIGH-TECH"
        FCB 0
name_cobra:
        FCC "COBRA MK III"
        FCB 0
name_adder:
        FCC "ADDER"
        FCB 0
name_krait:
        FCC "KRAIT"
        FCB 0
name_python:
        FCC "PYTHON"
        FCB 0
msg_invalid:
        FCC "INVALID REQUEST"
        FCB 0
msg_denied:
        FCC "ACTION DENIED"
        FCB 0
msg_funds:
        FCC "INSUFFICIENT CREDITS"
        FCB 0
msg_capacity:
        FCC "CAPACITY EXCEEDED"
        FCB 0

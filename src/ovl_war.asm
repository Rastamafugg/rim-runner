        INCLUDE "docked_imports.asm"
        INCLUDE "docked_macros.asm"
        ORG $4000
        FCC "RRO1"
        FCB 3,1
        FDB app_end-$4000,app_entry-$4000,app_zero_end-app_end,0,0
app_entry:
war_screen:
        JSR     dock_clear
        JSR     dock_ink_cyan
        dock_text war_title,12,10
        dock_text war_relations,12,23
        dock_text war_status_label,95,23
        dock_text war_days_label,142,23
        dock_text war_legend,12,82
        dock_text war_standing_header,12,108
        dock_text war_controls,12,184
        CLR     dock_sim_pair
        LDA     #33
        STA     war_y
war_relation:
        JSR     dock_ink_white
        JSR     gal_pair_factions
        PSHS    B
        TFR     A,B
        dock_lookup war_factions
        LDA     #12
        LDB     war_y
        JSR     draw_text
        PULS    B
        dock_lookup war_factions
        LDA     #47
        LDB     war_y
        JSR     draw_text
        JSR     gal_pair_record
        LDA     2,X
        STA     war_duration
        LDB     ,X
        CMPB    #1
        BNE     war_relation_name
        JSR     dock_ink_alert
        LDB     #1
war_relation_name:
        dock_lookup war_states
        LDA     #95
        LDB     war_y
        JSR     draw_text
        LDA     #142
        LDB     war_y
        STD     dock_pixel
        LDA     war_duration
        JSR     draw_u8_dec
        LDA     war_y
        ADDA    #7
        STA     war_y
        INC     dock_sim_pair
        LDA     dock_sim_pair
        CMPA    #6
        BLO     war_relation
        LDA     #12
        STA     war_x
        CLR     dock_index
war_notice:
        LDA     dock_index
        JSR     gal_record
        TST     3,X
        BNE     war_capture
        TST     ,X
        BPL     war_notice_next
        LDA     2,X
        BITA    #8
        BNE     war_blockade
        LDA     #'F
        BRA     war_draw_notice
war_capture:
        LDA     #'C
        BRA     war_draw_notice
war_blockade:
        LDA     #'B
war_draw_notice:
        STA     war_mark
        JSR     dock_ink_alert
        LDX     #war_mark
        LDA     war_x
        LDB     #94
        JSR     draw_text
        LDA     war_x
        ADDA    #4
        LDB     #94
        STD     dock_pixel
        LDA     dock_index
        JSR     draw_u8_dec
        LDA     war_x
        ADDA    #16
        STA     war_x
        CMPA    #244
        BHS     war_player
war_notice_next:
        INC     dock_index
        LDA     dock_index
        CMPA    #64
        BLO     war_notice
war_player:
        JSR     dock_ink_white
        CLR     dock_index
        LDA     #12
        STA     war_x
war_player_faction:
        LDB     dock_index
        dock_lookup war_factions
        LDA     war_x
        LDB     #120
        JSR     draw_text
        LDA     war_x
        LDB     #129
        STD     dock_pixel
        LDB     dock_index
        LDX     #cmdr_reputation
        LDA     B,X
        JSR     draw_s8_dec
        LDA     war_x
        LDB     #138
        STD     dock_pixel
        LDB     dock_index
        ASLB
        LDX     #cmdr_bounty
        LDD     B,X
        JSR     draw_u16_dec
        LDA     war_x
        ADDA    #45
        STA     war_x
        INC     dock_index
        LDA     dock_index
        CMPA    #5
        BLO     war_player_faction
        JSR     dock_ink_cyan
        TST     contract_type
        BEQ     war_offer
        dock_text war_accepted,12,154
        LDA     contract_target
        LDB     contract_type
        BRA     war_show_contract
war_offer:
        JSR     contract_offer
        BCS     war_none
war_show_contract:
        STA     war_target
        CMPB    #2
        BEQ     war_escort
        dock_text war_supply,84,154
        BRA     war_destination
war_escort:
        dock_text war_escort_text,84,154
war_destination:
        dock_byte war_target,168,154
        BRA     war_present
war_none:
        dock_text war_no_offer,12,154
war_present:
        JSR     dock_app_status
        JSR     wait_frame
war_input:
        JSR     dock_wait_key
        CMPA    #'B
        BEQ     war_leave
        CMPA    #13
        BEQ     war_accept
        CMPA    #32
        BNE     war_input
war_accept:
        LDA     #5
        LDX     #war_arg
        LDB     #1
        JSR     dock_mutate
        JSR     dock_app_result
        JMP     war_screen
war_leave:
        CLR     dock_error
        CLRA
        RTS
war_factions:
        FDB war_fed,war_syn,war_guild,war_iron,war_anarchy
war_states:
        FDB war_peace,war_fighting,war_truce
war_title:
        FCC "WAR BULLETIN"
        FCB 0
war_relations:
        FCC "FACTION PAIRS"
        FCB 0
war_status_label:
        FCC "STATUS"
        FCB 0
war_days_label:
        FCC "DAYS"
        FCB 0
war_legend:
        FCC "SYSTEMS   F FRONT   B BLOCKADE   C CAPTURE"
        FCB 0
war_standing_header:
        FCC "LOCAL RECORDS   STANDING / BOUNTY"
        FCB 0
war_controls:
        FCC "ENTER / SPACE ACCEPT CONTRACT   B / ESC RETURN"
        FCB 0
war_fed:
        FCC "FED"
        FCB 0
war_syn:
        FCC "SYN"
        FCB 0
war_guild:
        FCC "GUILD"
        FCB 0
war_iron:
        FCC "IRON"
        FCB 0
war_anarchy:
        FCC "ANARCHY"
        FCB 0
war_peace:
        FCC "PEACE"
        FCB 0
war_fighting:
        FCC "WAR"
        FCB 0
war_truce:
        FCC "TRUCE"
        FCB 0
war_accepted:
        FCC "ACTIVE CONTRACT"
        FCB 0
war_supply:
        FCC "4T FOOD TO ID"
        FCB 0
war_escort_text:
        FCC "ESCORT TO ID"
        FCB 0
war_no_offer:
        FCC "NO WAR-EFFORT CONTRACT AVAILABLE"
        FCB 0
app_end:
war_y EQU app_end
war_x EQU app_end+1
war_duration EQU app_end+2
war_target EQU app_end+3
war_mark EQU app_end+4
war_arg EQU app_end+6
app_zero_end EQU app_end+7

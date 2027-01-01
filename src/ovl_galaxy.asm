        INCLUDE "docked_imports.asm"
        INCLUDE "docked_macros.asm"
        ORG $4000
        FCC "RRO1"
        FCB 2,1
        FDB app_end-$4000,app_entry-$4000,app_zero_end-app_end,0,0
app_entry:
        LDA     cmdr_system
        STA     dock_cursor
chart_screen:
        JSR     chart_route
        JSR     dock_clear
        JSR     dock_ink_cyan
        dock_text chart_title,12,10
        dock_text chart_legend,12,19
        dock_text chart_controls,12,184
        CLR     dock_index
chart_star:
        LDA     dock_index
        JSR     gal_get_xy
        ASLA
        ADDA    #12
        ADDB    #31
        STD     chart_position
        LDA     dock_index
        JSR     gal_record
        LDA     ,X
        BMI     chart_alert
        ANDA    #7
        BEQ     chart_cyan
        CMPA    #2
        BEQ     chart_cyan
        CMPA    #3
        BEQ     chart_alert
        JSR     dock_ink_white
        BRA     chart_marker
chart_cyan:
        JSR     dock_ink_cyan
        BRA     chart_marker
chart_alert:
        JSR     dock_ink_alert
chart_marker:
        LDX     #chart_dot
        LDA     dock_index
        CMPA    dock_cursor
        BEQ     chart_selected
        CMPA    cmdr_system
        BEQ     chart_home
        LDB     dock_index
        LDU     #chart_previous
        LDB     B,U
        CMPB    #$FF
        BEQ     chart_test_reachable
        BMI     chart_path
chart_test_reachable:
        LDB     dock_index
        LDA     cmdr_system
        JSR     gal_grid_distance
        CMPA    #1
        BNE     chart_draw_star
        LDB     dock_index
        LDA     cmdr_system
        JSR     gal_jump_cost
        CMPA    cmdr_fuel
        BHI     chart_draw_star
        LDX     #chart_reachable
        BRA     chart_draw_star
chart_selected:
        LDX     #chart_selected_mark
        BRA     chart_draw_star
chart_home:
        LDX     #chart_current
        BRA     chart_draw_star
chart_path:
        LDX     #chart_route_mark
chart_draw_star:
        LDD     chart_position
        JSR     draw_text
        INC     dock_index
        LDA     dock_index
        CMPA    #64
        BLO     chart_star
        JSR     chart_details
        JSR     dock_app_status
        JSR     wait_frame
chart_input:
        JSR     dock_wait_key
        CMPA    #'B
        BEQ     chart_leave
        CMPA    #'J
        BEQ     chart_jump
        CMPA    #13
        BEQ     chart_jump
        LDB     #0
        CMPA    #'W
        BEQ     chart_move
        INCB
        CMPA    #'S
        BEQ     chart_move
        INCB
        CMPA    #'A
        BEQ     chart_move
        INCB
        CMPA    #'D
        BNE     chart_input
chart_move:
        PSHS    B
        LDA     dock_cursor
        JSR     gal_neighbors
        PULS    B
        LDX     #dock_adjacent
        LDA     B,X
        BMI     chart_input
        STA     dock_cursor
        CLR     dock_error
        BRA     chart_redraw
chart_jump:
        LDA     cmdr_system
        LDB     dock_cursor
        JSR     gal_grid_distance
        CMPA    #1
        BNE     chart_jump_denied
        LDA     chart_cost
        CMPA    cmdr_fuel
        BHI     chart_jump_denied
        STA     dock_cost
        LDA     dock_cursor
        STA     dock_target
        LDA     #1
        RTS
chart_jump_denied:
        LDA     #2
        STA     dock_error
chart_redraw:
        JMP     chart_screen
chart_leave:
        CLR     dock_error
        CLRA
        RTS

chart_details:
        JSR     dock_ink_white
        LDA     dock_cursor
        JSR     gal_system_name
        dock_text dock_name,12,128
        dock_text label_id,44,128
        dock_byte dock_cursor,60,128
        LDA     dock_cursor
        JSR     gal_record
        LDB     ,X
        ANDB    #7
        dock_lookup faction_names
        LDD     #90*256+128
        JSR     draw_text
        LDA     dock_cursor
        JSR     gal_metadata
        LDB     dock_economy
        dock_lookup economy_names
        LDD     #12*256+139
        JSR     draw_text
        dock_text label_tech,88,139
        dock_byte dock_tech,112,139
        LDA     dock_cursor
        JSR     gal_record
        LDA     2,X
        BITA    #8
        BNE     chart_blockade
        TST     ,X
        BPL     chart_cost_label
        JSR     dock_ink_alert
        dock_text chart_front,140,139
        BRA     chart_cost_label
chart_blockade:
        JSR     dock_ink_alert
        dock_text chart_blockaded,140,139
chart_cost_label:
        JSR     dock_ink_white
        dock_text chart_fuel,12,151
        LDA     cmdr_system
        LDB     dock_cursor
        JSR     gal_jump_cost
        STA     chart_cost
        dock_byte chart_cost,56,151
        dock_text chart_hops,96,151
        dock_byte chart_steps,120,151
        RTS

; Breadth-first search over all cardinal links. Use overlay scratch for
; the queue and predecessors. Bit 7 marks the final path after the search.
chart_route:
        LDX     #chart_previous
        LDD     #$FFFF
chart_route_clear:
        STD     ,X++
        CMPX    #chart_queue
        BLO     chart_route_clear
        CLR     chart_steps
        CLR     chart_head
        LDA     cmdr_system
        STA     chart_queue
        LDB     #1
        STB     chart_tail
        LDX     #chart_previous
        STA     A,X
chart_bfs:
        LDB     chart_head
        CMPB    chart_tail
        BHS     chart_route_done
        LDX     #chart_queue
        LDA     B,X
        INC     chart_head
        CMPA    dock_cursor
        BEQ     chart_backtrack
        STA     chart_parent
        JSR     gal_neighbors
        LDY     #dock_adjacent
chart_visit:
        LDB     ,Y+
        BMI     chart_visit_next
        LDX     #chart_previous
        LDA     B,X
        BPL     chart_visit_next
        LDA     chart_parent
        STA     B,X
        TFR     B,A
        LDB     chart_tail
        LDX     #chart_queue
        STA     B,X
        INC     chart_tail
chart_visit_next:
        CMPY    #dock_adjacent+4
        BLO     chart_visit
        BRA     chart_bfs
chart_backtrack:
        CMPA    cmdr_system
        BEQ     chart_route_done
        LDX     #chart_previous
        LDB     A,X
        PSHS    B
        ORB     #$80
        STB     A,X
        PULS    A
        INC     chart_steps
        BRA     chart_backtrack
chart_route_done:
        RTS
chart_title:
        FCC "GALACTIC CHART"
        FCB 0
chart_legend:
        FCC "O CURRENT  @ CURSOR  + REACHABLE  * ROUTE"
        FCB 0
chart_controls:
        FCC "W/S/A/D CURSOR   J / ENTER JUMP   B / ESC RETURN"
        FCB 0
chart_dot:
        FCC "."
        FCB 0
chart_selected_mark:
        FCC "@"
        FCB 0
chart_current:
        FCC "O"
        FCB 0
chart_reachable:
        FCC "+"
        FCB 0
chart_route_mark:
        FCC "*"
        FCB 0
chart_front:
        FCC "ACTIVE FRONT"
        FCB 0
chart_blockaded:
        FCC "BLOCKADED"
        FCB 0
chart_fuel:
        FCC "FUEL COST"
        FCB 0
chart_hops:
        FCC "HOPS"
        FCB 0
app_end:
chart_position EQU app_end
chart_cost EQU app_end+2
chart_steps EQU app_end+3
chart_head EQU app_end+4
chart_tail EQU app_end+5
chart_parent EQU app_end+6
chart_previous EQU app_end+7
chart_queue EQU chart_previous+64
app_zero_end EQU chart_queue+64

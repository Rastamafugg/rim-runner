        PRAGMA autobranchlength
        ORG $C000
bank2_start:
        JMP     dock_lobby
dock_services:
        JMP     wait_frame
        JMP     poll_input
        JMP     draw_text
        JMP     dock_query
        JMP     dock_mutate
        INCLUDE "docked_ui.asm"
        INCLUDE "docked_save.asm"
        INCLUDE "docked_galaxy.asm"
        INCLUDE "docked_trade.asm"
        INCLUDE "docked_apps.asm"
bank2_end:

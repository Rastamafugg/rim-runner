; lwasm raw output concatenates the emitted bytes across ORG directives.
; Bank 1 starts with its directly callable code, then the image for RAM.
HOT_PASS        SET 0
ASSET_PASS      SET 1
        ORG $C000
bank1_start:
bank1_copy_image:
        LDX     #bank1_image
        LDU     #bank1_ram_start
bank1_copy_next:
        LDA     ,X+
        STA     ,U+
        CMPU    #bank1_ram_end
        BLO     bank1_copy_next
        RTS
        INCLUDE "cockpit.asm"
        INCLUDE "tables.asm"
bank1_image:

; The disk code, arena setup and less common paths can call Bank 0 normally
; from RAM. Fallback mesh pointers also remain valid while Bank 0 is mapped.
COLD_PASS       SET 1
ASSET_PASS      SET 0
        ORG $2000
bank1_ram_start:
        INCLUDE "disk.asm"
        INCLUDE "scenario.asm"
        INCLUDE "scene.asm"
        INCLUDE "video.asm"
        INCLUDE "docking.asm"
        INCLUDE "combat_effects.asm"
        INCLUDE "reciprocal_init.asm"
        INCLUDE "celestials.asm"
        INCLUDE "models.asm"
        INCLUDE "rrm3.asm"
        INCLUDE "flight_rcs.asm"
        INCLUDE "tactics.asm"
bank1_ram_end:
bank1_end       EQU bank1_image+bank1_ram_end-bank1_ram_start

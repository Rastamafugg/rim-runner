; Optional, checksummed directory extension. Runs in the sector already read at $0900.
        INCLUDE "far_imports.asm"
        ORG FAR_BOOT
far_boot:
        TST     scenario_active
        BNE     far_boot_done
        TST     disk_desc_size
        BEQ     far_boot_done
        LDA     #18             ; track 3 ends at sector 18
        STA     disk_mesh_left
        LDX     #FAR_BASE
        LDD     #$0301
        JSR     disk_read_run
        BCS     far_boot_done
        LDD     FAR_BASE
        CMPD    #$5252
        BNE     far_boot_done
        LDD     FAR_BASE+2
        CMPD    #$5350
        BNE     far_boot_done
        LDD     FAR_BASE+4
        CMPD    #$0801          ; eight hulls, version 1
        BNE     far_boot_done
        LDA     #12
        STA     disk_mesh_left
        LDD     #$0401
        LDX     #FAR_BASE+18*256
        JSR     disk_read_run
        BCS     far_boot_done
        LDX     #FAR_BASE+8
        LDY     #FAR_LIMIT-FAR_BASE-8
        JSR     disk_checksum
        CMPD    FAR_BASE+6
        BNE     far_boot_done
        LDX     #FAR_FRAME
        STX     far_frame_hook
        INC     far_fleet_loaded
far_boot_done:
        RTS

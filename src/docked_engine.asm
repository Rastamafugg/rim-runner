docked_boot:
        TST     disk_present
        BEQ     docked_boot_done
        TST     scenario_active
        BNE     docked_boot_done
        JSR     dock_read_directory
        BCS     docked_boot_done
        INC     docked_available
        LDX     #dock_initialize
        JSR     call_docked
        JSR     place_celestials
docked_boot_done:
        RTS

dock_read_directory:
        LDD     #DOCK_DIRECTORY
        LDX     #DISK_BUFFER
        JSR     disk_read_sector
        BCS     dock_directory_done
        LDD     DISK_BUFFER
        CMPD    #$5252
        BNE     dock_format_error
        LDD     DISK_BUFFER+2
        CMPD    #$4431
        BNE     dock_format_error
        LDD     DISK_BUFFER+4
        CMPD    #$0104
        BNE     dock_format_error
        ANDCC   #$FE
dock_directory_done:
        RTS
dock_format_error:
        JMP     disk_bad_format

dock_request:
        PSHS    U
        LDX     #dock_scan_port
        JSR     call_docked
        PULS    U
        TST     dock_denied
        BNE     dock_rejected
        INC     docked_mode
        ANDCC   #$FE
        RTS
dock_rejected:
        ORCC    #1
        RTS

docked_dispatch:
        CLR     active_overlay
        LDX     #objects
dock_forget_meshes:
        CLR     ,X
        CLR     1,X
        CLR     OBJ_HULL,X
        CLR     OBJ_HULL+1,X
        LEAX    OBJ_SIZE,X
        CMPX    #objects+N_OBJECTS*OBJ_SIZE
        BLO     dock_forget_meshes
        CLR     disk_hull
        CLR     disk_hull+1
        CLR     disk_hull_desc
        CLR     disk_hull_desc+1
        LDX     #dock_lobby
        JSR     call_docked
dock_dispatch_action:
        STA     dock_action
        LBEQ    docked_dispatch
        CMPA    #1
        BEQ     dock_launch
        CMPA    #2
        BEQ     dock_save_action
        CMPA    #6
        LBHI    docked_dispatch
        SUBA    #2
        STA     dock_pending_app
        JSR     dock_read_directory
        BCS     dock_io_error
        LDB     dock_pending_app
        DECB
        ASLB
        ASLB
        LDX     #DISK_BUFFER+8
        ABX
        LDA     ,X
        LDB     dock_pending_app
        ASLB
        ADDB    #6
        PSHS    B
        CMPA    ,S+
        BNE     dock_bad_app
        LDB     1,X
        BEQ     dock_bad_app
        CMPB    #18
        BHI     dock_bad_app
        STB     disk_mesh_left
        STB     dock_saved_qty
        PSHS    A
        LDD     2,X
        STD     dock_app_bytes
        PULS    A
        LDB     #1
        LDX     #DOCK_OVERLAY
        JSR     disk_read_run
        BCS     dock_io_error
        LDX     #dock_run_overlay
        JSR     call_docked
        BRA     dock_dispatch_action
dock_bad_app:
        JSR     disk_bad_format
dock_io_error:
        LDA     disk_status
        STA     dock_error
        LBRA    docked_dispatch

dock_save_action:
        LDX     #dock_save
        JSR     call_docked
        STA     dock_error
        LBRA    docked_dispatch

dock_launch:
        JSR     disk_read_directory
        BCS     dock_launch_failed
        JSR     rrm3_disk_read
        BCS     dock_launch_failed
        LDD     MESH_TABLE+6*KRAIT_ID+2
        ADDD    #OVERLAY_BASE
        STD     disk_hull
        LDD     MESH_TABLE+6*KRAIT_ID+4
        ADDD    disk_hull
        SUBD    #HULL_SIZE
        STD     disk_hull_desc
        LDX     #dock_commit_jump
        JSR     call_docked
        JSR     scene_init
        JSR     dock_spawn_encounters
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX
        LDY     #camera_matrix
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX+12
        LDY     #objects+OBJ_SIZE+OBJ_POS
        LDU     #ship_pos
dock_launch_axis:
        LDD     ,X++
        STD     <q14_factor
        LDD     #DOCK_RETRY_Z*256
        JSR     multiply_q14
        JSR     wide_start
        JSR     round_q14_sum
        ADDD    ,Y++
        STD     ,U++
        CMPU    #ship_pos+6
        BLO     dock_launch_axis
        LDX     #ship_pos
        LDY     #system_pos
dock_launch_origin:
        LDD     ,X++
        STD     1,Y
        TST     -2,X
        BPL     dock_launch_positive
        LDA     #$FF
        BRA     dock_launch_sign
dock_launch_positive:
        CLRA
dock_launch_sign:
        STA     ,Y
        LEAY    3,Y
        CMPX    #ship_pos+6
        BLO     dock_launch_origin
        CLR     <throttle
        CLR     active_overlay
        CLR     docked_mode
        RTS
dock_launch_failed:
        CLR     dock_cost
        LBRA    dock_io_error

; The application window is the staging area when returning to flight.
; Promote the pack to the renderer's existing address before validation.
dock_rrm3_read_run:
        TST     docked_mode
        LBEQ    disk_read_run
        LDX     #DOCK_OVERLAY
        JSR     disk_read_run
        BCS     dock_rrm3_done
        LDD     disk_mesh_size
        ADDD    #DOCK_OVERLAY
        PSHS    D
        LDX     #DOCK_OVERLAY
        LDU     #OVERLAY_BASE
dock_rrm3_copy:
        LDA     ,X+
        STA     ,U+
        CMPX    ,S
        BLO     dock_rrm3_copy
        LEAS    2,S
        ANDCC   #$FE
dock_rrm3_done:
        RTS

dock_sync_clock:
        TST     docked_available
        BEQ     dock_sync_done
        PSHS    D,X,Y,U
        LDX     #dock_catch_up
        JSR     call_docked
        PULS    D,X,Y,U
dock_sync_done:
        RTS

dock_spawn_encounters:
        LDX     #dock_choose_encounters
        JSR     call_docked
        LDU     #objects
        LDB     dock_spawn0
        BSR     dock_spawn_slot
        LDU     #objects+2*OBJ_SIZE
        LDB     dock_spawn1
        BSR     dock_spawn_slot
        LDD     objects+OBJ_POS
        NEGA
        NEGB
        SBCA    #0
        STD     objects+2*OBJ_SIZE+OBJ_POS
        LDA     #1
        STA     tactics_enabled
        RTS
dock_spawn_slot:
        ASLB
        LDX     #dock_traffic
        ABX
        LDX     ,X
        JMP     scenario_bind_slot

dock_traffic:
        FDB dock_traffic_trader,dock_traffic_pirate,dock_traffic_asp,dock_traffic_viper
dock_traffic_trader:
        FCB 6,SIDE_NEUTRAL,ROLE_TRADER,0
        FDB -30*256,10*256,90*256
dock_traffic_pirate:
        FCB 5,SIDE_HOSTILE,ROLE_COMBAT,0
        FDB -18*256,-4*256,78*256
dock_traffic_asp:
        FCB 7,SIDE_FRIENDLY,ROLE_COMBAT,0
        FDB -44*256,12*256,86*256
dock_traffic_viper:
        FCB 4,SIDE_FRIENDLY,ROLE_COMBAT,0
        FDB -26*256,14*256,108*256

; The gateway temporarily maps Bank 0 while waiting for the real VSYNC IRQ.
dock_present:
        INC     <swap_req
dock_vsync:
        ANDCC   #$EF
        TST     <swap_req
        BNE     dock_vsync
        ORCC    #$10
        RTS

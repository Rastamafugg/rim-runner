        IF HOT_PASS
MPI_SELECT      EQU $FF7F
FDC_LATCH       EQU $40         ; direct page $FF in the RAM shim
FDC_STATUS      EQU $48
FDC_TRACK       EQU $49
FDC_SECTOR      EQU $4A
FDC_DATA        EQU $4B
FDC_BUSY        EQU $01
FDC_DRQ         EQU $02
FDC_READ        EQU $80
FDC_WRITE       EQU $A0
DISK_UNAVAILABLE EQU $80
DISK_TIMEOUT    EQU $81
DISK_FORMAT     EQU $82
DISK_SHORT      EQU $83
DISK_VERIFY     EQU $84

DIR_MESH        EQU 4           ; track, sector, sector count
DIR_SAVE        EQU 7           ; track, sector
DIR_SIZE        EQU 9           ; mesh bytes, checksum word follows
MESH_TABLE      EQU OVERLAY_BASE+8
MESH_PAYLOAD    EQU MESH_TABLE+6*HULL_COUNT
SAVE_CREDITS    EQU 5
SAVE_KILLS      EQU 9
SAVE_SHIP       EQU 11
SAVE_DAY        EQU 35
SAVE_MINUTE     EQU SAVE_DAY+2
SAVE_CHECKSUM   EQU 254

        ENDC
        IF COLD_PASS
disk_init:
        LDD     #600
        STD     cmdr_credits+2
        LDA     #1              ; Adder, forward Pulse Laser
        STA     cmdr_ship_class
        STA     cmdr_modules
        LDA     #DISK_UNAVAILABLE
        STA     disk_status

        ; Test both patterns. Restore the old byte even when $4000 mirrors $0000.
        LDX     #OVERLAY_BASE
        LDB     ,X
        LDA     $0000
        PSHS    A,B
        LDA     #$55
        STA     ,X
        CMPA    ,X
        BNE     disk_ram_missing
        LDA     $0000
        CMPA    ,S
        BNE     disk_ram_missing
        COM     ,X
        LDA     ,X
        CMPA    #$AA
        BNE     disk_ram_missing
        LDA     $0000
        CMPA    ,S
        BEQ     disk_ram_ready
disk_ram_missing:
        PULS    A,B
        STB     ,X
        RTS
disk_ram_ready:
        PULS    A,B
        STB     ,X
        INC     ram_32k

        LDA     MPI_SELECT
        BITA    #$33            ; both paths must start in slot 1
        BNE     disk_init_done
        LDX     #disk_shim
        LDU     #DISK_RAM
disk_copy_shim:
        LDA     ,X+
        STA     ,U+
        CMPX    #disk_shim_end
        BLO     disk_copy_shim
        JSR     disk_read_directory
        BCS     disk_init_done
        IF TARGET_COCO3
        JSR     rrm3_disk_read
        BCC     disk_pack_ready
        ENDC
        LDA     DISK_DIRECTORY+DIR_MESH+2
        STA     disk_mesh_left
        LDD     DISK_DIRECTORY+DIR_SIZE
        STD     disk_mesh_size
        LDD     DISK_DIRECTORY+DIR_SIZE+2
        STD     disk_mesh_sum
        LDD     DISK_DIRECTORY+DIR_MESH
        LDX     #OVERLAY_BASE
        BSR     disk_read_run
        BCS     disk_init_done
        JSR     disk_validate_meshes
        BCS     disk_init_done
        IF TARGET_COCO3
disk_pack_ready:
        ENDC
        INC     disk_present
        JSR     disk_read_scenario
        IFEQ TARGET_COCO3
        ; Check the optional bootstrap before executing directory bytes.
        LDX     #FAR_BOOT
        LDY     #254-32
        JSR     disk_checksum
        EORA    #$53
        CMPD    ,X
        BNE     disk_no_fleet
        JSR     FAR_BOOT
disk_no_fleet:
        ENDC
        LDD     MESH_TABLE+6*KRAIT_ID+2
        ADDD    #OVERLAY_BASE
        STD     disk_hull
        LDD     #legacy_krait_hull
        TST     disk_desc_size
        BEQ     disk_bind_hull
        LDD     MESH_TABLE+6*KRAIT_ID+4
        ADDD    disk_hull
        SUBD    #HULL_SIZE
disk_bind_hull:
        STD     disk_hull_desc
        JMP     disk_load_record
disk_init_done:
        RTS

; Read disk_mesh_left consecutive sectors starting at D, into X.
disk_read_run:
        PSHS    D,X
        JSR     disk_read_sector
        PULS    D,X
        BCS     disk_init_done
        LEAX    256,X
        INCB
        IF TARGET_COCO3
        CMPB    #19
        BLO     disk_run_next
        INCA
        LDB     #1
disk_run_next:
        ENDC
        DEC     disk_mesh_left
        BNE     disk_read_run
        IF TARGET_COCO3
        ANDCC   #$FE
        ENDC
        RTS

disk_read_directory:
        LDD     #$0101
        LDX     #DISK_DIRECTORY
        JSR     disk_read_sector
        BCS     disk_directory_done
        LDD     DISK_DIRECTORY
        CMPD    #$5249          ; RI
        BNE     disk_bad_format
        LDD     DISK_DIRECTORY+2
        CMPD    #$4D31          ; M1
        BNE     disk_bad_format
        LDD     DISK_DIRECTORY+DIR_MESH
        CMPD    #$0102
        BNE     disk_bad_format
        LDA     DISK_DIRECTORY+DIR_MESH+2
        BEQ     disk_bad_format
        CMPA    #17             ; mesh sectors must stay on track 1
        BHI     disk_bad_format
        LDD     DISK_DIRECTORY+DIR_SAVE
        CMPD    #$2201          ; fixed Commander sector, track 34
        BNE     disk_bad_format
        STD     disk_save_location
        LDD     DISK_DIRECTORY+DIR_SIZE
        CMPD    #MESH_PAYLOAD-OVERLAY_BASE+1
        BLO     disk_bad_format
        SUBD    #1
        INCA                    ; ceil(mesh bytes / 256)
        CMPA    DISK_DIRECTORY+DIR_MESH+2
        BNE     disk_bad_format
        ANDCC   #$FE
disk_directory_done:
        RTS

disk_bad_format:
        LDA     #DISK_FORMAT
disk_fail:
        STA     disk_status
        ORCC    #$01
        RTS

disk_validate_meshes:
        LDD     OVERLAY_BASE
        CMPD    #$5252          ; RR
        BNE     disk_bad_format
        CLR     disk_desc_size
        CLR     disk_detail_format
        LDD     OVERLAY_BASE+2
        CMPD    #$4D31          ; RRM1, geometry only
        BEQ     disk_mesh_count
        CMPD    #$4D32          ; RRM2, geometry and descriptor
        BEQ     disk_mesh_descriptor
        CMPD    #$4D33          ; RRM3, descriptor and face-attached detail edges
        BNE     disk_bad_format
        INC     disk_detail_format
disk_mesh_descriptor:
        LDA     #HULL_SIZE
        STA     disk_desc_size
disk_mesh_count:
        LDD     OVERLAY_BASE+4
        IF TARGET_COCO3
        CMPA    disk_pack_count
        BNE     disk_bad_format
        TSTB
        ELSE
        CMPD    #HULL_COUNT*256
        ENDC
        BNE     disk_bad_format
        LDD     OVERLAY_BASE+6
        CMPD    disk_mesh_size
        BNE     disk_bad_format
        LDX     #OVERLAY_BASE
        LEAY    D,X
        STY     disk_mesh_end
        LDY     disk_mesh_size
        JSR     disk_checksum
        CMPD    disk_mesh_sum
        BNE     disk_bad_format

        IF TARGET_COCO3
        LDA     disk_pack_count
        LDB     #6
        MUL
        ADDD    #MESH_TABLE
        TFR     D,U
        ELSE
        LDU     #MESH_PAYLOAD
        ENDC
        LDX     #MESH_TABLE
        STX     disk_mesh_row
        CLR     disk_mesh_id
disk_mesh_validate_row:
        LDX     disk_mesh_row
        LDA     ,X
        CMPA    disk_mesh_id
        IF TARGET_COCO3
        LBNE    disk_mesh_bad_row
        ELSE
        BNE     disk_mesh_bad_row
        ENDC
        IF TARGET_COCO3
        LDB     1,X
        CMPA    #HULL_COUNT
        BLO     disk_validate_single
        CMPB    #2
        LBLO    disk_mesh_bad_row
        CMPB    #MAX_PARTS
        LBHI    disk_mesh_bad_row
        BRA     disk_record_bounds
disk_validate_single:
        CMPB    #1
        LBHI    disk_mesh_bad_row
disk_record_bounds:
        ELSE
        TST     1,X
        BNE     disk_mesh_bad_row
        ENDC
        LDD     2,X
        CMPD    disk_mesh_size
        BHS     disk_mesh_bad_row
        ADDD    #OVERLAY_BASE
        PSHS    U
        CMPD    ,S++
        BNE     disk_mesh_bad_row
        LEAY    3,U
        CMPY    disk_mesh_end
        BHI     disk_mesh_bad_row
        LDD     4,X
        CMPD    disk_mesh_size
        BHS     disk_mesh_bad_row
        LEAX    D,U
        STX     disk_transfer_buffer
        CMPX    disk_mesh_end
        BHI     disk_mesh_bad_row
        IF TARGET_COCO3
        LDA     disk_mesh_id
        CMPA    #HULL_COUNT
        LBHS    rrm3_validate_parts
disk_validate_geometry:
        ENDC
        LDA     ,U+
        CMPA    #4
        BLO     disk_mesh_bad_row
        CMPA    #MAX_VERTICES
        BHI     disk_mesh_bad_row
        STA     disk_vertices
        LDA     ,U+
        CMPA    #4
        BLO     disk_mesh_bad_row
        CMPA    #16
        BHI     disk_mesh_bad_row
        STA     disk_faces
        LDB     ,U+
        STB     disk_edges
        PSHS    A
        TFR     B,A
        ADDA    #2
        SUBA    ,S+
        CMPA    #4
        BLO     disk_mesh_bad_row
        CMPA    #16
        BHI     disk_mesh_bad_row
        CMPA    disk_vertices
        BHI     disk_mesh_bad_row
        BEQ     disk_mesh_hull_vertices
        TST     disk_detail_format
        BNE     disk_mesh_hull_vertices
disk_mesh_bad_row:
        LBRA    disk_bad_format
disk_mesh_hull_vertices:
        DECA
        LDB     #VERT_SIZE
        MUL
        STB     disk_hull_limit
        LDA     disk_vertices
        LDB     #3
        MUL
        LEAU    D,U
        LDA     disk_faces
        LDB     #5
        MUL
        LEAU    D,U
        LDA     disk_edges
        LDB     #4
        MUL
        LEAY    D,U
        TST     disk_detail_format
        BEQ     disk_mesh_check_end
        CMPY    disk_transfer_buffer
        LBHS    disk_bad_format
        LDA     ,Y+
        CMPA    #MAX_DETAILS
        LBHI    disk_bad_format
        LDB     #3
        MUL
        LEAY    D,Y
disk_mesh_check_end:
        IF TARGET_COCO3
        TST     disk_part_left
        BNE     disk_mesh_geometry_end
        ENDC
        LDB     disk_desc_size
        LEAY    B,Y
        IF TARGET_COCO3
disk_mesh_geometry_end:
        ENDC
        CMPY    disk_transfer_buffer
        BNE     disk_mesh_bad_descriptor
        LDA     disk_vertices
        DECA
        LDB     #VERT_SIZE
        MUL
        STB     disk_vertices   ; maximum byte offset, up to 23*11 = 253
        LDB     disk_hull_limit
disk_mesh_validate_edge:
        IF TARGET_COCO3
        LBSR    disk_validate_edge_vertices
        ELSE
        BSR     disk_validate_edge_vertices
        ENDC
        LDA     ,U+
        CMPA    disk_faces
        BHS     disk_mesh_bad_descriptor
        LDA     ,U+
        CMPA    disk_faces
        BHS     disk_mesh_bad_descriptor
        DEC     disk_edges
        BNE     disk_mesh_validate_edge
        TST     disk_detail_format
        BEQ     disk_validate_descriptor
        LDA     ,U+
        STA     disk_edges
        BEQ     disk_validate_descriptor
        LDB     disk_vertices
disk_validate_detail_edge:
        BSR     disk_validate_edge_vertices
        LDA     ,U+
        CMPA    #$FF
        BEQ     disk_detail_next
        CMPA    disk_faces
        BHS     disk_mesh_bad_descriptor
disk_detail_next:
        DEC     disk_edges
        BNE     disk_validate_detail_edge
disk_validate_descriptor:
        IF TARGET_COCO3
        TST     disk_part_left
        LBNE    rrm3_validate_next_part
disk_validate_hull_fields:
        ENDC
        TST     disk_desc_size
        BEQ     disk_mesh_next_row
        LDA     HULL_RADIUS,U
        BEQ     disk_mesh_bad_descriptor
        CMPA    #36
        BHI     disk_mesh_bad_descriptor
        LDA     HULL_TURN,U
        CMPA    #15
        BHI     disk_mesh_bad_descriptor
        LDA     HULL_FLAGS,U
        ANDA    #$F0
        BEQ     disk_mesh_descriptor_end
disk_mesh_bad_descriptor:
        LBRA    disk_bad_format
disk_mesh_descriptor_end:
        LEAU    HULL_SIZE,U
        IF TARGET_COCO3
        LDA     disk_mesh_id
        CMPA    #HULL_COUNT
        BLO     disk_mesh_next_row
        LEAU    HULL_EXT_SIZE-HULL_SIZE,U
        ENDC
disk_mesh_next_row:
        LDX     disk_mesh_row
        LEAX    6,X
        STX     disk_mesh_row
        INC     disk_mesh_id
        LDA     disk_mesh_id
        IF TARGET_COCO3
        CMPA    disk_pack_count
        ELSE
        CMPA    #HULL_COUNT
        ENDC
        LBLO    disk_mesh_validate_row
        CMPU    disk_mesh_end
        LBNE    disk_bad_format
        ANDCC   #$FE
        RTS
disk_validate_edge_vertices:
        LDA     ,U+
        BSR     disk_vertex_offset
        BCS     disk_edge_invalid
        LDA     ,U+
        BSR     disk_vertex_offset
        BCC     disk_vertex_aligned
disk_edge_invalid:
        LEAS    2,S
        LBRA    disk_bad_format
disk_vertex_offset:
        PSHS    B
        CMPA    ,S+
        BHI     disk_vertex_invalid
        TSTA
        BEQ     disk_vertex_aligned
disk_vertex_multiple:
        SUBA    #VERT_SIZE
        BHI     disk_vertex_multiple
        RTS                     ; carry set on nonzero remainder
disk_vertex_aligned:
        ANDCC   #$FE
        RTS
disk_vertex_invalid:
        ORCC    #$01
        RTS

        ENDC
        IF HOT_PASS
; Trigger on the key-down transition. The main loop has drained any pending swap.
disk_input:
        IF TARGET_COCO3
        TST     docked_available
        BNE     disk_input_done
        ENDC
        LDA     <keys_extra
        ANDA    #DISK_SAVE_KEY+DISK_LOAD_KEY
        LDB     disk_keys
        STA     disk_keys
        COMB
        ANDB    disk_keys
        BITB    #DISK_SAVE_KEY
        LBNE    disk_save_cmdr
        BITB    #DISK_LOAD_KEY
        IF TARGET_COCO3
        LBNE    disk_load_cmdr
        ELSE
        BNE     disk_load_cmdr
        ENDC
        IF TARGET_COCO3
disk_input_done:
        ENDC
        RTS

        ENDC
        IF COLD_PASS
; Carry set and disk_status nonzero on failure. An invalid load preserves
; the live Commander fields. cmdr_loaded reports the last load result.
disk_load_cmdr:
        CLR     cmdr_loaded
        TST     disk_present
        LBEQ    disk_cmdr_unavailable
        JSR     disk_read_directory
        LBCS    disk_cmdr_done
disk_load_record:
        LDD     disk_save_location
        LDX     #DISK_BUFFER
        LBSR    disk_read_sector
        LBCS    disk_cmdr_done
        LDD     DISK_BUFFER
        CMPD    #$434D          ; CM
        LBNE    disk_bad_format
        LDD     DISK_BUFFER+2
        CMPD    #$4452          ; DR
        LBNE    disk_bad_format
        LDA     DISK_BUFFER+4
        CMPA    #1
        LBNE    disk_bad_format
        LDA     DISK_BUFFER+SAVE_SHIP
        CMPA    #HULL_COUNT
        LBHS    disk_bad_format
        LDX     #DISK_BUFFER
        LDY     #SAVE_CHECKSUM
        BSR     disk_checksum
        CMPD    DISK_BUFFER+SAVE_CHECKSUM
        LBNE    disk_bad_format
        LDD     DISK_BUFFER+SAVE_MINUTE
        CMPD    #1440
        LBHS    disk_bad_format
        STD     game_minute
        LDD     DISK_BUFFER+SAVE_DAY
        STD     game_day
        LDD     DISK_BUFFER+SAVE_CREDITS
        STD     cmdr_credits
        LDD     DISK_BUFFER+SAVE_CREDITS+2
        STD     cmdr_credits+2
        LDD     DISK_BUFFER+SAVE_KILLS
        STD     <kills
        LDX     #DISK_BUFFER+SAVE_SHIP
        LDU     #cmdr_ship_class
disk_cmdr_unpack:
        LDA     ,X+
        STA     ,U+
        CMPU    #cmdr_end
        BLO     disk_cmdr_unpack
        INC     cmdr_loaded
        JSR     place_celestials
        ANDCC   #$FE
disk_cmdr_done:
        RTS
disk_cmdr_unavailable:
        LDA     #DISK_UNAVAILABLE
        LBRA    disk_fail

disk_checksum:
        CLRA
        CLRB
disk_sum_byte:
        ADDB    ,X+
        ADCA    #0
        LEAY    -1,Y
        BNE     disk_sum_byte
        RTS

disk_save_cmdr:
        TST     disk_present
        LBEQ    disk_cmdr_unavailable
        ; Confirm that the inserted disk is a Rim Runner disk before writing.
        JSR     disk_read_directory
        LBCS    disk_cmdr_done
        LDX     #DISK_BUFFER
        LDD     #0
disk_cmdr_clear:
        STD     ,X++
        CMPX    #DISK_BUFFER+256
        BLO     disk_cmdr_clear
        LDD     #$434D
        STD     DISK_BUFFER
        LDD     #$4452
        STD     DISK_BUFFER+2
        LDA     #1
        STA     DISK_BUFFER+4
        LDD     cmdr_credits
        STD     DISK_BUFFER+SAVE_CREDITS
        LDD     cmdr_credits+2
        STD     DISK_BUFFER+SAVE_CREDITS+2
        LDD     <kills
        STD     DISK_BUFFER+SAVE_KILLS
        LDX     #cmdr_ship_class
        LDU     #DISK_BUFFER+SAVE_SHIP
disk_cmdr_pack:
        LDA     ,X+
        STA     ,U+
        CMPX    #cmdr_end
        BLO     disk_cmdr_pack
        LDD     game_day
        STD     DISK_BUFFER+SAVE_DAY
        LDD     game_minute
        STD     DISK_BUFFER+SAVE_MINUTE
        LDX     #DISK_BUFFER
        LDY     #SAVE_CHECKSUM
        BSR     disk_checksum
        STD     DISK_BUFFER+SAVE_CHECKSUM
        LDD     disk_save_location
        LDX     #DISK_BUFFER
        BSR     disk_write_sector
        LBCS    disk_cmdr_done
        LDD     disk_save_location
        LDX     #DISK_READBACK
        BSR     disk_read_sector
        LBCS    disk_cmdr_done
        LDX     #DISK_BUFFER
        LDU     #DISK_READBACK
disk_cmdr_compare:
        LDA     ,X+
        CMPA    ,U+
        BNE     disk_cmdr_mismatch
        CMPX    #DISK_BUFFER+256
        BLO     disk_cmdr_compare
        ANDCC   #$FE
        RTS
disk_cmdr_mismatch:
        LDA     #DISK_VERIFY
        LBRA    disk_fail

; D = track/sector, X = exactly 256 bytes of readable/writable RAM.
disk_read_sector:
        PSHS    A
        LDA     #FDC_READ
        BRA     disk_call_shim
disk_write_sector:
        PSHS    A
        LDA     #FDC_WRITE
disk_call_shim:
        STA     disk_command
        PULS    A
        JMP     DISK_RAM

; Relative branches/calls and fixed RAM/I/O operands only. The MPI may page
; out the cartridge, including the return address, until disk_shim_exit.
disk_shim:
        PSHS    CC,DP
        ORCC    #$50
        STD     disk_track
        STX     disk_transfer_buffer
        LDA     PIA0_CB
        ANDA    #$3F
        PSHS    A
        ANDA    #$FE
        STA     PIA0_CB
        LDA     PIA0_B
        LDA     NMI_HOOK
        LDX     NMI_HOOK+1
        PSHS    A,X
        LDA     #$7E
        STA     NMI_HOOK
        LDX     #DISK_RAM+disk_nmi-disk_shim
        STX     NMI_HOOK+1
        STA     $FFD8
        STA     $FFD6
        LDA     #$FF
        TFR     A,DP
        SETDP $FF
        LDA     #$33
        STA     <MPI_SELECT
        LDA     <MPI_SELECT
        ANDA    #$33
        CMPA    #$33
        LBEQ    disk_shim_select
        LDA     #DISK_UNAVAILABLE
        LBRA    disk_shim_exit
disk_shim_select:
        LDA     #$29            ; drive 0, motor, double density and disk NMI
        STA     <FDC_LATCH
        LDA     <FDC_STATUS
        CMPA    #$FF            ; undriven controller registers
        LBEQ    disk_shim_no_fdc
        LDX     #24000          ; ~135 ms at 0.895 MHz
disk_motor_wait:
        LEAX    -1,X
        BNE     disk_motor_wait
        LDA     #2
        STA     disk_attempts
disk_shim_try:
        TST     disk_head_known
        BNE     disk_seek
        LDA     #$00            ; RESTORE
        STA     <FDC_STATUS
        LBSR    disk_wait_idle
        BCS     disk_shim_retry
        ANDA    #$98            ; not ready, seek error, CRC error
        BNE     disk_shim_retry
        INC     disk_head_known
disk_seek:
        LDA     disk_track
        CMPA    <FDC_TRACK
        BEQ     disk_transfer
        STA     <FDC_DATA
        LDA     #$10            ; SEEK at the controller's 6 ms step rate
        STA     <FDC_STATUS
        LBSR    disk_wait_idle
        BCS     disk_shim_retry
        ANDA    #$98
        BNE     disk_shim_retry
disk_transfer:
        LDA     disk_sector
        STA     <FDC_SECTOR
        LDX     disk_transfer_buffer
        LEAU    256,X
        PSHS    U               ; end pointer for the read/write loops
        ; The double-density byte interval is about 29 CPU cycles. Check
        ; the final status outside the DRQ loop to stay within that interval.
        LDY     #0              ; bounded cumulative polling budget
        LDA     disk_command
        STA     <FDC_STATUS
        CMPA    #FDC_WRITE
        BEQ     disk_write_next
disk_read_poll:
        LDA     <FDC_STATUS
        BITA    #FDC_DRQ
        BEQ     disk_read_wait
        LDA     <FDC_DATA
        STA     ,X+
        CMPX    ,S
        BNE     disk_read_poll
        BRA     disk_finish_transfer
disk_read_wait:
        LEAY    -1,Y
        BNE     disk_read_poll
        BRA     disk_transfer_timeout
disk_write_next:
        LDB     ,X+
disk_write_poll:
        LDA     <FDC_STATUS
        BITA    #FDC_DRQ
        BEQ     disk_write_wait
        STB     <FDC_DATA
        CMPX    ,S
        BNE     disk_write_next
disk_finish_transfer:
        LEAS    2,S
        BSR     disk_wait_idle
        BCS     disk_shim_retry
        ANDA    #$FE            ; error or unserviced DRQ after 256 bytes
        BNE     disk_shim_retry
        BRA     disk_shim_stop
disk_write_wait:
        LEAY    -1,Y
        BNE     disk_write_poll
disk_transfer_timeout:
        LEAS    2,S
        LDA     <FDC_STATUS
        BITA    #FDC_BUSY
        BNE     disk_shim_timeout
        ANDA    #$FC
        BNE     disk_shim_retry
        LDA     #DISK_SHORT
        BRA     disk_shim_retry
disk_shim_timeout:
        LDA     #DISK_TIMEOUT
disk_shim_retry:
        CLR     disk_head_known
        PSHS    A
        BSR     disk_force_idle
        PULS    A
        BITA    #$40            ; write protect on a type II/III error
        BNE     disk_shim_stop
        DEC     disk_attempts
        LBNE    disk_shim_try
disk_shim_stop:
        PSHS    A
        BSR     disk_force_idle
        PULS    A
        BRA     disk_shim_motor_off
disk_shim_no_fdc:
        LDA     #DISK_UNAVAILABLE
disk_shim_motor_off:
        CLR     <FDC_LATCH
disk_shim_exit:
        STA     disk_status
        CLR     <MPI_SELECT
        IF TARGET_COCO3
        CLR     <GMC_BANK
        ENDC
        PULS    A,X
        STA     NMI_HOOK
        STX     NMI_HOOK+1
        LDA     PIA0_B
        platform_run_clock
        PULS    A
        STA     PIA0_CB
        PULS    CC,DP
        TST     disk_status
        BEQ     disk_shim_success
        ORCC    #$01
        RTS
disk_shim_success:
        ANDCC   #$FE
        RTS

disk_wait_idle:
        LDY     #0
disk_idle_poll:
        LDA     <FDC_STATUS
        BITA    #FDC_BUSY
        BEQ     disk_idle_done
        LEAY    -1,Y
        BNE     disk_idle_poll
        LDA     #DISK_TIMEOUT
        ORCC    #$01
        RTS
disk_idle_done:
        ANDCC   #$FE
        RTS

disk_force_idle:
        LDA     #$D0            ; terminate the command without requesting INTRQ
        STA     <FDC_STATUS
        LDB     #8              ; allow command register commit before reading status
disk_force_wait:
        DECB
        BNE     disk_force_wait
        LDA     <FDC_STATUS
        RTS
disk_nmi:
        RTI                     ; the foreground status read acknowledges INTRQ
disk_shim_end:
        SETDP $02
        ENDC

dock_initialize:
        LDA     cmdr_hull
        CMPA    #4
        BLO     dock_legacy_system
        LDA     #1
        STA     cmdr_hull
dock_legacy_system:
        LDA     cmdr_system
        CMPA    #64
        BLO     dock_seed
        CLR     cmdr_system
dock_seed:
        LDD     #$4D37
        STD     cmdr_seed
        LDA     #18
        STA     cmdr_fuel
        LDA     #100
        STA     cmdr_integrity
        LDA     #1
        STA     cmdr_weapons
        CLR     cmdr_modules
        LDA     #$FF
        STA     market_system
        JSR     dock_scan_banks
        TST     dock_valid
        BEQ     dock_new_galaxy
        LDX     dock_stage
        LEAX    16,X
        LDU     #DOCK_STATE
dock_load_payload:
        LDD     ,X++
        STD     ,U++
        CMPU    #galaxy_state+256
        BLO     dock_load_payload
        LDX     #dock_sync_fields
dock_unpack_field:
        LDB     ,X+
        BEQ     dock_loaded
        LDY     ,X++
        LDA     ,X+
        LDU     #DOCK_STATE
        LEAU    A,U
dock_unpack_byte:
        LDA     ,U+
        STA     ,Y+
        DECB
        BNE     dock_unpack_byte
        BRA     dock_unpack_field
dock_loaded:
        LDA     #1
        STA     cmdr_loaded
        CLR     disk_status
        BRA     dock_ready_day
dock_new_galaxy:
        JSR     galaxy_initialize
        CLR     disk_status
dock_ready_day:
        LDD     game_day
        STD     dock_prev_day
        RTS

; The flight engine shares these fields with its legacy record.
dock_sync_fields:
        FCB 2
        FDB game_day
        FCB 2,4
        FDB cmdr_credits
        FCB 4,1
        FDB cmdr_system
        FCB 8,1
        FDB cmdr_hull
        FCB 10,1
        FDB cmdr_modules
        FCB 13,2
        FDB shield_fwd
        FCB 16,16
        FDB cmdr_cargo
        FCB 20,5
        FDB cmdr_reputation
        FCB 36,2
        FDB kills
        FCB 51,2
        FDB game_minute
        FCB 100,0

dock_pack_fields:
        LDX     #dock_sync_fields
dock_pack_field:
        LDB     ,X+
        BEQ     dock_pack_done
        LDY     ,X++
        LDA     ,X+
        LDU     #DOCK_STATE
        LEAU    A,U
dock_pack_byte:
        LDA     ,Y+
        STA     ,U+
        DECB
        BNE     dock_pack_byte
        BRA     dock_pack_field
dock_pack_done:
        RTS

; Read both banks. Only valid CRCs and structurally valid payloads compete.
dock_scan_banks:
        CLR     dock_valid
        CLR     dock_probe_error
        CLR     dock_bank
        CLR     dock_generation
        CLR     dock_generation+1
        LDX     #DOCK_STAGE_0
        LDD     #DOCK_SAVE_0
        BSR     dock_read_save
        BCC     dock_scan_first_valid
        LDA     disk_status
        STA     dock_probe_error
        BRA     dock_scan_second
dock_scan_first_valid:
        INC     dock_valid
        LDX     #DOCK_STAGE_0
        STX     dock_stage
        LDD     6,X
        STD     dock_generation
dock_scan_second:
        LDX     #DOCK_STAGE_1
        LDD     #DOCK_SAVE_1
        BSR     dock_read_save
        BCC     dock_scan_second_valid
        TST     disk_status
        BEQ     dock_scan_banks_done
        LDA     disk_status
        STA     dock_probe_error
        BRA     dock_scan_banks_done
dock_scan_second_valid:
        LDX     #DOCK_STAGE_1
        LDD     6,X
        TST     dock_valid
        BEQ     dock_scan_use_second
        SUBD    dock_generation
        BEQ     dock_scan_banks_done
        BMI     dock_scan_banks_done
dock_scan_use_second:
        LDD     6,X
        STD     dock_generation
        STX     dock_stage
        LDA     #1
        STA     dock_bank
        STA     dock_valid
dock_scan_banks_done:
        RTS

dock_read_save:
        PSHS    X
        LDU     #disk_mesh_left
        PSHS    D
        LDA     #4
        STA     ,U
        PULS    D
        LDY     #disk_read_run
        JSR     call_engine
        PULS    X
        BCS     dock_validate_done
dock_validate_save:
        LDD     ,X
        CMPD    #$5252
        BNE     dock_invalid_save
        LDD     2,X
        CMPD    #$5331
        BNE     dock_invalid_save
        LDD     4,X
        CMPD    #$0140
        BNE     dock_invalid_save
        LDD     8,X
        CMPD    #640
        BNE     dock_invalid_save
        LDD     12,X
        ORA     14,X
        BNE     dock_invalid_save
        ORB     15,X
        BNE     dock_invalid_save
        PSHS    X
        BSR     dock_save_crc
        PULS    X
        CMPD    10,X
        BNE     dock_invalid_save
        LDA     16+8,X
        CMPA    #64
        BHS     dock_invalid_save
        LDA     16+9,X
        CMPA    #64
        BHS     dock_invalid_save
        LDA     16+10,X
        CMPA    #3
        BHI     dock_invalid_save
        LDA     16+11,X
        LDB     16+13,X
        BITB    #4
        BNE     dock_valid_extended_fuel
        CMPA    #18
        BHI     dock_invalid_save
        BRA     dock_valid_fuel
dock_valid_extended_fuel:
        CMPA    #36
        BHI     dock_invalid_save
dock_valid_fuel:
        LDA     16+12,X
        BITA    #$F0
        BNE     dock_invalid_save
        LDA     16+14,X
        CMPA    #7
        BHI     dock_invalid_save
        LDA     16+15,X
        CMPA    #100
        BHI     dock_invalid_save
        LDA     16+54,X
        CMPA    #$FF
        BEQ     dock_valid_market
        CMPA    #64
        BHS     dock_invalid_save
dock_valid_market:
        LDA     16+57,X
        CMPA    #3
        BHI     dock_invalid_save
        BEQ     dock_valid_contract
        TSTA
        BEQ     dock_valid_contract
        LDA     16+58,X
        CMPA    #4
        BHS     dock_invalid_save
dock_valid_contract:
        LDA     16+59,X
        CMPA    #64
        BHS     dock_invalid_save
        LDD     16+100,X
        CMPD    #1440
        BHS     dock_invalid_save
        LEAY    16+60,X
dock_valid_pair:
        LDA     ,Y
        CMPA    #2
        BHI     dock_invalid_save
        LDA     1,Y
        CMPA    #31
        BHI     dock_invalid_save
        LEAY    3,Y
        LEAU    16+78,X
        PSHS    U
        CMPY    ,S++
        BLO     dock_valid_pair
        LEAU    16+94,X
dock_validate_stock:
        LDA     ,Y+
        CMPA    #63
        BHI     dock_invalid_save
        PSHS    U
        CMPY    ,S++
        BLO     dock_validate_stock
        LEAY    16+128,X
        LEAX    16+384,X
dock_valid_system:
        LDA     ,Y
        ANDA    #7
        CMPA    #4
        BHI     dock_invalid_save
        LDA     ,Y
        ANDA    #$38
        CMPA    #4*8
        BHI     dock_invalid_save
        LDA     2,Y
        ANDA    #7
        CMPA    #7
        BEQ     dock_valid_challenge
        CMPA    #3
        BHI     dock_invalid_save
dock_valid_challenge:
        LDA     3,Y
        CMPA    #8
        BHI     dock_invalid_save
        LEAY    4,Y
        PSHS    X
        CMPY    ,S++
        BLO     dock_valid_system
        ANDCC   #$FE
dock_validate_done:
        RTS
dock_invalid_save:
        ORCC    #1
        RTS

; CRC-16/CCITT-FALSE over the full image, treating the checksum word as zero.
dock_save_crc:
        LDD     10,X
        PSHS    D
        CLR     10,X
        CLR     11,X
        PSHS    X
        LEAU    1024,X
        LDD     #$FFFF
dock_crc_byte:
        EORA    ,X+
        LDY     #8
dock_crc_bit:
        ASLB
        ROLA
        BCC     dock_crc_next
        EORA    #$10
        EORB    #$21
dock_crc_next:
        LEAY    -1,Y
        BNE     dock_crc_bit
        PSHS    U
        CMPX    ,S++
        BLO     dock_crc_byte
        PULS    X
        PSHS    D
        LDD     2,S
        STD     10,X
        PULS    D
        LEAS    2,S
        RTS

dock_save:
        LDY     #dock_read_directory
        JSR     call_engine
        LBCS    dock_save_error
        JSR     dock_scan_banks
        LDA     dock_probe_error
        LBNE    dock_save_probe_failed
        LDD     #DOCK_SAVE_0
        TST     dock_valid
        BEQ     dock_save_stage
        TST     dock_bank
        BNE     dock_save_stage
        LDD     #DOCK_SAVE_1
dock_save_stage:
        STD     dock_sector
        JSR     dock_pack_fields
        LDX     #DOCK_STAGE_0
        CLRA
        CLRB
dock_save_clear:
        STD     ,X++
        CMPX    #DOCK_STAGE_1
        BLO     dock_save_clear
        LDX     #DOCK_STAGE_0
        LDD     #$5252
        STD     ,X
        LDD     #$5331
        STD     2,X
        LDD     #$0140
        STD     4,X
        LDD     dock_generation
        ADDD    #1
        STD     6,X
        LDD     #640
        STD     8,X
        LEAU    16,X
        LDY     #DOCK_STATE
dock_save_pack:
        LDD     ,Y++
        STD     ,U++
        CMPU    #DOCK_STAGE_0+16+384
        BLO     dock_save_pack
        JSR     dock_save_crc
        STD     10,X
        LDX     #DOCK_STAGE_0+256
        LDD     dock_sector
        INCB
dock_save_tail:
        PSHS    X,D
        LDY     #disk_write_sector
        JSR     call_engine
        PULS    X,D
        BCS     dock_save_error
        LEAX    256,X
        INCB
        CMPB    #5
        BLO     dock_save_tail
        LDD     dock_sector
        LDX     #DOCK_STAGE_0
        LDY     #disk_write_sector
        JSR     call_engine
        BCS     dock_save_error
        LDD     dock_sector
        LDX     #DOCK_STAGE_1
        JSR     dock_read_save
        BCS     dock_verify_error
        LDX     #DOCK_STAGE_0
        LDU     #DOCK_STAGE_1
dock_save_compare:
        LDD     ,X++
        CMPD    ,U++
        BNE     dock_verify_error
        CMPX    #DOCK_STAGE_1
        BLO     dock_save_compare
        LDA     #$01            ; verified save message
        RTS
dock_verify_error:
        LDA     #DISK_VERIFY
        RTS
dock_save_error:
        LDA     disk_status
dock_save_probe_failed:
        RTS

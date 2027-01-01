; Fold a word already XORed with its argument: (25173*h+13849) mod 65536.
gal_fold:
        PSHS    D
        LDA     #$55
        MUL
        STD     dock_hash
        LDA     #$55
        LDB     ,S
        MUL
        ADDB    dock_hash
        STB     dock_hash
        LDA     #$62
        LDB     1,S
        MUL
        ADDB    dock_hash
        LDA     dock_hash+1
        EXG     A,B
        ADDD    #13849
        LEAS    2,S
        RTS

gal_hash_system:
        PSHS    D
        LDD     cmdr_seed
        EORB    ,S
        BSR     gal_fold
        EORB    1,S
        BSR     gal_fold
        LEAS    2,S
gal_hash_finish:
        STD     dock_hash
        EXG     A,B
        ASLA
        ROLB
        LDA     #0
        ROLA
        EORA    dock_hash
        EORB    dock_hash+1
        RTS

; H(seed, day, A, B). Pair scans use H(seed,day,pair) below.
gal_hash_daily:
        PSHS    D
        BSR     gal_hash_day
        EORB    ,S
        BSR     gal_fold
        EORB    1,S
        BSR     gal_fold
        LEAS    2,S
        BRA     gal_hash_finish
gal_hash_day:
        LDD     cmdr_seed
        EORA    game_day
        EORB    game_day+1
        BRA     gal_fold

; A = ID, X = system record.
gal_record:
        TFR     A,B
        ASLB
        ASLB
        LDX     #galaxy_state
        ABX
        RTS

gal_capitals:
        FCB     9,14,49,54

; A = ID, B = capital owner (or $FF).
gal_capital:
        LDX     #gal_capitals
        CLRB
gal_capital_next:
        CMPA    ,X+
        BEQ     gal_capital_done
        INCB
        CMPB    #4
        BLO     gal_capital_next
        LDB     #$FF
gal_capital_done:
        RTS

; A system metadata helper independent of current ownership.
gal_metadata:
        PSHS    A
        BSR     gal_capital
        TSTB
        BMI     gal_metadata_hash
        LDD     #$0307
        BRA     gal_metadata_store
gal_metadata_hash:
        LDB     #2
        JSR     gal_hash_system
        STD     dock_hash_low
        ANDB    #0                 ; reduce the word modulo five, byte by byte
        LDX     #dock_hash_low
        LDA     #2
gal_mod_byte:
        PSHS    A
        LDA     ,X+
        PSHS    A
        LDA     #8
gal_mod_bit:
        ASL     ,S
        ROLB
        CMPB    #5
        BLO     gal_mod_next
        SUBB    #5
gal_mod_next:
        DECA
        BNE     gal_mod_bit
        LEAS    1,S
        PULS    A
        DECA
        BNE     gal_mod_byte
        PSHS    B
        LDA     1,S
        LDB     #3
        JSR     gal_hash_system
        ANDB    #7
        PULS    A
gal_metadata_store:
        STD     dock_economy
        PULS    A,PC

; Generate two three-letter syllables and terminate.
gal_system_name:
        LDB     #4
        JSR     gal_hash_system
        PSHS    U,B
        LDU     #dock_name
        BSR     gal_name_syllable
        LDB     ,S
        LSRB
        LSRB
        LSRB
        LSRB
        BSR     gal_name_syllable
        CLR     ,U
        PULS    U,B,PC
gal_name_syllable:
        ANDB    #15
        LDA     #3
        MUL
        LDX     #gal_syllables
        ABX
        LDD     ,X
        STD     ,U++
        LDA     2,X
        STA     ,U+
        RTS
gal_syllables:
        FCC     "ALDBARCARDELERAFARGLAHARITAJORKEILORNORPRAQUARIG"

; Manhattan distance between grid IDs A and B.
gal_grid_distance:
        PSHS    D
        ANDA    #7
        ANDB    #7
        PSHS    B
        SUBA    ,S+
        BPL     gal_grid_x
        NEGA
gal_grid_x:
        PSHS    A
        LDA     1,S
        LSRA
        LSRA
        LSRA
        LDB     2,S
        LSRB
        LSRB
        LSRB
        PSHS    B
        SUBA    ,S+
        BPL     gal_grid_y
        NEGA
gal_grid_y:
        ADDA    ,S+
        LEAS    2,S
        RTS

; A/B system IDs in, A = Manhattan distance in light-years.
gal_jump_cost:
        PSHS    B
        BSR     gal_get_xy
        PSHS    D
        LDA     2,S
        BSR     gal_get_xy
        SUBA    ,S+
        BPL     gal_cost_x
        NEGA
gal_cost_x:
        SUBB    ,S+
        BPL     gal_cost_y
        NEGB
gal_cost_y:
        PSHS    B
        ADDA    ,S+
        LEAS    1,S
        RTS
gal_get_xy:
        PSHS    A
        CLRB
        JSR     gal_hash_system
        ANDB    #3
        PSHS    B
        LDA     1,S
        ANDA    #7
        LDB     #12
        MUL
        ADDB    ,S
        STB     ,S
        LDA     1,S
        LDB     #1
        JSR     gal_hash_system
        ANDB    #3
        LDA     1,S
        LSRA
        LSRA
        LSRA
        PSHS    B
        LDB     #12
        MUL
        ADDB    ,S+
        PULS    A
        LEAS    1,S
        RTS

galaxy_initialize:
        CLR     dock_sim_id
gal_init_system:
        LDA     dock_sim_id
        JSR     gal_metadata
        LDA     #$FF
        STA     dock_best
        CLR     dock_owner
        CLR     dock_sim_pair
gal_init_distance:
        LDX     #gal_capitals
        LDB     dock_sim_pair
        LDB     B,X
        LDA     dock_sim_id
        JSR     gal_grid_distance
        CMPA    dock_best
        BHS     gal_init_next_cap
        STA     dock_best
        LDA     dock_sim_pair
        STA     dock_owner
gal_init_next_cap:
        INC     dock_sim_pair
        LDA     dock_sim_pair
        CMPA    #4
        BLO     gal_init_distance
        LDA     dock_sim_id
        JSR     gal_record
        LDA     dock_best
        BEQ     gal_init_owned
        CMPA    #5
        BHS     gal_init_anarchy
        LDA     dock_economy
        CMPA    #4
        BNE     gal_init_owned
gal_init_anarchy:
        LDA     #4
        STA     dock_owner
gal_init_owned:
        LDA     dock_owner
        LSLA
        LSLA
        LSLA
        ORA     dock_owner
        LDB     dock_best
        CMPB    #1
        BHI     gal_init_record
        LDB     dock_owner
        CMPB    #4
        BEQ     gal_init_record
        ORA     #$40
gal_init_record:
        STA     ,X
        CLR     1,X
        LDD     #$0700
        STD     2,X
        INC     dock_sim_id
        LDA     dock_sim_id
        CMPA    #64
        BLO     gal_init_system
        RTS

; Up/down/left/right neighbor IDs, $FF across an edge.
gal_neighbors:
        PSHS    A
        SUBA    #8
        BCC     gal_neighbor_up
        LDA     #$FF
gal_neighbor_up:
        STA     dock_adjacent
        LDA     ,S
        ADDA    #8
        CMPA    #64
        BLO     gal_neighbor_down
        LDA     #$FF
gal_neighbor_down:
        STA     dock_adjacent+1
        LDA     ,S
        BITA    #7
        BEQ     gal_neighbor_no_left
        DECA
        BRA     gal_neighbor_left
gal_neighbor_no_left:
        LDA     #$FF
gal_neighbor_left:
        STA     dock_adjacent+2
        LDA     ,S
        INCA
        BITA    #7
        BNE     gal_neighbor_right
        LDA     #$FF
gal_neighbor_right:
        STA     dock_adjacent+3
        PULS    A,PC

gal_pair_mask:
        FCB 1,2,4,8
gal_pair_ids:
        FCB $FF,0,1,2,0,$FF,3,4,1,3,$FF,5,2,4,5,$FF
gal_pair_owners:
        FCB 0,1,0,2,0,3,1,2,1,3,2,3

; D contains the two owners. B returns the pair index or $FF.
gal_pair_index:
        CMPA    #4
        BHS     gal_pair_invalid
        CMPB    #4
        BHS     gal_pair_invalid
        ASLA
        ASLA
        PSHS    B
        ADDA    ,S+
        LDX     #gal_pair_ids
        LDB     A,X
        RTS
gal_pair_invalid:
        LDB     #$FF
        RTS

gal_pair_record:
        LDB     #3
        LDA     dock_sim_pair
        MUL
        LDX     #war_pairs
        ABX
        RTS

; Catch up once for each elapsed midnight, preserving the caller's clock.
dock_catch_up:
        LDD     game_day
        CMPD    dock_prev_day
        BEQ     gal_catch_done
        PSHS    D
gal_catch_next:
        LDD     dock_prev_day
        ADDD    #1
        STD     dock_prev_day
        STD     game_day
        JSR     gal_daily
        LDD     game_day
        CMPD    ,S
        BNE     gal_catch_next
        LEAS    2,S
gal_catch_done:
        RTS

gal_daily:
        LDX     #dock_ports
gal_daily_clear:
        CLR     ,X+
        CMPX    #dock_fronts
        BLO     gal_daily_clear
        LDD     #$FFFF
        STD     dock_fronts
        STD     dock_fronts+2
        STD     dock_fronts+4
        CLR     dock_sim_id
gal_count_system:
        LDA     dock_sim_id
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        STA     dock_owner
        CMPA    #4
        BHS     gal_clear_system
        LDU     #dock_ports
        INC     A,U
        TST     ,X
        BPL     gal_clear_system
        LDB     2,X
        ANDB    #7
        JSR     gal_pair_index
        TSTB
        BMI     gal_clear_system
        LDX     #dock_fronts
        LDA     dock_sim_id
        STA     B,X
gal_clear_system:
        LDA     dock_sim_id
        JSR     gal_record
        LDA     ,X
        ANDA    #$7F
        STA     ,X
        LDA     2,X
        ANDA    #$F7
        STA     2,X
        TST     3,X
        BEQ     gal_count_next
        DEC     3,X
gal_count_next:
        INC     dock_sim_id
        LDA     dock_sim_id
        CMPA    #64
        BLO     gal_count_system
        JSR     gal_build_borders
        CLR     dock_sim_pair
gal_daily_diplomacy:
        JSR     gal_update_pair
        INC     dock_sim_pair
        LDA     dock_sim_pair
        CMPA    #6
        BLO     gal_daily_diplomacy
        CLR     dock_sim_id
gal_daily_resolve:
        JSR     gal_resolve_system
        INC     dock_sim_id
        LDA     dock_sim_id
        CMPA    #64
        BLO     gal_daily_resolve
        JSR     gal_build_borders
        CLR     dock_sim_pair
gal_daily_treaties:
        JSR     gal_check_treaty
        INC     dock_sim_pair
        LDA     dock_sim_pair
        CMPA    #6
        BLO     gal_daily_treaties
        LDA     #$FF
        STA     market_system
        JMP     contract_check_time

gal_build_borders:
        LDD     #0
        STD     dock_borders
        STD     dock_borders+2
        STD     dock_borders+4
        CLR     dock_sim_id
gal_build_border:
        LDA     dock_sim_id
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        STA     dock_owner
        CMPA    #4
        BHS     gal_build_next_border
        LDA     dock_sim_id
        JSR     gal_neighbors
        LDA     dock_adjacent+1
        BSR     gal_count_link
        LDA     dock_adjacent+3
        BSR     gal_count_link
gal_build_next_border:
        INC     dock_sim_id
        LDA     dock_sim_id
        CMPA    #64
        BLO     gal_build_border
        RTS

gal_count_link:
        TSTA
        BMI     gal_no_link
        JSR     gal_record
        LDB     ,X
        ANDB    #7
        LDA     dock_owner
        JSR     gal_pair_index
        TSTB
        BMI     gal_no_link
        LDX     #dock_borders
        INC     B,X
gal_no_link:
        RTS

gal_update_pair:
        JSR     gal_pair_record
        LDB     dock_sim_pair
        LDU     #dock_borders
        LDB     B,U
        LDA     ,X
        CMPA    #2
        BEQ     gal_truce
        CMPA    #1
        BEQ     gal_war
        TSTB
        BNE     gal_friction_add
        TST     1,X
        BEQ     gal_pair_done
        DEC     1,X
        RTS
gal_friction_add:
        CMPB    #4
        BLS     gal_friction_limit
        LDB     #4
gal_friction_limit:
        ADDB    1,X
        CMPB    #31
        BLS     gal_friction_set
        LDB     #31
gal_friction_set:
        STB     1,X
        CMPB    #24
        BLO     gal_pair_done
        JSR     gal_pair_factions
        LDU     #dock_ports
        LDA     A,U
        CMPA    #3
        BLO     gal_pair_done
        LDA     B,U
        CMPA    #3
        BLO     gal_pair_done
        INC     ,X
        CLR     2,X
        BRA     gal_select_front
gal_truce:
        CLR     1,X
        DEC     2,X
        BNE     gal_pair_done
        CLR     ,X
gal_pair_done:
        RTS
gal_war:
        INC     2,X
        JMP     gal_select_front
gal_check_treaty:
        JSR     gal_pair_record
        LDA     ,X
        CMPA    #1
        BNE     gal_pair_done
        LDA     2,X
        CMPA    #48
        BHS     gal_start_truce
        CMPA    #20
        BLO     gal_pair_done
        LDB     dock_sim_pair
        LDU     #dock_borders
        LDB     B,U
        TSTB
        BNE     gal_pair_done
gal_start_truce:
        LDA     #2
        STA     ,X
        LDD     #12
        STD     1,X
        CLR     dock_sim_id
gal_truce_purge:
        LDA     dock_sim_id
        JSR     gal_record
        PSHS    X
        LDD     ,X
        LDB     2,X
        ANDB    #7
        ANDA    #7
        JSR     gal_pair_index
        PULS    X
        CMPB    dock_sim_pair
        BNE     gal_truce_next
        CLR     1,X
        LDA     2,X
        ANDA    #$F0
        ORA     #7
        STA     2,X
gal_truce_next:
        INC     dock_sim_id
        LDA     dock_sim_id
        CMPA    #64
        BLO     gal_truce_purge
        RTS

gal_pair_factions:
        LDU     #gal_pair_owners
        LDA     dock_sim_pair
        ASLA
        LEAU    A,U
        LDD     ,U
        RTS

gal_select_front:
        LDX     #dock_fronts
        LDB     dock_sim_pair
        LDA     B,X
        BMI     gal_scan_start
        STA     dock_front
        JSR     gal_front_eligible
        BCC     gal_apply_front
gal_scan_start:
        JSR     gal_hash_day
        EORB    dock_sim_pair
        JSR     gal_fold
        JSR     gal_hash_finish
        ANDB    #63
        STB     dock_front
        LDA     #64
        STA     dock_best
gal_scan_front:
        JSR     gal_front_eligible
        BCC     gal_apply_front
        LDA     dock_front
        INCA
        ANDA    #63
        STA     dock_front
        DEC     dock_best
        BNE     gal_scan_front
        RTS

gal_front_eligible:
        LDA     dock_front
        JSR     gal_capital
        TSTB
        BPL     gal_front_no
        JSR     gal_pair_factions
        STA     dock_owner
        STB     dock_challenger
        LDA     dock_front
        JSR     gal_record
        LDA     ,X
        BMI     gal_front_no
        ANDA    #7
        CMPA    dock_owner
        BEQ     gal_front_neighbors
        CMPA    dock_challenger
        BNE     gal_front_no
        LDA     dock_owner
        STA     dock_challenger
gal_front_neighbors:
        LDA     dock_front
        JSR     gal_neighbors
        LDY     #dock_adjacent
gal_test_neighbor:
        LDA     ,Y+
        BMI     gal_next_neighbor
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        CMPA    dock_challenger
        BEQ     gal_front_yes
gal_next_neighbor:
        CMPY    #dock_adjacent+4
        BLO     gal_test_neighbor
gal_front_no:
        ORCC    #1
        RTS
gal_front_yes:
        ANDCC   #$FE
        RTS

gal_apply_front:
        LDA     dock_front
        LDB     dock_sim_pair
        JSR     gal_hash_daily
        ANDB    #7
        ADDB    #12
        PSHS    B
        LDA     dock_front
        JSR     gal_record
        LDA     ,X
        ORA     #$80
        STA     ,X
        BITA    #$40
        BEQ     gal_front_unrest
        LDA     ,S
        SUBA    #8
        STA     ,S
gal_front_unrest:
        LDA     2,X
        ANDA    #7
        CMPA    dock_challenger
        BEQ     gal_front_pressure
        CLR     1,X
gal_front_pressure:
        LDA     2,X
        ANDA    #$F0
        ORA     dock_challenger
        STA     2,X
        LSRA
        LSRA
        LSRA
        LSRA
        ADDA    ,S+
        ADDA    1,X
        BCC     gal_front_threshold
        LDA     #$FF
gal_front_threshold:
        STA     1,X
        CMPA    #96
        BLO     gal_front_done
        LDA     2,X
        ORA     #8
        STA     2,X
gal_front_done:
        RTS

gal_resolve_system:
        LDA     dock_sim_id
        JSR     gal_record
        TST     ,X
        BPL     gal_decay_system
        LDA     1,X
        CMPA    #224
        BLO     gal_resolve_done
        LDA     2,X
        ANDA    #7
        STA     dock_challenger
        LDA     ,X
        ANDA    #$78
        ORA     dock_challenger
        STA     ,X
        CLR     1,X
        LDD     #$8708
        STD     2,X
        RTS
gal_decay_system:
        LDA     1,X
        SUBA    #8
        BHI     gal_decay_store
        CLRA
        LDB     2,X
        ANDB    #$F0
        ORB     #7
        STB     2,X
gal_decay_store:
        STA     1,X
        LDA     2,X
        CMPA    #16
        BLO     gal_resolve_done
        SUBA    #16
        STA     2,X
gal_resolve_done:
        RTS

dock_commit_jump:
        LDA     dock_cost
        BEQ     dock_commit_done
        NEGA
        ADDA    cmdr_fuel
        STA     cmdr_fuel
        LDA     dock_target
        STA     cmdr_system
        LDD     game_day
        ADDD    #1
        STD     game_day
        JSR     dock_catch_up
        JSR     dock_scan_entry
        CLR     dock_cost
dock_commit_done:
        RTS

; Seed the two available traffic slots from the current day and system.
; A front reserves its first slot for an Asp and a blockade adds a Viper.
dock_choose_encounters:
        JSR     gal_hash_day
        EORB    cmdr_system
        JSR     gal_fold
        JSR     gal_hash_finish
        STB     dock_sim_flags
        LDA     cmdr_system
        JSR     gal_record
        CLR     dock_spawn0
        CLR     dock_spawn1
        LDA     ,X
        BMI     dock_front_traffic
        ANDA    #7
        CMPA    #4
        BHS     dock_anarchy_traffic
        LDA     dock_sim_flags
        ANDA    #3
        BNE     dock_traffic_ready
dock_anarchy_traffic:
        INC     dock_spawn1
dock_traffic_ready:
        RTS
dock_front_traffic:
        LDA     #2
        STA     dock_spawn0
        LDA     2,X
        BITA    #8
        BEQ     dock_traffic_ready
        LDA     #3
        STA     dock_spawn1
        RTS

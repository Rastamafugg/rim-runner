trade_goods:
        FDB 12
        FCB -28,15,22,16,10,0,0,1
        FDB 18
        FCB -20,8,12,10,0,0,0,0
        FDB 45
        FCB 20,-8,-25,8,10,1,1,1
        FDB 80
        FCB 8,12,12,24,-30,0,2,0
        FDB 29
        FCB -18,7,10,17,0,0,0,0
        FDB 110
        FCB 12,-7,22,-20,30,2,0,0
        FDB 125
        FCB 10,12,10,30,-28,0,2,0
        FDB 130
        FCB 23,-10,15,-28,22,3,0,0
        FDB 74
        FCB 20,-23,8,-13,15,1,0,1
        FDB 63
        FCB 16,-12,-22,-8,8,0,0,1
        FDB 96
        FCB 12,-15,10,-18,-10,2,1,1
        FDB 58
        FCB -23,12,8,15,7,0,0,0
        FDB 25
        FCB 10,14,-30,10,4,0,0,0
        FDB 190
        FCB 14,8,-25,15,23,0,0,0
        FDB 225
        FCB 15,8,-25,12,28,0,0,0
        FDB 72
        FCB 8,-8,18,-20,22,1,0,1

trade_good_row:
        LDA     dock_item
        LDB     #10
        MUL
        LDX     #trade_goods
        ABX
        RTS

; Signed divide by two, toward zero.
trade_half:
        TSTA
        BPL     trade_half_shift
        ADDD    #1
trade_half_shift:
        ASRA
        RORB
        RTS

market_initialize:
        LDA     market_system
        CMPA    cmdr_system
        BNE     market_reset
        LDD     market_day
        CMPD    game_day
        BEQ     market_reset_done
market_reset:
        LDA     cmdr_system
        STA     market_system
        LDD     game_day
        STD     market_day
        CLR     dock_item
market_init_good:
        JSR     trade_open_stock
        LDX     #market_stock
        LDB     dock_item
        LDA     dock_stock_open
        STA     B,X
        INC     dock_item
        LDA     dock_item
        CMPA    #16
        BLO     market_init_good
market_reset_done:
        RTS

trade_open_stock:
        LDA     cmdr_system
        JSR     gal_metadata
        JSR     trade_good_row
        LDB     dock_economy
        ABX
        LDB     2,X
        SEX
        STD     dock_bias
        LDD     cmdr_seed
        EORB    cmdr_system
        JSR     gal_fold
        EORA    game_day
        EORB    game_day+1
        JSR     gal_fold
        EORB    dock_item
        JSR     gal_fold
        JSR     gal_hash_finish
        ANDB    #7
        SUBB    #3
        SEX
        STD     dock_jitter
        CLR     dock_demand
        CLR     dock_demand+1
        LDA     cmdr_system
        JSR     gal_record
        LDA     2,X
        BITA    #8
        BEQ     trade_no_blockade
        LDA     #18
        STA     dock_demand+1
trade_no_blockade:
        TST     ,X
        BPL     trade_demand_done
        JSR     trade_good_row
        LDA     #6
        TST     9,X
        BEQ     trade_front_demand
        LDA     #20
trade_front_demand:
        ADDA    dock_demand+1
        STA     dock_demand+1
trade_demand_done:
        LDD     dock_bias
        JSR     trade_half
        STD     dock_trade
        LDD     dock_demand
        JSR     trade_half
        ADDD    dock_trade
        STD     dock_trade
        LDB     dock_tech
        CLRA
        ADDD    #20
        SUBD    dock_trade
        ADDD    dock_jitter
        BPL     trade_stock_positive
        CLRB
trade_stock_positive:
        CMPB    #63
        BLS     trade_stock_ready
        LDB     #63
trade_stock_ready:
        STB     dock_stock_open
        RTS

trade_quote:
        JSR     trade_open_stock
        JSR     trade_good_row
        LDA     dock_item
        STA     dock_quote
        LDA     8,X
        STA     dock_quote+1
        LDB     dock_item
        LDU     #market_stock
        LDA     B,U
        STA     dock_quote+2
        LDB     dock_tech
        CMPB    7,X
        LBLO    trade_denied
        LDD     #3
        SUBB    dock_tech
        SEX
        ASLB
        ROLA
        ADDD    dock_bias
        ADDD    dock_demand
        PSHS    A
        TSTA
        BPL     trade_bias_mag
        NEGB
trade_bias_mag:
        LDA     1,X
        MUL
        LDY     #0
trade_div100:
        CMPD    #100
        BLO     trade_scaled
        SUBD    #100
        LEAY    1,Y
        BRA     trade_div100
trade_scaled:
        TFR     Y,D
        TST     ,S+
        BPL     trade_buy_base
        COMA
        NEGB
        SBCA    #$FF
trade_buy_base:
        ADDD    ,X
        ADDD    dock_jitter
        PSHS    D
        LDB     dock_stock_open
        SUBB    dock_quote+2
        SEX
        JSR     trade_half
        ADDD    ,S++
        CMPD    #1
        BGE     trade_buy_limit
        LDD     #1
trade_buy_limit:
        CMPD    #999
        BLS     trade_buy_store
        LDD     #999
trade_buy_store:
        STD     dock_quote+3
        ADDD    #9
        LDY     #0
trade_div10:
        CMPD    #10
        BLO     trade_margin
        SUBD    #10
        LEAY    1,Y
        BRA     trade_div10
trade_margin:
        CMPY    #2
        BHS     trade_margin_ready
        LDY     #2
trade_margin_ready:
        PSHS    Y
        LDD     dock_quote+3
        SUBD    ,S++
        BCC     trade_sell_store
        CLRA
        CLRB
trade_sell_store:
        STD     dock_quote+5
        ANDCC   #$FE
        RTS

trade_permit:
        LDA     cmdr_system
        JSR     gal_record
        LDB     ,X
        ANDB    #7
        CMPB    #4
        BEQ     trade_success
        LDA     dock_quote+1
        BEQ     trade_success
        CMPA    #2
        BEQ     trade_denied
        LDX     #cmdr_reputation
        LDA     B,X
        CMPA    #32
        BLT     trade_denied
        ASLB
        LDX     #cmdr_bounty
        ABX
        LDD     ,X
        BNE     trade_denied
trade_success:
        ANDCC   #$FE
        RTS
trade_invalid:
        LDA     #1
        BRA     trade_error
trade_denied:
        LDA     #2
        BRA     trade_error
trade_funds:
        LDA     #3
        BRA     trade_error
trade_capacity_error:
        LDA     #4
trade_error:
        ORCC    #1
        RTS

; A = used capacity (saturated at 255), B = maximum cargo capacity.
trade_capacity:
        LDX     #cmdr_cargo
        CLRA
trade_sum_cargo:
        ADDA    ,X+
        BCS     trade_full_cargo
        CMPX    #cmdr_cargo+16
        BLO     trade_sum_cargo
        BRA     trade_max_cargo
trade_full_cargo:
        LDA     #$FF
trade_max_cargo:
        LDB     cmdr_hull
trade_capacity_for_hull:
        LDX     #trade_hull_cargo
        LDB     B,X
        PSHS    A
        LDA     cmdr_modules
        BITA    #2
        BEQ     trade_capacity_done
        ADDB    #8
trade_capacity_done:
        PULS    A,PC
trade_hull_cargo:
        FCB 20,10,6,48
trade_hull_slots:
        FCB 7,5,6,8
trade_hull_price:
        FDB 8500,4200,7200,19600
trade_hull_tech:
        FCB 2,0,3,5

; Trade a batch at sequential quotes. Restore staged stock on any rejection.
trade_batch:
        LDA     dock_arg
        CMPA    #16
        BHS     trade_invalid
        STA     dock_item
        LDA     dock_qty
        BEQ     trade_invalid
        JSR     trade_quote
        BCS     trade_batch_done
        BSR     trade_permit
        BCS     trade_batch_done
        LDB     dock_item
        LDX     #cmdr_cargo
        LDA     B,X
        LDB     dock_qty
        TST     dock_operation
        BNE     trade_check_sell
        BSR     trade_capacity
        PSHS    B
        ADDA    dock_qty
        BCC     trade_check_capacity
        LEAS    1,S
        JMP     trade_capacity_error
trade_check_capacity:
        CMPA    ,S+
        LBHI    trade_capacity_error
        LDA     dock_quote+2
        CMPA    dock_qty
        LBLO    trade_denied
        BRA     trade_batch_stage
trade_check_sell:
        CMPA    dock_qty
        LBLO    trade_capacity_error
        LDA     dock_quote+2
        ADDA    dock_qty
        CMPA    #63
        LBHI    trade_capacity_error
trade_batch_stage:
        LDA     dock_quote+2
        STA     dock_saved_qty
        LDD     #0
        STD     dock_total
        LDA     dock_qty
        STA     dock_iter
trade_batch_lot:
        TST     dock_operation
        BEQ     trade_buy_lot
        LDX     #market_stock
        LDB     dock_item
        INC     B,X
        JSR     trade_quote
        LDD     dock_quote+5
        BRA     trade_lot_total
trade_buy_lot:
        JSR     trade_quote
        LDX     #market_stock
        LDB     dock_item
        DEC     B,X
        LDD     dock_quote+3
trade_lot_total:
        ADDD    dock_total
        STD     dock_total
        DEC     dock_iter
        BNE     trade_batch_lot
        TST     dock_operation
        BNE     trade_sell_batch
        JSR     trade_debit
        BCS     trade_batch_revert
        LDA     dock_qty
        BRA     trade_batch_cargo
trade_sell_batch:
        JSR     trade_credit
        LDA     dock_qty
        NEGA
trade_batch_cargo:
        LDX     #cmdr_cargo
        LDB     dock_item
        ADDA    B,X
        STA     B,X
        ANDCC   #$FE
trade_batch_done:
        RTS
trade_batch_revert:
        LDX     #market_stock
        LDB     dock_item
        LDA     dock_saved_qty
        STA     B,X
        JMP     trade_funds

trade_debit:
        LDD     cmdr_credits+2
        SUBD    dock_total
        PSHS    D
        LDD     cmdr_credits
        SBCB    #0
        SBCA    #0
        BCS     trade_debit_fail
        STD     cmdr_credits
        PULS    D
        STD     cmdr_credits+2
        ANDCC   #$FE
        RTS
trade_debit_fail:
        LEAS    2,S
        JMP     trade_funds

trade_credit:
        LDD     cmdr_credits+2
        ADDD    dock_total
        STD     cmdr_credits+2
        LDD     cmdr_credits
        ADCB    #0
        ADCA    #0
        BCC     trade_credit_store
        LDD     #$FFFF
        STD     cmdr_credits+2
trade_credit_store:
        STD     cmdr_credits
        RTS

trade_fuel_max:
        LDA     #18
        LDB     cmdr_modules
        BITB    #4
        BEQ     trade_fuel_done
        LDA     #36
trade_fuel_done:
        RTS
trade_refuel:
        BSR     trade_fuel_max
        SUBA    cmdr_fuel
        BLS     trade_refuel_done
        LDB     #2
        MUL
        STD     dock_total
        BSR     trade_debit
        BCS     trade_refuel_fail
        BSR     trade_fuel_max
        STA     cmdr_fuel
trade_refuel_done:
        ANDCC   #$FE
trade_refuel_fail:
        RTS

; Equipment entries after the four hulls: three upgrades for the forward
; mount, eight removable modules, and an expendable missile.
trade_equipment:
        FDB 150
        FCB 0,1
        FDB 550
        FCB 2,2
        FDB 1250
        FCB 4,3
        FDB 280
        FCB 1,$81
        FDB 175
        FCB 0,$82
        FDB 160
        FCB 0,$84
        FDB 260
        FCB 2,$88
        FDB 400
        FCB 3,$90
        FDB 380
        FCB 2,$A0
        FDB 360
        FCB 2,$C0
        FDB 420
        FCB 3,$80
        FDB 60
        FCB 0,$FF

trade_count_slots:
        LDA     cmdr_weapons
        LDB     #0
        BITA    #3
        BEQ     trade_count_aft
        INCB
trade_count_aft:
        BITA    #12
        BEQ     trade_count_modules
        INCB
trade_count_modules:
        LDA     cmdr_modules
trade_count_bit:
        LSRA
        BCC     trade_count_next
        INCB
trade_count_next:
        TSTA
        BNE     trade_count_bit
        RTS

trade_hull_buy:
        LDB     dock_arg
        CMPB    #4
        LBHS    trade_invalid
        CMPB    cmdr_hull
        LBEQ    trade_denied
        JSR     trade_catalog_gate
        LDX     #trade_hull_tech
        LDA     B,X
        CMPA    dock_tech
        LBHI    trade_denied
        JSR     trade_capacity
        LDB     dock_arg
        JSR     trade_capacity_for_hull
        PSHS    B
        CMPA    ,S+
        LBHI    trade_capacity_error
        JSR     trade_count_slots
        LDX     #trade_hull_slots
        LDA     dock_arg
        CMPB    A,X
        LBHI    trade_capacity_error
        LDX     #trade_hull_price
        LDB     cmdr_hull
        ASLB
        LDD     B,X
        LSRA
        RORB
        PSHS    D
        LDB     dock_arg
        ASLB
        LDD     B,X
        SUBD    ,S++
        BCS     trade_hull_refund
        STD     dock_total
        JSR     trade_debit
        BCS     trade_hull_done
        BRA     trade_hull_commit
trade_hull_refund:
        COMA
        COMB
        ADDD    #1
        STD     dock_total
        JSR     trade_credit
trade_hull_commit:
        LDA     dock_arg
        STA     cmdr_hull
        LDA     #100
        STA     cmdr_integrity
        ANDCC   #$FE
trade_hull_done:
        RTS

trade_catalog_gate:
        PSHS    B
        LDA     cmdr_system
        JSR     gal_metadata
        PULS    B,PC

; Weapon selector encodes mount in bit 2 and upgrade in bits 1-0.
trade_weapon:
        LDA     dock_arg
        CMPA    #7
        LBHI    trade_invalid
        ANDA    #3
        LBEQ    trade_invalid
        DECA
        LSLA
        LSLA
        LDX     #trade_equipment
        LEAX    A,X
        JSR     trade_price_gate
        BCS     trade_equipment_done
        LDA     dock_arg
        ANDA    #3
        LDB     cmdr_weapons
        PSHS    D
        LDA     dock_arg
        BITA    #4
        BEQ     trade_weapon_forward
        LDA     ,S
        ASLA
        ASLA
        STA     ,S
        ANDB    #12
        BRA     trade_weapon_check
trade_weapon_forward:
        ANDB    #3
trade_weapon_check:
        CMPB    ,S
        BEQ     trade_same_weapon
        TSTB
        BNE     trade_weapon_debit
        JSR     trade_slot_check
        BCS     trade_weapon_fail
trade_weapon_debit:
        JSR     trade_debit
        BCS     trade_weapon_fail
        PULS    D
        PSHS    A
        LDA     dock_arg
        BITA    #4
        BEQ     trade_weapon_set_front
        ANDB    #$F3
        BRA     trade_weapon_store
trade_weapon_set_front:
        ANDB    #$FC
trade_weapon_store:
        ORB     ,S+
        STB     cmdr_weapons
        ANDCC   #$FE
trade_equipment_done:
        RTS
trade_same_weapon:
        JSR     trade_denied
trade_weapon_fail:
        LEAS    2,S
        RTS

trade_price_gate:
        LDD     ,X
        STD     dock_total
        LDA     2,X
        PSHS    A
        JSR     trade_catalog_gate
        LDA     ,S+
        CMPA    dock_tech
        LBHI    trade_denied
        ANDCC   #$FE
        RTS

trade_slot_check:
        JSR     trade_count_slots
        LDX     #trade_hull_slots
        LDA     cmdr_hull
        CMPB    A,X
        LBHS    trade_capacity_error
        ANDCC   #$FE
        RTS

trade_bits:
        FCB 1,2,4,8,16,32,64,128
trade_module:
        LDB     dock_arg
        CMPB    #8
        LBHI    trade_invalid
        BEQ     trade_missile
        LDX     #trade_bits
        LDA     B,X
        STA     dock_status
        BITA    cmdr_modules
        BNE     trade_module_remove
        ASLB
        ASLB
        LDX     #trade_equipment+12
        LEAX    B,X
        JSR     trade_price_gate
        BCS     trade_equipment_done
        JSR     trade_slot_check
        BCS     trade_equipment_done
        JSR     trade_debit
        BCS     trade_equipment_done
        LDA     dock_status
        ORA     cmdr_modules
        STA     cmdr_modules
        ANDCC   #$FE
        RTS
trade_module_remove:
        CMPA    #2
        BNE     trade_module_fuel
        JSR     trade_capacity
        SUBB    #8
        PSHS    B
        CMPA    ,S+
        LBHI    trade_capacity_error
trade_module_fuel:
        LDA     dock_status
        CMPA    #4
        BNE     trade_module_toggle
        LDB     cmdr_fuel
        CMPB    #18
        LBHI    trade_capacity_error
trade_module_toggle:
        EORA    cmdr_modules
        STA     cmdr_modules
        ANDCC   #$FE
        RTS
trade_missile:
        LDA     cmdr_missiles
        CMPA    #7
        LBHS    trade_capacity_error
        LDX     #trade_equipment+44
        JSR     trade_price_gate
        BCS     trade_equipment_done
        JSR     trade_debit
        BCS     trade_equipment_done
        INC     cmdr_missiles
        ANDCC   #$FE
        RTS

trade_settle:
        LDA     cmdr_system
        JSR     gal_record
        LDB     ,X
        ANDB    #7
        ASLB
        LDX     #cmdr_bounty
        ABX
        PSHS    X
        LDD     ,X
        STD     dock_total
        JSR     trade_debit
        PULS    X
        BCS     trade_equipment_done
        CLR     ,X
        CLR     1,X
        RTS

contract_offer:
        LDA     cmdr_system
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        STA     dock_local
        CMPA    #4
        BHS     contract_none
        LDA     cmdr_system
        JSR     gal_neighbors
        LDY     #dock_adjacent
contract_escort_next:
        LDA     ,Y+
        TSTA
        BMI     contract_escort_skip
        JSR     gal_record
        LDB     ,X
        BPL     contract_escort_skip
        ANDB    #7
        CMPB    dock_local
        BEQ     contract_offer_escort
contract_escort_skip:
        CMPY    #dock_adjacent+4
        BLO     contract_escort_next
        CLRA
contract_supply_next:
        CMPA    cmdr_system
        BEQ     contract_supply_skip
        JSR     gal_record
        LDB     ,X
        BPL     contract_supply_skip
        ANDB    #7
        CMPB    dock_local
        BEQ     contract_offer_supply
contract_supply_skip:
        INCA
        CMPA    #64
        BLO     contract_supply_next
contract_none:
        ORCC    #1
        RTS
contract_offer_escort:
        LDB     #2
        BRA     contract_offer_done
contract_offer_supply:
        LDB     #1
contract_offer_done:
        ANDCC   #$FE
        RTS

contract_accept:
        TST     dock_arg
        LBNE    trade_invalid
        TST     contract_type
        LBNE    trade_denied
        JSR     contract_offer
        LBCS    trade_denied
        STA     contract_target
        STB     contract_type
        LDA     dock_local
        STA     contract_owner
        LDD     game_day
        ADDD    #4
        STD     contract_due
        CLR     contract_good
        LDA     #4
        STA     contract_qty
        LDA     contract_type
        CMPA    #1
        BEQ     contract_supply_pay
        CLR     contract_qty
        LDD     #180
        BRA     contract_reward
contract_supply_pay:
        LDD     #240
contract_reward:
        STD     contract_pay
        ANDCC   #$FE
        RTS

contract_check_time:
        TST     contract_type
        BEQ     contract_complete_done
        LDD     game_day
        SUBD    contract_due
        BLE     contract_complete_done
        LDX     #cmdr_reputation
        LDB     contract_owner
        LDA     B,X
        SUBA    #2
        BVC     contract_expire_store
        LDA     #$80
contract_expire_store:
        STA     B,X
        CLR     contract_type
contract_complete_done:
        RTS
contract_delivery:
        TST     contract_type
        BEQ     contract_complete_done
        LDA     contract_target
        CMPA    cmdr_system
        BNE     contract_complete_done
        JSR     gal_record
        LDA     ,X
        ANDA    #7
        CMPA    contract_owner
        BNE     contract_cancel
        LDX     #cmdr_cargo
        LDB     contract_good
        LDA     B,X
        SUBA    contract_qty
        BCS     contract_complete_done
        STA     B,X
        LDX     #cmdr_reputation
        LDB     contract_owner
        LDA     B,X
        TST     contract_qty
        BEQ     contract_escort_standing
        ADDA    #6
        BRA     contract_standing_limit
contract_escort_standing:
        ADDA    #4
contract_standing_limit:
        BVC     contract_standing_store
        LDA     #127
contract_standing_store:
        STA     B,X
        LDD     contract_pay
        STD     dock_total
        JSR     trade_credit
contract_cancel:
        CLR     contract_type
        RTS

; Public ABI. Preserve U and validate both the selector and supplied size.
dock_query:
        PSHS    U
        CMPA    #0
        BEQ     dock_query_cmdr
        CMPA    #1
        BEQ     dock_query_market
        CMPA    #2
        BNE     dock_query_invalid
        CMPB    #4
        BLO     dock_query_invalid
        LDA     ,X
        CMPA    #64
        BHS     dock_query_invalid
        PSHS    X
        JSR     gal_record
        PULS    U
        LDD     ,X
        STD     ,U
        LDD     2,X
        STD     2,U
        BRA     dock_query_ok
dock_query_cmdr:
        CMPB    #128
        BLO     dock_query_invalid
        PSHS    X
        JSR     dock_pack_fields
        PULS    U
        LDX     #DOCK_STATE
dock_query_copy_cmdr:
        LDD     ,X++
        STD     ,U++
        CMPX    #DOCK_STATE+128
        BLO     dock_query_copy_cmdr
        BRA     dock_query_ok
dock_query_market:
        CMPB    #7
        BLO     dock_query_invalid
        LDA     ,X
        CMPA    #16
        BHS     dock_query_invalid
        PSHS    X,A
        JSR     market_initialize
        PULS    A
        STA     dock_item
        JSR     trade_quote
        PULS    U
        BCS     dock_query_return
        LDD     dock_quote
        STD     ,U
        LDD     dock_quote+2
        STD     2,U
        LDD     dock_quote+4
        STD     4,U
        LDA     dock_quote+6
        STA     6,U
dock_query_ok:
        ANDCC   #$FE
dock_query_return:
        PULS    U,PC
dock_query_invalid:
        JSR     trade_invalid
        BRA     dock_query_return

dock_mutate:
        PSHS    U
        STA     dock_operation
        CMPA    #2
        BHS     dock_mutate_single
        CMPB    #2
        BNE     dock_query_invalid
        LDD     ,X
        STA     dock_arg
        STB     dock_qty
        JSR     market_initialize
        JSR     trade_batch
        BRA     dock_query_return
dock_mutate_single:
        CMPA    #6
        BHS     dock_mutate_noarg
        CMPB    #1
        BNE     dock_query_invalid
        LDB     ,X
        STB     dock_arg
        SUBA    #2
        BRA     dock_mutate_dispatch
dock_mutate_noarg:
        TSTB
        BNE     dock_query_invalid
        CMPA    #7
        BHI     dock_query_invalid
        SUBA    #2
dock_mutate_dispatch:
        LSLA
        LDX     #dock_mutate_table
        JSR     [A,X]
        BRA     dock_query_return
dock_mutate_table:
        FDB trade_hull_buy,trade_weapon,trade_module,contract_accept,trade_refuel,trade_settle

; Ports check the local record after the approach scan, including any
; confiscation from that scan. Anarchy has no formal docking denial.
dock_scan_port:
        CLR     dock_denied
        JSR     dock_scan_pass
        LDB     dock_scan_owner
        CMPB    #4
        BHS     dock_port_open
        LDX     #cmdr_reputation
        LDA     B,X
        CMPA    #-64
        BLE     dock_port_closed
        ASLB
        LDX     #cmdr_bounty
        LDD     B,X
        CMPD    #100
        BLO     dock_port_open
dock_port_closed:
        INC     dock_denied
dock_port_open:
        RTS

; Scan after entering controlled space only when illegal cargo is aboard.
dock_scan_entry:
        JSR     dock_scan_context
        LDA     dock_scan_owner
        CMPA    #4
        BHS     dock_scan_end
        CLR     dock_item
dock_check_illegal:
        LDX     #cmdr_cargo
        LDB     dock_item
        TST     B,X
        BEQ     dock_entry_next
        JSR     dock_cargo_law
        BCS     dock_scan_roll
dock_entry_next:
        INC     dock_item
        LDA     dock_item
        CMPA    #16
        BLO     dock_check_illegal
        RTS

dock_scan_pass:
        JSR     dock_scan_context
dock_scan_roll:
        LDD     cmdr_seed
        EORB    cmdr_system
        JSR     gal_fold
        EORA    game_day
        EORB    game_day+1
        JSR     gal_fold
        EORA    cmdr_scan
        EORB    cmdr_scan+1
        JSR     gal_fold
        JSR     gal_hash_finish
        PSHS    D
        LDD     cmdr_scan
        ADDD    #1
        STD     cmdr_scan
        PULS    D
dock_scan_modulo:
        CMPD    #100
        BLO     dock_scan_probability
        SUBD    #100
        BRA     dock_scan_modulo
dock_scan_probability:
        LDA     dock_scan_owner
        CMPA    #4
        BHS     dock_scan_end
        LDA     #20
        PSHS    B
        LDB     dock_scan_flags
        BITB    #8
        BEQ     dock_scan_core
        ADDA    #30
dock_scan_core:
        BITB    #$40
        BEQ     dock_scan_threshold
        ADDA    #15
dock_scan_threshold:
        CMPA    ,S+
        BLS     dock_scan_end
        CLR     dock_item
        LDD     #0
        STD     dock_total
dock_scan_cargo:
        JSR     dock_cargo_law
        BCC     dock_scan_next
        PSHS    A
        LDX     #cmdr_cargo
        LDB     dock_item
        LDA     B,X
        CLR     B,X
        PULS    B
        MUL
        ADDD    dock_total
        STD     dock_total
dock_scan_next:
        INC     dock_item
        LDA     dock_item
        CMPA    #16
        BLO     dock_scan_cargo
        LDD     dock_total
        BEQ     dock_scan_end
        LDB     dock_scan_owner
        ASLB
        LDX     #cmdr_bounty
        ABX
        LDD     ,X
        ADDD    dock_total
        BCC     dock_scan_bounty
        LDD     #$FFFF
dock_scan_bounty:
        STD     ,X
        LDB     dock_scan_owner
        LDX     #trade_bits
        LDA     B,X
        ORA     cmdr_criminal
        STA     cmdr_criminal
        LDX     #cmdr_reputation
        LDA     B,X
        SUBA    #12
        BVC     dock_scan_standing
        LDA     #$80
dock_scan_standing:
        STA     B,X
dock_scan_end:
        RTS

dock_scan_context:
        LDA     cmdr_system
        JSR     gal_record
        LDA     ,X
        ANDA    #$40
        STA     dock_scan_flags
        LDA     2,X
        ANDA    #8
        ORA     dock_scan_flags
        STA     dock_scan_flags
        LDA     ,X
        ANDA    #7
        STA     dock_scan_owner
        LDA     #1
        STA     dock_quote+1
        CLR     dock_scan_permit
        JSR     trade_permit
        BCS     dock_scan_context_done
        INC     dock_scan_permit
dock_scan_context_done:
        RTS

; A is the per-lot fine and carry is set for locally illegal cargo.
dock_cargo_law:
        JSR     trade_good_row
        LDA     8,X
        CMPA    #2
        BEQ     dock_illegal_banned
        TSTA
        BEQ     dock_legal_cargo
        TST     dock_scan_permit
        BNE     dock_legal_cargo
        LDA     #10
        BRA     dock_illegal_cargo
dock_illegal_banned:
        LDA     #25
dock_illegal_cargo:
        ORCC    #1
        RTS
dock_legal_cargo:
        ANDCC   #$FE
        RTS

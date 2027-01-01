; Shared executable for track 2, sectors 2-4.
        INCLUDE "scenario_imports.asm"
        ORG EVENT_STAGE
; Verify before entering this staged code. The installed image has its
; own entry points at $4800. The CoCo 3 mesh pack starts above the staging area.
event_install:
        LDX     #event_coco2
        TSTA
        BEQ     event_api_store
        LDX     #event_coco3
event_api_store:
        STX     event_api
        TSTA
        BNE     event_copy_image
MESH_RECORDS    EQU OVERLAY_BASE+8+6*HULL_COUNT
        LDX     #MESH_RECORDS
        LDU     #EVENT_MESH_TAIL
event_copy_tail:
        LDB     ,X+
        STB     ,U+
        CMPX    disk_mesh_end
        BLO     event_copy_tail
        LDX     #OVERLAY_BASE+8
event_fix_row:
        LDD     2,X
        ADDD    #EVENT_MESH_TAIL-MESH_RECORDS
        STD     2,X
        LEAX    6,X
        CMPX    #MESH_RECORDS
        BLO     event_fix_row
event_copy_image:
        LDX     #event_install_end
        LDU     #EVENT_RUNNER_BASE
event_copy_runner:
        LDA     ,X+
        STA     ,U+
        CMPU    #event_end_image
        BLO     event_copy_runner
        RTS
event_install_end:
        ORG EVENT_RUNNER_BASE
        LBRA    event_tick
        LBRA    event_steer
        LBRA    event_reset

ZONE_COUNT      EQU SCENARIO_BUFFER+64
EVENT_COUNT     EQU ZONE_COUNT+1
ZONE_TABLE      EQU ZONE_COUNT+2
EVENT_TABLE     EQU ZONE_TABLE+16
EVENT_LIMIT     EQU EVENT_TABLE+14*12
API_BIND        EQU 0
API_STEER       EQU 2
API_SFX         EQU 4

event_reset:
        LDD     <jiffy_tick
        STD     scenario_jiffies
        CLRA
        CLRB
        STD     scenario_seconds
        STA     scenario_result
        STA     event_waypoints+3
        STA     event_waypoints+7
        STA     event_waypoints+11
        LDX     #EVENT_TABLE
event_reset_rule:
        LDA     ,X
        ANDA    #$FD
        STA     ,X
        LEAX    12,X
        CMPX    #EVENT_LIMIT
        BLO     event_reset_rule
        RTS

event_tick:
        LDD     <jiffy_tick
        SUBD    scenario_jiffies
        CMPD    #60
        BLO     event_scan
        LDD     scenario_jiffies
        ADDD    #60
        STD     scenario_jiffies
        INC     scenario_seconds
        BNE     event_scan
        DEC     scenario_seconds
event_scan:
        LDB     EVENT_COUNT
        BEQ     event_return
        CMPB    #14
        BHI     event_return
        LDX     #EVENT_TABLE
        PSHS    B
event_rule:
        LDA     ,X
        LSRA
        BCC     event_next
        ANDA    #3
        CMPA    #1              ; fired nonrepeatable
        BEQ     event_next
        LDB     1,X
        LDA     2,X
        CMPB    #5
        BHI     event_next
        ASLB
        LEAY    event_triggers,PCR
        JSR     [B,Y]
        BCC     event_false
        LDA     ,X
        BITA    #2
        BNE     event_next
        PSHS    X
        LBSR    event_action
        PULS    X
        BCC     event_next
        LDA     ,X
        ORA     #2
        STA     ,X
        INC     scenario_events_fired
        BNE     event_next
        DEC     scenario_events_fired
        BRA     event_next
event_false:
        LDA     ,X
        ANDA    #$FD
        STA     ,X
event_next:
        LEAX    12,X
        DEC     ,S
        BNE     event_rule
        LEAS    1,S
event_return:
        RTS

event_triggers:
        FDB     event_time,event_destroyed,event_hp,event_zone,event_dock,event_possess

event_time:
        CMPA    scenario_seconds
        BRA     event_inclusive
event_destroyed:
        BSR     event_slot
        BCC     event_return
        LDA     OBJ_FLAGS,U
        BITA    #EMPTY+EXPLODING+RESPAWNING
        BRA     event_nonzero
event_hp:
        BSR     event_active
        BCC     event_return
        LDA     OBJ_HP,U
        CMPA    3,X
event_inclusive:
        BHI     event_no
        BRA     event_yes
event_dock:
        LDD     dock_count
event_nonzero:
        BNE     event_yes
event_no:
        ANDCC   #$FE
        RTS
event_possess:
        TST     god_mode
        BNE     event_no
        LDB     pilot_slot
        BMI     event_no
        CMPA    #$FF
        BEQ     event_yes
        CMPA    pilot_slot
        BNE     event_no
event_yes:
        ORCC    #1
        RTS
event_active:
        BSR     event_slot
        BCC     event_return
        LDA     OBJ_FLAGS,U
        BITA    #EMPTY+EXPLODING+RESPAWNING
        BNE     event_no
        BRA     event_yes
event_slot:
        CMPA    #N_OBJECTS
        BHS     event_no
        LDB     #OBJ_SIZE
        MUL
        LDU     #objects
        LEAU    D,U
        BRA     event_yes

event_zone:
        CMPA    #$FF
        BEQ     event_camera
        BSR     event_active
        BCC     event_return
        LEAU    OBJ_POS,U
        BITA    #POSSESSED
        BEQ     event_zone_index
event_camera:
        LDU     #ship_pos
event_zone_index:
        LDB     3,X
        CMPB    ZONE_COUNT
        BHS     event_no
        CMPB    #4
        BHS     event_no
        ASLB
        ASLB
        LDY     #ZONE_TABLE
        LEAY    B,Y
        LDA     3,Y
        BLE     event_no
        ; Signed subtraction overflow implies |delta| > 127.
        PSHS    A
        LEAY    3,Y
        PSHS    Y
        LEAY    -3,Y
event_axis:
        LDA     ,U
        SUBA    ,Y+
        BVS     event_outside
        BPL     event_radius
        NEGA
event_radius:
        CMPA    2,S
        BHI     event_outside
        LEAU    2,U
        CMPY    ,S
        BNE     event_axis
        LEAS    3,S
        BRA     event_yes
event_outside:
        LEAS    3,S
        LBRA    event_no

event_action:
        LDB     4,X
        CMPB    #5
        LBHI    event_invalid_action
        ASLB
        LEAY    event_actions,PCR
        LDA     5,X
        JMP     [B,Y]
event_actions:
        FDB     event_spawn_ship,event_role,event_side,event_waypoint,event_sfx,event_end

event_spawn_ship:
        LBSR     event_slot
        BCC     event_return_action
        LDA     6,X
        CMPA    #HULL_COUNT
        BHS     event_invalid_action
        LDB     OBJ_FLAGS,U
        BITB    #POSSESSED
        BNE     event_invalid_action
        LBSR    event_waypoint_ptr
        CLR     3,Y
        LDY     #event_spawn
        STA     ,Y+
        LDA     7,X
        TFR     A,B
        ANDB    #3
        STB     ,Y+
        LSRA
        LSRA
        TFR     A,B
        ANDB    #3
        STB     ,Y+
        LSRA
        LSRA
        STA     ,Y+
        LEAX    8,X
        CLRB
event_spawn_position:
        LDA     ,X+
        STD     ,Y++
        CMPY    #event_spawn+10
        BLO     event_spawn_position
        TFR     U,Y
        LDB     #OBJ_SIZE
        CLRA
event_clear_object:
        STA     ,Y+
        DECB
        BNE     event_clear_object
        LDX     #event_spawn
        LDY     event_api
        JSR     [API_BIND,Y]
        BRA     event_success_action

event_role:
        LBSR    event_active
        BCC     event_return_action
        LDA     6,X
        CMPA    #ROLE_WAYPOINT
        BHI     event_invalid_action
        BNE     event_set_role
        BSR     event_waypoint_ptr
        TST     3,Y
        BEQ     event_invalid_action
event_set_role:
        STA     OBJ_AI_ROLE,U
        CLR     OBJ_SWEEP,U
        LDB     OBJ_FLAGS,U
        ANDB    #255-STATION-PEELING
        TSTA
        BNE     event_store_flags
        ORB     #STATION
event_store_flags:
        STB     OBJ_FLAGS,U
        BRA     event_success_action

event_invalid_action:
        ANDCC   #$FE
event_return_action:
        RTS
event_success_action:
        ORCC    #1
        RTS

event_side:
        LBSR    event_active
        BCC     event_return_action
        LDB     6,X
        CMPB    #SIDE_HOSTILE
        BHI     event_invalid_action
        STB     OBJ_SIDE,U
        BITA    #POSSESSED
        BEQ     event_success_action
        STB     player_side
        BRA     event_success_action

event_waypoint:
        LBSR    event_active
        BCC     event_return_action
        BSR     event_waypoint_ptr
        LDD     8,X
        STD     ,Y
        LDB     10,X
        STB     2,Y
        LDB     #1
        STB     3,Y
        LDA     #ROLE_WAYPOINT
        BRA     event_set_role
event_waypoint_ptr:
        LDB     5,X
        ASLB
        ASLB
        LDY     #event_waypoints
        LEAY    B,Y
        RTS

event_end:
        CMPA    #1
        BLO     event_invalid_action
        CMPA    #3
        BHI     event_invalid_action
        TST     scenario_result
        BNE     event_success_action
        STA     scenario_result
        LDA     #3
event_sfx:
        CMPA    #4
        BHI     event_invalid_action
        ASLA
        LDY     event_api
        LEAY    API_SFX,Y
        JSR     [A,Y]
        BRA     event_success_action

event_steer:
        TFR     U,D
        SUBD    #objects
        LDA     #0
event_steer_slot:
        SUBB    #OBJ_SIZE
        BLO     event_steer_delta
        ADDA    #4
        BRA     event_steer_slot
event_steer_delta:
        LDX     #event_waypoints
        LEAX    A,X
        TST     3,X
        BEQ     event_at_waypoint
        PSHS    U
        LEAU    OBJ_POS,U
        LDY     #ai_delta
event_waypoint_axis:
        LDB     ,U
        SEX
        PSHS    D
        LDB     ,X+
        SEX
        SUBD    ,S++
        ASRA
        RORB
        STB     ,Y
        LEAY    2,Y
        LEAU    2,U
        CMPY    #ai_delta+6
        BLO     event_waypoint_axis
        PULS    U
        LDA     <ai_delta
        ORA     <ai_delta+2
        ORA     <ai_delta+4
        BEQ     event_at_waypoint
        LDX     event_api
        JMP     [API_STEER,X]
event_at_waypoint:
        CLRA
        CLRB
        STD     OBJ_VEL,U
        STD     OBJ_VEL+2,U
        STD     OBJ_VEL+4,U
        RTS

event_coco2:
        FDB     c2_bind,c2_steer,c2_laser,c2_hit,c2_explosion,c2_dock,c2_click
event_coco3:
        FDB     c3_bind,c3_steer,c3_laser,c3_hit,c3_explosion,c3_dock,c3_click
event_end_image:

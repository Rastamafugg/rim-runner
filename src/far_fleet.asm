        INCLUDE "far_imports.asm"
        ORG FAR_FRAME

FAR_HULL        EQU 0
FAR_SIDE        EQU 1
FAR_FLAGS       EQU 2
FAR_POS         EQU 3           ; three signed Q8.8 positions
FAR_VEL         EQU 9           ; three signed Q4.4 velocities
FAR_SIZE        EQU 12

        BRA     far_frame
far_fleet_drawn:
        FCB     0
far_promotions:
        FDB     0
far_fleet_small:
        FCB     0
far_fleet_large:
        FCB     0

far_frame:
        ; Authored scenarios own the arena slots.
        TST     scenario_active
        LBNE    render_frame
        BSR     far_fleet_update
        JSR     scene_render
        LBSR    far_fleet_render
        JSR     cockpit_render
        TST     god_mode
        BNE     far_frame_done
        LDY     #far_centers
far_scanner:
        PSHS    Y
        JSR     scanner_contact
        PULS    Y
        INC     <scanner_contacts
        LEAY    6,Y
        CMPY    #far_centers+6*FAR_SLOTS
        BLO     far_scanner
far_frame_done:
        RTS

far_move_axis MACRO
        LDB     FAR_VEL+\1,U
        SEX
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ADDD    FAR_POS+2*\1,U
        BVS     far_reflect_\1
        STD     FAR_POS+2*\1,U
        ; Reflect at the patrol boundary, including the signed sector seam.
        LDB     FAR_VEL+\1,U
        BMI     far_lower_\1
        CMPA    #\2
        BLT     far_move_done_\1
        BRA     far_reflect_\1
far_lower_\1:
        CMPA    #-\2
        BGT     far_move_done_\1
far_reflect_\1:
        NEG     FAR_VEL+\1,U
far_move_done_\1:
        ENDM

far_fleet_update:
        LDU     #far_pool
        LDY     #far_centers
        LDX     #far_world
far_motion:
        far_move_axis 0,118
        far_move_axis 1,118
        far_move_axis 2,118
        LBSR    far_center
        LEAU    FAR_SIZE,U
        LEAY    6,Y
        LEAX    3,X
        CMPU    #far_pool_end
        BLO     far_motion
        LBSR    far_promote
        RTS

; Integer camera deltas from Q8.8 positions, with the same sector wrap as
; Pilot physics. Keep the world vector for picking the sprite facing.
far_delta MACRO
        LDB     FAR_POS+\1+1,U
        SUBB    <ship_pos+\1+1
        LDA     FAR_POS+\1,U
        SBCA    <ship_pos+\1
        STA     \2,X
        ENDM

far_center:
        far_delta 0,0
        far_delta 2,1
        far_delta 4,2
        TST     camera_identity
        BEQ     far_rotate
        LDA     ,X
        BSR     far_q4
        STD     ,Y
        LDA     1,X
        BSR     far_q4
        STD     2,Y
        LDA     2,X
        BSR     far_q4
        STD     4,Y
        BRA     far_center_done
far_rotate:
        PSHS    X,Y
        TFR     X,Y
        LDX     #camera_matrix_q7
        JSR     dot3
        BSR     far_dot_q4
        LDX     2,S
        STD     ,X
        LDX     #camera_matrix_q7+3
        JSR     dot3
        BSR     far_dot_q4
        LDX     2,S
        STD     2,X
        LDX     #camera_matrix_q7+6
        JSR     dot3
        BSR     far_dot_q4
        LDX     2,S
        STD     4,X
        PULS    X,Y
far_center_done:
        RTS
far_q4:
        LDB     #16
        TSTA
        BMI     far_q4_negative
        MUL
        RTS
far_q4_negative:
        MUL
        SUBA    #16
        RTS
far_dot_q4:
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        RTS

; Select the most distant eligible wireframe slot and the closest
; sufficiently nearer contact. Only one swap can occur in a frame.
far_promote:
        LDU     #objects
        LDY     #object_centers
        LDD     #0
        STD     far_near
        STD     far_depth
far_near_loop:
        LDA     OBJ_FLAGS,U
        BITA    #INACTIVE+STATION
        BNE     far_near_next
        LDD     4,Y
        CMPD    far_depth
        BLE     far_near_next
        BSR     far_near_hull
        BCS     far_near_next
        STA     far_near_id
        STU     far_near
        LDD     4,Y
        STD     far_depth
far_near_next:
        LEAU    OBJ_SIZE,U
        LEAY    6,Y
        CMPU    #object_centers
        BLO     far_near_loop
        LDD     far_depth
        SUBD    #16*16
        CMPD    #80*16
        BLE     far_promotion_limit
        LDD     #80*16
far_promotion_limit:
        STD     far_depth
        LDU     #far_pool
        LDY     #far_centers
        LDX     #0
far_candidate:
        LDA     FAR_FLAGS,U
        BITA    #STATION
        BNE     far_candidate_next
        LDD     4,Y
        CMPD    #NEAR_Z*16
        BLT     far_candidate_next
        CMPD    far_depth
        BGE     far_candidate_next
        STD     far_depth
        TFR     U,X
far_candidate_next:
        LEAU    FAR_SIZE,U
        LEAY    6,Y
        CMPU    #far_pool_end
        BLO     far_candidate
        CMPX    #0
        BEQ     far_no_swap
        LBRA    far_swap
far_no_swap:
        RTS

; Recover a hull ID from a resident mesh, or from the validated disk table.
far_near_hull:
        LDD     ,U
        CMPD    #cobra_mesh
        BEQ     far_cobra
        CMPD    #viper_mesh
        BEQ     far_viper
        SUBD    #OVERLAY_BASE
        LDX     #MESH_TABLE
far_hull_loop:
        CMPD    2,X
        BEQ     far_hull_found
        LEAX    6,X
        CMPX    #MESH_TABLE+6*HULL_COUNT
        BLO     far_hull_loop
        BRA     far_hull_missing
far_hull_found:
        LDA     ,X
        LDX     #far_hull_data
        ASLA
        LEAX    A,X
        TST     1,X
        BEQ     far_hull_missing
        LSRA
        RTS
far_cobra:
        CLRA                    ; disk ID 0
        ANDCC   #$FE
        RTS
far_viper:
        LDA     #4
        ANDCC   #$FE
        RTS
far_hull_missing:
        ORCC    #1
        RTS

far_swap:
        STX     far_swap_slot
        LDU     far_near
        ; Build the ordinary binder record before replacing the far record.
        LDD     ,X
        STD     far_bind
        LDA     #ROLE_COMBAT
        LDB     far_hp-far_pool,X
        STD     far_bind+2
        LDD     FAR_POS,X
        STD     far_bind+4
        LDD     FAR_POS+2,X
        STD     far_bind+6
        LDD     FAR_POS+4,X
        STD     far_bind+8
        LDD     FAR_VEL,X
        STD     far_swap_vel
        LDA     FAR_VEL+2,X
        STA     far_swap_vel+2
        LDA     far_near_id
        LDB     OBJ_SIDE,U
        STD     ,X
        LDA     OBJ_FLAGS,U
        ANDA    #HOSTILE
        STA     FAR_FLAGS,X
        LDA     OBJ_HP,U
        STA     far_hp-far_pool,X
        LDD     OBJ_POS,U
        STD     FAR_POS,X
        LDD     OBJ_POS+2,U
        STD     FAR_POS+2,X
        LDD     OBJ_POS+4,U
        STD     FAR_POS+4,X
        LEAY    OBJ_VEL,U
        LEAX    FAR_VEL,X
        LEAU    OBJ_FLAGS,U
far_demote_velocity:
        LDD     ,Y++
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        CMPD    #-127
        BGE     far_demote_upper
        LDB     #-127
        BRA     far_demote_store
far_demote_upper:
        CMPD    #127
        BLE     far_demote_store
        LDB     #127
far_demote_store:
        STB     ,X+
        PSHS    U
        CMPY    ,S++
        BLO     far_demote_velocity
        LEAU    -OBJ_FLAGS,U
        LDX     #far_bind
        JSR     scenario_bind_slot
        CLR     OBJ_MUZZLE,U
        LDA     OBJ_SIDE,U
        CMPA    #SIDE_HOSTILE
        BNE     far_promote_velocity
        LDA     #HOSTILE
        STA     OBJ_FLAGS,U
far_promote_velocity:
        LDX     #far_swap_vel
        LEAY    OBJ_VEL,U
far_velocity_word:
        LDB     ,X+
        SEX
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        STD     ,Y++
        CMPX    #far_swap_vel+3
        BLO     far_velocity_word
        ; The binder supplies the vertical axis. Align the horizontal
        ; heading with the octant used by the demoted sprite renderer.
        LDA     far_swap_vel
        LDB     far_swap_vel+2
        LBSR    far_octant
        ASLA
        ASLA
        LDX     #far_headings
        LEAX    A,X
        LDD     ,X
        STD     OBJ_MATRIX,U
        STD     OBJ_MATRIX+16,U
        LDD     2,X
        STD     OBJ_MATRIX+12,U
        COMA
        COMB
        ADDD    #1
        STD     OBJ_MATRIX+4,U
        CLR     <target_lock
        LDD     far_promotions
        ADDD    #1
        STD     far_promotions
        JSR     update_centers
        LDU     far_swap_slot
        LDD     #0
        TFR     U,X
far_find_center:
        LEAX    -FAR_SIZE,X
        CMPX    #far_pool
        BLO     far_refresh_center
        ADDD    #3
        BRA     far_find_center
far_refresh_center:
        LDX     #far_world
        LEAX    D,X
        LSLB
        LDY     #far_centers
        LEAY    D,Y
        JMP     far_center

far_fleet_render:
        CLR     far_fleet_drawn
        CLR     far_fleet_small
        CLR     far_fleet_large
        LDU     #far_pool
        LDY     #far_centers
        LDX     #far_world
far_render_loop:
        PSHS    X,Y,U
        JSR     far_draw_ship
        PULS    X,Y,U
        LEAU    FAR_SIZE,U
        LEAY    6,Y
        LEAX    3,X
        CMPU    #far_pool_end
        BLO     far_render_loop
        TST     far_fleet_drawn
        LBNE    undo_flag
        RTS

far_draw_ship:
        PSHS    X
        BSR     far_project
        PULS    X
        LBCS    far_draw_done
        LDA     FAR_HULL,U
        ASLA
        LDY     #far_hull_data
        LEAY    A,Y
        TST     1,Y
        BEQ     far_draw_done
        LBSR    far_facing
        STA     far_angle
        LDA     ,Y
        LDB     #16
        MUL
        ADDB    far_angle
        LDX     #far_radii
        LDB     B,X
        TST     far_fast_project
        BEQ     far_close_radius
        LDA     <mul_hi
        MUL
        CMPD    #6*128-64
        BRA     far_radius_ready
far_close_radius:
        LDA     #32
        MUL
        JSR     project_component
        CMPD    #6
far_radius_ready:
        LDB     #8
        BLO     far_draw_width
        LDB     #16
far_draw_width:
        STB     far_width
        ; sheet*640 + facing*40
        LDA     ,Y
        LDB     #16
        MUL
        ADDB    far_angle
        TFR     B,A
        LDB     #40
        MUL
        LDX     #far_sprite_data
        LEAX    D,X
        LDA     far_width
        CMPA    #8
        LBEQ    far_blit
        LEAX    8,X
        LBRA    far_blit
far_draw_done:
        RTS

; Far centers use an integer depth and the top eight bits of the rounded
; Q7 reciprocal. The normal projector handles the close end of the table.
far_project:
        CLR     far_fast_project
        LDD     4,Y
        BMI     far_project_reject
        CMPD    #51*16
        BLO     far_project_close
        ADDD    #8
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        TFR     A,B
        LDX     #reciprocal_z
        ABX
        ABX
        LDD     ,X
        ADDD    #16
        ASLB
        ROLA
        ASLB
        ROLA
        ASLB
        ROLA
        STA     <mul_hi
        INC     far_fast_project
        TST     camera_identity
        BEQ     far_project_rotated
        ; The caller saved the integer world vector just under our return
        ; address. An aligned camera can use one signed-byte MUL per axis.
        LDX     2,S
        LDA     ,X
        BSR     far_project_axis
        ADDD    #CX
        STD     <project_xy
        LDA     1,X
        BSR     far_project_axis
        BRA     far_project_vertical
far_project_rotated:
        LDD     ,Y
        JSR     project_star_component
        ADDD    #CX
        STD     <project_xy
        LDD     2,Y
        JSR     project_star_component
far_project_vertical:
        JSR     project_view_y
        STD     <project_xy+2
        ANDCC   #$FE
far_project_done:
        RTS
far_project_close:
        TFR     Y,X
        JSR     load_project_center
        JSR     project_point
        BRA     far_project_done
far_project_reject:
        ORCC    #1
        BRA     far_project_done
far_project_axis:
        LDB     <mul_hi
        TSTA
        BMI     far_axis_negative
        MUL
        BRA     far_axis_round
far_axis_negative:
        MUL
        SUBA    <mul_hi
far_axis_round:
        ADDD    #64
        ASLB
        TFR     A,B
        SEX
        ROLB
        ROLA
        RTS

; Relative octant of the camera around the hull. The velocity's horizontal
; octant supplies heading. The same eight sectors index the generated sheet.
far_facing:
        LDA     FAR_VEL,U
        LDB     FAR_VEL+2,U
        BSR     far_octant
        PSHS    A
        LDA     ,X
        LDB     2,X
        BSR     far_octant
        SUBA    ,S+
        ADDA    #4              ; object-to-camera direction
        ANDA    #7
        PSHS    A
        LDA     ,X
        BPL     far_pitch_x
        NEGA
far_pitch_x:
        LDB     2,X
        BPL     far_pitch_z
        NEGB
far_pitch_z:
        PSHS    B
        CMPA    ,S+
        BHS     far_pitch_max
        TFR     B,A
far_pitch_max:
        LSRA
        LDB     1,X
        BPL     far_pitch_y
        NEGB
far_pitch_y:
        PSHS    A
        CMPB    ,S+
        BLS     far_pitch_level
        LDA     #8
        ORA     ,S
        STA     ,S
far_pitch_level:
        PULS    A,PC

; A=x, B=z. Return the yaw octant nearest +Z (0) through +X (2).
far_octant:
        PSHS    A,B
        TSTA
        BPL     far_octant_x
        NEGA
far_octant_x:
        TSTB
        BPL     far_octant_z
        NEGB
far_octant_z:
        PSHS    A,B
        LSRA
        PSHS    A
        CMPB    ,S+
        BLO     far_octant_side
        LSRB
        CMPB    ,S
        BHS     far_octant_axis
        LDA     #1
        BRA     far_octant_sign
far_octant_axis:
        CLRA
        BRA     far_octant_sign
far_octant_side:
        LDA     #2
far_octant_sign:
        LEAS    2,S
        TST     1,S
        BPL     far_octant_left
        NEGA
        ADDA    #4
far_octant_left:
        TST     ,S
        BPL     far_octant_done
        NEGA
far_octant_done:
        ANDA    #7
        LEAS    2,S
        RTS

; X = sprite. Shift each source row into at most three destination bytes,
; then OR with a mask for any partially visible edge byte.
far_blit:
        LDB     far_width
        LSRB
        CLRA
        STD     far_half
        LDD     <project_xy
        SUBD    far_half
        STD     far_left
        CMPD    #255
        LBGT    far_draw_done
        ADDD    far_half
        ADDD    far_half
        LBMI    far_draw_done
        LDD     <project_xy+2
        SUBD    far_half
        STD     far_row
        CLRA
        LDB     <view_bottom
        CMPD    far_row
        LBLT    far_draw_done
        LDB     far_width
        ADDD    far_row
        STD     far_end_row
        CLRA
        LDB     <view_top
        CMPD    far_end_row
        LBGE    far_draw_done
        SUBD    far_row
        BLE     far_clip_bottom
        LDA     far_width
        CMPA    #16
        BNE     far_skip_rows
        ASLB
far_skip_rows:
        ABX
        CLR     far_row
        LDA     <view_top
        STA     far_row+1
far_clip_bottom:
        CLRA
        LDB     <view_bottom
        ADDD    #1
        CMPD    far_end_row
        BHS     far_clip_columns
        STD     far_end_row
far_clip_columns:
        CLRA
        LDB     <view_right
        CMPD    far_left
        LBLT    far_draw_done
        CLRA
        LDB     far_width
        SUBD    #1
        ADDD    far_left
        CMPD    #0
        LBMI    far_draw_done
        CMPB    <view_left
        BHS     far_clip_masks
        TSTA
        LBEQ    far_draw_done
far_clip_masks:
        LDA     <view_left
        LBSR    far_edge
        STA     far_min_col
        LDY     #far_left_masks
        LDA     B,Y
        STA     far_left_mask
        LDA     <view_right
        LBSR    far_edge
        STA     far_max_col
        LDY     #far_right_masks
        LDA     B,Y
        STA     far_right_mask
        LDD     far_left
        ASRA
        RORB
        ASRA
        RORB
        ASRA
        RORB
        STB     far_col
        LDA     far_left+1
        ANDA    #7
        ASLA
        ASLA
        NEGA
        LEAY    far_shifted,PCR
        LEAY    A,Y
        STY     far_shift_jump
        CLR     far_fast_blit
        LDA     far_col
        CMPA    far_min_col
        BLE     far_count_drawn
        ADDA    #2
        CMPA    far_max_col
        BGE     far_count_drawn
        INC     far_fast_blit
far_count_drawn:
        INC     far_fleet_drawn
        LDA     far_width
        CMPA    #8
        BNE     far_large_drawn
        INC     far_fleet_small
        BRA     far_blit_address
far_large_drawn:
        INC     far_fleet_large
far_blit_address:
        LDA     #FB_STRIDE
        LDB     far_row+1
        MUL
        ADDD    <back_buf
        TFR     D,U
        LDA     far_col
        LEAU    A,U
far_blit_row:
        CLR     far_bits+2
        LDA     ,X+
        LDB     far_width
        CMPB    #8
        BEQ     far_short_row
        LDB     ,X+
        BRA     far_shift_init
far_short_row:
        CLRB
far_shift_init:
        PSHS    X
        LDX     #far_bits
        JMP     [far_shift_jump]
far_shift_step MACRO
        LSRA
        RORB
        ROR     2,X
        ENDM
far_shift_start:
        far_shift_step
        far_shift_step
        far_shift_step
        far_shift_step
        far_shift_step
        far_shift_step
        far_shift_step
far_shifted:
        IFNE    far_shifted-far_shift_start-7*4
        ERROR   Far sprite shift entries must be four bytes
        ENDC
        TST     far_fast_blit
        BEQ     far_mask_row
        ORA     ,U
        ORB     1,U
        STD     ,U
        LDA     2,X
        ORA     2,U
        STA     2,U
        BRA     far_row_next
far_mask_row:
        STD     ,X
        PSHS    U
        LDB     far_col
far_blit_byte:
        CMPB    far_min_col
        BLT     far_byte_next
        CMPB    far_max_col
        BGT     far_row_done
        LDA     ,X
        CMPB    far_min_col
        BNE     far_blit_right
        ANDA    far_left_mask
far_blit_right:
        CMPB    far_max_col
        BNE     far_blit_write
        ANDA    far_right_mask
far_blit_write:
        ORA     ,U
        STA     ,U
far_byte_next:
        INCB
        LEAU    1,U
        LEAX    1,X
        CMPX    #far_bits+3
        BLO     far_blit_byte
far_row_done:
        PULS    U
far_row_next:
        PULS    X
        LEAU    FB_STRIDE,U
        INC     far_row+1
        LDD     far_row
        CMPD    far_end_row
        LBLO    far_blit_row
        RTS

far_edge:
        TFR     A,B
        ANDB    #7
        LSRA
        LSRA
        LSRA
        RTS

far_left_masks:
        FCB     $FF,$7F,$3F,$1F,$0F,$07,$03,$01
far_right_masks:
        FCB     $80,$C0,$E0,$F0,$F8,$FC,$FE,$FF
far_headings:
        FDB     16384,0,11585,11585,0,16384,-11585,11585
        FDB     -16384,0,-11585,-11585,0,-16384,11585,-11585

far_pool:
        FCB     5,SIDE_FRIENDLY,0
        FDB     -32*256,-16*256,109*256
        FCB     2,1,0
        FCB     3,SIDE_NEUTRAL,0
        FDB     31*256,17*256,108*256
        FCB     -2,-1,-2
        FCB     6,SIDE_NEUTRAL,0
        FDB     -11*256,27*256,96*256
        FCB     2,-1,-2
        FCB     1,SIDE_FRIENDLY,0
        FDB     23*256,-19*256,82*256
        FCB     -2,1,-1
        FCB     8,SIDE_NEUTRAL,STATION
        FDB     53*256,-6*256,117*256
        FCB     0,0,0
far_pool_end:
; Damage follows the ship across swaps. Zero selects the hull's default HP.
; The byte is addressed using the same record stride as far_pool.
far_hp:         ZMB     FAR_SLOTS*FAR_SIZE
far_centers:    ZMB     FAR_SLOTS*6
far_world:      ZMB     FAR_SLOTS*3
far_near:       FDB     0
far_depth:      FDB     0
far_near_id:    FCB     0
far_bind:       ZMB     10
far_swap_vel:   ZMB     3
far_swap_slot:  FDB     0
far_width:      FCB     0
far_angle:      FCB     0
far_fast_project: FCB   0
far_half:       FDB     0
far_left:       FDB     0
far_row:        FDB     0
far_end_row:    FDB     0
far_col:        FCB     0
far_shift_jump: FDB     0
far_fast_blit:  FCB     0
far_min_col:    FCB     0
far_max_col:    FCB     0
far_left_mask:  FCB     0
far_right_mask: FCB     0
far_bits:       ZMB     3
far_hull_data:
far_radii       EQU far_hull_data+2*HULL_COUNT
far_sprite_data EQU far_radii+8*16

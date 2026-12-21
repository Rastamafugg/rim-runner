; Step the rotating station, both hostile state machines, and the wraparound
; world positions before calculating any camera-space centers.
update_arena:
        LDU     #objects
        JSR     update_hostile
        LDU     #objects+OBJ_SIZE*2
        JSR     update_hostile
        LDD     #STATION_COS
        STD     <rot_cos
        LDD     #STATION_SIN
        STD     <rot_sin
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX+6
        LDY     #objects+OBJ_SIZE+OBJ_MATRIX+12
        JSR     rotate_rows
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPA    #STATION_REPAIR
        BNE     arena_done
        LDX     #objects+OBJ_SIZE+OBJ_MATRIX
        JMP     repair_basis
arena_done:
        RTS

update_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        LBNE    update_inactive
        LDD     <ship_pos
        SUBD    OBJ_POS,U
        STD     <ai_delta
        LDD     <ship_pos+2
        SUBD    OBJ_POS+2,U
        STD     <ai_delta+2
        LDD     <ship_pos+4
        SUBD    OBJ_POS+4,U
        STD     <ai_delta+4
        TST     OBJ_SWEEP,U
        BNE     hostile_peel
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue
        LDD     <ai_delta
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue
        LDD     <ai_delta+2
        ADDD    #24*256
        CMPD    #48*256
        BHI     hostile_pursue

        ; Hold a lateral departure course and the approach's depth sign
        ; through the pass, even after the player moves to the other side.
        LDA     #PEELING+HOSTILE
        STA     OBJ_FLAGS,U
        LDA     #36
        STA     OBJ_SWEEP,U
        LDD     #$0180
        TST     <ai_delta
        BMI     hostile_set_lateral
        LDD     #-$0180
hostile_set_lateral:
        STD     OBJ_VEL,U
        LDD     #$0040
        STD     OBJ_VEL+2,U
        LDD     #-$0140
        TST     OBJ_VEL+4,U
        BMI     hostile_set_depth
        LDD     #$0140
hostile_set_depth:
        STD     OBJ_VEL+4,U
hostile_peel:
        DEC     OBJ_SWEEP,U
        BNE     hostile_integrate
        LDA     #HOSTILE
        STA     OBJ_FLAGS,U
        BRA     hostile_integrate

hostile_pursue:
        ; Proportional world-space steering. Limit the desired velocity
        ; before easing one quarter of the way toward it each frame.
        LDX     #ai_delta
        LEAY    OBJ_VEL,U
        BSR     steer_axis
        BSR     steer_axis
        BSR     steer_axis
hostile_integrate:
        LDD     OBJ_POS,U
        ADDD    OBJ_VEL,U
        STD     OBJ_POS,U
        LDD     OBJ_POS+2,U
        ADDD    OBJ_VEL+2,U
        STD     OBJ_POS+2,U
        LDD     OBJ_POS+4,U
        ADDD    OBJ_VEL+4,U
        STD     OBJ_POS+4,U

        PSHS    U
        LDD     #COBRA_COS
        STD     <rot_cos
        LDD     #COBRA_SIN
        TST     OBJ_VEL,U
        BPL     hostile_bank
        LDD     #-COBRA_SIN
hostile_bank:
        STD     <rot_sin
        LEAX    OBJ_MATRIX,U
        LEAY    OBJ_MATRIX+12,U
        CMPU    #objects
        BEQ     hostile_rotate
        LEAY    OBJ_MATRIX+6,U
hostile_rotate:
        JSR     rotate_rows
        LDX     ,S
        LEAX    OBJ_MATRIX,X
        LDA     <flight_step
        ANDA    #REPAIR_MASK
        CMPX    #objects+OBJ_MATRIX
        BNE     hostile_viper_repair
        CMPA    #COBRA_REPAIR
        BRA     hostile_repair
hostile_viper_repair:
        CMPA    #VIPER_REPAIR
hostile_repair:
        BNE     hostile_done
        JSR     repair_basis
hostile_done:
        PULS    U,PC

steer_axis:
        LDD     ,X++
        JSR     shift_q4
        CMPD    #$0130
        BLE     steer_lower_limit
        LDD     #$0130
steer_lower_limit:
        CMPD    #-$0130
        BGE     steer_ease
        LDD     #-$0130
steer_ease:
        SUBD    ,Y
        ASRA
        RORB
        ASRA
        RORB
        ADDD    ,Y
        STD     ,Y++
        RTS

update_inactive:
        DEC     OBJ_RESPAWN,U
        BNE     inactive_done
        BITA    #EXPLODING
        BEQ     respawn_hostile
        LDA     #HOSTILE+RESPAWNING
        STA     OBJ_FLAGS,U
        LDA     #6
        STA     OBJ_RESPAWN,U
inactive_done:
        RTS

respawn_hostile:
        LDA     #HOSTILE
        STA     OBJ_FLAGS,U
        LDA     #2
        STA     OBJ_HP,U
        LDA     #24
        STA     OBJ_AI,U
        CLRA
        CLRB
        STD     OBJ_VEL,U
        STD     OBJ_VEL+2,U
        STD     OBJ_VEL+4,U
        STA     OBJ_SWEEP,U
        LDB     #9
        CMPU    #objects
        BEQ     respawn_flank
        LDB     #-9
respawn_flank:
        LDA     <flight_step
        ANDA    #$10
        BNE     respawn_right
        LDA     #-25
        BRA     respawn_position
respawn_right:
        LDA     #29
respawn_position:
        STD     <move_input
        LDA     #83
        STA     <move_input+2
        LDX     #transpose
        LDY     #move_input
respawn_axis MACRO
        JSR     dot3
        ASLB
        ROLA
        ADDD    <ship_pos+\1
        STD     OBJ_POS+\1,U
        LEAX    3,X
        ENDM
        respawn_axis 0
        respawn_axis 2
        respawn_axis 4
        RTS

; Select the nearest active hostile in the aiming window, independently of
; draw order. A cooldown expires in simulation frames, then waits for range.
update_combat:
        CLR     <target_lock
        LDD     #$7FFF
        STD     <lock_depth
        TST     <hit_flash
        BEQ     combat_enemy_timer
        DEC     <hit_flash
combat_enemy_timer:
        TST     <enemy_flash
        BEQ     combat_recharge
        DEC     <enemy_flash
combat_recharge:
        LDA     <flight_step
        BITA    #7
        BNE     combat_targets
        LDA     <shield_fwd
        CMPA    #SHIELD_MAX
        BHS     recharge_aft
        INC     <shield_fwd
recharge_aft:
        LDA     <shield_aft
        CMPA    #SHIELD_MAX
        BHS     combat_targets
        INC     <shield_aft
combat_targets:
        LDU     #objects
        LDX     #object_centers
        BSR     combat_hostile
        TST     <hull_breach
        LBNE    combat_done
        LDU     #objects+OBJ_SIZE*2
        LDX     #object_centers+12
        BRA     combat_hostile

combat_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        LBNE    combat_done
        BSR     combat_lock
        BRA     combat_range

; The center pointer survives projection so its original Q4 depth is kept.
combat_lock:
        PSHS    X
        LDD     4,X
        CMPD    #NEAR_Z*16
        BLE     combat_lock_done
        CMPD    <lock_depth
        BGE     combat_lock_done
        JSR     load_project_center
        JSR     project_point
        BCS     combat_lock_done
        LDD     <project_xy
        SUBD    #CX-10
        CMPD    #20
        BHI     combat_lock_done
        LDD     <project_xy+2
        SUBD    #CY-10
        CMPD    #20
        BHI     combat_lock_done
        LDX     ,S
        LDD     4,X
        STD     <lock_depth
        STU     <lock_ptr
        LDA     #1
        STA     <target_lock
combat_lock_done:
        PULS    X,PC
combat_range:
        TST     OBJ_AI,U
        BEQ     combat_engage
        DEC     OBJ_AI,U
        LBNE    combat_done
combat_engage:
        LDD     4,X
        ADDD    #76*16
        CMPD    #152*16
        BHI     combat_done
        LDD     ,X
        ADDD    #49*16
        CMPD    #98*16
        BHI     combat_done
        LDD     2,X
        ADDD    #38*16
        CMPD    #76*16
        BHI     combat_done
        LDA     #24
        CMPU    #objects
        BEQ     combat_cooldown
        LDA     #29
combat_cooldown:
        STA     OBJ_AI,U
        LDA     #3
        STA     <enemy_flash
        LDX     #shield_fwd
        CLR     <enemy_side
        CMPU    #objects
        BNE     combat_viper_side
        TST     object_centers+4
        BRA     combat_shield_side
combat_viper_side:
        TST     object_centers+16
combat_shield_side:
        BPL     combat_damage
        LEAX    1,X
        DEC     <enemy_side
combat_damage:
        LDA     ,X
        BEQ     combat_breach
        SUBA    #8
        BCC     combat_store_shield
        CLRA
combat_store_shield:
        STA     ,X
        JMP     shield_sound
combat_breach:
        LDA     #12
        STA     <hull_breach
        CLR     <laser_timer
        CLR     <target_lock
        JMP     explosion_sound
combat_done:
        RTS

laser_fire:
        TST     <target_lock
        BEQ     laser_miss
        LDX     <lock_ptr
        LDA     #3
        STA     <hit_flash
        DEC     OBJ_HP,X
        BNE     laser_hit
        LDA     #HOSTILE+EXPLODING
        STA     OBJ_FLAGS,X
        LDA     #EXPL_FRAMES
        STA     OBJ_RESPAWN,X
        LDD     <kills
        ADDD    #1
        STD     <kills
        CLR     <target_lock
        LDD     #$7FFF
        STD     <lock_depth
        LDU     #objects+OBJ_SIZE*2
        CMPX    #objects
        BEQ     laser_other_hostile
        LDU     #objects
laser_other_hostile:
        LDA     OBJ_FLAGS,U
        BITA    #EXPLODING+RESPAWNING
        BNE     laser_kill_sound
        LDX     #object_centers
        CMPU    #objects
        BEQ     laser_other_center
        LEAX    12,X
laser_other_center:
        JSR     combat_lock
laser_kill_sound:
        JMP     explosion_sound
laser_hit:
        JMP     hit_sound
laser_miss:
        JMP     laser_sound

render_combat_flash:
        TST     <hull_breach
        BNE     render_breach
        TST     <enemy_flash
        BEQ     render_hit_flash
        LDD     #24*256+14
        LDX     #118*256+67
        TST     <enemy_side
        BEQ     incoming_bolt
        LDD     #228*256+132
        LDX     #138*256+84
incoming_bolt:
        STD     <draw_x1
        STX     <draw_x2
        JSR     draw_line
render_hit_flash:
        TST     <hit_flash
        BEQ     combat_flash_done
        LDD     #(CX-4)*256+(CY-4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY+4)
        STD     <draw_x2
        JSR     draw_line
        LDD     #(CX-4)*256+(CY+4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY-4)
        STD     <draw_x2
        JMP     draw_line
render_breach:
        LDD     #26*256+18
        STD     <draw_x1
        LDD     #229*256+125
        STD     <draw_x2
        JSR     draw_line
        LDD     #229*256+18
        STD     <draw_x1
        LDD     #26*256+125
        STD     <draw_x2
        JMP     draw_line
combat_flash_done:
        RTS

; A fixed world-space burst. Each streak's head and tail move at the same
; rate, with a six-frame lag at the tail. Both use the normal edge pipeline.
render_explosion:
        LDD     4,X
        CMPD    #(NEAR_Z-30)*16
        BLT     combat_flash_done
        JSR     load_project_center
        LDD     <project_vec
        STD     <spark_origin
        LDD     <project_vec+2
        STD     <spark_origin+2
        LDD     <project_vec+4
        STD     <spark_origin+4
        LDA     #EXPL_FRAMES+2
        SUBA    OBJ_RESPAWN,Y
        STA     <spark_age
        LDX     #spark_directions
        STX     <spark_ptr
explosion_streak:
        LDY     <spark_ptr
        LDX     #camera_matrix_q7
        LDU     #spark_direction
explosion_axis:
        JSR     dot3
        STD     ,U++
        LEAX    3,X
        CMPU    #spark_direction+6
        BLO     explosion_axis
        LDA     <spark_age
        BSR     spark_endpoint
        LDU     #spark_head
        JSR     store_vertex
        LDA     <spark_age
        SUBA    #6
        BCC     explosion_tail
        CLRA
explosion_tail:
        BSR     spark_endpoint
        LDU     #spark_tail
        JSR     store_vertex
        LDY     #spark_head
        LDU     #spark_tail
        JSR     draw_projected_edge
        LDX     <spark_ptr
        LEAX    3,X
        STX     <spark_ptr
        CMPX    #spark_directions_end
        BLO     explosion_streak
        RTS

spark_endpoint:
        STA     <mul_hi
        LDX     #spark_origin
        LDY     #spark_direction
        LDU     #project_vec
spark_axis:
        LDD     ,Y++
        JSR     mul_word_u8
        ADDD    ,X++
        STD     ,U++
        CMPX    #spark_origin+6
        BLO     spark_axis
        RTS

spark_directions:
        FCB -38,-35,-17,31,-36,21,-41,35,14,34,39,-20
        FCB 0,55,10,4,-55,-15,-49,1,22,50,6,17
        FCB -24,-11,46,20,15,-48
spark_directions_end:

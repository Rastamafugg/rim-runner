render_combat_flash:
        TST     <hull_breach
        BNE     render_breach
        LDA     <shield_flash
        BEQ     render_hit_flash
        BMI     render_aft_impact
        LDD     #116*256+3
        LDX     #140*256+3
        BRA     render_shield_impact
render_aft_impact:
        LDD     #116*256+(VIEW_H-4)
        LDX     #140*256+(VIEW_H-4)
render_shield_impact:
        STD     <draw_x1
        STX     <draw_x2
        JSR     clip_packed_line
render_hit_flash:
        TST     <hit_flash
        BEQ     combat_flash_done
        LDD     #(CX-4)*256+(CY-4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY+4)
        STD     <draw_x2
        JSR     clip_packed_line
        LDD     #(CX-4)*256+(CY+4)
        STD     <draw_x1
        LDD     #(CX+4)*256+(CY-4)
        STD     <draw_x2
        JMP     clip_packed_line
render_breach:
        LDD     #26*256+18
        STD     <draw_x1
        LDD     #229*256+125
        STD     <draw_x2
        JSR     clip_packed_line
        LDD     #229*256+18
        STD     <draw_x1
        LDD     #26*256+125
        STD     <draw_x2
        JMP     clip_packed_line
combat_flash_done:
        RTS

; A fixed world-space burst. Each streak's head and tail move at the same
; rate, with a six-frame lag at the tail. Both use the normal edge pipeline.
render_explosion:
        IF TARGET_COCO3
        LDA     #COLOR_WHITE
        STA     <draw_color
        ENDC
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

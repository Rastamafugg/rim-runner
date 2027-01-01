; The directory extension points to the full pack. Earlier disks use track 3.
; Legacy disks omit the extension and still bind their original 11 hulls.
rrm3_disk_read:
        LDA     #HULL_COUNT
        STA     disk_pack_count
        LDD     DISK_DIRECTORY+16
        CMPD    #$5252
        BNE     rrm3_read_legacy
        LDD     DISK_DIRECTORY+18
        CMPD    #$4D33
        BNE     rrm3_read_legacy
        LDD     DISK_DIRECTORY+20
        CMPD    #$0301
        BEQ     rrm3_read_size
        CMPD    #$0501
        BNE     rrm3_read_legacy
rrm3_read_size:
        LDD     DISK_DIRECTORY+23
        CMPD    #8+6*HULL_COUNT_RRM3+1
        BLO     rrm3_read_legacy
        CMPD    #RRM3_PACK_END-OVERLAY_BASE
        BHI     rrm3_read_legacy
        SUBD    #1
        INCA
        CMPA    DISK_DIRECTORY+22
        BNE     rrm3_read_legacy
        STA     disk_mesh_left
        LDD     DISK_DIRECTORY+23
        STD     disk_mesh_size
        LDD     DISK_DIRECTORY+25
        STD     disk_mesh_sum
        LDD     DISK_DIRECTORY+20
        LDX     #OVERLAY_BASE
        JSR     dock_rrm3_read_run
        BCS     rrm3_read_legacy
        LDA     #HULL_COUNT_RRM3
        STA     disk_pack_count
        JSR     disk_validate_meshes
        BCS     rrm3_read_legacy
        RTS
rrm3_read_legacy:
        LDA     #HULL_COUNT
        STA     disk_pack_count
        CLR     disk_part_left
        ORCC    #1
        RTS

; U is the start of the record. Reuse the ordinary geometry validator with
; the next part offset (or the descriptor start) as its exclusive end.
rrm3_validate_parts:
        TST     disk_detail_format
        LBEQ    disk_mesh_bad_row
        STU     disk_record
        LEAX    -HULL_EXT_SIZE,X
        STX     disk_record_end
        STU     disk_part_row
        LDX     disk_mesh_row
        LDA     1,X
        STA     disk_part_left
        LDB     #PART_HEADER
        MUL
        LEAU    D,U
        CMPU    disk_record_end
        LBHS    disk_mesh_bad_row
        CLR     disk_part_spin
rrm3_validate_part:
        LDX     disk_part_row
        LDA     3,X
        BEQ     rrm3_part_offset
        LDB     disk_part_spin
        BEQ     rrm3_first_rotor
        CMPA    disk_part_spin
        LBNE    disk_mesh_bad_row
rrm3_first_rotor:
        STA     disk_part_spin
rrm3_part_offset:
        LDD     4,X
        ADDD    disk_record
        PSHS    U
        CMPD    ,S++
        LBNE    disk_mesh_bad_row
        LEAX    PART_HEADER,X
        STX     disk_part_row
        LDA     disk_part_left
        CMPA    #1
        BEQ     rrm3_part_last
        LDD     4,X
        ADDD    disk_record
        TFR     D,X
        CMPX    disk_record_end
        LBHS    disk_mesh_bad_row
        BRA     rrm3_part_end
rrm3_part_last:
        LDX     disk_record_end
rrm3_part_end:
        LEAY    4,U            ; V,F,E and detail count at minimum
        PSHS    X
        CMPY    ,S++
        LBHI    disk_mesh_bad_row
        STX     disk_transfer_buffer
        JMP     disk_validate_geometry
rrm3_validate_next_part:
        DEC     disk_part_left
        BNE     rrm3_validate_part
        JMP     disk_validate_hull_fields

; U points to the object. Return carry set and X pointing to its directory
; row when its geometry is a part table.
rrm3_object_row:
        LDA     disk_pack_count
        CMPA    #HULL_COUNT_RRM3
        BNE     rrm3_row_missing
        LDD     ,U
        SUBD    #OVERLAY_BASE
        LDX     #MESH_TABLE+6*HULL_COUNT
rrm3_find_row:
        CMPD    2,X
        BEQ     rrm3_row_found
        LEAX    6,X
        CMPX    #MESH_TABLE+6*HULL_COUNT_RRM3
        BLO     rrm3_find_row
rrm3_row_missing:
        ANDCC   #$FE
        RTS
rrm3_row_found:
        ORCC    #1
        RTS

; A is the index of arena object U. Preserve U.
arena_slot_index:
        LDX     #objects
        CLRA
arena_slot_index_next:
        PSHS    X
        CMPU    ,S++
        BEQ     arena_slot_index_done
        INCA
        LEAX    OBJ_SIZE,X
        BRA     arena_slot_index_next
arena_slot_index_done:
        RTS

rrm3_step_spin:
        BSR     rrm3_object_row
        BCC     rrm3_step_done
        LDB     1,X
        PSHS    B
        LDX     ,U
rrm3_find_rotor:
        LDB     3,X
        BNE     rrm3_step_rotor
        LEAX    PART_HEADER,X
        DEC     ,S
        BNE     rrm3_find_rotor
        LEAS    1,S
        BRA     rrm3_step_compound
rrm3_step_rotor:
        STB     ,S
        BSR     arena_slot_index
        ASLA
        LDX     #OBJ_SPIN
        LEAX    A,X
        PULS    B
        SEX
        ASLB
        ROLA
        ADDD    ,X
        STD     ,X
rrm3_step_compound:
        ORCC    #1
rrm3_step_done:
        RTS

rrm3_render:
        LDA     1,X
        LDB     #PART_HEADER
        MUL
        LDX     <mesh_ptr
        STX     part_base
        LEAX    D,X
        STX     part_table_end
        LDX     <center_ptr
        STX     part_whole_center
        LEAX    OBJ_MATRIX,U
        STX     <model_basis
        LDY     #part_parent
        JSR     transpose_words
        JSR     formation_compose
        LDX     #combined_matrix
        LDY     #part_parent_cam
        LDB     #MAT_SIZE
        JSR     copy_bytes
        JSR     rrm3_cache_key

        LDX     #part_depths
        STX     part_depth_end
        LDX     part_base
rrm3_sort_part:
        STX     part_entry
        LDA     ,X
        ORA     2,X
        ORA     1,X
        BEQ     rrm3_depth_parent
        LBSR    rrm3_offset_words
        LDX     #part_parent_cam+12
        LDY     #part_offset
        JSR     dot_q14
        LDX     part_whole_center
        ADDD    4,X
        BRA     rrm3_sort_depth
rrm3_depth_parent:
        LDX     part_whole_center
        LDD     4,X
rrm3_sort_depth:
        LDY     part_depth_end
        LEAX    4,Y
        STX     part_depth_end
rrm3_insert_part:
        CMPY    #part_depths
        BEQ     rrm3_insert_here
        CMPD    -4,Y
        BLE     rrm3_insert_here
        LDX     -4,Y
        STX     ,Y
        LDX     -2,Y
        STX     2,Y
        LEAY    -4,Y
        BRA     rrm3_insert_part
rrm3_insert_here:
        STD     ,Y
        LDX     part_entry
        STX     2,Y
        LEAX    PART_HEADER,X
        CMPX    part_table_end
        BLO     rrm3_sort_part

        LDY     #part_depths
rrm3_draw_part:
        LDX     2,Y
        STX     part_entry
        LEAY    4,Y
        STY     part_next
        LDD     4,X
        ADDD    part_base
        STD     <mesh_ptr
        TST     3,X
        BNE     rrm3_build_part
        JSR     rrm3_cache_part
        BCS     rrm3_advance_part
        LDX     part_entry
rrm3_build_part:
        LDA     ,X
        ORA     1,X
        ORA     2,X
        BEQ     rrm3_center_ready
        BSR     rrm3_offset_words
        LDX     #part_parent_cam
        LDY     #part_offset
        LDU     #part_center
        JSR     transform_q4_words
        LDX     part_whole_center
        LDD     ,U
        ADDD    ,X
        STD     ,U
        LDD     2,U
        ADDD    2,X
        STD     2,U
        LDD     4,U
        ADDD    4,X
        STD     4,U
        TFR     U,X
        BRA     rrm3_draw_center
rrm3_center_ready:
        LDX     part_whole_center
rrm3_draw_center:
        STX     <center_ptr
        CLR     frustum_inside
        JSR     render_part_bounds
        LDD     #0
        STD     part_capture
rrm3_advance_part:
        LDY     part_next
        CMPY    part_depth_end
        BLO     rrm3_draw_part
        RTS

rrm3_offset_words:
        LDX     part_entry
        LDY     #part_offset
rrm3_offset_axis:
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
        CMPY    #part_offset+6
        BLO     rrm3_offset_axis
        RTS

rrm3_mesh_basis:
        LDA     <object_index
        LDB     #6
        MUL
        LDX     #object_relative
        ABX
        LDY     part_entry
        LDA     ,Y
        ORA     1,Y
        ORA     2,Y
        BNE     rrm3_relative_offset
        TFR     X,Y
        BRA     rrm3_model_basis
rrm3_relative_offset:
        PSHS    X
        LDX     #part_parent
        LDY     #part_offset
        LDU     #part_relative
        JSR     transform_q4_words
        PULS    X
        LDD     ,U
        ADDD    ,X
        STD     ,U
        LDD     2,U
        ADDD    2,X
        STD     2,U
        LDD     4,U
        ADDD    4,X
        STD     4,U
        LDY     #part_relative
rrm3_model_basis:
        PSHS    Y
        LDX     <object_ptr
        LEAX    OBJ_MATRIX,X
        STX     <model_basis
        LDX     part_entry
        TST     3,X
        BEQ     rrm3_basis_ready
        LDX     <model_basis
        LDY     #part_basis
        LDB     #MAT_SIZE
        JSR     copy_bytes
        JSR     rrm3_rotation
        LDX     #part_basis
        STX     <model_basis
        LEAY    6,X
        JSR     rotate_rows
rrm3_basis_ready:
        PULS    Y
        LDX     <model_basis
        LDU     #world_camera
        JMP     mesh_eye_transform

rrm3_mesh_camera:
        LDX     part_entry
        TST     3,X
        BNE     rrm3_compose_rotor
        LDX     #part_parent_cam
        LDY     #combined_matrix
        LDB     #MAT_SIZE
        JSR     copy_bytes
        JMP     compose_done
rrm3_compose_rotor:
        ; Apply the same local roll to the cached parent camera columns.
        LDX     #part_parent_cam
        LDY     #part_basis
        JSR     transpose_words
        JSR     rrm3_rotation
        LDX     #part_basis
        LEAY    6,X
        JSR     rotate_rows
        LDX     #part_basis
        LDY     #combined_matrix
        JSR     transpose_words
        JMP     compose_done

rrm3_rotation:
        LDA     <object_index
        ASLA
        LDX     #OBJ_SPIN
        LDA     A,X
        PSHS    A
        NEGA                    ; world-to-local basis for positive local roll
        BSR     rrm3_sine
        STD     <rot_sin
        PULS    A
        ADDA    #64
rrm3_sine:
        PSHS    A
        ANDA    #63
        LDB     ,S
        BITB    #64
        BEQ     rrm3_sine_index
        NEGA
        ADDA    #64
rrm3_sine_index:
        LSLA
        LDX     #rrm3_quarter_sine
        ; Index 128 requires unsigned ABX.
        TFR     A,B
        ABX
        LDD     ,X
        TST     ,S+
        LBMI    negate_word
        RTS

rrm3_quarter_sine:
        FDB 0,402,804,1205,1606,2006,2404,2801,3196,3590,3981,4370,4756,5139,5520,5897
        FDB 6270,6639,7005,7366,7723,8076,8423,8765,9102,9434,9760,10080,10394,10702,11003,11297
        FDB 11585,11866,12140,12406,12665,12916,13160,13395,13623,13842,14053,14256,14449,14635,14811,14978
        FDB 15137,15286,15426,15557,15679,15791,15893,15986,16069,16143,16207,16261,16305,16340,16364,16379
        FDB 16384

; Cache the clipped line endpoints of stationary parts while the parent,
; viewport and relative camera pose agree. Lines still draw in depth order.
rrm3_cache_addrs:
        FDB PART_CACHE_0,PART_CACHE_1,PART_CACHE_2

rrm3_cache_key:
        LDX     #rrm3_cache_addrs
        LDA     <object_index
        ASLA
        LDU     A,X
        STU     part_cache
        LDX     #part_parent_cam
        LDY     #part_cache_key
        LDB     #MAT_SIZE
        JSR     copy_bytes
        LDX     part_whole_center
        LDB     #6
        JSR     copy_bytes
        LDD     part_base
        STD     ,Y++
        LDD     <view_left
        STD     ,Y++
        LDD     <view_top
        STD     ,Y
        LDX     #part_cache_key
        LEAY    1,U
        CLR     part_cache_hit
        TST     ,U
        BEQ     rrm3_cache_replace
rrm3_cache_compare:
        LDD     ,X++
        CMPD    ,Y++
        BNE     rrm3_cache_replace
        CMPX    #part_cache_key+PART_KEY_SIZE
        BLO     rrm3_cache_compare
        INC     part_cache_hit
        RTS
rrm3_cache_replace:
        LDX     #part_cache_key
        LEAY    1,U
        LDB     #PART_KEY_SIZE
        JSR     copy_bytes
        LDA     #1
        STA     ,U
        RTS

rrm3_cache_part:
        TFR     X,D
        SUBD    part_base
        CLRA
        ; Every table entry has a separate 256-byte clipped-line list.
rrm3_cache_part_index:
        INCA
        SUBB    #PART_HEADER
        BCC     rrm3_cache_part_index
        CLRB
        ADDD    part_cache
        TFR     D,X
        TST     part_cache_hit
        BNE     rrm3_cache_draw
        CLR     ,X
        LEAX    1,X
        STX     part_capture
        ANDCC   #$FE
        RTS
rrm3_cache_draw:
        LDB     ,X+
        BEQ     rrm3_cache_drawn
        CMPB    #$FF
        BEQ     rrm3_cache_marker
        PSHS    B
rrm3_cache_line:
        LDD     ,X++
        STD     <draw_x1
        LDD     ,X++
        STD     <draw_x2
        PSHS    X
        JSR     draw_line
        PULS    X
        DEC     ,S
        BNE     rrm3_cache_line
        LEAS    1,S
rrm3_cache_drawn:
        ORCC    #1
        RTS
rrm3_cache_marker:
        ANDCC   #$FE
        RTS

; Hull markers use direct pixel plots rather than draw_line.
rrm3_uncached_marker:
        PSHS    D
        LDD     part_capture
        BEQ     rrm3_marker_done
        CLRB
        TFR     D,X
        LDA     #$FF
        STA     ,X
        CLR     part_capture
        CLR     part_capture+1
rrm3_marker_done:
        PULS    D,PC

rrm3_capture_line:
        LDX     part_capture
        BEQ     rrm3_capture_done
        ; At most 62 lines are emitted by a validated convex mesh.
        LDD     <draw_x1
        STD     ,X++
        LDD     <draw_x2
        STD     ,X++
        STX     part_capture
        CLRB
        ; The count lives at the beginning of the current 256-byte list.
        LDA     part_capture
        TFR     D,X
        INC     ,X
rrm3_capture_done:
        RTS

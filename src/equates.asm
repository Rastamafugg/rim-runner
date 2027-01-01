        SETDP $02
PIA0_A          EQU $FF00
PIA0_CA         EQU $FF01
PIA0_B          EQU $FF02
PIA0_CB         EQU $FF03
PIA1_A          EQU $FF20
PIA1_CA         EQU $FF21
PIA1_B          EQU $FF22
PIA1_CB         EQU $FF23
SAM_V0_CLR      EQU $FFC0
SAM_V1_SET      EQU $FFC3
SAM_V2_SET      EQU $FFC5
SAM_F0_CLR      EQU $FFC6
SAM_F1_CLR      EQU $FFC8
SAM_F2_CLR      EQU $FFCA
SAM_F2_SET      EQU $FFCB
SAM_F3_CLR      EQU $FFCC
SAM_F3_SET      EQU $FFCD
SAM_F4_CLR      EQU $FFCE
SAM_F4_SET      EQU $FFCF
SAM_F5_CLR      EQU $FFD0
SAM_F6_CLR      EQU $FFD2
IRQ_HOOK        EQU $010C
NMI_HOOK        EQU $0109
STACK_TOP       EQU $0200
VDG_MODE        EQU $F8

        IF TARGET_COCO3
; Page IDs are GIME vertical offsets (physical byte address divided by 8).
; On 128 KiB these blocks alias $00-$03, away from game RAM at $08-$0B.
FB0             EQU $C000       ; physical blocks $30-$31
FB1             EQU $C800       ; physical blocks $32-$33
FB_WINDOW       EQU $8000
FB_STRIDE       EQU 64
COLOR_CYAN      EQU $55
COLOR_ORANGE    EQU $AA
COLOR_WHITE     EQU $FF
        ELSE
FB0             EQU $1000
FB1             EQU $2800
FB_STRIDE       EQU 32
        ENDC
HUD_BYTE_SCALE  EQU FB_STRIDE/32
FB_H            EQU 192
FB_SIZE         EQU FB_H*FB_STRIDE
VIEW_H          EQU 144
VIEW_SIZE       EQU VIEW_H*FB_STRIDE
CX              EQU 128
CY              EQU 72
NEAR_Z          EQU 12
N_STARS         EQU 20
N_OBJECTS       EQU 3
MAT_SIZE        EQU 18          ; nine signed Q1.14 words
OBJ_MATRIX      EQU 2           ; world to local: right, up, forward rows
OBJ_POS         EQU OBJ_MATRIX+MAT_SIZE
OBJ_VEL         EQU OBJ_POS+6
OBJ_FLAGS       EQU OBJ_VEL+6
OBJ_HP          EQU OBJ_FLAGS+1
OBJ_AI          EQU OBJ_HP+1   ; shot cooldown
OBJ_RESPAWN     EQU OBJ_AI+1
OBJ_SWEEP       EQU OBJ_RESPAWN+1
OBJ_HULL        EQU OBJ_SWEEP+1
OBJ_ESCAPE      EQU OBJ_HULL+2 ; fixed world-space departure direction
OBJ_MUZZLE      EQU OBJ_ESCAPE+3 ; gun-port flash frames remaining
OBJ_SIDE        EQU OBJ_MUZZLE+1
OBJ_AI_ROLE     EQU OBJ_SIDE+1
OBJ_SIZE        EQU OBJ_AI_ROLE+1
STATION         EQU 1
HOSTILE         EQU 2
EXPLODING       EQU 4
RESPAWNING      EQU 8
PEELING         EQU 16
POSSESSED       EQU 32
EMPTY           EQU 64
INACTIVE        EQU EXPLODING+RESPAWNING+POSSESSED+EMPTY
SIDE_NEUTRAL    EQU 0
SIDE_FRIENDLY   EQU 1
SIDE_HOSTILE    EQU 2
ROLE_STATION    EQU 0
ROLE_COMBAT     EQU 1
ROLE_ESCORT     EQU 2
ROLE_STATIC     EQU 3
ROLE_WAYPOINT   EQU 4
VERT_SIZE       EQU 11
VERT_STATUS     EQU 4
VERT_CAM        EQU 5
SHIELD_MAX      EQU 32
EXPL_FRAMES     EQU 18
Q14_ONE         EQU 16384
CAMERA_COS      EQU 16352       ; round(sqrt(1-(8/128)^2) * Q14_ONE)
CAMERA_SIN      EQU 1024        ; (8/128) * Q14_ONE
MAX_TURN_RATE   EQU 8
TURN_RAMP_MASK  EQU 1          ; one rate step per two held frames
TURN_DAMP_MASK  EQU 3          ; one rate step per four released frames
STATION_ROLL_RATE EQU 2
STATION_ROLL_COS EQU 16382
STATION_ROLL_SIN EQU 256
DOCK_FACE_Z     EQU 11          ; Coriolis slot dimensions in world units
DOCK_HALF_WIDTH EQU 10
DOCK_HALF_HEIGHT EQU 4
DOCK_RANGE      EQU 8           ; mouth extends this far beyond DOCK_FACE_Z
DOCK_INNER_Z    EQU DOCK_FACE_Z-1
DOCK_SPEED_MAX  EQU 8
DOCK_ALIGN_COS  EQU 15137       ; cos(1/16 revolution) in Q1.14
DOCK_RETRY_Z    EQU 48
DOCK_FLASH_STEPS EQU 12
BOLT_COUNT      EQU 3
BOLT_VEL        EQU 6           ; position and velocity are wrapping Q8.8
BOLT_TTL        EQU 12
BOLT_SIDE       EQU 13
BOLT_SIZE       EQU 14
BOLT_LIFE       EQU 24
ENERGY_MAX      EQU 32
REPAIR_MASK     EQU 7
CAMERA_REPAIR   EQU 2
COBRA_REPAIR    EQU 0
STATION_REPAIR  EQU 4
VIPER_REPAIR    EQU 6

PITCH_UP        EQU 1
PITCH_DOWN      EQU 2
ROLL_LEFT       EQU 4
ROLL_RIGHT      EQU 8
THROTTLE_UP     EQU 16
THROTTLE_DOWN   EQU 32
FIRE            EQU 64
YAW_LEFT        EQU 1
YAW_RIGHT       EQU 2
SLIDE_LEFT      EQU 4
SLIDE_RIGHT     EQU 8
SLIDE_UP        EQU 16
SLIDE_DOWN      EQU 32
DISK_SAVE_KEY   EQU 64
DISK_LOAD_KEY   EQU 128

dp_start        EQU $0200
jiffy_tick      EQU dp_start
frame_count     EQU jiffy_tick+2
front_buf       EQU frame_count+2
back_buf        EQU front_buf+2
swap_req        EQU back_buf+2
keys            EQU swap_req+1
keys_extra      EQU keys+1
throttle        EQU keys_extra+1
flight_step     EQU throttle+1
laser_energy    EQU flight_step+1
laser_timer     EQU laser_energy+1
target_lock     EQU laser_timer+1
loop_ptr        EQU target_lock+1
loop_count      EQU loop_ptr+2

draw_x1         EQU loop_count+1
draw_y1         EQU draw_x1+1
draw_x2         EQU draw_y1+1
draw_y2         EQU draw_x2+1
draw_mask       EQU draw_y2+1
line_dx         EQU draw_mask+1
line_dy         EQU line_dx+1
line_rows       EQU line_dy+2  ; signed row stride, with one byte reserved above
line_count      EQU line_rows+1
view_left       EQU line_count+1
view_right      EQU view_left+1
view_top        EQU view_right+1
view_bottom     EQU view_top+1
clip_p0         EQU view_bottom+1  ; x0,y0,x1,y1 signed words
clip_p1         EQU clip_p0+4
clip_code       EQU clip_p1+4
clip_bound      EQU clip_code+1
clip_dist       EQU clip_bound+2
clip_span       EQU clip_dist+2
clip_mag        EQU clip_span+2
clip_neg        EQU clip_mag+2
clip_product    EQU clip_neg+1  ; four bytes
clip_addend     EQU clip_product+4
clip_count      EQU clip_addend+4
native_math     EQU clip_addend ; nonzero only on a detected CoCo 3 HD6309
undo_ptr        EQU $0AA8
undo_overflow   EQU line_dy+1   ; zero only while recording
undo_erase      EQU line_count ; row-clear counter is zero between clears
cockpit_capture EQU $0AA6
camera_identity EQU $0AA7
undo_replay     EQU $0AA0
view_size_mode  EQU undo_replay+2
ram_32k         EQU view_size_mode+1
frustum_inside  EQU ram_32k+1
UNDO_MAX        EQU 36
UNDO_PTS        EQU 48
        IF TARGET_COCO3
draw_color      EQU line_count ; repeated 2-bit color, zero during undo replay
UNDO_BASE       EQU $1800
        ELSE
UNDO_BASE       EQU $5200 ; after all 17 permitted overlay sectors
        ENDC
UNDO_POINTS     EQU 2+4*UNDO_MAX
VIEW_KEY        EQU 64

vertex_sum      EQU clip_count+1 ; signed 24-bit vertex dot product
dot_sum         EQU vertex_sum+3
mul_hi          EQU dot_sum+2
mul_lo          EQU mul_hi+1
math_iter       EQU mul_lo+1
rot_sin         EQU math_iter+1
rot_cos         EQU rot_sin+2
rot_x           EQU rot_cos+2   ; first output until both inputs are consumed
q14_factor      EQU rot_x+2
wide_product    EQU q14_factor+2
wide_sum        EQU wide_product+4
norm_factor     EQU wide_sum+4
norm_row        EQU norm_factor+2
project_partial EQU norm_row+2
project_vec     EQU project_partial+2 ; three signed Q5 words
project_xy      EQU project_vec+6 ; two signed words
move_input      EQU project_xy+4  ; local velocity xyz
ship_pos        EQU move_input+3  ; three wrapping 8.8 words
object_ptr      EQU ship_pos+6
mesh_ptr        EQU object_ptr+2
vertex_ptr      EQU mesh_ptr+2
model_basis     EQU vertex_ptr+2
vertex_count    EQU model_basis+2
face_count      EQU vertex_count+1
edge_count      EQU face_count+1
edge_ptr        EQU edge_count+1
object_index    EQU edge_ptr+2
center_ptr      EQU object_index+1
plane_dot       EQU center_ptr+2
world_camera    EQU plane_dot+2   ; 3 signed words
hud_value       EQU world_camera+6
star_origin     EQU hud_value+1       ; rounded ship position
star_fraction   EQU star_origin+3     ; signed Q8.8 residual bytes
star_relative   EQU star_fraction+3
star_correction EQU star_relative+3   ; three signed Q7 corrections
camera_dirty    EQU star_correction+6  ; bit 7: Q7 stale, bit 0: Q14 needs repair
mul_scratch     EQU camera_dirty+1     ; signed high byte, low partial carry
project_recip   EQU mul_scratch+2
word_input      EQU project_recip+2
kills           EQU word_input+2       ; 16-bit tally, preserved through breach
shield_fwd      EQU kills+2
shield_aft      EQU shield_fwd+1
hit_flash       EQU shield_aft+1
shield_flash    EQU hit_flash+1       ; signed: forward positive, aft negative
hull_breach     EQU shield_flash+1
lock_ptr        EQU hull_breach+1
lock_depth      EQU lock_ptr+2
scanner_contacts EQU lock_depth+2
near_fraction   EQU scanner_contacts+1
near_clip_count EQU near_fraction+1   ; intersections emitted this frame
ai_delta        EQU near_clip_count+1 ; three wrapping Q8.8 deltas
spark_age       EQU ai_delta+6
spark_ptr       EQU spark_age+1
spark_origin    EQU spark_ptr+2       ; Q5 camera-space explosion origin
spark_direction EQU spark_origin+6
spark_head      EQU spark_direction+6
spark_tail      EQU spark_head+VERT_SIZE
ship_vel        EQU spark_tail+VERT_SIZE
aim_yaw         EQU ship_vel+6
aim_pitch       EQU aim_yaw+2
aim_forward     EQU aim_pitch+2
bank_target     EQU aim_forward+2
bolt_ptr        EQU bank_target+2
bolt_vector     EQU bolt_ptr+2        ; three Q4 words
bolt_span       EQU bolt_vector+6
circle_center   EQU bolt_span+2       ; two signed screen words
circle_radius   EQU circle_center+4  ; unsigned byte
circle_x        EQU circle_radius+1
circle_y        EQU circle_x+1
circle_error    EQU circle_y+1
circle_dx       EQU circle_error+2
circle_clipped  EQU circle_dx+1
plane_dot_hi    EQU circle_clipped+1  ; high byte of signed 24-bit face sum
lod_level       EQU plane_dot_hi+1
easy_mode       EQU lod_level+1
roll_rate       EQU easy_mode+1
pitch_rate      EQU roll_rate+1
view_limit      EQU pitch_rate+1 ; zero high byte for 16-bit coordinate checks
view_h          EQU view_limit+1
view_cy         EQU view_h+1
dp_end          EQU view_cy+1

CPU_6309        EQU 1
MACHINE_COCO3   EQU 2
CLOCK_FAST      EQU 4
LOD_KEY         EQU 1
IMPULSE_KEY     EQU 2
EASY_MODE_KEY   EQU 4
FINE_ROLL_KEY   EQU 8
GOD_KEY         EQU 16
SELECT_KEY      EQU 32

; Register code $C reads as ones on a 6809, and as zero on a 6309.
; The 6309 instruction is reached only after a valid 6809 TFR probe.
platform_detect_6309 MACRO
        FCB     $1F,$C8         ; TFR 0,A on 6309
        TSTA
        BNE     platform_cpu_done
        FCB     $11,$3D,$01     ; LDMD #$01
        INC     hw_flags
platform_cpu_done:
        ENDM
HULL_GUN        EQU 0
HULL_RADIUS     EQU 3
HULL_SPEED      EQU 4
HULL_TURN       EQU 5
HULL_HP         EQU 6
HULL_BOUNTY     EQU 7           ; unsigned big-endian credits
HULL_FLAGS      EQU 9
HULL_SIZE       EQU 10

ext_start       EQU $0300
camera_matrix   EQU ext_start
camera_matrix_q7 EQU camera_matrix+MAT_SIZE
combined_matrix EQU camera_matrix_q7+9
transpose       EQU combined_matrix+MAT_SIZE     ; Q1.7 movement transpose
objects         EQU transpose+9
object_centers  EQU objects+N_OBJECTS*OBJ_SIZE  ; camera space, xyz Q4 words
object_order    EQU object_centers+6*N_OBJECTS   ; three object indices
object_relative EQU object_order+N_OBJECTS      ; xyz Q4, before camera rotation
screen_vertices EQU object_relative+6*N_OBJECTS ; screen xy, status, camera xyz
MAX_VERTICES    EQU 24
face_flags      EQU screen_vertices+MAX_VERTICES*VERT_SIZE ; up to 16 faces
transpose_q14   EQU face_flags+16
bolts           EQU transpose_q14+MAT_SIZE
bolts_end       EQU bolts+BOLT_COUNT*BOLT_SIZE
bolt_camera     EQU bolts_end
shift_latch     EQU bolt_camera+6
impact_frames   EQU shift_latch+1
impulse_frames  EQU impact_frames+1
mesh_edge_step  EQU impulse_frames+1
mesh_has_detail EQU mesh_edge_step+1
mesh_edge_left  EQU mesh_has_detail+1
collision_radius EQU mesh_edge_left+1
collision_offset EQU collision_radius+1
dust_velocity   EQU collision_offset+1 ; three signed quarter-unit steps
dust_particles  EQU dust_velocity+3
DUST_COUNT      EQU 8
DUST_SIZE       EQU 3          ; local x,y,z in quarter-units
MAX_DETAILS     EQU 32
visible_end     EQU dust_particles+DUST_COUNT*DUST_SIZE
visible_edges   EQU visible_end+2
scene_ram_end   EQU visible_edges+2*(16+16-2+MAX_DETAILS)

cmdr_credits    EQU $0600       ; unsigned 32-bit credits
cmdr_ship_class EQU cmdr_credits+4
cmdr_modules    EQU cmdr_ship_class+1
cmdr_system_id  EQU cmdr_modules+1
cmdr_cargo      EQU cmdr_system_id+1  ; 16 commodity quantities
cmdr_reputation EQU cmdr_cargo+16    ; five signed faction standings
cmdr_end        EQU cmdr_reputation+5

disk_present    EQU cmdr_end
disk_status     EQU disk_present+1
cmdr_loaded     EQU disk_status+1
disk_keys       EQU cmdr_loaded+1
disk_hull       EQU disk_keys+1
disk_hull_desc  EQU disk_hull+2
disk_desc_size  EQU disk_hull_desc+2
disk_mesh_size  EQU disk_desc_size+1
disk_mesh_sum   EQU disk_mesh_size+2
disk_mesh_left  EQU disk_mesh_sum+2
disk_mesh_end   EQU disk_mesh_left+1
disk_mesh_row   EQU disk_mesh_end+2
disk_mesh_id    EQU disk_mesh_row+2
disk_vertices   EQU disk_mesh_id+1
disk_faces      EQU disk_vertices+1
disk_edges      EQU disk_faces+1
disk_command    EQU disk_edges+1
disk_track      EQU disk_command+1
disk_sector     EQU disk_track+1
disk_transfer_buffer EQU disk_sector+1
disk_head_known EQU disk_transfer_buffer+2
disk_attempts   EQU disk_head_known+1
disk_save_location EQU disk_attempts+1
disk_detail_format EQU disk_save_location+2
disk_hull_limit EQU disk_detail_format+1

god_mode        EQU disk_hull_limit+1
pilot_slot      EQU god_mode+1
select_slot     EQU pilot_slot+1
player_side     EQU select_slot+1
scenario_active EQU player_side+1
        IF TARGET_COCO3
COCKPIT_RESTORE_RAM EQU $1A00
        ELSE
COCKPIT_RESTORE_RAM EQU $0660
        ENDC
god_space       EQU scenario_active+1
god_elevation   EQU god_space+1
frame_span      EQU god_elevation+1
frame_center    EQU frame_span+2
frame_distance  EQU frame_center+6
god_pages       EQU frame_distance+2 ; high bytes at offsets 0, 2, 4
LOD_DETAIL_RADIUS EQU 14       ; projected radius in pixels
LOD_HULL_RADIUS EQU 3
LOD_MARKER_RADIUS EQU 2
LOD_LIMIT_Z     EQU 1020
HULL_SCALE_Z    EQU 512
SCENARIO_BUFFER EQU $0800

N_BODIES        EQU 8
BODY_RADIUS     EQU 9
BODY_KIND       EQU 11
BODY_SIZE       EQU 12
BODY_SUN        EQU 2
celestial_bodies EQU $0A00
system_pos      EQU celestial_bodies+N_BODIES*BODY_SIZE ; three signed 16.8 coordinates
body_relative   EQU system_pos+9   ; three signed 16.8 coordinates plus radius
body_scaled     EQU body_relative+12
body_phase      EQU body_scaled+8
engine_key_latch EQU body_phase+1
impulse_step    EQU engine_key_latch+1 ; latched request, then number of swept steps
impulse_status  EQU impulse_step+1    ; 0 idle, 1 mass lock, 2 solar hazard, 3 complete
constellation_mode EQU impulse_status+1
impulse_origin  EQU constellation_mode+1
impulse_velocity EQU impulse_origin+9
game_day        EQU impulse_velocity+6
game_minute     EQU game_day+2
yaw_mode        EQU game_minute+2
dock_frames     EQU yaw_mode+1
dock_count      EQU dock_frames+1 ; 16-bit tally, preserved through breach
hw_flags        EQU dock_count+2
scenario_v2_loaded EQU hw_flags+1
scenario_jiffies EQU scenario_v2_loaded+1 ; last accounted VSYNC (word)
scenario_seconds EQU scenario_jiffies+2
scenario_events_fired EQU scenario_seconds+1
scenario_result EQU scenario_events_fired+1
event_api       EQU undo_ptr+2       ; imported game routine table, after video state
event_waypoints EQU event_api+2      ; three XYZ records and validity bytes
event_spawn     EQU event_waypoints+12 ; v1 slot record scratch (10 used)
celestial_ram_end EQU event_spawn+10

DISK_READBACK   EQU $0900
reciprocal_z    EQU $0B00
DISK_DIRECTORY  EQU DISK_READBACK
DISK_BUFFER     EQU $0D00
DISK_RAM        EQU $0E00
disk_ram_end    EQU DISK_RAM+disk_shim_end-disk_shim
        IF TARGET_COCO3
call_bank1      EQU disk_ram_end
map_video_page  EQU call_bank1+bank_map_video_page-bank_switch
call_docked     EQU call_bank1+bank_call_docked-bank_switch
call_engine     EQU call_bank1+bank_call_engine-bank_switch
constellation_end EQU call_bank1+bank_switch_end-bank_switch
constellation_cache EQU constellation_end+2 ; packed screen XY for 24 stars
ext_end         EQU constellation_cache+2*24
        ELSE
ext_end         EQU disk_ram_end
        ENDC
        IF TARGET_COCO3
OVERLAY_BASE    EQU $5800
RRM3_PACK_END   EQU $7000
PART_CACHE_0    EQU $4B00
PART_CACHE_1    EQU $7000
PART_CACHE_2    EQU $7800
HULL_COUNT_RRM3 EQU 14
HULL_EXT_SIZE   EQU 14
HULL_CLASS_DRIVE EQU 10
MAX_PARTS       EQU 6
PART_HEADER     EQU 6
ROLE_CIRCLE     EQU 3
ROLE_TRADER     EQU 4
SCENARIO_TACTICS EQU 4
        ELSE
OVERLAY_BASE    EQU $4000
        ENDC
EVENT_RUNNER_BASE EQU $4800
EVENT_RUNNER_END EQU $4B00
EVENT_STAGE     EQU $5400
EVENT_MESH_TAIL EQU $5700
EVENT_STEER     EQU EVENT_RUNNER_BASE+3
EVENT_RESET     EQU EVENT_RUNNER_BASE+6
EVENT_INSTALL   EQU EVENT_STAGE
        IFEQ TARGET_COCO3
far_frame_hook  EQU celestial_ram_end
far_fleet_loaded EQU far_frame_hook+2
FAR_BOOT        EQU DISK_DIRECTORY+32
FAR_BASE        EQU $6000
FAR_LIMIT       EQU $7E00
FAR_FRAME       EQU FAR_BASE+8
FAR_SLOTS       EQU 5
        ENDC
HULL_COUNT      EQU 11
KRAIT_ID        EQU 2

        IF TARGET_COCO3
; Private runtime state below the Commander record. Object-indexed arrays
; preserve the common object layout used by the disk event runner.
OBJ_SPIN        EQU $06A0      ; three phase words, high byte is the angle
formation_leader EQU OBJ_SPIN+2*N_OBJECTS ; three object pointers, zero = free
formation_cache EQU formation_leader+2*N_OBJECTS ; three composed matrices
formation_valid EQU formation_cache+MAT_SIZE*N_OBJECTS
formation_slot  EQU formation_valid+N_OBJECTS
disk_pack_count EQU formation_slot+1
disk_part_row   EQU disk_pack_count+1
disk_part_left  EQU disk_part_row+2
disk_record_end EQU disk_part_left+1
disk_record     EQU disk_record_end+2
disk_part_spin  EQU disk_record+2
rcs_mode        EQU disk_part_spin+1
rcs_key_latch   EQU rcs_mode+1
rcs_blend       EQU rcs_key_latch+1
ship_vel_world  EQU rcs_blend+1
rcs_speed_sq    EQU ship_vel_world+6 ; squared speed limit in Q16.16
part_parent     EQU rcs_speed_sq+4
part_parent_cam EQU part_parent+MAT_SIZE
part_basis      EQU part_parent_cam+MAT_SIZE
part_offset     EQU part_basis+MAT_SIZE
part_relative   EQU part_offset+6
part_center     EQU part_relative+6
part_depths     EQU part_center+6 ; sorted (depth, header pointer) pairs
part_depth_end  EQU part_depths+4*MAX_PARTS
part_next       EQU part_depth_end+2
part_base       EQU part_next+2
part_table_end  EQU part_base+2
part_entry      EQU part_table_end+2
part_whole_center EQU part_entry+2
ai_ward         EQU part_whole_center+2
ai_goal         EQU ai_ward+2
ai_axis         EQU ai_goal+6
tactics_enabled EQU ai_axis+2 ; RRSN flag 2 opts in to expanded role numbers
ai_alert        EQU tactics_enabled+1 ; per-slot time since hostile damage
part_cache      EQU ai_alert+N_OBJECTS
part_capture    EQU part_cache+2
part_cache_hit  EQU part_capture+2
part_cache_key  EQU part_cache_hit+1
PART_KEY_SIZE   EQU MAT_SIZE+6+2+4
        INCLUDE "docked_ram.asm"
        IFGT part_cache_key+PART_KEY_SIZE-SCENARIO_BUFFER
        ERROR Track 2 state overlaps the scenario sector.
        ENDC
        ENDC

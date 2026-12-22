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

FB0             EQU $1000
FB1             EQU $2800
FB_SIZE         EQU $1800
VIEW_H          EQU 144
VIEW_SIZE       EQU VIEW_H*32
CX              EQU 128
CY              EQU 72
NEAR_Z          EQU 12
N_STARS         EQU 20
N_OBJECTS       EQU 3
MAT_SIZE        EQU 18          ; nine signed Q1.14 words
OBJ_MATRIX      EQU 2
OBJ_POS         EQU OBJ_MATRIX+MAT_SIZE
OBJ_VEL         EQU OBJ_POS+6
OBJ_FLAGS       EQU OBJ_VEL+6
OBJ_HP          EQU OBJ_FLAGS+1
OBJ_AI          EQU OBJ_HP+1   ; shot cooldown
OBJ_RESPAWN     EQU OBJ_AI+1
OBJ_SWEEP       EQU OBJ_RESPAWN+1
OBJ_SIZE        EQU OBJ_SWEEP+1
STATION         EQU 1
HOSTILE         EQU 2
EXPLODING       EQU 4
RESPAWNING      EQU 8
PEELING         EQU 16
VERT_SIZE       EQU 11
VERT_STATUS     EQU 4
VERT_CAM        EQU 5
SHIELD_MAX      EQU 32
EXPL_FRAMES     EQU 18
Q14_ONE         EQU 16384
CAMERA_COS      EQU 16352       ; round(sqrt(1-(8/128)^2) * Q14_ONE)
CAMERA_SIN      EQU 1024        ; (8/128) * Q14_ONE
BOLT_COUNT      EQU 3
BOLT_VEL        EQU 6           ; position and velocity are wrapping Q8.8
BOLT_TTL        EQU 12
BOLT_SIZE       EQU 13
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
span_start      EQU line_count+1
span_end        EQU span_start+2
clip_p0         EQU span_end+2  ; x0,y0,x1,y1 signed words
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
vertex_dst      EQU vertex_ptr+2
vertex_count    EQU vertex_dst+2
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
dp_end          EQU plane_dot_hi+1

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
face_flags      EQU screen_vertices+16*VERT_SIZE ; up to 16 faces
transpose_q14   EQU face_flags+16
bolts           EQU transpose_q14+MAT_SIZE
bolts_end       EQU bolts+BOLT_COUNT*BOLT_SIZE
bolt_camera     EQU bolts_end
scene_ram_end   EQU bolt_camera+6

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
disk_mesh_size  EQU disk_hull+2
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

DISK_READBACK   EQU $0900
DISK_DIRECTORY  EQU $0C00
DISK_BUFFER     EQU $0D00
DISK_RAM        EQU $0E00
disk_ram_end    EQU DISK_RAM+disk_shim_end-disk_shim
ext_end         EQU disk_ram_end
OVERLAY_BASE    EQU $4000
HULL_COUNT      EQU 11
KRAIT_ID        EQU 2

"""Assemble and validate the platform cartridges and their shared disk."""

import argparse
import re
import shutil
import subprocess
import sys
from pathlib import Path
from struct import pack_into
from tempfile import TemporaryDirectory


BANK_SIZE = 16 * 1024
CARTRIDGE_BASE = 0xC000
ROM_LIMIT = 0xFF00
EVENT_SYMBOLS = """
EVENT_RUNNER_BASE EVENT_STAGE EVENT_MESH_TAIL HULL_COUNT
disk_mesh_end SCENARIO_BUFFER jiffy_tick scenario_jiffies scenario_seconds
scenario_result scenario_events_fired event_api event_waypoints event_spawn
dock_count god_mode pilot_slot objects OBJ_SIZE OBJ_FLAGS OBJ_HP EMPTY
EXPLODING RESPAWNING POSSESSED N_OBJECTS OBJ_POS ship_pos ROLE_WAYPOINT
OBJ_AI_ROLE OBJ_SWEEP STATION PEELING SIDE_HOSTILE OBJ_SIDE player_side
ai_delta OBJ_VEL
""".split()
EVENT_IMPORTS = {
    "bind": "scenario_bind_slot", "steer": "hostile_steer",
    "laser": "laser_sound", "hit": "hit_sound", "explosion": "explosion_sound",
    "dock": "dock_sound", "click": "easy_mode_sound",
}
FAR_SYMBOLS = """
FAR_BOOT FAR_BASE FAR_LIMIT FAR_FRAME FAR_SLOTS far_frame_hook far_fleet_loaded
disk_mesh_left disk_desc_size disk_read_run disk_checksum render_frame scenario_active
scene_render cockpit_render god_mode scanner_contact scanner_contacts ship_pos
camera_identity camera_matrix_q7 dot3 objects object_centers OBJ_FLAGS INACTIVE STATION
OBJ_SIZE NEAR_Z cobra_mesh viper_mesh OVERLAY_BASE MESH_TABLE HULL_COUNT OBJ_SIDE
OBJ_HP OBJ_POS OBJ_VEL OBJ_MATRIX ROLE_COMBAT HOSTILE OBJ_MUZZLE scenario_bind_slot
SIDE_HOSTILE SIDE_NEUTRAL SIDE_FRIENDLY target_lock update_centers undo_flag
load_project_center project_point project_component project_star_component project_view_y
reciprocal_z mul_hi CX project_xy view_top view_bottom
view_left view_right FB_STRIDE back_buf
""".split()


def read_symbols(output):
    return {
        name: int(value, 16)
        for name, value in re.findall(r"^(\S+) EQU \$([\da-fA-F]{4})$", (output.with_suffix(".sym")).read_text(), re.M)
    }


def assemble(project, source, options):
    result = subprocess.run(
        ["lwasm", "--6809", "--format=raw", *options, source],
        cwd=project / "src", stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    print(result.stdout, end="", flush=True)
    if result.returncode:
        sys.exit(result.returncode)
    if re.search(r"\bwarning\b", result.stdout, re.IGNORECASE):
        sys.exit("lwasm warnings fail the build.")


def build_event_runner(project, build, platforms):
    common = platforms["coco2"]
    equates = ["        SETDP $02", f"OVERLAY_BASE EQU ${common['OVERLAY_BASE']:04X}"]
    for name in EVENT_SYMBOLS:
        value = common[name]
        if value != platforms["coco3"][name]:
            sys.exit(f"Scenario overlay requires a common address or value for {name}.")
        equates.append(f"{name} EQU ${value:04X}")
    for platform, symbols in platforms.items():
        for alias, name in EVENT_IMPORTS.items():
            equates.append(f"c{platform[-1]}_{alias} EQU ${symbols[name]:04X}")
    with TemporaryDirectory() as temp:
        Path(temp, "scenario_imports.asm").write_text("\n".join(equates) + "\n")
        overlay = build / "scenario_events"
        assemble(project, "scenario_events.asm", [
            f"-I{temp}", f"--output={overlay}.bin",
            f"--symbol-dump={overlay}.sym", f"--list={overlay}.lst",
        ])
    symbols = read_symbols(overlay)
    size = overlay.with_suffix(".bin").stat().st_size
    runtime_size = symbols["event_end_image"] - common["EVENT_RUNNER_BASE"]
    if (not 0 < size <= 766
            or not common["EVENT_RUNNER_BASE"] < symbols["event_end_image"] <= common["EVENT_RUNNER_END"]
            or runtime_size != size - (symbols["event_install_end"] - common["EVENT_STAGE"])
            or symbols["event_install"] != common["EVENT_INSTALL"]
            or not common["EVENT_STAGE"] + 768 <= common["EVENT_MESH_TAIL"] <= 0x8000 - 17 * 256):
        sys.exit("Scenario overlay or relocated meshes exceed their assigned RAM region.")
    print(f"Scenario overlay: {size} bytes on disk, {runtime_size} bytes installed at $4800.")


def build_far_fleet(project, build, common, publish_cartridge_symbols):
    with TemporaryDirectory() as temp:
        imports = ["        SETDP $02"]
        imports.extend(f"{name} EQU ${common[name]:04X}" for name in FAR_SYMBOLS)
        Path(temp, "far_imports.asm").write_text("\n".join(imports) + "\n")
        for source in ("far_boot", "far_fleet"):
            output = build / source
            assemble(project, source + ".asm", [
                f"-I{temp}", f"--output={output}.bin",
                f"--symbol-dump={output}.sym", f"--list={output}.lst",
            ])
    overlay = build / "far_fleet"
    symbols = read_symbols(overlay)
    if (symbols["far_hull_data"] != common["FAR_FRAME"] + overlay.with_suffix(".bin").stat().st_size
            or common["far_frame_hook"] != common["celestial_ram_end"]
            or common["far_fleet_loaded"] >= common["reciprocal_z"]):
        sys.exit("Far fleet code or dispatch state exceeds its assigned RAM region.")
    if publish_cartridge_symbols:
        exports = "".join(f"{symbol} EQU ${value:04X}\n"
                          for symbol, value in sorted(symbols.items()) if symbol not in common)
        for name in ("rimrunner-coco2", "rimrunner"):
            with (build / f"{name}.sym").open("a") as output:
                output.write(exports)


def finish_cartridge(output):
    symbols = read_symbols(output)

    def symbol(name):
        if name not in symbols:
            sys.exit(f"Required symbol {name!r} is absent.")
        return symbols[name]

    def require(valid, message):
        if not valid:
            sys.exit(message)

    raw_path = output.with_suffix(".raw")
    raw = raw_path.read_bytes()
    entry, rom_end = map(symbol, ("entry", "rom_end"))
    bank0_size = rom_end - entry
    banked = "bank1_start" in symbols
    dp_start, dp_end, tick, frames = map(symbol, ("dp_start", "dp_end", "jiffy_tick", "frame_count"))
    ext_start, ext_end = map(symbol, ("ext_start", "ext_end"))
    scene_end, commander_start, celestial_start, celestial_end, system_pos = map(
        symbol, ("scene_ram_end", "cmdr_credits", "celestial_bodies", "celestial_ram_end", "system_pos")
    )
    disk_ram, disk_end = map(symbol, ("DISK_RAM", "disk_ram_end"))
    count, size, objects, object_end = map(symbol, ("N_OBJECTS", "OBJ_SIZE", "objects", "object_centers"))
    initial_size = symbol("initial_objects_end") - symbol("initial_objects")
    vertices, vertex_count, vertex_size, faces = map(
        symbol, ("screen_vertices", "MAX_VERTICES", "VERT_SIZE", "face_flags")
    )
    kills, shield_fwd, shield_aft = map(symbol, ("kills", "shield_fwd", "shield_aft"))
    fb0, fb1, fb_size, view_size = map(symbol, ("FB0", "FB1", "FB_SIZE", "VIEW_SIZE"))
    hud_size = symbol("COCKPIT_SIZE")

    require(entry == CARTRIDGE_BASE and entry < rom_end <= ROM_LIMIT,
            "Bank 0 must occupy a contiguous range within $C000-$FEFF.")
    if banked:
        bank1_start, bank1_end, bank1_image = map(symbol, ("bank1_start", "bank1_end", "bank1_image"))
        ram_start, ram_end = map(symbol, ("bank1_ram_start", "bank1_ram_end"))
        bank1_size = bank1_end - bank1_start
        bank2_start, bank2_end = map(symbol, ("bank2_start", "bank2_end"))
        bank2_size = bank2_end - bank2_start
        # GIME maps constant RAM for the whole $FE00 page during gameplay.
        require(rom_end <= 0xFE00 and bank1_start == CARTRIDGE_BASE
                and bank1_start < bank1_image < bank1_end <= 0xFE00
                and bank2_start == CARTRIDGE_BASE
                and bank2_start < bank2_end <= 0xFE00
                and len(raw) == bank0_size + bank1_size + bank2_size,
                "CoCo 3 bank lengths are inconsistent or overlap the GIME vector page.")
        require(0x1000 <= symbol("DOCK_STATE") < symbol("dock_ram_end") <= symbol("UNDO_BASE"),
                "Docked state must fit below CoCo 3 undo RAM.")
        require(0x2000 == ram_start < ram_end <= 0x4000
                and bank1_end - bank1_image == ram_end - ram_start,
                "The Bank 1 RAM image must fit below the disk overlay.")
    else:
        require(bank0_size == len(raw), "The unbanked image length does not match its symbols.")
    require(dp_start == 0x0200 and dp_start < dp_end <= 0x0300
            and dp_start <= tick and tick + 2 <= frames and frames + 2 <= dp_end,
            "Direct-page state or frame counters fall outside their assigned range.")
    require(ext_start == 0x0300 and ext_start < ext_end <= 0x1000,
            "Extended RAM exceeds the space before FB0.")
    require(scene_end <= commander_start and celestial_start == 0x0A00
            and system_pos == celestial_start + 8 * 12 and system_pos < celestial_end <= 0x0C00,
            "Scene or celestial state overlaps a neighboring RAM region.")
    reciprocal = symbol("reciprocal_z")
    require(celestial_end <= reciprocal and reciprocal + 512 <= symbol("DISK_BUFFER"),
            "The generated reciprocal table overlaps celestial state or the disk buffer.")
    require(symbol("scenario_result") < symbol("undo_replay")
            and symbol("undo_ptr") + 2 <= symbol("event_api")
            and symbol("event_spawn") + 10 <= celestial_end,
            "Scenario state overlaps video or reciprocal table RAM.")
    undo_base = symbol("UNDO_BASE")
    require(symbol("UNDO_POINTS") + 2 * symbol("UNDO_PTS") <= 256,
            "The two undo pages overlap the disk overlay or exceed their RAM allocation.")
    require(disk_ram == 0x0E00 and disk_ram < disk_end <= ext_end,
            "The copied disk trampoline exceeds its assigned RAM range.")
    if banked:
        require(symbol("call_bank1") == disk_end < ext_end,
                "The bank-switch trampoline must follow the disk shim below FB0.")
    else:
        require(disk_end == ext_end, "Unexpected extended RAM after the disk shim.")
    require(count == 3 and initial_size == count * size and ext_start <= objects
            and object_end - objects == initial_size and object_end <= vertices
            and vertices + vertex_count * vertex_size == faces and faces + 16 <= ext_end,
            "Arena records or renderer scratch do not match the extended RAM layout.")
    require(dp_start <= kills and kills + 2 == shield_fwd and shield_fwd + 1 == shield_aft < dp_end,
            "Kills and shields must fit in direct-page RAM.")
    cockpit_start = symbol("COCKPIT_RESTORE_RAM")
    cockpit_end = cockpit_start + symbol("COCKPIT_RESTORE_SIZE")
    if banked:
        require((fb0, fb1, fb_size, view_size) == (0xC000, 0xC800, 192*64, 144*64)
                and symbol("FB_WINDOW") == 0x8000 and 2*hud_size + view_size == fb_size,
                "CoCo 3 pages must fit the 256x192 GIME window and cockpit.")
        require(ext_end <= undo_base and undo_base + 512 <= cockpit_start
                and cockpit_end <= ram_start and ram_end <= symbol("OVERLAY_BASE"),
                "CoCo 3 work RAM overlaps the undo lists, cockpit, or disk overlay.")
    else:
        require(fb0 == 0x1000 and fb1 == 0x2800 and fb0 + fb_size == fb1
                and symbol("god_pages") + 6 <= cockpit_start
                and cockpit_end <= symbol("SCENARIO_BUFFER")
                and fb1 + fb_size == 0x4000 and hud_size + view_size == fb_size,
                "The video pages or cockpit bitmap do not match the framebuffer layout.")
        require(symbol("OVERLAY_BASE") + 17 * 256 <= undo_base and undo_base + 512 <= 0x5C00,
                "The undo pages overlap the disk overlay or exceed their RAM allocation.")
        require(undo_base + 512 <= symbol("EVENT_STAGE"),
                "The staging buffer overlaps the undo pages.")

    if banked:
        bank2_offset = bank0_size + bank1_size
        banks = raw[:bank0_size], raw[bank0_size:bank2_offset], raw[bank2_offset:], b""
        rom = b"".join(bank.ljust(BANK_SIZE, b"\xff") for bank in banks)
        for index, bank in enumerate(banks):
            print(f"Bank {index}: {len(bank)} used, {BANK_SIZE - len(bank)} free bytes.")
    else:
        rom = raw.ljust(BANK_SIZE, b"\xff")
        output.with_suffix(".ccc").write_bytes(raw)
        print(f"CoCo 2 CCC: {len(raw)} bytes, {ROM_LIMIT - rom_end} free bytes below $FF00.")
    output.with_suffix(".rom").write_bytes(rom)
    raw_path.unlink()
    print(f"lwasm 4.24 assembled {len(raw)} bytes with zero warnings. Cartridge size: {len(rom)} bytes.")
    print(f"Entry ${entry:04X}, ROM end ${rom_end:04X}, DP end ${dp_end:04X}, extended RAM end ${ext_end:04X} (ends exclusive).")
    print(f"Jiffy tick ${tick:04X}, presented frames ${frames:04X}, FB0 ${fb0:04X}, FB1 ${fb1:04X}.")
    print(f"Objects ${objects:04X}, kills ${kills:04X}, FWD shield ${shield_fwd:04X}, AFT shield ${shield_aft:04X}.")


def build_docked_overlays(project, build, symbols):
    prefixes = ("dock_", "cmdr_", "gal_", "trade_", "market_", "contract_", "label_", "name_")
    exports = {"wait_frame", "poll_input", "draw_text", "draw_u8_dec", "draw_u16_dec",
               "draw_s8_dec", "galaxy_state", "hull_names", "faction_names", "economy_names"}
    services = ("wait_frame", "poll_input", "draw_text", "dock_query", "dock_mutate")
    symbols = {**symbols, **{name: symbols["dock_services"] + 3 * index
                            for index, name in enumerate(services)}}
    imports = ["        PRAGMA autobranchlength", "        SETDP $02"]
    imports.extend(f"{name} EQU ${value:04X}" for name, value in sorted(symbols.items())
                   if name in exports or name.startswith(prefixes))
    overlays = []
    with TemporaryDirectory() as temp:
        Path(temp, "docked_imports.asm").write_text("\n".join(imports) + "\n")
        for app_id, app in enumerate(("market", "shipyd", "galaxy", "war")):
            output = build / f"{app.upper()}.OVL"
            assemble(project, f"ovl_{app}.asm", [f"-I{temp}", f"--output={output}"])
            image = bytearray(output.read_bytes())
            if image[:6] != b"RRO1" + bytes((app_id, 1)) or not 16 < len(image) <= 18 * 256:
                sys.exit(f"Invalid {app} overlay size or signature.")
            pack_into(">H", image, 12, sum(image[16:]) & 0xFFFF)
            output.write_bytes(image)
            overlays.append(output)
            print(f"{output.name}: {len(image)} bytes")
    return overlays


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("all", "coco2", "coco3"), nargs="?", default="all")
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    build = project / "build"
    build.mkdir(exist_ok=True)

    version = subprocess.check_output(["lwasm", "--version"], text=True).strip()
    if not re.search(r"\b4\.24$", version):
        sys.exit(f"This build requires lwasm 4.24. Found {version}.")

    targets = ("coco2", "coco3") if args.target == "all" else (args.target,)
    platforms = {}
    with TemporaryDirectory() as temp:
        for target in ("coco2", "coco3"):
            output = (build if target in targets else Path(temp)) / f"rimrunner-{target}"
            print(f"{target} build" if target in targets else f"{target} overlay imports", flush=True)
            assemble(project, "main.asm", [
                f"-DTARGET_COCO3={int(target == 'coco3')}", f"--output={output}.raw",
                f"--list={output}.lst", f"--map={output}.map", f"--symbol-dump={output}.sym", "--symbols",
            ])
            platforms[target] = read_symbols(output)
            if target in targets:
                finish_cartridge(output)
            if target == "coco2" and target in targets:
                for extension in ("rom", "ccc", "sym", "lst", "map"):
                    shutil.copyfile(output.with_suffix(f".{extension}"), build / f"rimrunner.{extension}")
    build_event_runner(project, build, platforms)
    build_far_fleet(project, build, platforms["coco2"], "coco2" in targets)
    overlays = build_docked_overlays(project, build, platforms["coco3"])

    disk = build / "rimrunner.dsk"
    subprocess.run([sys.executable, "-B", str(project / "tools/build_disk.py"), str(disk),
                    "--event-runner", str(build / "scenario_events.bin"),
                    "--far-boot", str(build / "far_boot.bin"),
                    "--far-overlay", str(build / "far_fleet.bin"),
                    "--docked", *map(str, overlays)], check=True)
    if disk.stat().st_size != 161280:
        sys.exit("Disk image generation failed.")


if __name__ == "__main__":
    main()

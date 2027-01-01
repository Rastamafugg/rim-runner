"""Assemble and validate the platform cartridges and their shared disk."""

import argparse
import re
import shutil
import subprocess
import sys
from pathlib import Path


BANK_SIZE = 16 * 1024
CARTRIDGE_BASE = 0xC000


def finish_cartridge(output):
    symbols = {
        name: int(value, 16)
        for name, value in re.findall(r"^(\S+) EQU \$([\da-fA-F]{4})$", (output.with_suffix(".sym")).read_text(), re.M)
    }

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

    require(entry == CARTRIDGE_BASE and entry < rom_end <= 0xFF00,
            "Bank 0 must occupy a contiguous range within $C000-$FEFF.")
    if banked:
        bank1_start, bank1_end, bank1_image = map(symbol, ("bank1_start", "bank1_end", "bank1_image"))
        ram_start, ram_end = map(symbol, ("bank1_ram_start", "bank1_ram_end"))
        bank1_size = bank1_end - bank1_start
        # GIME maps constant RAM for the whole $FE00 page during gameplay.
        require(rom_end <= 0xFE00 and bank1_start == CARTRIDGE_BASE
                and bank1_start < bank1_image < bank1_end <= 0xFE00
                and len(raw) == bank0_size + bank1_size,
                "CoCo 3 bank lengths are inconsistent or overlap the GIME vector page.")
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

    if banked:
        banks = raw[:bank0_size], raw[bank0_size:], b"", b""
        rom = b"".join(bank.ljust(BANK_SIZE, b"\xff") for bank in banks)
        for index, bank in enumerate(banks):
            print(f"Bank {index}: {len(bank)} used, {BANK_SIZE - len(bank)} free bytes.")
    else:
        rom = raw.ljust(BANK_SIZE, b"\xff")
        output.with_suffix(".ccc").write_bytes(rom)
    output.with_suffix(".rom").write_bytes(rom)
    raw_path.unlink()
    print(f"lwasm 4.24 assembled {len(raw)} bytes with zero warnings. Cartridge size: {len(rom)} bytes.")
    print(f"Entry ${entry:04X}, ROM end ${rom_end:04X}, DP end ${dp_end:04X}, extended RAM end ${ext_end:04X} (ends exclusive).")
    print(f"Jiffy tick ${tick:04X}, presented frames ${frames:04X}, FB0 ${fb0:04X}, FB1 ${fb1:04X}.")
    print(f"Objects ${objects:04X}, kills ${kills:04X}, FWD shield ${shield_fwd:04X}, AFT shield ${shield_aft:04X}.")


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
    for target in targets:
        output = build / f"rimrunner-{target}"
        result = subprocess.run(
            ["lwasm", "--6809", "--format=raw", f"-DTARGET_COCO3={int(target == 'coco3')}",
             f"--output={output}.raw", f"--list={output}.lst", f"--map={output}.map",
             f"--symbol-dump={output}.sym", "--symbols", "main.asm"],
            cwd=project / "src", stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        print(f"{target} build", flush=True)
        print(result.stdout, end="", flush=True)
        if result.returncode:
            sys.exit(result.returncode)
        if re.search(r"\bwarning\b", result.stdout, re.IGNORECASE):
            sys.exit("lwasm warnings fail the build.")
        finish_cartridge(output)
        sys.stdout.flush()
        if target == "coco2":
            for extension in ("rom", "ccc", "sym", "lst", "map"):
                shutil.copyfile(output.with_suffix(f".{extension}"), build / f"rimrunner.{extension}")

    disk = build / "rimrunner.dsk"
    subprocess.run([sys.executable, "-B", str(project / "tools/build_disk.py"), str(disk)], check=True)
    if disk.stat().st_size != 161280:
        sys.exit("Disk image generation failed.")


if __name__ == "__main__":
    main()

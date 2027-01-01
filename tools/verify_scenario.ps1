[CmdletBinding()]
param(
    [ValidateSet('coco2b', 'coco3', 'coco3h')]
    [string]$Machine = 'coco2b',
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms'
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildDir = Join-Path $projectRoot 'build'
$cfgDir = Join-Path $buildDir "verify-scenario-$Machine-cfg"
$target = if ($Machine -eq 'coco2b') { 'coco2' } else { 'coco3' }
$cartridge = if ($target -eq 'coco2') { 'rimrunner-coco2.ccc' } else { 'rimrunner-coco3.rom' }
$ram = if ($target -eq 'coco2') { '32K' } else { '512K' }
$screenshotName = switch ($Machine) {
    'coco2b' { 'verify_god_mode.png' }
    'coco3' { 'verify_coco3.png' }
    'coco3h' { 'verify_coco3h.png' }
}
$screenshot = Join-Path $buildDir $screenshotName
$MamePath = (Resolve-Path -LiteralPath $MamePath).Path
$RomPath = (Resolve-Path -LiteralPath $RomPath).Path
& (Join-Path $projectRoot 'build.ps1') -Target $target

New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
$monitor = if ($target -eq 'coco3') {
    '<port tag=":screen_config" type="CONFIG" mask="1" defvalue="0" value="1" />
            <port tag=":gime:artifacting" type="CONFIG" mask="3" defvalue="1" value="0" />'
}
@"
<mameconfig version="10">
    <system name="$Machine">
        <input>
            <port tag=":ext:multi:switch" type="CONFIG" mask="3" defvalue="3" value="0" />
            $monitor
        </input>
    </system>
</mameconfig>
"@ | Set-Content -LiteralPath (Join-Path $cfgDir "$Machine.cfg") -Encoding ascii
Remove-Item -LiteralPath $screenshot -ErrorAction SilentlyContinue

$fixture = @"
from pathlib import Path
import struct
import sys

build = Path(sys.argv[1])
image = bytearray((build / "rimrunner.dsk").read_bytes())
offset = 2 * 18 * 256
assert image[offset:offset+8] == b"RRSN\x01\x00\xff\x01"

def write(mode, flags, pilot, throttle, objects, bad_checksum=False, zones=(), events=(), bad_runner=False):
    record = bytearray(256)
    struct.pack_into(">4sBBBBhhhbB", record, 0, b"RRSN", 2 if events else 1, flags, pilot, 1,
                     -14*256 + 64, 0, -11*256, throttle, 0)
    for slot, (hull, side, role, hp, x, y, z) in enumerate(objects):
        struct.pack_into(">BBBBhhh", record, 16 + slot * 16, hull, side, role,
                         hp, x*256, y*256, z*256)
    if events:
        record[64:66] = bytes((len(zones), len(events)))
        for i, zone in enumerate(zones):
            struct.pack_into(">bbbB", record, 66 + 4*i, *zone)
        for i, rule in enumerate(events):
            struct.pack_into(">8BbbbB", record, 82 + 12*i, *rule, 0)
    elif mode == "possessed":
        record[64:254] = bytes([255])*190  # v1 ignores the entire extension
    struct.pack_into(">H", record, 254, (sum(record) + bad_checksum) & 0xffff)
    image[offset:offset+256] = record
    fixture = bytearray(image)
    if bad_runner:
        fixture[offset + 256 + 50] ^= 1
    (build / f"verify_scenario_{mode}.dsk").write_bytes(fixture)

duel = [(4, 1, 1, 0, 0, 0, 15), (0, 2, 1, 1, 0, 0, 95),
        (8, 0, 0, 0, -47, 14, 98)]
write("observer", 3, 255, 0, duel)
write("camera", 3, 255, 0, [(4, 1, 3, 0, -18, 0, 0),
      (0, 2, 3, 0, 15, -6, -45), (8, 0, 0, 0, 21, 8, 23)])
write("possessed", 2, 2, -2, [(255, 0, 0, 0, 0, 0, 0),
      (255, 0, 0, 0, 0, 0, 0), (0, 2, 3, 5, 4, -7, 56)])
write("bad-checksum", 3, 255, 0, duel, bad_checksum=True)

qship = [(6, 0, 3, 2, 0, 0, 60), (255, 0, 0, 0, 0, 0, 0),
         (0, 1, 3, 5, 4, -7, 0)]
zones = [(-105, 0, -105, 3)]
events = [
    (3, 0, 2, 0, 0, 1, 4, 13, 22, 4, 72),   # Viper, friendly/static/default HP
    (1, 3, 255, 0, 2, 0, 2, 0, 0, 0, 0),   # Ambush flips the shuttle hostile
    (1, 3, 255, 0, 3, 0, 0, 0, 30, 10, 75), # Same entry assigns its waypoint
    (1, 1, 0, 0, 5, 1, 0, 0, 0, 0, 0),     # Victory on shuttle destruction
    (1, 2, 1, 1, 1, 1, 0, 0, 0, 0, 0),     # Low HP changes Viper role
    (5, 4, 0, 0, 4, 4, 0, 0, 0, 0, 0),     # Each rising dock condition clicks
    (1, 5, 2, 0, 4, 1, 0, 0, 0, 0, 0),     # Possession plays hit SFX
    (1, 3, 2, 0, 4, 0, 0, 0, 0, 0, 0),     # Possessed slot counts as a zone entity
    (0, 0, 0, 0, 5, 2, 0, 0, 0, 0, 0),     # Disabled defeat
]
write("qship", 2, 2, 0, qship, zones=zones, events=events)
write("bad-runner", 2, 2, 0, qship, zones=zones, events=events, bad_runner=True)
"@
$fixture | & python -B - $buildDir
if ($LASTEXITCODE -ne 0) { throw 'Scenario fixtures failed to build.' }

$previousSymbols = $env:RIMRUNNER_VERIFY_SYMBOLS
$previousMode = $env:RIMRUNNER_SCENARIO_MODE
$previousScreenshot = $env:RIMRUNNER_SCENARIO_SCREENSHOT
try {
    $env:RIMRUNNER_VERIFY_SYMBOLS = Join-Path $buildDir "rimrunner-$target.sym"
    $env:RIMRUNNER_SCENARIO_SCREENSHOT = $screenshotName
    foreach ($mode in @('observer', 'camera', 'possessed', 'bad-checksum', 'qship', 'bad-runner')) {
        $env:RIMRUNNER_SCENARIO_MODE = $mode
        $arguments = @(
            $Machine, '-rompath', $RomPath, '-ramsize', $ram,
            '-ext', 'multi', '-ext:multi:slot4', 'fdc',
            '-cart2', (Join-Path $buildDir $cartridge),
            '-flop1', (Join-Path $buildDir "verify_scenario_$mode.dsk"),
            '-video', 'none', '-sound', 'none', '-nothrottle', '-seconds_to_run', '25',
            '-autoboot_delay', '0', '-autoboot_script', (Join-Path $PSScriptRoot 'verify_scenario.lua'),
            '-snapshot_directory', $buildDir, '-cfg_directory', $cfgDir, '-skip_gameinfo'
        )
        if ($target -eq 'coco3') {
            $arguments += @('-ext:multi:slot1', 'gmc')
        } else {
            $arguments += @('-ext:multi:slot4:fdc:wd17xx:0', '35dd')
        }
        $output = & $MamePath @arguments
        $output | Write-Output
        if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch '(?m)^SCENARIO RESULT: PASS\s*$') {
            throw "Scenario verification failed in $mode."
        }
    }
} finally {
    $env:RIMRUNNER_VERIFY_SYMBOLS = $previousSymbols
    $env:RIMRUNNER_SCENARIO_MODE = $previousMode
    $env:RIMRUNNER_SCENARIO_SCREENSHOT = $previousScreenshot
}
$png = [IO.File]::ReadAllBytes($screenshot)
if ($png.Length -le 24 -or [Convert]::ToBase64String($png, 0, 8) -ne 'iVBORw0KGgo=') {
    throw "Invalid screenshot $screenshot"
}
Write-Output $screenshot

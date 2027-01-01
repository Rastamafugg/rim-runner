[CmdletBinding()]
param(
    [ValidateSet('coco3', 'coco3h')]
    [string]$Machine = 'coco3',
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$cfg = Join-Path $build "verify-docked-$Machine-cfg"
$disk = Join-Path $build "verify-docked-$Machine.dsk"
$fallbackDisk = Join-Path $build "verify-docked-$Machine-fallback.dsk"
$checkFile = Join-Path $build "verify-docked-$Machine-state.bin"
New-Item -ItemType Directory -Force -Path $cfg | Out-Null
Copy-Item -LiteralPath (Join-Path $build 'rimrunner.dsk') -Destination $disk -Force
@"
<mameconfig version="10">
    <system name="$Machine">
        <input>
            <port tag=":ext:multi:switch" type="CONFIG" mask="3" defvalue="3" value="0" />
            <port tag=":screen_config" type="CONFIG" mask="1" defvalue="0" value="1" />
            <port tag=":gime:artifacting" type="CONFIG" mask="3" defvalue="1" value="0" />
        </input>
    </system>
</mameconfig>
"@ | Set-Content -LiteralPath (Join-Path $cfg "$Machine.cfg") -Encoding ascii

$snapshotPrefix = "verify_$Machine"
$previousSymbols = $env:RIMRUNNER_VERIFY_SYMBOLS
$previousSnapshot = $env:RIMRUNNER_DOCK_PREFIX
$previousStage = $env:RIMRUNNER_DOCK_STAGE
$previousCheck = $env:RIMRUNNER_DOCK_CHECK

function Invoke-DockedVerification($stage, $image, $result) {
    $env:RIMRUNNER_DOCK_STAGE = $stage
    $output = & $MamePath $Machine -rompath $RomPath -ramsize 128K -ext multi `
        -ext:multi:slot1 gmc -ext:multi:slot4 fdc -cart2 (Join-Path $build 'rimrunner-coco3.rom') `
        -flop1 $image -video none -sound none -nothrottle -seconds_to_run 85 -skip_gameinfo `
        -cfg_directory $cfg -snapshot_directory $build -autoboot_delay 0 `
        -autoboot_script (Join-Path $PSScriptRoot 'verify_docked.lua')
    $output | Write-Output
    if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch "(?m)^DOCKED RESULT: $result\s*$") {
        throw "Docked verification failed on $Machine during $stage."
    }
}

try {
    $env:RIMRUNNER_VERIFY_SYMBOLS = Join-Path $build 'rimrunner-coco3.sym'
    $env:RIMRUNNER_DOCK_PREFIX = $snapshotPrefix
    $env:RIMRUNNER_DOCK_CHECK = $checkFile
    Invoke-DockedVerification play $disk SAVED
    Invoke-DockedVerification reload $disk PASS
    foreach ($screen in @('lobby', 'market', 'shipyd', 'galaxy', 'war')) {
        $snapshot = Join-Path $build "${snapshotPrefix}_$screen.png"
        $png = [IO.File]::ReadAllBytes($snapshot)
        if ($png.Length -le 1000 -or [Convert]::ToBase64String($png, 0, 8) -ne 'iVBORw0KGgo=') {
            throw "Invalid screenshot $snapshot"
        }
        Write-Output $snapshot
    }

    # Verify that both generations exist physically on disk and use the documented CRC.
    $verify = @'
from binascii import crc_hqx
from pathlib import Path
import sys

image = Path(sys.argv[1]).read_bytes()
for track, expected in [(32, 1), (33, 2)]:
    start = track * 18 * 256
    bank = bytearray(image[start:start + 1024])
    assert bank[:6] == b"RRS1\x01\x40", (track, bank[:6])
    assert int.from_bytes(bank[6:8], "big") == expected
    assert int.from_bytes(bank[8:10], "big") == 640
    crc = int.from_bytes(bank[10:12], "big")
    bank[10:12] = b"\0\0"
    assert crc_hqx(bank, 0xffff) == crc
    assert not any(bank[16 + 384:]), "Unused records and padding must be zero"
assert image[34 * 18 * 256:34 * 18 * 256 + 5] == b"CMDR\x01"
print("Both RRS1 banks passed an independent CRC-16 check.")
damaged = bytearray(image)
damaged[33 * 18 * 256 + 900] ^= 1
Path(sys.argv[2]).write_bytes(damaged)
'@
    $verify | & python -B - $disk $fallbackDisk
    if ($LASTEXITCODE -ne 0) { throw 'On-disk save verification failed.' }
    Invoke-DockedVerification fallback $fallbackDisk FALLBACK
} finally {
    $env:RIMRUNNER_VERIFY_SYMBOLS = $previousSymbols
    $env:RIMRUNNER_DOCK_PREFIX = $previousSnapshot
    $env:RIMRUNNER_DOCK_STAGE = $previousStage
    $env:RIMRUNNER_DOCK_CHECK = $previousCheck
}

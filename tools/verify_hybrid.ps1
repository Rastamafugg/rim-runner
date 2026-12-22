[CmdletBinding()]
param(
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms'
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildDir = Join-Path $projectRoot 'build'
$cfgDir = Join-Path $buildDir 'verify-hybrid-cfg'
$screenshot = Join-Path $buildDir 'verify_hybrid_mesh.png'
$disk = Join-Path $buildDir 'rimrunner.dsk'
$testDisk = Join-Path $buildDir 'verify_hybrid.dsk'
$badSaveDisk = Join-Path $buildDir 'verify_hybrid_bad_save.dsk'
$saveOffset = 34 * 18 * 256

$MamePath = (Resolve-Path -LiteralPath $MamePath).Path
$RomPath = (Resolve-Path -LiteralPath $RomPath).Path
& (Join-Path $projectRoot 'build.ps1')

New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
# MAME's virtual front-panel switch defaults to Slot 4.
@'
<mameconfig version="10">
    <system name="coco2b">
        <input>
            <port tag=":ext:multi:switch" type="CONFIG" mask="3" defvalue="3" value="0" />
        </input>
    </system>
</mameconfig>
'@ | Set-Content -LiteralPath (Join-Path $cfgDir 'coco2b.cfg') -Encoding ascii
Remove-Item -LiteralPath $screenshot -ErrorAction SilentlyContinue
Copy-Item -LiteralPath $disk -Destination $testDisk -Force
$badSaveBytes = [IO.File]::ReadAllBytes($disk)
$badSaveBytes[$saveOffset + 9] = 1
[IO.File]::WriteAllBytes($badSaveDisk, $badSaveBytes)

$baseArguments = @(
    'coco2b', '-rompath', $RomPath, '-ramsize', '32K'
    '-ext', 'multi', '-ext:multi:slot4', 'fdc'
    '-ext:multi:slot4:fdc:wd17xx:0', '35dd'
    '-cart2', (Join-Path $buildDir 'rimrunner.ccc')
    '-video', 'none', '-sound', 'none', '-nothrottle', '-seconds_to_run', '25'
    '-autoboot_delay', '0', '-autoboot_script', (Join-Path $PSScriptRoot 'verify_hybrid.lua')
    '-snapshot_directory', $buildDir, '-cfg_directory', $cfgDir, '-skip_gameinfo'
)

function Invoke-HybridVerification([string]$Mode, [string]$Floppy) {
    $arguments = $baseArguments
    if ($Floppy) {
        $arguments += @('-flop1', $Floppy)
    }
    $previousPreference = $ErrorActionPreference
    $previousMode = $env:RIMRUNNER_HYBRID_MODE
    try {
        $env:RIMRUNNER_HYBRID_MODE = $Mode
        $ErrorActionPreference = 'Continue'
        $output = & $MamePath @arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
        $env:RIMRUNNER_HYBRID_MODE = $previousMode
    }
    $output | Write-Output
    if ($code -ne 0 -or ($output -join "`n") -notmatch '(?m)^HYBRID RESULT: PASS\s*$') {
        throw "MAME verification failed for $Mode (exit code $code)."
    }
}

$previousSymbols = $env:RIMRUNNER_VERIFY_SYMBOLS
$previousDisk = $env:RIMRUNNER_VERIFY_DISK
try {
    $env:RIMRUNNER_VERIFY_SYMBOLS = Join-Path $buildDir 'rimrunner.sym'
    $env:RIMRUNNER_VERIFY_DISK = $disk
    Invoke-HybridVerification 'round-trip' $testDisk
    Invoke-HybridVerification 'no-media'
    Invoke-HybridVerification 'bad-save' $badSaveDisk
} finally {
    $env:RIMRUNNER_VERIFY_SYMBOLS = $previousSymbols
    $env:RIMRUNNER_VERIFY_DISK = $previousDisk
}

$original = [IO.File]::ReadAllBytes($disk)
$written = [IO.File]::ReadAllBytes($testDisk)
$checksum = 0
for ($i = 0; $i -lt 254; $i++) {
    $checksum += $written[$saveOffset + $i]
}
$storedChecksum = 256 * $written[$saveOffset + 254] + $written[$saveOffset + 255]
$credits = [BitConverter]::ToString($written, $saveOffset + 5, 4).Replace('-', '')
$kills = [BitConverter]::ToString($written, $saveOffset + 9, 2).Replace('-', '')
if ([Text.Encoding]::ASCII.GetString($written, $saveOffset, 5) -ne "CMDR$([char]1)" -or
    $credits -ne '01020304' -or $kills -ne '1234' -or ($checksum -band 0xFFFF) -ne $storedChecksum) {
    throw 'The written floppy does not contain the expected Commander record and checksum.'
}
[Array]::Copy($original, $saveOffset, $written, $saveOffset, 256)
if ([Convert]::ToBase64String($original) -ne [Convert]::ToBase64String($written)) {
    throw 'The verification write changed sectors outside the Commander slot.'
}
$png = [IO.File]::ReadAllBytes($screenshot)
if ($png.Length -le 24 -or [Convert]::ToBase64String($png, 0, 8) -ne 'iVBORw0KGgo=') {
    throw "Invalid screenshot: $screenshot"
}
Write-Output ('Host disk confirmed credits 0x{0}, kills 0x{1}, checksum 0x{2:X4}.' -f $credits, $kills, $storedChecksum)
Write-Output $screenshot

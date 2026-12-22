$ErrorActionPreference = 'Stop'
$projectRoot = $PSScriptRoot
$buildDir = Join-Path $projectRoot 'build'
New-Item -ItemType Directory -Path $buildDir -Force | Out-Null

$relativePath = $projectRoot.Substring(3).Replace('\', '/')
$linuxRoot = '/mnt/' + $projectRoot.Substring(0, 1).ToLowerInvariant() + '/' + $relativePath
$linuxOutput = "$linuxRoot/build/rimrunner"
$version = & wsl lwasm --version
if ($LASTEXITCODE -ne 0 -or ($version -join ' ') -notmatch '\b4\.24\s*$') {
    throw "This build requires lwasm 4.24 in WSL. Found '$version'."
}

$previousPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    $messages = & wsl --cd "$linuxRoot/src" lwasm --6809 --format=raw `
        "--output=$linuxOutput.raw" "--list=$linuxOutput.lst" "--map=$linuxOutput.map" `
        "--symbol-dump=$linuxOutput.sym" --symbols main.asm 2>&1
    $assemblerExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousPreference
}
$messages | Write-Output
if ($assemblerExit -ne 0) {
    throw "lwasm exited with code $assemblerExit."
}
if (($messages -join "`n") -match '(?i)\bwarning\b') {
    throw 'lwasm warnings fail the build.'
}

$symbols = Get-Content (Join-Path $buildDir 'rimrunner.sym') -Raw
function Get-SymbolValue([string]$name) {
    $pattern = '(?m)^' + [regex]::Escape($name) + ' EQU \$([0-9A-Fa-f]{4})\r?$'
    $match = [regex]::Match($symbols, $pattern)
    if (-not $match.Success) {
        throw "Required symbol '$name' is absent."
    }
    return [Convert]::ToInt32($match.Groups[1].Value, 16)
}

$entry = Get-SymbolValue 'entry'
$romEnd = Get-SymbolValue 'rom_end'
$dpStart = Get-SymbolValue 'dp_start'
$dpEnd = Get-SymbolValue 'dp_end'
$extendedStart = Get-SymbolValue 'ext_start'
$extendedEnd = Get-SymbolValue 'ext_end'
$fb0 = Get-SymbolValue 'FB0'
$fb1 = Get-SymbolValue 'FB1'
$fbSize = Get-SymbolValue 'FB_SIZE'
$jiffy = Get-SymbolValue 'jiffy_tick'
$frames = Get-SymbolValue 'frame_count'
$viewSize = Get-SymbolValue 'VIEW_SIZE'
$objectCount = Get-SymbolValue 'N_OBJECTS'
$objectSize = Get-SymbolValue 'OBJ_SIZE'
$objectBase = Get-SymbolValue 'objects'
$objectEnd = Get-SymbolValue 'object_centers'
$initialSize = (Get-SymbolValue 'initial_objects_end') - (Get-SymbolValue 'initial_objects')
$kills = Get-SymbolValue 'kills'
$shieldFwd = Get-SymbolValue 'shield_fwd'
$shieldAft = Get-SymbolValue 'shield_aft'
$vertexSize = Get-SymbolValue 'VERT_SIZE'
$vertexBase = Get-SymbolValue 'screen_vertices'
$faceBase = Get-SymbolValue 'face_flags'
$hudSize = (Get-SymbolValue 'cockpit_bitmap_end') - (Get-SymbolValue 'cockpit_bitmap')
$diskRam = Get-SymbolValue 'DISK_RAM'
$diskRamEnd = Get-SymbolValue 'disk_ram_end'
$rawPath = Join-Path $buildDir 'rimrunner.raw'
$raw = [IO.File]::ReadAllBytes($rawPath)

if ($entry -ne 0xC000 -or $romEnd -gt 0xFF00 -or $romEnd - $entry -ne $raw.Length) {
    throw 'The raw image must occupy a contiguous range within $C000-$FEFF.'
}
if ($dpStart -ne 0x0200 -or $dpEnd -le $dpStart -or $dpEnd -gt 0x0300 -or
    $jiffy -lt $dpStart -or $jiffy + 2 -gt $frames -or $frames + 2 -gt $dpEnd) {
    throw 'Direct-page state or frame counters fall outside their assigned range.'
}
if ($extendedStart -ne 0x0300 -or $extendedEnd -le $extendedStart -or $extendedEnd -ge 0x1000) {
    throw 'Extended RAM exceeds the space before FB0.'
}
if ($diskRam -ne 0x0E00 -or $diskRamEnd -le $diskRam -or $diskRamEnd -ne $extendedEnd) {
    throw 'The copied disk trampoline exceeds its assigned RAM range.'
}
if ($objectCount -ne 3 -or $initialSize -ne $objectCount * $objectSize -or
    $objectBase -lt $extendedStart -or $objectEnd - $objectBase -ne $initialSize -or
    $objectEnd -gt $vertexBase -or $vertexBase + 16 * $vertexSize -ne $faceBase -or
    $faceBase + 16 -gt $extendedEnd) {
    throw 'Arena records or renderer scratch do not match the extended RAM layout.'
}
if ($kills -lt $dpStart -or $kills + 2 -ne $shieldFwd -or
    $shieldFwd + 1 -ne $shieldAft -or $shieldAft -ge $dpEnd) {
    throw 'Kills and shields must fit in direct-page RAM.'
}
if ($fb0 -ne 0x1000 -or $fb1 -ne 0x2800 -or $fb0 + $fbSize -ne $fb1 -or
    $fb1 + $fbSize -ne 0x4000 -or $hudSize + $viewSize -ne $fbSize) {
    throw 'The video pages or cockpit bitmap do not match the framebuffer layout.'
}

$rom = [byte[]]::new(16384)
for ($i = $raw.Length; $i -lt $rom.Length; $i++) {
    $rom[$i] = 0xFF
}
[Array]::Copy($raw, $rom, $raw.Length)
foreach ($extension in @('rom', 'ccc')) {
    [IO.File]::WriteAllBytes((Join-Path $buildDir "rimrunner.$extension"), $rom)
}
Remove-Item -LiteralPath $rawPath

$diskPath = Join-Path $buildDir 'rimrunner.dsk'
& python -B (Join-Path $projectRoot 'tools/build_disk.py') $diskPath
if ($LASTEXITCODE -ne 0 -or (Get-Item -LiteralPath $diskPath).Length -ne 161280) {
    throw 'Disk image generation failed.'
}

Write-Output ('lwasm 4.24 assembled {0} bytes with zero warnings. Both cartridge images are {1} bytes.' -f $raw.Length, $rom.Length)
Write-Output ('Entry ${0:X4}, ROM end ${1:X4}, DP end ${2:X4}, extended RAM end ${3:X4} (ends exclusive).' -f $entry, $romEnd, $dpEnd, $extendedEnd)
Write-Output ('Jiffy tick ${0:X4}, presented frames ${1:X4}, FB0 ${2:X4}, FB1 ${3:X4}.' -f $jiffy, $frames, $fb0, $fb1)
Write-Output ('Objects ${0:X4}, kills ${1:X4}, FWD shield ${2:X4}, AFT shield ${3:X4}.' -f $objectBase, $kills, $shieldFwd, $shieldAft)

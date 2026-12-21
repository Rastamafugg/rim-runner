[CmdletBinding()]
param(
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms'
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildDir = Join-Path $projectRoot 'build'
$luaPath = Join-Path $PSScriptRoot 'verify_mame.lua'
$symbolPath = Join-Path $buildDir 'rimrunner.sym'
$cartridgePath = Join-Path $buildDir 'rimrunner.ccc'
$mameDir = Split-Path -Parent $MamePath
$mameConfigDir = Join-Path $mameDir 'cfg'

if (-not (Test-Path -LiteralPath $MamePath -PathType Leaf)) {
    throw "MAME executable not found: $MamePath"
}
if (-not (Test-Path -LiteralPath $RomPath -PathType Container)) {
    throw "MAME ROM directory not found: $RomPath"
}

& (Join-Path $projectRoot 'build.ps1')
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
    throw "Build failed with exit code $LASTEXITCODE."
}

if (-not (Test-Path -LiteralPath $symbolPath -PathType Leaf)) {
    throw "Build symbol file not found: $symbolPath"
}
if (-not (Test-Path -LiteralPath $cartridgePath -PathType Leaf)) {
    throw "Build cartridge not found: $cartridgePath"
}

$symbols = Get-Content -LiteralPath $symbolPath -Raw
foreach ($expected in @{
    jiffy_tick = '0200'
    frame_count = '0202'
    keys = '0209'
    throttle = '020B'
    flight_step = '020C'
    laser_energy = '020D'
    laser_timer = '020E'
    camera_matrix = '0300'
    objects = '0336'
    ship_pos = '0267'
    MAT_SIZE = '0012'
    OBJ_SIZE = '0014'
    swap_req = '0208'
}.GetEnumerator()) {
    $pattern = '(?m)^' + [regex]::Escape($expected.Key) + '\s+EQU\s+\$' + $expected.Value + '\r?$'
    if ($symbols -notmatch $pattern) {
        throw "Expected symbol $($expected.Key) at `$$($expected.Value) was not found in $symbolPath."
    }
}

$inputSource = Get-Content -LiteralPath (Join-Path $projectRoot 'src\input.asm') -Raw
$bindingChecks = @(
    @{ Name = 'W pitch / Up'; Pattern = '(?m)^\s*FCB\s+\$7F,\$04,PITCH_UP,\$F7,\$08,PITCH_UP\s*;\s*W,\s*Up' }
    @{ Name = 'D roll / Right'; Pattern = '(?m)^\s*FCB\s+\$EF,\$01,ROLL_RIGHT,\$BF,\$08,ROLL_RIGHT\s*;\s*D,\s*Right' }
    @{ Name = 'Q throttle up / E down'; Pattern = '(?m)^\s*FCB\s+\$FD,\$04,THROTTLE_UP,\$DF,\$01,THROTTLE_DOWN\s*;\s*Q,\s*E' }
    @{ Name = 'Space fire'; Pattern = '(?m)^\s*FCB\s+\$7F,\$08,FIRE\s*;\s*Space' }
)
foreach ($binding in $bindingChecks) {
    if (-not [regex]::IsMatch($inputSource, $binding.Pattern)) {
        throw "Expected input binding '$($binding.Name)' was not found in src\input.asm."
    }
}

$screenshotNames = @('verify_boot.png', 'verify_flight.png', 'verify_laser.png', 'verify_orbit.png')
$screenshotPaths = @($screenshotNames | ForEach-Object { Join-Path $buildDir $_ })
foreach ($screenshotPath in $screenshotPaths) {
    $resolvedScreenshot = [IO.Path]::GetFullPath($screenshotPath)
    if (-not $resolvedScreenshot.StartsWith($buildDir, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove screenshot outside the build directory: $resolvedScreenshot"
    }
    Remove-Item -LiteralPath $resolvedScreenshot -Force -ErrorAction SilentlyContinue
}

$mameArguments = @(
    'coco2b'
    '-rompath', $RomPath
    '-ramsize', '16K'
    '-cart', $cartridgePath
    '-video', 'none'
    '-sound', 'none'
    '-nothrottle'
    '-seconds_to_run', '12'
    '-autoboot_delay', '0'
    '-autoboot_script', $luaPath
    '-snapshot_directory', $buildDir
    '-cfg_directory', $mameConfigDir
    '-skip_gameinfo'
)

$previousPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    $mameOutput = & $MamePath @mameArguments 2>&1
    $mameExitCode = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previousPreference
}
$mameOutput | ForEach-Object { Write-Output $_ }
if ($mameExitCode -ne 0) {
    throw "MAME exited with code $mameExitCode."
}
if (($mameOutput -join "`n") -notmatch '(?m)^VERIFY RESULT: PASS\s*$') {
    throw 'MAME did not report VERIFY RESULT: PASS.'
}

Add-Type -AssemblyName System.Drawing
Write-Output 'PNG files:'
foreach ($screenshotPath in $screenshotPaths) {
    if (-not (Test-Path -LiteralPath $screenshotPath -PathType Leaf)) {
        throw "MAME screenshot missing: $screenshotPath"
    }
    $file = Get-Item -LiteralPath $screenshotPath
    if ($file.Length -le 0) {
        throw "MAME screenshot is empty: $screenshotPath"
    }

    $stream = [IO.File]::OpenRead($screenshotPath)
    $image = $null
    try {
        $signature = [byte[]]::new(8)
        if ($stream.Read($signature, 0, $signature.Length) -ne $signature.Length -or
            [Convert]::ToBase64String($signature) -ne 'iVBORw0KGgo=') {
            throw "File does not have a PNG signature: $screenshotPath"
        }
        $stream.Position = 0
        $image = [System.Drawing.Image]::FromStream($stream, $true, $true)
        if ($image.Width -lt 1 -or $image.Height -lt 1) {
            throw "PNG has invalid dimensions: $screenshotPath"
        }
        Write-Output ('{0} ({1} bytes, {2}x{3})' -f $screenshotPath, $file.Length, $image.Width, $image.Height)
    } finally {
        if ($null -ne $image) { $image.Dispose() }
        $stream.Dispose()
    }
}

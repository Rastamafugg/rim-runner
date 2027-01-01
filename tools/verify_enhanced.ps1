[CmdletBinding()]
param(
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms'
)

$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$buildDir = Join-Path $projectRoot 'build'
$cfgDir = Join-Path $buildDir 'verify-enhanced-cfg'
$MamePath = (Resolve-Path -LiteralPath $MamePath).Path
$RomPath = (Resolve-Path -LiteralPath $RomPath).Path

& (Join-Path $projectRoot 'build.ps1')
New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
$previousSymbols = $env:RIMRUNNER_VERIFY_SYMBOLS
try {
    foreach ($machine in @('coco2bh', 'coco3', 'coco3h')) {
        $target = if ($machine -eq 'coco2bh') { 'coco2' } else { 'coco3' }
        $env:RIMRUNNER_VERIFY_SYMBOLS = Join-Path $buildDir "rimrunner-$target.sym"
        $screenshot = Join-Path $buildDir "verify_enhanced_$machine.png"
        if (Test-Path -LiteralPath $screenshot) { Remove-Item -LiteralPath $screenshot }
        $arguments = @(
            $machine, '-rompath', $RomPath,
            '-video', 'none', '-sound', 'none', '-nothrottle', '-seconds_to_run', '22',
            '-autoboot_delay', '0', '-autoboot_script', (Join-Path $PSScriptRoot 'verify_enhanced.lua'),
            '-snapshot_directory', $buildDir, '-cfg_directory', $cfgDir, '-skip_gameinfo'
        )
        if ($target -eq 'coco2') {
            $arguments += @('-ramsize', '16K', '-cart', (Join-Path $buildDir 'rimrunner-coco2.ccc'))
        } else {
            $arguments += @('-ext', 'gmc', '-cart', (Join-Path $buildDir 'rimrunner-coco3.rom'))
        }
        $previousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $output = & $MamePath @arguments 2>&1
            $exitCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousPreference
        }
        $output | Write-Output
        if ($exitCode -ne 0 -or ($output -join "`n") -notmatch '(?m)^ENHANCED RESULT: PASS\s*$') {
            throw "MAME verification failed for $machine (exit code $exitCode)."
        }
        $bytes = [IO.File]::ReadAllBytes($screenshot)
        if ($bytes.Length -le 24 -or [Convert]::ToBase64String($bytes, 0, 8) -ne 'iVBORw0KGgo=') {
            throw "Invalid screenshot: $screenshot"
        }
        Write-Output $screenshot
    }
} finally {
    $env:RIMRUNNER_VERIFY_SYMBOLS = $previousSymbols
}

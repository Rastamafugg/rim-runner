[CmdletBinding()]
param(
    [string]$MamePath = 'D:\retro\coco\mame\mame.exe',
    [string]$RomPath = 'D:\retro\coco\mame\roms',
    [ValidateSet('coco2b', 'coco3', 'coco3h')]
    [string]$Machine = 'coco2b'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$cfg = Join-Path $build "verify-viewport-$Machine-cfg"
$target = if ($Machine -eq 'coco2b') { 'coco2' } else { 'coco3' }
$MamePath = (Resolve-Path -LiteralPath $MamePath).Path
$RomPath = (Resolve-Path -LiteralPath $RomPath).Path

& (Join-Path $root 'build.ps1') -Target $target
New-Item -ItemType Directory -Force -Path $cfg | Out-Null
@"
<mameconfig version="10">
    <system name="$Machine">
        <input>
            <port tag=":ext:multi:switch" type="CONFIG" mask="3" defvalue="3" value="0" />
        </input>
    </system>
</mameconfig>
"@ | Set-Content -LiteralPath (Join-Path $cfg "$Machine.cfg") -Encoding ascii

$previousSymbols = $env:RIMRUNNER_VERIFY_SYMBOLS
$previousDisk = $env:RIMRUNNER_EXPECT_DISK
try {
    $env:RIMRUNNER_VERIFY_SYMBOLS = Join-Path $build "rimrunner-$target.sym"
    $cartridgeName = if ($target -eq 'coco2') { 'rimrunner-coco2.ccc' } else { 'rimrunner-coco3.rom' }
    $cartridge = Join-Path $build $cartridgeName
    $base = @(
        $Machine, '-rompath', $RomPath, '-video', 'none', '-sound', 'none',
        '-nothrottle', '-seconds_to_run', '35', '-autoboot_delay', '0',
        '-autoboot_script', (Join-Path $PSScriptRoot 'verify_viewport.lua'),
        '-cfg_directory', $cfg, '-skip_gameinfo'
    )
    $ramSizes = if ($target -eq 'coco2') { @('16K', '32K') } else { @('512K') }
    foreach ($ram in $ramSizes) {
        $env:RIMRUNNER_EXPECT_DISK = if ($ram -eq '16K') { '0' } else { '1' }
        $arguments = $base + @('-ramsize', $ram)
        if ($ram -ne '16K') {
            $arguments += @(
                '-ext', 'multi', '-ext:multi:slot4', 'fdc',
                '-cart2', $cartridge,
                '-flop1', (Join-Path $build 'rimrunner.dsk')
            )
            if ($target -eq 'coco3') {
                $arguments += @('-ext:multi:slot1', 'gmc')
            } else {
                $arguments += @('-ext:multi:slot4:fdc:wd17xx:0', '35dd')
            }
        } else {
            $arguments += @('-cart', $cartridge)
        }
        $output = & $MamePath @arguments
        $output | Write-Output
        if ($LASTEXITCODE -ne 0 -or ($output -join "`n") -notmatch '(?m)^VIEWPORT RESULT: PASS\s*$') {
            throw "Viewport verification failed on $Machine with $ram RAM."
        }
    }
} finally {
    $env:RIMRUNNER_VERIFY_SYMBOLS = $previousSymbols
    $env:RIMRUNNER_EXPECT_DISK = $previousDisk
}

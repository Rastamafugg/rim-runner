[CmdletBinding()]
param(
    [ValidateSet('all', 'coco2', 'coco3')]
    [string]$Target = 'all'
)

$ErrorActionPreference = 'Stop'
# The shared WSL builder assembles and pads the cartridge banks and builds the disk.
$linuxRoot = & wsl wslpath -a -u ($PSScriptRoot.Replace('\', '/'))
if ($LASTEXITCODE -ne 0 -or -not $linuxRoot) {
    throw 'Unable to resolve the project directory in WSL.'
}

& wsl --cd $linuxRoot python3 -B tools/build_cartridges.py $Target
if ($LASTEXITCODE -ne 0) { throw "Rim Runner build failed with exit code $LASTEXITCODE." }

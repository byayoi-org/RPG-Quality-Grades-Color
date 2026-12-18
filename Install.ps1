#Requires -Version 7.0
# Fresh installs only. Never replace a user's existing copy, config or save.
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$GamePath)
$ErrorActionPreference = 'Stop'
$game = Get-Item -LiteralPath $GamePath
$mods = Join-Path $game.FullName 'mods'
if (!$game.PSIsContainer -or !(Test-Path -LiteralPath $mods -PathType Container)) {
    throw 'Select the game directory containing mods/.'
}
if ((Get-Item -LiteralPath $mods -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'Use the resolved location of the mods directory.'
}
$dest = Join-Path $mods 'quality_colors'
if (Test-Path -LiteralPath $dest) {
    throw 'An existing quality_colors installation was left untouched.'
}
$old = Join-Path $PSScriptRoot 'install-state.json'
if (Test-Path -LiteralPath $old) {
    $record = Get-Content -Raw -LiteralPath $old | ConvertFrom-Json
    if ($record.Status -ne 'Uninstalled' -and $record.GamePath -and [IO.Path]::GetFullPath($record.GamePath) -eq $game.FullName) {
        throw 'Uninstall the previous standalone installation before switching to the mod package.'
    }
}
if ($PSCmdlet.ShouldProcess($dest,'Install RPG Quality Grades (Color)')) {
    $build = & (Join-Path $PSScriptRoot 'Build-Workshop.ps1')
    $temp = Join-Path $mods ('.quality-colors-' + [guid]::NewGuid().ToString('N'))
    $files = Join-Path $PSScriptRoot 'dist/portable/quality_colors'
    Copy-Item -LiteralPath $files -Destination $temp -Recurse
    [IO.Directory]::Move($temp,$dest)
    Write-Output "Installed $dest from $($build.Path)"
}

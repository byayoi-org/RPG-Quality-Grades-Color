#Requires -Version 7.0
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$version = '1.1.0'
$number = 10100
$steamId = '3823329819'
$dist = Join-Path $PSScriptRoot 'dist/portable'
$output = Join-Path $dist 'quality_colors'
$archive = Join-Path $dist "quality_colors-$version.zip"

# Use only files present in the public source tree. A previously installed
# game, native build or Workshop publisher state is never consulted.
$sources = [ordered]@{
    'scripts_modinstalled/quality-colors.lua' = 'scripts/quality-colors.lua'
    'scripts_modinstalled/internal/quality-colors/core.lua' = 'lua/quality-colors/core.lua'
    'scripts_modinstalled/internal/quality-colors/host.lua' = 'lua/quality-colors/host.lua'
    'dfcn-extension.toml' = 'dfcn-extension.toml'
    'dfcn/translations.tsv' = 'dfcn/translations.tsv'
    'README.md' = 'README.md'
    'LICENSE' = 'LICENSE'
}

$info = @(
    '[ID:quality_colors]'
    "[NUMERIC_VERSION:$number]"
    "[DISPLAYED_VERSION:$version]"
    '[EARLIEST_COMPATIBLE_NUMERIC_VERSION:1]'
    '[EARLIEST_COMPATIBLE_DISPLAYED_VERSION:1.0.0]'
    '[AUTHOR:夜葵]'
    '[NAME:RPG Quality Grades (Color)]'
    '[DESCRIPTION:Color item names by quality. Requires DFHack. Optional AnvilWeave integration. Existing worlds supported.]'
    '[STEAM_TITLE:RPG Quality Grades (Color)]'
    '[STEAM_DESCRIPTION:按品质为物品名称配色，神器带炫彩动画。需要 DFHack，可选接入 AnvilWeave。Item quality colors and animated artifacts. Requires DFHack. AnvilWeave is optional.]'
    '[STEAM_TAG:mod]'
    '[STEAM_TAG:dfhack]'
    '[STEAM_TAG:UI]'
    '[STEAM_TAG:Quality of Life]'
    "[STEAM_FILE_ID:$steamId]"
) -join "`n"

function Assert-PlainPath([string]$Path) {
    while ($Path -and $Path -ne $PSScriptRoot) {
        if (Test-Path -LiteralPath $Path) {
            $file = Get-Item -LiteralPath $Path -Force
            if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Unexpected link in package path: $Path"
            }
        }
        $Path = Split-Path -LiteralPath $Path
    }
}

# Reject an unexpected package before updating any files.
Assert-PlainPath $archive
Assert-PlainPath $output
if (Test-Path -LiteralPath $output) {
    foreach ($file in Get-ChildItem -LiteralPath $output -Force -Recurse) {
        Assert-PlainPath $file.FullName
        if ($file.PSIsContainer) { continue }
        $name = [IO.Path]::GetRelativePath($output, $file.FullName).Replace('\','/')
        if ($name -ceq 'info.txt') {
            $existing = [IO.File]::ReadAllText($file.FullName)
            $ids = [regex]::Matches($existing, '\[STEAM_FILE_ID:([^\]]*)\]')
            if ($ids.Count -ne 1 -or $ids[0].Groups[1].Value -ne $steamId) {
                throw 'Unexpected Workshop item in the portable output folder.'
            }
        } elseif ($name -cnotin $sources.Keys) {
            throw "Unexpected file in the portable output folder: $name"
        }
    }
}

$payload = [ordered]@{'info.txt' = [Text.Encoding]::UTF8.GetBytes($info + "`n")}
foreach ($entry in $sources.GetEnumerator()) {
    $file = Join-Path $PSScriptRoot $entry.Value
    Assert-PlainPath $file
    $payload[$entry.Key] = [IO.File]::ReadAllBytes($file)
}

[void][IO.Directory]::CreateDirectory($output)
$temporary = "$archive.$([guid]::NewGuid()).tmp"
try {
    $zip = [IO.Compression.ZipFile]::Open($temporary, 'Create')
    try {
        foreach ($file in $payload.GetEnumerator()) {
            $path = Join-Path $output $file.Key
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            $pending = "$path.$([guid]::NewGuid()).tmp"
            try {
                [IO.File]::WriteAllBytes($pending, $file.Value)
                [IO.File]::Move($pending, $path, $true)
            } finally {
                if ([IO.File]::Exists($pending)) { [IO.File]::Delete($pending) }
            }
            $entry = $zip.CreateEntry('quality_colors/' + $file.Key)
            $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
            $stream = $entry.Open()
            try { $stream.Write($file.Value, 0, $file.Value.Length) }
            finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }
    [IO.File]::Move($temporary, $archive, $true)
} finally {
    if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
}
Get-FileHash -LiteralPath $archive -Algorithm SHA256

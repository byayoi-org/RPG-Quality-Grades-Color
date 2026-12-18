#Requires -Version 7.0
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$builder = Join-Path $root 'Build-Workshop.ps1'
$dist = Join-Path $root 'dist/portable'
$archive = Join-Path $dist 'quality_colors-1.1.2.zip'
$expected = @{
    'quality_colors/info.txt' = $null
    'quality_colors/scripts_modinstalled/quality-colors.lua' = 'scripts/quality-colors.lua'
    'quality_colors/scripts_modinstalled/internal/quality-colors/core.lua' = 'lua/quality-colors/core.lua'
    'quality_colors/scripts_modinstalled/internal/quality-colors/host.lua' = 'lua/quality-colors/host.lua'
    'quality_colors/dfcn-extension.toml' = 'dfcn-extension.toml'
    'quality_colors/dfcn/translations.tsv' = 'dfcn/translations.tsv'
    'quality_colors/README.md' = 'README.md'
    'quality_colors/LICENSE' = 'LICENSE'
}

$first = & $builder
$second = & $builder
if ($first.Hash -ne $second.Hash) { throw 'Repeat build changed the archive.' }
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
    foreach ($entry in $zip.Entries) {
        $name = $entry.FullName
        if ($name -cnotin $expected.Keys) { throw "Unexpected or duplicate file: $name" }
        $stream = $entry.Open()
        try { $hash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
        finally { $stream.Dispose() }
        $path = Join-Path $dist $name
        if ($hash -ne (Get-FileHash -LiteralPath $path).Hash) { throw "Staged file mismatch: $name" }
        if ($expected[$name]) {
            $original = Join-Path $root $expected[$name]
            if ($hash -ne (Get-FileHash -LiteralPath $original).Hash) { throw "Source mismatch: $name" }
        }
        $expected.Remove($name)
    }
    if ($expected.Count) { throw "Missing package files: $($expected.Keys -join ', ')" }
} finally { $zip.Dispose() }

$info = Get-Content -LiteralPath (Join-Path $dist 'quality_colors/info.txt') -Encoding utf8
foreach ($line in @('[ID:quality_colors]', '[NUMERIC_VERSION:10102]', '[DISPLAYED_VERSION:1.1.2]',
        '[AUTHOR:夜葵]', '[NAME:RPG Quality Grades (Color)]', '[STEAM_FILE_ID:3823329819]')) {
    if ($line -cnotin $info) { throw "Missing metadata: $line" }
}
$extension = Get-Content -LiteralPath (Join-Path $dist 'quality_colors/dfcn-extension.toml')
if ('version = 10102' -notin $extension) { throw 'DFCN extension version mismatch.' }
Write-Output "PASS portable tree, source hashes, metadata and repeat build. SHA-256 $($second.Hash)"

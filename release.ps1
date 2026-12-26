# release.ps1 - builds, and makes the release: disks that start T-COPY by themselves, without TIKO.
#
#   release\T-COPY-90.dsk    90 KB (one side, 40 tracks, single density)
#   release\T-COPY-200.dsk   200 KB (one side, 40 tracks)
#   release\T-COPY-400.dsk   400 KB (two sides, 40 tracks)
#   release\T-COPY-800.dsk   800 KB (two sides, 80 tracks)
#   release\Guide.pdf        how to use it, from README.md
#   release\T-COPY.zip       all of these
#
#   .\release.ps1                  if the disks or the guide have changed since the last
#                                  release, the last number of the version is one higher
#   .\release.ps1 -Version 1.1.0   gives it this version
#
# VERSION has the version, and under it a checksum of what was released as that version.
# Commit it with the release.
# Test: python tests\copy\run.py release_
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot; $build = "$root\build"; $out = "$root\release"; $sizes = 90, 200, 400, 800

function Checksum {
    $files = @($sizes | ForEach-Object { "$build\tcopy$_.dsk" }) + "$root\docs\images\screen.png"
    $all = ($files | ForEach-Object { (Get-FileHash $_ -Algorithm SHA256).Hash }) -join ""
    $all += ([IO.File]::ReadAllText("$root\README.md") -split "\n## Building it")[0]       # the guide
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($all))).ToLower()
}
function Save($lines) { [IO.File]::WriteAllText("$root\VERSION", ($lines -join "`n") + "`n") }

$old, $released = @(Get-Content "$root\VERSION")
$new = $old
if ($Version) { $new = $Version } else {
    & "$root\build.ps1"
    if ($released -and (Checksum) -ne $released) {
        $n = $old.Split("."); $new = "$($n[0]).$($n[1]).$([int]$n[2] + 1)"
    }
}
if ($new -ne $old -or $Version) { Save @($new); & "$root\build.ps1" }

New-Item -ItemType Directory -Force $out | Out-Null
$made = @()
foreach ($size in $sizes) {
    $disk = "$out\T-COPY-$size.dsk"
    Copy-Item "$build\tcopy$size.dsk" $disk -Force
    $made += $disk
}
& python -I "$root\tools\make-guide.py"; if ($LASTEXITCODE) { throw "guide failed" }
$made += "$out\Guide.pdf"
Compress-Archive -Path $made -DestinationPath "$out\T-COPY.zip" -Force
Save @($new, (Checksum))
Write-Host "OK: release\T-COPY.zip, version $new$(if ($new -ne $old) { " (was $old)" })"

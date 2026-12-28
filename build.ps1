# build.ps1 - builds build\TCOPY.COM, disks that start it by themselves (build\tcopy90.dsk,
# tcopy200.dsk, tcopy400.dsk, tcopy800.dsk), build\DT.COM (the disk driver's test program),
# and build\test.dsk, a TIKO disk with both programs.
#
# It needs Python 3 with Pillow, and z88dk in C:\z88dk\bin or $env:Z88DK_BIN. A 400 KB TIKO
# disk, which is not part of T-COPY, has to be put in first: dsk\base400.dsk, for test.dsk.
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot; $out = "$root\build"
$z88dk = if ($env:Z88DK_BIN) { $env:Z88DK_BIN } else { "C:\z88dk\bin" }
$env:PATH = "$z88dk;$env:PATH"
New-Item -ItemType Directory -Force $out | Out-Null
Remove-Item "$out\dt*", "$out\tcopy*", "$out\boot.*", "$out\test.dsk" -Force -ErrorAction SilentlyContinue

& python -I "$root\tools\make-gfx.py"; if ($LASTEXITCODE) { throw "graphics failed" }
& python -I "$root\tools\make-text.py"; if ($LASTEXITCODE) { throw "texts failed" }
$src = @("main", "copy", "swap", "files", "clock", "screen", "video", "keyboard", "pages", "format" | ForEach-Object { "$root\src\tcopy\$_.asm" }) + "$root\src\disk\fdc.asm", "$root\src\disk\detect.asm", "$out\gfx\look.asm", "$out\gfx\text.asm"
& z88dk-z80asm -b -m "-I$root\src" "-o$out\tcopy.bin" @src
if ($LASTEXITCODE) { throw "assembly failed" }
# The variables come last and are not in the file.
$map = Get-Content "$out\tcopy.map"
function Symbol($name) { [Convert]::ToInt32((($map -match "^$name\s")[0] -replace '^.*= \$(\w+).*$', '$1'), 16) }
$bss = Symbol "__bss_head"; $end = Symbol "__bss_tail"; $low = Symbol "__disk_data_tail"
if ((Symbol "__disk_bss_tail") -gt 0x100) { throw "the driver's variables do not fit" }
if ($end -gt 0xE000) { throw "the program is too big: it ends at $('{0:X}' -f $end)" }
if ($low -gt 0x6000 -or $low + $bss - 0x8000 -gt 0x8000) { throw "the lower part is too big: it ends at $('{0:X}' -f $low)" }
# Copying with one drive: the slots of 512 bytes that are left, and 32 more in video RAM. A track is ten.
$slots = [Math]::Floor((0x7E00 - $low) / 512) + [Math]::Floor((0xE000 - $end) / 512) + 32
if ($slots -gt 112) { throw "SLOTS in tcopy.inc has no room for $slots slots" }
if ($slots -lt 110) { throw "copying with one drive has too little memory: $slots slots" }
$com = [IO.File]::ReadAllBytes("$out\tcopy_boot.bin") + [IO.File]::ReadAllBytes("$out\tcopy_code.bin")[0..($bss - 0x8001)]
[IO.File]::WriteAllBytes("$out\TCOPY.COM", $com)
Remove-Item "$out\tcopy*.bin", "$out\gfx\*.o"

& z88dk-z80asm -b -m "-o$out\boot.bin" "$root\src\boot\boot.asm"
if ($LASTEXITCODE) { throw "assembly failed" }
& python -I "$root\tools\make-disks.py"; if ($LASTEXITCODE) { throw "disk image failed" }

$src = "test\dt", "disk\fdc", "disk\detect" | ForEach-Object { "$root\src\$_.asm" }
& z88dk-z80asm -b -m "-I$root\src" "-o$out\dt.bin" @src
if ($LASTEXITCODE) { throw "assembly failed" }
Get-ChildItem "$root\src" -Recurse -Filter *.o | Remove-Item
Remove-Item "$out\dt.bin", "$out\boot.*"; Move-Item "$out\dt_code.bin" "$out\DT.COM"

Copy-Item "$root\dsk\base400.dsk" "$out\test.dsk"
foreach ($f in "TCOPY.COM", "DT.COM") {
    & python -I "$root\tools\dsk-addfile.py" "$out\test.dsk" "$out\$f" --name $f --replace | Out-Null
    if ($LASTEXITCODE) { throw "disk image failed" }
}
Write-Host "OK: TCOPY.COM $($com.Length) bytes, 0100-$('{0:X}' -f $low) and 8000-$('{0:X}' -f $end), $slots slots. DT.COM $((Get-Item "$out\DT.COM").Length) bytes"

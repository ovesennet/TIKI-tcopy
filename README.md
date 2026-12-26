# T-COPY

A disk copier for the TIKI-100, in the style of X-Copy on the Amiga. It copies, formats and checks disks of 90, 200, 400
and 800 KB, with two drives or with one, and can copy a small disk to a bigger one. It is worked with the keyboard, in 16
or 4 colours.

![](docs/images/screen.png)

## Starting it

T-COPY has a start disk of its own for each size, in `T-COPY.zip`. There is no TIKO on them.

| Disk | For |
| --- | --- |
| `T-COPY-90.dsk` | Single-sided drive, single density |
| `T-COPY-200.dsk` | Single-sided drive: the standard machine |
| `T-COPY-400.dsk` | Double-sided drive, 40 tracks |
| `T-COPY-800.dsk` | Double-sided drive, 80 tracks |

Put the disk in A: and start the TIKI. From TIKO, the program is `TCOPY`, or `TCOPY 4` to start in 4 colours. It is the
only file on the disks, `TCOPY.COM`, and can be copied to any TIKO disk.

`Q` leaves T-COPY. It starts the TIKI again from the disk in A:.

## Copying a disk

**With two drives**

1. Take out the start disk, if its drive is needed, and put the disks in the drives.
2. Press `S` until the upper lamp is lit at the source's drive, and `T` until the lower one is at the target's.
3. Press `G`. If there is something on the target, T-COPY asks before it erases it.

**With one drive**

1. Press `S` and `T` until both lamps are lit at the same drive.
2. Press `G`, and change the disk each time T-COPY asks for it. If the wrong disk is put in, it says so.

The size is found automatically. Cover the notch on the source disk, so that nothing can be written to it.

**To a bigger disk**: press the right arrow until TARGET is underlined, and up until it shows 200, 400 or 800. The new disk
has the same files and more free space, and starts the TIKI if the source has TIKO 4.01, TIKO 2.08 or KP/M 1.17. A copy
of T-COPY's own disk in a bigger size does not start: use the start disk of that size.

## Formatting a disk

1. Press `F`, and then `A` or `B` for the drive.
2. Choose the size and verify with the arrows: up and down go between them, left and right change them. The page shows
   what a disk of that size is like.
3. Press `G`. If there is something on the disk, T-COPY asks before it erases it.
4. When the disk is done, put in another one and press `Y` to format that too, or `N` to end.

`BRYT` goes back without formatting, and stops it when it has begun.

## Modes

Space goes to the next one.

| Mode | What |
| --- | --- |
| COPY | Copies the whole disk |
| USED | Copies only what has files, and formats the rest. Faster, and with one drive fewer disk changes |
| FORMAT | Makes an empty disk of the size in TARGET. **Erases the disk** |
| CHECK | Reads the source and shows the bad tracks. Writes nothing |

## Keys

| Key | Action |
| --- | --- |
| Left, right | Choose a field |
| Up, down | Change it |
| Space | Next mode. At a disk change: go on |
| `S`, `T` | Source and target drive |
| `V` | Verify on or off |
| `G`, `R` | Go, and do the same again |
| `F` | Format a disk |
| `BRYT` | Stop. From help, disk info and the list: back to the grid |
| `L` | List of the tracks with errors |
| `I` | Disk info: what is in the two drives |
| `H` or `HJELP` | Help, four pages |
| `C` | 16 or 4 colours |
| `D` | Dark red colours on or off, only in 16 |
| `Q` | Quit |

## Errors

Each track gets a green `0` when it is good, and a red number when it is not. A `-` is a track without files.

| Number | What is wrong |
| --- | --- |
| 1 | Some of the sectors are missing |
| 2 | The track is not formatted |
| 3 | A sector has a header but no data |
| 4 | Bad checksum in a header |
| 5 | A header with the wrong track, side or size |
| 6 | Bad checksum in the data |
| 7 | The drive or the controller |
| 8 | The target is not the same as what was written |

T-COPY tries many times by itself, and then asks:

- `R` tries again. Cleaning the disk or the drive can help.
- `S` skips the track, and `A` this one and all later ones. As much as possible of a skipped track is copied.
- `BRYT` stops.

## The disk files

A `.dsk` file has the sectors in order: track 0 side 0, track 0 side 1, track 1 side 0 and so on, with sector 1 first.

| Disk | Tracks | Sides | Sectors | Bytes | Density |
| --- | --- | --- | --- | --- | --- |
| 90 KB | 40 | 1 | 18 | 128 | Single (FM) |
| 200 KB | 40 | 1 | 10 | 512 | Double (MFM) |
| 400 KB | 40 | 2 | 10 | 512 | Double (MFM) |
| 800 KB | 80 | 2 | 10 | 512 | Double (MFM) |

To get one onto a floppy, start the TIKI from the file on a floppy emulator, and copy it to a real disk with T-COPY.

## Building it

T-COPY is built on Windows, with PowerShell 7. It needs:

- Python 3 with Pillow
- [z88dk](https://z88dk.org) in `C:\z88dk`, or its `bin` folder in `Z88DK_BIN`
- the TIKI's ROM `tikirom-2.03w.u10` in `roms\tiki100`. The letters on the screen are taken from it
- a 400 KB TIKO disk, `dsk\base400.dsk`

The ROM and the TIKO disk are not included.

```powershell
.\build.ps1
```

This makes `TCOPY.COM` and the start disks in `build`. `release.ps1` also makes the guide, with Microsoft Edge, and puts
everything in `release` with a version number.

The tests run T-COPY in [MAME](https://www.mamedev.org), from `C:\mame287\mame.exe` or the path in `MAME`. They also need the
ROM `53ls140.u4` in `roms\tiki100`:

```powershell
python tests\screen\run.py
python tests\copy\run.py
python tests\disk\run.py
```

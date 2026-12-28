# T-COPY

A disk copier for the TIKI-100, in the style of X-Copy on the Amiga. It copies, formats and checks disks of 90, 200, 400
and 800 KB, with two drives or with one, and can copy a small disk to a bigger one. It is worked with the keyboard.

![](docs/images/screen.png)

## Starting it

T-COPY has a start disk of its own for each size, in `T-COPY.zip`. There is no TIKO on them.

| Disk | For |
| --- | --- |
| `T-COPY-90.dsk` | Single-sided drive, single density |
| `T-COPY-200.dsk` | Single-sided drive: the standard machine |
| `T-COPY-400.dsk` | Double-sided drive, 40 tracks |
| `T-COPY-800.dsk` | Double-sided drive, 80 tracks |

Put the disk in A: and start the TIKI. From TIKO, the program is `TCOPY`. It is the only file on the disks,
`TCOPY.COM`, and can be copied to any TIKO disk.

`Q` leaves T-COPY. It starts the TIKI again from the disk in A:.

## Copying a disk

**With two drives**

1. Take out the start disk, if its drive is needed, and put the disks in the drives.
2. Press `S` until the upper lamp is lit at the source's drive, and `T` until the lower one is at the target's.
3. Press `G`. If there is something on the target, T-COPY asks before it erases it.

T-COPY reads up to 40 KB, which is 8 full tracks, writes them in a row, and goes back for more. That way it seldom has to
change between the drives. A full disk takes about this long, with verify. The drives can add a little:

| Disk | Time |
| --- | --- |
| 200 KB | 0:51 |
| 400 KB | 1:32 |
| 800 KB | 3:00 |

**With one drive**

1. Press `S` and `T` until both lamps are lit at the same drive.
2. Press `G`, and change the disk each time T-COPY asks for it. If the wrong disk is put in, it says so.

T-COPY then holds up to 56 KB at a time, 16 KB of it in graphics memory where it does not show. Empty sectors take no room, so
these are the most disks that have to be put in, for a disk that is completely full:

| Disk | Disks put in |
| --- | --- |
| 90 KB | 4 |
| 200 KB | 8 |
| 400 KB | 16 |
| 800 KB | 30 |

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
| `Q` | Quit |

## The grid

There is a cell for each track, on both sides of the disk.

| In the cell | What |
| --- | --- |
| `R` | The track is being read, or is in memory and not written yet |
| `W` | It is being written |
| `V` | It is being compared with the original |
| `0` | It is good |
| `1` to `8` | It has an error |
| `-` | There are no files on it |

If a copy is stopped, the tracks that were only in memory are not on the target.

## Errors

The red number in the grid tells what is wrong with the track:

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

## T-COPY compared to RÅKOPI

RÅKOPI is the disk copier on the TIKO disk. Both programs copied the same disks with one drive, in MAME. Swaps are how many
times a disk is put in, the first one too. The time is only the work, not the changing of disks.

| Disk | In use | RÅKOPI swaps | T-COPY swaps | RÅKOPI time | T-COPY time |
| --- | --- | --- | --- | --- | --- |
| 200 KB | Full | 10 | **8** | 1:00 | 1:04 |
| 200 KB | Half | 10 | **4** | 1:00 | 0:52 |
| 200 KB | 20 % | 10 | **2** | 1:00 | 0:47 |
| 400 KB | Full | 20 | **16** | 1:44 | 2:02 |
| 400 KB | Half | 20 | **8** | 1:44 | 1:40 |
| 400 KB | 20 % | 20 | **4** | 1:44 | 1:29 |
| 800 KB | Full | 40 | **30** | 3:28 | 4:06 |
| 800 KB | Half | 40 | **16** | 3:28 | 3:21 |
| 800 KB | 20 % | 40 | **6** | 3:28 | 2:54 |

RÅKOPI is version 1.3, from TIKO 4.01. The rest of the half and 20 % disks has never been used. Erased files count as in use,
but USED leaves them out.

T-COPY can also:

- find the size of the disk by itself. RÅKOPI is told with options, such as `DD ET DS`
- copy only the tracks with files, with USED
- see that the wrong disk is in the drive, before anything is written to it
- ask before it erases a disk that is not empty
- compare what it has written with the original, byte for byte. RÅKOPI only checks that it can be read
- show each track, and what is wrong with it, and try again, skip it or go on
- finish the copy when a part of the target is bad. RÅKOPI stops
- copy a small disk to a bigger one
- format disks, check them, and show what is on them
- start without TIKO, from its own disk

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
- a 400 KB TIKO disk, `dsk\base400.dsk`, for the test disk. It is not included

```powershell
.\build.ps1
```

This makes `TCOPY.COM` and the start disks in `build`. `release.ps1` also makes the guide, with Microsoft Edge, and puts
everything in `release` with a version number.

The tests run T-COPY in [MAME](https://www.mamedev.org), from `C:\mame287\mame.exe` or the path in `MAME`. They also need the
TIKI's ROMs, `tikirom-2.03w.u10` and `53ls140.u4`, in `roms\tiki100`. These are not included either:

```powershell
python tests\screen\run.py
python tests\copy\run.py
python tests\disk\run.py
```

# Couch Plays NES carts

The four NES games made for Couch Plays, where friends play retro games together in the browser with
rollback netplay. Written in 6502 assembly for ca65/ld65 (cc65), each one an NROM-128 cart
(16 KiB PRG, 8 KiB CHR). **MIT** (`LICENSE`): fork them, change them, bring them back and play.

| Cart | Players | Source |
| --- | --- | --- |
| Light Cycles | 2-4 (Four Score) | `src/lightcycles/` |
| Pong | 2 | `src/pong/` |
| 100 Eyes | 1 | `src/eyes/` |
| Couch Diver | 1 | `src/diver/` |

`src/common/` is shared by all four: the runtime (reset, NMI, controllers, VRAM update buffer), the
font and tiles (`chr.s`) and the linker config (`nrom.cfg`).

## Build

```sh
./build.sh          # in Docker (Debian trixie's cc65 2.19) -> dist/<cart>.nes
make                # or with cc65 installed locally
```

The carts are deterministic builds (ld65 writes no paths or dates into the ROM), so with cc65 2.19 you
get exactly the files Couch Plays serves:

| File | sha1 |
| --- | --- |
| `dist/lightcycles.nes` | `8aa7509e08a0f98e573c09f39df0e25eb5cfe114` |
| `dist/pong.nes` | `bf43d5128ed0a472e1c5cd30b61540099de08df0` |
| `dist/eyes.nes` | `bc8325c7df2035458e2c173e679364726a1ec92d` |
| `dist/diver.nes` | `78c842b9ecd95886fc4d2b46c6638f2a6764af50` |

## Graphics data

The `.s` files marked "GENERATED" are written by the Python scripts in `tools/` (run them from this
directory, for example `python3 tools/mkchr.py > src/common/chr.s`; each script says what it writes).
The generated files are committed, so building needs only cc65.

## Notes

- **100 Eyes** is an NES version of computermouth's raylib game jam entry of the same name
  (https://github.com/computermouth/tj256-100-eyes): its rules and look, redrawn for the NES by
  `tools/mkeyes.py` (nothing is copied pixel for pixel); the 6502 code and the sounds are new.
- **Result block:** Pong and Light Cycles keep the match state (game over, winner, scores) in a fixed
  8-byte block of RAM that the Couch Plays web app can read (`RESULT-BLOCK.md`). The one-player carts
  don't report results.
- Every cart is deterministic (RAM cleared at reset; randomness comes only from frame counts and
  input), which rollback netplay needs: every player's machine must compute the same frames.

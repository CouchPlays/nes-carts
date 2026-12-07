# Result block

> **Obsolete since 1.12.** Leagues and match history were removed, and the
> server no longer reads or accepts results. The carts still write the block,
> so the layout below stays for reference. The web client may read only the
> game-over flag (`$07F2`), to end a match for `everyone` seat rotation; no
> scores are sent anywhere.

The two-player demo carts (`lightcycles.nes`, `pong.nes`) keep a fixed 8-byte block in
work RAM, readable straight from the
emulator's `wram()` (CPU addresses $07F0-$07F7, offsets 0x7F0-0x7F7 of the
2 KB work RAM). Nothing else in either cart uses these bytes.

| Address | Meaning |
| --- | --- |
| `$07F0` | `$43` (`'C'`), magic, written at reset and never changed |
| `$07F1` | `$4C` (`'L'`), magic |
| `$07F2` | Game over: `0` on the title and during a match; `1` from the frame the match winner is decided (Light Cycles: first to 5 round wins; Couch Pong: first to 7 points), held through the "PLAYER n WINS" screen |
| `$07F3` | Winning seat `0`-`3` (P1-P4), `$FF` while there is no winner |
| `$07F4`-`$07F7` | Match score for P1-P4 (round wins / points); `0` for seats not in the game (Pong only uses P1/P2). Updated the frame a point is scored, frozen on game over |

Lifecycle:

- Reset: magic written; flag `0`, winner `$FF`, scores `0`.
- A new match starts (Light Cycles: START/auto-start on the join screen;
  Pong: both players joined): flag `0`, winner `$FF`, scores `0`.
- During play the scores mirror the on-screen HUD.
- Match decided: winner and flag set in the same frame; the scores already
  hold the final values.
- Back to the title (START on the "PLAYER n WINS" screen): cleared again in
  the frame the title state is entered.

A draw round in Light Cycles scores nobody.

**100 Eyes (one player, `eyes.nes`).** Since 1.12 it never writes the
block: it keeps the reset values (magic, flag `0`, winner `$FF`, scores `0`)
for the whole power-on, since score recording for one-player games was removed. (The 1.11 build,
`dist/legacy/eyes-e64c96af.nes`, reported eyes destroyed as P1's score.)

The block is ordinary RAM, so it
is part of save states and rollback snapshots and stays deterministic.
`test/` asserts all of the above (`cargo run --release` in `roms/test`).

# Fixes to MAME found by Coinmates

Coinmates is rollback netplay for MAME's co-op arcade games. Rollback only works if every player's copy of MAME, going back to a saved state and playing the same inputs again, ends up exactly where the others are, down to the last bit, and keeps getting there for hours. So Coinmates saves and loads the whole state many times a second and compares the players' states all the time. That is a very strict test of MAME's save states and of its determinism, and it found bugs in MAME itself: data missing from save states, members that start from whatever was in memory, state that depends on what was drawn or on how the scheduler sliced time.

These bugs matter without netplay too: a save state that doesn't restore the game exactly, a game that doesn't start the same way twice, an input recording (`-playback`) that goes another way on another machine. This page explains how we found and checked them, and lists the pull requests that offer the fixes to MAME, rewritten on MAME's current master and in MAME's style.

## How we found them

All in Coinmates, on the 256 co-op sets it ships, at 2 and at 4 players:

- **The players' states, compared.** In a session every player hashes the whole save state every 30 frames and the hashes are compared. Test sessions run 2 to 4 instances on one machine with a deterministic bot as players, over simulated networks (delay, jitter, loss), and over real ones.
- **A sync test, as GGPO's.** On every frame, go back 1 or 8 frames, run them again with the same inputs, and compare the state with the one of the first pass.
- **Starts with different memory.** The same set started several times with the heap filled with a different byte each time (`MALLOC_PERTURB_`): a member nobody initialised takes the fill, and the states differ from the first frame.
- **Different systems.** The same session on Linux, on Windows (under Wine) and on macOS, compared hash by hash.

Every difference was followed to the item of the state that differed, then to the code. Every set had to pass all of this before Coinmates listed it.

## How to check them in plain MAME

[`netplay/upstream/dethash.sh`](netplay/upstream/dethash.sh) needs only a MAME build, the ROMs, and Linux with glibc. It runs each set three times from power-on, the second and third with the heap filled with a different byte, and at a few frames a Lua script ([`statehash.lua`](netplay/upstream/statehash.lua)) dumps every save state item by name; [`sets.txt`](netplay/upstream/sets.txt) lists the 256 sets. The three runs should be identical; the script lists the items that are not. Options make the runs harder to pass:

- `BOT=1`: the script plays (coins, starts, joystick and buttons that depend only on the set and the frame), rather than leaving the game in attract mode;
- `RELOAD=16 BACK=8`: the second and third runs save the state every 16 frames and load it back 8 frames later, playing those frames again, as rollback netplay does, so what a load loses shows (loaded right after the save, what is missing would still hold almost the same value); with the bot, no reload spans the frames where it presses coins and starts, as the countdown of a `PORT_IMPULSE` input is not in save states;
- `FRESH=601`: a fourth run starts MAME again and loads the state the first run saved at frame 601, so what a load leaves as it was at power-on shows;
- `FRAMESKIP=3`: they skip drawing, so what depends on drawing shows; `IGNORE` leaves out the three items that drawing keeps from frame to frame and the game never reads (the expression is in the script).

```
ROMPATH=/path/to/roms netplay/upstream/dethash.sh ./mame current netplay/upstream/sets.txt
ROMPATH=/path/to/roms BOT=1 RELOAD=16 BACK=8 FRESH=601 FRAMESKIP=3 IGNORE='...' STATE_FRAMES='601 1202 1803 2407 3006 3607' \
  netplay/upstream/dethash.sh ./mame current netplay/upstream/sets.txt
```

## The pull requests

| | What | Pull request |
|---|---|---|
| 1 | [Data missing from save states](#1-data-missing-from-save-states) | [mamedev/mame#17101](https://github.com/mamedev/mame/pull/17101) |
| 2 | [State saved before anything initialises it](#2-state-saved-before-anything-initialises-it) | [mamedev/mame#17100](https://github.com/mamedev/mame/pull/17100) |
| 3 | [Video: state that depends on drawing, or differs after a load](#3-video-state-that-depends-on-drawing-or-differs-after-a-load) | [mamedev/mame#17102](https://github.com/mamedev/mame/pull/17102) |
| 4 | [Core: identical runs give identical save states](#4-core-identical-runs-give-identical-save-states) | [mamedev/mame#17103](https://github.com/mamedev/mame/pull/17103) |
| 5 | [ymfm (its own repository): state missing from its save states](#5-ymfm-state-missing-from-its-save-states) | [aaronsgiles/ymfm#86](https://github.com/aaronsgiles/ymfm/pull/86) |

### 1. Data missing from save states

State that a load lost, or rebuilt as something other than what was running: the value last written to each input port's output and write fields (an EEPROM clock could gain or lose an edge), the K054539 channel positions, the YM2151 reset line, POKEY output, VLM5030 interpolation, Votrax clocks, the PSX SPU voices and sample cache, the PSX counters and SIO timers adjusted again on load, the SH7604 interrupt vector (hidden by a member of the same name) and DMA, the whole DS2404, `start_raw()` samples (tmnt's title music), mitchell's banks and skykid's IRQ masks. In Coinmates these showed up as desyncs in `xmen`, `dino`, `p47`, `soldivid`, `rdft`, `raystorm`, `gdarius2` and others.

Checked with the bot, rollbacks of 8 frames every 16, a fresh load and frameskip, on top of the second pull request: some device item differs in **73** sets without the pull request, in **61** with it. The 12 it fixes are `xmen` (whose sound CPU took another path after a load), `bucky`, `moomesa`, `xexex`, `gauntlet`, `gaunt2`, `raystorm`, `gdarius2`, `salamand`, `wow`, `spang` and `slammast` (and `dino`'s EEPROM); the 61 left are for the other pull requests. The SH7604, DS2404, samples and skykid fixes do not show in this test: they were found by the sync test, rolling back on every frame for ten minutes, and by players joining a session in progress, which loads the host's state in a newly started MAME.

### 2. State saved before anything initialises it

Members registered in save states that nothing sets before the first save. Fixed in the Z80, i386 (x87 selectors), 68000 (FPU data registers, MMU page cache, rerun list), PSX (CPU registers and caches, GTE, DMA, MDEC, GPU, SPU), TMS57002, uPD7725, Z180 and its ASCI, ICS2115, POKEY, TMS5220, Imagetek I4100, Intel flash, `device_rom_interface`, DECO16IC, Seibu COP, DCS, the Neo Geo memory card and the PVC protection. The PSX SPU cleared only half of its registers on reset. The DS2404 took its start time from the host's clock rather than from the machine's, so input playback did not give the same time again.

Most of them only make the states differ while the games play the same: the Z80's data latches alone differ in 121 of the 256 sets, the Neo Geo memory card's data in 35 when no card is inserted. Some change what the game does: the Z180's ASCI could start its receive timer from leftover memory (`cadash`).

Checked with `dethash.sh` on the 256 sets: on MAME's master of 4 December 2026, some device item differs between the runs in **188** sets; with the pull request, in **4**: `narc` and `smashtv`, for their graphics region, which is the third pull request's, and `raystorm` and `gdarius2`, for the SPU's packet buffer, scratch space that the first pull request stops saving. With the bot playing for a minute: **179** and **3**.

### 3. Video: state that depends on drawing, or differs after a load

Drawing that changed the machine: `machine().rand()` used for noise on screen (tecmo_mix, macrossp), the System 16A sprite chip writing back to sprite RAM (now always drawn). Scratch space of drawing saved, so that the state depended on which frames were drawn: sprite and vector state (vsystem, vector), the psikyosh z-buffer, the raiden2 bitmaps, the CPS1/CPS2 last sprite offset and the Cave sprite bank. State that a load computed and the running machine did not, or not the same way: deco_ace palette, tc0110pcr pens, tc0480scp scroll values, k056832 page layout. And midyunit's 8 MB graphics regions, filled only in part and not cleared.

Checked with the bot, rollbacks, a fresh load and frameskip, on top of the first two pull requests: some device item differs in **61** sets without the pull request, in **22** with it: ymfm (20, the fifth pull request) and the scheduler (`joemacr`, `btoads`, the fourth).

### 4. Core: identical runs give identical save states

The scheduler's quantum list (temporary boosts around handshakes between CPUs) was not saved, so a load changed how the CPUs interleaved; inactive timers saved an index that depended on their history or on uninitialised memory; `spin_until_time` took its trigger from a counter shared by all devices; the TMS34010 kept the leftover cycles of its last blit; stream output buffers kept stale samples past the live ones.

Checked with the bot, on top of the first three pull requests: without this one, some of the machine's own items differ between runs in all 256 sets (about 150 per set); with it, **all 256 sets give identical save states, byte for byte**. With rollbacks, a fresh load and frameskip, the sets where some device item differs go from **22** to **20**, all for ymfm (the fifth pull request).

### 5. ymfm: state missing from its save states

For [ymfm](https://github.com/aaronsgiles/ymfm), which MAME keeps a copy of in `3rdparty/ymfm`. The OPM and OPZ noise LFO waveform is filled in as the LFO runs, so it is state, not a constant table; the PCM engine (YMF278B) did not save its registers, and after a load it now prepares every channel again.

Checked with the bot, rollbacks, a fresh load and frameskip, on top of the four MAME pull requests: the 20 sets that still differed because of ymfm (12 with a YM2151, among them `ddragon2` and `unsquad`; 8 with a YMF278B, among them `s1945` and `soldivid`) give identical states. **With the five pull requests, all 256 sets give identical save states, byte for byte, also with rollbacks, a fresh load and frameskip.**

AI disclosure: the fixes, the tools and this page were made with the help of Claude Opus 5.5.

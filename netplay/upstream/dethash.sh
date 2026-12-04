#!/bin/bash
# usage: dethash.sh <mame binary> <name> <list of sets> [jobs]     (env: ROMPATH, default ./roms)
# Three runs of each set from power-on: the first records its inputs, so that the other two,
# playing them back, have the same machine time. Those two run with the heap filled with a
# different byte, and with every allocation under 32 MB taken from the heap: glibc maps bigger
# ones, already zeroed, and the fill would not reach them. statehash.lua dumps every save state
# item at a few frames (STATE_FRAMES); a member nothing initialised holds what was in memory, so
# its item differs between the runs.
# Options, in the environment:
#   BOT=1          the three runs play (statehash.lua's bot), rather than sit in attract mode
#   RELOAD=<n>     the second and third runs save the state every n frames and load it back
#                  (n a multiple of 8): then what differs is also what save states lose
#   BACK=<k>       with RELOAD, load the state k frames after saving it (default 1), and play
#                  those frames again: what save states lose has changed in the meantime
#   FRAMESKIP=<n>  the second and third runs skip drawing frames (-frameskip n): then what
#                  differs is also what depends on drawing; compare at frames that the cycle of
#                  n + 1 does not always draw
#   FRESH=<f>      a fourth run starts MAME again, loads the state the first run saved at frame f
#                  (one of STATE_FRAMES, not a multiple of 8) and goes on: then what differs is
#                  also what a load leaves as it was at power-on
#   KEEP=1         keep the dumps (out/<name>/<set>/r*/dump), for itemdiff.py
#   IGNORE=<re>    leave out the device items whose names match: with FRAMESKIP, those that
#                  only drawing reads, which a skipped frame leaves as they were, for instance
#     'm_last_partial_scan$|spritegen.*/m_sprite_bitmap$|^:/0/m_(prepare_sprites|spriteram_buffered)$'
# Output: out/<name>.tsv: set, device items that differ ("-" if none), items without a device
# that differ (the machine's own, such as the scheduler's timers), frames compared.
BIN=$(realpath "$1"); NAME=$2; LIST=$3; JOBS=${4:-$(nproc)}
HERE=$(cd "$(dirname "$0")" && pwd)
ROMPATH=$(realpath "${ROMPATH:-roms}")
OUT=$PWD/out/$NAME; mkdir -p "$OUT"; : > "$OUT.tsv"
export BIN HERE ROMPATH OUT RELOAD BACK FRAMESKIP IGNORE KEEP FRESH
export SDL_VIDEO_DRIVER=dummy SDL_AUDIO_DRIVER=dummy XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp}
[ -n "$BOT" ] && export STATE_BOT=1
one() {
  g=$1; d=$OUT/$g; rm -rf "$d"; mkdir -p "$d/inp"
  for r in 0 1 2; do
    mkdir -p $d/r$r/nv $d/r$r/cfg $d/r$r/sta $d/r$r/dump
    if [ $r = 0 ]; then rec="-record t.inp"; env=""; else rec="-playback t.inp${FRAMESKIP:+ -frameskip $FRAMESKIP}"
      env="MALLOC_PERTURB_=$((r * 85)) MALLOC_MMAP_THRESHOLD_=33554432${RELOAD:+ STATE_RELOAD=$RELOAD}${BACK:+ STATE_BACK=$BACK}"; fi
    env $env STATE_DUMP=$d/r$r/dump timeout 900 "$BIN" $g -rompath "$ROMPATH" -noreadconfig -skip_gameinfo \
      -video none -sound none -nothrottle -nomouse -autoboot_script $HERE/statehash.lua \
      -input_directory $d/inp $rec -nvram_directory $d/r$r/nv -cfg_directory $d/r$r/cfg \
      -state_directory $d/r$r/sta > $d/r$r.log 2>&1
  done
  if [ -n "$FRESH" ]; then
    mkdir -p $d/r3/nv $d/r3/cfg $d/r3/dump; cp -r $d/r0/sta $d/r3/sta
    env MALLOC_PERTURB_=255 MALLOC_MMAP_THRESHOLD_=33554432 STATE_LOAD=f$FRESH STATE_DUMP=$d/r3/dump \
      timeout 900 "$BIN" $g -rompath "$ROMPATH" -noreadconfig -skip_gameinfo \
      -video none -sound none -nothrottle -nomouse -autoboot_script $HERE/statehash.lua \
      -nvram_directory $d/r3/nv -cfg_directory $d/r3/cfg \
      -state_directory $d/r3/sta > $d/r3.log 2>&1
  fi
  printf '%s\t%s\n' $g "$(python3 $HERE/runsdiff.py $d)" >> "$OUT.tsv"
  [ -n "$KEEP" ] || rm -f $d/r*/dump/*.bin
}
export -f one
grep -v '^#' "$LIST" | grep . | xargs -P "$JOBS" -I{} bash -c 'one {}'
echo "$(grep -c . "$OUT.tsv") sets, $(awk -F'\t' '$2!="-"' "$OUT.tsv" | wc -l) with device items that differ"

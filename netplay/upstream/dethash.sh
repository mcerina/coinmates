#!/bin/bash
# usage: dethash.sh <mame binary> <name> <list of sets> [jobs]     (env: ROMPATH, default ./roms)
# With RELOAD=<frame>, the second and third runs also save the state at that frame and load it
# back: then what differs is also what save states lose. With FRAMESKIP=<n>, they skip drawing
# frames (-frameskip n): then what differs is also what depends on drawing. Some items only
# drawing reads, which a skipped frame leaves as they were; IGNORE (a regular expression on the
# item names) leaves them out, for instance:
#   IGNORE='m_last_partial_scan$|spritegen.*/m_sprite(ram_bank|_bitmap)$|^:/0/m_(prepare_sprites|spriteram_buffered|cps2_last_sprite_offset)$'
# Three runs of each set from power-on without inputs: the first records an empty input file, so
# that the other two, playing it back, have the same machine time. Those two run with the heap
# filled with a different byte, and with every allocation under 32 MB taken from the heap: glibc
# maps bigger ones, already zeroed, and the fill would not reach them. statehash.lua dumps every
# save state item at a few frames; a member nothing initialised holds what was in memory, so its
# item differs between the runs.
# Output: out/<name>.tsv: set, device items that differ ("-" if none), items without a device
# that differ (the machine's own, such as the scheduler's timers), frames compared.
BIN=$(realpath "$1"); NAME=$2; LIST=$3; JOBS=${4:-$(nproc)}
HERE=$(cd "$(dirname "$0")" && pwd)
ROMPATH=$(realpath "${ROMPATH:-roms}")
OUT=$PWD/out/$NAME; mkdir -p "$OUT"; : > "$OUT.tsv"
export BIN HERE ROMPATH OUT RELOAD FRAMESKIP IGNORE
export SDL_VIDEO_DRIVER=dummy SDL_AUDIO_DRIVER=dummy XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp}
one() {
  g=$1; d=$OUT/$g; rm -rf "$d"; mkdir -p "$d/inp"
  for r in 0 1 2; do
    mkdir -p $d/r$r/nv $d/r$r/cfg $d/r$r/sta $d/r$r/dump
    if [ $r = 0 ]; then rec="-record t.inp"; env=""; else rec="-playback t.inp${FRAMESKIP:+ -frameskip $FRAMESKIP}"
      env="MALLOC_PERTURB_=$((r * 85)) MALLOC_MMAP_THRESHOLD_=33554432${RELOAD:+ STATE_RELOAD=$RELOAD}"; fi
    env $env STATE_DUMP=$d/r$r/dump timeout 300 "$BIN" $g -rompath "$ROMPATH" -noreadconfig -skip_gameinfo \
      -video none -sound none -nothrottle -nomouse -autoboot_script $HERE/statehash.lua \
      -input_directory $d/inp $rec -nvram_directory $d/r$r/nv -cfg_directory $d/r$r/cfg \
      -state_directory $d/r$r/sta > $d/r$r.log 2>&1
  done
  printf '%s\t%s\n' $g "$(python3 $HERE/runsdiff.py $d)" >> "$OUT.tsv"
  rm -f $d/r*/dump/*.bin
}
export -f one
grep -v '^#' "$LIST" | grep . | xargs -P "$JOBS" -I{} bash -c 'one {}'
echo "$(grep -c . "$OUT.tsv") sets, $(awk -F'\t' '$2!="-"' "$OUT.tsv" | wc -l) with device items that differ"

#!/bin/bash
# runtests.sh [-j N] [-nobuild] [-c circuit.dig] [name...]
#   Builds the test programs, runs them on components/<circuit> in parallel (each with -Drom=...,
#   so boot/rom.bin is not touched) and compares the terminal output with the emulator.
#   circuit : default computer-32-test.dig (or $DSIM_CIRCUIT).
#   name : only these tests (default all). Output: program/build/dsim/<name>.sim / .emu
#   Run from git-bash. Needs Sim compiled into build/ (see README.md).
cd "$(dirname "$0")"
D=$(pwd -W)                               # tools/dsim (Windows path, for java)
R=$(cd ../.. && pwd -W)
P="$R/program"; O="$P/build/dsim"; mkdir -p "$O"
J=${DIGITAL_JAR:-"D:/Users/taeh5/Digital/Digital 0.31/Digital.jar"}
JOBS=9; BUILD=1
CIRC=${DSIM_CIRCUIT:-computer-32-test.dig}
while [ $# -gt 0 ]; do
  case $1 in
    -j) JOBS=$2; shift 2 ;;
    -nobuild) BUILD=0; shift ;;
    -c) CIRC=$2; shift 2 ;;
    *) break ;;
  esac
done
# Sim options per circuit. computer-32-test: started by the boot sequencer S/R (the same start as
# inttest.py START), no DipSwitch on the top. cpu-32 has no probes, so the stall check
# (PC, com1, com2) taps those nets of cpu-32.
case $CIRC in
  computer-32-test.dig) COPT='-Ddip= -Dset=S=0,R=1,B_used=0,I-in=0 -Dat=6:R=0;10:S=1;16:S=0 -Dtap=cpu-32.dig:PCS=PC,com1,com2' ;;
  *) COPT= ;;   # other circuits: Sim defaults (clock DipSwitch -560,-1640, set=E=1,run=1)
esac
echo "circuit: components/$CIRC"

# name|bin|zseed|keys (Sim, '|' between lines)|emulator keys ('\n' between lines)|Sim options
T=(
"selftest-z1|selftest|1|||"
"selftest-z2|selftest|2|||"
"selftest-z3|selftest|3|||"
"memtest|memtest|1|||"
"memtest2|memtest2|1|||"
"calc-halt|calc|1|1+2|q|1+2\nq\n|-Dlines=1"
"calc|calc_nh|1|1+2|2*3-1|1/4|q|1+2\n2*3-1\n1/4\nq\n|-Dlines=1"
"picalc|pi_nh|1|0 20|10 10|q|0 20\n10 10\nq\n|-Dlines=1"
"fill|fill_nh|1|||"
"flushstall|flushstall|1|||"
"ldstmix|ldstmix|1|||"
"knownbug|knownbug|1|||"     # partial st then ld (errors.md 17), halt after a branch
"ststld|ststld|1|||"         # two or more stores to one word, then ld: youngest older store
"selfflush|selfflush|1|||"   # ld passing a late st: self flush, stack restore
"straddle|straddle|1|||"     # forward from a store at another byte offset of the same word (aligned only)
"stackmov|stackmov|1|||"     # mov/set/ld/addi to stack next to push/pop/call (errors.md 59 kind)
"rotate|rotate|1|||"
"carry|carry|1|||"
"serial|serial|1|||"       # block.srl: self-modifying code after a serialize block
)

# asm main.asm out.bin [lib.asm...] : main object first. *_nh: halt -> jmp.one pc.32B, 0
# (halt runs before an older branch resolves, see CLAUDE.md). The copy sits next to the source
# because #include paths are relative to it.
asm() {
  local src=$1 out=$2; shift 2
  local m=$src objs=() s
  if [[ $out == *_nh.bin ]]; then
    m="${src%.asm}.nh.tmp.asm"
    sed -E 's/^([[:space:]]*)halt\b/\1jmp.one pc.32B, 0/' "$src" > "$m"
  fi
  for s in "$m" "$@"; do
    local o="$O/$(basename "${s%.asm}").o"
    "$R/bin/dasm.exe" "$s" -o "$o" > "$O/build.log" 2>&1 || { cat "$O/build.log"; echo "dasm failed: $s"; exit 1; }
    objs+=("$o")
  done
  [ "$m" != "$src" ] && rm -f "$m"
  "$R/bin/dlnk.exe" "${objs[@]}" -o "$O/$out" > "$O/build.log" 2>&1 || { cat "$O/build.log"; echo "dlnk failed: $out"; exit 1; }
}
if [ $BUILD = 1 ]; then
  asm "$P/test/selftest.asm" selftest.bin "$P/floatingpoint/float.asm"
  asm "$P/test/memory/memtest.asm" memtest.bin
  asm "$P/test/memory/memtest2.asm" memtest2.bin
  asm "$P/test/fill.asm" fill_nh.bin
  asm "$P/test/flushstall.asm" flushstall.bin
  asm "$P/test/memory/ldstmix.asm" ldstmix.bin
  asm "$P/test/knownbug.asm" knownbug.bin
  asm "$P/test/memory/ststld.asm" ststld.bin
  asm "$P/test/memory/selfflush.asm" selfflush.bin
  asm "$P/test/memory/straddle.asm" straddle.bin
  asm "$P/test/memory/stackmov.asm" stackmov.bin
  asm "$P/test/rotate.asm" rotate.bin
  asm "$P/test/carry.asm" carry.bin
  asm "$P/test/serial.asm" serial.bin
  asm "$P/calc/calc.asm" calc.bin "$P/floatingpoint/float.asm" "$P/io/io.asm"
  asm "$P/calc/calc.asm" calc_nh.bin "$P/floatingpoint/float.asm" "$P/io/io.asm"
  asm "$P/picalc/pi.asm" pi_nh.bin "$P/io/io.asm"
fi

run() { # name bin seed keys emukeys options
  local n=$1 b=$2 z=$3 k=$4 ek=$5 x=$6 r
  timeout 900 java -Dzseed=$z -Drom="$O/$b.bin" $COPT $x -cp "$J;$D/build" Sim "$R/components/$CIRC" - "$k" 4000000 2>&1 \
    | grep -v -E "WARNING|Importer|zseed" > "$O/$n.sim"
  python "$R/tools/emu/isa32emu.py" "$O/$b.bin" "$(printf "$ek")" > "$O/$n.emu" 2>&1
  # Sim's stderr is in the .sim file: drop its own lines. The [time ...] line has no newline before
  # it, so it can sit right after the program's last output on the same line: cut it off there.
  if grep -q 'stop: ERROR' "$O/$n.sim"; then r=ERROR    # Digital error (short circuit, ...): see the .sim
  elif diff <(grep -v -E '^\[half|^DIGITAL ERROR|^  (origin|value): |^stall: ' "$O/$n.sim" \
                | sed -e 's/\[time model=.*$//' -e '/^$/d') \
            <(sed -e '/^\[/,$d' -e '/^$/d' "$O/$n.emu") > /dev/null
  then r=SAME; else r=DIFF; fi
  echo "== $n $r $(tail -1 "$O/$n.sim")" | tee -a "$RES"
}
RES="$O/runtests.res"; : > "$RES"
for t in "${T[@]}"; do
  # keys may contain '|', so split the name, bin, seed from the front and options, emulator keys from the back
  n=${t%%|*}; r=${t#*|}; b=${r%%|*}; r=${r#*|}; z=${r%%|*}; r=${r#*|}
  x=${r##*|}; r=${r%|*}; ek=${r##*|}; k=${r%|*}
  [ $# -gt 0 ] && [[ ! " $* " =~ " $n " ]] && continue
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n; done
  run "$n" "$b" "$z" "$k" "$ek" "$x" &
done
wait
# summary; exit 1 on an ERROR
echo "summary: $(awk '{print $3}' "$RES" | sort | uniq -c | awk '{printf "%s=%s ", $2, $1}')"
grep ' ERROR ' "$RES" | sed 's/^== /ERROR: /'
! grep -q ' ERROR ' "$RES"

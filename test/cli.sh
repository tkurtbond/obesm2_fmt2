#!/usr/bin/env bash
# Command-line handling of besm2_fmt: exit statuses, and a line of the
# output or error each case must contain.  Run from the repo root by
# `make test`, as test/cli.sh [program]; prints ok/FAIL per case, as the
# unit tests do, and exits 1 if any failed.
#
# Statuses follow the Ada version (help 0, command-line mistakes 2, bad
# input 1, an output file that can't be created or written 1).
# Before Ada 8308c10 (the Buffer port's PLAN.md, step 14), -u/-U with
# more than one character and -w below 25 exited 2 only here.

prog=${1:-./obesm2_fmt2}
data=test/data
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0

# check LABEL STATUS PATTERN [ARGS...]: run prog ARGS with stdin from
# /dev/null, stdout and stderr together; require exit STATUS and a line
# matching the grep -E PATTERN (skipped if PATTERN is empty).
check() {
  local label=$1 want=$2 pattern=$3; shift 3
  "$prog" "$@" </dev/null >"$tmp/out" 2>&1
  local got=$?
  if [ "$got" -ne "$want" ]; then
    echo "FAIL - $label: exit $got, not $want"; sed 's/^/    /' "$tmp/out"; failed=$((failed + 1))
  elif [ -n "$pattern" ] && ! grep -qE -- "$pattern" "$tmp/out"; then
    echo "FAIL - $label: no line matching /$pattern/"; sed 's/^/    /' "$tmp/out"; failed=$((failed + 1))
  else
    echo "ok   - $label"
  fi
}

f=$data/enyon-boase-2e.yaml

check "-h shows the usage and exits 0" 0 '^  -w <arg>, --width <arg>$' -h
check "--help after a file still exits 0" 0 '^besm2_fmt \[options\] \[files\.\.\.\]$' "$f" --help
"$prog" -h </dev/null >"$tmp/out" 2>"$tmp/err"
if [ -s "$tmp/out" ] && [ ! -s "$tmp/err" ]; then
  echo "ok   - -h writes the usage to standard output"
else
  echo "FAIL - -h writes the usage to standard output"; failed=$((failed + 1))
fi
check "an unknown long option exits 2" 2 '^Error: Unknown option --bogus$' --bogus "$f"
check "an unknown short option exits 2" 2 '^Error: Unknown option -x$' -x "$f"
check "a missing option argument exits 2" 2 '^Error: Argument required for option -u, --underliner$' -u
check "-u with two characters exits 2" 2 'underliner takes exactly one character, got "xx"' -u xx "$f"
check "-U with two characters exits 2" 2 'subunderliner takes exactly one character, got "ab"' -U ab "$f"
check "-u with an empty argument exits 2" 2 'got ""$' -u "" "$f"
check "-u= sets the underliner to =" 0 '' -u= "$f"
check "-w that isn't a number exits 2" 2 'Invalid integer value for option -w, --width: abc' -w abc "$f"
check "-w 24 is too narrow and exits 2" 2 'Value out of range for option -w, --width' -w 24 "$f"
check "-w 25 is accepted" 0 '' -w 25 "$f"
check "-w=72 is accepted" 0 '' --width=72 "$f"
check "-L -1 exits 2" 2 'Value out of range for option -L, --hmm-depth' -L -1 "$f"
check "-L that isn't a number exits 2" 2 'Invalid integer value for option -L' -L x "$f"
check "-o to a directory that doesn't exist exits 1 with the OS reason" 1 \
  '^besm2_fmt: can.t create /nonexistent/dir/out: No such file or directory$' -o /nonexistent/dir/out "$f"
check "a missing file is reported and the run goes on, exit 1" 1 \
  '^besm2_fmt: nosuch\.yaml: error: No such file or directory$' "$f" nosuch.yaml "$f"
check "-- ends the options" 1 '^besm2_fmt: -t: error: No such file or directory$' -- -t
check "a directory is reported, not read as an empty file" 1 \
  '^besm2_fmt: test/data: error: Is a directory$' test/data "$f"
# A pipe given as a path (/dev/fd/N) must lose nothing to the check
# that the file can be opened: libfyaml opens it again.
if "$prog" <(cat "$f") | cmp -s - <("$prog" "$f"); then
  echo "ok   - a pipe given as a path is read whole"
else
  echo "FAIL - a pipe given as a path is read whole"; failed=$((failed + 1))
fi

# A bad entity is reported and writes nothing; the entities before and
# after it are written, the run goes on with the next file, and the
# status is 1.
printf -- '- name: Good\n- name: Bad\n  stats: [{name: B}]\n- name: After\n' >"$tmp/bad.yaml"
"$prog" "$tmp/bad.yaml" "$data/composite-multi-doc-2e.yaml" >"$tmp/out" 2>&1
status=$?
if [ $status -eq 1 ] && grep -q 'Good' "$tmp/out" && ! grep -q 'Bad' "$tmp/out" \
   && grep -q '^After$' "$tmp/out" \
   && grep -q 'bad.yaml: error: /1/stats/0: missing required key "value"' "$tmp/out" \
   && grep -q 'Coleopteran' "$tmp/out"; then
  echo "ok   - a bad entity is skipped, not its file or the run, with status 1"
else
  echo "FAIL - a bad entity is skipped, not its file or the run, with status 1"; sed 's/^/    /' "$tmp/out"; failed=$((failed + 1))
fi
# With -U, the entity after a bad first one is the file's first.
printf -- '- name: Bad\n  stats: [{name: B}]\n- name: After\n' >"$tmp/bad.yaml"
if "$prog" -U '~' "$tmp/bad.yaml" 2>/dev/null | grep -q '^-----$'; then
  echo "ok   - a bad entity isn't counted"
else
  echo "FAIL - a bad entity isn't counted"; failed=$((failed + 1))
fi
printf -- '- 5\n' >"$tmp/shape.yaml"
check "YAML of the wrong shape is an input error, not a halt" 1 \
  'error processing .*shape\.yaml: /0: not a mapping$' "$tmp/shape.yaml"
check "a customizer of one item is an input error, not a halt" 1 \
  'error processing .*shape-customizer-short\.yaml: /1/attributes/0/enhancements/0: customizer sequence too short$' \
  "$data/shape-customizer-short.yaml"
# A counts-as that isn't a scalar is an input error, not a halt in
# IntegerValue (OBESM2_FMT2-BUGS.md, bug 2).
printf -- '- name: Good\n  stats: [{name: Body, value: 4, points: 8}]\n- name: Short\n  attributes: [{name: A, level: 1, points: 2, enhancements: [[Foo, {a: 1}]]}]\n' >"$tmp/enh.yaml"
check "an enhancement's counts-as that is a mapping is an input error, not a halt" 1 \
  'error processing .*enh\.yaml: /1/attributes/0/enhancements/0/1: not a scalar$' "$tmp/enh.yaml"
printf -- '- name: Good\n  stats: [{name: Body, value: 4, points: 8}]\n- name: Short\n  attributes: [{name: A, level: 1, points: 2, limiters: [[Foo, [1]]]}]\n' >"$tmp/lim.yaml"
check "a limiter's counts-as that is a sequence is an input error, not a halt" 1 \
  'error processing .*lim\.yaml: /1/attributes/0/limiters/0/1: not a scalar$' "$tmp/lim.yaml"
check "stats: with no value is an input error, not a halt" 1 \
  'error processing .*shape-null-stats\.yaml: /1/stats: not a sequence$' "$data/shape-null-stats.yaml"
check "YAML that doesn't parse is reported gcc style" 1 \
  '^besm2_fmt: .*bad-yaml\.yaml:6:1: error: missing comma in flow mapping$' "$data/bad-yaml.yaml"
check "a bad integer is reported with its position and path" 1 \
  '^besm2_fmt: .*bad-int\.yaml:5:42: error: /1/stats/0/points: not a valid integer: "lots"$' "$data/bad-int.yaml"
check "a missing key is reported with its path" 1 \
  '^besm2_fmt: .*bad-missing-key\.yaml: error: /1/stats/0: missing required key "points"$' "$data/bad-missing-key.yaml"
check "a bad customizer is reported in the Ada wording, with its path" 1 \
  'error processing .*bad-customizer-map\.yaml: /1/attributes/0/limiters/0: do not understand customizer$' \
  "$data/bad-customizer-map.yaml"
check "a counts-as that isn't positive is reported in the Ada wording, with its path" 1 \
  'error processing .*bad-counts-as\.yaml: /2/attributes/0/enhancements/0/1: counts-as must be positive$' \
  "$data/bad-counts-as.yaml"
check "a note that isn't a string is reported with its path" 1 \
  'error processing .*bad-notes\.yaml: /1/notes/0: not a scalar$' "$data/bad-notes.yaml"
check "an override that isn't one of the mapping's numbers is reported with its path" 1 \
  'error processing .*bad-overrides\.yaml: /1/attributes/0/overrides/0: "pionts" is not one of points, damage$' \
  "$data/bad-overrides.yaml"
check "an override that isn't a name is reported with its path" 1 \
  'error processing .*bad-overrides\.yaml: /2/skills/0/overrides/0: an override is not a key name$' \
  "$data/bad-overrides.yaml"
check "a stat's value can't be overridden" 1 \
  'error processing .*bad-overrides\.yaml: /3/stats/0/overrides/0: "value" is not one of points$' \
  "$data/bad-overrides.yaml"
check "a weapon Ability that isn't a name or a mapping is reported with its path" 1 \
  'error processing .*bad-weapon\.yaml: /1/attributes/0/abilities/0: not a name or a mapping$' \
  "$data/bad-weapon.yaml"
check "a weapon Disability with no name is reported with its path" 1 \
  '^besm2_fmt: .*bad-weapon\.yaml: error: /2/attributes/0/disabilities/0: missing required key "name"$' \
  "$data/bad-weapon.yaml"
check "a weapon counts-as that isn't positive is reported with its path" 1 \
  'error processing .*bad-weapon\.yaml: /3/attributes/0/disabilities/0/counts-as: counts-as must be positive$' \
  "$data/bad-weapon.yaml"
check "weapon Abilities that aren't a list are reported with their path" 1 \
  'error processing .*bad-weapon\.yaml: /4/attributes/0/abilities: not a sequence$' "$data/bad-weapon.yaml"
check "a file with no documents is not an error" 0 '' "$data/edge-empty.yaml"
check "an empty document is an error" 1 \
  'expected a top-level YAML sequence of entities in .*bad-empty-doc\.yaml$' "$data/bad-empty-doc.yaml"
# /dev/full (where every write fails with ENOSPC) is not on every
# system: OpenBSD has none.
if [ -c /dev/full ]; then
  check "-o to /dev/full exits 1 with the OS reason" 1 \
    '^besm2_fmt: error writing output: No space left on device$' -o /dev/full "$f"
  "$prog" "$f" >/dev/full 2>"$tmp/err"
  if [ $? -eq 1 ] && grep -q '^besm2_fmt: error writing output: No space left on device$' "$tmp/err"; then
    echo "ok   - a full standard output exits 1 with the OS reason"
  else
    echo "FAIL - a full standard output exits 1 with the OS reason"; sed 's/^/    /' "$tmp/err"; failed=$((failed + 1))
  fi
else
  echo "skip - -o to /dev/full and a full standard output (no /dev/full here)"
fi
"$prog" <"$data/bad-int.yaml" >/dev/null 2>"$tmp/err"
if grep -q '^besm2_fmt: (stdin):5:42: error: /1/stats/0/points: not a valid integer: "lots"$' "$tmp/err"; then
  echo "ok   - errors in standard input name it (stdin)"
else
  echo "FAIL - errors in standard input name it (stdin)"; sed 's/^/    /' "$tmp/err"; failed=$((failed + 1))
fi
printf -- 'a: 1\n' >"$tmp/map.yaml"
check "a top level that isn't a sequence is reported" 1 \
  'expected a top-level YAML sequence of entities in .*map\.yaml$' "$tmp/map.yaml"

# An alias that can't be resolved is an input error, not a quiet end of
# the file with status 0 (OBESM2_FMT2-BUGS.md, bug 1, fixed in olibfyaml).
# The documents before it are written; libfyaml can't go on after it.
printf -- '- name: *nope\n' >"$tmp/alias.yaml"
check "an undefined alias is reported, exit 1" 1 \
  '^besm2_fmt: .*alias\.yaml:1:10: error: invalid alias$' "$tmp/alias.yaml"
printf -- '- &a [*a]\n' >"$tmp/cycle.yaml"
check "a cyclic reference is reported, exit 1" 1 \
  '^besm2_fmt: .*cycle\.yaml:1:8: error: cyclic reference detected$' "$tmp/cycle.yaml"
printf -- '---\n- name: Good\n---\n- name: *nope\n---\n- name: Third\n' >"$tmp/alias2.yaml"
"$prog" "$tmp/alias2.yaml" >"$tmp/out" 2>&1
status=$?
if [ $status -eq 1 ] && grep -q '^Good$' "$tmp/out" && ! grep -q 'Third' "$tmp/out" \
   && grep -q 'alias2\.yaml:4:10: error: invalid alias$' "$tmp/out"; then
  echo "ok   - the document before an undefined alias is written, then the error"
else
  echo "FAIL - the document before an undefined alias is written, then the error"; sed 's/^/    /' "$tmp/out"; failed=$((failed + 1))
fi

# -R/--hmm-root goes into the file under -o, first, with the rest.
"$prog" -H -R Root -L 2 -o "$tmp/file" "$f" >"$tmp/stdout" 2>&1
if [ ! -s "$tmp/stdout" ] && [ "$(head -1 "$tmp/file")" = "$(printf '\t\tRoot')" ]; then
  echo "ok   - -R goes into the -o file, with the rest"
else
  echo "FAIL - -R goes into the -o file, with the rest"; failed=$((failed + 1))
fi

# With no file names, standard input is read.
if "$prog" <"$f" | cmp -s - <("$prog" "$f" | sed "s|$f|(stdin)|"); then
  echo "ok   - no file names reads standard input"
else
  echo "FAIL - no file names reads standard input"; failed=$((failed + 1))
fi

# Enough entities for many garbage collections: each copy of an entity
# must come out the same as the first.  Before the GNUmakefile's CFLAGS,
# the collector freed strings kept only in registers, and about 1 grid
# header in 400 came out as garbage (the Buffer port's PLAN.md, step 11).
n=1000
{ echo ---; for ((i = 0; i < n; i++)); do tail -n +2 "$f"; done; } >"$tmp/many.yaml"
for flags in "" "-t" "-H" "-m" "-s -1"; do
  # $flags is split into words on purpose.
  # shellcheck disable=SC2086
  "$prog" $flags "$f" >"$tmp/one"
  for ((i = 0; i < n; i++)); do cat "$tmp/one"; done >"$tmp/expected"
  # shellcheck disable=SC2086
  if "$prog" $flags "$tmp/many.yaml" 2>&1 | cmp -s - "$tmp/expected"; then
    echo "ok   - $n entities come out as $n copies of one ($flags)"
  else
    echo "FAIL - $n entities come out as $n copies of one ($flags)"; failed=$((failed + 1))
  fi
done

if [ "$failed" -eq 0 ]; then echo "All checks passed."; else echo "$failed check(s) failed."; exit 1; fi

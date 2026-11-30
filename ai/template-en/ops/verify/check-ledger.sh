#!/usr/bin/env bash
# check-ledger: does the ledger add up with itself -- fields, the double write, index vs entities, orphans.
# Usage: bash ops/verify/check-ledger.sh
# Exit codes: 0 = it adds up; 1 = something does not; 2 = the structure is wrong.
#
# [Why this exists] The Supervisor seat's audit pointed out: of the fields the task template requires,
# 28 out of 30 entries were missing some; "changing a state changes two places" was written as a rule
# and **nothing was watching it** (there happened to be 0 mismatches at that moment,
# but that came from discipline, not from a guard -- discipline gets tired).
#
# It judges four things, each of them the thing being protected itself, not its textual shadow:
#   (1) **whether the fields a task header should have are there** (it judges whether that line exists,
#       not whether those words appear somewhere in the file);
#   (2) **the state double write agrees**: the status in the task file header vs the status in that row of the index;
#   (3) **index and entities line up**: the files the index lists exist, and the files in the directory are in the index;
#   (4) **orphans**: there should be no loose files in the `ai/` root.
set -u
# 🔴 **A read-only git call must never create an index.lock** (root cause reported by the Supervisor
# 2026-09-24, hit twice for real): the local Cowork workspace has **no delete permission by default**,
# while `git status` / `git diff` refresh the index as a side effect and **can create `.git/index.lock`
# without being able to remove it** -- so one guard run leaves a deadlock in the Requester's repository
# and every later commit (including his own in SourceTree) is blocked. The test is **"leave no lock in
# someone else's repo"**, not "does the script run". `GIT_OPTIONAL_LOCKS=0` makes git skip those optional
# locks; a real `add`/`commit` still takes its own lock and is unaffected.
export GIT_OPTIONAL_LOCKS=0
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT" || exit 2
# 🔴 **An empty scan is not green** (Reviewer 2026-10-25, from the Supervisor's comparison: a missing dependency is red by default; a skip must say why).
# The ledger directories are supposed to exist: if they do not, the root is wrong or the project is not initialised -- **red**, not "everything lines up".
for d in ai/tasks ai/bugs ai/decisions; do [ -d "$d" ] || { echo "cannot find $d -- no ledger, nothing to reconcile (are you at the repo root?)"; exit 2; }; done
bad=0
say(){ echo "  ✗  $*"; bad=$((bad+1)); }

# ---- (1) task fields ----
REQ="id|title|raised by|assigned to|status|priority|evidence|blocked on|opened|updated"
IFS='|' read -ra REQ_KEYS <<< "$REQ"
for f in ai/tasks/T-*.md; do
  [ -e "$f" ] || break
  hdr=$(sed -n '1,/^---$/p' "$f" | sed -n '2,$p')
  miss=""
  for k in "${REQ_KEYS[@]}"; do grep -qE "^$k:" <<< "$hdr" || miss="$miss \`$k\`"; done
  [ -n "$miss" ] && say "$f header is missing fields:$miss"
done

# ---- (2) the state double write agrees ----
IDX="ai/tasks/index.md"
if [ -f "$IDX" ]; then
  for f in ai/tasks/T-*.md; do
    [ -e "$f" ] || break
    id=$(grep -m1 '^id:' "$f" | sed 's/^id:[[:space:]]*//;s/[[:space:]]*$//')
    st=$(grep -m1 '^status:' "$f" | sed 's/^status:[[:space:]]*//;s/[[:space:]]*#.*//;s/[[:space:]]*$//')
    [ -z "$id" ] && continue
    row=$(grep -m1 -F "[$id]" "$IDX" || true)
    if [ -z "$row" ]; then say "$id has no matching row in $IDX (status changed in only one place?)"; continue; fi
    grep -qF "| $st |" <<< "$row" || \
      say "$id state double write disagrees: header = \"$st\", that index row says otherwise ($(cut -d'|' -f4 <<< "$row" | tr -d ' '))"
  done
fi

# ---- (2b) the bug state double write ----
# A hole the Supervisor seat measured: all four B file headers read `reproduced` while three rows in the index
# still read `to reproduce`, and check-bugs.sh **was green at that moment** -- it only looks at the B files, never reconciling them with the ledger.
# That table is exactly what gets read when the Requester asks "what bugs are left".
BIDX="ai/bugs/index.md"
if [ -f "$BIDX" ]; then
  for f in ai/bugs/B-*.md; do
    [ -e "$f" ] || break
    id=$(grep -m1 '^id:' "$f" | sed 's/^id:[[:space:]]*//;s/[[:space:]]*$//')
    st=$(grep -m1 '^status:' "$f" | sed 's/^status:[[:space:]]*//;s/[[:space:]]*#.*//;s/[[:space:]]*$//')
    [ -z "$id" ] && continue
    row=$(grep -m1 -F "$id" "$BIDX" || true)
    if [ -z "$row" ]; then say "$id has no matching row in $BIDX"; continue; fi
    grep -qF "| $st |" <<< "$row" || \
      say "$id state double write disagrees: header = \"$st\", that index row says \"$(echo "$row" | cut -d'|' -f6 | tr -d ' ')\""
  done
fi

# ---- (3) index vs entities ----
for pair in "ai/specs/index.md:ai/specs" "ai/bugs/index.md:ai/bugs"; do
  idx="${pair%%:*}"; dir="${pair##*:}"
  [ -f "$idx" ] || continue
  while IFS= read -r n; do
    [ -e "$dir/$n" ] || [ -e "$dir/archive/$n" ] || say "$idx lists $n, but it is in neither $dir/ nor $dir/archive/"
  done < <(grep -oE '^\|[[:space:]]*~*`[^`]+\.md`' "$idx" | sed 's/.*`\(.*\)`/\1/')
  while IFS= read -r p; do
    n=$(basename "$p"); case "$n" in index.md|README.md) continue;; esac
    grep -qF "\`$n\`" "$idx" || say "$dir/$n is not registered in $idx"
  done < <(find "$dir" -maxdepth 1 -name '*.md')
done

# ---- (3b) one ID may never have a second file ----
# [Why this exists] The Developer seat reported on 2026-09-15: **two ID collisions in one day, and this guard said OK both times**.
# The number is taken from `ai/tasks/index.md` ("next free task number"), but **nothing was checking whether that number was
# already in use** — two sessions taking a number at the same time each create a `T-0039-…`, the index records only one of them,
# and the other becomes **an orphan nobody can see**.
# What is being protected: one ID = one entity file (including `archive/`; renaming into the archive does not license a second one).
for pair in "ai/tasks:T" "ai/bugs:B" "ai/specs:AD"; do
  dir="${pair%%:*}"; pre="${pair##*:}"
  [ -d "$dir" ] || continue
  while IFS= read -r num; do
    [ -n "$num" ] || continue
    hits=$(find "$dir" -maxdepth 2 -name "$num-*.md" | LC_ALL=C sort | paste -sd' ' -)
    say "ID $num has more than one file (one ID, one entity): $hits"
  done < <(find "$dir" -maxdepth 2 -name "${pre}-[0-9][0-9][0-9][0-9]-*.md" \
            | sed -E "s#.*/(${pre}-[0-9]{4})-.*#\1#" | LC_ALL=C sort | uniq -d)
done

# ---- (3d) a task pushed to `in review` must carry a build reconciliation ----
# [Why this exists] Measured 2026-09-22: a whole app's front end plus three routes existed **only on the test machine,
# never in the repo** (the binary running there could not be built from the repo at all), while **the delivery self-check
# and the real-machine acceptance were both green** — the repo still compiled (nothing referenced the missing files) and
# the machine was running what had been pushed to it.
# **Per-file hash reconciliation only bites the files someone remembered to write back**; what bites the whole class of
# "forgot to write it back" is **rebuilding the whole tree and comparing the binary's hash**.
# What is judged: whether the task file carries that reconciliation. Not retroactive (§3c): only tasks added on or after the gate date.
SINCE_BUILD="${BUILDRECON_SINCE:-2026-09-22}"
if git rev-parse --git-dir >/dev/null 2>&1; then
  # 🔴 **First-add dates in one pass** (2026-10-29, measured: one `git log --diff-filter=A -- <file>` per task walked the whole history
  # each time; with 65 tasks and a few hundred commits this section took over 120 s on the mounted share, the whole guard run went past
  # one call's 180 s, and the commit script running it got killed and left locks). One walk over ai/tasks/, keeping each file's oldest add -- same result.
  declare -A ADDED=(); d=""
  while IFS= read -r l; do
    case "$l" in 20[0-9][0-9]-*) d="${l:0:10}";; ai/tasks/*) ADDED["$l"]="$d";; esac
  done < <(git -c core.quotepath=false log --no-renames --diff-filter=A --name-only --format=%cI -- ai/tasks/ 2>/dev/null)   # --no-renames: a renamed card still gets its creation date
  for f in ai/tasks/T-*.md; do
    [ -f "$f" ] || continue
    st=$(grep -m1 '^status:' "$f" | sed 's/^status:[[:space:]]*//;s/[[:space:]].*$//')
    case "$st" in "in"*|review*|passed*) ;; *) continue;; esac
    a="${ADDED[$f]:-}"
    [ -n "$a" ] && [ "$a" \< "$SINCE_BUILD" ] && continue
    grep -qiE 'sha256|build reconciliation' "$f" || say "$f was pushed to \"$st\" without a **build reconciliation** (hash of a full rebuild from the repo == hash of what runs on the test machine): see the \"self-test\" section in ai/rules/workflow.md"
  done
fi

# ---- (3c) the memory archive: entries may only grow (counted across the whole directory; moving between volumes is fine) ----
# [Why this exists] When `ai/memory.md` hits its cap, the answer is **splitting it into volumes** — not deleting rows and not
# raising the cap (the Developer seat reported "the memory file is full" on 2026-09-18 and refused to delete other seats' rows,
# which was right). Once split, the volume is the only place those rows live, so it gets the same criterion as the mail archive:
# **append only, never delete a row.**
# 🔴 **Judged on the entry total of the whole directory, not file by file** (changed 2026-10-05): the budget table gives a seat
# volume its way out — "when it fills, move entries into `<kind>.md`" — and comparing each file with HEAD blocked exactly that:
# move one row out and the file it left turns red. Measured: one seat's volume hit its 30-line cap, the next entry had nowhere
# to go, and **the guard refused the exit the rule prescribes**. What must hold is "**no memory entry is ever lost**", not
# "this one file never gets shorter": a move between volumes keeps the total, so it stays green; a real loss lowers the total,
# so it is still red, and the files that got shorter are named.
# Run the reverse assertion on a copy: MEMARCH_DIR=<relative path inside the copy> (inside a git repo; the baseline is HEAD).
if git rev-parse --git-dir >/dev/null 2>&1; then
  MA="${MEMARCH_DIR:-ai/memory-archive}"
  rows() { grep -cE '^\|[[:space:]]*[0-9A-Za-z]' || true; }
  cur_total=0; old_total=0; shrunk=""
  for f in "$MA"/*.md; do
    [ -f "$f" ] || continue
    cur_total=$((cur_total + $(rows < "$f")))
  done
  while IFS= read -r f; do
    case "$f" in *.md) ;; *) continue;; esac
    o=$(git show "HEAD:$f" 2>/dev/null | rows)
    old_total=$((old_total + o))
    c=0; [ -f "$f" ] && c=$(rows < "$f")
    [ "$c" -lt "$o" ] && shrunk="$shrunk $(basename "$f") ($o->$c)"
  done < <(git -c core.quotepath=off ls-tree --name-only HEAD "$MA/" 2>/dev/null)
  [ "$cur_total" -lt "$old_total" ] && say "the memory archive lost entries (HEAD $old_total -> now $cur_total; shorter:$shrunk): moving between volumes is fine, losing one is not (git show HEAD:<that file>)"
fi

# ---- (3e) the numbers you mention must exist, and numbering must move forward ----
# [Why this exists] In one consumer project's side-by-side test (Supervisor 2026-10-31, forwarded), three tools all slipped at the end of a round; one way was
# **a handover naming a task that does not exist** -- the guard only checked that the inbox was empty, and could not see it. What must hold: **every T / B / AD named
# in the opening handover (now.md), the inbox and the task index has an entity**; and "next available" must be above the largest one in use (or the next person collides).
# The "next available" line itself is not a reference.
REF_FILES="ai/state/now.md product/requirements/inbox.md ai/tasks/index.md ai/bugs/index.md"
# Example numbers in prose are not references: now.md is scanned whole; the inbox and the two indexes only by table data rows, skipping rows with template placeholders `<...>`.
reflines() { case "$1" in ai/state/now.md) grep -vi 'next available' "$1";; *) grep -E '^\|' "$1" | grep -v '<' | grep -vi 'next available';; esac; }
maxof() { sed -E "s/^$1-?0*//" | grep -E '^[0-9]+$' | sort -n | tail -1; }
for pair in "T:ai/tasks" "B:ai/bugs"; do
  pre="${pair%%:*}"; dir="${pair#*:}"; [ -d "$dir" ] || continue
  have="$(find "$dir" -maxdepth 2 -name "${pre}-[0-9][0-9][0-9][0-9]-*.md" | sed -E "s#.*/(${pre}-[0-9]{4})-.*#\1#" | LC_ALL=C sort -u)"
  for rf in $REF_FILES; do
    [ -f "$rf" ] || continue
    miss="$(reflines "$rf" | grep -oE "\b${pre}-[0-9]{4}\b" | grep -v "${pre}-0000" | LC_ALL=C sort -u | LC_ALL=C comm -23 - <(printf '%s\n' "$have"))"
    [ -n "$miss" ] && say "$rf names $(printf '%s' "$miss" | paste -sd' ' -), which do not exist (no $dir/<id>-*.md)"
  done
  mx="$(printf '%s\n' "$have" | maxof "$pre")"
  # Take the ID **after** the words "next available", not the first ID on that line (a consumer project, 2026-11-30: the header
  # first showed a `grep "T-0042"` example and was judged "next available is T-0042", a false red).
  nx="$(grep -hi 'next available' "$dir/index.md" 2>/dev/null | sed -n "s/.*next available[^0-9]*\(${pre}-[0-9]\{4\}\).*/\1/Ip" | head -1 | maxof "$pre")"
  [ -n "$mx" ] && [ -n "$nx" ] && [ "$nx" -le "$mx" ] && say "$dir/index.md says next available is ${pre}-$(printf '%04d' "$nx"), but ${pre}-$(printf '%04d' "$mx") exists -- numbering did not move forward, the next person will collide"
done
if [ -d ai/decisions ]; then
  admax="$(grep -ohE '^\|[[:space:]]*(\*\*)?AD[0-9]+' ai/decisions/AD[0-9]*-[0-9]*.md 2>/dev/null | grep -oE '[0-9]+' | sort -n | tail -1)"
  adnx="$(grep -hi 'next available' ai/decisions/index.md 2>/dev/null | grep -oE 'AD[0-9]+' | head -1 | grep -oE '[0-9]+')"
  if [ -n "$admax" ]; then
    for rf in $REF_FILES; do
      [ -f "$rf" ] || continue
      over="$(reflines "$rf" | grep -oE '\bAD[0-9]{1,4}\b' | grep -oE '[0-9]+' | sort -un | awk -v m="$admax" '$1>m {printf "AD%s ", $1}')"
      [ -n "$over" ] && say "$rf names decisions not recorded yet: ${over}(the largest in the ledger is AD$admax)"
    done
    [ -n "$adnx" ] && [ "$adnx" -le "$admax" ] && say "ai/decisions/index.md says next available is AD$adnx, but AD$admax exists -- numbering did not move forward"
  fi
fi

# ---- (3f) a passed task says which commit was reviewed; a task blocked on one that is done gets unblocked ----
# [Why] Supervisor 2026-11-07, from OpenRig: after an archive commit (--unreviewed), or when the Developer changes files after review, nobody can tell which version
# "passed" -- reviewing the wrong version is costly; and a task "blocked on T-####" stays blocked long after that task passed, because nothing reminds anyone.
# Not retroactive (section 3c): only tasks created after REVIEWSHA_SINCE.
# The start date is per project: this rule entered FRAME on 2026-11-08; a project that took it up later writes
# `REVIEWSHA_SINCE=<that day>` in `ops/verify/paths.env` (a consumer project, 2026-11-30: it adopted the rule on 11-11, and
# checking from 11-08 made it retroactive for the three days before).
[ -z "${REVIEWSHA_SINCE:-}" ] && [ -f ops/verify/paths.env ] && REVIEWSHA_SINCE="$(sed -n 's/^REVIEWSHA_SINCE=//p' ops/verify/paths.env | tail -1 | tr -d '\r')"
SINCE_SHA="${REVIEWSHA_SINCE:-2026-11-08}"
if git rev-parse --git-dir >/dev/null 2>&1 && [ -d ai/tasks ]; then
  declare -A ADD2=(); d=""
  while IFS= read -r l; do case "$l" in 20[0-9][0-9]-*) d="${l:0:10}";; ai/tasks/*) ADD2["$l"]="$d";; esac
  done < <(git -c core.quotepath=false log --no-renames --diff-filter=A --name-only --format=%cI -- ai/tasks/ 2>/dev/null)   # --no-renames: a renamed card still gets its creation date
  stof() { grep -m1 '^status:' "$1" 2>/dev/null | sed 's/^status:[[:space:]]*//;s/[[:space:]]*$//'; }
  for f in ai/tasks/T-*.md; do
    [ -f "$f" ] || continue
    st="$(stof "$f")"
    case "$st" in
      passed|"pass with follow-up")
        a="${ADD2[$f]:-9999}"; [ "$a" \< "$SINCE_SHA" ] && continue
        awk '/^## Review verdict/{k=1;next} /^## /{k=0} k' "$f" | grep -qiE 'reviewed.*[0-9a-f]{7,40}' \
          || say "$f passed, but its review verdict does not say **which commit was reviewed** (or the working-tree fingerprint): once files change again nobody can tell which version passed (ai/rules/workflow.md task template)";;
      blocked)
        for ref in $(grep -m1 '^blocked on:' "$f" | grep -oE '\b(T|B)-[0-9]{4}\b' | sort -u); do
          case "$ref" in
            T-*) g="$(ls ai/tasks/$ref-*.md ai/tasks/archive/$ref-*.md 2>/dev/null | head -1)"; [ -n "$g" ] || continue
                 case "$(stof "$g")" in passed|dropped) say "$f is blocked on $ref, but $ref is already \"$(stof "$g")\" -- it can be unblocked (back to todo, or carry on)";; esac;;
            B-*) g="$(ls ai/bugs/$ref-*.md ai/bugs/archive/$ref-*.md 2>/dev/null | head -1)"; [ -n "$g" ] || continue
                 [ "$(stof "$g")" = closed ] && say "$f is blocked on $ref, but $ref is closed -- it can be unblocked";;
          esac
        done;;
    esac
  done
fi

# ---- (4) loose files in the ai/ root ----
while IFS= read -r f; do
  case "$(basename "$f")" in
    index.md|memory.md|check-links.sh|.linkcheck-ignore|glossary.md|frame-manifest.txt|frame-repo.conf|FRAME-VERSION) ;;
    *) say "one loose file too many in the ai/ root: $f (\`ai/rules/layout.md\` §2: ai/ holds subdirectories plus those few files only)";;
  esac
done < <(find ai -maxdepth 1 -type f)

if [ "$bad" -gt 0 ]; then echo; echo "LEDGER-FAIL ($bad mismatches)"; exit 1; fi
echo "LEDGER-OK ($(ls ai/tasks/T-*.md 2>/dev/null | wc -l) tasks, $(ls ai/bugs/B-*.md 2>/dev/null | wc -l) bugs: fields complete, double write agrees, index and entities line up)"

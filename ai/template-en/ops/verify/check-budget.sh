#!/usr/bin/env bash
# check-budget: whether the line-count budgets are exceeded, and how many lines the **opening read** really is.
# Usage: bash ops/verify/check-budget.sh
# Exit codes: 0 = everything within budget; 1 = something is over; 2 = the structure is wrong.
#
# [Why this exists] The Supervisor seat's audit pointed out: all six guards were green at the time, while
# **at least 5 hard constraints written into the rules were being violated** at that same moment, including `CLAUDE.md`
# itself at 121 lines against a budget of 80 lines.
# The reason is simple: **the budget was written in a document and nothing was watching it**.
# Worse, it also found "the duties grew, so the limit went from 150 to 300" -- **the ruler gets quietly widened**.
#
# [How this guard keeps the ruler from moving quietly]
#   * The only source of the budget is the budget table in `ai/rules/layout.md`; this script **reads that table**
#     instead of keeping its own copy;
#   * to relax a limit you have to **change that table** -- a visible rule change, which by the rules goes into the maintenance log;
#   * the **total opening read** gets its own hard cap: that is the cost the budget is really there to govern.
#
# [It judges the thing being protected] It judges the **real line count** (`wc -l`), not "the number a document claims".
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT" || exit 2
L="ai/rules/layout.md"
[ -f "$L" ] || { echo "cannot find $L (the budget table lives there)"; exit 2; }

# Hard cap on the total opening read: the most expensive of the four seats may not exceed it.
# **Relaxed from 600 to 660 on 2026-09-15**, reason recorded in ai/rules/maintenance-log.md:
# the opening read went from four files to five (the new ai/memory.md project memory, 80 lines).
# In the same round about 180 lines were already moved out of the role handbooks and workflow
# into "read on demand" files, so **these 60 lines were not saved by widening the ruler --
# a required file really was added**.
OPENING_CAP=660

bad=0

# ---- (1) file by file against the budget table ----
# A table row looks like: | `path` | 80 lines | what to do when over |
while IFS= read -r line; do
  f=$(sed -n 's/^|[[:space:]]*`\([^`]*\)`.*/\1/p' <<< "$line")
  n=$(sed -n 's/^|[^|]*|[^0-9]*\([0-9]\+\)[[:space:]]*lines.*/\1/p' <<< "$line")
  [ -z "$f" ] || [ -z "$n" ] && continue
  # Wildcard rows such as `T-*.md` are **expanded and checked one by one**; placeholders (<name>, ####) are skipped.
  # [Why this changed] The first version did an unconditional `continue` with a comment saying "handled separately"
  # while **no separate handling existed** -- so `ai/roles/*.md` was never checked at all, and `maintainer.md`
  # sat at 213 lines against a limit of 150 while the guard stayed green.
  # **A false green is more dangerous than no guard at all**; this one we walked into ourselves (project memory, type 4).
  case "$f" in
    *'<'*|*'####'*) continue;;
    *'*'*)
      for g in $f; do
        [ -e "$g" ] || continue
        a=$(wc -l < "$g")
        if [ "$a" -gt "$n" ]; then
          echo "  ✗  $g  actual $a lines / budget $n lines (over by $((a-n)))"; bad=$((bad+1))
        fi
      done
      continue;;
  esac
  [ -e "$f" ] || continue
  a=$(wc -l < "$f")
  if [ "$a" -gt "$n" ]; then
    echo "  ✗  $f  actual $a lines / budget $n lines (over by $((a-n)))"
    bad=$((bad+1))
  fi
done < <(grep -E '^\|[[:space:]]*`' "$L")

# ---- (1b) no line of now.md over 300 characters (characters, not bytes: strip UTF-8 continuation bytes, then count) ----
# A line budget cannot stop "a wall per line": Supervisor 2026-10-27 measured single entries of 1,500-3,000 characters in one project's now.md, read by all four seats at every opening (layout.md section 3).
if [ -f ai/state/now.md ]; then
  long=$(LC_ALL=C awk '{ s=$0; gsub(/[\200-\277]/, "", s); if (length(s) > 300) printf "%d(%d) ", NR, length(s) }' ai/state/now.md)
  if [ -n "$long" ]; then
    echo "  x  ai/state/now.md has lines over 300 characters, line(chars): $long-- three lines per entry: what was done · conclusion/next · where the evidence is; move the detail into the evidence file"
    bad=$((bad+1))
  fi
fi

# ---- (2) the total opening read (this is the cost the budget is really about) ----
common=$(( $(wc -l < CLAUDE.md) + $(wc -l < ai/rules/laws.md) + $(wc -l < ai/state/now.md) + $(wc -l < ai/tasks/index.md) + $(wc -l < ai/memory.md) ))
worst=0; worst_role=""
# 🔴 **The hard cap covers the FIXED content only; the mailbox is reported separately and does not count**
# (changed 2026-09-28; reason in ai/rules/maintenance-log.md). A mailbox is **transient** -- three letters today,
# none tomorrow -- and it is written by **other seats**. Counting it against the cap had a measured consequence:
# one ordinary reply pushed the most expensive seat to 662/660, and the only available fix became **cutting the
# handbook** -- trading a long-lived rule for a temporary letter. A mailbox has its own bounds already
# (`ai/mail/README.md`: at most 20 letters per drop-box, at most 25 lines per file); that rule governs it.
for r in developer reviewer supervisor; do
  f="ai/roles/$r.md"; [ -e "$f" ] || continue
  t=$(( common + $(wc -l < "$f") ))
  # the Supervisor seat by the rules **does not read the task queue** (the 🔴 in ai/roles/supervisor.md §1), so it is not counted for it
  [ "$r" = supervisor ] && t=$(( t - $(wc -l < ai/tasks/index.md) ))
  mailn=0
  for m in ai/mail/to-$r/from-*.md; do [ -e "$m" ] && mailn=$(( mailn + $(wc -l < "$m") )); done
  printf '  opening read · %-10s %4d lines (plus %d lines of mail, not counted against the cap)\n' "$r" "$t" "$mailn"
  [ "$t" -gt "$worst" ] && { worst=$t; worst_role=$r; }
done
echo "  (fixed content = CLAUDE.md + laws.md + memory.md + now.md + tasks/index.md + that seat's handbook; mail counted separately)"
if [ "$worst" -gt "$OPENING_CAP" ]; then
  echo "  ✗  the most expensive seat ($worst_role) $worst lines > hard cap $OPENING_CAP lines"
  echo "     Either move content into a \"read on demand\" file, or change the cap -- **changing the cap goes into the maintenance log**."
  bad=$((bad+1))
fi

if [ "$bad" -gt 0 ]; then
  echo
  echo "  The only source of the budget is the table in $L. **Relaxing a limit = changing the rules**, and needs an entry in ai/rules/maintenance-log.md."
  echo "BUDGET-FAIL ($bad over budget)"
  exit 1
fi
echo "BUDGET-OK (every file within budget; the most expensive opening read is $worst lines / cap $OPENING_CAP)"

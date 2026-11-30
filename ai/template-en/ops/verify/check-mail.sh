#!/usr/bin/env bash
# check-mail: whether the seat mail has rotted.
# Usage: bash ops/verify/check-mail.sh
#        MAIL_DIR=/tmp/mailtest bash ops/verify/check-mail.sh   <- point reverse assertions at a copy
# Exit codes: 0 = the mail is clean; 1 = something is wrong; 2 = the structure is wrong.
#
# [Why this exists] The mail carries words, and it rots in two ways:
#   (1) **it becomes a notice board**: handled letters stay in it and pile up, and the next person stops reading carefully
#       (that is exactly how the inbox rotted once);
#   (2) **it becomes a second ledger**: work gets handed out in letters, disagrees with ai/tasks/, and nobody knows which side is true.
# So what this guard judges is **the thing being protected**: the mailbox holds nothing but words nobody has handled yet.
#
# [Why the layout is to-<recipient>/from-<sender>.md] **One file per sender, nobody touches anyone else's.**
# Once the archive was split per seat, the drop-box was the last shared write surface: three senders appending to the end
# of one file means git conflicts in the same hunk (the Requester works in Windows SourceTree, so resolving them lands on him).
# Splitting to this level takes that to zero. **The sender is in the filename, so a letter no longer carries a "From" column.**
#
# [Twelve criteria] fields filled . paths resolve . never marked read in place . never left 7 days . never over 20 letters per file (25 lines) .
#   "what I have to do" is never just an ID (that is handing out work) . no courtesy receipts .
#   a "reply" or a "notice" never asks for a reply (no chat loops) . the same letter is never sent twice .
#   another project's drop-box is registered first and only writes to the Reviewer and the Supervisor . the recipient is a seat of this project .
#   all three drop-boxes exist for each of the four seats .
#   the archive is one file per seat per month and every row states the outcome (one shared file guarantees git conflicts).
#   **no letters outside the table** (a letter written below the table is invisible to the guard).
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
D="${MAIL_DIR:-ai/mail}"
[ -d "$D" ] || { echo "cannot find $D"; exit 2; }
# Do not break the real mailbox on purpose and then clean up by "deleting rows containing some word" --
# **real letters go with it**; that happened once in this very round.
STALE_DAYS="${MAIL_STALE_DAYS:-7}"
# Two bounds (relaxed by the Requester on 2026-10-05 from "12 lines per file, no more than 3 non-notice letters per sender"):
# each drop-box holds **at most 20 unhandled letters**, the file 25 lines (5 header lines + 20 letters). The "3 non-notice
# letters" rule is gone: once asking the Supervisor for an opinion moved to the mail, it and the 12 lines filled up before
# "nobody reads it" did, leaving the sender to not send and ask the Requester to relay by word of mouth --
# **a ruler that rings before the thing it protects is the wrong ruler**.
# What a sender does when it is full is in ai/mail/README.md, "before you send".
MAXMAIL="${MAIL_MAX:-20}"
CAP="${MAIL_CAP:-25}"
TYPES="suggestion hand-over notice request reply"
# 🔴 "Where the detail is" accepts the archive (reported by the Reviewer seat 2026-11-30): once task cards and bug sheets are
# archived as the rules say (`workflow.md` §2: passed for 3 stages, moved in batches into `tasks/archive/` under the same name;
# bugs likewise into `bugs/archive/`), the original path is gone and every `ai/tasks/T-####...` in a letter or an archive row
# went red -- so **a task card any letter ever mentioned could never be archived**, the index only grew and finally hit the
# opening-read cap. What must hold is "this row still leads to the detail", not "it is still where it was": when the original
# path is gone, look in the sibling `archive/` for the same name (or the same prefix).
in_archive() { local p="$1" a
  case "$p" in ai/tasks/archive/*|ai/bugs/archive/*|ai/tasks/*/*|ai/bugs/*/*) return 1;; ai/tasks/*|ai/bugs/*) ;; *) return 1;; esac
  a="${p%/*}/archive/${p##*/}"
  [ -e "$a" ] && return 0
  compgen -G "$a*" >/dev/null 2>&1; }
SEATS="developer reviewer supervisor maintainer"
# [The extra seat on the R&D line] The Researcher exchanges letters **only with the Supervisor and the
# Reviewer** (`ai/roles/researcher.md`: it writes only under `ai/RandD/`, and anything else goes through
# the Supervisor). So it **stays out of the four-seat drop-box matrix** -- wiring it to everyone would
# conjure up files nobody uses, and **a drop-box nobody uses is worse than none**: it makes people think
# they may post there. Only the pairs below are recognized.
# 🔴 **The Reviewer pair was added by the Requester's ruling of 2026-09-25** ("the researcher and the
# supervisor and the reviewer may all exchange letters; sometimes in-project research needs it").
# It came out of a measured case: the Reviewer asked the Supervisor to pass material to the Researcher;
# the Supervisor relayed it 8.5 hours later and both letters said "just pass it on" -- **pure forwarding,
# zero verification** -- while the Researcher had already read it itself (it may read the whole repo).
# **That checkpoint was already covered by the Reviewer's own duty to verify**; all it added was delay.
# 🔴 **Still closed**: Researcher -> Developer (development only takes work from the Reviewer; that split
# is not routed around) and Researcher -> Maintainer (the Maintainer only owns the rules).
# **Opening a channel is not opening write access**: writing `ai/memory.md` or touching anything outside
# `ai/RandD/` still goes through the Supervisor.
RND_SEAT="${RND_SEAT:-researcher}"; RND_PEERS="${RND_PEERS:-supervisor reviewer}"
# [Drop-boxes from another project] another project (say, one that consumes what this project produces) may post
# into this project's mail directly, **but the opening is registered first**: its name goes into MAIL_EXT= in
# ops/verify/paths.env (space-separated; that file is seed -- the project's own list, never part of FRAME).
# **An unregistered sender is a drop-box out of nowhere, and goes red**; outside letters may only go to MAIL_EXT_PEERS
# (by default the Reviewer and the Supervisor) -- development takes work only from the Reviewer, and rules questions
# go to their own Maintainer. An environment variable wins over paths.env (for reverse assertions run on a copy).
_ext_env="${MAIL_EXT-__unset__}"
[ -f ops/verify/paths.env ] && . ops/verify/paths.env
[ "$_ext_env" != "__unset__" ] && MAIL_EXT="$_ext_env"
MAIL_EXT="${MAIL_EXT:-}"; MAIL_EXT_PEERS="${MAIL_EXT_PEERS:-reviewer supervisor}"
bad=0; nbox=0; nout=0
today=$(date +%s)

for f in "$D"/to-*/from-*.md; do
  [ -f "$f" ] || continue
  recv=$(basename "$(dirname "$f")"); recv=${recv#to-}
  sender=$(basename "$f" .md); sender=${sender#from-}
  nbox=$((nbox+1))
  # the recipient must be a seat of this project (a reply to another project goes into THEIR repo's mail, not a to-<project>/ here)
  case " $SEATS $RND_SEAT " in
    *" $recv "*) : ;;
    *) echo "  x  $f -- recipient \"$recv\" is not a seat of this project: a reply to another project goes into their repo's mail; this drop-box should not exist"; bad=$((bad+1)) ;;
  esac
  # a sender that is not a seat of this project = another project: registered first, and only to MAIL_EXT_PEERS
  case " $SEATS $RND_SEAT " in
    *" $sender "*) : ;;
    *)
      case " $MAIL_EXT " in
        *" $sender "*)
          nout=$((nout+1))
          case " $MAIL_EXT_PEERS " in
            *" $recv "*) : ;;
            *) echo "  x  $f -- the outside project \"$sender\" may only write to: $MAIL_EXT_PEERS (development takes work only from the Reviewer; rules questions go to their own Maintainer)"; bad=$((bad+1)) ;;
          esac ;;
        *) echo "  x  $f -- stranger's drop-box: sender \"$sender\" is not a seat of this project and is not registered as an outside project (MAIL_EXT= in ops/verify/paths.env). A drop-box out of nowhere is worse than none: register it if the Requester approved it, delete it if not"; bad=$((bad+1)) ;;
      esac ;;
  esac
  # the Researcher's drop-boxes may only pair with the peers listed above
  if [ "$recv" = "$RND_SEAT" ] || [ "$sender" = "$RND_SEAT" ]; then
    other="$sender"; [ "$sender" = "$RND_SEAT" ] && other="$recv"
    case " $RND_PEERS " in
      *" $other "*) : ;;
      *) echo "  x  $f -- the Researcher seat only exchanges letters with: $RND_PEERS (see ai/roles/researcher.md); this drop-box should not exist"; bad=$((bad+1)) ;;
    esac
  fi
  [ "$recv" = "$sender" ] && { echo "  x  $f -- a seat sending itself mail; this file should not exist"; bad=$((bad+1)); }
  n=$(wc -l < "$f")
  [ "$n" -gt "$CAP" ] && { echo "  x  $f  $n lines / cap $CAP -- full does not mean raise the cap; it means nobody reads it or the letters are too fragmented"; bad=$((bad+1)); }
  rows=0
  while IFS= read -r line; do
    # Table data rows only: it has to start with |. **Prose and the intro also contain the word "read",
    # and without skipping them they get parsed as letters** (the first version reported 124 false reds that way).
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*|'| Date '*|'|Date'*) continue;; esac
    stripped=$(printf '%s' "$line" | tr -d '| ')
    [ -z "$stripped" ] && continue
    IFS='|' read -r _ c1 c2 c3 c4 c5 _rest <<< "$line"
    trim() { printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'; }
    d=$(trim "${c1:-}"); what=$(trim "${c2:-}"); where=$(trim "${c3:-}")
    typ=$(trim "${c4:-}"); reply=$(trim "${c5:-}")
    tag="$f: $(printf '%s' "$what" | cut -c1-24)"
    rows=$((rows+1))
    # (1) none of the five columns may be empty
    for pair in "Date:$d" "What I have to do:$what" "Where the detail is:$where" "Type:$typ" "Reply needed:$reply"; do
      [ -n "${pair#*:}" ] || { echo "  x  $tag -- the \"${pair%%:*}\" column is empty (write - when there is nothing)"; bad=$((bad+1)); }
    done
    # (2) date format and staleness
    if ! printf '%s' "$d" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'; then
      echo "  x  $tag -- the date \"$d\" is not YYYY-MM-DD"; bad=$((bad+1))
    else
      ts=$(date -d "$d" +%s 2>/dev/null || echo "$today")
      age=$(( (today - ts) / 86400 ))
      [ "$age" -gt "$STALE_DAYS" ] && { echo "  x  stale $age days with nobody handling it: $tag -- either handle it, or the sender withdraws it and takes another route"; bad=$((bad+1)); }
    fi
    # (3) Type and Reply needed may only hold the defined values
    # 🔴 **Letters from an outside project only have to be recognisable** (Requester 2026-10-30: our project and another will exchange UI letters
    #    from now on, "make this stop going red"). The other side has its own style -- "no (one line once the prototype is out)", "FYI + request" --
    #    the meaning is clear, and a red only pushes someone to edit a letter another repo wrote. Rule: Reply needed starts with yes / no
    #    (the note in brackets stays); Type contains one known type word ("FYI" counts as "notice"). The no-reply-to-reply/notice rule still
    #    applies, on the recognised value. Letters among this project's own seats are not relaxed.
    ext=0; case " $SEATS $RND_SEAT " in *" $sender "*) ;; *) ext=1;; esac
    if [ "$ext" = 1 ]; then
      case "$reply" in no*|No*) reply=no;; yes*|Yes*) reply=yes;; esac
      t2=""; for w in $TYPES; do case "$typ" in *"$w"*) t2="$w"; break;; esac; done
      [ -z "$t2" ] && case "$typ" in *FYI*|*fyi*) t2=notice;; esac
      [ -n "$t2" ] && typ="$t2"
    fi
    grep -qw -- "$typ" <<< "$TYPES" || { echo "  x  $tag -- \"Type\" says \"$typ\"; only these are allowed: $TYPES"; bad=$((bad+1)); }
    case "$reply" in yes|no) ;; *) echo "  x  $tag -- \"Reply needed\" says \"$reply\"; only \"yes\" or \"no\""; bad=$((bad+1));; esac
    # No chat loops: **a "reply" and a "notice" may never ask for a reply**.
    # The criterion (set by the Requester on 2026-09-15): **reply only when reading it raised a new question you cannot settle**;
    # if you did it, settled it yourself, or it was only a notice, **no reply at all** -- **the archive row is the receipt**.
    if [ "$reply" = "yes" ]; then
      case "$typ" in
        reply|notice) echo "  x  $tag -- type \"$typ\" may not ask for a reply (one round trip is the limit; if it cannot be settled, change tracks: open a task, or have the Requester call it)"; bad=$((bad+1));;
      esac
    fi
    # Courtesy receipts are red on sight (the Requester: "things like 'got it, thanks, great suggestion' that do nothing need no reply").
    # How it judges: strike the courtesy words out one by one and **nothing is left** = this letter carries nothing to do.
    core=$(printf '%s' "$what" | sed 's/[`*"'"'"' .,;:!?()]//g')
    resid=$(printf '%s' "$core" | sed -e 's/[Gg]otit//g' -e 's/[Rr]eceived//g' -e 's/[Tt]hanks//g' -e 's/[Tt]hankyou//g' \
      -e 's/[Nn]oted//g' -e 's/[Uu]nderstood//g' -e 's/[Dd]one//g' -e 's/[Aa]greed//g' -e 's/[Aa]gree//g' \
      -e 's/[Yy]our//g' -e 's/suggestion//g' -e 's/proposal//g' -e 's/[Gg]reat//g' -e 's/[Gg]ood//g' -e 's/[Nn]ice//g' -e 's/[Oo][Kk]//g')
    if [ -z "$resid" ]; then
      echo "  x  $tag -- a courtesy receipt is not a letter (got it / thanks / great): if it carries nothing to do, do not send it; the archive row is the receipt"; bad=$((bad+1))
    fi
    # 🔴 Between the Developer and Reviewer seats, **any letter that mentions T-#### / B-#### is red**.
    # The Requester, 2026-09-15: "problems and feedback during development, especially between the developer and the reviewer,
    # **mostly do not go through letters** but through the project's existing agreed way of recording tasks,
    # **otherwise the development trail gets lost**".
    if { [ "$recv" = developer ] && [ "$sender" = reviewer ]; } || { [ "$recv" = reviewer ] && [ "$sender" = developer ]; }; then
      if printf '%s %s' "$what" "$where" | grep -qE '\b(T|B)-[0-9]{4}\b'; then
        echo "  x  $tag -- the Developer and Reviewer seats may not discuss tasks/bugs by mail: this one hangs off $(printf '%s %s' "$what" "$where" | grep -oE '\b(T|B)-[0-9]{4}\b' | sort -u | paste -sd' ' -); write it into that task/bug file (lose the ledger and you lose the development trail)"; bad=$((bad+1))
      fi
    fi
    # (4) "What I have to do" may not be just an ID (that is handing out work, which belongs in ai/tasks/ or ai/bugs/)
    idonly=$(printf '%s' "$what" | tr -d '`* ')
    if printf '%s' "$idonly" | grep -qE '^(T|B|AD|M)-[0-9]+$'; then
      echo "  x  $tag -- \"What I have to do\" is only an ID = handing out work through the mail; work goes to the ledger, the mail carries words"; bad=$((bad+1))
    fi
    # (5) the detail paths have to resolve (several separated by spaces or middots; - means none)
    # 🔴 **Not for letters from an outside project**: it writes paths **in its own repository**, which do not exist here (2026-10-30, measured: an outside
    #    project's first letter had 3 "does not resolve" reds, all false). Check those in its repository; this one can only judge its own paths.
    case " $SEATS $RND_SEAT " in *" $sender "*) ext=0;; *) ext=1;; esac
    if [ "$ext" = 0 ] && [ "$where" != "—" ] && [ "$where" != "-" ]; then
      # [Why not tr] `tr` substitutes **by byte**, and the CJK separators are multibyte, so it also rewrites bytes
      # inside a CJK filename -- **truncating the path into a name that does not exist and reporting a false red**
      # (measured and reported by the Supervisor seat on 2026-09-15). **Use sed, which works on characters.**
      for pth in $(printf '%s' "$where" | sed -E 's/(`|·|,)/ /g' | grep -oE '[A-Za-z0-9_./-]+/[^[:space:]]+' || true); do
        # [Test that the file exists, not what is appended] A letter often writes `ai/rules/laws.md:33` to point at a line.
        # What must hold is that **the file still exists**; the line number is not part of the path.
        # Without stripping it every such reference goes falsely red, and the only way to clear a false red
        # would be to drop the line number — **a rule that forces people to write less precisely**.
        pth="${pth%%:*}"
        [ -z "$pth" ] && continue
        [ -e "$pth" ] || in_archive "$pth" || { echo "  x  $tag -- the detail path does not resolve: $pth (neither where it was nor in archive/)"; bad=$((bad+1)); }
      done
    fi
    # (6) never marked read in place
    case "$line" in *'~~'*) echo "  x  $tag -- the mailbox may not carry a strike-through; once handled, move it into archive/"; bad=$((bad+1));; esac
  done < "$f"
  # the letter cap: when full the sender adds nothing new (folds into their most recent letter) and the recipient is due to clear it
  [ "$rows" -gt "$MAXMAIL" ] && { echo "  x  $f -- $rows unhandled letters / cap $MAXMAIL: the sender adds nothing new (fold it into the most recent letter), the recipient is due to clear it; work belongs in a task"; bad=$((bad+1)); }

  # (7) the same letter sent twice (the same "what I have to do" appearing more than once in this file)
  dup=$(awk -F'|' '/^\|/ {
      if ($0 ~ /^\|---/) next; if ($0 ~ /^\| *Date /) next;
      what=$3; gsub(/^[ \t]+|[ \t]+$/, "", what); if (what == "") next; c[what]++
    } END { for (k in c) if (c[k] > 1) print c[k] " x " k }' "$f")
  if [ -n "$dup" ]; then
    while IFS= read -r line; do
      echo "  x  $f -- the same letter was sent more than once: $line (edit that one instead of sending another)"; bad=$((bad+1))
    done <<< "$dup"
  fi

  # 🔴 (7b) Developer seat <-> Reviewer seat: **this pair has almost no reason to mail at all**
  # The Requester, 2026-09-15: "the Reviewer and the Developer basically have no need to mail each other; the cases are very few".
  # So these two drop-boxes get two stricter rules: **only "request" or "notice"** (suggestion / hand-over / reply all mean
  # task talk is happening), and **at most 1 unhandled letter** (a second one means the mail is being used as a dev channel).
  if { [ "$recv" = developer ] && [ "$sender" = reviewer ]; } || { [ "$recv" = reviewer ] && [ "$sender" = developer ]; }; then
    badtyp=$(awk -F'|' '/^\|/ {
        if ($0 ~ /^\|---/) next; if ($0 ~ /^\| *Date /) next;
        what=$3; typ=$5; gsub(/^[ \t]+|[ \t]+$/, "", what); gsub(/^[ \t]+|[ \t]+$/, "", typ);
        if (what == "") next;
        if (typ != "request" && typ != "notice") print typ " <- " substr(what,1,24)
      }' "$f")
    if [ -n "$badtyp" ]; then
      while IFS= read -r line; do
        echo "  x  $f -- only \"request\" or \"notice\" is allowed between these two seats; this one is \"$line\": approach / verdict / task talk all go into T-#### or B-####"; bad=$((bad+1))
      done <<< "$badtyp"
    fi
    if [ "$rows" -gt 1 ]; then
      echo "  x  $f -- $rows unhandled letters between these two seats (cap 1): **they basically do not need to mail each other**; put the rest in the task or bug file"; bad=$((bad+1))
    fi
  fi

  # (8) (dropped 2026-10-05) this used to red "more than 3 non-notice letters from one sender"; only the letter cap above (MAIL_MAX) remains.

  # 🔴 (12) No letters outside the table (Reviewer seat 2026-10-16 wrote two letters as paragraphs under the table; they sat unseen for 7 days:
  # every check above reads table rows only, so **those two were invisible to the guard** -- not counted, never aged, easy to miss when scanning the table).
  # Rule: after the header, any non-blank line that does not start with | is "prose outside the table". Over three lines goes into a file; the letter keeps only the path (ai/mail/README.md).
  outside=$(awk '/^\|/ { t=1; next } t && NF { n++ } END { print n+0 }' "$f")
  if [ "$outside" -gt 0 ]; then
    echo "  x  $f -- $outside line(s) of prose under the table: one letter is one table row (over three lines goes into a file, the row keeps the path); a letter outside the table is invisible to the guard, never aged or counted"; bad=$((bad+1))
  fi
done

# (9) the archive: one file per seat per month . **a five-column header** . **five columns in every row** . the outcome is
#     not empty . the detail paths resolve
# [Why the filename matters] One shared archive = all four seats appending to the same end of the same file,
# and **a git conflict is then a certainty** (pointed out by the Requester on 2026-09-15).
# **The archive belongs to the recipient**: a letter the Maintainer seat sent to the Supervisor seat is archived by the
# Supervisor seat into `supervisor-<YYYY-MM>.md` -- **a letter belongs to whoever it was sent to**.
#
# [Why it grew from "the outcome is not empty" to "the header and the column count"] 2026-11-06, a consumer project's
# Reviewer seat: an archive row kept only "can copy a few, can borrow a few", dropping both the conclusion (a technology
# choice) and the path in "Where the detail is"; it took digging the original letter out of git history to get them back.
# Checking only that the last cell has text **is checking the shadow of the text, not the thing that must hold**. What must
# hold is "this row still leads back to the conclusion and the detail", so four things are checked: the header is the five
# columns the README gives . every row has as many columns as the header . "Outcome" is not empty . the paths in "Where the
# detail is" pass `test -e` (or are found in archive/, see in_archive above).
#
# 🔴 How columns are cut: **only on unescaped `|`** (write `\|` for a literal bar in the text). A plain `awk -F'|'` takes a bare
# bar in the text for a column edge, cuts a sixth column, "Outcome" comes out empty and a good row goes red (the shape
# measured while migrating 70 old rows on 2026-11-06; this guard's first version fell into the same kind of hole).
ARCH_COLS="Date|From|What had to be done|Where the detail is|Outcome"
# Escaped bars `\|` become a placeholder before cutting and are put back after (bash expansion, not sed: in a BRE `\|`
# means "or" and would match the empty string too)
arch_split() { local s="$1"; s="${s//\\|/$'\001'}"; printf '%s' "$s"; }
arch_ncell() { arch_split "$1" | awk '{ l=$0; sub(/^[ \t]*\|/,"",l); sub(/[ \t]*\|[ \t]*$/,"",l); print split(l,a,"|") }'; }
arch_cell() {  # $1=row $2=which cell (from 1)
  local v
  v=$(arch_split "$1" | awk -v k="$2" '{ l=$0; sub(/^[ \t]*\|/,"",l); sub(/[ \t]*\|[ \t]*$/,"",l)
    n=split(l,a,"|"); if (k<=n) { v=a[k]; gsub(/^[ \t]+|[ \t]+$/,"",v); print v } }')
  v="${v//$'\001'/\\|}"; printf '%s' "$v"
}
for f in "$D"/archive/*.md; do
  [ -f "$f" ] || continue
  bn=$(basename "$f")
  if ! printf '%s' "$bn" | grep -qE "^(developer|reviewer|supervisor|maintainer|$RND_SEAT)-[0-9]{4}-[0-9]{2}\.md$"; then
    echo "  x  $f -- the archive filename must be one per seat per month: <seat>-<YYYY-MM>.md (one shared file guarantees git conflicts)"; bad=$((bad+1))
  fi
  # (a) the five-column header: the first table row (separator rows skipped)
  hdr=""
  while IFS= read -r line; do
    line="${line%$'\r'}"                        # some archives are written with CRLF; without this the trailing `|` is not stripped and one column too many is cut
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*) continue;; esac
    hdr="$line"; break
  done < "$f"
  got=""; if [ -n "$hdr" ]; then
    hn=$(arch_ncell "$hdr"); i=1
    while [ "$i" -le "$hn" ]; do [ -n "$got" ] && got="$got|"; got="$got$(arch_cell "$hdr" "$i")"; i=$((i+1)); done
  fi
  if [ "$got" != "$ARCH_COLS" ]; then
    echo "  x  $f -- the archive header must be the five columns \"| Date | From | What had to be done | Where the detail is | Outcome |\", it is: ${got:-no header}"
    bad=$((bad+1))
  fi
  # (b) five columns per row . (c) the outcome is not empty . (d) the detail paths resolve
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*) continue;; esac
    [ "$line" = "$hdr" ] && continue
    n=$(arch_ncell "$line"); [ "$n" -eq 0 ] && continue
    tag="$f: $(arch_cell "$line" 1)"
    if [ "$n" -ne 5 ]; then
      echo "  x  $tag -- archive row has $n columns / the header 5: fill it to the header (write - when there is nothing); a bar in the text is written \\|"; bad=$((bad+1)); continue
    fi
    where=$(arch_cell "$line" 4); res=$(arch_cell "$line" 5)
    [ -n "$where" ] || { echo "  x  $tag -- \"Where the detail is\" is empty (write - when there is nothing)"; bad=$((bad+1)); }
    [ -n "$res" ] || { echo "  x  $tag -- an archive row does not state the outcome (did it / turned into T-#### / refused: reason)"; bad=$((bad+1)); }
    case "$where" in —|-|'') continue;; esac
    # Paths are taken the same way as in the mailbox: separators replaced as whole characters -- **not tr, and not inside
    # brackets**: both count bytes under the C locale and truncate CJK filenames into false reds (Supervisor seat
    # 2026-11-27, measured: run on its own without a UTF-8 environment it reported 3 extra, all files present).
    for pth in $(printf '%s' "$where" | sed -E 's/(`|·|、|,|，)/ /g' | grep -oE '[A-Za-z0-9_./-]+/[^[:space:]]+' || true); do
      case "$pth" in *…*|*'*'*|*'{'*|*'\'*) continue;; esac   # A...B abbreviations / globs / escaped notation: **what cannot be judged is not judged**
      pth="${pth%%:*}"
      for z in '）' ')' '」' '』' '”' '〉' '》' '】'; do pth="${pth%"$z"}"; done   # a quoted suffix is removed as a whole string, whatever the locale
      [ -z "$pth" ] && continue
      # Only **this repository's own** paths are judged: not `src/` -- letters often cite an upstream project's `src/*`,
      # which is not in this repository and would be a false red. `to-xxx/...` is the mailbox's relative form (relative to `ai/mail/`).
      case "$pth" in
        ai/*|ops/*|docs/*|product/*|claude-outputs/*|archive/*|dist/*|tmp/*|schemas/*) chk="$pth" ;;
        to-*/*) chk="ai/mail/$pth" ;;
        *) continue ;;
      esac
      [ -e "$chk" ] && continue
      compgen -G "$chk*" >/dev/null 2>&1 && continue        # a filename-prefix short form like `ai/tasks/T-0143` resolves if it matches
      in_archive "$chk" && continue                          # a task card / bug sheet was archived: found in archive/ counts
      echo "  x  $tag -- \"Where the detail is\" does not resolve: $pth (neither where it was nor in archive/; an archive row must answer \"where is the detail\")"; bad=$((bad+1))
    done
  done < "$f"
done

# (10) all three drop-boxes exist for each of the four seats (a missing one means that pair cannot deliver)
for r in $SEATS; do
  for s in $SEATS; do
    [ "$r" = "$s" ] && continue
    [ -f "$D/to-$r/from-$s.md" ] || { echo "  x  $D/to-$r/from-$s.md is missing -- $s cannot deliver to $r"; bad=$((bad+1)); }
  done
done

# (11) Both drop-boxes must exist between the Researcher and each of its peers
# (the R&D line uses them; see ai/rules/layout.md 2, RandD/)
for peer in $RND_PEERS; do
  for pair in "to-$RND_SEAT/from-$peer.md" "to-$peer/from-$RND_SEAT.md"; do
    [ -f "$D/$pair" ] || { echo "  x  missing $D/$pair -- the Researcher and the $peer cannot post letters to each other"; bad=$((bad+1)); }
  done
done

# 🔴 **The verdict is always the last line** (Reviewer seat 2026-11-30: seats judge red/green by `tail -1`; MAIL-FAIL used to be
# followed by a line of advice, so red was read as not red and that round committed with it). The advice goes before the verdict.
if [ "$bad" -gt 0 ]; then
  echo
  echo "  The rules are in $D/README.md: unread only . move it into archive/<recipient>-<YYYY-MM>.md once handled . the mail carries words, the ledger carries work."
  echo "MAIL-FAIL ($bad)"
  exit 1
fi
echo "MAIL-OK ($nbox drop-boxes scanned ($nout from outside projects), $(cat "$D"/to-*/from-*.md 2>/dev/null | grep -cE '^\| 2[0-9]{3}-' || true) unhandled, none overdue)"

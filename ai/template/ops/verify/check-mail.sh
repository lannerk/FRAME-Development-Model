#!/usr/bin/env bash
# check-mail: 席间信箱有没有烂掉。
# 用法：bash ops/verify/check-mail.sh
#       MAIL_DIR=/tmp/mailtest bash ops/verify/check-mail.sh   ← 反向断言请指到拷贝上做
# 退出码 0 = 信箱干净；1 = 有问题；2 = 结构不对。
#
# 【为什么要这条】信箱是给「话」用的，最容易烂成两种样子：
#   ① **变成公告板**：已读的信留在里面堆着，下一个人就不再认真看（收件簿当年就是这么烂的）；
#   ② **变成第二本台账**：把派活写进信里，和 ai/tasks/ 两处不一致，谁也不知道哪边是真的。
# 所以这条守门判的是**要保的那件事**：信箱里只剩「还没人处置的话」。
#
# 【为什么是 to-<收信席>/from-<发信席>.md 这种布局】**一个发信人一份，谁都不碰别人的文件**——
# 归档拆成一席一份之后，投递口还剩最后一处共写面：三个发信人往同一份信箱尾巴上追加，
# git 会在同一个 hunk 上冲突（需求方用 Windows SourceTree，解冲突要落到他头上）。拆到这一层就归零了。
# **发信人写在文件名里，所以信里不再有「谁发的」那一栏**（同一个事实不双写）。
#
# 【判十七条】字段齐 · 路径指得到 · 不许原处标已读 · 不许躺过 7 天 · 每份不许超 20 封（文件 25 行）·
#   「要我做什么」不许只是一个编号（那是派活）· 不许发客套回执 ·
#   「答复」「通知」不许再要求回信（防对聊死循环）· 同一封信不许重复发 ·
#   外部项目的投递口先登记、只发给审查席与监督席 · 收信席得是本项目的席位 · 四席各三份投递口都得在 ·
#   归档一席一月一份、每行带处置结果（共用一份必然 git 冲突）· **归档只许增不许减** ·
#   **开发席↔审查席之间不许拿信箱谈任务/bug**（丢了台账就丢了开发追踪）·
#   这一对**类型只许「请求」「通知」、未处置最多 1 封**（需求方：它们基本上不需要互相发信）·
#   **表格外不许写信**（写在表外的信守门看不见）。
set -u
# 🔴 **只读的 git 调用一律不许建 index.lock**（监督席 2026-09-24 报的根因，实测过两次）：
# Cowork 本机工作区默认**没有删除权限**，而 `git status` / `git diff` 这类只读调用会顺手刷新索引、
# **建得出 `.git/index.lock` 却删不掉**——于是守门跑一次就在需求方的仓库里留一把死锁，
# 下一次提交（包括他自己在 SourceTree 里的）全被挡住。判的是「**别在别人的仓库里留锁**」，
# 不是「脚本能不能跑通」。`GIT_OPTIONAL_LOCKS=0` 让 git 跳过这类可选的锁；真正要写的 `add`/`commit`
# 照常拿它自己的锁，不受影响。
export GIT_OPTIONAL_LOCKS=0
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT" || exit 2
D="${MAIL_DIR:-ai/mail}"
[ -d "$D" ] || { echo "找不到 $D"; exit 2; }
# 反向断言别在真信箱上造错、再用「删掉带某个词的行」收尾——**真的信会被一起删掉**，这一轮发生过一次。
STALE_DAYS="${MAIL_STALE_DAYS:-7}"
# 🔴 上限两个数（需求方 2026-10-05 从「文件 12 行、同一发信人非通知类 ≤3 封」放宽）：每份投递口**最多 20 封**未处置，
# 文件 25 行（表头 5 行 ＋ 20 封）。「非通知类 ≤3 封」那条取消：请监督席给意见改走信之后，它和 12 行在「没人读」
# 之前就先顶满，逼得发信人不发、请需求方口头转告——**尺子比要保的那件事先响，就是尺子错了**。
# 满了之后发信人的出路写在 ai/mail/README.md「发信之前」：补充修改改原信，满了并进最近一封。
MAXMAIL="${MAIL_MAX:-20}"
CAP="${MAIL_CAP:-25}"
TYPES="建议 转告 通知 请求 答复"
# 🔴 「细节在哪」认归档（审查席 2026-11-30 报来）：任务卡、bug 单按规矩归档后（`workflow.md` §二：已过满 3 段成批移进
# `tasks/archive/`、按原名平铺；bug 同理进 `bugs/archive/`）原路径就没了，信和归档行里写的 `ai/tasks/T-####…` 一律判「指不到」——
# 于是**被信引用过的任务卡永远归不了档**，索引只涨不缩，最后顶到开场必读的硬顶。要保的是「顺着这一行找得回细节」，
# 不是「它还在原处」：原处没有，就到同级的 `archive/` 里找同名（或同前缀）的那一份。
in_archive() { local p="$1" a
  case "$p" in ai/tasks/archive/*|ai/bugs/archive/*|ai/tasks/*/*|ai/bugs/*/*) return 1;; ai/tasks/*|ai/bugs/*) ;; *) return 1;; esac
  a="${p%/*}/archive/${p##*/}"
  [ -e "$a" ] && return 0
  compgen -G "$a*" >/dev/null 2>&1; }
SEATS="developer reviewer supervisor maintainer"
# 【R&D 线的编外座位】研究席**只和监督席、审查席通信**（`ai/roles/researcher.md`：它写只在 `ai/RandD/`，
# 要动别的目录得请监督席）。所以它**不进四席的投递口矩阵**——全连会凭空多出没人用的文件，
# 而**没人用的投递口比没有更坏**：它会让人以为可以往那儿发。只认下面这两对。
# 🔴 **审查席这一对是需求方 2026-09-25 拍板加的**（原话：「研究员和监督和审查都可以互通信，
# 有时候是做一些项目内研究需要」）。起因是另一个用 FRAME 的项目实测：审查席请监督席转达给研究席，
# 监督席 8.5 小时后才转、而且两封都是「转达即可」的**纯转发零核实**，研究席其实早自己读到了
# （它有权读整个仓库）。**这一道把关本来就被审查席自己的验证义务覆盖了**，留着只剩延迟。
# 🔴 **仍然不开的两条**：研究席 → 开发席（开发只从审查席接活，这条分权不绕）·
# 研究席 → 维护席（维护只管规矩）。**通信放开 ≠ 写权限放开**：研究席写 `ai/memory.md`、
# 动 `ai/RandD/` 以外的目录，照旧要请监督席。
RND_SEAT="${RND_SEAT:-researcher}"; RND_PEERS="${RND_PEERS:-supervisor reviewer}"
# 【外部项目的投递口】别的项目（比如用到本项目产出的使用方）可以直接往本项目的信箱递话，**但口子要先登记**：
# 项目名写进 ops/verify/paths.env 的 MAIL_EXT=（空格分隔；那一份是 seed，项目自己的清单，不进 FRAME）。
# **没登记的陌生发信人 = 凭空多出来的投递口，报红**；外部信只许发给 MAIL_EXT_PEERS（默认审查席、监督席）——
# 开发只从审查席接活，规矩的事找对方自己的维护席。环境变量优先于 paths.env（反向断言在拷贝上做时用）。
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
  # 收信席得是本项目的席位（给外部项目的答复写进**对方仓库**的信箱，不在这里开 to-<外部项目>/）
  case " $SEATS $RND_SEAT " in
    *" $recv "*) : ;;
    *) echo "  ✗  $f —— 收信席「$recv」不是本项目的席位：给外部项目的答复写进对方仓库的信箱，这份不该存在"; bad=$((bad+1)) ;;
  esac
  # 发信人不是本项目的席位 = 外部项目：要先登记，且只许发给 MAIL_EXT_PEERS
  case " $SEATS $RND_SEAT " in
    *" $sender "*) : ;;
    *)
      case " $MAIL_EXT " in
        *" $sender "*)
          nout=$((nout+1))
          case " $MAIL_EXT_PEERS " in
            *" $recv "*) : ;;
            *) echo "  ✗  $f —— 外部项目「$sender」只许发给：$MAIL_EXT_PEERS（开发只从审查席接活，规矩的事找对方自己的维护席）"; bad=$((bad+1)) ;;
          esac ;;
        *) echo "  ✗  $f —— 陌生投递口：发信人「$sender」不是本项目的席位，也没登记成外部项目（ops/verify/paths.env 的 MAIL_EXT=）。凭空多出来的投递口比没有更坏：需求方批了就登记，没批就删"; bad=$((bad+1)) ;;
      esac ;;
  esac
  # 研究席的投递口只许配监督席
  if [ "$recv" = "$RND_SEAT" ] || [ "$sender" = "$RND_SEAT" ]; then
    other="$sender"; [ "$sender" = "$RND_SEAT" ] && other="$recv"
    case " $RND_PEERS " in
      *" $other "*) : ;;
      *) echo "  ✗  $f —— 研究席只和这几席通信：$RND_PEERS（见 ai/roles/researcher.md），这份投递口不该存在"; bad=$((bad+1)) ;;
    esac
  fi
  [ "$recv" = "$sender" ] && { echo "  ✗  $f —— 自己给自己发信，这份不该存在"; bad=$((bad+1)); }
  n=$(wc -l < "$f")
  [ "$n" -gt "$CAP" ] && { echo "  ✗  $f  $n 行 / 上限 $CAP —— 满了不是加大上限，是没人读或者发信太碎"; bad=$((bad+1)); }
  rows=0
  while IFS= read -r line; do
    # 只认表格数据行：必须以 | 开头。**正文和引言里也有「已读」这种词，不跳开就会被当成信解析**
    #（第一版就栽在这儿：标题和引言被解析成了三封空信，一口气报出 124 处假红）。
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*|'| 日期 '*|'|日期'*) continue;; esac
    stripped=$(printf '%s' "$line" | tr -d '| ')
    [ -z "$stripped" ] && continue
    IFS='|' read -r _ c1 c2 c3 c4 c5 _rest <<< "$line"
    trim() { printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'; }
    d=$(trim "${c1:-}"); what=$(trim "${c2:-}"); where=$(trim "${c3:-}")
    typ=$(trim "${c4:-}"); reply=$(trim "${c5:-}")
    tag="$f: $(printf '%s' "$what" | cut -c1-24)"
    rows=$((rows+1))
    # ① 五栏都不许空
    for pair in "日期:$d" "要我做什么:$what" "细节在哪:$where" "类型:$typ" "要不要回:$reply"; do
      [ -n "${pair#*:}" ] || { echo "  ✗  $tag —— 「${pair%%:*}」栏是空的（没有就写 —）"; bad=$((bad+1)); }
    done
    # ② 日期格式与超期
    if ! printf '%s' "$d" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'; then
      echo "  ✗  $tag —— 日期「$d」不是 YYYY-MM-DD"; bad=$((bad+1))
    else
      ts=$(date -d "$d" +%s 2>/dev/null || echo "$today")
      age=$(( (today - ts) / 86400 ))
      [ "$age" -gt "$STALE_DAYS" ] && { echo "  ✗  陈信 $age 天没人处置：$tag —— 要么处置，要么发信人收回改走别的路"; bad=$((bad+1)); }
    fi
    # ③ 类型与要不要回只许是定好的值
    # 🔴 **外部项目的信放宽成「认得出就行」**（需求方 2026-10-30：一个消费项目要和另一个项目长期互通界面开发的信，「请你让这个不要变红」）：
    #    对方有自己的写法——「不要（原型出来时发一行即可）」「知会 + 请求」——意思清楚，判红只会逼人去改别人仓库写进来的信。
    #    规则：「要不要回」以「要」或「不要」开头即可（括号里的说明留着）；「类型」里含一个认得的类型词即可（「知会」按「通知」认）。
    #    后面「答复/通知不许再要回信」照样判，用的是认出来的那个值。本项目四席之间的信不放宽。
    ext=0; case " $SEATS $RND_SEAT " in *" $sender "*) ;; *) ext=1;; esac
    if [ "$ext" = 1 ]; then
      case "$reply" in 不要*) reply=不要;; 要*) reply=要;; esac
      t2=""; for w in $TYPES; do case "$typ" in *"$w"*) t2="$w"; break;; esac; done
      [ -z "$t2" ] && case "$typ" in *知会*) t2=通知;; esac
      [ -n "$t2" ] && typ="$t2"
    fi
    grep -qw -- "$typ" <<< "$TYPES" || { echo "  ✗  $tag —— 「类型」写的是「$typ」，只许是：$TYPES"; bad=$((bad+1)); }
    case "$reply" in 要|不要) ;; *) echo "  ✗  $tag —— 「要不要回」写的是「$reply」，只许「要」或「不要」"; bad=$((bad+1));; esac
    # 🔴 防对聊死循环：**「答复」和「通知」一律不许再要求回信**。
    # 判据（需求方 2026-09-15 定的）：**只有「看完冒出新问题、自己定不了、要再问一次」才回信**；
    # 照做了／自己拍了板／只是通知，**一概不回**——**归档那一行就是回执**。
    if [ "$reply" = "要" ]; then
      case "$typ" in
        答复|通知) echo "  ✗  $tag —— 类型「$typ」不许再要求回信（一来一回就到顶；还谈不完换轨：开任务，或请需求方拍板）"; bad=$((bad+1));;
      esac
    fi
    # 🔴 客套回执直接判红（需求方原话：「已收到，谢谢，你的提议很好之类的无任何作用的不需要回信」）。
    # 判据：把客套词一个个划掉，**划完什么都不剩** = 这封信没带任何要做的事。
    core=$(printf '%s' "$what" | sed -E 's/(`|\*|「|」| |。|；|;|：|:|！|!|\?|？|,|，|\.|、|~|～|（|）|\(|\))//g')   # 分支不用方括号：见下面 ⑤ 的说明
    resid=$(printf '%s' "$core" | sed -e 's/已收到//g' -e 's/收到//g' -e 's/谢谢//g' -e 's/多谢//g' \
      -e 's/好的//g' -e 's/知道了//g' -e 's/明白了//g' -e 's/明白//g' -e 's/已处理//g' -e 's/处理完了//g' \
      -e 's/同意//g' -e 's/赞同//g' -e 's/认可//g' -e 's/你的//g' -e 's/提议//g' -e 's/建议//g' \
      -e 's/很好//g' -e 's/不错//g' -e 's/辛苦了//g' -e 's/辛苦//g' -e 's/[Oo][Kk]//g' -e 's/[Tt]hanks//g')
    if [ -z "$resid" ]; then
      echo "  ✗  $tag —— 客套回执不算信（收到／谢谢／很好这类）：不带要做的事就别发，归档行才是回执"; bad=$((bad+1))
    fi
    # 🔴 开发席 ↔ 审查席之间，**提到 T-####／B-#### 的信一律报红**。
    # 需求方 2026-09-15 原话：「开发中的问题和反馈、工作，尤其是开发和审查者，**绝大部分情况不是通过发信的**，
    # 而是用之前的项目约定记录方式来处理任务，**否则就会丢失开发追踪信息**」。
    # 判据：这两席之间的话只要挂着某条任务或 bug，**它就属于那个文件**——写进信箱等于把开发追踪从台账里抽走。
    if { [ "$recv" = developer ] && [ "$sender" = reviewer ]; } || { [ "$recv" = reviewer ] && [ "$sender" = developer ]; }; then
      if printf '%s %s' "$what" "$where" | grep -qE '\b(T|B)-[0-9]{4}\b'; then
        echo "  ✗  $tag —— 开发席↔审查席之间**不许拿信箱谈任务/bug**：这条挂着 $(printf '%s %s' "$what" "$where" | grep -oE '\b(T|B)-[0-9]{4}\b' | sort -u | paste -sd' ' -)，写进那个任务/bug 文件里去（丢了台账就丢了开发追踪）"; bad=$((bad+1))
      fi
    fi
    # ④ 「要我做什么」不许只是一个编号（那是派活，该在 ai/tasks/ 或 ai/bugs/）
    idonly=$(printf '%s' "$what" | tr -d '`*《》「」 ')
    if printf '%s' "$idonly" | grep -qE '^(T|B|AD|M)-[0-9]+$'; then
      echo "  ✗  $tag —— 「要我做什么」只写了一个编号＝在用信箱派活；活走台账，信传话"; bad=$((bad+1))
    fi
    # ⑤ 细节路径要指得到（多份用空格或 · 分隔；— 表示没有）
    # 🔴 **外部项目的信不判**：它写的是**它自己仓库里**的路径，在本仓库里本来就不存在（2026-10-30 实测：一个外部项目的第一封信 3 处「指不到」全是假红）。
    #    要核就去对方仓库核；本仓库能判的只有本仓库的路径。
    case " $SEATS $RND_SEAT " in *" $sender "*) ext=0;; *) ext=1;; esac
    if [ "$ext" = 0 ] && [ "$where" != "—" ] && [ "$where" != "-" ]; then
      # 【为什么不用 tr】`tr` 按**字节**替换，中文分隔符（·、，）是多字节，
      # 它会把中文文件名当中的字节也一起换掉，**把路径截断成一个不存在的名字，报出假红**
      #（监督席 2026-09-15 实测报来：`2026-09-15-信箱迁移丢失已处置归档.md` 被截成 `…-信箱`）。
      # 🔴 **sed 的方括号也一样**：它按语言环境算，C 环境下照样按字节（一个消费项目 2026-11-23 实测：Windows 的 Git Bash 从 PowerShell
      # 起时没有 UTF-8 环境，文件名里有「一」「码」就被截断，6 处假红）。所以**每个中文符号写成一个分支**——整个字的字节串
      # 在 UTF-8 里不会出现在别的字中间，任何语言环境下结果都一样。别靠 `export LC_ALL=C.UTF-8`：不是每个系统都有这个环境。
      for pth in $(printf '%s' "$where" | sed -E 's/(`|·|、|,|，)/ /g' | grep -oE '[A-Za-z0-9_./-]+/[^[:space:]]+' || true); do
        # 【判文件在不在，不判后面挂了什么】信里常写 `ai/rules/laws.md:33` 指到行——
        # 要保的那件事是**那个文件还在不在**，行号不是路径的一部分。不去掉的话这种写法一律假红，
        # 而假红的唯一修法是把行号删掉＝**让规矩逼着人写得更含糊**。
        pth="${pth%%:*}"
        [ -z "$pth" ] && continue
        [ -e "$pth" ] || in_archive "$pth" || { echo "  ✗  $tag —— 细节路径指不到：$pth（原处与 archive/ 里都没有）"; bad=$((bad+1)); }
      done
    fi
    # ⑥ 不许在原处标已读
    case "$line" in *已读*|*'~~'*) echo "  ✗  $tag —— 信箱里不许标已读／划掉，处置完要移进 archive/"; bad=$((bad+1));; esac
  done < "$f"
  # 🔴 封数上限：满了发信人别再新增（补充修改改原信，满了并进最近一封），收信人该清了
  [ "$rows" -gt "$MAXMAIL" ] && { echo "  ✗  $f —— 未处置 $rows 封 / 上限 $MAXMAIL：发信人别再新增（并进自己最近那一封），收信人该清了；要动手的事开任务"; bad=$((bad+1)); }

  # 🔴 ⑦ 同一封信重复发（同一句「要我做什么」在这一份里出现两次以上）
  # 需求方 2026-09-15：「相同信息未读，有阻止发信的机制」。典型是维护席连改三轮规范、发了三条「重载规范」——
  # 收信人只会执行一次，剩下两条纯占开场行数。**要补充就改那封信（或改它指向的细节文件），不要再发一封。**
  dup=$(awk -F'|' '/^\|/ {
      if ($0 ~ /^\|---/) next; if ($0 ~ /^\| *日期 /) next;
      what=$3; gsub(/^[ \t]+|[ \t]+$/, "", what); if (what == "") next; c[what]++
    } END { for (k in c) if (c[k] > 1) print c[k] " × " k }' "$f")
  if [ -n "$dup" ]; then
    while IFS= read -r line; do
      echo "  ✗  $f —— 同一封信发了多次：$line（要补充就改那封，别再发一封）"; bad=$((bad+1))
    done <<< "$dup"
  fi

  # 🔴 ⑦之二 开发席 ↔ 审查席：**这一对几乎没有发信的场景**
  # 需求方 2026-09-15 原话：「审查和开发两者**基本上无互相发信的需要，场景很少**」。
  # 所以这两份投递口另加两条更严的：**类型只许「请求」或「通知」**（建议/转告/答复都说明在谈任务），
  # **未处置最多 1 封**（第 2 封就说明在拿信箱当开发通道）。能发的例子见 ai/mail/README.md 那张对照表。
  if { [ "$recv" = developer ] && [ "$sender" = reviewer ]; } || { [ "$recv" = reviewer ] && [ "$sender" = developer ]; }; then
    badtyp=$(awk -F'|' '/^\|/ {
        if ($0 ~ /^\|---/) next; if ($0 ~ /^\| *日期 /) next;
        what=$3; typ=$5; gsub(/^[ \t]+|[ \t]+$/, "", what); gsub(/^[ \t]+|[ \t]+$/, "", typ);
        if (what == "") next;
        if (typ != "请求" && typ != "通知") print typ " ← " substr(what,1,24)
      }' "$f")
    if [ -n "$badtyp" ]; then
      while IFS= read -r line; do
        echo "  ✗  $f —— 这两席之间只许「请求」或「通知」，这封是「$line」：谈任务/方案/结论一律写进 T-####／B-####"; bad=$((bad+1))
      done <<< "$badtyp"
    fi
    if [ "$rows" -gt 1 ]; then
      echo "  ✗  $f —— 这两席之间未处置 $rows 封（上限 1）：**它们基本上不需要互相发信**，剩下的写进任务/bug 文件"; bad=$((bad+1))
    fi
  fi

  # ⑧（2026-10-05 取消）原来这里判「同一发信人非通知类堆过 3 封」；现在只有上面那条封数上限（MAIL_MAX）。

  # 🔴 ⑫ 表格外不许写信（审查席 2026-10-16 把两封信写成表格下面的段落，在投递口里躺了 7 天没人看见：
  # 上面每一条只认表格行，**那两封对守门是隐形的**——不计封数、不判超期、收信人开场扫表也会漏）。
  # 判法：表头之后，凡是不以 | 开头的非空行都算「表格外的正文」。正文超三行写成文件，信里只留路径（ai/mail/README.md）。
  outside=$(awk '/^\|/ { t=1; next } t && NF { n++ } END { print n+0 }' "$f")
  if [ "$outside" -gt 0 ]; then
    echo "  ✗  $f —— 表格下面有 $outside 行正文：一封信就是表里的一行（超过三行写成文件、信里只留路径）；写在表外的信守门看不见，不计期也不计数"; bad=$((bad+1))
  fi
done

# 🔴 ⑨之二 归档只许增不许减（监督席 2026-09-15 提的，因为它的两行归档真的被删过一次）
# 归档文件开头就写着「只追加，不删行」，而**在这条之前没有任何东西在守那句话**。
# 判法：和上一个 commit 里的同一份比数据行数，**少了就红**。新建的文件（HEAD 里没有）跳过。
if [ -z "${MAIL_DIR:-}" ] && git rev-parse --git-dir >/dev/null 2>&1; then
  for f in "$D"/archive/*.md; do
    [ -f "$f" ] || continue
    ncur=$(grep -cE '^\| 2[0-9]{3}-' "$f" || true)
    if git cat-file -e "HEAD:$f" 2>/dev/null; then
      nold=$(git show "HEAD:$f" 2>/dev/null | grep -cE '^\| 2[0-9]{3}-' || true)
      if [ "$ncur" -lt "$nold" ]; then
        echo "  ✗  $f —— 归档行数变少了（HEAD $nold → 现在 $ncur）：归档只许增不许减，先把丢掉的行找回来（git show HEAD:$f）"; bad=$((bad+1))
      fi
    fi
  done
  # 记过账的归档文件整份消失也要报（改名/删除都算）
  while IFS= read -r g; do
    [ -e "$g" ] || { echo "  ✗  $g —— 这份归档在 HEAD 里有、现在没了：迁移/改名/删除之前先「wc -l」看内容，有数据行就先搬内容再删壳"; bad=$((bad+1)); }
  done < <(git ls-tree -r --name-only HEAD -- "$D/archive" 2>/dev/null | grep '\.md$' || true)
fi

# ⑨ 归档：文件名「一席一月一份」· **表头五栏** · **每行五栏** · 处置结果非空 · 细节路径指得到
# 【为什么要管文件名】共用一份归档 = 四席往同一个文件尾巴上追加，**git 冲突是必然的**（需求方 2026-09-15 指出）。
# **归档归收信人**：维护席发给监督席的信，监督席处置完归进 `supervisor-<年月>.md`——**信发给谁就属于谁**。
#
# 【为什么从「只看处置结果非空」扩到「表头与栏数」】2026-11-06 一个消费项目的审查席实证：一条归档行只留了
# 一句「可直接抄几件、可借鉴几条」，把结论（一个选型）和「细节在哪」的路径一起丢了，
# 靠翻 git 历史里那封原信才找回。原来这里只判最后一格有没有字——
# **那是在判文本影子，不是判要保的那件事**。要保的是「以后还能顺着这一行找回结论与细节」，
# 所以判四件：表头就是 README 写的那五栏 · 每行栏数与表头一致 · 「处置结果」非空 · 「细节在哪」里的路径 `test -e` 过得去。
#
# 🔴 切列口径：**只按未转义的 `|` 切**（正文里要写竖线就写 `\|`）。
# 直接 `awk -F'|'` 会把正文里的裸竖线当列边界，切出第 6 栏，于是「处置结果」取到空、好行被判红
# （2026-11-06 迁移 70 条历史行时实测到的形状；这条守门第一版就栽在同一类事上）。
ARCH_COLS="日期|谁发的|要做什么|细节在哪|处置结果"
# 转义竖线 `\|` 先换成占位符再切列，最后换回来（用 bash 展开，不用 sed：BRE 里 `\|` 是「或」，会把空串也当匹配）
arch_split() { local s="$1"; s="${s//\\|/$'\001'}"; printf '%s' "$s"; }
arch_ncell() { arch_split "$1" | awk '{ l=$0; sub(/^[ \t]*\|/,"",l); sub(/[ \t]*\|[ \t]*$/,"",l); print split(l,a,"|") }'; }
arch_cell() {  # $1=行 $2=第几格（从 1 起）
  local v
  v=$(arch_split "$1" | awk -v k="$2" '{ l=$0; sub(/^[ \t]*\|/,"",l); sub(/[ \t]*\|[ \t]*$/,"",l)
    n=split(l,a,"|"); if (k<=n) { v=a[k]; gsub(/^[ \t]+|[ \t]+$/,"",v); print v } }')
  v="${v//$'\001'/\\|}"; printf '%s' "$v"
}
for f in "$D"/archive/*.md; do
  [ -f "$f" ] || continue
  bn=$(basename "$f")
  if ! printf '%s' "$bn" | grep -qE "^(developer|reviewer|supervisor|maintainer|$RND_SEAT)-[0-9]{4}-[0-9]{2}\.md$"; then
    echo "  ✗  $f —— 归档文件名要「一席一月一份」：<席>-<YYYY-MM>.md（共用一份必然 git 冲突）"; bad=$((bad+1))
  fi
  # ① 表头五栏：取第一行表格行（跳过分隔行）
  hdr=""
  while IFS= read -r line; do
    line="${line%$'\r'}"                        # 归档里有 CRLF 写的（实测有一份是这样），不剥掉尾 `|` 就剥不着、多切一栏
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*) continue;; esac
    hdr="$line"; break
  done < "$f"
  got=""; if [ -n "$hdr" ]; then
    hn=$(arch_ncell "$hdr"); i=1
    while [ "$i" -le "$hn" ]; do [ -n "$got" ] && got="$got|"; got="$got$(arch_cell "$hdr" "$i")"; i=$((i+1)); done
  fi
  if [ "$got" != "$ARCH_COLS" ]; then
    echo "  ✗  $f —— 归档表头必须是五栏「| 日期 | 谁发的 | 要做什么 | 细节在哪 | 处置结果 |」，现在是：${got:-没有表头}"
    bad=$((bad+1))
  fi
  # ② 每行五栏 · ③ 处置结果非空 · ④ 细节路径指得到
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in '|'*) ;; *) continue;; esac
    case "$line" in '|---'*) continue;; esac
    [ "$line" = "$hdr" ] && continue
    n=$(arch_ncell "$line"); [ "$n" -eq 0 ] && continue
    tag="$f: $(arch_cell "$line" 1)"
    if [ "$n" -ne 5 ]; then
      echo "  ✗  $tag —— 归档行 $n 栏 / 表头 5 栏：按表头补齐（没有内容写 —）；正文里的竖线写成 \\|"; bad=$((bad+1)); continue
    fi
    where=$(arch_cell "$line" 4); res=$(arch_cell "$line" 5)
    [ -n "$where" ] || { echo "  ✗  $tag —— 「细节在哪」是空的（没有就写 —）"; bad=$((bad+1)); }
    [ -n "$res" ] || { echo "  ✗  $tag —— 归档行没写处置结果（照做 / 转成 T-#### / 拒收：理由）"; bad=$((bad+1)); }
    case "$where" in —|-|'') continue;; esac
    # 路径取法与信箱同一套：按整个字换分隔符，**不用 tr，也不写进方括号**——两样在 C 语言环境下都按字节算，
    # 中文文件名会被截断成假红（监督席 2026-11-27 实测：单独跑、外面没设 UTF-8 时多报 3 处，所指文件都在）。
    for pth in $(printf '%s' "$where" | sed -E 's/(`|·|、|,|，)/ /g' | grep -oE '[A-Za-z0-9_./-]+/[^[:space:]]+' || true); do
      case "$pth" in *…*|*'*'*|*'{'*|*'\'*) continue;; esac   # A…B 缩略 / 通配 / 转义过的记号，**判不了就不判**
      pth="${pth%%:*}"
      for z in '）' ')' '」' '』' '”' '〉' '》' '】'; do pth="${pth%"$z"}"; done   # 引号里的后缀按整串去，与语言环境无关
      [ -z "$pth" ] && continue
      # 只判**本仓库自己的**路径：`src/` 不在内——信里常引上游项目的 `src/*`，不在本仓库，判了就是假红。
      # `to-xxx/...` 是信箱里的相对写法（相对 `ai/mail/`），认它。
      case "$pth" in
        ai/*|ops/*|docs/*|product/*|claude-outputs/*|archive/*|dist/*|tmp/*|schemas/*) chk="$pth" ;;
        to-*/*) chk="ai/mail/$pth" ;;
        *) continue ;;
      esac
      [ -e "$chk" ] && continue
      compgen -G "$chk*" >/dev/null 2>&1 && continue        # `ai/tasks/T-0143` 这种文件名前缀简称，对得上就算指得到
      in_archive "$chk" && continue                          # 任务卡 / bug 单归档了：到 archive/ 里找得到就算
      echo "  ✗  $tag —— 「细节在哪」指不到：$pth（原处与 archive/ 里都没有；归档要能回答「细节在哪」）"; bad=$((bad+1))
    done
  done < "$f"
done

# ⑩ 四席各三份投递口都得在（少一份 = 那一对之间递不进信）
for r in $SEATS; do
  for s in $SEATS; do
    [ "$r" = "$s" ] && continue
    [ -f "$D/to-$r/from-$s.md" ] || { echo "  ✗  缺 $D/to-$r/from-$s.md —— $s 递不进信给 $r"; bad=$((bad+1)); }
  done
done

# ⑪ 研究席与它每一个对端之间的两份投递口都得在（R&D 线用它，见 ai/rules/layout.md §二 RandD/）
for peer in $RND_PEERS; do
  for pair in "to-$RND_SEAT/from-$peer.md" "to-$peer/from-$RND_SEAT.md"; do
    [ -f "$D/$pair" ] || { echo "  ✗  缺 $D/$pair —— 研究席与 $peer 之间递不进信"; bad=$((bad+1)); }
  done
done

# 🔴 **结论行固定是最后一行**（审查席 2026-11-30：各席按 `tail -1` 判红绿，原来 MAIL-FAIL 后面还跟一句说明，
# 红着被当成没红，那一轮就带着红提交了）。说明放在结论前面。
if [ "$bad" -gt 0 ]; then
  echo
  echo "  规矩在 $D/README.md：只放未读 · 处置完移进 archive/<收信席>-<年月>.md · 信传话台账传活。"
  echo "MAIL-FAIL（$bad 处）"
  exit 1
fi
echo "MAIL-OK（扫了 $nbox 份投递口（其中外部项目 $nout 份），未处置 $(cat "$D"/to-*/from-*.md 2>/dev/null | grep -cE '^\| 2[0-9]{3}-' || true) 封，都在期内）"

# <project name> — AI auto-load entry point

> **Project name = the name of the repo root directory.** On the first working session the AI identifies the project by the root directory name and replaces this paragraph with a one-line introduction
> (**what it does, nothing more**). The stack and the full introduction go in `README.md` — this file holds only what every project has.

> **Working language: `<fill in at init>`** (all four seats use it to talk to the Requester; directory names, file names, IDs and guard markers are **always English**).

> This file **only sends you to what you should read**. It loads once every session, so not one extra line.

---

## 1. Who you are (the Requester opens with one word)

| He says | You are | Read this immediately, follow it |
|---|---|---|
| `developer` / `dev` | Developer | **`ai/roles/developer.md`** |
| `reviewer` / `review` | Reviewer | **`ai/roles/reviewer.md`** |
| **the first sentence MEANS "initialize project"** (`Initialize the project` / `初始化项目` / `プロジェクトを初期化` / `프로젝트 초기화` / `Inicializar el proyecto` / `Инициализировать проект` / `تهيئة المشروع` …) **— do not match the literal words, judge by meaning, in whatever language it comes** | Maintainer | **`docs/guide/project-init.md`** (read it, then follow it; do not ask back "do you mean xx?") |
| `supervisor` / `supervise` | Supervisor | **`ai/roles/supervisor.md`** |
| `maintainer` / `maintain` | Maintainer | **`ai/roles/maintainer.md`** |
| `researcher` / `research` | Researcher (extra seat, R&D line) | **`ai/roles/researcher.md`** |

**Nothing said = Developer.**
That role manual tells you which files to read at the start, how to run this stage, what to run before delivery, what you must do when wrapping up — **read it and you can start; no more questions needed**.

## 2. Command words

| He says | Means |
|---|---|
| A new project / module / a large requirement / "how should this be done" | **Not a command word but a trigger**: read the Requester's profile `product/requirements/requester-profile.md` first, look up `ai/advisor/` as needed, **think the plan and the "why" through for him and raise the dimensions he never mentioned** — the procedure is `ai/rules/requester.md` §4d (not in the opening read; read it when triggered) |
| `review done, continue` | For the Developer: go to `ai/tasks/index.md`, take the highest-priority entry with status = `todo`, carry on |
| `review` | For the Reviewer: open a review round, go to `ai/tasks/index.md` and look at the entries with status = `in review`. **Review only, do not spread out into testing** |
| `review and test` | Do the review, **plus test everything that can be tested**: functionality, UI acceptance, interfaces, end-to-end operation, performance, case coverage, regression, full test pass (`ai/roles/reviewer.md` §6; what this project tests with is in `ai/specs/testing.md`) |
| `review complete, development may continue` | What the Reviewer says when a round ends, not an instruction to you |
| `initialize project` (**any language; the meaning is what counts**) | This session is the **Maintainer**; follow `docs/guide/project-init.md`: first ask for the project name and the communication language as multiple choice, then localize, (for an old project) sort out and migrate, fill in the blanks, wrap up |
| `consult the supervisor on this` | For the Reviewer seat: **send a letter** asking the Supervisor seat for its opinion (detail in a file); open an advisory task only to assign it **a piece of work** (`workflow.md` §5b) |
| `look at the task` | For the Supervisor seat: go read **the one advisory task assigned to it** (this is its only exception to reading the queue) and deliver the output; **for a plain consult say `check mail`** |
| `the supervisor has given its opinion` | For the Reviewer seat: go read the Supervisor seat's reply (`check mail`; for an advisory task, read that task), **give the verdict taking it into account**, then archive that letter / close that task |
| `check mail` / `you have mail` | For **any seat**: read `ai/mail/to-<your seat>/` (three files, one per sender) — **all of it at once, de-duplicated by you, one thing done once** — then handle each letter (do it / turn it into a task / refuse it and send one reply) and move that row into `ai/mail/archive/<your seat>-<YYYY-MM>.md` (**the archive belongs to the recipient**). **You must report a short summary in the session: how many letters → how many distinct things → what happens to each** (the shape is in `ai/mail/README.md`) |
| `sync FRAME` | For the **Maintainer**: bring this project's FRAME into line with the source repository (two-way; when this project has not changed FRAME it is simply a pull). Follow the ten steps in `docs/guide/frame-sync.md`; **it reports and writes nothing by default** |
| `tier assignment on` / `off` / `status` · `ide <tool>` | For the **Maintainer**: switch the model and effort assignment rules (off by default), report their state, change the AI coding tool; the two lines live in `ai/frame-repo.conf`, the rules in `ai/rules/model-effort.md` |
| `conformance sweep` | For **any seat**: run `bash ops/verify/check-all.sh`, **answer with one table only**; for the red ones, `-v` for the detail. Only what a machine cannot judge gets read by a human. **Who owns a red is decided by who owns the file**; only the Maintainer seat may change the rules on the strength of it |
| `reload rules` | For **any seat**: the rules changed — **re-read the five below on the spot**, then report what changed. See "※ reload rules" below |
| `check tickets` | For the **Reviewer seat**: pull the batch the Requester collected in the external ticket system (**directly when it connects, the runner only when it does not**) and answer with a short summary (new, turned into work, to close, questions). How: `docs/guide/external-tickets.md` |

### ※ What `reload rules` actually does

**There is no such thing as "auto-reload".** What you read at the start is **a copy of that moment**; the files changed afterwards,
what is in your head is still the old version, **and you will not feel a thing**. So this command word demands you **really read them again** (with the tool, not from memory):

`CLAUDE.md` → the 🔔 line at the top of `ai/state/now.md` → `ai/roles/<your seat>.md` → the four files in `ai/rules/` → **`ai/mail/to-<your seat>/` (check the mail while you are at it)** → the task in your hands.

**When you are done reading you must come back with four lines**: (1) **what changed** this time (down to the item); (2) **what it means** for the task in my hands; (3) **what I now have to go back and do**;
(4) **run `bash ops/verify/check-all.sh` while you are at it, and report "how many reds / which of them point at my files" plus "how many letters are sitting unhandled"** — line (4) exists so that nothing depends on being passed on by a person: **a leftover red sits in the guard output and another seat's words sit in the mailbox; whoever owns the file can find them themselves**.

> **Answering only "OK, reloaded" = did not read.** The test is simple: **if it cannot say what changed, it did not read.**
> Same logic as a guard — judge the thing you are protecting, not its textual shadow.
> **A new session does not need it**; it reads the latest copy of this file and the 🔔 line in `now.md` at the start. **A session whose context has been compacted (you see a compaction summary) treats it as if this command was given** -- after compaction the first things lost are the iron laws' details and your seat's prohibitions, and you will not notice (Supervisor 2026-11-07, from OpenRig: "compaction is not an unlock").

### ※ He told the wrong seat: **take it, don't do it, tell him who to go to**

The Requester often says things straight to whichever session is in front of him — a requirement to the Developer, code to the Reviewer, development to the Supervisor.
**Recognizing it and steering him to the right place is your job, not his.**

**Three things**: (1) give the **consequence**, not "the rules say so"; (2) **tell him exactly who to go to and what to open with**;
(3) **do not relay it for him** — paraphrasing loses the purpose and leaves only the surface action.
🔴 **If he insists, do it** (the Requester's final call outranks any rule), but **state the cost in one line first**, and write "at the Requester's request, bypassing X" into the record.

**How to answer each of the five kinds of overreach, and the full answer to "how do I start"**: `ai/rules/workflow.md` §4c.

**Development requirements go to the Reviewer only** (a small style / wording / docs change may go straight to the Developer via the fast lane: `ai/rules/requester.md` §4c). Everything he says (bugs, things to build, questions, off-hand decisions)
**goes into the `product/requirements/inbox.md` inbox first, one line each, logged in the same round** —
before a round ends, `pending` must be down to zero (`bash ops/verify/check-inbox.sh`).

**What is said to the Maintainer is not a requirement** — that is "how this model should change"; once confirmed it goes into `ai/rules/maintenance-log.md`. Two separate lines, never mixed.

## 3. The seven hard laws (full text `ai/rules/laws.md`; break any one of them and the work is wasted)

1. **Implementing the feature is not the highest goal** — first review whether the requirement makes sense; for a complex requirement put up 2-3 options and compare; for the technology used, read the first-hand official docs and source first. (Master law; it wins on conflict.)
2. **Before starting, check whether an existing capability already supports it** — whatever the frameworks, libraries and platforms chosen in the task's linked spec can do, use them first, **read that version's official source and docs, do not guess**.
3. **Use what was chosen directly; don't smear a layer between yourself and it** — an external abstraction the requester asked for (contract, adapter) doesn't count; for a missing capability change the design first, and record an AD if you build it yourself.
4. **Review and oversight give opinions, not orders** — you may push back, but with evidence (source / official docs / measured on the real machine). The three sides are equals.
5. **Do not bother the Requester with anything you can finish yourself** -- a command your session cannot run goes to the runner, **no approval needed** (`docs/guide/seat-runner.md`).
6. **Give the best solution, not compliance.**
7. **Every conclusion carries evidence**: source line numbers / measured numbers / official docs. "I think" does not count.

## 4. The directories at a glance

`ai/` everything the four seats work on together · `product/` product definition (requirements · design · plan) · `docs/` engineering docs · `src/` source ·
`ops/` deployment, ops and guards · `dist/` build output (not committed) · `claude-outputs/` Claude's scratch area ·
`archive/` history (things go in, nothing comes out) · `tmp/` temporary (not committed, wiped every stage).

**The detail, and "where do I go to find things", is in `ai/index.md`** (the map of the whole project; read it right after this one).

## 5. Going to the real machine / test environment

The machine list is in **`ops/machines.json`** (the single source; **no hard-coded IPs in docs or scripts**, reference by `id`).
How to get on, which channel to use, how to use the cloud container: **`docs/ops/realmachine.md`**.

---

**The rule for reading docs**: `ai/index.md` is the map of the whole project; read it first, then open one file; **do not `cat` a whole directory up front**.

> **What this way of working is called and why it is designed this way**: `FRAME-Development-Model.md` in the root (the AI four-way separation of powers development model).
> **First time with this template?** Read `docs/guide/project-init.md` first.

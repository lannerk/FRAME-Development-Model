# External ticket systems: how to fetch, reply and close

> For the **Reviewer seat** (the Developer seat does not touch it). The Requester sometimes jots ideas and bugs (with screenshots and
> attachments) into an external ticket system and hands a batch to the Reviewer seat.
> This guide is about **the method, not one system**: which system and at which address is registered in this project's
> `ops/machines.json` (`services`); not one address is written here.
> Origin: rules a consumer project's Requester set on 2026-12-11, walked through end to end by its Reviewer seat that day.

## 1. What it is, who uses it

- It usually exposes an **MCP endpoint** (HTTP, JSON-RPC) plus a **rules document** (a Skill, versioned by the server). Tool names come
  from the server's `tools/list`; the examples below (`server_info`, `whoami`, `ticket_list`, `ticket_get`, `ticket_export`,
  `ticket_comment`, `ticket_transition`, `ticket_assign`) are the names of the system it was tested on.
- **One token = one project + one seat.**
- **Only the Requester and the Reviewer seat use it. The Developer seat does not touch it**: development works only from the tasks and bugs
  the Reviewer seat files (the Requester: "development does not need to deal with this; development only follows your tasks; this is just
  for you and me").
- A different system or a new address: change only that `ops/machines.json` entry and the identity file; this guide and the script stay as
  they are.

## 2. Rules of use (set by the Requester)

1. **A ticket is input, not a task**: task numbers do not map one-to-one to ticket numbers; several tickets may become one piece of work.
2. **What needs no work: reply with the reason and close it.**
3. **Remember the mapping; when the work is closed, close the ticket too** -- so the next read does not turn up a pile of stale open ones.
4. **Questions are asked in the session; once settled, write "question + conclusion" back into the ticket.**
5. **Fetch attachments along with the ticket**: be able to read everything that needs doing, give feedback, and mark it done.
6. **Reply when there is something to say, add when there is something to add**: after handling it, or when something looks wrong, add the
   conclusion in the ticket and change its state.
7. **Take it, assign it to yourself**: besides changing the state, replying and commenting, set the assignee to yourself (the Requester,
   2026-12-11, in a ticket).

| When | What to do with the ticket |
|---|---|
| A batch arrives | Pull all of it (with attachments); check your understanding with the Requester before starting |
| Turned into work | Add a note: which piece of work it became and how the Reviewer seat judged it; state `open -> in_progress`, **assignee set to yourself**. Several into one: note each |
| Needs no work | Add a note saying why, close it |
| A question | Ask the Requester in the session; once settled, add "question + conclusion" to the ticket |
| Work closed | Only after the Reviewer seat re-tested it and there is a commit: add "how it was verified, which commit", then close. **Not re-tested, not closed** |

- **The mapping** lives in the Reviewer seat's own table, named by the drafts-area rule: `claude-outputs/reviewer/<date created>-ticket-map.md`,
  created once and kept (ticket -> work -> work state -> ticket closed or not). The "source" field of task cards and bug sheets carries the ticket number.
- **The inbox still gets its line**: what the Requester says in a ticket also goes into `product/requirements/inbox.md`, with the ticket
  number; a long original is quoted by its opening with "full text in the ticket".
- **Look at attachments before committing them**: in a public repository, other people's photos, internal addresses and demo accounts are
  not committed; crop them if needed.

## 3. Connecting: directly first, the runner only when that fails

**First two things at the start** (the Skill asks for them): `server_info`, comparing the Skill version (if yours is older, ask the
Requester to download it again); `whoami`, confirming project and seat.

### 3.1 Connect directly whenever you can (preferred)

- If your AI tool **already has this system's MCP attached** (the Requester added it to the agent configuration following the system's
  setup notes), or your session's own shell **can reach** the registered address -- call the tools directly, **not through the runner**.
  The test is simple: one `server_info` call that returns a result means it works.
- When connected directly the token is kept by that tool's configuration; **it still never goes into the repo, a ticket, or the session**.

### 3.2 When it cannot connect: the runner (`docs/guide/seat-runner.md`, no approval needed)

Typical case: a **cloud session** can only use MCP servers on public addresses, and its shell cannot reach the Requester's LAN, while the
ticket service is on the LAN. The runner runs as the Requester on his own machine, where the LAN is reachable, so: **one quick job per
thing** (`nowait` on the job file's second line).

**(1) Register the address** -- one entry in `ops/machines.json` `services` (address and identity name only, **never the token**):

```json
{ "id": "tickets", "name": "<which ticket system>", "host": "<address>", "port": 0, "protocol": "http",
  "mcp_path": "/api/mcp", "identity": "<identity name>", "identity_file": "<optional identity file path, default ~/.tickets/identities.json>",
  "status": "in-use", "notes": ["<who runs it, which seat uses it>"] }
```

**(2) Identities stay on the Requester's machine** (not in the repo): the `identity_file` JSON, one entry per identity:
`{"identities":[{"name":"<identity name>","project":"<project key>","seat":"<seat>","token":"<token>"}]}`.
The first time, the Requester writes it himself, or a quick job writes it and then deletes the temporary file that held the token.
**The token never goes into the repo, a ticket, a log, or the session.**

**(3) Dot-source the shared helper** `ops/scripts/ticket-mcp.ps1` in the quick job (**one copy for every seat and project; do not copy it
per seat**):

```powershell
. .\ops\scripts\ticket-mcp.ps1 -Service tickets        # address and identity come from ops/machines.json
$out = 'tmp\reviewer\<date>-<n>'; New-Item -ItemType Directory -Force $out | Out-Null
Tk-Init
Tk-Save "$out\server_info.json" (Tk-Call 'server_info')
Tk-Save "$out\whoami.json"      (Tk-Call 'whoami')
Tk-Save "$out\tools.json"       (Tk-Tools)              # on a different system, read the tool names first
```

- **Pull everything**: `ticket_list` (once without filters, then once per state, union of all; page through if paged) -> `ticket_get` per
  ticket saved as JSON, `ticket_export` saved as md -> download each `attachments[].url` with `Tk-Download` into
  `tickets/<KEY>/att-<two-digit no.>-<file name>`.
- **Writing back is a quick job too**: the script reads a "what to do" list (notes to add, state changes), calls the write tools one by
  one and writes the results into the seat's folder; the session reads the results and checks them.

### Pitfalls met (all handled in `ticket-mcp.ps1`)

- In Windows PowerShell 5.1 `$args` is a reserved variable: never name a function parameter that;
- decode the response body as UTF-8 yourself (`RawContentStream`), or CJK text is garbled;
- the server may answer `text/event-stream`: take the JSON on the last `data:` line;
- attachment links are often **signed and expire** (24 hours in practice): when expired, `ticket_get` again for fresh ones;
- the address lives only in `ops/machines.json`: no IP in docs, scripts or ticket notes (the `check-paths` guard).

## 4. Command

The Requester says **`check tickets`**: the Reviewer seat pulls everything (directly first, the runner if that fails) and answers with a
short summary -- how many are new, how many became work, how many to close, how many have questions (asked on the spot).

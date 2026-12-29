---
title: wb — the workbench guide
status: current
tile: How to use wb: session-per-worktree, the unified picker, wind-down.
group: start-here
kind: guide
updated: 2026-12-28
---

Replaces the `s` / `ca` split with a single tmux+fzf tool backed by a
central, git-tracked task store at `~/code/tasks`. Verbs: `wb new` ·
`wb` (picker) · `wb done` · bound on `prefix+a`.

## What changed, in one paragraph

Every worktree you open now gets a task file in `~/code/tasks`
automatically, a standard three-window session (nvim / agent / shell), and a
spot in one picker alongside every other repo and running Claude agent on
the machine. Closing a task is now a real, guarded action — `wb done` —
instead of a bare `tmux kill-session` that leaves the worktree and an
untracked task behind.

> **Nothing old was removed.** `s` and `ca` still work if you type them by
> name — only the <kbd>prefix</kbd>+<kbd>m</kbd> / <kbd>prefix</kbd>+<kbd>a</kbd>
> bindings were repointed at `wb`.

## Try it in the next five minutes

1. Reload tmux config so the new bindings are live (only needed once, until
   you reattach):

   ```
   tmux source-file ~/.config/tmux/tmux.conf
   ```

2. Press <kbd>prefix</kbd> then <kbd>a</kbd> (or <kbd>m</kbd> — same picker
   now). You'll land on the **LIVE** tab: whatever's actually running right
   now, grouped by status (needs-you first). Press <kbd>tab</kbd> for the
   **DORMANT** tab — any task you closed with `wb down` (or `wb down --pause`) that's
   still resumable.

3. From inside any repo, spin up a real task:

   ```
   # from inside ~/code/dotfiles
   wb new try-wb-out
   ```

   This creates `.worktrees/try-wb-out`, a branch of the same name, a task
   file at `~/code/tasks/dotfiles--try-wb-out.md`, and drops you into a
   3-window session.

4. Poke around — edit something in the **nvim** window, switch to the
   **agent** window and start `claude` if you want one running.

5. Close it without abandoning it — the everyday exit at a real PR moment:

   ```
   wb down
   ```

   The tmux session disappears, but the worktree stays and nothing flips to
   `done`. Open the picker again, press <kbd>tab</kbd> for the DORMANT tab,
   and the task shows up there; press <kbd>Enter</kbd> on it and it rebuilds
   the session with a warm `claude --resume <id>` pre-typed
   in the agent window, ready on <kbd>Enter</kbd>.

6. Wind it down properly instead of just killing the pane:

   ```
   wb done
   ```

   (run it from inside the session — no argument needed). It'll check the
   tree is clean, and if there are any gitignored files it would otherwise
   silently destroy, it opens the task file in a split for you to mark
   `- [x] keep` on anything worth saving before it removes the worktree.

## wb new — start a task

```
$ wb new [--agent] [--depends-on <stem>]... <slug>
$ wb new [--agent] [--depends-on <stem>]... <repo> <slug>
```

The slug becomes the git branch name (unless the task file already names a
branch — see below), the worktree path
(`.worktrees/<slug>`), and — sanitized (`/` and `.` → `-`) — the tmux
session name and task filename. A slug like `feat/onboarding` is completely
fine; it becomes session `reponame--feat-onboarding`.

`wb new --planned|--prospective [--jira <url>] [--title <text>] [--body -|--body-file <path>] <repo> <slug>`
seeds a worktree-less task file (no worktree, no session). Its `## Plan`
body comes only from an explicit `--body -` (read from stdin, e.g. a
heredoc) or `--body-file <path>` — the two are mutually exclusive and are
errors outside `--planned`/`--prospective`. Without one of them `wb new`
never reads stdin, so it is safe inside `while read … done < file` loops.
The body lands only on a newly created file; re-running against an existing
task never touches its body. (Breaking change: callers that used to pipe a
body into `wb new --planned --jira` now need `--body -`.)

**A pre-set `branch:` wins.** Seeding tools often fill the task file's `branch:` with a name like
`feat/onboarding` before `wb new` ever runs. `wb new` adopts it as the git
branch — every branch-keyed lookup (PR chips, the open-PR check in `wb down`,
`wb done`'s merged check, a dependent task's stacking) reads that field, so
the branch has to actually exist under that name. The worktree directory,
session and task filename stay slug-based. In order:

- **Not a valid branch name** (`git check-ref-format --branch`): stops with
  an error before anything is created.
- **Checked out in another worktree:** refused, naming that worktree.
- **Exists locally:** attached as-is.
- **Exists only on origin** (fetched on demand): checked out tracking it.
- **Otherwise:** created from the start point below.
- **Blank `branch:`:** unchanged — the slug is the branch, and the field is
  filled in.

If a seeded value is wrong, fix it before starting the task:
`wb set <task> branch <name>` (validated the same way; allowed on any task
without a live session, like the other `wb set` fields).

Re-running `wb new` on the same slug is safe — it reuses the existing
worktree, task file, and session instead of duplicating anything. That's
also how you resume a task after the session got closed without going
through `wb done`.

**The task's own pushed branch.** When the branch is named after the slug
(no pre-set `branch:`) and exists only on origin, for example after
`wb done` removed the local branch or on another machine, `wb new` attaches
to `origin/<slug>` (tracking it) only when the branch is still this task's
live work:

- the task file existed before this `wb new`;
- its status is `doing`, `paused` or `review` (a `planned` file is often made
  ahead of time, so a reused slug must not pick up an old branch);
- the branch isn't merged: `origin/<slug>` isn't contained in
  `origin/<default>`, and its PR isn't merged (merged with a newer open PR
  counts as live). If `gh` can't tell, it attaches anyway with a note.

Otherwise `wb new` cuts a fresh branch and names the leftover
`origin/<slug>` in a note. The status checks run before any network call, so
starting a new task stays offline-safe. Once they pass, origin is asked
directly: the cached `origin/<slug>` is re-fetched, because a copy fetched
before a push from another clone can look merged. If origin can't be
reached, `wb new` stops before creating anything rather than guess.

**A stale worktree catches up on reattach.** When `wb new` or `wb resume`
brings a session back on an existing worktree or local branch (never while
the session is still live, since an agent may be mid-edit), and the branch is
clean, has no commits of its own and is behind its start point (the first
usable blocker, else `origin/<default>`), it fast-forwards automatically
with `git merge --ff-only` and prints what moved: `fast-forwarded <branch> <old>..<new> (N commits) to <start>`.
Otherwise it leaves the branch alone and says why, for example
`<branch> is 3 commit(s) behind origin/development — not fast-forwarded:
tracked files have uncommitted changes`.

**Where a new branch starts.** When the branch doesn't exist yet,
`wb new` first fetches `origin/<default>` (resolved from origin/HEAD, never
hard-coded; a failed fetch warns and uses the last-fetched ref). Only
`depends_on` decides the start point — `parent` never does, since a parent is
a family umbrella; a child that builds on its parent lists it in
`--depends-on` too. A blocker counts when it's in the same repo, isn't
`done`, its `branch:` exists locally or on origin, and that branch has no
merged PR (a merged blocker whose task isn't `done` yet is skipped with a
note to branch from the latest default instead; if `gh` can't tell, the
blocker still counts); `--depends-on` wins,
otherwise the task file's own `depends_on:` (so `wb new --planned
--depends-on …` now and a plain `wb new` later still stacks).

- **No usable blocker:** the branch starts from the latest `origin/<default>`.
- **In a terminal:** a menu lists each blocker's branch with how far it is
  ahead of / behind `origin/<default>`, plus the latest default; Enter picks
  the first blocker. A menu with only one entry (a single blocker in a repo
  with no origin) is skipped.
- **No terminal** (agents, handoff spawns): the first blocker, with a note
  naming any other blocker whose commits it doesn't already contain.

A chosen blocker that is behind `origin/<default>` gets a rebase nudge; it
is never rebased for you. `wb new` prints `branching <slug> from <ref>`, the
new branch gets no upstream, and an already-existing branch is attached as-is.

`--depends-on <stem>` (repeatable) names a blocking task by its file stem
(`<repo>--<slug>`, no `.md`), validated against a real task file at
creation time. `wb-store family` and the family pages show it once it's
declared.

`size:` (a rough XS–XL effort bucket) is display metadata, set after
creation with `wb set <task> size <bucket>`. A blank `size:` reads as `M`.

`track:` and `stage:` put a task on a track, an ordered list of stages that
`wb continue` reads to decide which restart may run by itself (see the
[tracks guide](guides/tracks.md)). `wb set <task> track <name>` takes a name
that has a definition (`full`, `quick` or `known-fix`; the old names `lane` and
`fix` are written as `full` and `quick`) and keeps the task's stage, or the
nearest one the new track has. `wb set <task>
stage <id>` takes only a stage the task's track lists, and refuses on a task
with no track. Setting a stopping stage, or changing the track, closes the
task's open run. Both fields may stay blank; a task with no track restarts as it
always did. Old `path:` lines stay in the files that have one and are ignored;
`wb set` no longer accepts `path`.

### Which task manages a task

A coordinator is a task tagged `coordinator` that launches and follows other
tasks, its lanes. `managed_by:` in a lane's file names the task that manages
it. When it is blank, `parent:` counts instead. A task is in a coordinator's
tree when following its managers upwards reaches a coordinator, so a lane can
have lanes of its own.

`wb new` fills the field in when an agent runs it and the agent's own task is
in a tree:

| The task | What happens |
|---|---|
| Doesn't exist yet (`--planned` and `--prospective` included) | The agent's task becomes its manager. |
| Is `planned` or `prospective`, and this starts it | The agent's task becomes its manager, replacing any earlier one. |
| Is `doing`, `review` or `paused` | The agent's task becomes its manager only if the task is in no tree. |

A change of manager is printed on stderr, for example
`wb new: dotfiles--b's manager: dotfiles--a -> dotfiles--c`. `wb resume` and
`/handoff` start tasks through `wb new`, so they follow the same rules. A start
that would make a loop leaves the manager alone and says so. Your own shell and
the picker never set the field.

The agent's task is the one its tmux pane's session works on. An agent outside
tmux sets nothing. If wb-store is missing, or too old to list managers, `wb new`
warns, records no manager and carries on.

To move a lane, and everything under it, to another manager, or to clear the
field:

```
wb set <task> managed_by <repo>--<slug>
wb set <task> managed_by --unset
```

This works while the lane's session is live. It refuses the task itself, a task
with no file, and a move that would make a loop. `wb ls --json` lists each
task's managers and its tree (see [the guide](guides/wb-ls-json.md)).

| Window | Name | What's in it |
|---|---|---|
| 1 | `nvim` | Opens automatically, editing the worktree root. |
| 2 | `agent` | A plain shell — *you* type `claude` when you want an agent running here, unless you passed `--agent`. |
| 3 | `shell` | A plain shell for everything else. |

`--agent` is deliberately opt-in: with ~10 Claude sessions being a
reasonable working ceiling on this machine, `wb new` doesn't start one for
you unless you ask.

### A task that spans repos: `wb worktree add`

```
$ wb worktree add <repo> [<task>]      # no task = the current session's
```

Some tasks change two repos, for example a wb-store PR for the review page
and a dotfiles PR for `wb` itself. `wb new` makes the task's primary
worktree, the one named by `repo:` and `worktree:`. `wb worktree add` gives
the task a second worktree in `<repo>`:

- **Where:** `~/code/<repo>/.worktrees/<name>`, with the primary's worktree
  name, on the task's `branch:` (cut from the repo's default branch when it
  doesn't exist there yet).
- **Ready to run:** it gets the same gitignored bootstrap files and family
  `CLAUDE.local.md` that `wb new` gives a primary.
- **Recorded:** it is added to the task file's `worktrees:` field, for
  example `worktrees: wb-store/.worktrees/wb-review-multi-repo`. That field
  holds one entry per repo and never one in the primary's repo.
- **Safe to re-run:** a worktree already at that path on the task's branch is
  adopted, not made again, and a listed one isn't listed twice. The worktree
  is created first and recorded last, so a run that fails in between leaves
  a worktree that the next run adopts.
- **Refused:** the primary's own repo, a folder that isn't a git repo, the
  task's branch checked out somewhere else in `<repo>` (it names where),
  and anything at the target path that isn't that branch's worktree.

What reads `worktrees:`: the review page (one tab per repo), `wb done` (checks and removes every
worktree), `wb review` (opens when any worktree is on disk), and
`wb reconcile` (a listed worktree is the task's, not an
orphan).
The picker, `wb continue`, the session layout and `wb resume` stay on the
primary; recreating extra worktrees on `wb resume` is a follow-up.

## The picker

Press <kbd>prefix</kbd>+<kbd>m</kbd> or <kbd>prefix</kbd>+<kbd>a</kbd> (both
open the same picker now, launched with a neutral `$HOME` cwd so `wb done`
tearing down the worktree you started the picker from can never yank the
picker pane's own directory out from under it). Rows are **presence, not
inventory** — only things that are actually live, or dormant. A never-started
`planned` task or a repo you haven't opened doesn't get a row; resume it
with `wb new <repo> <slug>` directly instead of browsing for it.

> **Changed after first use.** The first version showed a row for every task
> file and every repo under `~/code` whether or not anything was happening —
> on a normal day that's 20+ rows, nearly all gray "no agent" noise. It's
> presence-only now — with one deliberate exception (dormant rows, below):
> a task counts as "present" once it has a resumable conversation waiting,
> not only while its tmux session is alive.

### Two tabs: LIVE and DORMANT

Press <kbd>tab</kbd> to switch. LIVE lists your live tmux sessions
(sessions with more than one Claude pane expand into indented sub-rows) and
auto-refreshes every few seconds. DORMANT is a separate tab: tasks you
closed with `wb down` (or that survived a crash) that still have
a Claude transcript on disk for their worktree. It does **not**
auto-refresh — scanning the whole task store for dormant candidates is too
slow to redo every few seconds against a real store, so it recomputes only
when you switch into it or press <kbd>ctrl-r</kbd>.

### How rows are ordered

Rows are **grouped by repo**, so everything happening in dotfiles sits
together. Groups, and the rows inside each group, are ordered by **when you
last visited them** (tmux's last-attached time for the session, which moves
each time you switch into it): the repo you were in most recently comes
first. A parent/child family always stays together, under its parent's
repo, even when a child lives in another repo (a lib--core child
under a be--api parent keeps its own repo name but sits in the
be--api group).

Each repo name is printed **once**, on the first row of its group; the rows
below it leave the REPO cell blank. A family member in a different repo from
the row above still shows its repo. In SEARCH mode every row shows its repo
again, because fzf only searches the text it shows: typing a repo name finds
all of that repo's rows.

The family of the session you are in goes to the **top**, outside that
order. Your own row is grey and tagged `(here)`; the rest of the family
renders normally beneath it, and a grey `────` line separates the family
from everything below. The line is a row of its own that every key ignores.

A status change never moves a row: the order only changes when a session
starts, ends or changes family, so the list holds still under the cursor
while it refreshes. The DORMANT tab groups by repo the same way, newest
transcript first.

> **Changed 2026-10-25.** Rows used to sort by urgency first. With most
> sessions sharing "done", that split each repo into a done block and a
> working block, and rows jumped every refresh as agents changed state.

### What a row shows

Five columns: **REPO** · **NAME** (task title or session/repo name; it takes
whatever width the list has left) · **STATE** (see below) · **BRANCH** (a
long branch shows its end, `...` first) · **AGE** (time since you last
visited: `now`, `12m`, `3h`, `4d`; on DORMANT, the age of the newest
transcript). Ages are measured from when the picker opened, so they don't
tick while it stays open.

STATE is a task's state from [`wb ls --json`](guides/wb-ls-json.md), for
example `build P+ R+ #263`. It shows the track stage, or the track when the
task has no stage. Then come the marks, each left out when it doesn't apply.
`P+` is an approved plan and `P?` a drafted one. `R+` means the task was
reviewed. `#263` is an open PR; `#263d` is a draft, `#263m` merged, `#263x`
closed and `#263?` a failed lookup. A coordinator's cell is blue and starts
with `@`. Other rows leave the cell blank. The marks are ASCII because a
glyph like `✓` takes two cells in some terminal fonts. The picker reads the
list once per render, and every 5 minutes its reload starts a PR cache
refresh in the background. A task's preview opens with the same state
spelled out, one line each: Track, Plan, Review, PR and Session. The Session
line says `hooks stale · restart` when the session runs hooks that are no
longer installed.

```
REPO              NAME                       STATE               BRANCH        AGE
dotfiles          wb picker: gr... (here)    build P+ R+ #263    ...grouping   now
                  Road to v1.0               @plan-... P+ #270d  v1            1h
                   |- Decision propagation   intake              ...opagation  12m
api-service       Rate-limit the export ...  P?                  ...-limiting  1h
infra              |- Alerting for the ex...                     ...-alerting  1h
```

Status is the **colour of the REPO and NAME**, not a column: bold magenta
needs you, cyan finished, green done, yellow working, grey idle or no
agent. On DORMANT: yellow doing, cyan review, grey paused. BRANCH and AGE
stay in the default colour. The header carries a one-line legend for the
tab you are on. Nested rows show their connector: ` |- ` a child under its live
parent, ` ~ ` a sibling sharing a parent that isn't live, ` > ` one agent
pane of a multi-agent session.

### Rows that need you

An agent waiting on you is hard to miss:

- its row is **bold magenta** (in a multi-agent session, the waiting pane's
  sub-row is too, so you can land on the pane itself);
- the header says how many: `wb · LIVE · 2 need you · …`;
- <kbd>u</kbd> jumps to the next one, wrapping round;
- when the picker opens, the cursor **starts on the first one**. With none,
  it starts on the row just below your own.

A session whose save is waiting to carry on in a fresh context (see
[Continuing in a fresh context](#continuing-in-a-fresh-context-wb-continue)
below) shows **ready to continue**, sorted just below the rows that need you;
its preview shows the save's Done line and the command the fresh Claude will
run. <kbd>c</kbd> releases it. A release that failed shows **restart failed**
and can be released again.

Your own session never counts as needing you, even when its agent is
waiting: it stays grey. The cursor also stays on its row across the
3-second refresh, even when that row's colour changes.

| Key | Does |
|---|---|
| <kbd>j</kbd> / <kbd>k</kbd> | Move down / up |
| <kbd>g</kbd> / <kbd>G</kbd> | Jump to top / bottom |
| <kbd>u</kbd> | Jump to the next row that needs you, wrapping round (LIVE tab, normal mode) |
| <kbd>l</kbd> / <kbd>Enter</kbd> | Jump to the row's session/agent pane, or **resume** a dormant task — rebuilds its session and pre-types a warm `claude --resume <id>` in the agent window (see [Session lifecycle](#session-lifecycle-wb-down-and-warm-resume) below) |
| <kbd>n</kbd> | New — prompts for a repo (defaults to the picker's own launching session's repo) and a slug; an empty slug opens a plain repo session instead of a task |
| <kbd>p</kbd> | Close this row's session with `wb down` — worktree kept, resumable later. Guarded the same way <kbd>Ctrl</kbd>+<kbd>x</kbd> is: on the picker's own current session it writes everything but skips the kill |
| <kbd>r</kbd> | Rename the row's tmux session (prompts inline, cosmetic only — doesn't touch the task file or worktree) |
| <kbd>c</kbd> | Continue the row's saved session in a fresh context (`wb continue release`): the pane restarts with a fresh Claude on that save, after the same checks the automatic restart uses. The outcome shows as a tmux message |
| <kbd>C</kbd> | The same for every **ready to continue** row; a row whose save has drifted is refused, the others still go |
| <kbd>b</kbd> | Break the row's agent pane out into a brand new session of its own (prompts for a name) — for a second agent you started ad hoc in a shared session and now want on its own. On a parent session row this takes the session's *most-urgent* agent pane; on a row with no agent it does nothing. |
| <kbd>Ctrl</kbd>+<kbd>x</kbd> | On a task row: asks "Close &lt;task&gt; (&lt;title&gt;)? [y/N]" first, then the full `wb done` wind-down; any key but <kbd>y</kbd> cancels. On a plain session/agent row: a raw kill, no prompt. |
| <kbd>Ctrl</kbd>+<kbd>r</kbd> | Force a refresh (it also auto-refreshes every few seconds, without ever blocking your typing) |
| <kbd>i</kbd> or <kbd>/</kbd> | Start typing to search — this also widens the dormant pool to include `paused` (deliberately shelved) tasks; <kbd>Esc</kbd> to go back to normal mode |
| <kbd>q</kbd> / <kbd>h</kbd> | Close the picker |

> **Preview pane**, labelled with what it shows: for a row with a Claude
> agent, its **context card** (see [below](#prefixi-and-the-picker-preview--the-session-card));
> for any other agent pane, the **bottom** of that pane; for a task row
> with no agent, including every dormant row, a **summary** — the title in
> bold, one dim line (status · branch · when the handoff was saved), then
> the latest Handoff an agent wrote, laid out by field: **Next** first with
> its `run:` directive, then **In flight**, then **Done** dimmed at the end
> (the automatic pause/resume entries are skipped); for a plain repo session, its
> `git status` (or `clean`). Anything else shows `nothing to preview`.

> **Multiple agents, one session.** `wb new` only provisions one dedicated
> `agent` window, but nothing limits you to that. Open another window or
> split a pane in the same session and start `claude` there — the picker
> scans every pane in the session, not just that one window, so it's
> automatically picked up as another sub-row (`both`/`agent` in TYPE) with
> no extra step.

> **But not visually, at the tmux level.** tmux's window list itself won't
> tell you a second agent is running — window names (`nvim`/`agent`/`shell`)
> are set explicitly at creation and don't auto-rename to reflect what's
> running, so a second `claude` started in the `shell` window still just
> says "shell" in the status bar. What you actually have: a global,
> session-independent indicator — `status-left` shows a live `✳N`/`✔N`
> count of agents needing you or just finished, pushed by Claude Code's own
> hooks (`claude-notify-hook.sh`), plus the picker's sub-rows for "which
> one, exactly." If a stray agent in a shared session gets annoying to
> track, press <kbd>b</kbd> on it to give it its own session.

## prefix+t — open this session's task file

From inside any wb session, <kbd>prefix</kbd>+<kbd>t</kbd> opens that
session's task file in `$EDITOR` in a new window. No picker, no typing a
path — it's the fastest way to reread the plan or jot a note mid-task.

It resolves through the session's `@task` option (the same lookup
`/wb-continue` and `/wb-resume` use), *not* the working directory or branch
name. That matters for a session the retired `wb breakdown --apply` migrated to a
child task: `@task` gets re-pointed at the child, so `prefix+t` opens the
child's file rather than the parent's.

The same resolution is available as a command, which prints the path
instead of opening it — handy in scripts and one-liners:

```sh
wb task-file            # -> /home/you/code/tasks/dotfiles--my-thing.md
nvim "$(wb task-file)"  # equivalent to prefix+t
```

Outside a wb session (no `@task` and no `@wb_repo`/`@wb_slug`), both forms fail with
`not a wb task session` rather than guessing a file from your cwd.

## The reply log

Each Claude session's prompts, reply text and turn artifacts are written to
`~/.claude/replies/<session-id>.md` by the `session-hooks` plugin's Stop hook,
which records the task's `task:` field too. The context card
(<kbd>prefix</kbd>+<kbd>i</kbd>) and the reader lens read it. See
[the reply-log guide](guides/reply-log.md).

## prefix+i and the picker preview — the session card

The picker's preview shows each row's **context card**: the session's
state (busy, waiting on you, idle, or quiet after 10 silent busy minutes),
model, context % and cost, Claude Code's latest recap, your last prompt,
the start of Claude's reply, its open questions, the task's recent
artifacts and decisions. Dormant rows don't get the card: they show the
task summary instead, led by the saved handoff's **Next**, since that is
what resuming picks up. Rows with no Claude pane (a repo row, a pane with
no Claude, a live task session with no Claude pane) show the pane's
bottom, the task summary, or `git status`; a live session with no logged
turns yet shows its state line above the pane's bottom. From inside a session,
<kbd>prefix</kbd>+<kbd>i</kbd> shows the same card in a popup. See
[the reply-log guide](guides/reply-log.md#the-context-card).

## prefix+O and wb lanes: what a coordinator runs

<kbd>prefix</kbd>+<kbd>O</kbd> opens a popup with every lane of this session's
coordinator: what needs you, what is running and what comes next. Enter jumps to
a lane's session, resumes a lane that has none, or opens a planned one's task
file. In a session outside every coordinator's tree it lists the coordinators.
`wb lanes [<task>]` opens the same list in a terminal, and `wb lanes --json`
prints it as JSON. See [the coordinator view guide](guides/coordinator-view.md).

## Session lifecycle: wb down and warm resume

Two axes, kept deliberately separate:

- **Progress** — `status:`, stored in the task file, changed only by an
  explicit verb: `planned → doing → paused/review/done`.
- **Activity** — active / dormant / cold, *derived* every time, never
  stored: active means a live tmux session; dormant means no live session
  but a Claude conversation transcript still exists on disk for the
  worktree; cold means neither. This is what makes a crash safe — nothing
  writes "active," so nothing can be caught lying about it afterward.

```
$ wb down [<session>]          # close the session, keep the worktree — activity only
$ wb down --pause [<session>]  # the same close, shelved on purpose: status -> paused
$ wb pr-open [<session>]       # exit 0 if the branch has an open PR, 1 otherwise
```

`wb down` is the everyday "I'm done for now, but not done-done" exit — the
one to reach for when a PR just went up and there's nothing left to do
until someone reviews it. It snapshots every Claude conversation currently
on disk for the worktree into the task's `claude_sessions:` field (a record
for humans — never the source of truth for resuming),
marks the pane in the `agent` window as the primary one, sets `status:
review` only if `wb pr-open` finds an open PR on the branch, then kills the
session. The worktree is never touched.

`wb down --pause` is the same close, plus a deliberate `status: paused`
(even when the branch has an open PR) — for a task you're shelving on
purpose (reprioritized, blocked on something else), not just stepping away
from mid-flight. Its Handoffs entry is still stamped `wb pause (auto)`. A
`paused` task never has a live
session; resuming one (picker or `wb resume`) flips it straight back to
`doing`.

**After a crash.** `wb restart` brings back a whole set of sessions at once, from
inside tmux (any session; it switches the client back to where you started).
Give it a list file of task stems, one per line (blank lines and `#` comments
are ignored), or use `wb restart --crashed` to build the list from the store:
tasks with status `doing` or `review`, a worktree on disk, no tmux session, and
a newest handoff that is not a `wb down` that closed the session (so
tasks you closed on purpose stay closed, while `wb down --keep-session` ones
come back). `--crashed` prints the list and asks `y/N` when a terminal is
attached; `--dry-run` prints the plan for either form and changes nothing.
Each task goes through `wb resume` (which brings a stale idle worktree up to
date), then its agent window gets `claude "/wb-resume"` typed without Enter, so
each Claude starts only when you visit its window and press Enter. A list entry
must be an exact task stem: no matching task file, or a session still open, and
it is skipped with the reason printed. If an agent window never shows a shell
prompt, the command is printed for you to type instead.

### Continuing in a fresh context: /wb-continue

`/wb-continue <instruction>` saves, restarts the pane with a fresh Claude and
carries out the instruction, so a session that needs a fresh context (a build
reaching its code review) no longer waits for you to type `/clear` and
`/wb-resume`. A Stop hook does the restart at the end of the turn, once nothing is
still running and the [answer check](guides/decide.md#the-check-for-unrecorded-answers)
isn't blocking the turn; a script hands the fresh Claude exactly the save that asked for
it, or refuses if the save, the branch or the working tree changed since. A
continue you typed restarts by itself; one a session started by itself does only
for a code review, and only when you aren't looking at the pane. Everything else
waits in the picker as **ready to continue**: <kbd>c</kbd> releases a row,
<kbd>C</kbd> all of them, and <kbd>prefix</kbd> <kbd>y</kbd> releases the pane
you're in after any `/wb-continue stay`. Each restart adds a `wb continue (auto)` line to
Handoffs naming the old session (`claude --resume <id>` reopens it). The
automatic restart starts in shadow mode (logged, not done) until
`~/.local/state/wb/continue-live` exists. Full rules, the waits and refusals:
[wb-continue](guides/wb-continue.md).

**Resuming is warm by default.** Bringing a dormant or paused task back —
via the picker's dormant rows or `wb resume <task>` — rebuilds the usual
3-window layout and pre-types a resume command in the agent window instead
of a bare `claude`: `claude --resume <id>` when a usable transcript exists
(the conversation with the newest activity), or nothing at all when no
transcript exists for the worktree (a new task, or one whose transcripts
have expired). Like the nvim window, it's pre-typed, not run — you land on the
window and press Enter yourself, so resuming several tasks at once never
eagerly starts several agents.

**Why not just leave it stored?** Claude Code's own transcripts expire
after `cleanupPeriodDays` (30 by default) — a task shelved longer than that
resumes cold, which is correct: there's nothing left to warm-resume into.

## wb done — wind down, safely

```
$ wb done [--close] [--review] [--keep <path>] [--throwaway <path>] [<session>]
                                     # no session = the one you're in
```

By default `wb done` opens no editor, so it runs to the end on its own and is
safe to run from a script or from inside a Claude session. In order, every
time:

1. **Fails fast** if the worktree is dirty — prints `git status --porcelain`
   and stops. Nothing is touched.
2. **Sorts every gitignored file and directory of the worktree** into three
   piles. *Keep* means copy it into the task's dossier. *Throwaway* means
   delete it with the worktree. *Unknown* means `wb done` has no rule for it.
   The rules come from `wb-done-sweep.list` (see
   [below](#the-wb-done-sweep-list)), from the repo's `.worktree-bootstrap`,
   and from the `--keep <path>` / `--throwaway <path>` flags (repeatable; each
   classifies one entry for this run only).
4. **Stops, with nothing changed, if any entry is unknown.** The message names
   each one. Add a rule to `wb-done-sweep.list`, or re-run with `--keep` or
   `--throwaway` for it. It also stops, before anything is written, if a keep
   would overwrite a different file already in the dossier, if a keep is named
   like a dossier record (`decisions`, `notes.md` and so on), or if a kept
   directory holds a symlink. One exception to the overwrite stop:
   `.claude-queue.md` (the per-worktree [`/queue`](guides/claude-tmux.md)
   stash) gets any entries it lacks appended to the dossier's copy, so a
   second close adds the new ones instead of stopping.
5. **Copies the keepers** into `~/code/tasks/dossiers/<repo>--<slug>/` with
   `cp -a`. If a copy fails part-way, it removes what this run created and
   stops. Credential-shaped files (`.env*`, keys, tokens) are never kept.
6. **Removes the git worktree**, then in one locked write sets `status:` to
   `done`, stamps `closed`, blanks `claude_sessions:` (the worktree is gone, so
   there is nothing to record) and logs a `wb done` entry in `## Handoffs`.
   That entry says what was torn down and carries a `kept:` line and a
   `discarded:` line listing which gitignored entries went where.
7. With `--close`, also kills the tmux session. Without it the session stays
   open, and both the printed line and the Handoffs entry say "session left
   open".

**A task with extra worktrees** (the `worktrees:` field, from
[`wb worktree add`](#a-task-that-spans-repos-wb-worktree-add)) gets steps 1,
3 and 4 for every worktree on disk, before anything changes: one dirty tree
or unknown entry in any of them stops the run with nothing kept or removed.
An extra's keepers go to `dossiers/<repo>--<slug>/<extra-repo>/`, and a
`--keep` or `--throwaway` path inside an extra is written
`<extra-repo>:<path>` (a path with no prefix is the primary's). Step 6
removes the extras first, then the primary, and the Handoffs entry lists
every worktree removed. An extra already missing from disk is skipped with
a note, so re-running after a half-finished close finishes it. `worktrees:`
stays in the file, as `worktree:` does.

**`--review`** is the one way to get an editor. It sorts the files first (so an
unknown stops the run before you spend time reviewing), opens the task file in
a split and waits for you to close it, checks again for uncommitted changes,
then sorts again and acts on that second result. Use it when you want to read
or edit the task file before it closes. It opens the file once, also on a
close that has no worktree to remove.

> If you're several tasks behind on tidying up, `wb done` will nudge you:
> *"N follow-ups pending · M unreviewed capture entries (Xd since last
> review) — consider running `/weekly-review`."* The picker's header no
> longer repeats these counts (computing them meant scanning the whole task
> store on every 3-second refresh). When the task was the last open child of
> a family, it also prints the command that closes the parent. When the task
> managed lanes that are still open, it prints where they show now: under the
> nearest open manager above it, still under it if it is the top coordinator, or
> under "No coordinator" if it is in no tree.

### Why `/close-out` works the way it does

`/close-out` is the skill that runs `wb done` from inside a session. These are
the reasons behind four of its rules. The skill states the rules and not the
reasons.

- **One command for two asks.** Most sessions used to end with some variant of
  "anything worth a task here, and can you wb done this", typed as two separate
  asks. `/close-out` is that pattern as one command. The sweep for loose threads
  runs first, because `wb done` removes the worktree.
- **`/park` is the default home for a loose thread.** A parked note is cheaper
  than a task file, it is reversible, and `/weekly-review` reads it every week.
  That suits a thread that is more "don't let this slip" than "here's a scoped
  unit of work". A new task file is for a thread someone would sit down and work
  as its own unit.
- **It says what it created or parked, one line each.** `/park` reports its own
  captures mid-conversation so that none lands unseen. `/close-out` follows the
  same rule.
- **With an open PR it offers `wb down`, not `wb done`.** The session has
  nothing to do until a human reviews the PR. Removing the worktree then would
  throw away a warm, resumable conversation for no reason.

### Winding down other sessions

A batch of finished workers, or one session picked from the list, is closed
from outside it. These rules apply (they used to live in a separate Claude skill for `wb done`,
which was retired in W7, the skill-retirement work; `/close-out` carries the
same rules):

- **Pass `--close`.** Without it `wb done` removes the worktree but leaves the
  session running; one batch on 2026-10-18 left 14 idle sessions that way for
  five days. The picker's <kbd>Ctrl</kbd>+<kbd>x</kbd> already closes the
  session. Leave `--close` off only when you want to keep that session.
- **Name the session, not the task.** Take each name from
  `tmux list-sessions -F '#S'`. A name that matches no live session is
  treated as a task-file stem and closed in the store only: the task is marked
  done with no dirty-tree check and no worktree removal.
- **One `wb done --close <session>` per session.** Run them one after another
  (`;`, not `&&`) so one refusal, such as a dirty tree or undecided drafts,
  doesn't stop the rest.
- **Don't close your own session this way.** `wb done --close` with no other
  session named kills the tmux session you are typing in. That takes down
  every other window of it too, including the nvim window every wb session
  has. `wb done` reads only on-disk state, so an unsaved buffer there is lost
  without a warning. Only the picker's <kbd>Ctrl</kbd>+<kbd>x</kbd> guards
  against closing its own session.

## wb jira-set — record a created Jira ticket on a task

```
wb jira-set <repo>--<slug> <url>   # stamps a created ticket's URL into the task's jira: field
```

To file tasks as Jira tickets, ask for them in chat ("create tickets for
this"). Every Jira write needs Jet's sign-off per item, with a preview of
exactly what will be sent. Once a ticket exists, `wb jira-set` records its
URL on the task.

`wb jira-set` is the locked write-back verb. It's **idempotent-or-refuse**:
it writes an empty field, is a no-op on an identical value (so a re-run
after a partial failure is safe), and refuses loudly, changing nothing, if
the field already holds a *different* URL.

## Bringing a gitignored file into a new worktree

A fresh worktree only has tracked files — anything gitignored (a local
`config.hjson`, `node_modules`, credentials) is missing until you seed it.
Drop a `.worktree-bootstrap` file at a repo's root, one path per line:

```
# be--api/.worktree-bootstrap
apps/server/config.hjson
node_modules
.env.local
```

Files are copied; directories are symlinked back to the main checkout, so a
worktree never needs its own `npm install`. No manifest? `wb new` falls
back to copying whatever `.env*` files exist at the repo root.

### The `wb done` sweep list

The bootstrap file says what goes *into* a new worktree. `wb done` needs the
reverse: what to do with each gitignored file when the worktree goes away. That
is `wb-done-sweep.list`, next to `wb.sh`
(`scripts/.config/scripts/tmux/wb-done-sweep.list`). One rule per line, either
`keep:<glob>` or `throwaway:<glob>`; blank lines and `#` comments are ignored.

```
keep:.claude-queue.md        # copied into the task's dossier
keep:CLAUDE.local.md
throwaway:node_modules/      # deleted with the worktree
throwaway:*.log
```

Globs work like `.gitignore` lines: no `/` matches at any depth, a `/` inside
matches the whole path from the worktree root, and a trailing `/` matches a
directory only. An entry that matches neither list, and isn't covered by the
repo's `.worktree-bootstrap`, is *unknown* and stops `wb done` until you add a
rule or pass `--keep <path>` or `--throwaway <path>` for that run.

Rules that name one repo's own paths (a work repo's test fixtures, a stray
file at its root) go in this machine's local list instead,
`~/.config/wb/sweep.local.list`, in the same format. It isn't part of the
dotfiles repo, so those paths never get committed here; `wb done` reads it
after `wb-done-sweep.list`.

## The task store

`~/code/tasks` is a plain git repo pushed to a personal GitHub remote
(recovered and given its first-ever remote after the 2026-07-10
directory-deletion incident — see `docs/archive/roadmap-handoff.md` if you want
that story). One markdown file per task, named `<repo>--<slug>.md`,
seeded from `TEMPLATE.md`:

```
---
status: planned      # planned | doing | paused | review | done (anything
                      # else — e.g. a stale `open` — falls into an
                      # unclassified catch-all in displays, not a crash)
track:                # optional: full | quick | known-fix; see guides/tracks.md
stage:                # optional: one of the track's stages
repo: dotfiles
branch: feat/onboarding
worktree: .worktrees/feat/onboarding
worktrees:            # optional: worktrees in other repos, comma-separated
                      # <repo>/.worktrees/<name>; written by
                      # `wb worktree add`, never by hand or `wb set`
parent:               # optional: <repo>--<slug> of a parent task
managed_by:           # optional: <repo>--<slug> of the task that manages this
                      # one, when it isn't the parent; see "Which task manages
                      # a task"
depends_on:           # optional: comma-separated blocking task stems
tags: []
created: 2026-07-06
closed:
reviewed:             # stamped by `wb reviewed` after a /ce-code-review pass
claude_sessions:      # optional: id@iso-ts[@primary],... — a record of
                      # Claude conversations for this worktree, written by
                      # `wb down`, blanked by `wb done`. Never
                      # consulted for resume — Claude's own transcript
                      # store on disk is the source of truth for that.
layout: dossier       # marker that wb-store reads
---
# Title

## Now

(not started — the first `/wb-continue` or `wb now` replaces this)

## Plan

## Handoffs
```

Every task uses this template, with `layout: dossier` in its frontmatter. The
task file keeps only what is current; decisions, follow-ups and older handoffs
are files in the task's dossier. See "Dossier layout" below.

It's a real git repo you can `cd` into, `git log`, or open in `wb` itself
(it shows up as a repo row like anything else under `~/code`). Pre-existing
task files are never retroactively migrated to the newer fields
(`depends_on:`/`reviewed:`) — they fall back to the defaults above
until a human or agent happens to touch that file again.
`/weekly-review` now promotes follow-ups here instead of a per-repo
`scratch/tasks/`, and worktree setup checks it for existing context before
starting from scratch.

**`wb set <task> tags` adds to the existing list; it never replaces it.**
This is deliberate (R26, `_wb_tags_merge` in `wb.sh`): it suits lane tagging,
where you only ever add a tag such as `research`. Removing a tag therefore
takes two steps: clear the list, then set it again without that tag:

```
wb set <task> tags --unset
wb set <task> tags "[coding-ui, contract-test, tests]"
```

The planned/backlog tasks the presence-only picker hides are one command
away:

```
wb-store list    # every task in the store, one per line, with its status
wb-store serve   # the read-only page server: families index, family and task pages
```

(`wb board`, the bash status table and HTML board, was removed on
2026-11-28; wb-store's list and pages replace it.)

### Dossier layout

The task file above grows without limit: every save, decision and follow-up
lands in it, so it gets slow to read and its sections get quoted by half the
tools. The dossier layout stops that. A task whose frontmatter has
`layout: dossier` keeps only what is current in its file, and moves each record
into its own file in the task's dossier. Every task uses it: `wb new` and
`wb new --planned` both give a task `layout: dossier`, a `## Now` placeholder that points at the
dossier's `brief.md` (where `/handoff` writes the opening ask), and a drafted
`brief.md`. Nothing in `wb` branches on the marker; it is there for
wb-store. (`wb migrate`, the one-off converter from the old section-based
shape, was removed on 2026-11-28 once every task had been converted.)

For every task:

- **The task file** holds frontmatter, `# Title`, `## Now`, `## Plan` and one
  `## Handoffs` entry. `## Now` is about 10 lines: the goal, the current rung,
  the next action and what waits on Jet. There is no `## Decisions`,
  `## Follow-ups` or `## Done`.
- **Records are files** in `~/code/tasks/dossiers/<stem>/`:
  `decisions/<YYYY-MM-DD-HHMM>-<slug>.md`, `handoffs/<YYYY-MM-DD-HHMM>.md` and
  `open-items/<YYYY-MM-DD>-<slug>.md`. The commands are the ones you already use:
  `wb append <task> Decisions -` writes a decision file (its timestamp and title
  come from a leading `### <YYYY-MM-DD HH:MM> — <title>` line), `Follow-ups -`
  writes an open item, and `Handoffs -` (what the `/wb-continue` save calls) moves the task
  file's current handoff to `handoffs/` and writes the new one in its place. The
  automatic stamps from `wb pause`, `resume`, `down` and `done` do the same, so the
  one handoff in the task file may be an `(auto)` stamp; the last save
  entry is then the newest file in `handoffs/` with `auto: false`.
  Any other heading is appended under `## <heading>` in the task file (a missing
  heading is added at the end).
- **New verbs.** `wb now <task> -` replaces the `## Now` block from stdin.
  `wb decide-supersede <task> <old-id> -` records a reversal: it writes the new
  decision with `supersedes: [<old-id>]` and flips the old file to
  `status: superseded`, in one locked step. `<old-id>` is the old file's name
  without `.md`. This is the only edit a decision file ever gets.
  `wb followups <task>` lists the task's open follow-ups, one per line as
  `<ref><TAB><title>` (the ref is the open-items file's name without `.md`).
  `wb followup-done <task> <ref> [<note>|-]` marks one done under the task lock:
  `<ref>` is an exact id, else a case-insensitive substring of the id or title
  that matches exactly one open item (several matches, no match, or an item
  already closed exits 1). It sets
  `status: closed`, adds `closed: <date>` and, with a note, a
  `Closed <date>: <note>` line; closed items drop out
  of the counts.
- **Overviews come from wb-store.** `wb-store show <stem>` prints a task's
  decisions (proposed, in force, superseded), latest handoff, open items and
  pages, and the page server renders the same on read. `wb` writes record files
  only. Dossiers may still hold old `decisions.md`, `handoffs.md` and `index.md`
  files from before 29 Nov 2026; they are stale, nothing rebuilds them, and
  wb-store skips them.
- **Pages you write**, one Markdown file each: `notes.md` (your scratch; agents
  read it only when you point to it and never write it), `brief.md` (the task's
  opening prompt, drafted at creation: type, why, done when, not doing, claims
  marked checked or assumed with their date; it replaces the "First action" line,
  and the first session confirms its blank or assumed fields one question at a
  time), `spec.md`, `ladder.md` and `concepts.md` (the family's settled facts).
  A task's dossier is created with the task (`brief.md` first); family-wide pages
  live in the parent's.
- **Page frontmatter.** A lasting page carries `tags:`, optional `rung:`,
  `links:`, optional `retire_when:`, `visibility:` and `url:` (as an HTML comment
  at the top of an HTML-only page). Add it when the page is next edited.
  `retire_when:` takes `task:<stem> done`, `decision:<id> recorded`,
  `date:<YYYY-MM-DD>` or `pr:<n> merged`; once met, wb-store's task page lists
  it under Retired. A `test-guide`-tagged page (older PRs; `/verify-plan`'s walkthrough
  replaces the per-PR test guide) uses `task:<its task> done`, so it retires
  when `wb done` closes the task.

**Records without a time.** Some records converted from the old shape had no
HH:MM: their file is named `<date>-0000-…`, `-0001-…` (a sequence number that
keeps file order, which readers parse) and their frontmatter has `time: none`,
so the readers print them with their date alone. A record without the field
behaves as usual.

Skills that read these (`/wb-continue`, `/wb-resume`, `/wb-decide`, `/close-out`,
`/handoff`, `/quick-wins` and others) read the dossier.

### Decision propagation

A decision recorded in one task (a file in its dossier's `decisions/`) used to reach nobody else. A
running session never sees another task's decisions, so a sibling task in the
same family could keep building on an assumption that had just been overturned. (An
edit to a `CONCEPTS.md` a session already imports does reach it, as a changed-file
notice on its next prompt; a newly created one doesn't until `/clear` or a restart.) Two stop-gap steps, until the cross-agent sync stage replaces them:

- **Messages to live sessions.** After any successful Decisions append,
  `/wb-decide` (step 6) lists the family's live sessions with
  `wb family <task> --sessions`, matches them by SendMessage name against ListAgents,
  reads each one's `## Plan` and latest Handoffs entry, and messages only those the
  decision affects. The default is nobody. Sessions waiting on their user are named
  but not messaged; sessions busy in a shell command are messaged, and it queues;
  family sessions where no Claude's name could be read are listed as "no Claude found".
  On-the-spot records propagate straight away, and `/close-out` once per run. Each message
  starts with `[wb-propagate]` and carries its own rule: act only within your own
  task, don't reply or forward, and tell your user only if it matters to them. A
  decision recorded because of such a message ends with a
  `- Prompted-by: [wb-propagate] from <task>` bullet and is not sent on again. A batch spanning two family tasks goes out as one message naming
  each task's file.

### wb-store: reading the store from Go

`wb-store` is a Go program that reads the task store in its dossier layout and
answers in plain text, or in JSON with `--json`. It never writes. Its commands
are `list`, `show <task>`, `family <task>` and `serve <task>` (the page server;
`wb page`, below, is the usual way in). Its source is its own repo,
`~/code/wb-store` (`github.com/jetnoli-sportable/wb-store`), not dotfiles.

Run it through the shim, `~/.config/scripts/wb-store.sh`, rather than the
binary:

```bash
~/.config/scripts/wb-store.sh show dotfiles--wb-store-shim
~/.config/scripts/wb-store.sh --json family dotfiles--wb-future-direction
```

The shim passes `--store "$TASKS_DIR"` (default `~/code/tasks`) and your
arguments. Before that it rebuilds the binary, printing one line on stderr,
when the binary is missing, any `*.go`, `go.mod`, `go.sum` or `templates/`
file in the source is newer, or a file was added to or removed from a source
directory since the build. Files under `.git/` and `.worktrees/` don't count.
A failed build keeps the old binary and exits non-zero with Go's error. The
build needs `go` on PATH.

To run another checkout, such as a branch worktree, set `WB_STORE_SRC`:

```bash
WB_STORE_SRC=~/code/wb-store/.worktrees/my-branch \
  ~/.config/scripts/wb-store.sh show dotfiles--wb-store-shim
```

The default source builds to `~/.local/bin/wb-store`. Any other source builds
to its own binary under `~/.cache/wb-store/bin/`, so trying a branch never
replaces the binary other sessions run, and switching back never runs the
branch's build.

`wb-store.sh --bin-path` rebuilds when stale, as above, then prints the path of
the binary it would run instead of running it.

`wb ls --json` prints the task list with each task's track, stage, plan,
review, PR and live session state, for the picker and the status line. Its
schema is in [the wb ls --json guide](guides/wb-ls-json.md).

### `wb page`: a task's page in the browser

`wb page` opens the current session's task in the browser, as a page drawn by
`wb-store serve`: the **family page** when the task has children (its working
view, plan view, decisions and what waits on you), the **task page**
otherwise. `wb page <task>` opens another task's page and needs no tmux;
`--no-open` only prints the URL. `--task` always opens the task page, and
`--family` always opens the family page. The page server draws a family page
from the family's root for any member, so from a child session `--family`
shows the coordinator's view.

```bash
wb page                          # this session's task
wb page dotfiles--wb-future-direction
wb page --no-open wb-store--page-server
wb page --family                 # the coordinator's family page, from a child
```

Three tmux binds open them in the background (the URL isn't shown; a failure
shows its first line as a message). The first two need a wb session; prefix+H
works from any session:

| Key | Opens |
|---|---|
| `prefix+P` | this session's task page (`wb page --task`) |
| `prefix+F` | its family page, the coordinator's view from a child (`wb page --family`) |
| `prefix+H` | the families index: one card per open family, the loose tasks and the live sessions (`wb page --index`) |

The page server binds `127.0.0.1` from port 8766, falling forward up to 8775,
answers reads only, and re-reads the store on every refresh, so a page is never
stale; refresh the browser to see new decisions or a new `## Now`. `wb page`
reuses a running server when its `/healthz` reports the current binary's build
id. Otherwise it stops the server it last started from the same binary (an
older build, after a rebuild) and starts one detached, logging to
`~/.local/state/wb/page-server.log`; it keeps running after the session ends.
The server's pid is kept beside the log, one file per binary, so a branch
build (`WB_STORE_SRC`) and the default build each keep their own server. A
server started some other way (a plain `wb-store serve`) is never stopped;
`pkill -f 'wb-store.*serve'` clears every one. If the server exits without
printing its URL, `wb page` says so at once and shows the log's last lines.

### `wb review`: a task's diff in a review page

`wb review` opens the current session's task in a local review page drawn by
`wb-store review`: the task's changes against the merge-base with the repo's
default branch, laid out like GitHub's "Files changed" tab, with viewed ticks
and line comments sent back to the task's session as one review. `wb review
<task>` opens another task's page. A task with no worktree on disk is refused;
one whose primary is gone but an extra worktree is still there opens.

| Key | Opens |
|---|---|
| `v` in the picker | the highlighted task's review page |
| `prefix+R` | this session's review page (`wb review --task`) |

The review server is separate from the page server: it binds `127.0.0.1` from
port 8776, falling forward up to 8785, so no agent-written dossier page shares
its origin. `wb review` reuses it and restarts it the same way `wb page` does,
logging to `~/.local/state/wb/review-server.log`. The page opens as a tab in
your browser, the same way `wb page` opens a task page.

The page has four views, on keys `1` to `4`:

| Key | View |
|---|---|
| `1` | **Full**: everything the branch changes |
| `2` | **Uncommitted**: the working tree against HEAD |
| `3` | **Commits**: one commit, or a range, from the branch |
| `4` | **Since I last looked**: only the files you ticked viewed whose content changed since the tick, each as a diff from what you ticked to the file now |

Sent comments become threads. Each stays on its code as the agent adds or
removes lines above it. Resolve one (or press `x` on its line) to collapse it,
and Reopen brings it back. A thread whose line the agent rewrote moves to the
rail's **Outdated** list; clicking it jumps to where its line was. A draft
whose line was rewritten keeps Edit and Delete, with an Outdated badge.
Old-side comments (`C`) work only in the full, uncommitted and commit views.

A review you send while the agent is mid-turn is typed at its prompt within
about 10 seconds of the turn ending.

**A task with extra worktrees** (`worktrees:`, from
[`wb worktree add`](#a-task-that-spans-repos-wb-worktree-add)) gets a tab per
repo in the page header, the primary first. Each tab shows its unsent draft
count and, once loaded in the background, how many of its files you haven't
ticked viewed. `{` and `}` step to the previous and next tab; `[` and `]`
still step files.

- **One repo per view.** Every view, search, tick and draft belongs to the
  selected tab's repo, and the URL carries it (`?repo=<name>`), so a reload
  or a link keeps the tab. The same path in two repos has a separate tick in
  each, and a comment shows only on its own repo's file.
- **Other repos' drafts stay in the rail,** labelled with their repo;
  clicking one opens its tab at that file.
- **One Send for all repos.** Send takes every unsent draft of every repo.
  When any comment is outside the primary, the review record puts the note
  first, then a section per repo headed with its name and worktree path;
  otherwise the record is the single-repo one.
- **Missing worktrees.** A tab whose worktree is gone says so. When the
  primary is gone, the page opens on the first repo that's still there.

Vimium users: add the exclusion rule `http://127.0.0.1:*/t/*`, with no pass
keys, so the page's own keys reach it.

## Keeping the task store safe

`~/code/tasks` is a single git checkout that every `wb`-driven session on
this machine shares — 8-10+ concurrent agents on a normal day. A follow-up
PR added guards and a handful of new verbs on top of everything above. Full
details, incident history, and runbooks live in
[`tasks-store-guards.md`](guides/tasks-store-guards.md); the short version:

| Verb | What it's for |
|---|---|
| `wb restart [--dry-run] <list-file>\|--crashed` | Brings back many sessions after a crash or reboot: runs `wb resume` on each task stem (one per line in the list file; `--crashed` builds the list from the store) and pre-types `claude "/wb-resume"` in each agent window without pressing Enter. See "After a crash" below. |
| `wb continue stage\|arm\|status\|drop\|release\|pickup` | The request behind `/wb-continue` and the ready-to-continue list: `stage` (what the save runs), `arm` (what `/wb-continue` runs), `release <task>\|--all\|--pane <pane>` (the picker's <kbd>c</kbd>/<kbd>C</kbd> and <kbd>prefix</kbd> <kbd>y</kbd>), `pickup <id>` (the fresh Claude, once). See "Continuing in a fresh context" above. |
| `wb append <task> <heading> <text>` | Append text under a heading in a task file through a per-file lock, instead of an unlocked Edit-tool write racing another session's write to the same file. |
| `wb unsafe-rewind` | The deliberate escape hatch for a genuine history rewind (`reset --hard` and friends) inside the task store, which a git hook otherwise refuses. Opens a short-lived (120s) sentinel, then you run the rewind yourself. |
| `wb install-hooks` | Installs the git hook and the Claude Code `PreToolUse` hook that do the refusing/asking in the first place. One-time setup per machine. |
| `wb family <task> [--sessions\|--reseed\|--concepts]` | Lists a task's family (top parent first, then every descendant). `--sessions` lists the live tmux sessions working on it, with the SendMessage name of each Claude running in them (read from Claude Code's session registry). `--concepts` lists the task's `CONCEPTS.md` files, nearest first (promotion writes to the first). `--reseed` re-links every family worktree to the family's `CONCEPTS.md`, and is the only form that writes anything (the untracked `CLAUDE.local.md` pointer). See "Decision propagation" above. |

Two hooks now sit in front of raw git commands touching this repo:
a `PreToolUse` hook asks before an agent runs anything that looks like a
history rewind, and a `reference-transaction` git hook refuses ref updates
that would orphan commits, regardless of which tool or shell ran the
command. `wb unsafe-rewind` is the sanctioned way through the second one.

## Session memory isolation

Every `claude` launch inside a wb pane — `wb new --agent`, `wb resume`, a
handoff, `/ask`, or just typing `claude` yourself — runs inside its own
transient `systemd --user` scope instead of sharing one cgroup with the tmux
server and every other session. This exists because of the 2026-08-24
crash: all wb sessions lived in one Ghostty surface scope, so when memory
pressure tripped `systemd-oomd`, it killed that whole scope — tmux server
included — taking every session down at once. A `claude()` wrapper function
in `zsh/.zshrc` is the one chokepoint every launch path already flows
through (they all just type the word `claude`), so it re-launches the real
binary under `systemd-run --user --scope` with a memory ceiling. Outside a
wb pane (an ad-hoc `claude` session, no `@wb_repo` set) the wrapper is an
inert passthrough.

Before starting a new agent, the wrapper also checks how many `claude`
agents are already live across every session and prints a non-blocking
warning to stderr past a threshold — it never refuses to start one, since
the cgroup isolation above is the actual containment. The count is also
surfaced ambiently in the picker header, so it's a glance rather than something you have to go looking for.

Three env vars control it, each with a default and a `~/.zshrc.local`
override seam (that file is sourced after these defaults, so a plain
`export WB_AGENT_MEM_MAX=4G` there is all a tuning change needs — no code
edit):

| Env var | Default | Controls |
|---|---|---|
| `WB_AGENT_MEM_HIGH` | `14G` | Soft throttle limit passed to `systemd-run` as `MemoryHigh`. Bumped 2026-08-31 from `6G` — a monorepo full-build/test agent routinely spiked past the old cap and got the whole scope OOM-killed (not just the offending subprocess) even with plenty of free system memory. |
| `WB_AGENT_MEM_MAX` | `18G` | Hard cap passed as `MemoryMax` — `systemd-oomd`/the kernel OOM-kills the scope if a `claude` process tree exceeds this. Bumped 2026-08-31 from `8G`, same reason as above. |
| `WB_AGENT_WARN_AT` | `8` | Live-agent count at/above which starting another agent prints the stderr warning. |

This is a partial fix by design: only `claude` is isolated this iteration,
not nvim/gopls, so a few manually-opened editor instances can still make
the shared Ghostty scope the highest-pressure one. Isolating nvim/gopls is
a tracked fast-follow, not something this covers yet.

### Finding orphaned agent scopes

Each launch gets its own scope, named `wb-agent-<session>-<pane-pid>-<launch-ns>`.
The per-launch suffix means a relaunch in the same pane never collides with an
old scope. Anything the agent started that outlives it keeps that old scope
**active**, though: `wl-copy` serving the clipboard, a `go run` dev server,
`gopls`. So these orphans slowly pile up, each holding a stray process.

List them with systemd directly:

```
systemctl --user list-units 'wb-agent-*'    # every wb-agent-* scope
systemctl --user list-units 'wb-lease-*'    # every leased run (see Resource leases)
systemctl --user status <unit>              # what's still running inside one
systemctl --user stop <unit>                # stop it, once you've checked
```

A scope with no `claude` process left in its `status` tree is an orphan.
Check before stopping it, because its leftover might be a dev server you
still want running.

### Resource leases

The agent cap above contains one agent, but several agents running tests at
once still add up: on 2026-12-14 one agent's `go test` reached 6.5G and
`systemd-oomd` killed gnome-shell and two agents. Resource leases queue that
work. A resource has a number of slots, and `wb lease` runs a command only
while it holds one:

```
wb lease unit-tests -- go test ./...       # runs now, or waits for a slot
wb leases                                   # who holds each slot, who waits
wb lease cancel wb-lease-unit-tests-<...>.scope   # stop a run (ids from wb leases)
wb lease cancel wait-<pid>                  # end a waiter
```

Each leased run is its own scope unit, `wb-lease-<resource>-<session>-<pid>`,
with a memory cap (no swap) and a run-time limit. It is bound to the agent's
scope, so stopping the agent (`wb down`, `wb done`, a crash) stops its runs.
A run that hits a cap says so in plain words ("stopped: ran past the 30 min
limit for unit-tests", "stopped: used more than the 8G memory cap for
unit-tests"), and the command's exit code passes through. A slot stays held
until its run is dead, and the kernel frees the lock of a killed holder. A
lease inside a leased run for the same resource runs straight through, so a
leased `make test` that calls `go test` can't deadlock.

Agents don't type `wb lease`. The lease hook (`lease-hook.sh`, see
`claude/README.md`) rewrites an agent's `go test`, `pytest` or `make test`
call to go through it. When a slot is free and nobody waits, the call runs
in the foreground as usual; otherwise it runs in the background and the
agent is told it was queued. Your own terminal is never gated.

Resources live in `~/.config/wb/leases.conf`, which is never committed. One
line per resource, `#` comments:

```
unit-tests slots=2 mem=8G max=30 match=go test,pytest,make test
replay slots=1
```

`slots` is how many runs at once, `mem` the memory cap per run, `max` the
run-time limit in minutes, and `match` the command phrases the hook sends
there (it takes the rest of the line). A missing key takes the default
(`slots=1 mem=8G max=30`, no match); a resource with no `match` is leased
only when called by name. `unit-tests` always exists with the values shown;
a missing file or line falls back to them. A bad line is skipped with a
warning.

| Env var | Controls |
|---|---|
| `WB_LEASES_CONF` | Path of the conf instead of `~/.config/wb/leases.conf` (tests set it). |
| `WB_LEASE_HELD` | Set inside a leased run to the resources it holds; a lease for one of them runs straight through, and the hook leaves the call alone. |
| `WB_AGENT_SCOPE` | Set inside a leased run to the agent's scope, so a nested lease binds to the agent, not the run. |

Known limits:

- Tests run inside Docker are outside every cap: the container's processes
  belong to the Docker daemon, not the leased unit.
- An agent scope kept alive by an orphaned child (`wl-copy`, `gopls`; see
  above) keeps its leased runs going until their run-time limit. `wb lease
  cancel` stops one sooner.
- No strict arrival order: waiters poll every 1-2 s, and whichever finds a
  free slot first takes it.

## Known rough edges (not blocking, worth knowing)

- **Resolved (2026-09-11):** the picker's auto-refresh used to briefly pause
  input while it ran every few seconds — the periodic refresh now runs
  async (`reload`, not `reload-sync`) specifically so it never blocks a
  keypress, including while you're typing a search query.
- `wb done` opens no editor by default; only `--review` does, and that
  buffer waits for you to close it. If the review pane is killed or never
  opens, `wb done --review` hangs on its wait; signal the wait channel by
  hand (the pane id is in `<task file>.buffer-state`), and never kill the
  `wb done` process itself.
- A `wb done` stop (an unknown gitignored entry, a dirty tree, undecided
  drafts) changes nothing, so re-running after you fix the cause is safe.
- Two people (or two panes) running `wb done` on the exact same session at
  the exact same time can still race each other. Unlikely on a
  single-operator machine, but worth knowing.
- `wb new`'s start-point menu reads a leading-zero answer as octal: `08` or
  `09` errors out (the branch then starts from local HEAD) and `010` picks
  option 8. It only bites with eight or more blockers, so it's left as is —
  type the plain number.

## Next steps

### Finding parked items and follow-ups

The picker went presence-only, so parked items and follow-ups don't get
rows anymore — only live sessions/agents do. Two places to look instead:

- **Follow-ups** are files in `~/code/tasks/dossiers/<stem>/open-items/`; open
  ones have `status: open`. Scan them all at once:
  `grep -l '^status: open' ~/code/tasks/dossiers/*/open-items/*.md`.
  `wb followups <task>` lists the open ones;
  `wb followup-done <task> <ref> [<note>]` marks one done (it sets
  `status: closed` and `closed:` on the file).
- **Captured items** live in the standing weekly-capture doc
  (`~/code/tasks/weeks/capture.md`, `wb week path` to print it). Run
  `/weekly-review` to review, promote, or dismiss them — that's the intended
  interface, not the picker.

The counts in `wb done`'s nudge (`wb_pending_counts`) are a heads-up that
these exist, not a drill-down. (The picker's header showed them too until
2026-10-25.)

> **Update:** the "no single full picture view" gap this note originally
> flagged is closed — `wb-store serve`'s families index is now for that.
> Follow-ups and parked items still live in their own places, but
> live/planned/paused/done tasks across every repo are one command away.

### Merging this PR

Everything in this guide is ready to merge as-is. What's deliberately *not*
in this PR:

- **`wb adopt`** — a command to retroactively tag an existing plain tmux
  session as a wb task (sets `@wb_repo`/`@wb_slug`, seeds a task file)
  without creating a new worktree. Useful if you're migrating hand-rolled
  sessions like an ad-hoc `be--api` or `frontend` session into this
  workflow. Not built — say the word if the manual path (open a task file
  by hand, `tmux set-option` the two variables) gets old.
- **Slices 4 and 5** from the original plan (`roadmap.md` §8) — notes-tui
  revival and an HTML-in-flow help dashboard. Separate, not-yet-started
  work.

[`roadmap.md`](roadmap.md) was the overarching plan doc (build order,
later-additions log, the day-bookend design principle). It was retired on
2026-11-28; the dotfiles coordinator's plan (task `dotfiles--coordinator`)
replaces it.

## If something misbehaves

Nothing was deleted — `s` and `ca` are still there. Two ways back:

```
# by hand, right now
s     # the old repo picker
ca    # the old claude-agent picker

# or revert the keybind cutover commit and reload
git revert 7e02be6
tmux source-file ~/.config/tmux/tmux.conf
```

The cutover, the picker, and the store are three separate commits on
`feat/agent-task-workflow` (PR #7) — any of them can be reverted
independently if one part turns out to need more work than the others.

---

Built alongside PR
[jetnoli-sportable/dotfiles#7](https://github.com/jetnoli-sportable/dotfiles/pull/7)
· task record: `~/code/tasks/dotfiles--agent-task-workflow.md`

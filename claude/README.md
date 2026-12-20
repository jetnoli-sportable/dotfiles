# claude — curated ~/.claude config (skills subset)

Version-controls the hand-authored, portable skills under `~/.claude/skills/`
so a fresh machine reproduces them.

Stow with `--no-folding` (install.sh does this): `~/.claude/` holds live
untracked state, so individual files are symlinked into the existing real
directory instead of replacing it.

## Tracked

- `skills/_lib/` — shared page code (`mdpage.py`, `pagekit.py`, `page.template.html`) that the page-writing skills import; not a skill
- `skills/artifact-summary/` — summarise a claude.ai artifact, Claude Docs document or dossier page
- `skills/close-out/` — wind down a wb task's session at the end of its work
- `skills/decide/` — batches of decisions: an nvim buffer or a claude.ai page, recorded in the task; also the compare-options page
- `skills/diagram/` — architecture, flow, sequence and ERD diagrams, with a render check
- `skills/grilling/` — stress-test a plan, decision or idea by relentless questioning
- `skills/haircut/` — trim a branch's unneeded comments and tests before review
- `skills/handoff/` — route in-conversation discussion to the right worker (switch or spawn)
- `skills/park/` — capture "later" items to the standing weekly-capture doc
- `skills/pragmatic-review/` — check whether a plan, version ladder or task family is right-sized
- `skills/prototype/` — throwaway code to try out a state model, logic or UI direction
- `skills/quick-wins/` — find cheap wins in the backlog that need no plan
- `skills/research/` — a best-practices pass, or vetting a tool, repo, plugin or skill before adopting it
- `skills/session-hooks/` — a hooks-only Claude Code plugin (`.claude-plugin/plugin.json` +
  `hooks/hooks.json`, no SKILL.md) that registers every session hook: pane state for the
  picker and status bar (`claude-notify-hook.sh`), the context hand-off nudge
  (`context-nudge-hook.sh`; 300k tokens, `CLAUDE_CONTEXT_NUDGE_TOKENS`, or 85% of the
  auto-compact window, `CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT`), the reply log
  (`claude-reply-log.sh`, which writes `~/.claude/replies/<session-id>.md`; those files hold
  work content, so they stay local), the reader lens (`reader-lens.py`), wb continue restarts
  (`wb-continue-hook.sh`) and the review queue (`wb-review-hook.sh`). Logic lives in
  `scripts/.config/scripts/tmux/`, overridable with `SESSION_HOOKS_BIN`. It auto-loads as
  `session-hooks@skills-dir` once stowed; adding or removing a hook needs a session restart,
  while edits to the scripts are live. Do NOT duplicate a hook into
  `settings.recommended.json`, or it fires twice. See
  [`reply-log.md`](../docs/guides/reply-log.md).
- `skills/track/` — a track stage's instructions, permissions and record formats
- `skills/unslop/` — rewrite or check prose for AI tells
- `skills/verify-plan/` — before planning, shape how a task will be proven; one verification document per task, its shaping and map pages, the walkthrough run and its results
- `skills/wb-continue/` — continue in a fresh context by itself, or save and stay (`/wb-continue stay`)
- `skills/wb-continue-pickup/` — the first prompt of a session a wb-continue restart started
- `skills/wb-decide/` — record a decision in the task's Decisions section
- `skills/wb-resume/` — pick a task back up from its Handoffs log in a cleared session
- `skills/weekly-review/` — the weekly ceremony that reviews captured items

## Vendored (third-party, via `npx skills`)

Installed with `npx skills add <owner/repo@skill> -a claude-code --copy -y`
run from `claude/` so the files land in the stow source. `claude/skills-lock.json`
records source + hash; update with `npx skills update` from the same dir, then
re-run `stow --no-folding -t "$HOME" claude` for any new skill dirs. Don't
hand-edit vendored SKILL.md files — the lockfile hash would drift; override
paths/vocabulary in the invocation prompt instead.

(none at the moment)

## Deliberately NOT tracked (this pass)

- `~/.claude/settings.json` — mixes machine-local state (enabled plugins,
  theme, permission allowlists) with portable config; needs its own
  curation + secret audit before it's safe to track (it currently
  references work-org plugin marketplaces, which shouldn't land in
  this personal repo without a deliberate call).
- `~/.claude/projects/`, `todos/`, caches, telemetry — machine state,
  never track.

## Recommended settings (not auto-applied)

- `.claude/settings.recommended.json` — independent pieces worth
  merging separately:
  - a narrow `permissions.allow` list. A matching rule skips both the prompt
    and auto mode's classifier, so it holds only everyday commands that
    nothing guards: read-only `git` (`status`, `diff`, `log`, `show`),
    `git add`, `mkdir`, `git push --force-with-lease=…`, and the locked `wb`
    store verbs (`append`, `now`, `set`, `status`, `followup-done`, typed as
    `wb …` or `~/.config/scripts/tmux/wb.sh …`). A PreToolUse hook's "ask"
    still prompts when an allow rule matches (checked live, 22 Nov 2026), so
    `risky-command-guard.sh` still asks on the risky forms these rules let
    through: a lease force-push to a default branch, `git push
    --receive-pack`/`--exec` (they run a command), and `git diff|log|show
    --output` (it writes a file).
    `scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh` keeps
    the list narrow. The first rule pre-authorizes reads under
    `~/code/tasks/`, so spawned agents (`/handoff`, `wb new --agent`) never
    hit the read-outside-cwd prompt for that path
    (`docs/archive/roadmap-handoff.md`, "Dry-run findings", finding 4). The
    next two, with `permissions.additionalDirectories`, let a session in a
    code worktree edit its task's dossier (`~/code/tasks/dossiers/**`) without
    a prompt; the top-level task files still ask (see the guard below). The
    `WebFetch(domain:…)` rules allow five first-party docs hosts, which
    subagents in don't-ask mode were refused.
  - a `hooks.PreToolUse` block wiring every `Bash`/`Edit`/`Write`
    tool call through `tasks-git-hooks/pretooluse-guard.sh`, which asks
    before a command looks like it would rewind history inside
    `~/code/tasks`, and before a write to a task another live session is
    working on (see [`tasks-store-guards.md`](../docs/guides/tasks-store-guards.md)
    for the full three-layer model this is one layer of). Needs
    `wb install-hooks` to have installed the script itself first — this
    file only wires Claude Code up to call it.
  - a second `Bash` PreToolUse hook, `risky-command-guard.sh`, that denies
    commands able to take out every session at once (`tmux kill-server` with
    no literal `-L`/`-S` socket, `pkill tmux`, `rm -rf ~`, `reboot`, …) or
    that change real infrastructure (`terraform`/`tofu`/`terragrunt`
    `apply`, `destroy`, `import`, state writes, `workspace delete`,
    `-auto-approve`, `-lock=false`), and asks before process kills, other
    recursive deletes, SQL drops, every `gcloud`, `gsutil` and `bq` call
    (reads included), `terraform test`, `terraform init -migrate-state`,
    `kubectl` writes (`apply`, `delete`, `patch`, `scale`, `exec`, …) and
    force-pushes to a default branch or a branch only known when it runs.
    It also guards uncommitted work: it asks before a bare `git stash`/`pop`/
    `drop`, before `reset --hard`, `clean -f`, `checkout --`, `restore`,
    `switch`, `cherry-pick` or `branch -D` in a main checkout the session
    didn't start in or a worktree another tmux session is in, and before a
    path-less discard of a dirty tree. It asks before psql that writes, or
    that reaches a host other than localhost or a local socket. The same
    script, on the `Edit|Write` matcher, asks before an edit of
    `~/.claude/settings.json` or a top-level task file.
    Added after a subagent's `tmux $S kill-server` (with `$S` empty) killed
    all 21 wb sessions on 2026-10-25; the script header has the full rule
    list and kill-switch.
  - a third `Bash` PreToolUse hook, `lease-hook.sh`, that sends an agent's
    `go test`, `pytest` or `make test` through `wb lease unit-tests`, so at
    most two test runs from all sessions run at once, each capped at 8G and
    30 minutes. It never blocks: it returns `updatedInput`, the same command
    wrapped as `wb.sh lease unit-tests --cmd-stdin` with the original text
    in a quoted heredoc, and adds `run_in_background` when no slot is free.
    Permission rules and the guard above still judge the call. Commands
    that only mention a test command (a commit message, a grep) and unclear
    ones (`ssh host 'go test'`) are left alone. Don't add a
    `Bash(wb lease *)` allow rule: it would approve any command behind the
    wrapper. Resources and match words come from `~/.config/wb/leases.conf`;
    see "Resource leases" in [`wb-guide.md`](../docs/wb-guide.md).
  - a `PostToolUse` hook, `skills/diagram/scripts/render-check-hook.sh`, that
    renders each diagram in an HTML page or SVG file a session writes (an
    `<svg>` holding a `<text>`, at most three per file, with the page's own
    `<style>` carried along) and hands the agent the PNG paths to read before
    it shows the page. Most diagrams are drawn outside `/diagram`, so the
    render check can't live only in that skill. It stays quiet when no
    renderer is installed.

  Merge both blocks into your real, untracked `~/.claude/settings.json` by
  hand — this file is reference only, never auto-merged.

---
title: "fix: permission fixes and the owner-routed gh router"
type: fix
status: active
date: 2026-12-17
task: dotfiles--permission-fixes
---

# Permission fixes and the owner-routed gh router

## Why

Fewer permission prompts without weakening the stops that protect Jet's data: 92% of prompts were guard asks. Agents should also stop choosing between `gh` and `pgh`: one command picks the GitHub token by the repo's owner.

## Sources (read these, don't re-derive)

All under `~/code/tasks/dossiers/`:

- Brief: `dotfiles--permission-fixes/brief.md` (scope, hard safety order, not-doing).
- Decisions for this task: `dotfiles--permission-fixes/decisions/` (13 files). Superseded ones are marked. These are the requirements; this plan only orders them.
- Round-1 decision: `dotfiles--coordinator/decisions/2026-12-17-0144-permission-prompts-round-1.md` (the 13 "Do" items).
- Evidence and exact fix shapes: `dotfiles--coordinator/research-2026-12-17/permission-sweep-eval.md` (section 2, "Changes for the proposals marked adopt with change", and section 3) and `permissions-hooks-removals.md` (P01-P09, H01-H19).
- Review-round gaps adopted: `dotfiles--permission-fixes/agreed-plan.md` plus the "Taking these fixes" list below.

## Constraints

- **Hard order (brief):** U1 before the router exists; the guard's asks on gh write verbs (U4) before the router lands; router pass-through tests before U19 removes fallbacks.
- **Commits in safety order, one per unit.** Jet cuts the branch into a PR stack after the build. The own-repo allow (U20) is the last commit so it can be reverted alone.
- **Public repo:** the pre-commit work-name denylist (`~/.config/dotfiles/denylist`) refuses the work org's name. Tests and committed files use a fake work owner (`workorg`). Never `--no-verify`.
- **Tests:** guard and hook tests under `scripts/.config/scripts/tmux/tests/`. Never `pytest -n auto`; shell tests run one at a time or via the repo's usual runner. Heavy runs take a lease (`wb lease`).
- **CLAUDE.md (~/.claude/CLAUDE.md) is Jet's.** Propose text in the task's Handoffs; never edit it.
- **Rebase:** the tooling-cuts task merges first and edits the same hooks.json files, claude-notify-hook.sh and the hook-plugin layout. Rebase on it when it lands; line numbers here will shift.

## Requirements

- R1 The `pgh pr merge` allow rule is gone before pgh is an executable.
- R2 `gh` is an owner-routing wrapper; `pgh` is a link to it; GH_TOKEN set means pure pass-through; gh's stdout, stderr and exit codes are kept byte for byte.
- R3 Owner resolution per decision "Router owner detection" (1612): -R/--repo any spelling, else `gh api repos/OWNER/...`, else GH_REPO, else cwd origin; case-insensitive; unreadable -> default token.
- R4 One owner file maps owner -> token source and marks own owners; guard and router read it through one shared function.
- R5 Missing/locked token: gh not run, secret-tool command printed, exit 4; keyring lookup under a short timeout; applies to both keyring tokens. Called as `pgh` with no owner found: personal token (today's pgh).
- R6 Guard asks on gh write verbs (pr merge/review/comment/close/reopen/edit/ready; issue create/comment/close/edit) for every owner not marked own, and for unknown owners.
- R7 Guard asks on `--no-verify` (commit and push), `git commit -n`, and `git -c core.hooksPath=...`; push `-n` (dry run) untouched.
- R8 Guard handles attached short-option values in wrappers (`sudo -ujet terraform apply` denies); header comment (~line 140) corrected.
- R9 The 13 round-1 "Do" items, with the narrowings in decision "Round-1 loosenings: ship all seven".
- R10 Six allow rules dropped; decide, haircut and weekly-review say `wb`.
- R11 Live settings.json and settings.recommended.json synced by merging (P08).
- R12 hookify uninstalled; MultiEdit dropped from matchers; tasks guard timeout 10; reply-log lock wait 2 s.
- R13 One prompt logger: PermissionRequest hook with the guard reason; old logger removed in the same commit.
- R14 Dead fallbacks removed: `_wb_gh_pr_list`'s "could not resolve" retry; lanes-check's `zsh -ic 'pgh'`.
- R15 Guard returns allow for R6's verbs when the owner is marked own and the command is one plain gh command (guard's own parse: one segment, nothing lifted from quotes/substitutions, empty prefix, no other rule flagged, repo flag/GH_REPO/GH_HOST literal).
- R16 Verified: does a hook allow skip the auto-mode classifier for an unapproved merge? If not, an `autoMode` settings entry trusts own owners.

## Units (commit order)

**U1 Delete the pgh-merge allow (R1).** Live change, no commit: remove `Bash(pgh pr merge:*)` from `~/code/dotfiles/.claude/settings.local.json` (untracked; delete the file if it holds nothing else). Record it in Built with `-` as sha.

**U2 Guard test harness can see "allow" (prereq for R15).** `tests/risky-command-guard.test.sh:36` maps empty output to `allow`. Return `none` for empty output; rename existing expectations from `allow` to `none`. No behaviour change.

**U3 Owner file and shared owner function (R3, R4).** Committed owner file (e.g. `scripts/.config/gh-router/owners`, stowed to `~/.config/gh-router/owners`), lines `<owner> <token-source> [own]`: `jetnoli-sportable keyring:personal own`, `JetNoLi keyring:jetnoli own`. Owners not listed use the default token, so the work org needs no line. One sourced bash function `gh_owner <argv...>` (reads env GH_REPO, cwd) prints the owner or nothing. Tests: every -R spelling (`-R o/r`, `-Ro/r`, `--repo o/r`, `--repo=o/r`, HOST/OWNER/REPO, URL), `gh api repos/O/r/...`, GH_REPO, origin in a worktree, case-insensitivity, unreadable value (`-R "$X"` as literal `$X`) -> empty.

**U4 Guard asks on gh write verbs for non-own owners (R6).** Uses U3's function with the payload cwd. Unknown owner asks. Tests: `gh pr merge` asks for `workorg`, for a third-party owner, for unknown; `pgh` spelling too; own owners get no decision yet (allow comes in U20). This is the brief's hard-order test.

**U5 Router (R2, R3, R5).** `gh` script in a dotfiles bin dir prepended to PATH in zsh/.zshrc after the other PATH edits (also consider .zshenv for `zsh -c`); `pgh` symlink. Finds itself by realpath and the real gh by skipping its own dir; `exec`s the real gh; prints nothing on the normal path. GH_TOKEN set: exec untouched. Delete `pgh()` at zsh/.zshrc:131. Tests (`tests/gh-router.test.sh`, stub gh on PATH recording argv and GH_TOKEN, stub secret-tool): byte-for-byte stdout/stderr and exit codes 0/1/2/4 (including output with no trailing newline and non-UTF-8 bytes); GH_TOKEN pass-through; each owner gets its token source; missing token -> exit 4, gh not run, message names `secret-tool store`; secret-tool hang -> times out; `pgh` with no owner -> personal; no recursion when the router dir appears twice on PATH; fresh `zsh -ic 'command -v gh'` resolves to the router.

**U6 wb.sh and lanes-check call the router by path (R2).** Both resolve the router relative to themselves (they're stowed beside it), not via PATH, because the tmux server's PATH predates the router. Keep the fallback for now (U19 removes it). Update lanes-check's default `gh_call` and its test.

**U7 --no-verify and hook-skip asks (R7).** Tests for each form; push `-n` stays silent.

**U8 sudo attached-value gap and header comment (R8).**

**U9-U17 Round-1 items (R9), one commit each,** shapes from permission-sweep-eval.md section 2-3:
- U9 deny-with-rewrite: `git ls-files ... | xargs git checkout --` -> "name the paths". Deny message states the named form is sanctioned.
- U10 deny-with-rewrite: markdown backticks in `--body "..."` / `zsh -ic` -> `--body-file` / `git commit -F` (long bodies from a file); `rm -r` of a never-assigned variable -> `"${S:?}/x"`.
- U11 psql: fix the function-argument misparse (`-Atc "$1"` read as db name), then allow `docker exec <c> psql` reads with no `-h`, `-f`, `<`, or write keyword anywhere in the command text.
- U12 `rm -r` scratch exemption: scratch var counts only if assigned unconditionally or in the same unbroken `&&` chain as the rm; no `~/snap/chromium` exemption.
- U13 `git branch -D` allowed when the name is literal, no worktree has it checked out, and `git branch -r --contains <tip>` prints something or tip is an ancestor of `origin/<default>`. `git checkout --` in a main checkout keeps asking.
- U14 kills: pid in the session's own cgroup (compare `/proc/<pid>/cgroup` to the guard's own), excluding the agent's claude process and its ancestors; `kill $p` with `p=$!` in the same command; `pkill -f` on a scratch path; `kill $(cat <pidfile>)` after a literal scratch `cd`.
- U15 `$( )`: arithmetic and prose not a command word; `"$(cat <<'EOF' ... EOF)"` argument heredocs accepted; body still checked.
- U16 `gcloud deploy <noun> list|describe` read-only only when `deploy` is the first positional and noun in {delivery-pipelines, targets, releases, rollouts, automations, job-runs}.
- U17 tasks guard (`tasks-git-hooks/pretooluse-guard.sh`) ignores heredoc bodies and quoted text, except a heredoc fed to a shell and quoted text after `-c`.

**U18 Settings and hooks (R10, R11, R12).** Drop the six allow rules in both settings files and `tests/settings-allow-rules.test.sh`; change decide, haircut, weekly-review skills to `wb`; MultiEdit out of both matchers in both files and guard headers; tasks guard `timeout: 10`; reply-log lock wait 4 -> 2 s (claude-reply-log.sh ~245); merge-sync: three tool denies into recommended, recommended's 8 allows + `additionalDirectories` + `ce-noslop: off` into live (live is not in the repo: edit it in place, keep a dated backup beside it); `claude plugin uninstall hookify` (live).

**U19 One prompt logger (R13).** PermissionRequest hook, log-only, writing tool, input summary and the guard reason to `~/.local/state/claude/permission-prompts.tsv`; delete `log_permission_prompt` from claude-notify-hook.sh and update `tests/claude-notify-hook.test.sh` in the same commit. Register it wherever the hook-plugin layout is after tooling-cuts (today: settings.json hooks block).

**U20 Remove dead fallbacks (R14).** `_wb_gh_pr_list` retry and lanes-check's `zsh -ic 'pgh'` path. Tests: wb pr status on a personal-owner fixture goes through the router.

**U21 Own-repo allow (R15, R16), last commit.** Guard emits its first `allow` for R6 verbs under R15's conditions. Tests (now meaningful after U2): allow for own owner single command; ask/none for each disqualifier (`&&`, `||`, `;`, pipe, backticks, `$( )`, `bash -c`, `env`/`timeout` prefix, `GH_REPO=workorg/x` prefix, `-R "$REPO"`, repeated `-R`); tasks guard ask still wins (hooks precedence deny > ask > allow). Then the R16 check, live: in a scratch own-owner test repo, does an agent's `gh pr merge` after a guard allow reach the classifier? Record the result as a decision; add the `autoMode` entry if needed.

## After the build

- Re-stow (`stow -t "$HOME" scripts zsh`, `stow --no-folding -t "$HOME" claude`) and run the full shell test suite under a lease.
- Handoffs (proposals for Jet, not edits): CLAUDE.md text retiring "use pgh for other owners"; carve-out for "Merge is Jet's" / "never post as Jet" in own-owner repos; the deny-with-rewrite exception to "never retry reworded"; steps to create the JetNoLi fine-grained token and store it with `secret-tool store --label='gh JetNoLi token' service gh account jetnoli`.
- Park: nightly backup of ~/code (no backup tool on the machine).
- Stage moves per the Fix track: build -> haircut -> review -> draft-pr; the stack is cut after review.

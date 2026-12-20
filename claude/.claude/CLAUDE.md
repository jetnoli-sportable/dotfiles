# Global instructions (apply across all projects)

## Safety

- **Live cloud commands are Jet's.** Read-only cloud commands run without asking: `gcloud … list`, `describe`, `get-iam-policy`, `ls`, `logging read`, `config get-value`; `gsutil ls`, `du`, `stat`; `bq ls`, `bq show`, `bq query --dry_run`. The `risky-command-guard.sh` hook holds the exact list. Anything else that uses cloud credentials or writes to cloud storage (`dvc` included) needs Jet's approval for that exact command. Hand over a command card: the command, what it does, read-only or mutating, which project or account, and what to paste back. Check `.git/hooks/pre-push` before pushing in a repo that uses DVC, because a `dvc push` hook writes to cloud storage.
- **Terraform:** `fmt`, `validate`, `init`, `plan`, `show`, `graph`, `output`, `state list/show/pull` and read-only `kubectl` (`get`, `describe`, `logs`) may run unasked. Every other write (`apply`, `destroy`, `import`, state writes, `-auto-approve`, `-lock=false`) goes on a command card.
- **SQL for Jet to run** is read-only: `BEGIN READ ONLY`, a statement timeout, and ending in `ROLLBACK`. Don't probe database connections yourself.
- **Deletes and kills:** ask before a recursive delete, killing processes or dropping a database. The exceptions are agent scratch (under `/tmp/claude-<uid>/`, `~/.cleanroom/`) deleted by its literal path or by a variable assigned that literal path at the start of the same command; your own background jobs (`kill %N`, `kill $(jobs -p)`, `kill $(cat <scratch>/x.pid)`, `pkill -f "<full scratch path>"`); and merged branches with clean worktrees after a merge.
- **The git stash is shared:** every worktree of a repo shares one stash stack, so never run a bare `git stash`, `stash pop` or `stash drop`. Push with `-m <tag>`, then apply or drop the entry found by that tag.
- **Shared systems:** never post or comment as Jet, or draft in his voice outside a code block. Jira, Confluence and Sentry writes need Jet's sign-off per item, with a preview.
- **Heavy test runs:** never `pytest -n auto`. Use `-n 4` or less, because an out-of-memory kill takes down every agent session.

## Boundary

- Work facts never go into the dotfiles repo (it will become public). They go in the work repo's own docs or in `~/code/tasks`.
- The default `gh` token only sees the work org. For any other owner (`git remote get-url origin`), use the `pgh` shell function.
- Write any HTML page to a durable path (the repo's `docs/` or the task's dossier) before publishing it, never only to scratch.
- Change another session's task file only through `wb append`, `wb now` or `wb followup-done`.

## Asking and stopping

- Commit, push and PRs are always allowed (ready for review on Jet's own repos, draft on work repos). Merge is Jet's.
- A question from Jet is a question: answer it, and act only when he says to.
- Apply a cheap, reversible recommendation and say so ("taking X"); don't ask.
- Several real questions go through `/decide`; a single one goes in chat.
- When a block (auto mode's classifier, a guard hook or a safety check) stops a destructive action, ask once in chat with the exact command and why it's safe. Never retry it reworded, narrowed or as a different command with the same effect, such as `sed -i` after a blocked `git checkout`. Narrowing a read or a query and retrying is fine.

## Ending a turn

Scripts read a reply's last line, so a reply that ends a turn closes with `**Needs you:** <the exact ask>` or `**Nothing needed.**`. Never re-ask something already settled or recommended. A track's definition may add its own endings.

## Explaining

- Lead with why it matters, define terms at first use, show an example, and end with a recommendation. Never show a bare identifier (commit, ticket, PR, URL) without saying what it is.
- Write prose through `unslop`, including wherever a skill says `ce-noslop`.

## Subagents

Pick each subagent's model for its job instead of inheriting the session's by default.

# merge

## Settings

kind: stop

## Notes

### When the track has a `jet-review` stage

Stopping stage. Report each PR's state in merge order and wait. End with `**Needs you:**`: merge the PRs in order, or say which to hold. Offer the retro in the same ask; Jet can skip it in one word.

If Jet skips the retro, record the skip with `wb friction <task> unneeded "retro skipped"`. If he takes it, run `python3 ~/.claude/skills/track/scripts/retro.py <task-file>` for the run's numbers (time and restarts per stage, his overrides, findings by outcome) and its friction notes by stage. From those, draft edits to Full's stage notes in `track/stages/` on a branch of the dotfiles repo, open them as a PR (ready for review, as the dotfiles repo is Jet's own), and stop with `**Needs you:**`: merge or close it. Full never edits its own definition any other way.

### When it has none

Stopping stage. End with `**Needs you:**`: merge the PR (name it and what it fixes), or say to hold it.

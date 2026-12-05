# wb-save entry examples

The entry shapes that `wb-save/SKILL.md` step 5 does not show. Each example
follows the format rules in step 5.

## The four required fields only

```
### 2026-07-11 18:42 — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...
```

## A run block after Next

The run block sits on its own fenced block after `**Next:**`, separated from
it by one blank line.

````
### 2026-07-11 18:42 — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...

```run
/ce-code-review --full --subagents
```
````

## The heredoc form

Pass the task file resolved in step 1, `Handoffs` as the heading, and the
whole block as one multi-line body on stdin:

```bash
wb append "$task_file" Handoffs <<EOF
### $(date '+%Y-%m-%d %H:%M') — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...
EOF
```

## A run block inside the heredoc

The run block is more literal lines in the same stdin body. The `wb append`
call does not change. Inside the unquoted heredoc, escape the fence backticks:

```bash
wb append "$task_file" Handoffs <<EOF
### $(date '+%Y-%m-%d %H:%M') — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...

\`\`\`run
/ce-code-review --full --subagents
\`\`\`
EOF
```

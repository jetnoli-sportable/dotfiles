#!/usr/bin/env bash
# Tests for risky-command-guard.sh — the Claude Code PreToolUse hook that
# denies or asks before commands that can take out the workbench (the
# 2026-10-25 `tmux $S kill-server` incident) or that Jet confirms every time.
#
# Plain-bash assertions against synthetic PreToolUse payloads on stdin, same
# convention as tasks-agent-hook.test.sh. Needs jq.
#
# Run: bash scripts/.config/scripts/tmux/tests/risky-command-guard.test.sh
# GUARD=/path/to/copy.sh runs the same cases against another copy of the hook
# (with lib-cmd-split.sh beside it, or a symlink to one that has it).
set -uo pipefail
# Run from a git hook, GIT_DIR and GIT_INDEX_FILE point at the outer repo,
# and `git init` below would re-init it (setting core.bare=true there).
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

GUARD="${GUARD:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/risky-command-guard.sh}"
FIXTURE_HOME="$(mktemp -d -t risky-guard-home.XXXXXX)"
trap 'rm -rf "$FIXTURE_HOME"' EXIT
git init -q -b feat/x "$FIXTURE_HOME/feat"

fail=0
# Claude Code runs the guard directly, so it's run the same way here: a lost
# exec bit or a bad shebang makes the real hook fail open, and must fail here.
[ -x "$GUARD" ] || { echo "FAIL - guard is not executable (Claude Code runs it directly): $GUARD"; fail=1; }
decide() { # <command> -> deny|ask|allow, none when silent, or hang when the guard doesn't finish
  local out
  # a hook that times out doesn't block, so a hang is a silent allow: bound it
  out="$(jq -n --arg c "$1" --arg d "${DECIDE_CWD:-}" \
    '{tool_name:"Bash", tool_input:{command:$c}} + (if $d == "" then {} else {cwd:$d} end)' \
    | HOME="$FIXTURE_HOME" XDG_STATE_HOME="$FIXTURE_HOME/.local/state" \
      CLAUDE_PROJECT_DIR="${DECIDE_PROJECT:-}" timeout 10 "$GUARD")"
  [ $? -eq 124 ] && { echo hang; return; }
  if [ -z "$out" ]; then echo none; else jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"; fi
}
expect() { # <expected> <command>
  local got; got="$(decide "$2")"
  if [ "$got" = "$1" ]; then
    echo "ok   - $1: $2"
  else
    echo "FAIL - expected $1, got $got: $2"; fail=1
  fi
}

# --- tmux ---------------------------------------------------------------
expect deny  'S=-L pt$$
tmux $S -f /dev/null new-session -d "bash run.sh"
tmux $S kill-server'
expect deny  'tmux kill-server'
expect deny  'sleep 1 && tmux kill-server'
expect deny  'env -u TMUX tmux kill-server'
expect deny  'tmux kill-session -a'
expect deny  'tmux kill-session -t x -a'
expect deny  'tmux kill-serv'
expect deny  'tmux "kill-server"'
expect ask   'tmux kill-session -t dotfiles--foo'
expect ask   'tmux kill-pane -t %12'
expect ask   'tmux kill-window -t x'
expect ask   'tmux killp -a'
expect none  'tmux -L "pt$$" -f /dev/null kill-server'
expect none  'tmux -S /tmp/x.sock kill-server'
expect none  'tmux -L wbtest kill-session -t a'
expect none  'tmux ls'

# --- text that only mentions a command ------------------------------------
expect none  "git commit -q -F - <<'EOF'
A test ran \`tmux \$S kill-server\` with \$S empty; kill -9 -1; rm -rf ~
EOF
git log -1"
expect none  "git commit -m 'line one
rm -rf ~ and kill -1 are bad'"
expect none  'git commit -m "guard (kill -1) and rm -rf ~
second line; pkill tmux"'
expect none  "git commit -m 'fix: truncate long titles'"
expect none  "gh pr create --body 'drops DROP TABLE handling'"
expect none  'echo "$(date) done"'
# the backstop asks on prose that names kill-server (accepted trade-off)
expect ask   'grep -n "tmux kill-server" notes.md'
expect ask   "git commit -m 'stop \`tmux \$S kill-server\`; never pkill tmux'"
expect ask   "msg='run \`tmux kill-server\` and rm -rf ~'; echo \"\$msg\""
expect none  'tmux kill-server -L x'
expect deny  'tmux kill-server # -L x'

# --- code handed to a shell (finding 1) -----------------------------------
expect deny  "bash -c 'tmux kill-server'"
expect deny  'bash -c "tmux kill-server"'
expect deny  'bash -c "cd /tmp && tmux $S kill-server"'
expect deny  "bash -lc 'tmux kill-server'"
expect deny  "sh -ec 'rm -rf ~/code'"
expect deny  "ssh box 'sudo reboot'"
expect deny  'ssh box "sudo reboot"'
expect deny  'ssh -p 22 box sudo reboot'
expect deny  'eval "tmux $S kill-server"'
expect deny  'eval tmux kill-server'
expect deny  'echo "x $(tmux kill-server)"'
expect none  "bash -c 'ls -la'"
expect none  "ssh host 'uptime'"
expect none  "eval 'echo hi'"
expect none  'bash -c "git commit -m '"'"'fix'"'"'"'

# --- traps, loops, conditionals, groups (finding 2) -----------------------
expect deny  "trap 'tmux \$S kill-server' EXIT"
expect deny  'trap "tmux $S kill-server" EXIT'
expect deny  'for p in 1 2; do tmux $S kill-server; done'
expect deny  'if true; then tmux kill-server; fi'
expect deny  '{ rm -rf ~/code; }'
expect deny  '! tmux kill-server'
expect deny  'f() { tmux kill-server; }'
expect none  "trap 'rm -f \"\$tmp\"' EXIT"

# --- heredocs and herestrings (finding 3) ---------------------------------
expect deny  "bash <<'EOF'
tmux kill-server
EOF"
expect deny  "cat <<'EOF' | bash
tmux kill-server
EOF"
expect deny  "cat <<< word
tmux kill-server"
expect deny  "cat > notes <<EOF
fine
EOF
tmux kill-server"
expect none  "cat > notes <<'EOF'
tmux kill-server
EOF"
expect ask   "psql <<'SQL'
DROP TABLE sessions;
SQL"

# --- line continuations (finding 6) ---------------------------------------
expect deny  'tmux $S \
kill-server'
expect deny  'rm -rf \
~/code'

# --- wrappers, xargs, find (finding 7) ------------------------------------
expect deny  'sudo reboot'
expect deny  'sudo -u root reboot'
expect deny  'sudo -ujet terraform apply'
expect deny  'sudo -iujet terraform apply'
expect deny  'doas -ujet terraform destroy'
expect deny  'timeout -k5 60 terraform apply'
expect deny  'sudo -n rm -rf ~/code'
expect deny  'nice -n 19 rm -rf ~/code'
expect deny  'timeout 30 tmux kill-server'
expect deny  'timeout -k 5 30 tmux kill-server'
expect deny  'timeout --foreground 30 tmux kill-server'
expect ask   'pgrep -f fzf | xargs kill -9'
expect ask   'xargs -I {} rm -rf {}'
expect ask   'find . -name node_modules -type d -exec rm -rf {} +'
expect ask   'find /tmp/x -mindepth 1 -delete'
expect deny  'find . -exec tmux kill-server \;'
expect none  'find . -name "*.sh" -exec shellcheck {} +'
expect none  'xargs -n1 echo'

# --- process kills (finding 8) --------------------------------------------
expect deny  'pkill tmux'
expect deny  'pkill -f claude'
expect deny  "pkill -f 'tmux'"
expect deny  "killall 'claude'"
expect deny  'killall zsh'
expect deny  'pkill -u jetnoli'
expect deny  'kill -9 -1'
expect deny  'kill -- -1'
expect deny  'kill -s HUP -1'
expect ask   'kill -1 "$pid"'
expect ask   'kill -1 $(pgrep foo)'
expect ask   'kill 12345'
expect ask   'pkill -f my-dev-server'
expect none  'kill -l'

# --- rm -r (finding 5) ----------------------------------------------------
expect deny  'rm -rf ~'
expect deny  'rm -rf "$HOME"'
expect deny  'rm -rf $HOME/code'
expect deny  'rm -rf ~/code/tasks/'
expect deny  'rm -rf /'
expect deny  "rm -rf '/'"
expect deny  'rm -rf /*'
expect deny  'rm --recursive ~'
expect deny  'cd /tmp && rm -fr ~/.claude'
expect deny  'rm -rf "$tmpdir"'
expect ask   "rm -rf 'build'"
expect ask   "rm -rf 'build dir'"
expect ask   'rm -r build'
expect none  'rm notes.txt'
expect none  'rm -f a.log b.log'
expect deny  'rm -rf /tmp/tmux-1000'
expect deny  'rm -rf /tmp/*'
expect deny  'rm -rf /tmp/'

# --- rm -r of agent scratch (asked too often: 13 of 16 asks in 2h, 2026-10-25)
expect none  'rm -rf ~/.cleanroom/wb-resume-baseline ~/.cleanroom/wb-resume-mutation'
expect none  'rm -rf "$HOME/.cleanroom/decision-propagation-oldsweep" && echo cleaned'
expect none  'rm -rf -- /tmp/compound-engineering-1000/ce-code-review/20261025-172822-7ccdd92c /tmp/claude-1000/sessionend-probe'
# a variable assigned a literal scratch path earlier in the same command
# (Jet, 2026-12-03); the cases that still ask are in the 2026-12-03 section
expect none  'S=/tmp/claude-1000/-home-x/abc/scratchpad; rm -rf $S/basedev; mkdir $S/basedev'
expect none  'cd /x; S=/tmp/claude-1000/-home-x/abc/scratchpad/regress; rm -rf "$S"; mkdir -p "$S/share"'
expect none  'd=/tmp/compound-engineering-1000/ce-code-review/r1; ls "$d" && rm -rf -- "$d" && echo deleted'
expect none  'C=~/.cleanroom/x; rm -rf "${C}"'
expect ask   'rm -rf ~/.cleanroom'
expect ask   'rm -rf ~/.cleanroom/*'
expect ask   'rm -rf /tmp/claude-1000'
expect ask   'rm -rf /tmp/claude-1000/*'
expect ask   'rm -rf /tmp/claude-1000/../tmux-1000'
expect ask   'rm -rf /tmp/claude-1000/x ~/notes'
expect ask   'rm -rf /tmp/foo'
expect ask   'd=$(mktemp -d); echo x > $d/f; rm -r $d'
expect ask   'rm -rf "$S"; S=/tmp/claude-1000/x'
expect ask   'S=/tmp/claude-1000/x; S=$HOME; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; for i in 1 2; do rm -rf "$S"; S=~; done'
expect ask   'S=/tmp/claude-1000/x; source wb.sh; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; . ./env.sh; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; read S; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; S+=/../..; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; : "${S:=~}"; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x rm -rf "$S"'
expect ask   'S=$D/x; rm -rf "$S"'
expect ask   'S=$S/x; rm -rf "$S"'
expect ask   'for S in /tmp/claude-1000/x ~; do rm -rf "$S"; done'
# second review: forms that reshape or add targets after the guard reads the text
expect ask   'S=/tmp/claude-1000/x; rm -rf "${S%/*}"'
expect ask   'S=/tmp/claude-1000/x; rm -rf "${S%%/claude*}"'
expect ask   'S=/tmp/claude-1000/x; rm -rf "${S:0:4}"'
expect ask   'S=/tmp/claude-1000/x; rm -rf "${S##*/}"'
expect ask   'S=/tmp/claude-1000/x; rm -rf "${#S}"'
expect ask   'D="/tmp/claude-1000/x $HOME"; rm -rf $D'
expect ask   "D='/tmp/claude-1000/x /'; rm -rf \${D}"
expect ask   'rm -rf "/tmp/claude-1000/a b"'
expect ask   'S=/tmp/claude-1000/x; if source wb.sh; then rm -rf "$S"; fi'
expect ask   'S=/tmp/claude-1000/x; { . ./env.sh; }; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; command source wb.sh; rm -rf "$S"'
expect ask   'rm -rf /tmp/claude-1000/x $(cat paths.txt)'
expect ask   'rm -rf /tmp/claude-1000/x `pwd`'
expect ask   'rm -rf "/tmp/claude-1000/x/$(echo ../../../home/jetnoli)"'
expect ask   'n=$(ls ~/.cleanroom); rm -rf ~/.cleanroom/x/$n'
expect ask   'echo ~/code | xargs rm -rf /tmp/claude-1000/x'
expect ask   'ls | xargs -0 rm -rf /tmp/claude-1000/x'
expect ask   'rm -rf /tmp/claude-1000/{x,}'
expect ask   'rm -rf /tmp/claude-1000/./*'
expect ask   'rm -rf ~/.cleanroom/./*'
expect ask   'rm -rf /tmp/compound-engineering-1000/*'
expect none  'S=/tmp/claude-1000/x; rm -rf "${S}/build"'
expect none  'rm -rf /tmp/claude-1000/x/{a,b}'
# third round: literal paths only, symlinks resolved, mv-then-rm, /cleanroom, /tmp/tmux-*
expect none  'rm -rf "$HOME/.cleanroom/x"'
expect none  'rm -rf ${HOME}/.cleanroom/x/build'
expect ask   'HOME=/x; rm -rf $HOME/.cleanroom/y'
expect ask   'source env.sh; rm -rf $HOME/.cleanroom/y'
expect ask   'S=/tmp/claude-1000/x; if [ -n "$X" ]; then S=~/code; fi; rm -rf "$S"'
expect ask   '( S=/tmp/claude-1000/x ); rm -rf "$S"/*'
expect ask   'mv build /tmp/claude-1000/old && rm -rf /tmp/claude-1000/old'
expect ask   'mv -t ~/.cleanroom/ build; rm -rf ~/.cleanroom/build'
expect none  'mv /tmp/claude-1000/a/out ./out; rm -rf /tmp/claude-1000/a'
expect ask   'rm -rf /cleanroom/x'
expect ask   'rm -rf /tmp/tmux-test-shim'
expect ask   'rm -rf /tmp/tmux-1000/pt123'
expect deny  'rm -rf /tmp/tmux-1000'
expect deny  'rm -rf /tmp/tmux-1000/*'
mkdir -p "$FIXTURE_HOME/.cleanroom/x" "$FIXTURE_HOME/real-logs"
ln -s "$FIXTURE_HOME/real-logs" "$FIXTURE_HOME/.cleanroom/x/logs"
expect ask   'rm -rf ~/.cleanroom/x/logs/*'
expect ask   'rm -rf ~/.cleanroom/x/logs/old'
expect none  'rm -rf ~/.cleanroom/x/build' 

# --- machine / data / cloud ---------------------------------------------
expect deny  'reboot'
expect deny  'systemctl poweroff'
expect deny  'dd if=img of=/dev/sda bs=4M'
expect deny  'mkfs.ext4 /dev/sdb1'
expect none  'dd if=/dev/zero of=img bs=1M count=1'
expect ask   'systemctl --user stop wb-agent-x.scope'
expect ask   'systemctl --user restart foo'
expect ask   'psql -c "DROP TABLE sessions"'
expect ask   'psql -c "TRUNCATE sessions"'
expect ask   'kubectl delete pod x'
expect none  'kubectl get pods'
# kubectl writes ask; reads pass (CLAUDE.md's read-only exception, 2026-11-08)
expect ask   'kubectl apply -f deploy.yaml'
expect ask   'kubectl -n prod patch deploy x -p "{}"'
expect ask   'kubectl --context prod scale deploy x --replicas=0'
expect ask   'kubectl edit configmap x'
expect ask   'kubectl exec -it pod-x -- sh'
expect ask   'kubectl rollout restart deploy/x'
expect none  'kubectl rollout status deploy/x'
expect none  'kubectl -n prod describe pod x'
expect none  'kubectl logs -f pod-x'
expect none  'kubectl get pod apply'
expect none  'truncate -s 0 app.log'
expect none  'systemctl --user status foo'

# --- terraform / tofu: the agent never applies, Jet does ------------------
expect deny  'terraform apply'
expect deny  'terraform apply tfplan'
expect deny  'terraform apply -auto-approve'
expect deny  'terraform destroy'
expect deny  'tofu apply'
expect deny  'tofu destroy -target=module.x'
expect deny  'terraform import google_storage_bucket.b my-bucket'
expect deny  'terraform taint null_resource.x'
expect deny  'terraform untaint null_resource.x'
expect deny  'terraform force-unlock 1234-abcd'
expect deny  'terraform refresh'
expect deny  'terraform state rm module.x'
expect deny  'terraform state mv a.b a.c'
expect deny  'terraform state push terraform.tfstate'
expect deny  'terraform state replace-provider hashicorp/google registry.example/google'
expect deny  'terraform state -lock-timeout=5s rm x'
expect deny  'terraform -chdir=infra apply'
expect deny  'terraform -chdir infra destroy'
expect deny  'terraform plan -lock=false'
expect deny  'terraform plan --lock=false'
expect deny  'terraform init -lock=0'
expect deny  'terraform plan -auto-approve'
expect deny  '/usr/local/bin/terraform apply'
expect deny  'env TF_LOG=debug terraform apply'
expect deny  'timeout 600 terraform apply'
expect deny  'cd infra && terraform apply'
expect deny  "bash -c 'terraform destroy'"
expect deny  'echo "$(terraform apply -auto-approve)"'
expect ask   'terraform test'
expect ask   'tofu test -filter=tests/main.tftest.hcl'
expect none  'terraform fmt -recursive'
expect none  'terraform validate'
expect none  'terraform init -upgrade'
expect none  'terraform plan -out=tfplan'
expect none  'terraform plan -lock=true'
expect none  'terraform -chdir=infra plan'
expect none  'terraform show -json tfplan'
expect none  'terraform graph'
expect none  'terraform state list'
expect none  'terraform state show module.x'
expect none  'terraform state pull'
expect none  'terraform output -json'
expect none  'terraform version'
expect none  'terraform plan -target=module.apply_jobs'
expect none  'grep -rn "terraform apply" docs/'
expect none  "git commit -m 'never run terraform apply from an agent'"

# --- gcloud / gsutil / bq: reads on the list pass, everything else asks ----
expect ask   'gcloud run jobs delete pp-job --region europe-west2'
expect none  'gcloud projects list'
expect none  'gcloud run jobs describe pp-job --region europe-west2 --format json'
expect none  'gcloud config get-value project'
expect none  'gcloud --project p logging read "severity>=ERROR" --limit 20'
expect none  'gcloud deploy releases list --delivery-pipeline=p --region=europe-west2'
expect none  'gcloud deploy targets describe staging --region r'
expect none  'gcloud --project p deploy delivery-pipelines list'
expect none  'gcloud deploy rollouts list --release=r1 --delivery-pipeline=p'
expect none  'gcloud deploy job-runs describe j1 --rollout=x'
expect none  'gcloud deploy automations list --delivery-pipeline=p'
expect ask   'gcloud run deploy list --image=gcr.io/p/i'
expect ask   'gcloud deploy releases create r1 --delivery-pipeline=p'
expect ask   'gcloud deploy releases promote --release=r1'
expect ask   'gcloud deploy apply --file=x.yaml'
expect ask   'gcloud deploy services list'
expect ask   'gcloud deploy rollouts describe delete'
expect ask   'gcloud compute instances delete describe'
expect none  'gcloud projects get-iam-policy p'
expect ask   'gcloud --version'
expect ask   'gcloud compute instances delete list'
expect ask   'gcloud config set project p'
expect ask   'gcloud secrets versions access latest --secret s'
expect ask   'gcloud auth print-access-token'
expect ask   'gcloud run jobs execute pp-job'
expect ask   'gsutil rm gs://b/x'
expect none  'gsutil ls gs://b'
expect none  'gsutil -m du -s gs://b'
expect ask   'gsutil cp gs://b/x .'
expect ask   'bq rm -f proj:ds.table'
expect none  'bq ls'
expect none  'bq --project_id=p show ds.table'
expect ask   'bq query --use_legacy_sql=false "SELECT 1"'
expect none  'bq query --dry_run --use_legacy_sql=false "SELECT 1"'
expect none  '/usr/lib/google-cloud-sdk/bin/gcloud auth list'
expect ask   'gcloud run jobs describe $(cat name)'
expect ask   'curl -H "Authorization: Bearer $(gcloud auth print-access-token)" https://example.com/v1/x'
expect ask   'TOKEN=$(gcloud auth print-access-token); curl -H "Authorization: Bearer $TOKEN" https://x'
expect ask   'curl -H "Authorization: Bearer `gcloud auth print-access-token`" https://x'
expect none  'env CLOUDSDK_CORE_PROJECT=p gcloud compute instances list'
expect none  'timeout 30 gcloud storage ls'
expect ask   "bash -c 'gcloud projects delete p'"
expect none  'gcloud projects list | head'
expect ask   'sudo -u svc gsutil rm gs://b/x'
expect none  'command -v gcloud'
expect none  'which gcloud bq gsutil'
expect none  'grep -rn gcloud scripts/'
expect none  "git commit -m 'document the gcloud auth print-access-token rule'"
expect none  'echo "run: gcloud projects delete p"'

# --- forms the code review (2026-11-06) found slipping past -------------
# --- $( ) before the verb splits the terraform command (adversarial, P1)
expect deny  'terraform -chdir="$(git rev-parse --show-toplevel)/infra" apply'
expect deny  'terraform -chdir=$(pwd)/infra destroy'
expect deny  'terraform plan -var "sha=$(git rev-parse HEAD)" -lock=false'
expect deny  '$(which terraform) apply'
expect ask   'kubectl --context=$(kubectl config current-context) delete pod x'
# --- unquoted heredoc bodies run $( ) and backticks (correctness, security, adversarial)
expect ask   'cat > .env <<EOF
TOKEN=$(gcloud auth print-access-token)
EOF'
expect ask   'cat > t <<EOF
`gcloud auth print-access-token`
EOF'
expect deny  'cat > out.txt <<EOF
$(terraform apply -auto-approve)
EOF'
expect deny  'git commit -F - <<EOF
run `terraform apply` after merge
EOF'
expect none  'cat > notes <<'\''EOF'\''
$(gcloud projects delete p)
EOF'
# --- backslash before the command word (pre-existing parser gap)
expect ask   '\gcloud projects delete p'
expect deny  '\terraform apply'
# --- terraform verbs and flags not on the deny list
expect deny  'terraform workspace delete -force staging'
expect deny  'terraform -chdir=infra workspace delete old'
expect none  'terraform workspace select prod'
expect ask   'terraform init -migrate-state -force-copy'
expect deny  'terraform state push -force x.tfstate'
expect none  'terraform apply -help'
expect deny  'TF_CLI_ARGS_plan=-lock=false terraform plan'
# --- wrappers that run their argument as a command
expect ask   'env -S '\''gcloud projects delete p'\'''
expect deny  'env -S "terraform apply"'
expect ask   'echo '\''gcloud projects delete p'\'' | bash'
expect deny  'bash <<< '\''terraform apply'\'''
expect ask   'script -qc '\''gcloud projects delete p'\'' /dev/null'
expect ask   'direnv exec . gcloud projects delete p'
expect deny  'direnv exec . terraform apply'
expect deny  'flock /tmp/tf.lock terraform apply'
expect deny  'systemd-run --user --scope terraform apply'
expect deny  'nix-shell --run "terraform apply"'
expect deny  'parallel terraform -chdir={} apply ::: a b'
expect deny  'terragrunt apply'
expect deny  'docker run --rm -v "$PWD":/w -w /w hashicorp/terraform:1.9 apply'
expect ask   'cat <(gcloud projects delete p)'
expect ask   'g"cloud" projects delete p'
expect deny  'terraform '\''apply'\'''
# --- the new `command -v` lookup shortcut must stay narrow (testing)
expect ask   'command -v gcloud && gcloud projects delete p'
expect ask   'command gcloud projects delete p'
expect ask   'command -p gcloud projects delete p'
# --- a substitution as the command word: the guard can't see what runs
expect ask   '$(cat cmd.txt) --now'
expect none  'while (( $(date +%s) < end )); do sleep 1; done'
expect none  'if (( $(git rev-list --count HEAD) > 3 )); then echo many; fi'
expect none  'echo $(( $(date +%s) - t0 ))'
expect none  'n=$(( $(wc -l < f) + 1 )); echo $n'
expect none  'for ((i=0; i<3; i++)); do echo $i; done'
expect ask   'while (( $(gcloud projects delete p | wc -l) < 3 )); do sleep 1; done'
expect ask   'echo $(( $(rm -rf build; echo 1) + 1 ))'
expect ask   '(( 1 )) && $(cat cmd.txt) --now'
# `((` whose parentheses don't close as an adjacent `))` is subshells
expect deny  '((cd ~ && rm -rf ~/code); (echo b))'
expect deny  'echo $((cd ~; rm -rf ~/code) )'
expect none  'git commit -m "$(cat <<'\''EOF'\''
fix: don'\''t ask (when) it'\''s fine
- rm -rf scratch; pkill tmux is mentioned
EOF
)"'
expect none  'gh pr create --title x --body "$(cat <<'\''EOF'\''
Steps:
1) run it
2) terraform apply is what Jet runs
EOF
)" && echo done'
expect none  'gh pr create --title x --body "$(cat <<"EOF"
1) gcloud projects delete p is what we avoid
EOF
)"'
expect deny  'gh pr create --title x --body "$(cat <<'\''EOF'\''
1) text
EOF
)" && tmux kill-server'
expect ask   'gh pr create --title x --body "$(cat <<EOF
built $(gcloud projects delete p)
EOF
)"'
# <<- strips leading tabs from the terminator, <<'EOF' doesn't; <<\EOF quotes
expect none  $'gh pr create --title x --body "$(cat <<-\'EOF\'\n\t1) terraform apply is text\n\tEOF\n)"'
expect deny  $'gh pr create --title x --body "$(cat <<\'EOF\'\n\tterraform apply\n\tEOF\n)"'
expect deny  $'gh pr create --title x --body "$(cat <<-\'EOF\'\n\tterraform apply\n  EOF\n)"'
expect deny  $'gh pr create --title x --body "$(cat <<-\'EOF\'\n\t1) text\n\tEOF\n)" && tmux kill-server'
expect none  $'gh pr create --title x --body "$(cat <<\\EOF\n1) terraform apply is text\nEOF\n)"'
expect deny  $'gh pr create --title x --body "$(cat <<\\EOF\n1) text\nEOF\n)" && tmux kill-server'
expect deny  'export TF_CLI_ARGS="-auto-approve"'

# --- everyday commands that must stay allowed after those fixes ------------
expect none  'gh pr create --title x --body "$(cat <<'\''EOF'\''
## Summary
Runs `wb reviewed` after review.
EOF
)"'
expect none  'git commit -m "$(cat <<'\''EOF'\''
fix(guard): keep $( ) commands whole
EOF
)"'
expect none  'cd "$(git rev-parse --show-toplevel)" && ls'
expect none  'for f in $(ls *.md); do wc -l "$f"; done'
expect none  'echo "built at $(date +%s)"'
expect none  'x=$((1 + 2)); echo $x'
expect none  'cat > notes.md <<EOF
run by `whoami` on $(hostname)
EOF'
expect none  'terraform plan -out=tfplan && terraform show tfplan'
expect none  'make -C infra plan'
expect none  'docker run --rm alpine echo hi'
expect none  '"$(git rev-parse --show-toplevel)/scripts/x.sh" --help'
expect none  '$(npm bin)/eslint .'
expect none  '$(command -v python3) script.py'
expect none  'ls "$(dirname "$f")"'
expect none  'printf '\''%s\n'\'' a b | sh -c '\''cat'\'''
expect none  'echo hello | bash -c '\''read x; echo $x'\'''
expect none  'rm -rf /tmp/claude-1000/foo'
expect none  'terraform -chdir="$(git rev-parse --show-toplevel)/infra" plan'
expect none  'VAR=$(jq -r .x f.json) node app.js'
expect none  'diff <(sort a) <(sort b)'

# --- forms the review of the fix commit (2026-11-08) found -----------------
# --- a $( ) that prints nothing leaves its parent as the rm target (P1 regression)
expect deny  'rm -rf ~/code/$(ls ~/code | grep old-thing)'
expect deny  'rm -rf ~/$(echo)'
expect deny  'rm -rf "$HOME/$(printf x)"'
expect deny  'rm -rf /$(echo)'
expect deny  'rm -rf ~/code/$(echo)/*'
expect deny  'rm -rf ~/code/`echo`'
expect ask   'rm -rf "$(git rev-parse --show-toplevel)/build"'
expect ask   'rm -rf $(mktemp -d)'
expect ask   'rm -rf ~/code/x-$(date +%s)'
# --- force-push to a branch known only when it runs (regression)
expect ask   'git push --force-with-lease origin $(git branch --show-current)'
expect ask   'git push --force-with-lease origin "$(git branch --show-current)"'
expect ask   'git push -f origin $BRANCH'
expect ask   'git push -f origin HEAD'
expect none  'git push --force-with-lease origin HEAD:feat/x'
DECIDE_CWD="$FIXTURE_HOME/feat"
expect none  'git push origin HEAD'
unset DECIDE_CWD
# --- a docker option value is not the image
expect deny  'docker run --rm --name terraform -v "$PWD":/w -w /w hashicorp/terraform:1.9 state rm aws_s3_bucket.x'
expect deny  'docker run --rm -v "$PWD":/terraform -w /terraform hashicorp/terraform:1.9 state rm aws_s3_bucket.x'
expect deny  'docker run --rm -v "$PWD":/src -w /src/terraform hashicorp/terraform:1.9 apply'
expect deny  'docker run -it --rm -e TF_LOG=debug hashicorp/terraform import a.b c'
expect deny  'docker container run -p8080:80 --rm hashicorp/terraform apply'
expect deny  'podman run --rm hashicorp/terraform:1.9 apply'
expect deny  'docker run --rm opentofu/opentofu:1.8 apply'
expect ask   'docker run --rm gcr.io/google.com/cloudsdktool/cloud-sdk:slim gcloud projects delete p'
expect none  'docker run --rm --name terraform alpine echo hi'
expect none  'docker run --rm -v "$PWD":/w -w /w hashicorp/terraform:1.9 plan'
# --- eval of $( ) keeps asking; env $( ) only sets variables (Jet, 2026-11-08)
expect ask   'eval "$(ssh-agent -s)"'
expect none  'env $(cat .env | xargs) node app.js'
expect ask   'env $(cat .env | xargs) gcloud projects delete p'
# --- quoted code for runuser -c and parallel
expect deny  "runuser -l jet -c 'terraform apply'"
expect deny  "parallel 'terraform -chdir={} apply' ::: a b"
expect ask   "parallel 'gcloud projects delete {}' ::: p1 p2"
expect none  "parallel 'wc -l {}' ::: a b"
# --- text piped to a shell, with flags or redirects after it, or unquoted
expect deny  "echo 'terraform apply' | bash -s"
expect deny  "echo 'terraform apply' | bash -x"
expect deny  "echo 'terraform apply' | bash 2>&1 | tee run.log"
expect deny  "printf '%s\n' 'terraform apply' | bash"
expect ask   "printf '%s\n' 'gcloud projects delete p' | bash"
expect deny  'echo terraform apply -auto-approve | bash'
expect ask   'echo -n gcloud projects delete p | sh'
expect none  "echo 'terraform apply' | grep apply"
expect none  'echo terraform apply | tee note.txt'
expect none  "echo 'terraform apply' | bash -c 'cat'"
# --- a stray quote in an unquoted heredoc's backtick span (regression)
expect deny  'cat > notes.md <<EOF
Use `it'\''s` here
EOF
terraform apply'
# --- wrappers and lifts the fix commit added, untested until now
expect deny  'taskset 0x1 terraform apply'
expect deny  'taskset -c 0-3 terraform apply'
expect deny  'runuser -u svc terraform apply'
expect deny  'unbuffer terraform apply'
expect deny  'chronic terraform apply'
expect ask   "flock /tmp/l -c 'gcloud projects delete p'"
expect ask   "sg grp -c 'gcloud projects delete p'"
expect deny  'terragrunt run-all apply'
expect deny  'terragrunt run -- apply'
expect none  'terragrunt run-all plan'
expect ask   'terraform init -migrate-state'
expect ask   'terraform init -force-copy'
expect none  'terraform -version'
expect deny  'terra\
form apply'
expect deny  'echo $(echo $(echo $(terraform apply)))'
expect deny  '`terraform apply`'
expect none  'cat > f <<EOF
\$(gcloud x)
EOF'

# --- force pushes (finding 9) ---------------------------------------------
expect ask   'git push --force origin development'
expect ask   'git push -f origin main'
expect ask   'git push -fu origin main'
expect ask   'git push origin +main'
expect ask   "git push --force origin 'main'"
expect ask   'git push --force origin HEAD:development'
expect ask   'git push -f'
expect ask   'git push --force origin'
expect none  'git push --force-with-lease origin feat/x'
expect ask   'git push origin main'
expect ask   'git push origin development'
expect ask   'git push origin master'
expect ask   'git push -u origin main'
expect ask   'git push origin HEAD:main'
expect ask   'git push origin feat/x:development'
expect ask   'git push --force-with-lease origin main'
expect ask   'git push --force origin feat/x'
expect ask   'git push -f origin feat/x'
expect ask   'git push -fu origin feat/x'
expect ask   'git push origin feat/x --force'
expect ask   'git push origin +feat/x'
expect ask   'git push origin feat/x -f'
expect none  'git push --force-with-lease=feat/x:abc origin feat/x'
# a push that names no destination, or HEAD, goes to the current branch
for b in main development master dev; do
  git init -q -b "$b" "$FIXTURE_HOME/$b"
  DECIDE_CWD="$FIXTURE_HOME/$b"
  expect ask   'git push'
  expect ask   'git push origin'
  expect ask   'git push origin HEAD'
  expect ask   'git push -u origin HEAD'
  expect none  'git push origin feat/x'
done
DECIDE_CWD="$FIXTURE_HOME/feat"
expect none  'git push'
expect none  'git push origin HEAD'
DECIDE_CWD="$FIXTURE_HOME/no-such-dir"
expect none  'git push origin HEAD'
# a lease push to the current branch passes when it reads as a feature branch
expect ask   'git push --force-with-lease'
DECIDE_CWD="$FIXTURE_HOME/feat"
expect none  'git push --force-with-lease'
expect none  'git push --force-with-lease origin HEAD'
# every branch, or a glob, includes the default branches
expect ask   'git push --mirror origin'
expect ask   'git push --all origin'
expect ask   'git push --branches origin'
expect ask   "git push origin 'refs/heads/*:refs/heads/*'"
# a destination only known when it runs, force or not
expect ask   'git push origin "$B"'
expect ask   'git push origin "$(git branch --show-current)"'
# the repo the push runs in: -C's directory, else unknown after a cd
expect ask   "git -C $FIXTURE_HOME/main push"
expect ask   "git -C $FIXTURE_HOME/development push origin HEAD"
expect none  "git -C $FIXTURE_HOME/feat push"
expect ask   "cd $FIXTURE_HOME/main && git push"
expect ask   'git -C "$D" push'
expect ask   'git --git-dir=/x/.git push'
# a pre-push hook that runs dvc push writes to cloud storage
git init -q -b feat/y "$FIXTURE_HOME/dvc"
printf '#!/bin/sh\nexec dvc git-hook pre-push "$@"\n' >"$FIXTURE_HOME/dvc/.git/hooks/pre-push"
DECIDE_CWD="$FIXTURE_HOME/dvc"
expect ask   'git push origin feat/y'
expect ask   'git push'
unset DECIDE_CWD
expect ask   "git -C $FIXTURE_HOME/dvc push origin feat/y"
expect none  'git push --force-with-lease origin feat/x'
expect none  'git push origin feat/x'
expect none  'git push -u origin feat/x'
expect none  'git status'

# --- rung 2: the gaps the 2026-11-08 review left open ----------------------
# Each row was a GAP in review-2026-11-08-probe-results.tsv (dossier of
# dotfiles--infra-guardrails). Where this file's expectation differs from the
# probe's, the comment says whose ruling changed it.
# a heredoc fed to a shell behind a wrapper the old owner check didn't know
expect deny  "timeout 600 bash <<'EOF'
terraform apply
EOF"
expect deny  "sudo -u jet bash <<'EOF'
terraform apply
EOF"
expect deny  "\\bash <<'EOF'
terraform apply
EOF"
expect ask   "direnv exec . bash <<'EOF'
gcloud projects delete p
EOF"
expect ask   "flock /tmp/l bash <<'EOF'
gcloud projects delete p
EOF"
expect none  "timeout 600 cat <<'EOF'
terraform apply
EOF"
# a wrapper's long option with a separate value
expect deny  'systemd-run --user --scope --unit tf terraform apply'
expect deny  'flock --timeout 30 /tmp/tf.lock terraform apply'
expect deny  'parallel --jobs 4 terraform -chdir={} apply ::: a b'
expect none  'parallel --jobs 4 wc -l ::: a b'
# ::: starts parallel's arguments: a -h there is not terraform's -help
expect deny  'parallel terraform -chdir={} apply ::: infra -h'
# a terraform verb only known when it runs asks (ruling 2026-11-21: the probes
# said deny, but the guard can't know the verb; an ask still reaches Jet)
expect ask   'for v in init apply; do terraform $v; done'
expect ask   'terraform $(echo apply)'
expect ask   'terraform state $(echo rm) aws_instance.x'
expect none  'terraform -chdir="$(pwd)" plan'
# terragrunt global options with a value, and the old *-all names
expect deny  'terragrunt --log-level debug apply'
expect deny  'terragrunt run --all --log-level debug -- apply'
expect deny  'terragrunt apply-all'
expect deny  'terragrunt destroy-all'
expect none  'terragrunt --log-level debug plan'
# text handed to tmux to run
expect deny  "tmux new-window -d 'terraform apply'"
expect ask   "tmux run-shell 'gcloud projects delete p'"
expect deny  "tmux send-keys -t x 'terraform apply' Enter"
expect deny  'tmux new-window -d terraform apply'
expect none  "tmux new-window -d 'htop'"
expect deny  "tmux run-shell 'wb continue release my-task'"
expect deny  'tmux run-shell -b "~/.config/scripts/tmux/wb.sh continue release --pane %3"'
expect deny  "tmux send-keys -t %3 'wb continue release my-task' Enter"
expect deny  "tmux new-window 'wb set my-task stage build'"
expect deny  "tmux run-shell 'bash -c \"wbc_release x\"'"
expect deny  "tmux -L private run-shell 'wb continue release x'"
expect deny  "tmux run-shell 'cd /x && wb continue release t'"
expect deny  "tmux run-shell 'bash ~/.config/scripts/tmux/wb-continue-hook.sh release my-task'"
expect deny  "tmux run-shell 'wb.sh _continue-release /x/t.md'"
expect deny  'tmux run-shell wb continue release my-task'
expect deny  'tmux send-keys -t %3 wb set my-task stage build Enter'
expect deny  "tmux split-window \"wb.sh _continue-release-all\""
expect deny  "tmux send-keys -t %3 '/wb-continue go' Enter"
expect deny  "tmux send-keys -t %3 -l '/wb-continue'"
expect deny  "tmux send -t %3 '/wb-continue build' Enter"
expect deny  'tmux send-keys -t %3 /wb-continue go Enter'
expect deny  "tmux new-window \"claude '/wb-continue go on'\""
expect deny  "tmux respawn-pane -k \"claude '/wb-continue go'\""
expect deny  "tmux send-keys -t new '/wb-continue go' Enter"
expect deny  "tmux if-shell 'wb continue release x' ''"
expect deny  "tmux pipe-pane -t %3 'wb continue release x'"
expect deny  'tmux display-message -p "#(wb continue release x)"'
expect deny  "tmux set-buffer '/wb-continue go' && tmux paste-buffer -t %3"
expect deny  "tmux set-buffer 'wb continue release x'"
expect deny  "tmux run-shell 'ls' \\; run-shell 'wb continue release x'"
expect deny  "tmux send-keys -t %3 'ls' Enter \\; send-keys -t %3 '/wb-continue go' Enter"
expect deny  "tmux run-shell 'wb'' continue release x'"
expect deny  "x=\$(tmux run-shell 'wb continue release t')"
expect none  "tmux run-shell 'ls' \\; display-message 'done'"
expect none  "tmux if-shell 'true' 'display-message ok'"
expect none  'wb continue release my-task'
expect none  "tmux run-shell 'wb set my-task priority high'"
expect none  "tmux send-keys -t %3 'ls' Enter"
expect none  "tmux send-keys -t %3 'ls ~/.claude/skills/wb-continue' Enter"
expect none  "git commit -m \"guard: deny tmux run-shell 'wb continue release'\""
expect none  "grep -n 'wb continue release' wb-continue-hook.sh"
# function bodies, coproc, a script read from process substitution
expect deny  'function f { terraform apply; }; f'
expect deny  'coproc terraform apply'
expect deny  'coproc tf { terraform apply; }'
expect deny  'source <(echo terraform apply)'
expect deny  '. <(echo "terraform apply")'
# a command run inside a container or through a version manager
expect deny  'docker exec -it tf-runner terraform apply'
expect deny  'docker exec tfbox terraform apply'
expect deny  'docker exec -e TF_LOG=debug -w /src tfbox terraform apply'
expect none  'docker exec tfbox terraform plan'
expect ask   'docker run --rm my-tools:latest gcloud projects delete p'
expect ask   'docker run --rm my-registry/ops-tools gcloud projects delete p'
expect deny  'mise exec -- terraform apply'
expect deny  'mise exec terraform@1.9 -- terraform apply'
expect deny  'asdf exec terraform apply'
expect none  'mise exec -- terraform plan'
# `wb lease RES -- CMD` runs CMD, and `--cmd-stdin` runs the heredoc body with bash
expect deny  'wb lease unit-tests -- terraform apply'
expect deny  '/home/x/.config/scripts/tmux/wb.sh lease unit-tests -- terraform apply'
expect deny  'wb lease unit-tests -- rm -rf ~'
expect none  'wb lease unit-tests -- go test ./...'
expect deny  "wb.sh lease unit-tests --cmd-stdin <<'WBLEASE_1'
go test ./... && terraform apply -auto-approve
WBLEASE_1"
expect none  "wb.sh lease unit-tests --cmd-stdin <<'WBLEASE_1'
go test ./...
WBLEASE_1"
expect none  'wb lease cancel wait-123'
# a command word built from $( ) or ANSI-C quoting
expect ask   '$(echo terra)form apply'
expect deny  "\$'terraform' apply"
expect deny  'bash -c $'"'"'terraform apply'"'"
# TF_CLI_ARGS only counts where it sets a variable, not in a message
expect none  'git commit -m "TF_CLI_ARGS=-auto-approve is denied now"'
expect none  'grep -rn "TF_CLI_ARGS=-auto-approve" docs/'
expect deny  'TF_CLI_ARGS=-auto-approve'
expect deny  'env TF_CLI_ARGS_apply=-auto-approve terraform apply'
expect deny  'declare -x TF_CLI_ARGS="-lock=false"'
# eval of $( ) keeps asking (Jet, 2026-11-08: no allow-list for ssh-agent or
# direnv; the probes listed these as gaps before that ruling)
expect ask   'eval "$(direnv export bash)"'
# a backtick fence spanning lines in an unquoted heredoc runs the lines between
expect deny  'cat > notes.md <<EOF
```
terraform apply
```
EOF'
expect none  "cat > notes.md <<'EOF'
\`\`\`
terraform apply
\`\`\`
EOF"

# --- the 2026-11-21 review of rung 2 ----------------------------------------
# & inside source <( ) looped forever (patsub_replacement), so the hook timed
# out, and a timed-out hook doesn't block
expect deny  'source <(echo a && terraform apply)'
expect ask   'source <(echo hi && gcloud projects delete p)'
expect none  'source <(kubectl completion bash 2>&1)'
expect none  'source <(grep -v x f && echo y)'
# options whose value is optional bind only as --opt=value; they used to eat
# the command after them
expect deny  'echo x | xargs --replace terraform -chdir={} apply'
expect deny  'xargs --max-lines terraform apply'
expect ask   'xargs --eof gcloud x'
expect ask   'watch --differences gcloud compute instances delete i'
expect ask   'watch -d gcloud compute instances delete i'
# a heredoc reaching a shell through a filter stage
expect deny  "cat <<'EOF' | tee run.log | bash
terraform apply
EOF"
expect deny  "cat <<'EOF' | grep -v x | sh
terraform destroy
EOF"
expect none  "cat <<'EOF' | tee run.log
terraform apply
EOF"
# TF_CLI_ARGS set for a child the guard can't see into
expect deny  'docker run -e TF_CLI_ARGS=-auto-approve img ./deploy.sh'
expect deny  'podman run --env=TF_CLI_ARGS=-lock=false img ./deploy.sh'
expect deny  'make deploy TF_CLI_ARGS=-auto-approve'
expect none  'docker run -e FOO=1 img ./deploy.sh'
# a backslash-escaped quote inside $'...' doesn't close it
expect deny  "printf \$'don\\'t\\n'; terraform apply"
expect deny  "echo \$'it\\'s'; terraform apply; echo 'x'"
expect none  "git commit -m \$'fix: don\\'t run terraform apply'"
# quoted text piped to a shell behind a wrapper that takes a value
expect deny  "echo 'terraform apply' | sudo -u jet bash"
expect none  "echo 'terraform apply' | grep -v x"
# tmux A \; B runs B as a tmux command too
expect deny  "tmux new-session -d -s x \; send-keys 'terraform apply' Enter"
expect ask   "tmux -L pt new -d -s x \; split-window \; send-keys 'gcloud x' Enter"
expect none  "tmux -L pt new-session -d -s x \; send-keys 'ls' Enter"
expect deny  'tmux new-session -d \; kill-server'
expect none  'find . -name "*.tmp" -exec rm {} \;'

# --- 2026-12-03: uncommitted work, and leeway where the guard over-asked ---
# Fixture: one repo with its main checkout, the session's own worktree, an
# idle sibling worktree, and a sibling a live tmux session sits in. The
# guard looks for live sessions on the default tmux server, so the suite runs
# a private one through TMUX_TMPDIR (never the real one).
R="$FIXTURE_HOME/code/repo"
git init -q -b main "$R"
git -C "$R" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
for w in own other busy; do git -C "$R" worktree add -q -b "$w" "$R/.worktrees/$w" 2>/dev/null; done
OWN="$R/.worktrees/own" OTHER="$R/.worktrees/other" BUSY="$R/.worktrees/busy"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$FIXTURE_HOME/tmuxdir"
mkdir -p "$TMUX_TMPDIR/tmux-$(id -u)" && chmod 700 "$TMUX_TMPDIR/tmux-$(id -u)"
SOCK="$TMUX_TMPDIR/tmux-$(id -u)/default"
tmux -S "$SOCK" -f /dev/null new-session -d -s busy-session -c "$BUSY" 2>/dev/null \
  || echo "note - tmux unavailable: live-session cases below will fail"
trap 'tmux -S "$SOCK" kill-server 2>/dev/null; rm -rf "$FIXTURE_HOME"' EXIT
export DECIDE_CWD="$OWN" DECIDE_PROJECT="$OWN"

# the stash stack is shared by every worktree of a repo
expect ask   'git stash'
expect ask   'git stash -q'
expect ask   'git stash -u'
expect ask   'git stash push -- f.txt'
expect ask   'git stash pop'
expect ask   'git stash drop'
expect ask   'git stash drop stash@{0}'
expect ask   'git stash clear'
expect ask   'git stash branch fix-x'
expect ask   'git stash branch fix-x stash@{1}'
expect ask   "cd $OTHER && git stash"
expect none  'git stash list'
expect none  'git stash show -p stash@{1}'
expect none  'git stash push -q -m fix1-verify-tag -- internal/review/classify.go'
expect none  'git stash push -u -m "wip-x"'
expect none  'git stash apply 1a2b3c4'
# the CLAUDE.md recipe: drop the entry found by its tag in the same command
expect none  "n=\$(git stash list | grep -m1 'fix1-verify-tag' | cut -d: -f1); git stash drop \"\$n\""
expect none  'S=/tmp/claude-1000/s/x/scratchpad; cd $S/clone && git stash -q && make && git stash pop -q'
expect none  'cd ~/.cleanroom/scan-1/clone && git stash && git stash pop'
# listing first doesn't make a literal ref the tagged entry (review, 2026-12-05)
expect ask   'git stash list; git stash drop stash@{0}'
expect ask   'git stash list && git stash drop 0'

# discards and branch moves in the session's own worktree pass ...
expect none  'git checkout -- .terraform.lock.hcl'
expect none  'git restore docs/setup.md'
expect none  'git switch -c feat/y'
expect none  'git checkout feat/x'
expect none  'git cherry-pick 1a2b3c4'
expect none  'git branch -D old-branch'
expect none  'git reset --hard origin/own'
expect none  'git clean -fd'
# clean -x also deletes ignored files, which git status never shows
expect ask   'git clean -fdx'
expect ask   'git clean -fdX'
expect ask   'git clean -xfd build/'
expect ask   'git clean -f -d -x'
expect none  'git clean -ndx'
expect none  'git clean -fdx --dry-run'
expect none  'cd ~/.cleanroom/scan-1/clone && git clean -fdx'
expect none  'git clean -fd -e .env'
expect ask   'git clean -fdx -e.env'
expect ask   'git clean -fdx -e .env'
expect ask   "git -C $OWN clean -fdx"
# ... unless a path-less discard would drop uncommitted changes
echo wip > "$OWN/wip.txt"
expect ask   'git reset --hard origin/own'
expect ask   'git clean -fdx'
expect ask   'git checkout -- .'
expect ask   'git restore .'
expect none  'git checkout -- wip.txt'
expect none  'git restore --staged .'
# ... also spelled with `.` or a file list from $( ) or xargs
expect ask   'git clean -fd .'
expect ask   'git clean -fdx -- .'
expect ask   'git checkout -- $(git diff --name-only)'
expect deny  'git diff --name-only | xargs git checkout --'
expect ask   'git checkout -f feat/x'
rm -f "$OWN/wip.txt"

# a main checkout that isn't the session's own: other sessions share it
expect ask   "cd $R && git checkout -- learnings.md && git pull --ff-only"
expect ask   "git -C $R switch -q main"
expect ask   "cd $R; git checkout -q feat/review-keyboard-model"
expect ask   "git -C $R cherry-pick -n 249cb44"
expect ask   "git -C $R branch -D feat/review-keyboard-model-u7"
expect ask   "cd $R && git restore wb-done-sweep.list"
expect none  "git -C $R status --short"
expect none  "cd $R && git log -1 && git diff"
expect none  "git -C $R branch -d merged-branch"
expect ask   "git -C $R branch --delete --force feat/old"
# ... but branch -D of a literal branch no worktree has checked out passes
# when a remote-tracking ref holds its tip: nothing unpushed is lost
git init -q --bare "$FIXTURE_HOME/origin.git"
git -C "$R" remote add origin "$FIXTURE_HOME/origin.git"
git -C "$R" branch pushed main && git -C "$R" branch local-only main
git -C "$R" update-ref refs/heads/local-only "$(git -C "$R" commit-tree -m local 'main^{tree}' -p main)"
git -C "$R" push -q origin main pushed 2>/dev/null
expect none  "git -C $R branch -D pushed"
expect none  "cd $R && git branch -D pushed && git push origin --delete pushed"
expect ask   "git -C $R branch -D local-only"
expect ask   "git -C $R branch -D pushed local-only"
expect ask   "git -C $R branch -D other"
expect ask   "b=pushed; git -C $R branch -D \"\$b\""
expect none  "git -C $R clean -fdn"
expect ask   "git -C $R clean -f sub"
expect ask   "git --git-dir=$R/.git --work-tree=$R reset --hard"
expect none  "cd $FIXTURE_HOME && git reset --hard"
# ... but it is the coordinator's own when the session started there
DECIDE_CWD="$R" DECIDE_PROJECT="$R" expect none  'git checkout -- learnings.md && git pull --ff-only'
DECIDE_CWD="$R" DECIDE_PROJECT="$R" expect none  'git branch -D fix/review-full-view-comment-base'

# a sibling worktree: asks only while another live session sits in it, or
# when a path-less discard would drop its uncommitted changes
expect ask   "cd $BUSY && git reset -q --hard fd4128a8"
expect ask   "git -C $BUSY checkout -- environments"
expect ask   "git -C $BUSY switch -q other-branch"
expect none  "git -C $OTHER checkout -q -- environments"
expect none  "cd $OTHER && git switch -q busy-free"
echo wip > "$OTHER/wip.txt"
expect ask   "cd $OTHER && git status --porcelain | wc -l && git reset -q --hard fd4128a8"
rm -f "$OTHER/wip.txt"
expect none  "cd $OTHER && git reset -q --hard fd4128a8"
# the session that sits in a worktree is its own live owner
BUSY_PANE="$(tmux -S "$SOCK" list-panes -t busy-session -F '#{pane_id}' 2>/dev/null)"
TMUX="$SOCK,1,0" TMUX_PANE="$BUSY_PANE" expect none  "git -C $BUSY switch -q other-branch"
TMUX="$SOCK,1,0" TMUX_PANE="$BUSY_PANE" expect ask   "git stash pop"
# a directory the guard can't resolve
expect ask   'cd "$wt" && git reset --hard origin/x'
expect ask   'git -C "$(git rev-parse --show-toplevel)/../x" checkout -- .'
# a cd that fails leaves the shell where it was; `&&` stops the git after it
expect ask   'cd /tmp/claude-1000/s/x/missing; git reset --hard'
expect none  'cd /tmp/claude-1000/s/x/missing && git reset --hard'
expect ask   "cd $FIXTURE_HOME/code/nope; git push origin HEAD"
# a cd inside a heredoc a shell runs stays in that shell
DECIDE_CWD="$R" expect ask "bash <<'EOF'
cd /tmp/claude-1000/s/x/clone
EOF
git reset --hard"
# scratch clones are never anyone's work
expect none  'S=/tmp/claude-1000/s/x/scratchpad; cd $S/clone && git reset --hard HEAD~1 && git clean -fd'
expect none  'cd ~/.cleanroom/security-scan-2/scratch-F1 && git clean -fd && git reset --hard'

# git worktree remove --force skips git's own dirty check
expect none  "git worktree remove $OTHER"
expect none  "git worktree remove --force $OTHER"
expect ask   "git worktree remove --force $BUSY"
expect ask   'git -C ~/code/other-repo worktree remove --force "$A"'
echo wip > "$OTHER/wip.txt"
expect ask   "git worktree remove -f $OTHER"
rm -f "$OTHER/wip.txt"
expect none  'git worktree remove --force /tmp/claude-1000/s/x/scratchpad/wt-u2'
# ... also by the worktree's unique last path component
expect ask   'git worktree remove --force busy'
expect none  'git worktree remove --force other'
expect ask   'git worktree remove --force no-such-worktree'

# leeway: git push judged by the repo a literal cd or -C names
git init -q -b feat/pushed "$FIXTURE_HOME/code/pushrepo"
git init -q -b main "$FIXTURE_HOME/code/mainrepo"
expect none  "cd $FIXTURE_HOME/code/pushrepo && git push --force-with-lease=feat/pushed:20a77e6f8 origin HEAD"
expect none  "cd ~/code/pushrepo; git push -u origin HEAD"
expect ask   "cd $FIXTURE_HOME/code/mainrepo && git push"
expect ask   "cd ~/code/mainrepo; git push -u origin HEAD"
expect ask   'cd "$d" && git push -u origin HEAD'
expect ask   "cd $FIXTURE_HOME/code/pushrepo; cd $FIXTURE_HOME/code/mainrepo; git push"
expect ask   "(cd $FIXTURE_HOME/code/pushrepo && make); git push origin HEAD"
expect none  "git -C $FIXTURE_HOME/code/pushrepo push origin HEAD"
# ... and a loop over a literal branch list that names no default branch
expect none  'for b in feat-stack feat-stack-sites; do git push -q --force-with-lease="${b}:origin/${b}" origin "$b"; done'
expect ask   'for b in feat-a main; do git push origin "$b"; done'
expect ask   'for b in feat-a feat-b; do b=main; git push origin "$b"; done'
expect ask   'for b in $(git branch --format=%(refname:short)); do git push origin "$b"; done'

# leeway: rm -r of a scratch path held in a variable (Jet, 2026-12-03)
expect none  'S=/tmp/claude-1000/-home-x/id/scratchpad; rm -rf $S/wbcopy; mkdir -p $S; cp -r ~/code/wb-store $S/wbcopy'
expect none  'export D=$HOME/.cleanroom/wbmr; rm -rf "$D"'
expect none  'O=/tmp/claude-1000/s/x/scratchpad && rm -rf $O/out'
expect ask   'S=/tmp/claude-1000/x; S=$HOME; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; S+=/../../home; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; read S; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x; for S in a b; do rm -rf "$S"; done'
expect ask   'S=$(mktemp -d); rm -rf "$S"'
expect ask   'S=$TMPDIR/x; rm -rf "$S"'
expect ask   'S=/tmp/claude-1000/x make; rm -rf "$S/y"'
expect ask   '[ -d /a ] && S=/tmp/claude-1000/x; rm -rf "$S/y"'
expect none  'cd /x && S=/tmp/claude-1000/y && rm -rf "$S/z"'
expect none  'cd /x && S=/tmp/claude-1000/y && rm -rf "$S/z" && mkdir -p "$S/z"'
expect ask   'cd /gone && S=/tmp/claude-1000/x; rm -rf $S/*'
expect ask   'cd /x && S=/tmp/claude-1000/y && rm -rf "$S/z"; rm -rf "$S/w"'
expect ask   'cd /gone || S=/tmp/claude-1000/x && rm -rf "$S/y"'
expect ask   'true | S=/tmp/claude-1000/x && rm -rf "$S/y"'
expect ask   'cd /x && S=/tmp/claude-1000/y && rm -rf "$S/z" | tee "$S.log"'
expect ask   'rm -rf ~/snap/chromium/common/chromium'
expect ask   'rm -rf "$S/y"; S=/tmp/claude-1000/x'
expect ask   'S=/tmp/claude-1000/x; rm -rf ~/code/$S'
expect ask   'S=/tmp/claude-1000/x; echo $S | xargs rm -rf'
expect ask   'S=~/code; rm -rf "$S/y"'
# a data heredoc earlier in the command doesn't hide the assignment (replay,
# 2026-12-03); one a shell runs does, since its assignments stay in the child
expect none  "git commit -q -F - <<'EOF'
fix: lock rows in id order
EOF
git log -1; S=/tmp/claude-1000/s/x/scratchpad; git worktree add -q --detach \$S/v HEAD && (cd \$S/v && go test ./...); git worktree remove --force \$S/v"
expect ask   "bash <<'EOF'
S=/tmp/claude-1000/x
EOF
rm -rf \"\$S/y\""
# a $( ) elsewhere in the command no longer voids a literal scratch target
expect none  'rm -rf ~/.cleanroom/wbmr-collide-pre && docker run --rm -v "$(pwd)":/mnt img true'
expect none  "rm -rf /tmp/claude-1000/s/x/scratchpad/xdg && git commit -q -m \"\$(cat msg)\""
expect ask   'rm -rf /tmp/claude-1000/x/$(cat name)'

# leeway: an agent's own background processes (Jet, 2026-12-03)
expect none  'kill %1'
expect none  'kill -TERM %2 %3'
expect none  'kill $(jobs -p) 2>/dev/null; true'
expect none  'kill $(cat /tmp/claude-1000/s/x/scratchpad/srv.pid)'
expect none  'S=/tmp/claude-1000/s/x/scratchpad; kill $(cat $S/srv-int.pid) $(cat $S/srv-keys.pid)'
expect none  'd=/tmp/claude-1000/s/x/scratchpad; pkill -f "$d/poll.sh"'
expect none  'pkill -f /tmp/claude-1000/s/x/scratchpad/server.py'
expect ask   'kill $(cat ~/srv.pid)'
expect ask   'kill $(cat /tmp/claude-1000/x/../../run/srv.pid)'
expect ask   'kill %1 12345'
expect ask   'kill $(lsof -t -iTCP:18920)'
expect ask   'kill 2952868'
expect none  'sleep 100 & p=$!; kill $p'
expect none  'sleep 100 & p=$!; sleep 1; kill "$p"'
expect none  'sleep 100 & kill -TERM "$!"'
expect none  'sleep 100 & p=$!; kill -TERM "${p}"'
expect ask   'sleep 100 & p=$!; p=1; kill $p'
expect ask   'kill $p'
expect none  'cd /tmp/claude-1000/s/x/scratchpad && kill $(cat srv.pid)'
expect ask   'cd /home/x && kill $(cat srv.pid)'
expect ask   'cd "$D" && kill $(cat srv.pid)'
# a bare pid in this session's own cgroup (the claude() wrapper's
# wb-agent-*.scope), never claude itself or a process between it and the hook
sleep 60 & own_pid=$!
if [[ "$(cat /proc/self/cgroup)" == */wb-agent-*.scope ]]; then
  expect none  "kill $own_pid"
  expect none  "kill -TERM $own_pid"
else
  echo "note - not in a wb-agent scope: own-cgroup kills ask here"
  expect ask   "kill $own_pid"
fi
expect ask   "kill $$"
expect ask   "kill $own_pid 1"
kill "$own_pid" 2>/dev/null
expect ask   'pkill -f "$d/poll.sh"'
expect ask   'pkill -f /tmp/claude-1000/s/x/.*'
expect ask   'pkill -f poll.sh'
# a root that holds every session's scratch, or a scratch path from a $( )
expect ask   'pkill -f /tmp/claude-1000/s'
expect ask   'pkill -f /tmp/compound-engineering-1000/r'
expect ask   'S=/tmp/claude-1000/$(echo); pkill -f $S'
expect ask   'D=/tmp/claude-1000/$(basename "$X"); rm -rf $D'
# an indexed assignment re-points the variable; a non-empty IFS splits it
expect ask   'S=/tmp/claude-1000/s/x/scratchpad; S[0]=/; rm -rf $S/y'
expect ask   'S=/tmp/claude-1000/s/x/scratchpad; IFS=/; rm -rf $S'
expect none  'S=/tmp/claude-1000/s/x/scratchpad; while IFS= read -r f; do echo "$f"; done < l; rm -rf $S/y'

# psql against a local container: only writes ask (Jet, 2026-12-03)
expect none  'docker exec db psql -U postgres -d appdb -c "select count(*) from sessions"'
expect none  "docker exec -i db psql -U postgres -c 'BEGIN TRANSACTION READ ONLY; SET LOCAL statement_timeout = 5000; select 1; ROLLBACK;'"
expect none  'psql -h localhost -U postgres -l'
expect none  'psql postgresql://postgres@127.0.0.1:5432/x -c "\d sessions"'
expect ask   'docker exec -i db psql -U postgres -d appdb < org_setup.sql'
expect ask   'docker exec db psql -U postgres -v ON_ERROR_STOP=1 -f /sql/data-checks.sql'
expect ask   'psql -h localhost -c "UPDATE sessions SET x = 1"'
expect ask   'psql -c "insert into t values (1)"'
expect ask   'docker exec db psql -c "CREATE INDEX i ON t (x)"'
expect ask   "docker exec -i db psql -U postgres <<'SQL'
select 1;
delete from sessions where id = 3;
SQL"
expect none  "docker exec -i db psql -U postgres <<'SQL'
select updated_at from sessions;
SQL"
# not a local database: Jet runs it (global rule)
expect ask   'psql -h prod-db.internal -U ro -c "select 1"'
expect ask   'psql "postgresql://ro@10.2.0.5:5432/x" -c "select 1"'
expect ask   'PGHOST=db.example.com psql -c "select 1"'
# a connection the guard can't read is not assumed local
expect ask   'psql "$DATABASE_URL" -c "select 1"'
expect ask   'psql --dbname=postgresql://u@prod.example.com:5432/db -c "select 1"'
expect ask   'export PGHOST=prod.example.com; psql -c "select 1"'
expect ask   'PGSERVICE=prod psql -c "select 1"'
expect ask   'psql service=prod -c "select 1"'
expect ask   'psql -h localhost,prod.example.com -c "select 1"'
expect none  'psql -h localhost -c "select * from t where id = $ID"'
# SQL piped in is a script
expect ask   'echo "drop table t" | psql'
expect ask   'cat migrations/001.sql | docker exec -i db psql -U postgres'
expect none  'q(){ docker exec db psql -U postgres -d appdb -Atc "$1"; }; q "select count(*) from sessions"'
expect none  'docker exec db psql -U postgres -Atc "select 1"'
expect none  'docker exec db psql -U postgres -Atc"select 1"'
expect ask   'q(){ docker exec db psql -Atc "$1"; }; q "delete from sessions"'
expect ask   'SQL="drop table t"; docker exec db psql -c "$SQL"'
expect ask   'docker exec db psql -h prod.example.com -Atc "select 1"'
expect ask   'docker exec db psql -Atc "select 1" -d "$DB"'

# leeway: `name=($(cmd))` is an array assignment, not a command word
expect none  "py=(\$(git status --short | awk '{print \$NF}' | grep '\\.py\$')) && ruff format \"\${py[@]}\""
expect none  'F=($(git diff --name-only)); git add $F && git commit -q -m x'
expect ask   '$(uvx --from py-spy which py-spy) dump --pid 1'

# leeway: a <<EOF inside a quoted string is not a heredoc (guard-test strings)
expect none  "probe \$'git commit -m \"explain <<EOF\"\\nterraform apply'
probe \$'cat > f <<EOF\\n\`it\\'s\`\\n\`terraform apply\`\\nEOF'
echo done"
expect none  "printf '%s' 'cat <<EOF | bash' > notes.txt; echo \"x <<EOF\"; ls"
# a real heredoc after a quoted one still counts, and its body is still read
expect deny  "echo 'a <<B'; bash <<'EOF'
terraform apply
EOF"
expect none  "echo \"it's\" && git commit -F - <<'EOF'
don't run terraform apply
EOF
git push origin HEAD"

# --- gh write actions: ask unless the owner file marks the owner own ---------
mkdir -p "$FIXTURE_HOME/.config/gh-router"
printf '%s\n' 'Mine keyring:personal own' 'workorg default' >"$FIXTURE_HOME/.config/gh-router/owners"
for o in workorg mine; do
  git init -q -b main "$FIXTURE_HOME/gh-$o"
  git -C "$FIXTURE_HOME/gh-$o" remote add origin "git@github.com:$o/repo.git"
done
mkdir -p "$FIXTURE_HOME/gh-plain"
DECIDE_CWD="$FIXTURE_HOME/gh-plain"
for v in 'pr merge 1' 'pr review 1 --approve' 'pr comment 1 --body x' 'pr close 1' 'pr reopen 1' \
  'pr edit 1 --title x' 'pr ready 1' 'issue create --title x' 'issue comment 1 --body x' \
  'issue close 1' 'issue edit 1 --title x'; do
  expect ask   "gh $v -R workorg/x"
done
expect ask   'gh pr merge 1 -R stranger/x'
expect ask   'gh pr merge 1'
expect ask   'pgh pr merge 1 -R workorg/x'
expect ask   'gh pr merge 1 --repo=workorg/x'
expect ask   'gh pr merge 1 -R "$REPO"'
expect ask   'GH_REPO=workorg/x gh pr merge 1'
expect ask   'cd /nowhere/$X && gh pr merge 1'
expect allow 'gh pr merge 1 -R mine/x'
expect allow 'gh pr merge 1 -R MINE/x'
expect allow 'gh pr merge 1 --repo=mine/x --squash'
expect allow 'pgh pr comment 1 -R mine/x --body x'
expect allow 'gh pr comment 1 -R mine/x --body "uses \$HOME"'
# own owner, but not one plain gh command: no allow (the usual prompt rules)
expect none  'gh pr view 1 -R mine/x'
expect none  'gh pr merge 1 -R mine/x && echo merged'
expect none  'gh pr merge 1 -R mine/x || true'
expect none  'gh pr merge 1 -R mine/x; echo merged'
expect none  'gh pr merge 1 -R mine/x | cat'
expect none  'gh pr merge 1 -R mine/x --subject `date`'
expect none  'gh pr merge 1 -R mine/x --subject "$(date)"'
expect none  "bash -c 'gh pr merge 1 -R mine/x'"
expect none  'env gh pr merge 1 -R mine/x'
expect none  'timeout 30 gh pr merge 1 -R mine/x'
expect none  'GH_REPO=mine/x gh pr merge 1'
expect none  'GH_HOST=example.com gh pr merge 1 -R mine/x'
expect none  '/usr/bin/gh pr merge 1 -R mine/x'
expect none  'docker exec c gh pr merge 1 -R mine/x'
expect ask   'gh pr merge 1 -R mine/x -R workorg/y'
expect ask   'gh pr merge 1 --repo mine/x --repo=workorg/y'
expect none  'gh pr view 1 -R workorg/x'
expect none  'gh pr list -R workorg/x'
expect none  'gh issue list -R stranger/x'
expect none  'gh pr create -R workorg/x --title x --body y'
# a repo flag before the verb (gh takes it there too) still asks; on an own
# owner it gets no allow, only the after-the-verb spelling does
expect ask   'gh -R workorg/x pr merge 1'
expect ask   'gh pr -R workorg/x merge 1'
expect ask   'gh issue --repo workorg/x create --title x --body y'
expect ask   'gh pr --repo=workorg/x close 1'
expect ask   'gh -Rworkorg/x pr merge 1'
expect none  'gh -R mine/x pr merge 1'
expect none  'gh pr -R workorg/x view 1'
# own repo, but the call also writes or reads files: no allow
expect none  'gh pr merge 1 -R mine/x > out.txt'
expect none  'gh pr comment 1 -R mine/x -b hi >> ~/.bashrc'
expect none  'gh pr merge 1 -R mine/x 2>&1'
expect none  'gh pr comment 1 -R mine/x --body-file ~/.ssh/id_ed25519'
expect none  'gh pr comment 1 -R mine/x -F /etc/passwd'
expect none  'gh pr comment 1 -R mine/x --body-file=../notes.md'
expect none  'gh pr comment 1 -R mine/x -F"$HOME/x"'
expect allow 'gh pr comment 1 -R mine/x --body-file body.md'
expect allow 'gh pr comment 1 -R mine/x -F /tmp/claude-1000/s/body.md'
expect allow 'gh pr comment 1 -R mine/x --body "a -> b, x<y"'
# a PR/issue URL names the repo gh acts on, whatever the cwd's origin says
expect ask   'gh pr merge https://github.com/mine/repo/pull/5'
DECIDE_CWD="$FIXTURE_HOME/gh-workorg"
expect ask   'gh pr merge 1'
expect ask   'git push && gh pr ready 1'
expect allow 'gh pr merge 1 -R mine/x'
DECIDE_CWD="$FIXTURE_HOME/gh-mine"
expect allow 'gh pr merge 1'
expect none  'git status && gh pr ready 1'
expect deny  'gh pr merge 1 && terraform apply'
expect ask   'GH_REPO=workorg/x gh pr merge 1'
expect ask   "cd $FIXTURE_HOME/gh-workorg && gh pr merge 1"
expect none  "cd $FIXTURE_HOME/gh-workorg && gh pr merge 1 -R mine/x"
expect ask   'gh pr merge https://github.com/workorg/repo/pull/5 --squash'
expect ask   'gh issue comment https://github.com/workorg/repo/issues/5 -b hi'
expect ask   'pgh pr comment https://github.com/stranger/repo/pull/5 -b lgtm'
expect ask   'gh pr merge workorg/repo#5'
expect allow 'gh pr merge https://github.com/mine/repo/pull/5'
# gh picks a remote other than origin (an upstream, a set-default): the
# origin's owner is a guess, so ask
git init -q -b main "$FIXTURE_HOME/gh-fork"
git -C "$FIXTURE_HOME/gh-fork" remote add origin git@github.com:mine/repo.git
git -C "$FIXTURE_HOME/gh-fork" remote add upstream git@github.com:workorg/repo.git
DECIDE_CWD="$FIXTURE_HOME/gh-fork"
expect ask   'gh pr merge 1'
expect allow 'gh pr merge 1 -R mine/repo'
git -C "$FIXTURE_HOME/gh-fork" remote remove upstream
git -C "$FIXTURE_HOME/gh-fork" config remote.origin.gh-resolved workorg/repo
expect ask   'gh pr merge 1'
git -C "$FIXTURE_HOME/gh-fork" config remote.origin.gh-resolved base
expect allow 'gh pr merge 1'

# --- skipping git hooks: --no-verify, commit -n, core.hooksPath --------------
DECIDE_CWD="$FIXTURE_HOME/feat"
expect ask   'git commit --no-verify -m x'
expect ask   'git commit -m x --no-verify'
expect ask   'git commit -n -m x'
expect ask   'git commit -anm x'
expect ask   'git push --no-verify'
expect ask   'git push origin feat/x --no-verify'
expect ask   'git -C . push --no-verify origin feat/x'
expect ask   'git -c core.hooksPath=/dev/null commit -m x'
expect ask   'git -c core.hookspath=x push origin feat/x'
expect ask   'git -c user.name=t -c core.hooksPath= commit -m x'
expect none  'git push -n origin feat/x'
expect none  'git push --dry-run origin feat/x'
expect none  'git commit -m n'
expect none  'git commit -mn'
expect none  'git commit -am "use -n for a dry run"'
expect none  'git commit -m "--no-verify is now asked"'
expect none  'git -c user.name=t commit -m x'
expect none  'git log --grep=--no-verify'

# --- deny with a named rewrite ------------------------------------------------
DECIDE_PROJECT="$FIXTURE_HOME/feat"
expect deny  'git ls-files -m docs/build | xargs -r git checkout --'
expect deny  'git diff --name-only | xargs git restore'
expect deny  'git ls-files -m | xargs -I{} git checkout -- {}'
expect none  'git checkout -- docs/build/review docs/build/shots'
expect none  'git diff --name-only | xargs git add'
expect deny  'gh pr create --title x --body "Runs `wb reviewed` after review"'
expect deny  'gh pr create --title x --body="see `foo`"'
expect deny  'git commit -m "fix `guard` parse"'
expect deny  'git commit --message "fix `guard` parse"'
expect deny  "zsh -ic 'pgh pr create --title x --body \"uses \`wb\` now\"'"
expect none  "gh pr create --title x --body 'Runs \`wb reviewed\` after review'"
expect none  'gh pr create --title x --body "Runs \`wb reviewed\` after review"'
expect none  'gh pr create --title x --body-file /tmp/claude-1000/body.md'
expect deny  'rm -rf "$S/x"'
expect deny  'rm -rf $BUILD_DIR/*'
expect deny  'rm -r "${OUT}/cache"'
# a sourced file may assign it: the usual rm -r ask, not a deny
expect ask   'source ./env.sh && rm -rf "$OUT/build"'
expect ask   '. ./env.sh; rm -rf "$OUT/build"'
expect deny  'cd /x && rm -rf "$tmpdir"'
expect ask   'rm -rf "${S:?}/x"'
expect ask   'for d in a b; do rm -rf "$d"; done'
expect ask   'ls | while read -r d; do rm -rf "$d"; done'
expect ask   'f() { local d=$1; rm -rf "$d"; }'
expect ask   'rm -rf "$1"'

unset DECIDE_CWD DECIDE_PROJECT

# --- Edit/Write: settings.json and the top-level task files ---------------
decide_edit() { # <tool> <file_path> -> deny|ask|allow, none when silent
  local out
  out="$(jq -n --arg t "$1" --arg p "$2" --arg d "${EDIT_CWD:-}" \
    '{tool_name:$t, tool_input:{file_path:$p}} + (if $d == "" then {} else {cwd:$d} end)' \
    | HOME="$FIXTURE_HOME" XDG_STATE_HOME="$FIXTURE_HOME/.local/state" timeout 10 "$GUARD")"
  if [ -z "$out" ]; then echo none; else jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"; fi
}
expect_edit() { # <expected> <tool> <file_path>
  local got; got="$(decide_edit "$2" "$3")"
  if [ "$got" = "$1" ]; then echo "ok   - $1: $2 $3"; else echo "FAIL - expected $1, got $got: $2 $3"; fail=1; fi
}
mkdir -p "$FIXTURE_HOME/.claude" "$FIXTURE_HOME/code/tasks/dossiers/repo--x"
expect_edit ask   Edit      "$FIXTURE_HOME/.claude/settings.json"
expect_edit ask   Write     "$FIXTURE_HOME/.claude/../.claude/settings.json"
expect_edit ask   MultiEdit "$FIXTURE_HOME/code/tasks/repo--x.md"
expect_edit ask   Write     "$FIXTURE_HOME/code/tasks/repo--other-task.md"
expect_edit none  Edit      "$FIXTURE_HOME/code/tasks/dossiers/repo--x/brief.md"
expect_edit none  Edit      "$FIXTURE_HOME/.claude/settings.local.json"
expect_edit none  Write     "$FIXTURE_HOME/code/repo/README.md"
ln -s "$FIXTURE_HOME/code/tasks/repo--x.md" "$FIXTURE_HOME/link.md"
expect_edit ask   Edit      "$FIXTURE_HOME/link.md"
# relative and ~/ paths, a moved store, and what sits beside the task files
EDIT_CWD="$FIXTURE_HOME/code/tasks" expect_edit ask Edit "repo--x.md"
EDIT_CWD="$FIXTURE_HOME/.claude" expect_edit ask Write "./settings.json"
# shellcheck disable=SC2088 # a literal ~/ is what Claude Code may send
expect_edit ask   Edit      "~/.claude/settings.json"
# shellcheck disable=SC2088
expect_edit ask   Edit      "~/code/tasks/repo--x.md"
expect_edit none  Edit      "$FIXTURE_HOME/code/tasks/README.txt"
expect_edit none  Edit      "$FIXTURE_HOME/code/tasks/notes/today.md"
mkdir -p "$FIXTURE_HOME/store"
TASKS_DIR="$FIXTURE_HOME/store" expect_edit ask Edit "$FIXTURE_HOME/store/repo--y.md"
TASKS_DIR="$FIXTURE_HOME/store" expect_edit none  Edit "$FIXTURE_HOME/code/tasks/repo--y.md"

# --- fail-open / kill switch ---------------------------------------------
out="$(printf 'not json' | HOME="$FIXTURE_HOME" XDG_STATE_HOME="$FIXTURE_HOME/.local/state" "$GUARD" 2>/dev/null)"
[ -z "$out" ] && echo "ok   - bad payload fails open" || { echo "FAIL - bad payload produced: $out"; fail=1; }
mkdir -p "$FIXTURE_HOME/.local/state/claude"
touch "$FIXTURE_HOME/.local/state/claude/disable-risky-command-guard"
expect none  'tmux kill-server'
rm -f "$FIXTURE_HOME/.local/state/claude/disable-risky-command-guard"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"

#!/usr/bin/env bash
# Tests for gh-bin/gh, the owner-routing gh wrapper: it picks the GitHub token
# by the repo's owner (lib-gh-owner.sh and the owner file), then execs the real
# gh. A stub gh records its argv and GH_TOKEN; a stub secret-tool serves tokens.
set -uo pipefail
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
unset GH_TOKEN GH_REPO

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROUTER_DIR="$HERE/gh-bin"
REPO_ROOT="$(cd "$HERE/../../../.." && pwd)"
TMP="$(mktemp -d -t gh-router.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

STUB="$TMP/stub"
mkdir -p "$STUB" "$TMP/tokens" "$TMP/link"
cat >"$STUB/gh" <<'EOF'
#!/usr/bin/env bash
{ printf 'token=%s\n' "${GH_TOKEN-<unset>}"; printf 'arg=%s\n' "$@"; } >"$STUB_LOG"
[ -n "${STUB_OUT:-}" ] && cat "$STUB_OUT"
[ -n "${STUB_ERR:-}" ] && cat "$STUB_ERR" >&2
exit "${STUB_RC:-0}"
EOF
cat >"$STUB/secret-tool" <<'EOF'
#!/usr/bin/env bash
# secret-tool lookup service gh account <acct>
[ -e "$TOKENS/hang" ] && exec sleep 30
[ "$1 $2 $3 $4" = "lookup service gh account" ] || exit 2
[ -f "$TOKENS/$5" ] || exit 1
cat "$TOKENS/$5"
EOF
chmod +x "$STUB/gh" "$STUB/secret-tool"
ln -s "$ROUTER_DIR/gh" "$TMP/link/gh"

export STUB_LOG="$TMP/log" TOKENS="$TMP/tokens"
export GH_ROUTER_OWNERS="$TMP/owners" GH_ROUTER_KEYRING_TIMEOUT=1
printf '%s\n' 'mine keyring:personal own' 'Second keyring:second own' 'workorg default' >"$GH_ROUTER_OWNERS"
printf 'tok-personal' >"$TMP/tokens/personal"
printf 'tok-second\n' >"$TMP/tokens/second"
export PATH="$ROUTER_DIR:$STUB:/usr/bin:/bin"

git init -q -b main "$TMP/workrepo"
git -C "$TMP/workrepo" remote add origin git@github.com:workorg/r.git
git init -q -b main "$TMP/minerepo"
git -C "$TMP/minerepo" remote add origin https://github.com/Mine/r.git
mkdir -p "$TMP/plain"

fail=0
check() { # <expected> <label> <actual>
  if [ "$3" = "$1" ]; then echo "ok   - $2"; else
    echo "FAIL - $2: expected [$1], got [$3]"
    fail=1
  fi
}
token_seen() { sed -n 's/^token=//p' "$STUB_LOG"; }
run() { # <dir> <command...>: runs it, sets rc
  rm -f "$STUB_LOG"
  (cd "$1" && shift && "$@") >"$TMP/out" 2>"$TMP/err"
  rc=$?
}

# --- the router is what PATH finds -----------------------------------------
check "$ROUTER_DIR/gh" 'gh on PATH is the router' "$(command -v gh)"
check "$ROUTER_DIR/gh" 'pgh links to the router' "$(readlink -f "$ROUTER_DIR/pgh")"

# --- token by owner ----------------------------------------------------------
run "$TMP/plain" gh pr view -R mine/r
check tok-personal 'own owner gets its keyring token' "$(token_seen)"
run "$TMP/plain" gh pr view -R SECOND/r
check tok-second 'owners match case-insensitively; trailing newline dropped' "$(token_seen)"
run "$TMP/minerepo" gh pr list
check tok-personal 'owner from the origin remote' "$(token_seen)"
run "$TMP/workrepo" gh pr list
check '<unset>' 'default-token owner runs with no GH_TOKEN' "$(token_seen)"
run "$TMP/plain" gh pr view -R stranger/r
check '<unset>' 'unlisted owner runs with no GH_TOKEN' "$(token_seen)"
run "$TMP/plain" gh api repos/mine/r/pulls
check tok-personal 'gh api repos/OWNER/...' "$(token_seen)"
run "$TMP/workrepo" env GH_REPO=mine/r gh pr list
check tok-personal 'GH_REPO beats origin' "$(token_seen)"
run "$TMP/plain" gh auth status
check '<unset>' 'no owner: default token' "$(token_seen)"

# --- argv untouched ----------------------------------------------------------
run "$TMP/plain" gh pr comment 1 -R mine/r --body 'a  b
c' ''
check "$(printf 'arg=%s\n' pr comment 1 -R mine/r --body 'a  b
c' '')" 'argv reaches gh unchanged' "$(sed -n '/^arg=/,$p' "$STUB_LOG")"

# --- GH_TOKEN set: pure pass-through -------------------------------------------
run "$TMP/minerepo" env GH_TOKEN=given gh pr list
check given 'GH_TOKEN set passes through' "$(token_seen)"
touch "$TMP/tokens/hang"
run "$TMP/minerepo" env GH_TOKEN=given gh pr list
check 0 'GH_TOKEN set never touches the keyring' "$rc"
rm "$TMP/tokens/hang"

# --- pgh -----------------------------------------------------------------------
run "$TMP/plain" pgh auth status
check tok-personal 'pgh with no owner: personal token' "$(token_seen)"
run "$TMP/workrepo" pgh pr list
check '<unset>' 'pgh with a found owner routes by owner' "$(token_seen)"
run "$TMP/plain" pgh pr view -R Second/r
check tok-second 'pgh with an own owner gets that owner token' "$(token_seen)"

# --- output and exit codes, byte for byte -------------------------------------
printf 'line\nno newline' >"$TMP/o1"
printf '\xff\xfe raw \x00 bytes' >"$TMP/e1"
for code in 0 1 2 4; do
  rm -f "$STUB_LOG"
  (cd "$TMP/minerepo" && STUB_OUT="$TMP/o1" STUB_ERR="$TMP/e1" STUB_RC=$code gh pr list) >"$TMP/out" 2>"$TMP/err"
  rc=$?
  check "$code" "exit code $code kept" "$rc"
  cmp -s "$TMP/o1" "$TMP/out"
  check 0 "stdout byte for byte (exit $code)" "$?"
  cmp -s "$TMP/e1" "$TMP/err"
  check 0 "stderr byte for byte (exit $code)" "$?"
done
run "$TMP/plain" gh pr list
check 0 'normal path prints nothing of its own (stdout)' "$(wc -c <"$TMP/out" | tr -d ' ')"
check 0 'normal path prints nothing of its own (stderr)' "$(wc -c <"$TMP/err" | tr -d ' ')"

# --- missing or locked token ---------------------------------------------------
rm "$TMP/tokens/second"
run "$TMP/plain" gh pr view -R second/r
check 4 'missing token exits 4' "$rc"
check no 'missing token: gh not run' "$([ -e "$STUB_LOG" ] && echo yes || echo no)"
grep -q "secret-tool store --label='gh second token' service gh account second" "$TMP/err"
check 0 'missing token: prints the secret-tool store command' "$?"
touch "$TMP/tokens/hang"
start=$SECONDS
run "$TMP/plain" gh pr view -R mine/r
check 4 'hung keyring exits 4' "$rc"
check yes 'hung keyring times out' "$([ $((SECONDS - start)) -lt 10 ] && echo yes || echo no)"
check no 'hung keyring: gh not run' "$([ -e "$STUB_LOG" ] && echo yes || echo no)"
rm "$TMP/tokens/hang"

# --- finding the real gh -------------------------------------------------------
run "$TMP/plain" env PATH="$ROUTER_DIR:$ROUTER_DIR:$TMP/link:$STUB:/usr/bin:/bin" timeout 10 gh pr view -R mine/r
check 0 'router dir twice and a link to it on PATH: no recursion' "$rc"
check tok-personal 'router dir twice: still reaches the real gh' "$(token_seen)"
mkdir -p "$TMP/tools"
for t in bash env readlink dirname basename git timeout; do ln -s "$(command -v "$t")" "$TMP/tools/$t"; done
rm -f "$STUB_LOG"
(cd "$TMP/plain" && PATH="$ROUTER_DIR:$TMP/tools" "$TMP/tools/timeout" 10 gh pr list) >"$TMP/out" 2>"$TMP/err"
rc=$?
[ "$rc" -ne 0 ] && [ "$rc" -ne 124 ]
check 0 'no real gh on PATH: fails, does not loop' "$?"

# --- zshrc puts the router first ------------------------------------------------
if command -v zsh >/dev/null; then
  mkdir -p "$TMP/home/.config/scripts/tmux"
  ln -s "$ROUTER_DIR" "$TMP/home/.config/scripts/tmux/gh-bin"
  block="$(sed -n '/^# gh-router:begin/,/^# gh-router:end/p' "$REPO_ROOT/zsh/.zshrc")"
  got="$(HOME="$TMP/home" PATH="$STUB:/usr/bin:/bin" zsh -fc "$block"$'\n''command -v gh')"
  check "$TMP/home/.config/scripts/tmux/gh-bin/gh" 'zshrc block puts the router ahead of gh' "$got"
  grep -q '^pgh()' "$REPO_ROOT/zsh/.zshrc"
  check 1 'zshrc no longer defines a pgh function' "$?"
fi

[ "$fail" -eq 0 ] && echo "ALL PASS" || {
  echo "SOME FAILED"
  exit 1
}

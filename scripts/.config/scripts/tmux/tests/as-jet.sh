# shellcheck shell=bash
# Sourced by the suites that release a restart or `wb set` a stage as Jet.
# wb_jet_shell counts a call as Jet's only with no session id and no Claude
# process among its parents, and these suites often run beneath a real Claude.
#
# as_jet <cmd...> — run <cmd> (a function or a program) as from
# Jet's own shell. The call is detached, so its parent exits and it re-parents
# away from claude (to the user's systemd); its stdout, stderr and exit status
# are replayed here. AS_JET_DIR names the suite's scratch directory. Gives up
# after a minute with status 124.
as_jet() {
  local d n=0
  d="$(mktemp -d "${AS_JET_DIR:?}/as-jet.XXXXXX")"
  ( (
    unset CLAUDE_CODE_SESSION_ID
    ("$@") >"$d/out" 2>"$d/err"
    echo $? >"$d/rc.tmp" && mv "$d/rc.tmp" "$d/rc"
  ) &)
  while [ ! -e "$d/rc" ]; do
    n=$((n + 1))
    [ "$n" -lt 3000 ] || {
      echo "as_jet: timed out: $*" >&2
      return 124
    }
    sleep 0.02
  done
  cat "$d/out"
  cat "$d/err" >&2
  return "$(cat "$d/rc")"
}

# make_fakeclaude <dir> — write <dir>/fakeclaude, a stand-in for Claude Code's
# process: it runs its arguments as a child, so they have a process named
# fakeclaude among their parents (WB_CLAUDE_COMM=fakeclaude makes it count).
make_fakeclaude() {
  mkdir -p "$1"
  printf '#!%s\n"$@"\n' "$(command -v bash)" >"$1/fakeclaude"
  chmod +x "$1/fakeclaude"
}

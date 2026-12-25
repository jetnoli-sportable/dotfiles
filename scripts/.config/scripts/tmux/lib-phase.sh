#!/usr/bin/env bash
# lib-phase.sh — which phase a task is in: plan, work or review; sourced by wb-status-task.sh.
#
# RECORDS is what `wb-store track show <track>` prints, passed in so a caller
# that also needs it runs wb-store once.

wb_stage_id() {
  awk -F'\t' -v s="$1" '$1 == "stage" { cur[$2] } $1 == "alias" { new[$2] = $3 }
    END { print (!(s in cur) && s in new) ? new[s] : s }' <<<"$2"
}

wb_phase() {
  case "$1" in paused | done) return 0 ;; esac
  if [ -n "$2" ]; then
    awk -F'\t' -v s="$(wb_stage_id "$3" "$4")" '$1 == "fact" && $2 == s && $3 == "phase" { print $4 }' <<<"$4"
    return 0
  fi
  case "$1" in
    prospective | planned) echo plan ;;
    doing) echo work ;;
    review) echo review ;;
  esac
}

---
repo: dotfiles
status: active
track: lane
stage: summary
layout: dossier
plan: docs/plans/2026-12-01-0900-feat-lane-summary-plan.md
---
# Summary fixture task

## Now

Fixture for the execution summary generator.

## Built

- U1 | 1a2b3c4 | Track definitions and their bash reader
- U2 | 2b3c4d5 | The track and stage fields
- U3 | 3c4d5e6 | Track-aware restart classing
- U4 | 4d5e6f7 | Summary reads the stage log | R1

## Findings

- fixed | 5d6e7f8 | Arm path ignores a missing definition
- fixed-now | 6e7f809 | Stage note names the wrong file
- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice
- hardened | 7f8091a | Stage log accepts a blank session id | R1
- follow-up | dotfiles--stage-log-rotation | Stage log grows without bound | R1
- known-gap | - | Timeline shows no time spent per stage | R2
- flagged-fix | 8091a2b | Friction notes sort by file name, not time | prefer the note's time: field and sort on it | U4
- flagged-choice | 91a2b3c | Waiting-on reads the restart row, not the log | read wb/continue.log for the last state | R2

## Merge order

### 2026-12-03 09:00
1. #202 | lane-flow-u2 | The track and stage fields
2. #201 | lane-flow-u1 | Track definitions and their bash reader

### 2026-12-03 14:10
1. #201 | lane-flow-u1 | Track definitions and their bash reader
2. #202 | lane-flow-u2 | The track and stage fields
3. #31 | widget-colours | Widget colours follow the theme

## Handoffs

(none)

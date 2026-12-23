The output of the bash track parser, for `lane` and `fix`, saved on the day it
was replaced by `wb-store track`. `wb-track.test.sh` compares the stage files
against it. `records` is the cap and stage list, the three section files are
what `wb_track_section` printed, `notes/<stage>` is each stage's instructions
and `lane/notes/_every-stage` the line above Lane's first stage.
`reworded.tsv` lists each line that changed when the two tracks' notes were
merged: old line, tab, new line.

A deliberate change to a stage file changes the file here too.

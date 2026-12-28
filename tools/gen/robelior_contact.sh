#!/bin/sh
# Contact sheet of one view for all modules: tools/gen/robelior_contact.sh <renderdir> <view> <out.png> [cols] [cell]
# Run from the repo root (Git Bash). Labels come from the module ids and keys in the render directory.
R="$1"; V="$2"; O="$3"; COLS="${4:-5}"; CELL="${5:-380}"
ARGS=""
for d in "$R"/modules/ENV-*; do
  id=$(basename "$d")
  ARGS="$ARGS $d/$V.png $id"
done
powershell -NoProfile -File tools/gen/robelior_compose.ps1 contact "$O" $COLS $CELL $CELL $ARGS

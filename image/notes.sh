#!/bin/sh
# Prints what WHATSNEW.md says about one version, and fails when it says nothing.   notes.sh VERSION
awk -v v="## $1" '$0 == v { on = 1; next } /^## / { on = 0 } on' "$(dirname "$0")/../WHATSNEW.md" | grep . || { echo "WHATSNEW.md has nothing about $1" >&2; exit 1; }

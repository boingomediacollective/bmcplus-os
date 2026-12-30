#!/bin/bash
# Every choice in Pref must be offered in Settings and read by something outside of it.
cd "$(dirname "$0")/../shell" || exit 1
bad=0
for k in $(sed -n '/Prefs::rules/,/^}/p' src/prefs.cpp | grep -oP '\b(word|text|yes|number|list|map)\("\K\w+'); do
  grep -qE "\b$k\b" qml/Set*.qml qml/WallTiles.qml qml/FileFacts.qml || { echo "$k: nobody can choose it"; bad=1; }
  grep -lE "\b$k\b" qml/*.qml src/*.cpp decoration/* ../image -r | grep -vE 'qml/Set[A-Z]|src/prefs\.cpp' | grep -q . || { echo "$k: nothing reads it"; bad=1; }
done
exit $bad

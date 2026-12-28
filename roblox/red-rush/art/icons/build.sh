#!/bin/sh
# rebuild: sh /tmp/icons/build.sh [names...]
cd "$(dirname "$0")"
PY=/tmp/bpy/v/bin/python
[ $# -eq 0 ] && set -- coin gem soldiers damage firerate income chest calendar tower skull check cross star trophy lock gun1 gun2 gun3 gun4 gun5 gun6 arrow
echo "$@" | tr ' ' '\n' | timeout 110 xargs -P 2 -n 1 $PY render.py 2>&1 | grep -E 'DONE|Error|Trace|line [0-9]'
[ "$(ls raw/*.png | wc -l)" -ge 22 ] && $PY post.py

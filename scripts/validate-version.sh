#!/bin/bash
set -eu
python3 - "$1" <<'PY'
import re, sys
v = sys.argv[1]
pattern = r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?'
m = re.fullmatch(pattern, v)
if not m or (m[4] and any(s.isdigit() and len(s)>1 and s[0]=='0' for s in m[4].split('.'))):
    sys.exit('Invalid SemVer: ' + v)
PY

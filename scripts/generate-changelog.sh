#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
    echo "Usage: $0 <version> [target-ref] [--repo owner/repo]" >&2
    exit 1
}
repo=${GH_REPO:-}
args=()
while (($#)); do
    case "$1" in
        --repo)
            [[ $# -ge 2 && -n "$2" && "$2" != -* ]] || usage
            repo=$2
            shift 2 ;;
        -*) usage ;;
        *) args+=("$1"); shift ;;
    esac
done
(( ${#args[@]} >= 1 && ${#args[@]} <= 2 )) || usage
version=${args[0]}
target_ref=${args[1]-HEAD}
bash scripts/validate-version.sh "$version"

if [[ -f CHANGELOG.md ]]; then
    notes=$(python3 - "$version" <<'PY'
import re
import sys
from pathlib import Path

version = re.escape(sys.argv[1])
heading = re.compile(rf"## (?:\[v?{version}\]|v?{version})(?: - .*)?")
body = []
in_section = False
for line in Path("CHANGELOG.md").read_text(encoding="utf-8").splitlines():
    if line.startswith("## "):
        if in_section:
            break
        in_section = heading.fullmatch(line.rstrip()) is not None
    elif in_section:
        body.append(line)
print("\n".join(body).strip())
PY
)
    if [[ -n "$notes" ]]; then
        printf '%s\n' "$notes"
        exit 0
    fi
fi

if [[ -z "$repo" ]]; then
    origin=$(git remote get-url origin 2>/dev/null || true)
    origin_pattern='^((https?|ssh|git)://([^/@]+@)?github\.com(:[0-9]+)?/|([^/@]+@)?github\.com:)([^/]+/[^/]+)/?$'
    if [[ "$origin" =~ $origin_pattern ]]; then
        repo=${BASH_REMATCH[6]%.git}
    else
        repo=vczyh/firefly
    fi
fi
[[ "$repo" =~ ^[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*$ ]] || { echo "Invalid repository" >&2; exit 1; }

prev_tag=$(git -c versionsort.suffix=- tag --merged "$target_ref" --list 'v*' --sort=-v:refname |
    awk -v current="v$version" '!found && /^v[0-9]+\.[0-9]+\.[0-9]+/ && $0 != current { print; found = 1 }')
range=$target_ref
if [[ -n "$prev_tag" ]]; then
    range="${prev_tag}..${target_ref}"
fi
python3 - "$repo" "$range" "$prev_tag" "v$version" <<'PY'
import re
import subprocess
import sys

repo, revision_range, previous, tag = sys.argv[1:]
base = f"https://github.com/{repo}"
log = subprocess.check_output([
    "git", "log", "--first-parent", "--no-color", "--no-show-signature", "-z",
    "--format=%H%x00%h%x00%s%x00%b", revision_range, "--",
])
fields = log.decode("utf-8", errors="replace").split("\0")[:-1]
# Consume existing inline code or Markdown links intact before matching PR numbers / @mentions.
pr_reference = re.compile(r"`[^`]*`|\[[^\]]*\](?:\([^)]*\)|\[[^\]]*\])|(?<=\()#([0-9]+)(?=\))")
mention_reference = re.compile(r"`[^`]*`|\[[^\]]*\](?:\([^)]*\)|\[[^\]]*\])|(?<![A-Za-z0-9_])(@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)")


def link_pr(match):
    number = match.group(1)
    return f"[#{number}]({base}/pull/{number})" if number else match.group()


def format_summary(text):
    linked = pr_reference.sub(link_pr, text)
    return mention_reference.sub(lambda m: f"`{m.group(1)}`" if m.group(1) else m.group(), linked)


found = False
for i in range(0, len(fields), 4):
    full, short, subject, body = fields[i:i + 4]
    if re.match(r"^Release v[0-9]+\.[0-9]+\.[0-9]+", subject):
        continue
    commit = f"[`{short}`]({base}/commit/{full})"
    merge = re.match(r"^Merge pull request #([0-9]+) from .*", subject)
    if merge:
        number = merge.group(1)
        summary = next((line.strip() for line in body.splitlines() if line.strip()), subject)
        print(f"- {format_summary(summary)} ([#{number}]({base}/pull/{number}), {commit})")
    else:
        print(f"- {format_summary(subject)} ({commit})")
    found = True

if not found:
    print("- Maintenance release.")
label = f"{previous}...{tag}" if previous else tag
path = "compare" if previous else "commits"
print(f"\n**Full Changelog**: [`{label}`]({base}/{path}/{label})")
PY

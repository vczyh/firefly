#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { echo "Usage: $0 <version> [--dry-run] [--prerelease] [--universal] [--repo owner/repo]" >&2; }
(($#)) || { usage; exit 1; }
version=$1
shift
dry_run=false
prerelease=false
universal=false
repo=vczyh/firefly
while (($#)); do
    case "$1" in
        --dry-run) dry_run=true; shift ;;
        --prerelease) prerelease=true; shift ;;
        --universal) universal=true; shift ;;
        --repo)
            if (($# < 2)) || [[ -z "$2" || "$2" == --* ]]; then echo "Missing --repo value" >&2; exit 1; fi
            repo=$2
            shift 2 ;;
        *) usage; exit 1 ;;
    esac
done
bash scripts/validate-version.sh "$version"
[[ "$repo" =~ ^[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*$ ]] || { echo "Invalid repository" >&2; exit 1; }
[[ "${version%%+*}" != *-* ]] || prerelease=true
if ! $dry_run; then
    [[ -z "$(git status --porcelain)" ]] || { echo "Working tree must be clean." >&2; exit 1; }
    gh auth status
    git rev-parse --abbrev-ref HEAD | grep -qv '^HEAD$' || { echo "Check out a branch first." >&2; exit 1; }
    if git rev-parse --verify "refs/tags/v$version" >/dev/null 2>&1; then echo "Tag already exists" >&2; exit 1; fi
fi
package_args=(--version "$version")
if $universal; then package_args+=(--universal); fi
release_args=(release create "v$version" "dist/Firefly-$version.zip" "dist/Firefly-$version.dmg" dist/checksums.txt --repo "$repo" --title "v$version" --verify-tag)
if $prerelease; then release_args+=(--prerelease); fi
print_command() { printf '%q ' "$@"; printf '\n'; }
swift test
./scripts/package.sh "${package_args[@]}"
if $dry_run; then
    branch=$(git symbolic-ref --quiet --short HEAD || echo main)
else
    branch=$(git symbolic-ref --short HEAD)
fi
remote="https://github.com/$repo.git"
if [[ "$(git remote get-url --push origin 2>/dev/null || true)" == git@* ]]; then remote="git@github.com:$repo.git"; fi
annotation="Firefly v$version (published by scripts/release.sh)"
notes_file=$(mktemp)
trap 'rm -f "$notes_file"' EXIT
if $dry_run; then
    bash scripts/generate-changelog.sh "$version" HEAD --repo "$repo" > "$notes_file"
    echo "Dry run: tests and packaging completed; publishing steps:"
    printf 'printf "%%s\\n" %q > VERSION\n' "$version"
    print_command git add VERSION
    print_command git commit --allow-empty -m "Release v$version"
    print_command git tag -a "v$version" -m "$annotation"
    print_command git push --atomic "$remote" "$branch" "v$version"
    print_command gh "${release_args[@]}" --notes-file generated-changelog.md
else
    printf '%s\n' "$version" > VERSION
    git add VERSION
    git commit --allow-empty -m "Release v$version"
    git tag -a "v$version" -m "$annotation"
    bash scripts/generate-changelog.sh "$version" "v$version" --repo "$repo" > "$notes_file"
    git push --atomic "$remote" "$branch" "v$version"
    gh "${release_args[@]}" --notes-file "$notes_file"
fi

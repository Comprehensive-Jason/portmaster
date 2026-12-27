#!/usr/bin/env bash
# Picks the version to build and puts the fork's commits on top of the newest official release.
# Writes build=true|false, base=2.2.9, and version=2.2.9.1 to $GITHUB_OUTPUT.
set -euo pipefail
upstream=safing/portmaster
out=${GITHUB_OUTPUT:-/dev/stdout}

git fetch --quiet --no-tags "https://github.com/$upstream" 'refs/tags/v*:refs/tags/v*'
base=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD)
latest=$(gh api "repos/$upstream/releases/latest" --jq .tag_name)
[[ $latest =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::Unexpected upstream version: $latest"; exit 1; }
newest=$(printf '%s\n' "$base" "$latest" | sort -V | tail -1)

released=$(gh release list --limit 200 --json tagName --jq '.[].tagName' | grep -E "^fork-${newest#v}\.[0-9]+$" | sort -V | tail -1 || true)
if [[ ${GITHUB_EVENT_NAME:-} == schedule && -n $released ]]; then
  echo "Nothing to do: $released is already based on the newest official release."
  echo "build=false" >> "$out"
  exit 0
fi

if [[ $newest != "$base" ]]; then
  echo "Moving the fork from $base to $newest"
  if ! git rebase --onto "$newest" "$base"; then
    echo "::error::The fork's commits conflict with $newest. Rebase the fork branch by hand, see .github/README.md."
    git status --short
    exit 1
  fi
fi

version=${newest#v}.$(( ${released##*.} + 1 ))
{ echo "build=true"; echo "base=${newest#v}"; echo "version=$version"; } >> "$out"
echo "Building $version"

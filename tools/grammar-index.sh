#!/usr/bin/env bash
# Reads and replaces the grammar index installed servers download. It is the only asset of the
# release `grammar-index-<schema>`, whose URL stays the same across grammar and server releases.
#
#   tools/grammar-index.sh fetch FILE     # write the live index to FILE
#   tools/grammar-index.sh publish FILE   # make FILE the live index
#
# Needs gh (authenticated) and jq.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
schema=$(awk '$1 == "SCHEMA" && $2 == "=" {print $3; exit}' "$root/src/tree_sitter/grammar_packs.cr")
[[ $schema =~ ^[0-9]+$ ]] || { echo "grammar-index: no SCHEMA in src/tree_sitter/grammar_packs.cr" >&2; exit 1; }
tag=grammar-index-$schema
asset=grammar-packs.json
# The last release that carried the index itself; used until the first grammar release.
first=v0.13.0

# Sets *releases* to the published release tags and *source* to the one holding
# the current index: the stable release, else the newest dated one (an upload to
# the stable release failed), else $first. A failing request ends the script, so
# an outage is never taken for a missing index.
locate() {
  local held=false dated
  releases=$(cd "$root" && gh release list --exclude-drafts --limit 1000 --json tagName --jq '.[].tagName')
  if grep -qxF "$tag" <<< "$releases"; then
    held=$(cd "$root" && gh release view "$tag" --json assets \
      --jq "any(.assets[]; .name == \"$asset\" and .state == \"uploaded\")")
  fi
  if [[ $held == true ]]; then
    source=$tag
  else
    dated=$(grep '^grammars-' <<< "$releases" | sort -V | tail -n 1) || true
    source=${dated:-$first}
  fi
}

fetch() {
  locate
  (cd "$root" && gh release download "$source" --pattern "$asset" --output -) > "$1"
  echo "grammar-index: read from $source" >&2
}

publish() {
  local release live attempt
  release=$(jq -er '.release | select(startswith("grammars-"))' "$1") ||
    { echo "grammar-index: $1 is not the index of a grammar release" >&2; exit 1; }
  work=$(mktemp -d) # global: the trap runs after this function returns
  trap 'rm -rf "$work"' EXIT
  locate
  # A rerun of an old release must not take newer packs away.
  live=$source
  if [[ $source == "$tag" ]]; then
    fetch "$work/live.json"
    live=$(jq -er .release "$work/live.json")
  fi
  if [[ $live == grammars-* && $(printf '%s\n' "$live" "$release" | sort -V | tail -n 1) != "$release" ]]; then
    echo "grammar-index: $live is newer than $release" >&2
    exit 1
  fi
  if ! grep -qxF "$tag" <<< "$releases"; then
    (cd "$root" && gh release create "$tag" --target "$(git rev-parse HEAD)" --latest=false \
      --title "Grammar index (schema $schema)" \
      --notes "The index treesitter-lsp reads grammar packs from. Replaced by every grammars-* release; do not delete.")
  fi
  cp "$1" "$work/$asset"
  for attempt in 1 2 3 4 5 6; do
    (cd "$root" && gh release upload "$tag" "$work/$asset" --clobber) && break
    [[ $attempt == 6 ]] && exit 1
    sleep $((attempt * 10))
  done
  echo "grammar-index: $release is live" >&2
}

[[ $# == 2 && ($1 == fetch || $1 == publish) ]] || { echo "usage: tools/grammar-index.sh fetch|publish FILE" >&2; exit 2; }
"$1" "$(realpath -m "$2")"

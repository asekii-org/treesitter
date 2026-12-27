#!/usr/bin/env bash
# Builds the linux-x64 grammar packs of a grammar release here and uploads them, with their partial
# index, to its draft GitHub release. The grammars workflow builds the other platforms, waits for
# this index and merges it.
#
#   tools/release-local.sh [-j JOBS] [-w] grammars-YYYY.MM.DD[.N]
#
# -w waits up to 10 minutes for HEAD to reach origin/main (the pre-push hook in tools/git-hooks
# starts it this way when such a tag is pushed).
#
# Needs gh (authenticated), jq, crystal and the tools/grammars.sh requirements.
set -euo pipefail
shopt -s nullglob

platform=linux-x64
jobs=()
wait=0
while getopts j:w option; do
  case $option in
    j) jobs=(-j "$OPTARG");;
    w) wait=1;;
    *) exit 2;;
  esac
done
shift $((OPTIND - 1))
tag=${1-}
[[ $# == 1 && $tag =~ ^grammars-[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$ ]] ||
  { echo "usage: tools/release-local.sh [-j JOBS] [-w] grammars-YYYY.MM.DD[.N]" >&2; exit 2; }

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
[[ $(uname -sm) == "Linux x86_64" ]] || { echo "release-local: needs Linux x86_64" >&2; exit 1; }
head=$(git rev-parse HEAD)
[[ -z $(git status --porcelain --untracked-files=no) ]] || { echo "release-local: commit changes first" >&2; exit 1; }
for attempt in $(seq $((wait ? 60 : 1))); do
  git fetch -q origin
  git merge-base --is-ancestor "$head" origin/main && break
  ((attempt < wait * 60)) || { echo "release-local: push $head first" >&2; exit 1; }
  sleep 10
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
crystal build --release tools/release.cr -o "$work/release"

tools/grammar-index.sh fetch "$work/previous.json"
mapfile -t names < <("$work/release" grammar-matrix 1 --previous "$work/previous.json" --platform "$platform" | jq -r '.include[].names[]')
echo "release-local: $tag $platform: ${#names[@]} grammars changed since $(jq -r .release "$work/previous.json")"

mkdir -p "$work/packs"
index=$work/packs/grammar-packs-$platform-local.json
if ((${#names[@]})); then
  tools/grammars.sh "${jobs[@]}" install "${names[@]}"
  args=()
  for name in "${names[@]}"; do args+=(--grammar "$name"); done
  "$work/release" grammar-packs --output "$work/packs" --tag "$tag" --platform "$platform" "${args[@]}"
  mv "$work"/packs/grammar-packs-"$platform"-*.json "$index"
else
  printf '{"schema":1,"release":"%s","grammars":{}}\n' "$tag" > "$index"
fi

if ! gh release view "$tag" >/dev/null 2>&1; then
  gh release create "$tag" --draft --target "$head" --title "$tag" \
    --notes "Grammar packs for treesitter-lsp. Install them with \`treesitter-lsp grammar install NAME\`."
fi
# Uploads are idempotent, so a rerun continues where the last one stopped.
present=$(gh release view "$tag" --json assets --jq '.assets[].name')
for file in "$work"/packs/*.tar.gz "$index"; do
  name=$(basename "$file")
  [[ $name != *.json ]] && grep -qxF "$name" <<<"$present" && continue
  for attempt in 1 2 3 4 5 6; do
    gh release upload "$tag" "$file" --clobber && break
    [[ $attempt == 6 ]] && exit 1
    sleep $((attempt * 60))
  done
  sleep 1
done
if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null; then
  echo "release-local: uploaded; the grammars workflow of $tag picks them up"
else
  echo "release-local: uploaded; now push the tag: git tag -a $tag -m $tag $head && git push origin $tag"
fi

#!/usr/bin/env bash
# Creates versioned and latest standalone server artifacts and SHA-256 files.
set -euo pipefail
if [[ $# -ne 4 ]]; then
  echo "usage: tools/package-server.sh VERSION TARGET BINARY OUTPUT-DIRECTORY" >&2
  exit 2
fi
version=$1 target=$2
case $target in linux-* | darwin-*) ;; win32-*) ;; *) echo "unknown target $target" >&2; exit 2;; esac
binary_directory=$(cd "$(dirname "$3")" && pwd)
binary=$binary_directory/$(basename "$3")
mkdir -p "$4"
output=$(cd "$4" && pwd)
sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/treesitter-lsp/bin"
cp "$binary" "$stage/treesitter-lsp/bin/"
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cp "$project/LICENSE" "$stage/treesitter-lsp/LICENSE"
cp "$project/ext/tree-sitter/LICENSE" "$stage/treesitter-lsp/TREE-SITTER-LICENSE"
find "$(dirname "$binary")" -maxdepth 1 -type f \( -name '*.dll' -o -name '*.dylib' -o -name '*.so' -o -name '*.so.*' \) -exec cp {} "$stage/treesitter-lsp/bin/" \;
base=treesitter-lsp-$version-$target
latest=treesitter-lsp-latest-$target
while IFS= read -r library; do
  cp "$library" "$output/$base-$(basename "$library")"
done < <(find "$stage/treesitter-lsp/bin" -maxdepth 1 -type f \( -name '*.dylib' -o -name '*.dll' -o -name '*.so' -o -name '*.so.*' \) | LC_ALL=C sort)
if [[ $target == win32-* ]]; then
  raw=$base.exe
  cp "$binary" "$output/$raw"
  archive=$base.zip
  latest_archive=$latest.zip
  ARCHIVE_SOURCE=$(cygpath -w "$stage/treesitter-lsp") ARCHIVE_DEST=$(cygpath -w "$output/$archive") \
    powershell.exe -NoProfile -NonInteractive -Command 'Compress-Archive -Path (Join-Path $env:ARCHIVE_SOURCE "*") -DestinationPath $env:ARCHIVE_DEST -Force'
  cp "$output/$archive" "$output/$latest_archive"
else
  raw=$base
  cp "$binary" "$output/$raw"
  chmod 755 "$output/$raw"
  archive=$base.tar.gz
  latest_archive=$latest.tar.gz
  if [[ $(uname -s) == Darwin ]]; then
    COPYFILE_DISABLE=1 tar -C "$stage/treesitter-lsp" -czf "$output/$archive" .
  else
    tar -C "$stage/treesitter-lsp" --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner -czf "$output/$archive" .
  fi
  cp "$output/$archive" "$output/$latest_archive"
fi
(cd "$output" && sha256 "$raw" "$archive" "$latest_archive" > "$base.sha256")
(cd "$output" && sha256 "$latest_archive" > "$latest_archive.sha256")

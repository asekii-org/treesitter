#!/bin/sh
# Installs the latest standalone treesitter-lsp release without a compiler.
set -eu
repository=${TREESITTER_LSP_REPOSITORY:-https://github.com/asekii-org/treesitter}
prefix=${PREFIX:-$HOME/.local}
case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) printf 'Unsupported operating system; use the release archive for your platform.\n' >&2; exit 1 ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x64 ;;
  arm64 | aarch64) arch=arm64 ;;
  *) printf 'Unsupported processor architecture: %s\n' "$(uname -m)" >&2; exit 1 ;;
esac
target=$os-$arch
base=$repository/releases/latest/download
archive=treesitter-lsp-latest-$target.tar.gz
temporary=$(mktemp -d "${TMPDIR:-/tmp}/treesitter-lsp.XXXXXX")
trap 'rm -rf "$temporary"' EXIT HUP INT TERM
printf 'Downloading treesitter-lsp for %s...\n' "$target"
curl -fL --retry 3 "$base/$archive" -o "$temporary/$archive"
curl -fL --retry 3 "$base/$archive.sha256" -o "$temporary/$archive.sha256"
expected=$(awk 'NR == 1 {print $1}' "$temporary/$archive.sha256")
case "$expected" in
  *[!0-9a-f]* | '') printf 'Invalid release checksum.\n' >&2; exit 1 ;;
esac
[ "${#expected}" -eq 64 ] || { printf 'Invalid release checksum.\n' >&2; exit 1; }
if command -v sha256sum >/dev/null 2>&1; then
  actual=$(sha256sum "$temporary/$archive" | awk '{print $1}')
else
  actual=$(shasum -a 256 "$temporary/$archive" | awk '{print $1}')
fi
[ "$actual" = "$expected" ] || { printf 'Server checksum mismatch.\n' >&2; exit 1; }
mkdir -p "$prefix"
tar -xzf "$temporary/$archive" -C "$prefix"
printf 'Installed %s. Add %s to PATH if needed.\n' "$prefix/bin/treesitter-lsp" "$prefix/bin"
printf 'Install grammars with: treesitter-lsp grammar install c cpp python\n'

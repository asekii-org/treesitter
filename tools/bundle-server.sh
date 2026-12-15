#!/usr/bin/env bash
# Bundles non-system runtime libraries next to a built server.
set -euo pipefail
binary=${1:?usage: tools/bundle-server.sh path/to/treesitter-lsp}
directory=$(dirname "$binary")
case "$(uname -s)" in
Darwin)
  queue=("$binary")
  seen=()
  while (("${#queue[@]}")); do
    file=${queue[0]}
    queue=("${queue[@]:1}")
    [[ " ${seen[*]-} " == *" $file "* ]] && continue
    seen+=("$file")
    while read -r dependency; do
      [[ $dependency == /* ]] || continue
      [[ $dependency == /usr/lib/* || $dependency == /System/* ]] && continue
      base=$(basename "$dependency")
      copied=$directory/$base
      if [[ ! -f $copied ]]; then
        cp "$dependency" "$copied"
        chmod 755 "$copied"
        install_name_tool -id "@rpath/$base" "$copied"
        queue+=("$copied")
      fi
      install_name_tool -change "$dependency" "@rpath/$base" "$file" 2>/dev/null || true
    done < <(otool -L "$file" | tail -n +2 | awk '{print $1}')
  done
  install_name_tool -add_rpath @executable_path "$binary" 2>/dev/null || true
  while IFS= read -r library; do
    install_name_tool -add_rpath @loader_path "$library" 2>/dev/null || true
    codesign --force --sign - "$library" 2>/dev/null || true
  done < <(find "$directory" -name '*.dylib' -type f)
  codesign --force --sign - "$binary" 2>/dev/null || true
  ;;
MINGW* | MSYS* | CYGWIN*)
  queue=("$binary")
  seen=()
  while (("${#queue[@]}")); do
    file=${queue[0]}
    queue=("${queue[@]:1}")
    [[ " ${seen[*]-} " == *" $file "* ]] && continue
    seen+=("$file")
    while read -r dependency; do
      [[ $dependency == /* ]] || continue
      [[ $dependency == /[cC]/[wW][iI][nN][dD][oO][wW][sS]/* ]] && continue
      [[ -f $dependency ]] || continue
      copied=$directory/$(basename "$dependency")
      if [[ ! -f $copied ]]; then
        cp "$dependency" "$copied"
        queue+=("$copied")
      fi
    done < <(ldd "$file" | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^\//) print $i}')
  done
  ;;
Linux)
  command -v patchelf >/dev/null
  queue=("$binary")
  seen=()
  while (("${#queue[@]}")); do
    file=${queue[0]}
    queue=("${queue[@]:1}")
    [[ " ${seen[*]-} " == *" $file "* ]] && continue
    seen+=("$file")
    while read -r dependency; do
      [[ $dependency == /* && -f $dependency ]] || continue
      base=$(basename "$dependency")
      case $base in
      libc.so.* | libm.so.* | libdl.so.* | libpthread.so.* | librt.so.* | libresolv.so.* | libnsl.so.* | ld-linux*) continue ;;
      esac
      copied=$directory/$base
      if [[ ! -f $copied ]]; then
        cp "$dependency" "$copied"
        chmod 755 "$copied"
        queue+=("$copied")
      fi
    done < <(ldd "$file" | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^\//) print $i}')
  done
  patchelf --set-rpath '$ORIGIN' "$binary"
  while IFS= read -r library; do
    patchelf --set-rpath '$ORIGIN' "$library"
  done < <(find "$directory" -name '*.so*' -type f)
  ;;
esac

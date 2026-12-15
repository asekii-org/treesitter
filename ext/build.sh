#!/bin/sh
# Compiles the vendored Tree-sitter runtime (ext/tree-sitter/src/lib.c) into one object when it is missing or older
# than its sources, and prints the object's path for the linker. Runs at link time through `LibTreeSitter`'s
# `@[Link]`; set CC to choose the compiler. Uses the compiler flags of the upstream Makefile.
set -eu

ext=$(cd "$(dirname "$0")" && pwd)
source=$ext/tree-sitter
object=$ext/tree-sitter.o
system=$(uname -s)
case $system in
MINGW* | MSYS* | CYGWIN*) default_compiler=cl ;;
*) default_compiler=cc ;;
esac
compiler=${CC:-$default_compiler}

if [ ! -f "$object" ] || [ -n "$(find "$source" -type f -newer "$object" | head -n 1)" ]; then
  temporary=$object.$$
  trap 'rm -f "$temporary"' EXIT
  case $(basename "$compiler") in
  cl | cl.exe)
    "$compiler" /nologo /c /O2 /std:c11 /D_CRT_SECURE_NO_WARNINGS \
      /I"$(cygpath -w "$source/src")" /I"$(cygpath -w "$source/include")" \
      "$(cygpath -w "$source/src/lib.c")" /Fo"$(cygpath -w "$temporary")" >&2
    ;;
  *)
    "$compiler" -c -O3 -std=c11 -fPIC -fvisibility=hidden -D_POSIX_C_SOURCE=200112L -D_DEFAULT_SOURCE \
      -I"$source/src" -I"$source/include" "$source/src/lib.c" -o "$temporary" >&2
    ;;
  esac
  mv -f "$temporary" "$object"
fi

case "$system" in
MINGW* | MSYS* | CYGWIN*)
  cygpath -w "$object"
  ;;
*)
  printf '%s\n' "$object"
  ;;
esac

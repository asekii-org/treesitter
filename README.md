# treesitter

Crystal bindings to the [Tree-sitter](https://tree-sitter.github.io) C library: grammars loaded from shared libraries at run time, incremental parsing from a string or a chunked reader, syntax nodes and tree cursors, queries with the common predicates, syntax highlighting with locals and injections, code navigation tags, language detection and query tests, and `treesitter-lsp`: one language server for every Tree-sitter grammar.

## Requirements

- Crystal 1.22 or newer
- A C compiler (`cc`, or `CC`): the Tree-sitter runtime (v0.25.2) is vendored in `ext/tree-sitter` and compiled on the first build that links it
- Grammars as shared libraries, for example built by `tools/grammars.sh` (see the [grammar registry guide](guides/grammar_registry.rst)), installed by nvim-treesitter, or built with `tree-sitter build`

## Installation

```yaml
dependencies:
  treesitter:
    github: asekii-org/treesitter
```

```crystal
require "treesitter"
```

## Usage

```crystal
json   = TreeSitter::Language.load("/usr/lib64/libtree-sitter-json.so", "json")
parser = TreeSitter::Parser.new(json)
text   = %({"a": [1, 2]})
tree   = parser.parse(text)

root = tree.root
root.type                                  # => "document"
pair = root.named_child(0).not_nil!.named_child(0).not_nil!
pair.field("key").not_nil!.range           # => 1...4
pair.field("value").not_nil!.start_point   # => TreeSitter::Point.new(0, 6)
```

## Language server

`treesitter-lsp` loads grammars at run time (`Language.load`) and reads their query files, so any language whose
grammar and queries are installed gets diagnostics, semantic tokens, folding, document and workspace symbols,
definitions and references across files, hovers, call hierarchy, highlights and renames, selection ranges and
indentation, with no per-language code.

```sh
shards build --release treesitter-lsp   # bin/treesitter-lsp
treesitter-lsp [--stdio] [--queries DIR]...
```

The server speaks LSP over standard input and output. `--queries DIR` (repeatable) is searched for query files before
the installed ones. Grammars and queries are installed with `tools/grammars.sh install [NAME...]`.

In Claude Code, with `treesitter-lsp` on the `PATH`, the plugin installs from this repository's marketplace:

```
/plugin install treesitter-lsp --marketplace asekii-org/treesitter
```

As a library:

```crystal
require "treesitter/lsp"

exit TreeSitter::LSP::Server.new(STDIN, STDOUT, query_directories: ["/path/to/queries"]).run
```

`Server#run` answers messages until `exit` or the end of the input and returns 0 after a `shutdown` request, else 1.

## Guides

- [Parsing](guides/parsing.rst): loading languages, parsing and reparsing after
  edits, nodes, cursors, language tables and memory allocation
- [Queries](guides/queries.rst): query files, queries, captures and predicates
- [Highlighting and tags](guides/highlighting.rst): highlighting with locals
  and injections, code navigation tags and `tree-sitter.json` configurations
- [Editor support](guides/editor_support.rst): `treesitter/ide` file type
  detection, folds, locals and indentation
- [Crystal grammars](guides/crystal_grammars.rst): the bundled pure-Crystal
  grammars, converting a `parser.c` to Crystal and typed nodes
- [Testing](guides/testing.rst): query tests and the spec fixture
- [Grammar registry](guides/grammar_registry.rst): building and installing
  grammars and their queries with `tools/grammars.sh`
- [Language server](guides/features.rst): the requests and the queries they come
  from, positions, grammar selection, query directories and workspace symbols
- [VSCodium / VS Code](guides/vscode.rst): the client extension, its settings
  and integration checks
- [Claude Code](guides/claude_code.rst): the plugin, its marketplace and its
  file extensions
- [pi](guides/pi.rst): the extension's tools, problems after edits, settings
  and checks

## License

MIT. The vendored Tree-sitter runtime keeps its MIT license in `ext/tree-sitter/LICENSE` (its Unicode headers: `ext/tree-sitter/src/unicode/LICENSE`). The bundled JSON grammar keeps its own MIT license in `spec/fixtures/json/LICENSE`. The tags queries taken from aider keep their Apache License 2.0; see `languages/LICENSE.md`.

# treesitter

Crystal bindings to libtree-sitter (namespace `TreeSitter`): grammars loaded
from shared libraries at run time, incremental parsing (UTF-8, UTF-16 or a
custom decoder), syntax nodes and `TreeCursor`, language tables, queries with
the common predicates, `Highlighter` (locals, injections), `TagsConfiguration`,
`LanguageConfiguration` (tree-sitter.json, detection) and `Assertion` (query
tests), plus the `treesitter-lsp` language server (`TreeSitter::LSP`). Crystal >= 1.22 and a C compiler (`cc`,
or `CC`): the Tree-sitter runtime v0.25.2 is vendored in `ext/tree-sitter`
and compiled to `ext/tree-sitter.o` when a program links it; no system
libtree-sitter is used. Installed query files are found with
`TreeSitter::Queries.read(language, kind)` (Neovim layout, `; inherits:` and
`; extends`); `LanguageConfiguration#query(kind)` reads a grammar
repository's. A custom allocator can be set with `TreeSitter.allocator=`.
The full API is in `guides/` (index in `README.md`). Every guide starts with a
comment holding `title`, `description` and `tags` as YAML front matter.

## Install and require

```yaml
dependencies:
  treesitter:
    github: asekii-org/treesitter
```

```crystal
require "treesitter"          # bindings
require "treesitter/fixture"  # specs only: bundled json, tree and scanned grammars
require "treesitter/languages/crystal_doc" # crystal_doc grammar in pure Crystal
require "treesitter/languages/tree"        # tree grammar in pure Crystal
require "treesitter/ide"                 # FileType, Folds, Locals, Indents, Diagnostics,
                                         # Outline, SelectionRanges, Index
require "treesitter/grammar_packs"       # GrammarPacks: install prebuilt grammars
require "treesitter/lsp"                 # TreeSitter::LSP::Server (also requires ide)
```

`TreeSitter::Grammars::CrystalDoc.language` returns the `crystal_doc`
grammar (Crystal doc-comment markup; root node `document`) and
`TreeSitter::Grammars::Tree.language` the `tree` grammar (directory-tree
listings), without a grammar `.so`.

Convert a grammar's generated `parser.c` to Crystal:

```sh
crystal run src/generate.cr -- [--require PATH] [--module NAME] [--scanner scanner.c] parser.c out.cr
crystal run src/node_types.cr -- [--require PATH] node-types.json Module::Name out.cr
```

The output defines `TreeSitter::Grammars::<Name>.language`. `--require`
(default `treesitter`) is the path the output requires for this shard.
`--scanner` is required for a grammar with an external scanner; the output
compiles it (`.c` with `CC`, `.cc`/`.cpp` with `CXX` and `-lstdc++`) to
`<scanner>.o` next to the source at link time (again when the source or a
header beside it or in `tree_sitter/` is newer), found relative to the output
file. `node_types.cr` writes one struct per named node type (`TYPE`,
`.from?`, field methods, `children`), supertype aliases (colliding constant
names get a numeric suffix: `_expression` → `Expression`, `expression` →
`Expression2`), `AnyNode` and
`Module::Name.wrap(node)`.

## Installing grammars

`tools/grammars.yml` is the grammar registry; `tools/grammars.sh` builds its
entries into `~/.local/lib` with the platform library name (found by
`Language.load(name)`) and copies the shard's `languages/<name>/queries/` to
`${XDG_DATA_HOME:-~/.local/share}/tree-sitter/queries/<name>/`.

```sh
tools/grammars.sh install [NAME...]   # all, or NAME plus its `requires`
tools/grammars.sh install path/to/dir # grammars of a local checkout
tools/grammars.sh list [NAME...]      # NAME REGISTRY INSTALLED STATUS
tools/grammars.sh fetch [NAME...]     # download sources into the cache only
tools/grammars.sh sync                # regenerate the shard's queries/
tools/grammars.sh -f -j 2 install X   # force rebuild, 2 parallel builds
tools/grammars.sh -r other.yml list   # another registry
```

- Needs Linux, macOS or Windows with bash 4.3+, git, `CC`/`CXX` (default `cc`/`c++`),
  nm, sha1sum or shasum and mikefarah/yq v4 (flock is used when available; the
  Python `yq` is rejected); `generate: true` entries also need `npx` and `npm`
  (`tree-sitter-*` packages a `grammar.js` requires are installed first,
  without install scripts). Grammars compile without ccache.
- Entry keys: `url`, `revision` (commit or tag), `location` (dir holding
  `src/`), `generate`, `queries` (dir in the grammar repo), `requires`,
  `local`. An entry without `url` installs queries only.
- `local: true` (no `url`): the grammar lives in the shard at
  `languages/<name>/` (`grammar.js`, committed generated `src/`,
  `custom/` queries, `test/corpus/`). `install` builds a copy (regenerated first
  with `generate: true`); its revision (`list`: `local:<digest>`) is a digest
  of `grammar.js` and `src/`, so edits make it `outdated`. `sync` takes its
  queries only from its `custom/`, never the shared nvim-treesitter or Helix
  ones. `gitignore` is local: sections
  (lines up to a blank line), path `segment`s, `globstar` vs
  `invalid_globstar`, `escape` vs `redundant_escape`, `trailing_space`;
  its queries add folds, section tags and `diagnostics.scm`.
- `diagnostics.scm` (gitignore, gitattributes, crystal, lua) captures
  `@diagnostic.error|warning|information|hint` (bare `@diagnostic`: warning)
  with `(#set! message "...")`; treesitter-lsp publishes them.
- The shard's `languages/<name>/` holds per language (grammar name): `queries/`
  (generated by `sync`; what `install` copies, without it the installed
  queries are kept), `custom/` (hand-kept query files), a local grammar's
  sources, and a pure-Crystal grammar `<name>.cr`. `sync` regenerates every
  `languages/*/queries/` from the shared
  `queries` source (nvim-treesitter, `<queries.path>/<name>`), the entry's
  `queries` dir, the grammar repo's `tags.scm` when none of those has one,
  then `languages/<name>/custom/` file by file, then the shared `tags`
  source (Helix, `<tags.path>/<name>/tags.scm`, dashes and dots as
  underscores) where still no `tags.scm` exists, except `tags.exclude` and
  files inheriting from a language without tags or local grammars. Edit queries in
  `languages/<name>/custom/`, not in `queries/`: `sync` overwrites `queries/`.
- Downloaded repos stay in `${XDG_CACHE_HOME:-~/.cache}/treesitter/git` with
  registry revisions pinned (`refs/pins/<rev>`), so rebuilds work offline.
- An `install` argument containing `/` is a grammar checkout: the grammars
  in its `tree-sitter.json` are built from disk with its `queries/`, always
  rebuilt and not recorded, so `list` (entries only) reports a registry
  entry of that name as missing. `crystal_doc` (shpeckman/tree-sitter-crystal-doc)
  and `tree` (shpeckman/tree-sitter-tree) are installed this way; neither
  is in the registry.
- The entry name must match the library's `tree_sitter_<name>` function
  (case matters: `COBOL`); the build fails otherwise.
- `install` skips grammars whose state file
  (`${XDG_STATE_HOME:-~/.local/state}/treesitter/<name>`, "grammar-rev
  query-digest") matches the registry and `languages/<name>/queries/`; `-f` rebuilds. Installed
  queries edited since are listed `modified` and kept until `-f`. Exit status is 1 when
  any build fails; the end of each failed build log is printed.
- nvim-treesitter queries use `#lua-match?`, `#set!` and `; inherits:`.
- Default `-j` is the CPU count capped at one job per 3 GiB of
  `MemAvailable`; a large `parser.c` takes up to 3 GiB to compile, so a
  higher `-j` can exhaust memory.

## Gotchas

- Offsets are UTF-8 byte offsets. A `Point` is a zero-based row and a byte
  column, not a character column.
- `Language.load(name)` searches `Language.directories` for
  `libtree-sitter-<name>.so`/`<name>.so` on Linux, `.dylib` plus legacy `.so`
  names on macOS, and `tree-sitter-<name>.dll`/`<name>.dll` on Windows; dashes
  in *name* become underscores in the entry symbol. ABI must be 13 to 15.
- `Tree#edit` must describe a change that already happened to the text,
  with bytes and points, before the tree goes back to `Parser#parse` as the
  old tree. Nodes of a tree go stale when it is edited.
- The chunked reader gets `(byte, point)`; a block with only `|byte|` works
  too. Each returned chunk must stay unchanged until the next call; an empty
  slice ends the text.
- `parse(old, cancel:)` and `parse(text, timeout:)` return `nil` when
  stopped; the next parse starts over.
- `Parser#included_regions=` stays in effect for every following parse
  until set to `[]`.
- `Tree#changed_regions(old)` omits text edited without a change in
  structure: also refresh the edited lines.
- `Query#each_capture` yields captures in text order; `#each_match` whole
  matches. A range limits a run: `Range(Int32, Int32)` for bytes or
  `Range(Point, Point)` for points, exclusive or inclusive.
- `Query#match_limit=` (`nil` for the library's limit) caps matches in
  progress; `#exceeded_match_limit?` reports the last run only, so read it
  right after the run.
- Predicates supported: `eq?`, `match?`/`vim-match?` (PCRE), `lua-match?`,
  `any-of?`, Helix's `kind-eq?` (node type), `same-line?` (start rows) and
  `one-line?`, Neovim's `has-ancestor?`/`has-parent?` (node types) and
  `contains?` (substring), and their `not-` forms. A quantified capture passes when all
  its nodes pass; `any-eq?`, `any-match?`, `any-vim-match?`, `any-lua-match?`
  (and `any-not-…`) pass when one does. A capture missing from the match
  passes.
  Directives (`#set!`, `#make-range!`), unknown predicates and a `#match?`
  whose expression does not compile are skipped, as if absent.
  `Query#predicate(name) { |nodes, arguments, source| Bool }` evaluates a
  predicate (unknown or built-in, e.g. `"is?"`) in later runs; *nodes* are
  those of its first capture in the match, `[]` when none.
  `Query#properties(pattern)` holds the `#set!` key → value (`""` without a
  value); `#properties(pattern, capture)` adds `(#set! @capture key value)`
  overrides. A capture value is stored as `"@name"`.
- `TreeSitter::Source` (`text(from, to)` by bytes) feeds predicate text;
  include it in a line buffer to avoid building the whole document. A
  `String` argument is wrapped in `StringSource`.
- `Parser` is not thread-safe; use one per fiber that parses. The `decoder:`
  of a parse is held in a thread-local while it runs.
- `parser.print_dot_graphs(file)` duplicates the descriptor; the runtime
  closes the duplicate. The default included region ends at `Int32::MAX`.
- `Node#edit(edit)` returns the adjusted node; the receiver is unchanged.
- `TreeCursor` never leaves the node it started on; `goto_*` return `Bool`,
  `goto_first_child_for` the child index or `nil`. `#dup` keeps the starting
  node.
- `Query#each_capture`/`#each_match` take `containing:` (captured nodes must
  lie inside; emulated, the runtime 0.25 has no containing range), and
  `max_start_depth=`, `timeout=` (then `timed_out?`) apply to later runs.
  `#is?`/`#is-not?` do not filter in `Query` unless registered with
  `Query#predicate`; `Highlighter` filters `local`: a `@local.definition` or
  a reference that resolves to one.
- `Highlighter`: per node, the pattern with the highest `(#set! priority N)`
  wins (default 100, last on a tie, as in Neovim). `Highlighter::Start#conceal` and `#url`
  carry that pattern's `conceal`/`url` (`(#set! @a url @b)` → text of `@b`).
- `Queries.directories` defaults to `${XDG_DATA_HOME:-~/.local/share}/tree-sitter/queries`;
  the first directory holding `<language>/<kind>.scm` wins, later ones with
  `; extends` append. `; inherits: (x)` applies only to the language read,
  not when inherited. `Queries.read`/`.paths` take directories as an
  optional third argument instead of the global list.
  `HighlightConfiguration.load(name, names)` combines
  `Language.load` and `Queries.read`.
- `TreeSitter.allocator=` must run before any `Parser`, `Query`,
  `TreeCursor` or `Language#valid_symbols`; procs must not be closures, raise
  or return null.
- `Highlighter` applies `(#offset! @injection.content sr sc er ec)` (Neovim
  row/column deltas) to injected text; other directives are ignored there.
  Overlapping regions of a combined injection are merged.
- `#strip!` regexes (tags) are multiline without dotall; an invalid one raises
  `TreeSitter::Error` from `TagsConfiguration.new`. A tags pattern without
  `@name` (Helix style) uses the tagged node as the name, so `Tag#range`
  equals `#name_range`. Aider-style `@name.definition.<kind>` and
  `@name.reference.<kind>` captures are the name and give the kind; the tagged
  node is the pattern's `@definition.<kind>`/`@reference.<kind>`, else the name.
  `#strip!` on the name capture changes `Tag#name` only (`#name_range` still
  covers the stripped text); a name stripped to nothing gets no tag.
- `Language#symbol_name`, `#symbol_type` return `nil` and `#subtypes` `[]`,
  `#next_state` 0 for out-of-range ids. `Language::ERROR_SYMBOL` (65535) is
  `"ERROR"`; `symbol("ERROR")` returns it, other unknown names `nil`.
- `Highlighter#highlight` returns all events at once; `Text` events carry
  byte ranges of the source. `HighlightConfiguration#configure` must run
  before highlighting, else nothing is highlighted.
- `treesitter/ide`: `Locals` and `Indents` hold nodes of one tree; rebuild them after each parse. `Indents#indent` is a display width (tabs to *tabstop*), `nil` to keep the line. `Indents` needs the convention of its query (nvim-treesitter or Helix); `FileType` extensions have no dot; `FileType.detect` gives a `.scm` file below a `queries` directory `query`, other `.scm` files `scheme`. `FileType.detect` matches trailing paths (also `register(paths:)`) by whole parts after file names: `.git/config` and `~/.config/git/config` are `git_config`, `.git/info/exclude`, `.git/info/sparse-checkout` and `~/.config/git/ignore` `gitignore`. `Indents.new(query, root, source, lines)` reads lines without copying them (each may keep `"\n"`): keep them unchanged while the `Indents` is used. Override `Indents#display_column(row, byte)` to measure wide characters for Helix `@align` anchors. `Locals#references` joins definitions of one name in one scope (a redefinition finds all occurrences). The LSP features are plain-typed here, byte offsets throughout: `Diagnostics.collect(root, source, query, syntax_errors: :error | nil, limit: 100)` → `Array(Diagnostic)` (range, `Diagnostic::Severity` = LSP values, message); `Outline.build(tree, source, tags:, locals:)` → nested `Outline(tag, children)`, `Outline.tags`/`.definitions` flat (`nil` without both queries); `SelectionRanges.at(root, byte)` innermost first; `Folds.rows(root)` without a query; `Indents.reindent(query, root, text, row, ...)` → `TextEdit(range, text)` for the leading blanks, or `nil`. `Locals#rename(node, name)` → `Array(TextEdit)?` (`nil` when the name has no definition). `Index#rename(entry, byte, name)` → `Hash(Entry, Array(TextEdit))?` over every `#references` occurrence, unlimited; `Index#rename_range(entry, byte)` → the name's range when renamable. Cross-file renames match names by text, like references. `Index.new(roots) { |grammar_name| Index::Configuration? }` (block result cached per name): call `#open(path, configuration, tree, source, locals = nil)` after each reparse (same tree → same entry, tags computed lazily) and `#close(path)`; queries need an open entry (`#definitions/#references/#hover/#call_targets(entry, byte)`); `#incoming_calls(name)`, `#outgoing_calls(entry, range)`, `#symbols(query)`, `#definitions(name)`, `#entry(path)`. Searches visit the files closest to the document first and stop at `#max_files`, `#max_bytes` (also bounds the file cache) or `#max_time` (`#truncated?`); renames ignore `#max_time` and raise `Error` when truncated. Calls are `@reference.call` tags. Names match across files by text; a locals definition that is not also a tags definition stays local to its document.
- `Assertion.parse` treats nodes whose type contains `comment` as comments.
  `Tree#copy` is cheap and independent.

## Language server

```sh
shards build --release treesitter-lsp   # bin/treesitter-lsp
treesitter-lsp [--stdio] [-q|--queries DIR]... [-v|--version] [-h|--help]
treesitter-lsp grammar list [--available] [--json]
treesitter-lsp grammar install (NAME... | --all) [--index URL] [--force]
treesitter-lsp grammar update [NAME...] [--index URL]
```

`TreeSitter::GrammarPacks::Installer.new(index_url = GrammarPacks.default_index, library_directory, query_directory, state_directory, platform)` is the same installer as a library: `#list(available = false)`, `#installed`, `#install(names, force = false)`, `#install_all(force = false)` (block form yields failures, else raises `GrammarPacks::Error` naming them), `#update(names = [])` return `Array(Status)` (`name`, `status : GrammarPacks::State` — `Installed Broken Unmanaged Available Current Update Unavailable`, `installed`, `revision`, `platform`, `dependencies`); JSON output writes the state lowercase. Errors are `GrammarPacks::Error < TreeSitter::Error`. `TreeSitter::VERSION` is the shard version (`LSP::VERSION` equals it); the default index is the `grammar-index-<SCHEMA>` release's, whatever the shard version. The server installs verified, platform-specific grammar/query archives listed in that `grammar-packs.json`; `TREESITTER_LSP_GRAMMAR_INDEX` overrides the index. Installs validate server compatibility, ABI, byte size and SHA-256, include query-inheritance dependencies and replace managed files atomically. `tools/release.cr` builds/merges pack and server indexes; `v*` tags run `.github/workflows/release.yml` (servers, VSIX files), `grammars-YYYY.MM.DD[.N]` tags `.github/workflows/grammars.yml` (changed packs, then the live index through `tools/grammar-index.sh`; never GitHub's latest release). `servers` in `tools/grammars.yml` is the server range the index accepts (`maximum` excluded); a `v*` release fails when the live index excludes it. `tools/install.sh` and `tools/install.ps1` install the standalone server. linux-x64 grammar packs are built locally by `tools/release-local.sh TAG`; the push rules (`pushes`) of `tools/ci.json`, enabled per clone with `packager hook install --rules --config tools/ci.json --jobs 3` (Packager >= 0.13; leave `core.hooksPath` unset, it would switch off the hooks in `.git/hooks`) first run the `ci` workflow for every pushed branch and tag and stop the push on failure (by hand: `packager run ci --config tools/ci.json --jobs 3`), then run the `grammar-packs` workflow in the background (log in `.git/packager-push.log`) once a pushed `grammars-*` tag is on the remote; `.github/workflows/grammars.yml` waits up to 60 minutes for its upload. The workflow sets the VS Code extension's version from the tag.

`TreeSitter::LSP::Server.new(input, output, query_directories)` answers LSP over a pair of IOs; `#run` returns 0
after a `shutdown` request, else 1. Features come from installed queries, not language code; the feature table and
editor setup are in `guides/features.rst`, `guides/vscode.rst`, `guides/claude_code.rst` and `guides/pi.rst`. Editor
clients: `editors/vscode` (VSCodium/VS Code, `vscode-languageclient`) and `editors/agents`, one package for both
agents: `.claude-plugin/plugin.json` + `.lsp.json` + `claude/` (Claude Code plugin and mod, listed by the root
`.claude-plugin/marketplace.json`), `pi/` (pi extension; the root `package.json` is its pi package manifest),
`shared/` (host-independent LSP client, navigation formatting, grammar table) and `skills/treesitter-queries`
(both). Checks: `node editors/agents/pi/tests/run.ts` from the root; `claude plugin validate .` and
`claude plugin test .` in `editors/agents`.

### Language server gotchas

- `Languages#[]?` logs a grammar that fails to load once and caches the `nil`.
- A rejected query is `nil` and is logged once.
- Highlights work within one document only and need a `locals.scm`. Renames, definitions, references, hovers
  and the call hierarchy also match `tags.scm` names across files by text only; calls are `@reference.call`
  references (tag kind `call`). A name whose `locals.scm` definition is no tags definition stays local.
- `documentSymbol` uses `tags.scm` definitions; without a `tags.scm` it lists
  the `locals.scm` definitions (except parameters, imports and labels),
  each spanning the node holding its name. A tags definition without
  `@name` (Helix style) likewise spans the node enclosing its name.
- The workspace index walks the workspace folders (`workspaceFolders`, else `rootUri`, else `rootPath`), skipping
  symbolic links, hidden directories, `node_modules` and files over 1 MiB, and caches each file's tags by
  modification time and each open document's by parse. It searches from the open file's directory outwards within the
  `Index` limits (50000 files, 64 MiB, 5 seconds), so a home directory as workspace cannot block the server; a rename
  that would miss files is an error. `workspace/symbol` matches names by case-insensitive
  subsequence and returns at most 500 symbols.
- Empty strings in `initializationOptions.queryDirectories` are ignored (an unset plugin option).
- `initializationOptions.diagnostics` sets the syntax-error severity: `error` (default), `warning`, `information`,
  `hint` or `off`; an empty string keeps the default, an unknown value is logged. An `ERROR` node with errors inside
  is reported by those, so a whole-file recovery (braces split across `#ifdef` branches) is not underlined entirely.
- A `diagnostics.scm` query adds a diagnostic per `@diagnostic.<severity>` capture (bare `@diagnostic`: warning)
  with the pattern's `(#set! message "...")`, whatever `initializationOptions.diagnostics` says; the pi extension
  reports both kinds as problems.
- The Claude Code plugin's `.lsp.json` covers the extensions `FileType` knows for the grammars of `tools/grammars.yml`, installed or not. Claude Code picks a server by file extension only (a `.bashrc` has none),
  so the mod (`claude/hooks/lsp.ts`) answers `LSP` tool calls for files without an extension from its own server
  (`$.process.open`), except `workspaceSymbol`. Regenerate it with
  `crystal run editors/agents/generate.cr` from the repository root; it skips the official LSP plugins'
  extensions unless `--include .EXT`.
- Semantic token types come from `SemanticTokens::MAP`. A highlight name with no entry, or one mapped to `nil` (punctuation), produces no token.
- VS Code shows the semantic tokens of the best-matching provider only, so a language extension's provider hides the client's. The client's exports have `semanticTokens(document)` (absolute `[line, column, length, typeName, modifierNames]`, or `undefined`) for such an extension to merge; see `guides/vscode.rst`.
- `run.sh` calls the Electron binary `/usr/share/codium/codium` and unsets `VSCODE_IPC_HOOK_CLI`. Otherwise the `codium` launcher can hand off to a running editor and exit 0 without running the tests.
- The pi extension sends each file's text from disk (`didOpen`, then a full-text `didChange` when it differs) before
  every request, with an empty `languageId` so the server detects the grammar from the path and first line. Positions
  are UTF-16 (JavaScript string indices), the server's default. Its settings are environment variables
  (`TREESITTER_LSP`, `TREESITTER_LSP_QUERIES`): pi settings have no extension keys.
- `editors/agents/pi` and `shared` run under pi's jiti and under Node's type stripping (`pi/tests/run.ts`): imports
  keep the `.ts` extension, types are imported with `import type`, and TypeScript-only syntax (enums, parameter
  properties) is unusable. `shared/` also runs in the Claude mod, which has no Node: no `node:` imports, `Buffer`,
  `setTimeout` or `process`; host services come through `Host` (`spawn`, `readFile`, `sleep`).
- The mod's grammar commands are `command.run` hooks on the markdown commands `claude/commands/*.md`
  (`/treesitter-lsp:grammars|install|update`); a mod command name cannot hold the plugin prefix. `grammars` opens the
  pane `treesitter-grammars` (`claude/hooks/pane.ts`); install and update run in the background with a `Placed` row
  (`jobs.ts`); when `$.ui.open`/`$.ui.place` report `isPlaced: false` the command answers with text in the
  foreground. Mounted drawings in tests need `ui.redraw()` after a state change. Missing-server and missing-grammar
  notices are toasts; a missing server also gets an `AbovePrompt` band (`band.ts`) until hidden for the load; a
  grammar is warned once per transcript (`$.state` `treesitter-lsp.warned`).
- `editors/agents/.claude-plugin/types/` is written by Claude Code when it loads the mod and is ignored by git.
- `/project:package` must bump `shard.yml` and `editors/agents/.claude-plugin/plugin.json`: list both in
  `version_files` of the untracked `.claude/.project.json`. Claude Code caches the plugin by that version, so plugin
  changes reach users only with a release.
- `require "treesitter/fixture"` compiles the bundled json grammar for specs of a server.

## Extension points (`:nodoc:` but reachable)

- `TreeSitter::Generator.generate(source, io, path:, requirement:, module_name:)`
  writes the Crystal conversion of `parser.c` text; raises
  `TreeSitter::Error` for external scanners, lexer fall-through or
  unrecognised C. Supports ABI 14 and 15 output of the Tree-sitter CLI.
- `TreeSitter::Grammar.language(**tables)` builds a `Language` from flat
  `Slice` tables and a lex proc; generated grammar files call it. Tables
  stay referenced for the life of the language.

- `to_unsafe` on `Parser`, `Tree`, `Node`, `Query` returns the C handle for
  calling `LibTreeSitter` functions directly. `LibTreeSitter` binds only the
  functions this shard uses.
- `Query#predicates(pattern)` returns the parsed predicates of a pattern.
- `TreeSitter::NodeTypes.generate(json, io, module_name:, requirement:)`
  (`require "treesitter/tree_sitter/node_types"`) writes typed node structs;
  raises `TreeSitter::Error` for invalid JSON.
- `Generator.generate(..., scanner:)` takes the external scanner path;
  `Grammar.language` takes `external_token_count`, `external_states`
  (`Slice(UInt8)`), `external_symbol_map` and `external_scanner` (tuple of
  the five scanner function pointers).
- `HighlightConfiguration#highlight_index(capture)` and `#locals_pattern?`.

## Errors

| Exception                  | When                                                                                                                                           |
|----------------------------|------------------------------------------------------------------------------------------------------------------------------------------------|
| `TreeSitter::Error`        | grammar not found ("cannot find grammar <name>"), library cannot open, missing symbol, unsupported ABI, parser rejects a grammar or regions, a parse that does not finish, invalid `tree-sitter.json` or `node-types.json` (syntax or shape), an invalid `#strip!` regex, a typed node's required field missing, an unreadable query file ("cannot read query file"), `HighlightConfiguration.load` without a highlights query, `TreeSitter.allocator=` after the runtime allocated |
| `TreeSitter::QueryError`   | `Query.new` with a query the grammar rejects; `#kind` (`Syntax`, `NodeType`, `Field`, `Capture`, `Structure`, `Language`) and byte `#offset` (for `HighlightConfiguration`/`TagsConfiguration`, in the query text that holds the error) |
| `ArgumentError`            | `Query#match_limit=` below 1 ("match limit must be at least 1"), `Allocator.new` with a closure, `LanguageConfiguration#query` with an unknown kind |

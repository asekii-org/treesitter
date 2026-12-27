# Changelog

## [0.14.3] - 2026-12-27

### Fixed

- keep workspace searches from blocking the server in large folders

## [0.14.0] - 2026-12-27

### Breaking

- grammars: release grammar packs on their own track

## [0.13.0] - 2026-12-27

### Added

- languages: add crish grammar

## [0.12.2] - 2026-12-24

### Fixed

- keep trees alive during native calls

## [0.12.1] - 2026-12-24

### Fixed

- languages: tag clojure references and ocaml val declarations

## [0.12.0] - 2026-12-19

### Added

- editors: merge pi and Claude plugins into editors/agents

## [0.11.2] - 2026-12-18

### Fixed

- release: support main and published releases

## [0.11.1] - 2026-12-18

### Fixed

- lsp: prefer fish detection for shellscript

### Changed

- prefer fish for shellscript

## 0.11.0

- `require "treesitter/grammar_packs"`: the grammar pack installer is public API as `TreeSitter::GrammarPacks` (was the undocumented `TreeSitter::LSP::GrammarPacks`), with `GrammarPacks::Error` and `Status#status` as a `GrammarPacks::State` enum; CLI and JSON output are unchanged.
- `TreeSitter::VERSION`; `LSP::VERSION` equals it.
- Rename: `TextEdit`, `Locals#rename`, and `Index#rename`/`#rename_range` across files. The language server renames `tags.scm` names in every file, not only locals in one document.
- `Indents.reindent` returns a `TextEdit`.

## 0.10.0

- `treesitter/ide` exposes the language server's features as plain Crystal APIs with byte offsets, for editors that embed them: `Diagnostics.collect` (`Diagnostic`, `Diagnostic::Severity`), `Outline` (document symbols from tags or locals), `SelectionRanges.at`, `Folds.rows(node)` (folds without a query), `Indents.reindent` (the edit that fixes a row's indentation) and `Index` (definitions, references, hover, call hierarchy and symbol search across open documents and the files below root directories).
- The language server answers from these APIs; its replies are unchanged. `LSP::Features::SEVERITIES` maps to `Diagnostic::Severity?`, and `Features.definitions`/`.tags` are replaced by `Outline.definitions`/`.tags`.

## 0.9.1

- Lua locals: an assignment without `local` reuses the variable an enclosing scope declared, so renames and highlights reach assignments inside loops; `local x` without a value declares `x`.
- Lua diagnostics: `local x = x` (caching a global) is no longer reported as a self-assignment.

## 0.9.0

- `Locals`: the `existing` definition placement (`(#set! definition.var.scope existing)`) assigns to a name an enclosing scope defined earlier, else defines it in the enclosing scope.
- Crystal locals: assignments and `+=` inside blocks reuse the variable of the enclosing method.

## 0.8.3

- Release tooling: the pre-push hook no longer holds the push open, and a release without changed grammars uploads no packs.

## 0.8.2

- Release tooling: a pre-push hook (`tools/git-hooks`) builds the linux-x64 grammar packs when a release tag is pushed; the release workflow waits for them.

## 0.8.1

- Crystal queries: highlights in Neovim capture names; new locals, folds, indents, diagnostics and injections (doc comments, regexes, commands, heredocs); tags for enum members and typed fields.
- Lua queries: more highlights, folds and tags; new diagnostics.
- `Highlighter` accepts `@local.definition.<kind>` captures.
- The release workflow sets the VS Code extension's version from the tag.
- 0.8.0 was tagged but never released; 0.8.1 contains its changes.

## 0.7.5

- Fix VS Code extension activation with `vscode-languageclient` 12 by using a log output channel.

## 0.7.4

- `grammar-packs.json` lists every released grammar for both Linux platforms; earlier 0.7 indexes held only part of them.
- `treesitter-lsp grammar install --all` continues past a grammar that fails, reports each failure and exits 1 at the end.
- Releases build and upload only grammar packs whose sources changed since the previous release, and reuse its packs for the others.

## 0.7.3

- Grammar packs without queries install.

## 0.7.2

- Grammar downloads find the system CA certificates on distributions other than Debian and Ubuntu, and report TLS failures instead of crashing.

## 0.7.1

- `treesitter-lsp grammar install --all` installs every grammar released for the platform.

## 0.7.0

### Added

- `treesitter-lsp grammar list|install|update`: installs prebuilt grammar and query packs from the matching GitHub release, verified by size and SHA-256, with dependencies and atomic replacement.
- `treesitter/grammarMissing` notification when a document has no installed grammar.
- `TREESITTER_LSP_LIBDIR`, `TREESITTER_LSP_QUERYDIR`, `TREESITTER_LSP_STATEDIR` and `TREESITTER_LSP_GRAMMAR_INDEX` overrides.
- `treesitter-lsp --version` reports the grammar ABI range and pack compatibility.
- Standalone server archives, `install.sh`, `SHA256SUMS`, `servers.json` and `grammar-packs.json` on GitHub releases.
- VS Code/VSCodium extension on Open VSX: platform packages bundle the server, the universal package downloads a verified one; **Install Grammar** and **Update Installed Grammars** commands.
- `Language.load` finds `.dylib` and `.dll` grammars; `tools/grammars.sh` builds on macOS and Windows.

### Notes

- Release packages cover Linux x64 and arm64 only for now; other systems build from source.

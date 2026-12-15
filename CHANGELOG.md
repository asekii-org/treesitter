# Changelog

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

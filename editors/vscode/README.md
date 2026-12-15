# Tree-sitter LSP for VS Code and VSCodium

Tree-sitter syntax highlighting, document symbols, definitions, references, rename, call hierarchy and folding for languages with installed grammars. The extension includes its language server in platform packages; no Crystal, Node.js, compiler or source checkout is needed.

Rename changes a local variable within its file and a `tags.scm` name (a function, class or other definition) in every file of the workspace that uses it; names match by text across files.

## Install

Install **Tree-sitter LSP** by **shpeckman** from Open VSX, or download a Linux (x64 or arm64) `.vsix` from [GitHub Releases](https://github.com/asekii-org/treesitter/releases/latest) and choose **Install from VSIX**. Restart the editor, open a source file and use **Tree-sitter LSP: Install Grammar** when prompted, or run that command from the Command Palette.

The universal package downloads the matching server from the project's release index and verifies its SHA-256 digest and caches it in the extension's global storage. Platform packages already contain the server. Grammar packs are likewise verified before installation and include their query files.

## Commands

- **Tree-sitter LSP: Install Grammar** — select one or more languages, including required injection grammars.
- **Tree-sitter LSP: Update Installed Grammars** — update installed release packs.
- **Tree-sitter LSP: Restart Server** — restart after changing server or grammar files manually.

Server output is available in the **Tree-sitter LSP** output channel. Run `treesitter-lsp --version` to print server, grammar ABI and pack compatibility information.

## Settings

- `treesitterLsp.path`: optional absolute path to a compatible server. Leave empty to use the bundled or downloaded server.
- `treesitterLsp.serverIndex`: optional alternative HTTPS server index. Intended for mirrors and reproducible testing.
- `treesitterLsp.trace.server`: LSP protocol tracing.

The server accepts the same settings through other LSP clients. Its `grammar` subcommand manages packs:

```sh
treesitter-lsp grammar list --available
treesitter-lsp grammar install c cpp python
treesitter-lsp grammar update
```

Grammars install below the per-user Tree-sitter library and query directories. Existing grammars installed outside release packs are listed as unmanaged and are never overwritten implicitly.

## Source and releases

Source, build instructions, supported query features and release artifacts: <https://github.com/asekii-org/treesitter>.

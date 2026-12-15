# Changelog

## 0.7.5

- Fix activation with `vscode-languageclient` 12 by using a log output channel.

## 0.7.4

- Install Grammar offers every released grammar; earlier 0.7 releases listed only part of them.

## 0.7.3

- Grammars without queries install.

## 0.7.2

- The bundled server finds the system CA certificates for grammar downloads on more Linux distributions.

## 0.7.1

- The bundled server adds `treesitter-lsp grammar install --all`.

## 0.7.0

- Publish Linux x64 and arm64 packages and a universal package on Open VSX and GitHub Releases.
- Bundle the language server in platform packages; the universal package downloads it and verifies its SHA-256 digest.
- Add **Install Grammar** and **Update Installed Grammars** commands for verified grammar packs, and offer installation when a grammar is missing.
- Add **Restart Server** and the **Tree-sitter LSP** output channel.

# treesitter-lsp for coding agents

One package for Claude Code and pi, both running `treesitter-lsp`:

- `.claude-plugin/plugin.json`, `.lsp.json`, `claude/`: the Claude Code plugin and mod: LSP server, grammar commands
  (`/treesitter-lsp:grammars`, `install`, `update`), notices for a missing server or grammar, LSP answers for files
  without an extension. See `guides/claude_code.rst`.
- `pi/`: the pi extension: `ts_*` navigation tools, diagnostics after edits, grammar commands and notices. The
  repository's root `package.json` is its pi package. See `guides/pi.rst`.
- `shared/`: LSP client, navigation formatting and grammar table used by both (no Node APIs).
- `skills/treesitter-queries`: writing query files, for both agents.
- `generate.cr`: regenerates `.lsp.json` from the grammar registry.

Checks: `node editors/agents/pi/tests/run.ts` from the repository root; `claude plugin validate .` and
`claude plugin test .` here.

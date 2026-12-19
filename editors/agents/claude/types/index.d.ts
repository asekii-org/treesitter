// Grammars the person has been told are missing, so each is told once per transcript.
export type WarnedGrammars = readonly string[]

declare module 'claude-code' {
  interface PluginState {
    'treesitter-lsp': { warned: WarnedGrammars }
  }
}

// The row above the prompt while treesitter-lsp is missing: it outlasts the toast, which the person may not see.

import type { On } from 'claude-code'

import { checkServer, isServerMissing } from './notices'

export const GUIDE_URL = 'https://github.com/asekii-org/treesitter/blob/main/guides/claude_code.rst'

// Hidden for this load; the next session start shows it again while the server is still missing.
let hidden = false
let checking = false

export function registerBand(on: On): void {
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (hidden || !isServerMissing()) return next(e)

    const { Box, Text, Button, Link } = $.ui.resolve(e)
    return Box({
      flexDirection: 'row',
      columnGap: 2,
      children: [
        Text({ color: 'warning', children: ['treesitter-lsp is not on PATH: Tree-sitter diagnostics and navigation are off'] }),
        Link({ href: GUIDE_URL, label: 'Install guide' }),
        Button({
          key: 'check',
          label: checking ? 'Checking…' : 'Check again',
          onPress: async () => {
            if (checking) return
            checking = true
            $.ui.invalidate('ui.render')
            try {
              await checkServer($)
            } finally {
              checking = false
              $.ui.invalidate('ui.render')
            }
          },
        }),
        Button({
          key: 'hide',
          label: 'Hide',
          role: 'dismiss',
          onPress: () => {
            hidden = true
            $.ui.invalidate('ui.render')
          },
        }),
      ],
    })
  })
}

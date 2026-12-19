import { expect, test } from 'claude-code/testing'

import { engine } from './engine'

const MAKEFILE = 'all: build\n\nbuild:\n\tcc main.c\n'
const lsp = (operation: 'documentSymbol' | 'hover' | 'workspaceSymbol', filePath: string) =>
  ({ tool: 'LSP', tool_use_id: 't', operation, filePath, line: 3, character: 1, query: 'build' }) as const

const SYMBOLS = [
  {
    name: 'build',
    kind: 12,
    range: { start: { line: 2, character: 0 }, end: { line: 3, character: 10 } },
    selectionRange: { start: { line: 2, character: 0 }, end: { line: 2, character: 5 } },
  },
]

test('an LSP call on a file without an extension is answered by the mod', async ($, on) => {
  const fake = engine(on, {
    grammars: [],
    files: { '/work/Makefile': MAKEFILE },
    answers: { 'textDocument/documentSymbol': SYMBOLS },
  })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const ran = await $.tool.call(lsp('documentSymbol', 'Makefile'))
  expect(ran.result).toEqual({
    operation: 'documentSymbol',
    result: '3: function build',
    filePath: 'Makefile',
    resultCount: 1,
    fileCount: 1,
  })
  expect(fake.opened[0]).toEqual(['treesitter-lsp', '--stdio'])
  expect(fake.received.slice(0, 4)).toEqual([
    'initialize',
    'initialized',
    'textDocument/didOpen',
    'textDocument/documentSymbol',
  ])
})

test('an empty answer says so', async ($, on) => {
  engine(on, { grammars: [], files: { '/work/.bashrc': 'alias l=ls\n' } })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const ran = await $.tool.call(lsp('hover', '.bashrc'))
  expect(ran.result).toMatchObject({ operation: 'hover', result: 'No hover information available.' })
})

test('a file with an extension goes to Claude Code', async ($, on) => {
  const fake = engine(on, { grammars: [{ name: 'python', status: 'installed' }] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const ran = await $.tool.call(lsp('hover', 'a.py'))
  expect(ran.result).toMatchObject({ result: 'from Claude Code' })
  expect(fake.opened).toEqual([])
})

test('a workspace symbol search goes to Claude Code', async ($, on) => {
  const fake = engine(on, { grammars: [] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  await $.tool.call(lsp('workspaceSymbol', 'Makefile'))
  expect(fake.opened).toEqual([])
})

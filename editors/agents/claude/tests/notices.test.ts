import { expect, test } from 'claude-code/testing'

import { engine, settle } from './engine'

const PYTHON = { name: 'python', status: 'installed' }
const lsp = (filePath: string) =>
  ({ tool: 'LSP', tool_use_id: 't', operation: 'hover', filePath, line: 1, character: 1 }) as const

test('a missing server is told once at session start', async ($, on) => {
  const fake = engine(on, { missing: true })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await settle()

  expect(fake.toasts.length).toBe(1)
  expect(fake.toasts[0]).toContain('is not on PATH')
})

test('a running server is not told', async ($, on) => {
  const fake = engine(on, { grammars: [PYTHON] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await settle()

  expect(fake.toasts).toEqual([])
})

test('an LSP call on a file without its grammar gets a note and one toast', async ($, on) => {
  const fake = engine(on, { grammars: [PYTHON] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const first = await $.tool.call(lsp('/work/a.rb'))
  const second = await $.tool.call(lsp('/work/b.rb'))
  expect(first.context?.at(-1)).toContain('no ruby grammar installed')
  expect(second.context?.at(-1)).toContain('/treesitter-lsp:install ruby')
  expect(fake.toasts.filter(text => text.includes('ruby')).length).toBe(1)
})

test('an LSP call on a file with its grammar is left alone', async ($, on) => {
  const fake = engine(on, { grammars: [PYTHON] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const ran = await $.tool.call(lsp('/work/a.py'))
  expect(ran.context ?? []).toEqual([])
  expect(fake.toasts).toEqual([])
})

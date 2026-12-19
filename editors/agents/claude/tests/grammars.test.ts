import { expect, test } from 'claude-code/testing'

import { engine, typed } from './engine'

const PYTHON = { name: 'python', status: 'installed', installed: 'abc123', platform: 'linux-x64', dependencies: [] }

test('/treesitter-lsp:grammars lists the grammars without a turn', async ($, on) => {
  engine(on, { grammars: [PYTHON, { name: 'lua', status: 'broken' }], ui: false })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const run = await $.command.run(typed('treesitter-lsp:grammars'))
  expect(run.text).toBe('python  installed abc123\nlua     broken\n\n1 broken: reinstall with install NAME --force.')
  expect(run.isTextDisplayOnly).toBe(true)
})

test('/treesitter-lsp:grammars --available asks for the installable ones', async ($, on) => {
  const fake = engine(on, { grammars: [], ui: false })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  await $.command.run(typed('treesitter-lsp:grammars', '--available'))
  expect(fake.ran.at(-1)).toEqual(['treesitter-lsp', 'grammar', 'list', '--json', '--available'])
})

test('/treesitter-lsp:install runs the install with its names', async ($, on) => {
  const fake = engine(on, { grammars: [], ui: false })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const run = await $.command.run(typed('treesitter-lsp:install', 'python  lua'))
  expect(fake.ran.at(-1)).toEqual(['treesitter-lsp', 'grammar', 'install', 'python', 'lua'])
  expect(run.text).toBe('grammar install python lua done')
  expect(run.exitCode).toBe(0)
})

test('/treesitter-lsp:install without names prints its usage', async ($, on) => {
  const fake = engine(on, { grammars: [] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  const before = fake.ran.length

  const run = await $.command.run(typed('treesitter-lsp:install'))
  expect(run.text).toBe('usage: /treesitter-lsp:install NAME... | --all [--force]')
  expect(fake.ran.length).toBe(before)
})

test('/treesitter-lsp:update runs the update', async ($, on) => {
  const fake = engine(on, { grammars: [], ui: false })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  await $.command.run(typed('treesitter-lsp:update'))
  expect(fake.ran.at(-1)).toEqual(['treesitter-lsp', 'grammar', 'update'])
})

test('a grammar command without the server says so', async ($, on) => {
  engine(on, { missing: true, ui: false })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const run = await $.command.run(typed('treesitter-lsp:update'))
  expect(run.text).toContain('cannot run treesitter-lsp')
  expect(run.exitCode).toBe(127)
})

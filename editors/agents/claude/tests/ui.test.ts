import { expect, test } from 'claude-code/testing'

import { engine, settle, typed } from './engine'

const PYTHON = { name: 'python', status: 'installed', installed: 'abc1234def' }
const LUA = { name: 'lua', status: 'broken' }
const RUBY = { name: 'ruby', status: 'available' }

const PANE = {
  plugin: 'treesitter-lsp',
  component: 'Pane',
  requestId: 'treesitter-grammars',
  surface: 'terminal',
  props: {
    title: 'Tree-sitter grammars',
    isFocused: true,
    bodyColumns: 80,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 20 },
    view: {},
  },
} as const

const BAND = {
  plugin: '*',
  component: 'AbovePrompt',
  requestId: 'above-prompt',
  surface: 'terminal',
  props: {
    hasSurvey: false,
    isCollapsed: false,
    isWorking: false,
    maxRows: 3,
    bodyColumns: 80,
    scroll: { offset: 0, bodyRows: 3 },
    view: {},
  },
} as const

function placed(id: string) {
  return {
    plugin: 'treesitter-lsp',
    component: 'Placed',
    requestId: id,
    surface: 'terminal',
    props: { id, plugin: 'treesitter-lsp' },
  } as const
}

test('/treesitter-lsp:grammars opens the pane with each grammar and its action', async ($, on) => {
  const fake = engine(on, { grammars: [PYTHON, LUA, RUBY] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const result = await $.command.run(typed('treesitter-lsp:grammars'))
  await settle()
  expect(result.text).toBeUndefined()
  expect(fake.panes).toEqual(['treesitter-grammars'])

  const ui = await $.ui.mount(PANE)
  expect((await ui.find({ type: 'Text', text: /^python$/ }))?.text).toBe('python')
  expect((await ui.find({ type: 'Text', text: /^abc1234$/ }))?.text).toBe('abc1234')
  expect(await ui.find({ type: 'Button', key: 'act-lua' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'act-ruby' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'act-python' })).toBeUndefined()
  await ui.unmount()
})

test('the filter narrows the rows', async ($, on) => {
  engine(on, { grammars: [PYTHON, LUA] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await $.command.run(typed('treesitter-lsp:grammars'))
  await settle()

  const ui = await $.ui.mount(PANE)
  await ui.input({ key: 'filter', text: 'lu' })
  await settle()
  await ui.redraw()
  expect(await ui.find({ type: 'Text', text: /^python$/ })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /^lua$/ }))?.text).toBe('lua')
  await ui.unmount()
})

test('Reinstall runs a forced install with a progress row', async ($, on) => {
  const fake = engine(on, { grammars: [PYTHON, LUA] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await $.command.run(typed('treesitter-lsp:grammars'))
  await settle()

  const ui = await $.ui.mount(PANE)
  await ui.press({ key: 'act-lua' })
  await settle()
  await ui.unmount()

  expect(fake.ran).toContainEqual(['treesitter-lsp', 'grammar', 'install', 'lua', '--force'])
  expect(fake.placed.length).toBe(1)
  const row = await $.ui.mount(placed(fake.placed[0]!))
  expect((await row.find({ type: 'Text', text: /finished/ }))?.text).toBe('treesitter-lsp: install lua finished')
  await row.unmount()
})

test('/treesitter-lsp:install runs in the background with a progress row', async ($, on) => {
  const fake = engine(on, { grammars: [] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  const result = await $.command.run(typed('treesitter-lsp:install', 'python lua'))
  await settle()
  expect(result.text).toBeUndefined()
  expect(fake.ran).toContainEqual(['treesitter-lsp', 'grammar', 'install', 'python', 'lua'])

  const row = await $.ui.mount(placed(fake.placed[0]!))
  expect((await row.find({ type: 'Text', text: /finished/ }))?.text).toBe('treesitter-lsp: install python, lua finished')
  expect((await row.find({ type: 'Text', text: /done/ }))?.text).toBe('  grammar install python lua done')
  await row.unmount()
})

test('a failed install shows red with its output', async ($, on) => {
  const fake = engine(on, { missing: true })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })

  await $.command.run(typed('treesitter-lsp:update'))
  await settle()

  const row = await $.ui.mount(placed(fake.placed[0]!))
  expect((await row.find({ type: 'Text', text: /failed/ }))?.text).toBe('treesitter-lsp: update installed grammars failed')
  expect(await row.find({ type: 'Text', text: /cannot run treesitter-lsp/ })).toBeDefined()
  await row.unmount()
})

test('a missing server shows the band until hidden', async ($, on) => {
  engine(on, { missing: true })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await settle()

  const ui = await $.ui.mount(BAND)
  expect(await ui.find({ type: 'Text', text: /not on PATH/ })).toBeDefined()
  await ui.press({ key: 'hide', plugin: 'treesitter-lsp' })
  await settle()
  await ui.redraw()
  expect(await ui.find({ type: 'Text', text: /not on PATH/ })).toBeUndefined()
  await ui.unmount()
})

test('a running server shows no band', async ($, on) => {
  engine(on, { grammars: [] })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await settle()

  const ui = await $.ui.mount(BAND)
  expect(await ui.find({ type: 'Text', text: /not on PATH/ })).toBeUndefined()
  await ui.unmount()
})

test('a row from before a reload is not drawn as a new job', async ($, on) => {
  const fake = engine(on, { grammars: [] })
  on('ui.render', { component: 'Placed', plugin: '*' }, ($, e) => {
    const { Text } = $.ui.resolve(e)
    return Text({ children: ['older row'] })
  })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await $.command.run(typed('treesitter-lsp:install', 'python'))
  await settle()

  expect(fake.placed[0]).not.toBe('grammar-job-1')
  const row = await $.ui.mount(placed('grammar-job-1'))
  expect((await row.find({ type: 'Text', text: /older row/ }))?.text).toBe('older row')
  await row.unmount()
})

test('jobs run one at a time and an update without names covers every grammar', async ($, on) => {
  let release = () => {}
  const hold = new Promise<void>(resolve => (release = resolve))
  const fake = engine(on, { grammars: [PYTHON, LUA, RUBY], hold })
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await $.command.run(typed('treesitter-lsp:grammars'))
  await settle()

  const ui = await $.ui.mount(PANE)
  await ui.press({ key: 'update-all' })
  await settle()
  await ui.redraw()
  expect(await ui.find({ type: 'Button', key: 'act-ruby' })).toBeUndefined()
  await ui.unmount()

  await $.command.run(typed('treesitter-lsp:install', 'ruby'))
  await settle()
  const runs = () => fake.ran.filter(argv => argv[1] === 'grammar' && argv[2] !== 'list')
  expect(runs()).toEqual([['treesitter-lsp', 'grammar', 'update']])

  release()
  await settle()
  expect(runs()).toEqual([
    ['treesitter-lsp', 'grammar', 'update'],
    ['treesitter-lsp', 'grammar', 'install', 'ruby'],
  ])
})

test('a server found by Check again asks for a reload', async ($, on) => {
  const options = { missing: true }
  const fake = engine(on, options)
  await $.session.start({ cwd: '/work', surface: 'terminal', isInteractive: true })
  await settle()

  options.missing = false
  const ui = await $.ui.mount(BAND)
  await ui.press({ key: 'check', plugin: 'treesitter-lsp' })
  await settle()
  await ui.redraw()
  expect(await ui.find({ type: 'Text', text: /not on PATH/ })).toBeUndefined()
  expect(fake.toasts.at(-1)).toContain('/reload-plugins')
  await ui.unmount()
})

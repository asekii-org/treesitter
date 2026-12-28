..
   ---
   title: Claude Code
   description: Use the language server and its grammar commands in Claude Code.
   tags: [claude-code, plugin, lsp]
   ---

Claude Code
===========

.. contents::
   :local:

Installing
----------

``editors/agents`` is a `Claude Code plugin
<https://code.claude.com/docs/en/plugins/code-intelligence>`__ that runs
``treesitter-lsp`` for the files of every grammar with a known extension,
with a mod (Claude Code 2.1.353 or later) that adds grammar commands,
notices and LSP answers for files without an extension, and a skill for
writing query files. The same folder holds the pi extension
(`pi <pi.rst>`__).
Install the standalone server (Linux x64 and arm64 releases only for now):

.. code-block:: sh

   curl -fsSL https://github.com/asekii-org/treesitter/releases/latest/download/install.sh | sh
   treesitter-lsp grammar install c cpp python   # or --all

The installer verifies the release archive before putting the executable in
``~/.local/bin``. No compiler or Crystal installation is needed. For
development, ``shards build --release treesitter-lsp`` and a symlink into
``~/.local/bin`` are equivalent.

The repository is the plugin's marketplace:

.. code-block:: sh

   /plugin install treesitter-lsp --marketplace asekii-org/treesitter

or, from a checkout, ``claude --plugin-dir editors/agents``. The
plugin's option *Query directory* is passed as
``initializationOptions.queryDirectories`` and *Diagnostics* (``error``,
``warning``, ``information``, ``hint`` or ``off``; empty for ``error``) as
``initializationOptions.diagnostics``.

Claude gets syntax-error diagnostics after each edit, document and workspace
symbols, definitions and references across files, hovers and the call
hierarchy (``goToImplementation`` is unsupported).

Commands
--------

.. list-table::
   :header-rows: 1

   * - Command
     - Does
   * - ``/treesitter-lsp:grammars [--available]``
     - opens a pane listing the installed grammars (with ``--available``, the
       release's) with a filter and an Install, Update or Reinstall button per
       grammar; *Show available* and *Update all* switch the list and update
       every grammar
   * - ``/treesitter-lsp:install NAME... | --all [--force]``
     - runs ``treesitter-lsp grammar install`` in the background
   * - ``/treesitter-lsp:update [NAME...]``
     - runs ``treesitter-lsp grammar update`` in the background

Installs and updates show a row in the transcript that turns green or red
when they end, with the end of their output; the session stays usable
meanwhile. They run one at a time, in the order started. Where Claude Code has no panes or rows, the commands print
``treesitter-lsp grammar list`` as a table and run installs in the
foreground instead. Without the mod (an older Claude Code) Claude runs them
from the plugin's markdown commands.

Notices
-------

Claude Code reports a language server that does not start only in its debug
log. At session start the mod runs ``treesitter-lsp --version``; when it
fails, a notice and a row above the prompt say so, the row with a link to
this guide, *Check again* (after installing) and *Hide*. Claude Code does
not retry a language server that failed to start: after installing, run
``/reload-plugins`` or restart Claude Code. When Claude edits or writes a file, or calls the ``LSP`` tool on one, whose
grammar is in ``.lsp.json`` but not installed, the mod shows a notice once
per grammar naming ``/treesitter-lsp:install`` and tells Claude why the
file's LSP results are empty.

Skill
-----

``treesitter-queries`` teaches Claude to write the query files the server
reads (``tags.scm``, ``locals.scm``, ``diagnostics.scm`` and the others);
Claude loads it when asked to add or fix a language's features.

File extensions
---------------

Claude Code maps files to servers by extension only, so whole names such as
``Makefile`` or ``.bashrc`` and shebang scripts get no server. The mod
answers the ``LSP`` tool for such files itself, from a ``treesitter-lsp`` it
starts on first use, which detects the grammar from the name and first line
(``workspaceSymbol`` stays with Claude Code). The plugin's
``.lsp.json`` lists the extensions that ``FileType`` knows for the grammars of
the grammar registry, installed or not; a file whose grammar is missing gets
empty results.

Claude Code gives each extension to one server, so the extensions of the
official LSP plugins (clangd, pyright, gopls, rust-analyzer, typescript and
others) are left out unless ``--include`` names them. Regenerate
``.lsp.json`` after updating treesitter, or to change the extensions:

.. code-block:: sh

   crystal run editors/agents/generate.cr -- [--exclude .EXT]... [--include .EXT]... [--output FILE]

Checks
------

.. code-block:: sh

   cd editors/agents && claude plugin validate . && claude plugin test .

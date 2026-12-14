Claude Code
===========

.. contents::
   :local:

Installing
----------

``editors/claude-code`` is a `Claude Code plugin
<https://code.claude.com/docs/en/plugins/code-intelligence>`__ that runs
``treesitter-lsp`` for the files of every grammar with a known extension.
Install the standalone server on Linux or macOS (Windows PowerShell uses
``install.ps1`` from the same release):

.. code-block:: sh

   curl -fsSL https://github.com/asekii-org/treesitter/releases/latest/download/install.sh | sh
   treesitter-lsp grammar install c cpp python

The installer verifies the release archive before putting the executable in
``~/.local/bin``. No compiler or Crystal installation is needed. For
development, ``shards build --release treesitter-lsp`` and a symlink into
``~/.local/bin`` are equivalent.

The repository is the plugin's marketplace:

.. code-block:: sh

   /plugin install treesitter-lsp --marketplace asekii-org/treesitter

or, from a checkout, ``claude --plugin-dir editors/claude-code``. The
plugin's option *Query directory* is passed as
``initializationOptions.queryDirectories`` and *Diagnostics* (``error``,
``warning``, ``information``, ``hint`` or ``off``; empty for ``error``) as
``initializationOptions.diagnostics``.

Claude gets syntax-error diagnostics after each edit, document and workspace
symbols, definitions and references across files, hovers and the call
hierarchy (``goToImplementation`` is unsupported).

File extensions
---------------

Claude Code maps files to servers by extension only, so whole names such as
``Makefile`` or ``.bashrc`` and shebang scripts get no server. The plugin's
``.lsp.json`` lists the extensions that ``FileType`` knows for the grammars of
the grammar registry, installed or not; a file whose grammar is missing gets
empty results.

Claude Code gives each extension to one server, so the extensions of the
official LSP plugins (clangd, pyright, gopls, rust-analyzer, typescript and
others) are left out unless ``--include`` names them. Regenerate
``.lsp.json`` after updating treesitter, or to change the extensions:

.. code-block:: sh

   crystal run editors/claude-code/generate.cr -- [--exclude .EXT]... [--include .EXT]... [--output FILE]

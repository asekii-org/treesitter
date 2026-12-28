..
   ---
   title: Editor support
   description: Detect file types, and use what editors and language servers build on parsing.
   tags: [editors, file-types]
   ---

Editor support
==============

``require "treesitter/ide"`` adds what editors and language servers build on
top of parsing and queries:

- ``TreeSitter::FileType.detect(path, content = nil)`` returns the grammar
  name for a file by its name (``Makefile``), extension (``rs``, then
  lowercased; a ``.scm`` file below a ``queries`` directory is ``query``, not
  ``scheme``) or ``#!`` line, and ``.for_language_id(id)`` the one for an LSP
  language id (``shellscript`` → ``bash``, ``typescriptreact`` → ``tsx``;
  ``plaintext`` → ``nil``). ``.register(grammar, extensions:, names:,
  interpreters:, language_ids:)`` adds or overrides entries;
  ``.extensions(grammar)`` and ``.names(grammar)`` list a grammar's extensions
  and file names.
- ``TreeSitter::Folds.rows(query, node, source)`` returns the rows of each
  multi-line ``@fold`` capture (first..last, a node ending at column 0 ends a
  row earlier), outer first; ``Folds.rows(node)`` folds every multi-line
  named node instead, for grammars without a folds query.
- ``TreeSitter::Locals.new(query, root, source)`` resolves a locals query:
  ``#symbol(byte | point)`` is the innermost definition or reference there,
  ``#definition(node)`` the ``Definition`` (node, name, kind) it names in the
  innermost enclosing scope that defines it, ``#references(node)`` every
  occurrence resolving to that definition (definitions of one name in one
  scope count as one), ``#rename(node, name)`` the ``TextEdit`` list renaming
  them (``nil`` without a definition), ``#definitions(node)`` the names
  visible there, innermost first, and ``#definitions`` every definition in
  text order. Captures ``@local.scope``, ``@local.definition[.kind]``,
  ``@local.reference`` (or the legacy ``@scope``, ``@definition.*``,
  ``@reference``); ``(#set! local.scope-inherits false)`` and ``(#set!
  definition.<kind>.scope parent|global)`` behave as in Neovim; ``existing`` (an extension) assigns to a name an
  enclosing scope defined earlier, else defines it in the enclosing scope.
- ``TreeSitter::Indents.new(query, root, text, convention: :nvim, width: 4,
  tabstop: 8, rows: nil)`` computes ``#indent(row)``: the display width of a
  row's indentation, or ``nil`` to keep it. ``Convention::Nvim`` follows
  nvim-treesitter's ``indent.lua`` (legacy capture names such as ``@indent``
  and ``@branch`` included), ``Convention::Helix`` Helix's
  ``@indent``/``@outdent``/``@align``/``@extend`` rules. *rows* limits the
  query run; ``Indents.window(root, rows)`` widens rows to whole top-level
  nodes for it. ``Indents.new(query, root, source, lines, ...)`` reads an
  editor's own ``Source`` and lines (each may keep its ``"\n"``) instead of
  splitting a string; it does not copy *lines*. ``#display_column(row,
  byte)`` places Helix ``@align`` anchors; override it to measure wide
  characters. ``Indents.reindent(query, root, text, row, convention:, width:,
  tabstop:, spaces: true)`` returns the ``TextEdit`` (byte range, text) that
  fixes a row's leading blanks, or ``nil``.
- ``TreeSitter::Diagnostics.collect(root, source, query = nil,
  syntax_errors: :error, limit: 100)`` returns ``Diagnostic`` records (byte
  range, ``Diagnostic::Severity``, message): one per missing node and per
  innermost ``ERROR`` node (none with ``syntax_errors: nil``), then one per
  ``@diagnostic[.error|.warning|.information|.hint]`` capture of a
  diagnostics query, its message from ``(#set! message "...")``.
- ``TreeSitter::Outline.build(tree, source, tags:, locals:)`` returns the
  document outline: ``Outline`` records (``tag``, nested ``children``) from a
  ``TagsConfiguration``, else from a locals query's definitions (parameters,
  imports and labels left out). A definition tagged by its name alone spans
  the node enclosing the name. ``.tags`` and ``.definitions`` return the flat
  tags; ``.nest(tags)`` nests any definitions.
- ``TreeSitter::SelectionRanges.at(root, byte)`` returns the ranges of the
  named node at a byte and of its ancestors, innermost first: steps to grow or
  shrink a selection.
- ``TreeSitter::Index.new(roots) { |grammar| configuration }`` indexes the
  tags of open documents (``#open(path, configuration, tree, source)``,
  ``#close(path)``) and of the files below *roots* (by ``FileType.detect``;
  hidden and ``node_modules`` directories, symbolic links and files over 1 MiB
  skipped; reread when modified). A search visits the files closest to its
  document first and stops after ``#max_files`` (50000), ``#max_bytes``
  (64 MiB of source) or ``#max_time`` (5 seconds); ``#truncated?`` tells
  whether the last one did. The block maps a grammar name to an
  ``Index::Configuration`` (name, language, tags configuration, locals query)
  or ``nil``. For a byte in an open ``Index::Entry``:
  ``#definitions(entry, byte)`` and ``#references(entry, byte, definitions)``
  return ``Index::Location`` (entry, byte range), resolving local names
  through the locals query and other names by text across files;
  ``#hover(entry, byte)`` returns ``Index::Hover`` (language, first line,
  documentation); ``#call_targets(entry, byte)``,
  ``#incoming_calls(name)`` and ``#outgoing_calls(entry, range)`` give a call
  hierarchy from ``@reference.call`` tags (``Index::Call``: entry, definition
  or ``nil`` for file level, called name ranges). ``#symbols(query)``
  searches definitions by characters in order, ignoring case. Results are
  capped at 500. ``#rename(entry, byte, name)`` returns the ``TextEdit``
  lists, by entry, renaming every occurrence ``#references`` finds (not
  capped; ``nil`` without a definition; it ignores ``#max_time`` and raises
  ``Error`` rather than return part of the edits); ``#rename_range(entry, byte)`` the
  range of a renamable name. ``Entry#point(byte)`` and ``#line(row)`` convert offsets.

.. code-block:: crystal

   require "treesitter/ide"

   name = TreeSitter::FileType.detect("src/app.json") || return # => "json"
   language = TreeSitter::Language.load(name)
   text = %({"a": [\n  1\n]}\n)
   tree = TreeSitter::Parser.new(language).parse(text)
   folds = TreeSitter::Query.new(language, "[(object) (array)] @fold")
   TreeSitter::Folds.rows(folds, tree.root, text) # => [0..2]
   indents = TreeSitter::Query.new(language, "(array) @indent.begin [\"]\"] @indent.branch")
   TreeSitter::Indents.new(indents, tree.root, text, width: 2).indent(1) # => 2
   diagnostics = TreeSitter::Diagnostics.collect(tree.root, text)          # => []
   TreeSitter::SelectionRanges.at(tree.root, 10)                           # => [10...11, 6...14, 1...14, 0...15, 0...16]

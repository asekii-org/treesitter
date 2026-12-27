# spec/ide_spec.cr

require "./spec_helper"
require "file_utils"
require "../src/ide"

private def ide_tree(text : String) : TreeSitter::Tree
  TreeSitter::Parser.new(JSON_GRAMMAR).parse(text)
end

describe TreeSitter::FileType do
  it "detects grammars by name, extension and shebang" do
    TreeSitter::FileType.detect("src/main.rs").should eq("rust")
    TreeSitter::FileType.detect("lib/A.CR").should eq("crystal")
    TreeSitter::FileType.detect("build/Makefile").should eq("make")
    TreeSitter::FileType.detect("conf.d/path.crish").should eq("crish")
    TreeSitter::FileType.detect("bin/setup", "#!/usr/bin/env crish\n").should eq("crish")
    TreeSitter::FileType.detect("bin/run", "#!/usr/bin/env -S python3 -u\n").should eq("python")
    TreeSitter::FileType.detect("notes.unknown").should be_nil
    TreeSitter::FileType.detect("queries/crystal/tags.scm").should eq("query")
    TreeSitter::FileType.detect("lib/init.scm").should eq("scheme")
  end

  it "detects git files by name and trailing path" do
    TreeSitter::FileType.detect("repo/.git/COMMIT_EDITMSG").should eq("gitcommit")
    TreeSitter::FileType.detect(".git/rebase-merge/git-rebase-todo").should eq("git_rebase")
    TreeSitter::FileType.detect("/home/u/.gitconfig").should eq("git_config")
    TreeSitter::FileType.detect("repo/.git/config").should eq("git_config")
    TreeSitter::FileType.detect("/home/u/.config/git/config").should eq("git_config")
    TreeSitter::FileType.detect("repo/.git/info/exclude").should eq("gitignore")
    TreeSitter::FileType.detect("repo/.git/info/sparse-checkout").should eq("gitignore")
    TreeSitter::FileType.detect("/home/u/.config/git/ignore").should eq("gitignore")
    TreeSitter::FileType.detect("repo/.gitattributes").should eq("gitattributes")
    TreeSitter::FileType.detect("app/config").should be_nil
    TreeSitter::FileType.for_language_id("ignore").should eq("gitignore")
  end

  it "maps LSP language ids" do
    TreeSitter::FileType.for_language_id("shellscript").should eq("bash")
    TreeSitter::FileType.for_language_id("typescriptreact").should eq("tsx")
    TreeSitter::FileType.for_language_id("tree-sitter-lang").should eq("tree_sitter_lang")
    TreeSitter::FileType.for_language_id("plaintext").should be_nil
  end

  it "registers new file types" do
    TreeSitter::FileType.register("spec_lang", extensions: %w(.speclang), names: %w(Specfile),
      paths: %w(.spec/settings), interpreters: %w(specsh), language_ids: %w(spec-language))
    TreeSitter::FileType.detect("a.speclang").should eq("spec_lang")
    TreeSitter::FileType.detect("x/Specfile").should eq("spec_lang")
    TreeSitter::FileType.detect("x", "#!/bin/specsh").should eq("spec_lang")
    TreeSitter::FileType.for_language_id("spec-language").should eq("spec_lang")
    TreeSitter::FileType.extensions("spec_lang").should contain("speclang")
    TreeSitter::FileType.names("spec_lang").should eq(["Specfile"])
    TreeSitter::FileType.detect("x/.spec/settings").should eq("spec_lang")
    TreeSitter::FileType.detect("x/settings").should be_nil
    TreeSitter::FileType.paths("spec_lang").should eq([".spec/settings"])
  end
end

describe TreeSitter::Folds do
  it "returns multi-line fold rows, outer first" do
    text = %({\n  "a": [\n    1\n  ],\n  "b": [1]\n}\n)
    query = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @fold")
    TreeSitter::Folds.rows(query, ide_tree(text).root, text).should eq([0..5, 1..3])
  end
end

describe TreeSitter::Locals do
  query = TreeSitter::Query.new(JSON_GRAMMAR, <<-SCM)
    (object) @local.scope
    (pair key: (string) @local.definition.var)
    (pair value: (string) @local.reference)
    SCM
  text = %({"x": "x", "y": {"x": "x", "z": "y"}, "w": "q"})

  it "resolves references to the innermost definition" do
    locals = TreeSitter::Locals.new(query, ide_tree(text).root, text)
    outer = locals.symbol(7).not_nil!
    definition = locals.definition(outer).not_nil!
    definition.node.start_byte.should eq(1)
    definition.kind.should eq("var")
    locals.references(outer).map(&.start_byte).should eq([1, 6])
    inner = locals.symbol(TreeSitter::Point.new(0, 24)).not_nil!
    locals.references(inner).map(&.start_byte).should eq([17, 22])
    locals.definition(locals.symbol(34).not_nil!).not_nil!.node.start_byte.should eq(11)
  end

  it "assigns to a name an enclosing scope defined earlier with the existing placement" do
    existing = TreeSitter::Query.new(JSON_GRAMMAR, <<-SCM)
      (object) @local.scope
      ((pair key: (string) @local.definition.var) (#set! definition.var.scope existing))
      (pair value: (string) @local.reference)
      SCM
    locals = TreeSitter::Locals.new(existing, ide_tree(text).root, text)
    locals.references(locals.symbol(1).not_nil!).map(&.start_byte).should eq([1, 6, 17, 22])
    locals.definition(locals.symbol(27).not_nil!).not_nil!.node.start_byte.should eq(27)
    locals.definitions(locals.symbol(27).not_nil!).map(&.node.start_byte).should eq([27, 1, 11, 38])
  end

  it "renames every occurrence of a defined name" do
    locals = TreeSitter::Locals.new(query, ide_tree(text).root, text)
    locals.rename(locals.symbol(7).not_nil!, %("v")).should eq([
      TreeSitter::TextEdit.new(1...4, %("v")), TreeSitter::TextEdit.new(6...9, %("v")),
    ])
    locals.rename(locals.symbol(43).not_nil!, %("v")).should be_nil
  end

  it "lists every definition in text order" do
    locals = TreeSitter::Locals.new(query, ide_tree(text).root, text)
    locals.definitions.map(&.node.start_byte).should eq([1, 11, 17, 27, 38])
  end

  it "lists visible definitions innermost first" do
    locals = TreeSitter::Locals.new(query, ide_tree(text).root, text)
    locals.definitions(locals.symbol(22).not_nil!).map(&.name).should eq(%w("x" "z" "y" "w"))
  end

  it "keeps undefined names to their own references" do
    locals = TreeSitter::Locals.new(query, ide_tree(text).root, text)
    name = locals.symbol(43).not_nil!
    locals.definition(name).should be_nil
    locals.references(name).map(&.start_byte).should eq([43])
  end

  it "joins the definitions of a name in one scope" do
    redefined = %({"x": "x", "x": "x", "y": {"z": "x"}})
    locals = TreeSitter::Locals.new(query, ide_tree(redefined).root, redefined)
    expected = [1, 6, 11, 16, 32]
    {1, 11, 16, 32}.each { |byte| locals.references(locals.symbol(byte).not_nil!).map(&.start_byte).should eq(expected) }
    locals.definition(locals.symbol(11).not_nil!).not_nil!.node.start_byte.should eq(11)
    locals.definition(locals.symbol(32).not_nil!).not_nil!.node.start_byte.should eq(1)
  end

  it "stops at scopes that do not inherit" do
    sealed = TreeSitter::Query.new(JSON_GRAMMAR, <<-SCM)
      ((object) @local.scope (#set! local.scope-inherits false))
      (pair key: (string) @local.definition)
      (pair value: (string) @local.reference)
      SCM
    nested = %({"x": 1, "o": {"a": "x"}})
    locals = TreeSitter::Locals.new(sealed, ide_tree(nested).root, nested)
    locals.definition(locals.symbol(20).not_nil!).should be_nil
  end
end

private class WideIndents < TreeSitter::Indents
  def display_column(row : Int32, column : Int32) : Int32
    super + 2
  end
end

describe TreeSitter::Indents do
  text = %({\n  "a": [\n    1,\n\n  ],\n  "b": 2\n}\n)

  it "follows nvim-treesitter indent captures" do
    query = TreeSitter::Query.new(JSON_GRAMMAR, <<-SCM)
      [(object) (array)] @indent.begin
      ["}" "]"] @indent.branch
      SCM
    indents = TreeSitter::Indents.new(query, ide_tree(text).root, text, width: 2)
    (0..6).map { |row| indents.indent(row) }.should eq([0, 2, 4, 4, 2, 2, 0])
    indents.indent(99).should be_nil
  end

  it "translates legacy nvim capture names" do
    query = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @indent [\"}\" \"]\"] @branch")
    indents = TreeSitter::Indents.new(query, ide_tree(text).root, text, width: 2)
    (0..6).map { |row| indents.indent(row) }.should eq([0, 2, 4, 4, 2, 2, 0])
  end

  it "keeps the indentation of @indent.auto lines" do
    query = TreeSitter::Query.new(JSON_GRAMMAR, "(array) @indent.auto")
    indents = TreeSitter::Indents.new(query, ide_tree(text).root, text)
    indents.indent(2).should be_nil
  end

  it "reads lines that keep their newline over a source" do
    tree = ide_tree(text)
    lines = text.lines(chomp: false)
    source = TreeSitter::StringSource.new(text)
    nvim = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @indent.begin [\"}\" \"]\"] @indent.branch")
    helix = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @indent [\"}\" \"]\"] @outdent")
    {nvim => TreeSitter::Indents::Convention::Nvim, helix => TreeSitter::Indents::Convention::Helix}.each do |query, convention|
      from_lines = TreeSitter::Indents.new(query, tree.root, source, lines, convention: convention, width: 2)
      from_text = TreeSitter::Indents.new(query, tree.root, text, convention: convention, width: 2)
      (0..6).map { |row| from_lines.indent(row) }.should eq((0..6).map { |row| from_text.indent(row) })
      (0..6).map { |row| from_lines.indent(row) }.should eq([0, 2, 4, 4, 2, 2, 0])
    end
  end

  it "follows Helix indent captures" do
    query = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @indent [\"}\" \"]\"] @outdent")
    indents = TreeSitter::Indents.new(query, ide_tree(text).root, text, convention: :helix, width: 2)
    (0..6).map { |row| indents.indent(row) }.should eq([0, 2, 4, 4, 2, 2, 0])
  end

  it "aligns to an open delimiter, measured by #display_column" do
    aligned = %({"日本": [1,\n2]}\n)
    query = TreeSitter::Query.new(JSON_GRAMMAR, %((array) @indent.align (#set! indent.open_delimiter "[")))
    TreeSitter::Indents.new(query, ide_tree(aligned).root, aligned).indent(1).should eq(8)
    WideIndents.new(query, ide_tree(aligned).root, aligned).indent(1).should eq(10)
  end

  it "measures tabs to the tab stop" do
    TreeSitter::Indents.indentation("\t  x", 8).should eq(10)
    TreeSitter::Indents.indentation(" \tx", 4).should eq(4)
  end

  it "widens rows to whole top-level nodes" do
    root = ide_tree(text).root
    TreeSitter::Indents.window(root, 2..3).should eq(0..6)
  end
end

describe TreeSitter::Diagnostics do
  it "reports missing and error nodes, then query captures" do
    text = %({"a": [1 2], "b": null}\n)
    query = TreeSitter::Query.new(JSON_GRAMMAR, %(((null) @diagnostic.hint (#set! message "null value"))))
    found = TreeSitter::Diagnostics.collect(ide_tree(text).root, text, query)
    found.last.should eq(TreeSitter::Diagnostic.new(18...22, :hint, "null value"))
    found.first.severity.should eq(TreeSitter::Diagnostic::Severity::Error)
    found.size.should be > 1
  end

  it "leaves out syntax errors without a severity and stops at the limit" do
    text = %({"a": [1 2], "b": null, "c": null}\n)
    query = TreeSitter::Query.new(JSON_GRAMMAR, "(null) @diagnostic")
    root = ide_tree(text).root
    TreeSitter::Diagnostics.collect(root, text, query, syntax_errors: nil).map(&.message).should eq(%w(null null))
    TreeSitter::Diagnostics.collect(root, text, query, syntax_errors: nil, limit: 1).size.should eq(1)
  end
end

describe TreeSitter::Outline do
  text = %({"a": {"b": 1}, "c": 2}\n)
  locals = TreeSitter::Query.new(JSON_GRAMMAR, "(object) @local.scope (pair key: (string) @local.definition.field)")

  it "nests the definitions of a locals query" do
    outline = TreeSitter::Outline.build(ide_tree(text), text, locals: locals)
    outline.map(&.tag.name).should eq(%w("a" "c"))
    outline[0].tag.range.should eq(1...14)
    outline[0].children.map(&.tag.name).should eq(%w("b"))
    outline[1].children.should be_empty
  end

  it "widens tags definitions without a name capture" do
    tags = TreeSitter::TagsConfiguration.new(JSON_GRAMMAR, "(pair key: (string) @definition.key)")
    definitions = TreeSitter::Outline.definitions(ide_tree(text), text, tags: tags).not_nil!
    definitions.map { |tag| {tag.name, tag.kind, tag.range, tag.name_range} }.should eq([
      { %("a"), "key", 1...14, 1...4 }, { %("b"), "key", 7...13, 7...10 }, { %("c"), "key", 16...22, 16...19 },
    ])
  end

  it "has nothing without queries" do
    TreeSitter::Outline.tags(ide_tree(text), text).should be_nil
    TreeSitter::Outline.build(ide_tree(text), text).should be_empty
  end
end

describe TreeSitter::SelectionRanges do
  it "returns the named node ranges around a byte, innermost first" do
    text = %({"a": [1, 2]}\n)
    TreeSitter::SelectionRanges.at(ide_tree(text).root, 7).should eq([7...8, 6...12, 1...12, 0...13, 0...14])
  end
end

describe "TreeSitter::Folds without a query" do
  it "folds multi-line named nodes" do
    text = %({\n  "a": [\n    1\n  ]\n}\n)
    TreeSitter::Folds.rows(ide_tree(text).root).should eq([0..4, 1..3])
  end
end

describe "TreeSitter::Indents.reindent" do
  query = TreeSitter::Query.new(JSON_GRAMMAR, "[(object) (array)] @indent.begin [\"}\" \"]\"] @indent.branch")

  it "returns the edit that fixes a row's indentation" do
    text = %({\n"a": [\n 1\n  ]\n}\n)
    root = ide_tree(text).root
    TreeSitter::Indents.reindent(query, root, text, 1, width: 2).should eq(TreeSitter::TextEdit.new(2...2, "  "))
    TreeSitter::Indents.reindent(query, root, text, 2, width: 2).should eq(TreeSitter::TextEdit.new(9...10, "    "))
    TreeSitter::Indents.reindent(query, root, text, 3, width: 2).should be_nil
    TreeSitter::Indents.reindent(query, root, text, 2, width: 4, tabstop: 4, spaces: false).should eq(TreeSitter::TextEdit.new(9...10, "\t\t"))
  end
end

describe TreeSitter::Index do
  calls = <<-SCM
    ((comment)* @doc . (pair key: (string) @name) @definition.function
      (#select-adjacent! @doc @name) (#strip! @doc "^//\\\\s*"))
    (pair value: (string) @name) @reference.call
    SCM
  tags = TreeSitter::TagsConfiguration.new(JSON_GRAMMAR, calls)
  configuration = TreeSitter::Index::Configuration.new("json", JSON_GRAMMAR, tags, nil)

  it "resolves names across open documents and files" do
    root = File.join(Dir.tempdir, "treesitter-index-spec-#{Process.pid}")
    Dir.mkdir_p(File.join(root, ".hidden"))
    File.write(File.join(root, "library.json"), %({\n  // Adds two numbers.\n  "add": "sub",\n  "sub": 1\n}\n))
    File.write(File.join(root, ".hidden", "skipped.json"), %({"add": 1}\n))
    begin
      index = TreeSitter::Index.new([root]) { |name| configuration if name == "json" }
      text = %({"main": "add", "go": "add"}\n)
      main = File.join(root, "main.json")
      entry = index.open(main, configuration, ide_tree(text), text)
      index.open(main, configuration, entry.tree.not_nil!, text).should be(entry)
      library = index.entry(File.join(root, "library.json")).not_nil!

      index.name(entry, 10).should eq(%("add"))
      index.definitions(entry, 10).map { |location| {location.entry.path, location.range} }
        .should eq([{library.path, 27...32}])
      index.references(entry, 10).map { |location| {location.entry.path, location.range} }
        .should eq([{main, 9...14}, {main, 22...27}, {library.path, 27...32}])
      index.references(entry, 10, definitions: false).size.should eq(2)
      index.hover(entry, 10).should eq([TreeSitter::Index::Hover.new("json", %("add": "sub",), "Adds two numbers.")])
      index.call_targets(entry, 10).map { |(owner, tag)| {owner.path, tag.name} }.should eq([{library.path, %("add")}])
      index.symbols("SB").map { |(_, tag)| tag.name }.should eq([%("sub")])

      incoming = index.incoming_calls(%("add"))
      incoming.map { |call| {call.entry.path, call.tag.try(&.name), call.ranges} }
        .should eq([{main, %("main"), [9...14]}, {main, %("go"), [22...27]}])
      outgoing = index.outgoing_calls(library, library.tags.find!(&.definition?).range)
      outgoing.map { |call| {call.entry.path, call.tag.try(&.name), call.ranges} }
        .should eq([{library.path, %("sub"), [34...39]}])

      index.rename_range(entry, 10).should eq(9...14)
      renamed = index.rename(entry, 10, %("plus")).not_nil!
      renamed.map { |owner, edits| {owner.path, edits.map(&.range)} }.should eq([
        {main, [9...14, 22...27]}, {library.path, [27...32]},
      ])
      renamed.each_value { |edits| edits.map(&.text).uniq.should eq([%("plus")]) }
      index.rename_range(entry, 2).should eq(1...7)
      index.rename_range(entry, 0).should be_nil
      index.rename(entry, 0, "x").should be_nil

      library.point(34).should eq(TreeSitter::Point.new(2, 9))
      library.line(1).should eq("  // Adds two numbers.")
      index.open_paths.should eq([main])
      index.close(main)
      index.open_paths.should be_empty
    ensure
      FileUtils.rm_rf(root)
    end
  end

  it "searches near files first, stops at its limits and refuses a partial rename" do
    root = File.join(Dir.tempdir, "treesitter-index-limits-#{Process.pid}")
    near = File.join(root, "z", "near")
    Dir.mkdir_p(near)
    Dir.mkdir_p(File.join(root, "a"))
    library = %({"add": 1}\n)
    paths = [File.join(near, "lib.json"), File.join(root, "z", "lib.json"), File.join(root, "a", "lib.json")]
    paths.each { |path| File.write(path, library) }
    begin
      index = TreeSitter::Index.new([root]) { |name| configuration if name == "json" }
      text = %({"main": "add"}\n)
      entry = index.open(File.join(near, "main.json"), configuration, ide_tree(text), text)
      found = -> { index.definitions(entry, 10).map(&.entry.path) }
      found.call.should eq(paths)
      index.truncated?.should be_false
      index.rename(entry, 10, "x").not_nil!.size.should eq(4)

      index.max_bytes = library.bytesize.to_i64 * 2
      found.call.should eq(paths.first(2))
      index.truncated?.should be_true
      index.references(entry, 10).first.entry.should be(entry)
      expect_raises(TreeSitter::Error, "too large") { index.rename(entry, 10, "x") }
      index.rename_range(entry, 10).should eq(9...14)
      unknown = %({"other": "none"}\n)
      other = index.open(File.join(near, "other.json"), configuration, ide_tree(unknown), unknown)
      expect_raises(TreeSitter::Error, "too large") { index.rename_range(other, 11) }
      index.close(other.path)

      index.max_bytes = 1_000_000_i64
      index.max_files = 1
      found.call.should eq(paths.first(1))
      index.truncated?.should be_true

      index.max_files = 100
      index.max_time = Time::Span.zero
      found.call.should be_empty
      index.truncated?.should be_true
      index.rename(entry, 10, "x").not_nil!.size.should eq(4)
      index.max_time.should eq(Time::Span.zero)
    ensure
      FileUtils.rm_rf(root)
    end
  end

  it "keeps a bounded number of files between searches" do
    root = File.join(Dir.tempdir, "treesitter-index-cache-#{Process.pid}")
    Dir.mkdir_p(root)
    source = %({"add": 1}\n)
    paths = Array.new(3) { |number| File.join(root, "#{number}.json").tap { |path| File.write(path, source) } }
    begin
      index = TreeSitter::Index.new { |name| configuration if name == "json" }
      index.max_bytes = source.bytesize.to_i64 * 2
      first = index.entry(paths[0]).not_nil!
      index.entry(paths[0]).should be(first)
      index.entry(paths[1])
      index.entry(paths[0]).should be(first)
      last = index.entry(paths[2])
      index.entry(paths[2]).should be(last)
      index.entry(paths[0]).should_not be(first)
    ensure
      FileUtils.rm_rf(root)
    end
  end

  it "keeps local names to their own document" do
    locals = TreeSitter::Query.new(JSON_GRAMMAR, <<-SCM)
      (object) @local.scope
      (pair key: (string) @local.definition.var)
      (pair value: (string) @local.reference)
      SCM
    local = TreeSitter::Index::Configuration.new("json", JSON_GRAMMAR, nil, locals)
    index = TreeSitter::Index.new { nil }
    text = %({"x": "x", "y": "x"}\n)
    entry = index.open("/tmp/a.json", local, ide_tree(text), text)
    index.definitions(entry, 17).map(&.range).should eq([1...4])
    index.references(entry, 17).map(&.range).should eq([1...4, 6...9, 16...19])
    index.hover(entry, 17).should eq([TreeSitter::Index::Hover.new("json", text.chomp, nil)])
  end
end

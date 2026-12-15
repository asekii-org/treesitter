# src/tree_sitter/lsp/features.cr

module TreeSitter::LSP
  # The language features, each writing the result of one request for a document.
  module Features
    # LSP `SymbolKind` by tag kind (tags query `@definition.<kind>`).
    SYMBOL_KINDS = {
      "module" => 2, "namespace" => 3, "package" => 4, "class" => 5, "method" => 6, "property" => 7, "field" => 8,
      "constructor" => 9, "enum" => 10, "interface" => 11, "function" => 12, "variable" => 13, "constant" => 14,
      "string" => 15, "number" => 16, "boolean" => 17, "array" => 18, "object" => 19, "key" => 20, "null" => 21,
      "enum_variant" => 22, "enumerator" => 22, "struct" => 23, "event" => 24, "operator" => 25, "type" => 26,
      "type_parameter" => 26, "macro" => 12, "implementation" => 5, "call" => 12, "reference" => 13, "var" => 13,
      "associated" => 22, "section" => 15,
    }

    # Syntax error severity by `initializationOptions.diagnostics` value; `"off"` reports none.
    SEVERITIES = {
      "error"       => Diagnostic::Severity::Error,
      "warning"     => Diagnostic::Severity::Warning,
      "information" => Diagnostic::Severity::Information,
      "hint"        => Diagnostic::Severity::Hint,
      "off"         => nil,
    }

    # Returns the LSP `SymbolKind` of tag kind *kind*.
    def self.symbol_kind(kind : String) : Int32
      SYMBOL_KINDS.fetch(kind, 13)
    end

    # Writes the diagnostics of *document* (`Diagnostics.collect`), syntax errors with *severity* (`nil` for none).
    def self.diagnostics(json : JSON::Builder, document : Document, severity : Diagnostic::Severity?) : Nil
      json.array do
        tree = document.tree || next
        query = document.grammar.try(&.diagnostics)
        Diagnostics.collect(tree.root, document.text.string, query, syntax_errors: severity).each do |diagnostic|
          json.object do
            json.field("range") { document.text.write_range(json, diagnostic.range.begin, diagnostic.range.end) }
            json.field "severity", diagnostic.severity.value
            json.field "source", "tree-sitter"
            json.field "message", diagnostic.message
          end
        end
      end
    end

    # Writes the folding ranges of *document* from its folds query, else from its multi-line named nodes.
    def self.folding_ranges(json : JSON::Builder, document : Document) : Nil
      json.array do
        tree = document.tree || next
        rows = if query = document.grammar.try(&.folds)
                 Folds.rows(query, tree.root, document.text.string)
               else
                 Folds.rows(tree.root)
               end
        rows.each do |range|
          json.object do
            json.field "startLine", range.begin
            json.field "endLine", range.end
          end
        end
      end
    end

    # Writes the document symbols of *document* (`Outline.build`).
    def self.document_symbols(json : JSON::Builder, document : Document) : Nil
      json.array do
        tree = document.tree || next
        grammar = document.grammar || next
        outlines = Outline.build(tree, document.text.string, tags: grammar.tags, locals: grammar.locals)
        outlines.each { |outline| symbol(json, document.text, outline) }
      end
    end

    private def self.symbol(json : JSON::Builder, text : Text, outline : Outline) : Nil
      tag = outline.tag
      json.object do
        json.field "name", tag.name
        json.field "kind", symbol_kind(tag.kind)
        json.field("range") { text.write_range(json, tag.range.begin, tag.range.end) }
        json.field("selectionRange") { text.write_range(json, tag.name_range.begin, tag.name_range.end) }
        unless outline.children.empty?
          json.field("children") { json.array { outline.children.each { |child| symbol(json, text, child) } } }
        end
      end
    end

    # Returns the local symbol at the position of *params*, with the locals of its document.
    def self.symbol(document : Document, params : JSON::Any) : {Locals, Node}?
      locals = document.locals || return
      byte = document.text.byte(params["position"])
      node = locals.symbol(byte) || return
      {locals, node}
    end

    # Writes the document highlights of the local symbol at the position of *params*: its definition as a write,
    # the other occurrences as reads.
    def self.document_highlights(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      json.array do
        locals, node = symbol(document, params) || next
        definition = locals.definition(node).try(&.node)
        locals.references(node).each do |found|
          json.object do
            json.field("range") { document.text.write_range(json, found.start_byte, found.end_byte) }
            json.field "kind", found == definition ? 3 : 2
          end
        end
      end
    end

    # Writes the range of the local symbol at the position of *params* when it has a definition, else `null`.
    def self.prepare_rename(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      locals, node = symbol(document, params) || return json.null
      return json.null unless locals.definition(node)
      document.text.write_range(json, node.start_byte, node.end_byte)
    end

    # Writes the workspace edit renaming every occurrence of the local symbol at the position of *params*, or
    # `null` when it has no definition.
    def self.rename(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      locals, node = symbol(document, params) || return json.null
      return json.null unless locals.definition(node)
      name = params["newName"].as_s
      json.object do
        json.field("changes") do
          json.object do
            json.field(document.uri) do
              json.array do
                locals.references(node).each do |found|
                  json.object do
                    json.field("range") { document.text.write_range(json, found.start_byte, found.end_byte) }
                    json.field "newText", name
                  end
                end
              end
            end
          end
        end
      end
    end

    # Writes, for each position of *params*, the chain of node ranges around it, innermost first
    # (`SelectionRanges.at`).
    def self.selection_ranges(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      json.array do
        params["positions"].as_a.each do |position|
          byte = document.text.byte(position)
          ranges = document.tree.try { |tree| SelectionRanges.at(tree.root, byte) } || [byte...byte]
          selection_range(json, document, ranges, 0)
        end
      end
    end

    private def self.selection_range(json : JSON::Builder, document : Document, ranges : Array(Range(Int32, Int32)),
                                     index : Int32) : Nil
      json.object do
        range = ranges[index]
        json.field("range") { document.text.write_range(json, range.begin, range.end) }
        json.field("parent") { selection_range(json, document, ranges, index + 1) } if index + 1 < ranges.size
      end
    end

    # Writes the edit that sets the indentation of the line of the position of *params* (`onTypeFormatting` after
    # a newline) from the indents query (`Indents.reindent`), or `null` when the query keeps it.
    def self.on_type_formatting(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      indents = document.grammar.try(&.indents)
      tree = document.tree
      return json.null unless indents && tree
      query, convention = indents
      row = params.dig("position", "line").as_i
      options = params["options"]
      tab_size = options["tabSize"]?.try(&.as_i?) || 4
      spaces = options["insertSpaces"]?.try(&.as_bool?) != false
      text = document.text
      edit = Indents.reindent(query, tree.root, text.string, row, convention: convention, width: tab_size,
        tabstop: tab_size, spaces: spaces)
      return json.null unless edit
      range, blanks = edit
      json.array do
        json.object do
          json.field("range") { text.write_range(json, range.begin, range.end) }
          json.field "newText", blanks
        end
      end
    end
  end
end

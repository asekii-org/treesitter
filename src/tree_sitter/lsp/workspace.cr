# src/tree_sitter/lsp/workspace.cr

module TreeSitter::LSP
  # :nodoc:
  # Answers the cross-file requests from an `Index` of the open documents and of the files below the workspace
  # folders, converting its byte offsets to positions in the server's encoding.
  class Workspace
    # The most definitions one hover shows.
    MAX_HOVER = 5

    # The most characters of a definition's first line one hover shows.
    MAX_DETAIL = 200

    @texts = {} of String => {Index::Entry, Text}
    @uris = {} of String => String

    def initialize(roots : Array(String), languages : Languages, @encoding : Encoding,
                   @documents : Hash(String, Document))
      @index = Index.new(roots) { |name| languages[name]?.try(&.configuration) }
    end

    # Writes the `SymbolInformation` of each definition whose name holds the characters of *query* in order,
    # ignoring case: those of the open documents first, then those of the other files.
    def symbols(json : JSON::Builder, query : String) : Nil
      sync
      json.array do
        @index.symbols(query).each do |entry, tag|
          json.object do
            json.field "name", tag.name
            json.field "kind", Features.symbol_kind(tag.kind)
            json.field("location") { location(json, entry, tag.range) }
          end
        end
      end
    end

    # Writes the locations of the definitions of the name at the position of *params* (`Index#definitions`), or
    # `null` when there are none.
    def definition(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      entry = sync(document) || return json.null
      found = @index.definitions(entry, document.text.byte(params["position"]))
      return json.null if found.empty?
      json.array { found.each { |location| location(json, location.entry, location.range) } }
    end

    # Writes the locations of the name at the position of *params* (`Index#references`), definitions only when
    # the request's context includes them.
    def references(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      json.array do
        entry = sync(document) || next
        definitions = params.dig?("context", "includeDeclaration").try(&.as_bool?) != false
        @index.references(entry, document.text.byte(params["position"]), definitions).each do |location|
          location(json, location.entry, location.range)
        end
      end
    end

    # Writes the range of the name at the position of *params* when it can be renamed (`Index#rename_range`), else
    # `null`.
    def prepare_rename(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      entry = sync(document) || return json.null
      range = @index.rename_range(entry, document.text.byte(params["position"])) || return json.null
      document.text.write_range(json, range.begin, range.end)
    end

    # Writes the workspace edit renaming the name at the position of *params* in every file (`Index#rename`), or
    # `null` when it has no definition.
    def rename(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      entry = sync(document) || return json.null
      edits = @index.rename(entry, document.text.byte(params["position"]), params["newName"].as_s) ||
              return json.null
      json.object do
        json.field("changes") do
          json.object do
            edits.each do |owner, changes|
              json.field(uri(owner)) do
                json.array do
                  changes.each do |edit|
                    json.object do
                      json.field("range") { range(json, owner, edit.range) }
                      json.field "newText", edit.text
                    end
                  end
                end
              end
            end
          end
        end
      end
    end

    # Writes the hover of the name at the position of *params* (`Index#hover`) as Markdown, or `null`.
    def hover(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      entry = sync(document) || return json.null
      hovers = @index.hover(entry, document.text.byte(params["position"]), MAX_HOVER)
      return json.null if hovers.empty?
      sections = hovers.map do |hover|
        line = hover.line
        line = line[0, MAX_DETAIL] if line.size > MAX_DETAIL
        section = "```#{hover.language}\n#{line}\n```"
        hover.docs.try { |docs| section = "#{section}\n\n#{docs}" }
        section
      end
      json.object do
        json.field "contents" do
          json.object do
            json.field "kind", "markdown"
            json.field "value", sections.join("\n\n---\n\n")
          end
        end
      end
    end

    # Writes the call hierarchy items at the position of *params* (`Index#call_targets`), or `null`.
    def prepare_call_hierarchy(json : JSON::Builder, document : Document, params : JSON::Any) : Nil
      entry = sync(document) || return json.null
      found = @index.call_targets(entry, document.text.byte(params["position"]))
      return json.null if found.empty?
      json.array { found.each { |owner, tag| write_item(json, owner, tag) } }
    end

    # Writes the incoming calls of the call hierarchy item of *params* (`Index#incoming_calls`); calls outside
    # every definition come from their file.
    def incoming_calls(json : JSON::Builder, params : JSON::Any) : Nil
      sync
      json.array do
        @index.incoming_calls(params.dig("item", "name").as_s).each do |call|
          json.object do
            json.field("from") do
              if tag = call.tag
                write_item(json, call.entry, tag)
              else
                write_file(json, call.entry)
              end
            end
            json.field("fromRanges") { json.array { call.ranges.each { |range| range(json, call.entry, range) } } }
          end
        end
      end
    end

    # Writes the outgoing calls of the call hierarchy item of *params* (`Index#outgoing_calls`).
    def outgoing_calls(json : JSON::Builder, params : JSON::Any) : Nil
      sync
      item = params["item"]
      json.array do
        entry = @index.entry(Document.path(item["uri"].as_s)) || next
        text = text(entry)
        within = text.byte(item["range"]["start"])...text.byte(item["range"]["end"])
        @index.outgoing_calls(entry, within).each do |call|
          tag = call.tag || next
          json.object do
            json.field("to") { write_item(json, call.entry, tag) }
            json.field("fromRanges") { json.array { call.ranges.each { |range| range(json, entry, range) } } }
          end
        end
      end
    end

    # Records every open document in the index and forgets closed ones and the texts of the last request; returns the
    # entry of *document*.
    private def sync(document : Document? = nil) : Index::Entry?
      @uris.clear
      @texts.clear
      found = nil
      @documents.each_value do |open|
        path = Document.path(open.uri)
        @uris[path] = open.uri
        grammar = open.grammar || next
        tree = open.tree || next
        locals = open.locals if open.same?(document)
        entry = @index.open(path, grammar.configuration, tree, open.text.string, locals)
        found = entry if open.same?(document)
      end
      @index.open_paths.each { |path| @index.close(path) unless @uris.has_key?(path) }
      found
    end

    private def uri(entry : Index::Entry) : String
      @uris[entry.path]? || "file://#{URI.encode_path(entry.path)}"
    end

    # Returns the text of *entry* in the server's encoding: its open document's, else one made once per request.
    private def text(entry : Index::Entry) : Text
      if (uri = @uris[entry.path]?) && (document = @documents[uri]?) && document.text.string.same?(entry.source)
        return document.text
      end
      cached = @texts[entry.path]?
      return cached[1] if cached && cached[0].same?(entry)
      text = Text.new(entry.source, @encoding)
      @texts[entry.path] = {entry, text}
      text
    end

    private def write_item(json : JSON::Builder, entry : Index::Entry, tag : Tag) : Nil
      json.object do
        json.field "name", tag.name
        json.field "kind", Features.symbol_kind(tag.kind)
        json.field "uri", uri(entry)
        json.field("range") { range(json, entry, tag.range) }
        json.field("selectionRange") { range(json, entry, tag.name_range) }
      end
    end

    # Writes a call hierarchy item for the file of *entry*, the caller of its calls outside every definition.
    private def write_file(json : JSON::Builder, entry : Index::Entry) : Nil
      json.object do
        json.field "name", File.basename(entry.path)
        json.field "kind", 1
        json.field "uri", uri(entry)
        json.field("range") { range(json, entry, 0...0) }
        json.field("selectionRange") { range(json, entry, 0...0) }
      end
    end

    private def location(json : JSON::Builder, entry : Index::Entry, range : Range(Int32, Int32)) : Nil
      json.object do
        json.field "uri", uri(entry)
        json.field("range") { range(json, entry, range) }
      end
    end

    private def range(json : JSON::Builder, entry : Index::Entry, range : Range(Int32, Int32)) : Nil
      text(entry).write_range(json, range.begin, range.end)
    end
  end
end

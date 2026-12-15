# src/tree_sitter/ide/index.cr

module TreeSitter
  # The definitions and references of open documents and of the files below some root directories, for
  # navigation across files: symbol search, goto definition, references, hover and call hierarchies.
  #
  # Each file's grammar is the one `FileType.detect` names for its path, resolved through the block given to
  # `.new`; its tags come from the grammar's tags query, else its locals query (`Outline.tags`). Names are matched
  # across files by their text only; a name under a position also resolves through the document's locals, so a
  # local variable finds its own definition and occurrences.
  #
  # ```
  # index = TreeSitter::Index.new(["/project"]) do |name|
  #   language = TreeSitter::Language.load(name)
  #   tags = TreeSitter::Queries.read(name, "tags").try { |text| TreeSitter::TagsConfiguration.new(language, text) }
  #   TreeSitter::Index::Configuration.new(name, language, tags, nil)
  # end
  # entry = index.open("/project/src/main.cr", configuration, tree, text)
  # index.definitions(entry, byte).each { |location| puts "#{location.entry.path} #{location.range}" }
  # ```
  #
  # Open documents are what `#open` was last given for them; other files are read again when their modification
  # time changes. Positions are byte offsets in each entry's `Entry#source`.
  class Index
    # The grammar queries the index reads a language with: *tags*, else *locals*; with neither its files have no
    # tags.
    record Configuration, name : String, language : Language, tags : TagsConfiguration?, locals : Query?

    # A span of bytes in an entry.
    record Location, entry : Entry, range : Range(Int32, Int32)

    # A group of calls: for `#incoming_calls`, the calls in *entry* made from the definition *tag* (`nil` outside
    # every definition); for `#outgoing_calls`, the calls to the definition *tag* in *entry*. *ranges* are the
    # called names.
    record Call, entry : Entry, tag : Tag?, ranges : Array(Range(Int32, Int32))

    # The hover of a definition: the first line of its node in *language*, stripped, and its documentation.
    record Hover, language : String, line : String, docs : String?

    # An open document or a file: its source, its tags and, when open, its tree.
    class Entry
      getter path : String
      getter configuration : Configuration
      getter source : String
      getter tree : Tree?

      @tags : Array(Tag)?
      @locals : Locals? | Bool
      @line_starts : Array(Int32)?

      protected def initialize(@path : String, @configuration : Configuration, @source : String, @tree : Tree?,
                               @tags : Array(Tag)?, locals : Locals? = nil)
        @locals = locals || false
      end

      # Returns the name of the entry's grammar.
      def language : String
        @configuration.name
      end

      # Returns the definitions and references of the source.
      def tags : Array(Tag)
        @tags ||= begin
          tree = @tree
          found = Outline.tags(tree, @source, tags: @configuration.tags, locals: @configuration.locals) if tree
          found || [] of Tag
        end
      end

      # Returns the locals of an open entry whose grammar has a locals query.
      def locals : Locals?
        cached = @locals
        return cached unless cached.is_a?(Bool)
        @locals = begin
          query = @configuration.locals
          tree = @tree
          Locals.new(query, tree.root, @source) if query && tree
        end
      end

      # Returns the text of *range*.
      def text(range : Range(Int32, Int32)) : String
        @source.byte_slice(range.begin, range.end - range.begin)
      end

      # Returns the row and byte column of *byte*.
      def point(byte : Int32) : Point
        starts = line_starts
        row = (starts.bsearch_index { |start| start > byte } || starts.size) - 1
        Point.new(row, byte - starts[row])
      end

      # Returns row *row* without its line break; empty beyond the last.
      def line(row : Int32) : String
        starts = line_starts
        return "" unless 0 <= row < starts.size
        stop = row + 1 < starts.size ? starts[row + 1] - 1 : @source.bytesize
        @source.byte_slice(starts[row], stop - starts[row]).chomp('\r')
      end

      private def line_starts : Array(Int32)
        @line_starts ||= begin
          starts = [0]
          offset = 0
          while found = @source.byte_index('\n'.ord, offset)
            starts << (offset = found + 1)
          end
          starts
        end
      end
    end

    # Directory names never searched, besides hidden ones (starting with a dot).
    SKIPPED = {"node_modules"}

    # The largest file searched, in bytes.
    MAX_FILE_SIZE = 1_048_576

    # The most results one search returns by default.
    LIMIT = 500

    # The tag kind of calls.
    CALL = "call"

    # The directories whose files are searched besides the open documents.
    property roots : Array(String)

    @open = {} of String => Entry
    @files = {} of String => {Time, Entry}
    @parsers = {} of String => Parser

    # Creates an index of the files below *roots*, resolving a grammar name to its configuration with
    # *configuration* (`nil` leaves that grammar's files out). The block is called once per name.
    def initialize(@roots : Array(String) = [] of String, &configuration : String -> Configuration?)
      @resolve = configuration
      @configurations = {} of String => Configuration?
    end

    # Records the document at *path* with its current *tree* of *source* and returns its entry. Giving the tree of
    # the previous call keeps its entry. *locals*, when the caller has them for *tree*, saves computing them again.
    def open(path : String, configuration : Configuration, tree : Tree, source : String,
             locals : Locals? = nil) : Entry
      cached = @open[path]?
      return cached if cached && cached.tree.same?(tree) && cached.configuration == configuration
      @open[path] = Entry.new(path, configuration, source, tree, nil, locals)
    end

    # Forgets the document at *path*; its file, if any, is searched again.
    def close(path : String) : Nil
      @open.delete(path)
    end

    # Returns the paths of the open documents.
    def open_paths : Array(String)
      @open.keys
    end

    # Returns the entry of the open document or of the file at *path*, or `nil` when it has no grammar.
    def entry(path : String) : Entry?
      @open[path]? || begin
        info = File.info?(path) || return
        file_entry(path, info) if info.file?
      end
    end

    # Yields *first*, the other open documents, then the files below the roots that are not open, each once.
    # Files are visited in path order, depth first, skipping symbolic links, hidden and `SKIPPED` directories and
    # files larger than `MAX_FILE_SIZE`.
    def each_entry(first : Entry? = nil, & : Entry ->) : Nil
      yield first if first
      @open.each_value { |entry| yield entry unless entry.same?(first) }
      each_file do |path, info|
        next if @open.has_key?(path) || first.try(&.path) == path
        entry = file_entry(path, info) || next
        yield entry
      end
    end

    # Returns the definitions whose name holds the characters of *query* in order, ignoring case, at most *limit*:
    # those of the open documents first.
    def symbols(query : String, limit : Int32 = LIMIT) : Array({Entry, Tag})
      needle = query.downcase.chars
      found = [] of {Entry, Tag}
      each_entry do |entry|
        entry.tags.each do |tag|
          next unless tag.definition? && matches?(tag.name, needle)
          found << {entry, tag}
          return found if found.size >= limit
        end
      end
      found
    end

    # Returns the definitions named *name*, those of *first* first, at most *limit*.
    def definitions(name : String, first : Entry? = nil, limit : Int32 = LIMIT) : Array({Entry, Tag})
      found = [] of {Entry, Tag}
      each_entry(first) do |entry|
        entry.tags.each do |tag|
          next unless tag.definition? && tag.name == name
          found << {entry, tag}
          return found if found.size >= limit
        end
      end
      found
    end

    # Returns the name at *byte* in the open *entry*: the locals symbol there, else the tag name there, else the
    # named leaf node there; `nil` when there is none.
    def name(entry : Entry, byte : Int32) : String?
      target(entry, byte).try &.[0]
    end

    # Returns where the name at *byte* in the open *entry* is defined: its locals definition, else the names of
    # the definitions with its name, *entry*'s first.
    def definitions(entry : Entry, byte : Int32, limit : Int32 = LIMIT) : Array(Location)
      name, _, locals, node = target(entry, byte) || return [] of Location
      if locals && node && (local = locals.definition(node))
        return [Location.new(entry, local.node.range)]
      end
      definitions(name, entry, limit).map { |(owner, tag)| Location.new(owner, tag.name_range) }
    end

    # Returns the occurrences of the name at *byte* in the open *entry*: its locals occurrences and, unless it is a
    # local name (its locals definition is not a tags definition), the tags with its name in every entry.
    # Definitions are left out without *definitions*.
    def references(entry : Entry, byte : Int32, definitions : Bool = true, limit : Int32 = LIMIT) : Array(Location)
      found = [] of Location
      seen = Set({String, Range(Int32, Int32)}).new
      add = ->(owner : Entry, range : Range(Int32, Int32)) do
        found << Location.new(owner, range) if seen.add?({owner.path, range})
        nil
      end
      name, _, locals, node = target(entry, byte) || return found
      local = locals.definition(node) if locals && node
      if locals && node
        locals.references(node).each do |occurrence|
          add.call(entry, occurrence.range) unless !definitions && local && occurrence == local.node
        end
      end
      return found if local && !global?(entry, local.node)
      each_entry(entry) do |owner|
        owner.tags.each do |tag|
          next unless tag.name == name && (definitions || !tag.definition?)
          add.call(owner, tag.name_range)
          return found if found.size >= limit
        end
      end
      found
    end

    # Returns the range of the name at *byte* in the open *entry* when `#rename` can rename it, else `nil`.
    def rename_range(entry : Entry, byte : Int32) : Range(Int32, Int32)?
      name, range, locals, node = target(entry, byte) || return
      return range if locals && node && locals.definition(node)
      range unless definitions(name, entry, 1).empty?
    end

    # Returns the edits that rename the name at *byte* in the open *entry* to *name*, by entry: every occurrence
    # `#references` finds, without its limit. Returns `nil` when the name has no definition.
    #
    # Names match across entries by text, so every definition and reference with the old name is renamed,
    # whichever scope it belongs to in another file.
    def rename(entry : Entry, byte : Int32, name : String) : Hash(Entry, Array(TextEdit))?
      rename_range(entry, byte) || return
      edits = {} of Entry => Array(TextEdit)
      references(entry, byte, limit: Int32::MAX).each do |location|
        (edits[location.entry] ||= [] of TextEdit) << TextEdit.new(location.range, name)
      end
      edits
    end

    # Returns the hovers of the name at *byte* in the open *entry*: its locals definition when it is a local name,
    # else each definition with its name, *entry*'s first, at most *limit*.
    def hover(entry : Entry, byte : Int32, limit : Int32 = 5) : Array(Hover)
      name, _, locals, node = target(entry, byte) || return [] of Hover
      if locals && node && (local = locals.definition(node)) && !global?(entry, local.node)
        return [Hover.new(entry.language, entry.line(local.node.start_point.row).strip, nil)]
      end
      definitions(name, entry, limit).map do |(owner, tag)|
        Hover.new(owner.language, owner.line(tag.start_point.row).strip, tag.docs.try(&.strip).presence)
      end
    end

    # Returns the definitions a call hierarchy starts from at *byte* in the open *entry*: the definition whose name
    # is there, else the definitions with the name there, *entry*'s first.
    def call_targets(entry : Entry, byte : Int32, limit : Int32 = LIMIT) : Array({Entry, Tag})
      name = target(entry, byte).try(&.[0]) || return [] of {Entry, Tag}
      here = entry.tags.find do |tag|
        tag.definition? && tag.name == name && tag.name_range.begin <= byte <= tag.name_range.end
      end
      here ? [{entry, here}] : definitions(name, entry, limit)
    end

    # Returns the calls to *name* in every entry, grouped by the innermost definition holding them, at most
    # *limit* groups.
    def incoming_calls(name : String, limit : Int32 = LIMIT) : Array(Call)
      found = [] of Call
      each_entry do |entry|
        callers = {} of Tag? => Array(Range(Int32, Int32))
        entry.tags.each do |tag|
          next unless tag.name == name && !tag.definition? && tag.kind == CALL
          caller = entry.tags.select { |other| other.definition? && inside?(tag.name_range, other.range) }
            .max_by? &.range.begin
          (callers[caller] ||= [] of Range(Int32, Int32)) << tag.name_range
        end
        callers.each do |caller, ranges|
          found << Call.new(entry, caller, ranges)
          return found if found.size >= limit
        end
      end
      found
    end

    # Returns the calls within *range* of *entry*, grouped by name, each to the first definition with that name,
    # *entry*'s first. Calls to names without a definition are left out.
    def outgoing_calls(entry : Entry, range : Range(Int32, Int32)) : Array(Call)
      calls = {} of String => Array(Range(Int32, Int32))
      entry.tags.each do |call|
        next unless !call.definition? && call.kind == CALL && inside?(call.name_range, range)
        (calls[call.name] ||= [] of Range(Int32, Int32)) << call.name_range
      end
      return [] of Call if calls.empty?
      targets = {} of String => {Entry, Tag}
      each_entry(entry) do |owner|
        owner.tags.each do |tag|
          targets[tag.name] ||= {owner, tag} if tag.definition? && calls.has_key?(tag.name)
        end
        break if targets.size == calls.size
      end
      calls.compact_map do |name, ranges|
        owner, tag = targets[name]? || next
        Call.new(owner, tag, ranges)
      end
    end

    # Returns the name at *byte* in *entry* with its range, and the locals and node resolving it when it is a
    # locals symbol.
    private def target(entry : Entry, byte : Int32) : {String, Range(Int32, Int32), Locals?, Node?}?
      tree = entry.tree || return
      if (locals = entry.locals) && (node = locals.symbol(byte))
        return {entry.text(node.range), node.range, locals, node}
      end
      if tag = entry.tags.find { |found| found.name_range.begin <= byte <= found.name_range.end }
        return {tag.name, tag.name_range, nil, nil}
      end
      node = tree.root.named_descendant(byte, byte) || return
      return unless node.child_count == 0
      name = entry.text(node.range)
      {name, node.range, nil, nil} unless name.empty?
    end

    # Whether *node*, a locals definition in *entry*, is also a tags definition there, which other files can
    # reference.
    private def global?(entry : Entry, node : Node) : Bool
      return false unless entry.configuration.tags
      range = node.range
      entry.tags.any? { |tag| tag.definition? && tag.name_range == range }
    end

    private def configuration(name : String) : Configuration?
      return @configurations[name] if @configurations.has_key?(name)
      @configurations[name] = @resolve.call(name)
    end

    private def file_entry(path : String, info : File::Info) : Entry?
      name = FileType.detect(path) || return
      configuration = configuration(name) || return
      return unless configuration.tags || configuration.locals
      cached = @files[path]?
      return cached[1] if cached && cached[0] == info.modification_time
      source = File.read(path) rescue return
      return unless source.valid_encoding?
      parser = @parsers[name] ||= Parser.new(configuration.language)
      tree = parser.parse(source)
      tags = Outline.tags(tree, source, tags: configuration.tags, locals: configuration.locals) || [] of Tag
      entry = Entry.new(path, configuration, source, nil, tags)
      @files[path] = {info.modification_time, entry}
      entry
    end

    private def each_file(& : String, File::Info ->) : Nil
      stack = @roots.reverse
      while directory = stack.pop?
        children = Dir.children(directory).sort! rescue next
        directories = [] of String
        children.each do |name|
          path = File.join(directory, name)
          info = File.info?(path, follow_symlinks: false) || next
          if info.directory?
            directories << path unless name.starts_with?('.') || SKIPPED.includes?(name)
          elsif info.file? && info.size <= MAX_FILE_SIZE
            yield path, info
          end
        end
        directories.reverse_each { |path| stack << path }
      end
    end

    private def inside?(inner : Range(Int32, Int32), outer : Range(Int32, Int32)) : Bool
      outer.begin <= inner.begin && inner.end <= outer.end
    end

    private def matches?(name : String, needle : Array(Char)) : Bool
      index = 0
      name.each_char do |char|
        break if index == needle.size
        index += 1 if char.downcase == needle[index]
      end
      index == needle.size
    end
  end
end

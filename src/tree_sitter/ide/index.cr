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
  #
  # A search visits the files closest to its document first and stops at `#max_files`, `#max_bytes` or
  # `#max_time`; `#truncated?` tells whether the last one did.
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

    # A file's entry, the modification time it was read at and the last search that used it.
    private class Cached
      getter time : Time
      getter entry : Entry
      property search : UInt64

      def initialize(@time : Time, @entry : Entry, @search : UInt64)
      end
    end

    # The directories whose files are searched besides the open documents.
    property roots : Array(String)

    # The most files one search visits, with or without a grammar.
    property max_files : Int32 = 50_000

    # The most bytes of source one search reads, and about the most kept in memory between searches.
    property max_bytes : Int64 = 67_108_864_i64

    # The longest one search visits files, or `nil` for no limit. `#rename` and `#rename_range` ignore it.
    property max_time : Time::Span? = 5.seconds

    # Returns whether the last search stopped at a limit, leaving files out.
    getter? truncated : Bool = false

    @open = {} of String => Entry
    @files = {} of String => Cached
    @files_bytes = 0_i64
    @search = 0_u64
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
        return unless info.file?
        configuration = file_configuration(path) || return
        @search += 1
        file_entry(path, info, configuration)
      end
    end

    # Yields *first*, the other open documents, then the files below the roots that are not open, each once.
    # Files are visited from the directory of *first* (else of the document opened last) outwards, each directory in
    # path order, depth first, skipping symbolic links, hidden and `SKIPPED` directories and files larger than
    # `MAX_FILE_SIZE`, until `#max_files`, `#max_bytes` or `#max_time` is reached (`#truncated?`).
    def each_entry(first : Entry? = nil, & : Entry ->) : Nil
      @truncated = false
      @search += 1
      yield first if first
      @open.each_value { |entry| yield entry unless entry.same?(first) }
      bytes = 0_i64
      each_file(first.try(&.path) || @open.last_key?) do |path, info|
        next if @open.has_key?(path) || first.try(&.path) == path
        configuration = file_configuration(path) || next
        bytes += info.size
        if bytes > @max_bytes
          @truncated = true
          break
        end
        entry = file_entry(path, info, configuration) || next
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

    # Returns the range of the name at *byte* in the open *entry* when `#rename` can rename it, else `nil`. Raises
    # `Error` when no definition was found but the search was `#truncated?`.
    def rename_range(entry : Entry, byte : Int32) : Range(Int32, Int32)?
      name, range, locals, node = target(entry, byte) || return
      return range if locals && node && locals.definition(node)
      range unless complete { definitions(name, entry, 1) }.empty?
    end

    # Returns the edits that rename the name at *byte* in the open *entry* to *name*, by entry: every occurrence
    # `#references` finds, without its limit. Returns `nil` when the name has no definition.
    #
    # Names match across entries by text, so every definition and reference with the old name is renamed,
    # whichever scope it belongs to in another file. Raises `Error` when the search was `#truncated?`, instead of
    # returning part of the edits.
    def rename(entry : Entry, byte : Int32, name : String) : Hash(Entry, Array(TextEdit))?
      rename_range(entry, byte) || return
      edits = {} of Entry => Array(TextEdit)
      complete { references(entry, byte, limit: Int32::MAX) }.each do |location|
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

    # Returns the configuration of the grammar of the file at *path* when it gives tags.
    private def file_configuration(path : String) : Configuration?
      name = FileType.detect(path) || return
      configuration = configuration(name) || return
      configuration if configuration.tags || configuration.locals
    end

    private def file_entry(path : String, info : File::Info, configuration : Configuration) : Entry?
      if cached = @files[path]?
        if cached.time == info.modification_time
          cached.search = @search
          return cached.entry
        end
        forget(path, cached)
      end
      source = File.read(path) rescue return
      return unless source.valid_encoding?
      entry = Entry.new(path, configuration, source, nil, file_tags(source, configuration))
      @files[path] = Cached.new(info.modification_time, entry, @search)
      @files_bytes += source.bytesize
      evict if @files_bytes > @max_bytes
      entry
    end

    # Returns the tags of *source*, freeing its tree at once: the collector does not see the size of trees.
    private def file_tags(source : String, configuration : Configuration) : Array(Tag)
      parser = @parsers[configuration.name] ||= Parser.new(configuration.language)
      tree = parser.parse(source)
      begin
        Outline.tags(tree, source, tags: configuration.tags, locals: configuration.locals) || [] of Tag
      ensure
        tree.finalize
      end
    end

    # Forgets the files the current search has not used. What it used is within `#max_bytes` itself, so this runs
    # about once per search and never drops what the same search just read.
    private def evict : Nil
      @files.select { |_, cached| cached.search != @search }.each { |path, cached| forget(path, cached) }
    end

    private def forget(path : String, cached : Cached) : Nil
      @files.delete(path)
      @files_bytes -= cached.entry.source.bytesize
    end

    # Returns the result of the search in the block, run without `#max_time`; raises when it left files out.
    private def complete(&)
      @truncated = false
      max_time, @max_time = @max_time, nil
      found = begin
        yield
      ensure
        @max_time = max_time
      end
      raise Error.new("cannot rename: the workspace is too large to search completely") if @truncated
      found
    end

    # Yields the files below the roots, those closest to the file *near* first, and sets `@truncated` when it stops
    # at a limit. Limits are checked for every directory entry, since most files may have no grammar.
    private def each_file(near : String?, & : String, File::Info ->) : Nil
      stack = @roots.reverse
      ancestors(near) { |directory| stack << directory } if near
      visited = Set(String).new
      files = 0
      started = Time.instant
      while directory = stack.pop?
        next unless visited.add?(directory)
        children = Dir.children(directory).sort! rescue next
        directories = [] of String
        children.each do |name|
          if files >= @max_files || @max_time.try { |limit| started.elapsed > limit }
            @truncated = true
            return
          end
          path = File.join(directory, name)
          info = File.info?(path, follow_symlinks: false) || next
          if info.directory?
            directories << path unless skipped?(name)
          else
            files += 1
            yield path, info if info.file? && info.size <= MAX_FILE_SIZE
          end
        end
        directories.reverse_each { |path| stack << path }
      end
    end

    # Yields the directories from the root holding the file *path* down to its own, as far as a search enters them.
    private def ancestors(path : String, & : String ->) : Nil
      directory = @roots.find { |root| path.starts_with?(File.join(root, "")) } || return
      parts = path[File.join(directory, "").size..].split('/')
      parts.pop
      yield directory
      parts.each do |name|
        directory = File.join(directory, name)
        return if skipped?(name) || !File.info?(directory, follow_symlinks: false).try(&.directory?)
        yield directory
      end
    end

    private def skipped?(directory : String) : Bool
      directory.starts_with?('.') || SKIPPED.includes?(directory)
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

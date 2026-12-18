# src/tree_sitter/lsp/grammar.cr

module TreeSitter::LSP
  # An installed grammar and its queries, each read and compiled the first time it is needed. A query that is not
  # installed, or that the grammar rejects, is `nil`; a rejected one is reported to the log once.
  class Grammar
    getter name : String
    getter language : Language

    @highlights : HighlightConfiguration? | Bool = false
    @locals : Query? | Bool = false
    @folds : Query? | Bool = false
    @diagnostics : Query? | Bool = false
    @indents : {Query, Indents::Convention}? | Bool = false
    @tags : TagsConfiguration? | Bool = false
    @configuration : Index::Configuration?

    # Creates the grammar *name* of *language*, reading queries from *directories* and reporting rejected ones to
    # *log*.
    def initialize(@name : String, @language : Language, @directories : Array(String), @log : String -> Nil)
    end

    # Returns the highlights configuration with its injections and locals, configured with
    # `SemanticTokens::HIGHLIGHT_NAMES`.
    def highlights : HighlightConfiguration?
      cached = @highlights
      return cached unless cached.is_a?(Bool)
      @highlights = compile("highlights") do
        highlights = read("highlights") || next
        config = HighlightConfiguration.new(@language, highlights, read("injections") || "", read("locals") || "",
          @name)
        config.configure(SemanticTokens::HIGHLIGHT_NAMES)
        config
      end
    end

    # Returns the locals query.
    def locals : Query?
      query(pointerof(@locals), "locals")
    end

    # Returns the folds query.
    def folds : Query?
      query(pointerof(@folds), "folds")
    end

    # Returns the diagnostics query.
    def diagnostics : Query?
      query(pointerof(@diagnostics), "diagnostics")
    end

    # Returns the indents query and its convention: Helix's when it captures `@outdent` or `@extend`, else
    # nvim-treesitter's.
    def indents : {Query, Indents::Convention}?
      cached = @indents
      return cached unless cached.is_a?(Bool)
      @indents = compile("indents") do
        query = Query.new(@language, read("indents") || next)
        helix = query.capture_names.any? { |name| name.in?("outdent", "outdent.always", "extend") }
        {query, helix ? Indents::Convention::Helix : Indents::Convention::Nvim}
      end
    end

    # Returns the tags configuration.
    def tags : TagsConfiguration?
      cached = @tags
      return cached unless cached.is_a?(Bool)
      @tags = compile("tags") do
        tags = read("tags") || next
        TagsConfiguration.new(@language, tags, read("locals") || "")
      end
    end

    # Returns the queries an `Index` reads the grammar's files with.
    def configuration : Index::Configuration
      @configuration ||= Index::Configuration.new(@name, @language, tags, locals)
    end

    private def query(cache : Pointer(Query? | Bool), kind : String) : Query?
      cached = cache.value
      return cached unless cached.is_a?(Bool)
      cache.value = compile(kind) { Query.new(@language, read(kind) || next) }
    end

    private def read(kind : String) : String?
      Queries.read(@name, kind, @directories)
    rescue ex : Error
      @log.call("#{@name}: #{ex.message}")
      nil
    end

    private def compile(kind : String, &)
      yield
    rescue ex : QueryError
      @log.call("#{@name}: #{kind} query rejected at byte #{ex.offset}: #{ex.message}")
      nil
    end
  end

  # The grammars a server loaded, by name.
  class Languages
    # Editors use shellscript for several incompatible shell dialects, so a recognized path is more specific.
    private PATH_FIRST_LANGUAGE_IDS = %w(shellscript)

    # The directories searched for query files, first match first.
    getter directories : Array(String)

    @grammars = {} of String => Grammar?

    # Creates a registry reading queries from *directories* (by default `Queries.directories`) and reporting
    # grammars that fail to load, or queries they reject, to *log*.
    def initialize(@directories : Array(String) = Queries.directories.dup, &log : String -> Nil)
      @log = log
    end

    # Returns the grammar *name* (`Language.load`), or `nil` when it cannot be loaded; a failure is logged once.
    def []?(name : String) : Grammar?
      return @grammars[name] if @grammars.has_key?(name)
      @grammars[name] = begin
        Grammar.new(name, Language.load(name), @directories, @log)
      rescue ex : Error
        @log.call(ex.message || "cannot load grammar #{name}")
        nil
      end
    end

    # Returns the possible grammar names for a document: its path or first line first for generic shell language
    # ids, otherwise its LSP language id first.
    def names_for_document(language_id : String, path : String, text : String) : Array(String)
      identified = FileType.for_language_id(language_id)
      detected = FileType.detect(path, text)
      names = language_id.in?(PATH_FIRST_LANGUAGE_IDS) ? {detected, identified} : {identified, detected}
      names.to_a.compact.uniq
    end

    # Returns the grammar for a document, using the first installed grammar from `#names_for_document`.
    def for_document(language_id : String, path : String, text : String) : Grammar?
      names_for_document(language_id, path, text).each do |name|
        self[name]?.try { |grammar| return grammar }
      end
      nil
    end

    # Returns the grammar for the injected language *name*: by LSP language id, else by name.
    def injected(name : String) : Grammar?
      FileType.for_language_id(name).try { |id| self[id]?.try { |grammar| return grammar } }
      self[name]?
    end
  end
end

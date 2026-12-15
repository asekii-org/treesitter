# src/tree_sitter/ide/outline.cr

module TreeSitter
  # A definition in a document's outline with the definitions nested inside it.
  #
  # The definitions come from a tags query (`tags.scm`), else from a locals query (`locals.scm`); a definition
  # whose tag spans only its name spans the node enclosing the name.
  #
  # ```
  # TreeSitter::Outline.build(tree, text, tags: tags_configuration).each do |outline|
  #   puts "#{outline.tag.kind} #{outline.tag.name} (#{outline.children.size} inside)"
  # end
  # ```
  struct Outline
    getter tag : Tag
    getter children : Array(Outline)

    def initialize(@tag : Tag, @children : Array(Outline))
    end

    # Locals definition kinds (`@local.definition.<kind>`) that are no outline entries.
    SKIPPED_KINDS = {"parameter", "import", "label"}

    # Returns the definitions and references in *tree*: those of *tags*, else the definitions of *locals* (as tags
    # of kind `var` when the capture names none); `nil` when both are `nil`.
    def self.tags(tree : Tree, source : String, *, tags : TagsConfiguration? = nil,
                  locals : Query? = nil) : Array(Tag)?
      if tags
        root = tree.root
        tags.tags(tree, source).map { |tag| tag.definition? ? widen(tag, root) : tag }
      elsif locals
        local_definitions(Locals.new(locals, tree.root, source))
      end
    end

    # Returns the definitions among `.tags`.
    def self.definitions(tree : Tree, source : String, *, tags : TagsConfiguration? = nil,
                         locals : Query? = nil) : Array(Tag)?
      self.tags(tree, source, tags: tags, locals: locals).try &.select(&.definition?)
    end

    # Returns the outline of the definitions in *tree* (`.definitions`), each nested in the innermost one whose
    # range holds it; empty when both queries are `nil`.
    def self.build(tree : Tree, source : String, *, tags : TagsConfiguration? = nil,
                   locals : Query? = nil) : Array(Outline)
      definitions = self.definitions(tree, source, tags: tags, locals: locals) || return [] of Outline
      nest(definitions)
    end

    # Returns *definitions* nested by range, each in the innermost one that holds its start.
    def self.nest(definitions : Array(Tag)) : Array(Outline)
      sorted = definitions.sort_by { |tag| {tag.range.begin, -tag.range.end} }
      outlines = [] of Outline
      nest(sorted, 0, Int32::MAX, outlines)
      outlines
    end

    private def self.nest(tags : Array(Tag), index : Int32, limit : Int32, into : Array(Outline)) : Int32
      while index < tags.size && tags[index].range.begin < limit
        tag = tags[index]
        children = [] of Outline
        index = nest(tags, index + 1, tag.range.end, children)
        into << Outline.new(tag, children)
      end
      index
    end

    private def self.local_definitions(locals : Locals) : Array(Tag)
      locals.definitions.compact_map do |definition|
        kind = definition.kind || "var"
        next if SKIPPED_KINDS.includes?(kind)
        name = definition.node
        whole = enclosing(name)
        Tag.new(kind, true, definition.name, whole.range, name.range, whole.start_point, whole.end_point, nil)
      end
    end

    # A tags pattern without `@name` tags only the name.
    private def self.widen(tag : Tag, root : Node) : Tag
      return tag unless tag.range == tag.name_range
      name = root.descendant(tag.name_range.begin, tag.name_range.end) || return tag
      whole = enclosing(name)
      tag.copy_with(range: whole.range, start_point: whole.start_point, end_point: whole.end_point)
    end

    # The nearest ancestor of *node* that spans more than *node*, or *node* itself at the root.
    private def self.enclosing(node : Node) : Node
      ancestor = node
      while parent = ancestor.parent
        ancestor = parent
        return ancestor unless ancestor.range == node.range
      end
      node
    end
  end
end

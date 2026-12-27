# src/tree_sitter/tree.cr

module TreeSitter
  # A syntax tree made by `Parser#parse`. Edit it with `edit` before passing it back to `parse` as the old tree, so
  # unchanged parts are reused. Freed when collected; the `Node`s taken from it keep it alive.
  class Tree
    # The grammar the tree was parsed with.
    getter language : Language

    # :nodoc:
    def initialize(@pointer : Void*, @language : Language)
    end

    # The root node.
    def root : Node
      Node.new(LibTreeSitter.ts_tree_root_node(@pointer), self)
    end

    # The root node with its positions moved forward by *byte* and *point*, for a tree parsed from a slice of a
    # larger text.
    def root(byte : Int32, point : Point) : Node
      Node.new(LibTreeSitter.ts_tree_root_node_with_offset(@pointer, byte.to_u32, point.to_lib), self)
    end

    # A `TreeCursor` on the root node.
    def walk : TreeCursor
      root.walk
    end

    # Adjusts the tree's positions for *edit*, which already happened to the text.
    def edit(edit : Edit) : Nil
      raw = edit.to_lib
      LibTreeSitter.ts_tree_edit(@pointer, pointerof(raw))
      TreeSitter.keep_alive(self)
    end

    # Where the syntax differs between *old*, edited to match this tree's text, and this tree. Text edited without a
    # change in structure is not included, so a highlighter also refreshes the edited lines.
    def changed_regions(old : Tree) : Array(Region)
      count = 0_u32
      pointer = LibTreeSitter.ts_tree_get_changed_ranges(old, @pointer, pointerof(count))
      TreeSitter.keep_alive(old)
      TreeSitter.keep_alive(self)
      take_regions(pointer, count)
    end

    # The regions the tree was parsed from (`Parser#included_regions=`); one region spanning everything when none
    # were set.
    def included_regions : Array(Region)
      count = 0_u32
      pointer = LibTreeSitter.ts_tree_included_ranges(@pointer, pointerof(count))
      TreeSitter.keep_alive(self)
      take_regions(pointer, count)
    end

    # An independent copy, cheap to make, for use on another fiber or as a snapshot.
    def copy : Tree
      pointer = LibTreeSitter.ts_tree_copy(@pointer)
      TreeSitter.keep_alive(self)
      Tree.new(pointer, @language)
    end

    # Writes the tree as a Graphviz DOT graph to *file*.
    def print_dot_graph(file : IO::FileDescriptor) : Nil
      file.flush
      LibTreeSitter.ts_tree_print_dot_graph(@pointer, file.fd)
      TreeSitter.keep_alive(self)
    end

    # :nodoc:
    def to_unsafe : Void*
      @pointer
    end

    # :nodoc:
    # Safe to call early, once nothing uses the tree or its nodes.
    def finalize
      LibTreeSitter.ts_tree_delete(@pointer)
      @pointer = Pointer(Void).null
    end

    private def take_regions(pointer : LibTreeSitter::Range*, count : UInt32) : Array(Region)
      return [] of Region if pointer.null?
      found = Array(Region).new(count.to_i) { |index| Region.of(pointer[index]) }
      LibC.free(pointer.as(Void*))
      found
    end
  end
end

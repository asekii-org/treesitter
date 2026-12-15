# src/tree_sitter/ide/selection_ranges.cr

module TreeSitter
  # Nested byte ranges around a position, for growing and shrinking a selection by syntax.
  module SelectionRanges
    # Returns the distinct ranges of the named node at *byte* under *root* and of each of its ancestors, innermost
    # first; `[byte...byte]` when no named node holds *byte*.
    #
    # ```
    # TreeSitter::SelectionRanges.at(tree.root, 12) # => [10...14, 8...20, 0...42]
    # ```
    def self.at(root : Node, byte : Int32) : Array(Range(Int32, Int32))
      ranges = [] of Range(Int32, Int32)
      node = root.named_descendant(byte, byte)
      while node
        range = node.range
        ranges << range unless ranges.last? == range
        node = node.parent
      end
      ranges << (byte...byte) if ranges.empty?
      ranges
    end
  end
end

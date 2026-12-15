# src/tree_sitter/ide/text_edit.cr

module TreeSitter
  # A replacement of the bytes in *range* of a text by *text*.
  record TextEdit, range : Range(Int32, Int32), text : String
end

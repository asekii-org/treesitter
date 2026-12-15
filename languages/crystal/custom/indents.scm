; Crystal indents for tree-sitter-crystal (crystal-lang-tools/tree-sitter-crystal), nvim-treesitter convention.

[
  (annotation_def)
  (begin)
  (block)
  (c_struct_def)
  (case)
  (class_def)
  (enum_def)
  (fun_def)
  (if)
  (lib_def)
  (macro_def)
  (method_def)
  (module_def)
  (proc)
  (select)
  (struct_def)
  (union_def)
  (unless)
  (until)
  (while)
] @indent.begin

[
  (macro_begin)
  (macro_for)
  (macro_if)
  (macro_unless)
  (macro_verbatim)
] @indent.begin

[
  (argument_list)
  (array)
  (hash)
  (named_tuple)
  (param_list)
  (tuple)
] @indent.begin

[
  "end"
  ")"
  "]"
  "}"
] @indent.end

[
  "end"
  ")"
  "]"
  "}"
  (else)
  (elsif)
  (ensure)
  (in)
  (rescue)
  (when)
] @indent.branch

; `{% else %}`, `{% elsif %}` and `{% end %}` close a macro block
("{%" @indent.branch
  .
  [
    "else"
    "elsif"
    "end"
  ])

(heredoc_body) @indent.ignore

(comment) @indent.auto

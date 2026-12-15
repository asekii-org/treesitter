; Lua locals for tree-sitter-lua (tree-sitter-grammars/tree-sitter-lua): the nvim-treesitter query, with
; plain assignments reusing an enclosing declaration and `local x` without a value declaring x.

; Scopes
[
  (chunk)
  (do_statement)
  (while_statement)
  (repeat_statement)
  (if_statement)
  (for_statement)
  (function_declaration)
  (function_definition)
] @local.scope

; Definitions

; `local x` and `local x = ...` declare a new variable in the current scope
(variable_declaration
  (variable_list
    (identifier) @local.definition.var))

(variable_declaration
  (assignment_statement
    (variable_list
      (identifier) @local.definition.var)))

; `x = ...` without `local` assigns to a variable an enclosing scope declared, else defines a global
((assignment_statement
  (variable_list
    (identifier) @local.definition.var)) @_assignment
  (#not-has-parent? @_assignment variable_declaration)
  (#set! definition.var.scope existing))

(assignment_statement
  (variable_list
    (dot_index_expression
      .
      (_) @local.definition.associated
      (identifier) @local.definition.var)))

((function_declaration
  name: (identifier) @local.definition.function)
  (#set! definition.function.scope "parent"))

((function_declaration
  name: (dot_index_expression
    .
    (_) @local.definition.associated
    (identifier) @local.definition.function))
  (#set! definition.method.scope "parent"))

((function_declaration
  name: (method_index_expression
    .
    (_) @local.definition.associated
    (identifier) @local.definition.method))
  (#set! definition.method.scope "parent"))

(for_generic_clause
  (variable_list
    (identifier) @local.definition.var))

(for_numeric_clause
  name: (identifier) @local.definition.var)

(parameters
  (identifier) @local.definition.parameter)

; References
(identifier) @local.reference

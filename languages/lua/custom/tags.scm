(function_declaration
  name: [
    (identifier) @name.definition.function
    (dot_index_expression
      field: (identifier) @name.definition.function)
  ]) @definition.function

(function_declaration
  name: (method_index_expression
    method: (identifier) @name.definition.method)) @definition.method

(assignment_statement
  (variable_list .
    name: [
      (identifier) @name.definition.function
      (dot_index_expression
        field: (identifier) @name.definition.function)
    ])
  (expression_list .
    value: (function_definition))) @definition.function

(table_constructor
  (field
    name: (identifier) @name.definition.function
    value: (function_definition))) @definition.function

(function_call
  name: [
    (identifier) @name.reference.call
    (dot_index_expression
      field: (identifier) @name.reference.call)
    (method_index_expression
      method: (identifier) @name.reference.method)
  ]) @reference.call

; Module tables: `local M = {}` at the top level

(chunk
  (variable_declaration
    (assignment_statement
      (variable_list
        .
        name: (identifier) @name.definition.module)
      (expression_list
        .
        value: (table_constructor)))) @definition.module)

; Constants: top-level ALL_CAPS assignments

((chunk
  (variable_declaration
    (assignment_statement
      (variable_list
        .
        name: (identifier) @name.definition.constant)
      (expression_list
        .
        value: [(number) (string) (true) (false)]))) @definition.constant)
  (#lua-match? @name.definition.constant "^[A-Z][A-Z_0-9]+$"))

; Fields of module tables: `M.VERSION = "1"`

((assignment_statement
  (variable_list
    .
    name: (dot_index_expression
      field: (identifier) @name.definition.field))
  (expression_list
    .
    value: [(number) (string) (true) (false) (table_constructor)])) @definition.field)

; Required modules

(function_call
  name: (identifier) @_require
  arguments: (arguments
    .
    (string
      content: (string_content) @name.reference.module))
  (#eq? @_require "require")) @reference.module

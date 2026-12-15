; Keywords
"return" @keyword.return

[
  "goto"
  "in"
  "local"
] @keyword

(break_statement) @keyword

(do_statement
  [
    "do"
    "end"
  ] @keyword)

(while_statement
  [
    "while"
    "do"
    "end"
  ] @keyword.repeat)

(repeat_statement
  [
    "repeat"
    "until"
  ] @keyword.repeat)

(if_statement
  [
    "if"
    "elseif"
    "else"
    "then"
    "end"
  ] @keyword.conditional)

(elseif_statement
  [
    "elseif"
    "then"
    "end"
  ] @keyword.conditional)

(else_statement
  [
    "else"
    "end"
  ] @keyword.conditional)

(for_statement
  [
    "for"
    "do"
    "end"
  ] @keyword.repeat)

(function_declaration
  [
    "function"
    "end"
  ] @keyword.function)

(function_definition
  [
    "function"
    "end"
  ] @keyword.function)

; Operators
(binary_expression
  operator: _ @operator)

(unary_expression
  operator: _ @operator)

"=" @operator

[
  "and"
  "not"
  "or"
] @keyword.operator

; Punctuations
[
  ";"
  ":"
  "::"
  ","
  "."
] @punctuation.delimiter

; Brackets
[
  "("
  ")"
  "["
  "]"
  "{"
  "}"
] @punctuation.bracket

; Variables
(identifier) @variable

((identifier) @constant.builtin
  (#eq? @constant.builtin "_VERSION"))

((identifier) @variable.builtin
  (#eq? @variable.builtin "self"))

((identifier) @module.builtin
  (#any-of? @module.builtin "_G" "debug" "io" "jit" "math" "os" "package" "string" "table" "utf8"))

((identifier) @keyword.coroutine
  (#eq? @keyword.coroutine "coroutine"))

(variable_list
  (attribute
    "<" @punctuation.bracket
    (identifier) @attribute
    ">" @punctuation.bracket))

; Labels
(label_statement
  (identifier) @label)

(goto_statement
  (identifier) @label)

; Constants
((identifier) @constant
  (#lua-match? @constant "^[A-Z][A-Z_0-9]*$"))

(nil) @constant.builtin

[
  (false)
  (true)
] @boolean

; Tables
(field
  name: (identifier) @property)

(dot_index_expression
  field: (identifier) @variable.member)

(table_constructor
  [
    "{"
    "}"
  ] @constructor)

; Functions
(parameters
  (identifier) @variable.parameter)

(vararg_expression) @variable.parameter.builtin

(function_declaration
  name: [
    (identifier) @function
    (dot_index_expression
      field: (identifier) @function)
  ])

(function_declaration
  name: (method_index_expression
    method: (identifier) @function.method))

(assignment_statement
  (variable_list
    .
    name: [
      (identifier) @function
      (dot_index_expression
        field: (identifier) @function)
    ])
  (expression_list
    .
    value: (function_definition)))

(table_constructor
  (field
    name: (identifier) @function
    value: (function_definition)))

(function_call
  name: [
    (identifier) @function.call
    (dot_index_expression
      field: (identifier) @function.call)
    (method_index_expression
      method: (identifier) @function.method.call)
  ])

(function_call
  (identifier) @function.builtin
  (#any-of? @function.builtin
    ; built-in functions in Lua 5.1
    "assert" "collectgarbage" "dofile" "error" "getfenv" "getmetatable" "ipairs" "load" "loadfile"
    "loadstring" "module" "next" "pairs" "pcall" "print" "rawequal" "rawget" "rawlen" "rawset"
    "require" "select" "setfenv" "setmetatable" "tonumber" "tostring" "type" "unpack" "xpcall"
    "__add" "__band" "__bnot" "__bor" "__bxor" "__call" "__concat" "__div" "__eq" "__gc" "__idiv"
    "__index" "__le" "__len" "__lt" "__metatable" "__mod" "__mul" "__name" "__newindex" "__pairs"
    "__pow" "__shl" "__shr" "__sub" "__tostring" "__unm"))

; Others
(comment) @comment @spell

((comment) @comment.documentation
  (#lua-match? @comment.documentation "^[-][-][-]"))

((comment) @comment.documentation
  (#lua-match? @comment.documentation "^[-][-](%s?)@"))

(hash_bang_line) @keyword.directive

(number) @number

(string) @string

(escape_sequence) @string.escape

; string.match("123", "%d+")
(function_call
  (dot_index_expression
    field: (identifier) @_method
    (#any-of? @_method "find" "match" "gmatch" "gsub"))
  arguments: (arguments
    .
    (_)
    .
    (string
      content: (string_content) @string.regexp)))

;("123"):match("%d+")
(function_call
  (method_index_expression
    method: (identifier) @_method
    (#any-of? @_method "find" "match" "gmatch" "gsub"))
  arguments: (arguments
    .
    (string
      content: (string_content) @string.regexp)))

; Additions (languages/lua/custom). A node takes the last pattern that captures it.

; Embedding hosts and LuaJIT libraries
((identifier) @module.builtin
  (#any-of? @module.builtin "bit" "bit32" "ffi" "love" "vim"))

; Standard library functions: `string.format`, `table.insert`, `vim.api.nvim_echo`, ...
(function_call
  name: (dot_index_expression
    table: (identifier) @_library
    field: (identifier) @function.builtin)
  (#any-of? @_library
    "bit" "bit32" "coroutine" "debug" "ffi" "io" "jit" "math" "os" "package" "string" "table" "utf8"))

(function_call
  name: (dot_index_expression
    table: (dot_index_expression
      table: (identifier) @_vim)
    field: (identifier) @function.builtin)
  (#eq? @_vim "vim"))

; `require("module")`
(function_call
  name: (identifier) @_require
  arguments: (arguments
    .
    (string
      content: (string_content) @module))
  (#eq? @_require "require"))

(function_call
  name: (identifier) @keyword.import
  (#eq? @keyword.import "require"))

; Errors
(function_call
  name: (identifier) @keyword.exception
  (#any-of? @keyword.exception "error" "assert" "pcall" "xpcall"))

; Metamethods defined in tables, by assignment or as functions
((field
  name: (identifier) @function.method.builtin)
  (#lua-match? @function.method.builtin "^__%a+$"))

((dot_index_expression
  field: (identifier) @function.method.builtin)
  (#lua-match? @function.method.builtin "^__%a+$"))

((function_declaration
  name: (dot_index_expression
    field: (identifier) @function.method.builtin))
  (#lua-match? @function.method.builtin "^__%a+$"))

; Constructors: `Class.new(...)` and `Class:new(...)`
(function_call
  name: [
    (dot_index_expression field: (identifier) @constructor)
    (method_index_expression method: (identifier) @constructor)
  ]
  (#any-of? @constructor "new" "create"))

(function_declaration
  name: [
    (dot_index_expression field: (identifier) @constructor)
    (method_index_expression method: (identifier) @constructor)
  ]
  (#any-of? @constructor "new" "create"))

; `self` and the implicit parameter of `function T:m()`
((identifier) @variable.builtin
  (#eq? @variable.builtin "self"))

; Tables used as modules: `local M = {}` and `return M`
(variable_declaration
  (assignment_statement
    (variable_list
      .
      name: (identifier) @module)
    (expression_list
      .
      value: (table_constructor) @_table))
  (#lua-match? @module "^[A-Z]")
  (#eq? @_table "{}"))

(chunk
  (return_statement
    (expression_list
      .
      (identifier) @module .))
  (#lua-match? @module "^[A-Z]"))

; Constants (re-applied after the additions above)
((identifier) @constant
  (#lua-match? @constant "^[A-Z][A-Z_0-9]+$"))

; Strings that are only keys: `t["key"]`
(bracket_index_expression
  field: (string
    content: (string_content) @property))

; Comment tags
((comment) @comment.todo
  (#lua-match? @comment.todo "^%-%-+%s*TODO"))

((comment) @comment.error
  (#lua-match? @comment.error "^%-%-+%s*FIXME"))

((comment) @comment.note
  (#lua-match? @comment.note "^%-%-+%s*NOTE"))

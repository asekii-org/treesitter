; Crystal highlights for tree-sitter-crystal (crystal-lang-tools/tree-sitter-crystal).
;
; Capture names follow nvim-treesitter. A node takes the last pattern that captures it, so general patterns come
; first and specific ones later.

; Identifiers and types (overridden below)

(identifier) @variable

[
  (constant)
  (generic_instance_type)
  (generic_type)
] @type

(macro_var) @variable

[
  (class_var)
  (instance_var)
] @variable.member

(global_var) @variable.builtin

(special_variable) @variable.builtin

(underscore) @character.special

; Punctuation and operators

[
  ","
  ";"
  "."
  ":"
] @punctuation.delimiter

[
  "("
  ")"
  "["
  "@["
  "]"
  "{"
  "}"
] @punctuation.bracket

[
  "="
  "=>"
  "->"
  "&"
  "*"
  "**"
  (operator)
] @operator

(index_call
  method: (operator) @punctuation.bracket
  [
    "]"
    "]?"
  ] @punctuation.bracket)

(block
  "|" @punctuation.bracket)

(union_type
  "|" @operator)

[
  (nilable_constant "?")
  (nilable_type "?")
] @type

(range
  operator: _ @operator)

(conditional
  [
    "?"
    ":"
  ] @keyword.conditional.ternary)

[
  (and)
  (or)
  (not)
] @operator

; Keywords

[
  "alias"
  "annotation"
  "asm"
  "begin"
  "do"
  "end"
  "forall"
  "in"
  "of"
  "out"
  "select"
  "then"
  "type"
  "uninitialized"
  "verbatim"
  "with"
] @keyword

[
  "alignof"
  "instance_alignof"
  "instance_sizeof"
  "offsetof"
  "pointerof"
  "sizeof"
  "typeof"
] @keyword.operator

[
  "class"
  "enum"
  "lib"
  "module"
  "struct"
  "union"
] @keyword.type

[
  "def"
  "fun"
  "macro"
] @keyword.function

[
  "case"
  "else"
  "elsif"
  "if"
  "unless"
  "when"
] @keyword.conditional

[
  "for"
  "until"
  "while"
] @keyword.repeat

[
  "break"
  "next"
  "return"
  "yield"
] @keyword.return

[
  "ensure"
  "rescue"
] @keyword.exception

[
  "extend"
  "include"
  "require"
] @keyword.import

[
  (private)
  (protected)
  "abstract"
] @keyword.modifier

[
  "{%"
  "%}"
  "{{"
  "}}"
] @keyword.directive

(loc_pragma_location) @keyword.directive
(loc_pragma_push) @keyword.directive
(loc_pragma_pop) @keyword.directive

; Literals

(string) @string

(chained_string) @string

(char) @character

(command) @string.special

(heredoc_body) @string

[
  (heredoc_start)
  (heredoc_end)
] @label

(escape_sequence) @string.escape

(regex
  "/" @punctuation.bracket)

(regex
  (literal_content) @string.regexp)

(regex_modifier) @character.special

(symbol) @string.special.symbol

(symbol
  [
    ":"
    ":\""
    "\""
  ] @string.special.symbol)

(integer) @number

(float) @number.float

[
  (true)
  (false)
] @boolean

(nil) @constant.builtin

(pseudo_constant) @constant.builtin

(self) @variable.builtin

(interpolation
  "#{" @punctuation.special
  "}" @punctuation.special)

; `%w(...)` and `%i(...)` literals

(array_like
  name: (_) @type)

(hash_like
  name: (_) @type)

; Comments

(comment) @comment @spell

((comment) @comment.todo
  (#match? @comment.todo "^#\\s*(TODO|FIXME|XXX|HACK|BUG|OPTIMIZE|NOTE)\\b"))

(
  (comment)+ @comment.documentation
  .
  [
    (class_def)
    (struct_def)
    (method_def)
    (abstract_method_def)
    (macro_def)
    (module_def)
    (enum_def)
    (annotation_def)
    (lib_def)
    (type_def)
    (c_struct_def)
    (union_def)
    (alias)
    (const_assign)
    (fun_def)
    (annotation)
  ]
)

; Constants

(const_assign
  lhs: (constant) @constant)

((constant) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))

(enum_def
  body: (expressions
    (constant) @constant))

(enum_def
  body: (expressions
    (const_assign
      lhs: (constant) @constant)))

; Built-in types

((constant) @type.builtin
  (#any-of? @type.builtin
    "Array" "Bool" "Bytes" "Char" "Class" "Comparable" "Deque" "Enum" "Enumerable" "Exception" "Float" "Float32" "Float64" "Hash"
    "IO" "Indexable" "Int" "Int8" "Int16" "Int32" "Int64" "Int128" "Iterable" "Iterator" "NamedTuple" "Nil"
    "NoReturn" "Number" "Object" "Pointer" "Proc" "Range" "Reference" "Regex" "Set" "Slice" "StaticArray" "String"
    "Struct" "Symbol" "Tuple" "UInt8" "UInt16" "UInt32" "UInt64" "UInt128" "Union" "Value" "Void"))

; Definitions

(class_def
  name: [
    (constant) @type.definition
    (generic_type (constant) @type.definition)
  ])

(struct_def
  name: [
    (constant) @type.definition
    (generic_type (constant) @type.definition)
  ])

[
  (enum_def name: (constant) @type.definition)
  (c_struct_def name: (constant) @type.definition)
  (union_def name: (constant) @type.definition)
  (alias name: (constant) @type.definition)
  (type_def name: (constant) @type.definition)
  (annotation_def name: (constant) @attribute)
]

(module_def
  name: [
    (constant) @module
    (generic_type (constant) @module)
  ])

(lib_def
  name: (constant) @module)

(generic_type
  params: (param_list
    (constant) @type.parameter))

(forall
  (constant) @type.parameter)

; Annotations

(annotation
  (constant) @attribute)

(annotation
  "@[" @attribute
  "]" @attribute)

; Parameters

(param
  name: (identifier) @variable.parameter)

(param
  extern_name: (identifier) @label)

(param
  name: (instance_var) @variable.member)

(param
  name: (class_var) @variable.member)

[
  (splat_param name: (identifier) @variable.parameter)
  (double_splat_param name: (identifier) @variable.parameter)
  (block_param name: (identifier) @variable.parameter)
  (fun_param name: (identifier) @variable.parameter)
]

(rescue
  variable: (identifier) @variable.parameter)

(macro_for
  var: (identifier) @variable.parameter)

; Named tuples and named arguments

(named_expr
  name: (identifier) @property
  ":" @property)

(named_expr
  name: (string) @property
  ":" @property)

(named_type
  name: (identifier) @property)

(hash_entry
  (symbol) @property)

(c_struct_fields
  name: (identifier) @variable.member)

(union_fields
  name: (identifier) @variable.member)

; Calls

(call
  method: (_) @function.method.call)

(implicit_object_call
  method: (_) @function.method.call)

(method_proc
  method: (_) @function.method.call)

(assign_call
  method: (_) @function.method.call)

(call
  method: (operator) @operator)

(call
  receiver: (constant)
  method: (identifier) @constructor
  (#eq? @constructor "new"))

((call
  !receiver
  method: (identifier) @function.builtin)
  (#any-of? @function.builtin
    "abort" "at_exit" "caller" "exit" "gets" "loop" "p" "p!" "pp" "pp!" "print" "printf" "puts" "rand" "read_line"
    "sleep" "spawn" "sprintf" "system" "timeout_select_action"))

((call
  !receiver
  method: (identifier) @keyword.exception)
  (#eq? @keyword.exception "raise"))

((call
  method: (identifier) @keyword.operator)
  (#any-of? @keyword.operator "as" "as?" "is_a?" "nil?" "responds_to?" "!"))

((call
  !receiver
  method: (identifier) @keyword)
  (#any-of? @keyword "record" "def_equals" "def_hash" "def_equals_and_hash" "delegate" "forward_missing_to"))

((identifier) @keyword.exception
  (#eq? @keyword.exception "raise"))

((identifier) @function.builtin
  (#eq? @function.builtin "debugger"))

; Accessor macros: the macro is a keyword and each name it defines a method

(call
  method: (identifier) @keyword.modifier
  arguments: (argument_list
    [
      (identifier) @function.method
      (symbol) @function.method
      (type_declaration
        var: (_) @function.method)
      (assign
        lhs: (_) @function.method)
    ])
  (#match? @keyword.modifier "^(class_)?(getter|setter|property)[?!]?$"))

(call
  method: (identifier) @keyword.modifier
  (#match? @keyword.modifier "^(class_)?(getter|setter|property)[?!]?$"))

; Method, macro and C function definitions

(method_def
  name: [(identifier) (operator)] @function.method)

(abstract_method_def
  name: [(identifier) (operator)] @function.method)

(method_def
  name: (identifier) @constructor
  (#eq? @constructor "initialize"))

(method_def
  class: (_) @type)

(macro_def
  name: [(identifier) (operator)] @function.macro)

(fun_def
  name: (_) @function
  real_name: (_)? @function)

(macro_expression
  (call
    method: (identifier) @function.macro))

; Pseudo-methods and keywords parsed as identifiers

((identifier) @variable.builtin
  (#any-of? @variable.builtin "previous_def" "super"))

((identifier) @keyword.directive
  (#any-of? @keyword.directive "__FILE__" "__DIR__" "__LINE__" "__END_LINE__"))

; `@ivar` and `@@cvar` stay members wherever they appear

[
  (class_var)
  (instance_var)
] @variable.member

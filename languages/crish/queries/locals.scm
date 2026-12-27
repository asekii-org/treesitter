; Variables only: functions have a namespace of their own and are in tags.scm.
; A block-local variable is taken to belong to the whole function.

[
  (program)
  (function_definition)
] @local.scope

(variable_expansion
  (variable_name) @local.reference)

(for_statement
  variable: (variable_name) @local.definition.var)

(command
  name: (word) @_command
  .
  argument: (word)* @_option
  .
  argument: (word) @local.definition.var
  (#eq? @_command "set")
  (#match? @_option "^-")
  (#not-match? @_option "^(--(erase|query|show|names)|-[a-zA-Z]*[eqSn][a-zA-Z]*)$")
  (#match? @local.definition.var "^[A-Za-z0-9_]+$"))

(command
  name: (word) @_command
  argument: (word) @local.definition.var
  .
  (#eq? @_command "read")
  (#match? @local.definition.var "^[A-Za-z0-9_]+$"))

(function_definition
  option: (word) @_flag
  .
  option: (word)* @_names
  .
  option: (word) @local.definition.parameter
  (#any-of? @_flag "-a" "--argument-names")
  (#not-match? @_names "^-")
  (#match? @local.definition.parameter "^[A-Za-z0-9_]+$"))

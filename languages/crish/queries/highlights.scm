; Later patterns win over earlier ones.

(comment) @comment

((program . (comment) @keyword.directive)
  (#match? @keyword.directive "^#!"))

; Words and values

(integer) @number

(float) @number.float

[
  (single_quote_string)
  (double_quote_string)
] @string

[
  (escape_sequence)
  (line_continuation)
] @string.escape

[
  (glob)
  (home_dir_expansion)
] @character.special

(command
  argument: (word) @variable.parameter
  (#match? @variable.parameter "^-"))

(function_definition
  option: (word) @variable.parameter
  (#match? @variable.parameter "^-"))

; Variables

(variable_name) @variable

((variable_name) @variable.builtin
  (#match? @variable.builtin "^(argv|argv_opts|CMD_DURATION|COLUMNS|LINES|SHLVL|PWD|OLDPWD|HOME|PATH|CDPATH|USER|EUID|hostname|history|last_pid|pipestatus|status|status_generation|umask|version|_|crish_.*|__crish_.*)$"))

(variable_expansion
  "$" @punctuation.special)

; `set NAME` and `set -gx NAME`
(command
  name: (word) @_command
  .
  argument: (word)* @_option
  .
  argument: (word) @variable
  (#eq? @_command "set")
  (#match? @_option "^-")
  (#not-match? @variable "^-"))

; Commands

(command
  name: (word) @function.call)

; `spec/tree_sitter_spec.cr` keeps this list equal to the shell's builtins.
(command
  name: (word) @function.builtin
  (#any-of? @function.builtin
    "!" "." ":" "[" "_" "abbr" "and" "argparse" "begin" "bg" "bind" "block" "break" "breakpoint"
    "builtin" "case" "cd" "command" "commandline" "complete" "contains" "continue" "count"
    "crish_env" "crish_indent" "crish_key_reader" "disown" "echo" "else" "emit" "end" "eval" "exec" "exit"
    "false" "fg" "for" "function" "functions" "history" "if" "jobs" "math" "not" "or" "path"
    "printf" "pwd" "random" "read" "realpath" "return" "set" "set_color" "source" "status"
    "string" "switch" "test" "time" "true" "type" "ulimit" "umask" "wait" "while"))

(command
  decorator: _ @keyword)

(function_definition
  name: (word) @function)

; Keywords

[
  "begin"
  "end"
] @keyword

(begin_statement
  [
    "{"
    "}"
  ] @punctuation.bracket)

"function" @keyword.function

(function_definition
  "end" @keyword.function)

(return
  "return" @keyword.return)

[
  "if"
  "else"
  "switch"
  "case"
] @keyword.conditional

(if_statement
  "end" @keyword.conditional)

(switch_statement
  "end" @keyword.conditional)

[
  "while"
  "for"
  "in"
  (break)
  (continue)
] @keyword.repeat

(while_statement
  "end" @keyword.repeat)

(for_statement
  "end" @keyword.repeat)

[
  "and"
  "or"
  "not"
  "time"
] @keyword.operator

; Operators and punctuation

[
  "&&"
  "||"
  "!"
  "|"
  "&|"
  "|&"
  "2>|"
  "&"
  ".."
  (direction)
  (stream_redirect)
] @operator

(override_variable
  "=" @operator)

(file_redirect
  destination: (word) @string.special.path)

[
  ";"
  ","
] @punctuation.delimiter

[
  "("
  ")"
  "["
  "]"
] @punctuation.bracket

(command_substitution
  "$" @punctuation.special)

(brace_expansion
  [
    "{"
    "}"
  ] @punctuation.special)

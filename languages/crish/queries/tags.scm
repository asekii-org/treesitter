(function_definition
  name: (word) @name
  option: (word) @_flag
  .
  option: [
    (single_quote_string)
    (double_quote_string)
  ] @doc
  (#any-of? @_flag "-d" "--description")
  (#strip! @doc "^['\"]|['\"]$")) @definition.function

(function_definition
  name: (word) @name) @definition.function

(command
  name: (word) @name) @reference.call

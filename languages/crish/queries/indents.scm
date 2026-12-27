[
  (function_definition)
  (if_statement)
  (while_statement)
  (for_statement)
  (switch_statement)
  (case_clause)
  (begin_statement)
  (command_substitution)
  (command)
  (pipe)
] @indent.begin

[
  "end"
  "else"
  ")"
  "}"
] @indent.branch

[
  "end"
  ")"
  "}"
] @indent.end

[
  (single_quote_string)
  (double_quote_string)
] @indent.auto

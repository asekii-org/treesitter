((comment) @injection.content
  (#set! injection.language "comment"))

; string match -r 'regex'
(command
  name: (word) @_command
  .
  argument: (word) @_subcommand
  .
  argument: (word)+ @_option
  .
  argument: (single_quote_string) @injection.content
  (#eq? @_command "string")
  (#any-of? @_subcommand "match" "replace")
  (#match? @_option "^-")
  (#any-match? @_option "^(--regex|-[a-z]*r[a-z]*)$")
  (#offset! @injection.content 0 1 0 -1)
  (#set! injection.language "regex"))

(command
  name: (word) @injection.language
  argument: (single_quote_string) @injection.content
  (#any-of? @injection.language "awk" "jq")
  (#offset! @injection.content 0 1 0 -1))

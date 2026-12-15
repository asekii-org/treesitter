; Crystal injections for tree-sitter-crystal (crystal-lang-tools/tree-sitter-crystal).

; Comments are Crystal doc markup: fenced code, admonitions (TODO, FIXME, NOTE, ...) and directives (:nodoc:).
; The `#` marker is skipped; all comments form one document so fences span lines.
((comment) @injection.content
  (#offset! @injection.content 0 1 0 0)
  (#set! injection.language "crystal_doc")
  (#set! injection.combined))

; Macro text between `{% %}` and `{{ }}` is Crystal.
((macro_content) @injection.content
  (#set! injection.language "crystal")
  (#set! injection.combined))

; Regex literals
(regex
  (literal_content) @injection.content
  (#set! injection.language "regex"))

(call
  receiver: (constant) @_regex
  method: (identifier) @_new
  arguments: (argument_list
    .
    (string
      (literal_content) @injection.content))
  (#eq? @_regex "Regex")
  (#eq? @_new "new")
  (#set! injection.language "regex"))

; Backtick and `%x()` commands run in a shell
(command
  (literal_content) @injection.content
  (#set! injection.language "bash"))

(call
  !receiver
  method: (identifier) @_system
  arguments: (argument_list
    .
    (string
      (literal_content) @injection.content))
  (#eq? @_system "system")
  (#set! injection.language "bash"))

; Heredocs take the language their delimiter names (`<<-SQL`). Each heredoc is one document; interpolations and
; escapes stay Crystal.
((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "SQL" "PSQL" "PGSQL" "MYSQL" "SQLITE")
  (#set! injection.language "sql"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "HTML" "HTM" "XHTML")
  (#set! injection.language "html"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#eq? @_end "JSON")
  (#set! injection.language "json"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "YAML" "YML")
  (#set! injection.language "yaml"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "SH" "BASH" "SHELL" "CMD")
  (#set! injection.language "bash"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "CRYSTAL" "CR" "CODE" "RUBY")
  (#set! injection.language "crystal"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "JS" "JAVASCRIPT")
  (#set! injection.language "javascript"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#eq? @_end "CSS")
  (#set! injection.language "css"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "XML" "SVG")
  (#set! injection.language "xml"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "GRAPHQL" "GQL")
  (#set! injection.language "graphql"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "MD" "MARKDOWN")
  (#set! injection.language "markdown"))

((heredoc_body
  .
  [(literal_content) @injection.content (interpolation) (escape_sequence)]+
  .
  (heredoc_end) @_end .)
  (#any-of? @_end "TOML" "INI")
  (#set! injection.language "toml"))

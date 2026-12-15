; Crystal diagnostics for tree-sitter-crystal (crystal-lang-tools/tree-sitter-crystal): lint hints the compiler
; does not give.

; Debug output left in

((call
  !receiver
  method: (identifier) @diagnostic.warning)
  (#any-of? @diagnostic.warning "p" "pp" "p!" "pp!")
  (#set! message "Debug output left in"))

((expressions
  (identifier) @diagnostic.warning)
  (#eq? @diagnostic.warning "debugger")
  (#set! message "`debugger` breakpoint left in"))

; Nil and unsafe escapes

((call
  method: (identifier) @diagnostic.hint)
  (#eq? @diagnostic.hint "not_nil!")
  (#set! message "`not_nil!` raises `NilAssertionError` on nil; prefer `if var = ...` or `||`"))

((uninitialized_var) @diagnostic.warning
  (#set! message "`uninitialized` memory is undefined until written"))

((pointerof) @diagnostic.hint
  (#set! message "`pointerof` is unsafe: the pointer can outlive the variable"))

((call
  method: (operator) @diagnostic.hint
  arguments: (argument_list
    .
    (nil) .))
  (#any-of? @diagnostic.hint "==" "!=")
  (#set! message "Use `.nil?` to test for nil"))

; Exceptions

((rescue
  !body) @diagnostic.warning
  (#set! message "Empty `rescue` swallows the exception"))

((rescue
  type: (constant) @diagnostic.hint)
  (#eq? @diagnostic.hint "Exception")
  (#set! message "Rescuing `Exception` catches every error; rescue a specific type"))

; Assignments that do nothing

((assign
  lhs: (identifier) @_lhs
  rhs: (identifier) @_rhs) @diagnostic.warning
  (#eq? @_lhs @_rhs)
  (#set! message "Variable assigned to itself"))

((assign
  lhs: (instance_var) @_lhs
  rhs: (instance_var) @_rhs) @diagnostic.warning
  (#eq? @_lhs @_rhs)
  (#set! message "Instance variable assigned to itself"))

; Conditions that are always the same

((if
  cond: [(true) (false) (nil)] @diagnostic.warning)
  (#set! message "Condition is constant"))

((unless
  cond: [(true) (false) (nil)] @diagnostic.warning)
  (#set! message "Condition is constant"))

((modifier_if
  cond: [(true) (false) (nil)] @diagnostic.warning)
  (#set! message "Condition is constant"))

((while
  cond: [(false) (nil)] @diagnostic.warning)
  (#set! message "Loop never runs"))

; Empty bodies

((if
  !then) @diagnostic.hint
  (#set! message "Empty `if` body"))

((method_def
  name: (identifier) @_name
  !body) @diagnostic.hint
  (#not-eq? @_name "initialize")
  (#set! message "Empty method body"))

((block
  !body) @diagnostic.hint
  (#set! message "Empty block"))

; Leftover markers

((comment) @diagnostic.information
  (#match? @diagnostic.information "^#\\s*(FIXME|XXX|BUG)\\b")
  (#set! message "Unresolved FIXME"))

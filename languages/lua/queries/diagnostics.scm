; Lua diagnostics for tree-sitter-lua (tree-sitter-grammars/tree-sitter-lua): lint hints Lua itself does not give.

; Precedence traps

((binary_expression
  left: (unary_expression
    operator: "not") @diagnostic.warning
  operator: ["==" "~=" "<" ">" "<=" ">="])
  (#set! message "`not` binds tighter than comparison: this compares a boolean; use `~=` or parentheses"))

; Comparisons with themselves

((binary_expression
  left: (identifier) @_left
  operator: ["==" "~=" "<" ">" "<=" ">="]
  right: (identifier) @_right) @diagnostic.warning
  (#eq? @_left @_right)
  (#set! message "Comparison of a variable with itself"))

; Assignments that do nothing

((assignment_statement
  (variable_list
    .
    name: (identifier) @_left .)
  (expression_list
    .
    value: (identifier) @_right .)) @diagnostic.warning
  (#eq? @_left @_right)
  ; `local print = print` caches a global in a local
  (#not-has-parent? @diagnostic.warning variable_declaration)
  (#set! message "Variable assigned to itself"))

((assignment_statement
  (variable_list
    .
    name: (dot_index_expression) @_left .)
  (expression_list
    .
    value: (dot_index_expression) @_right .)) @diagnostic.warning
  (#eq? @_left @_right)
  (#set! message "Field assigned to itself"))

; Functions removed or deprecated since Lua 5.1 (hints: LuaJIT and Lua 5.1 still have them)

((function_call
  name: (identifier) @diagnostic.hint)
  (#any-of? @diagnostic.hint "getfenv" "setfenv" "loadstring" "module" "unpack")
  (#set! message "Removed in Lua 5.2+: use `load`, `_ENV` or `table.unpack`"))

((function_call
  name: (dot_index_expression
    table: (identifier) @_library
    field: (identifier) @_name) @diagnostic.hint)
  (#eq? @_library "table")
  (#any-of? @_name "getn" "setn" "maxn" "foreach" "foreachi")
  (#set! message "Removed from Lua: use `#t` or a loop"))

((function_call
  name: (dot_index_expression
    table: (identifier) @_library
    field: (identifier) @_name) @diagnostic.hint)
  (#eq? @_library "math")
  (#any-of? @_name "pow" "ldexp" "frexp" "cosh" "sinh" "tanh" "log10" "mod")
  (#set! message "Removed in Lua 5.3+: use the operators or `math.log(x, 10)`"))

((function_call
  name: (dot_index_expression
    table: (identifier) @_library
    field: (identifier) @_name) @diagnostic.hint)
  (#eq? @_library "string")
  (#eq? @_name "gfind")
  (#set! message "Removed from Lua: use `string.gmatch`"))

; Conditions that are always the same

((if_statement
  condition: [(true) (false) (nil)] @diagnostic.warning)
  (#set! message "Condition is constant"))

((elseif_statement
  condition: [(true) (false) (nil)] @diagnostic.warning)
  (#set! message "Condition is constant"))

((while_statement
  condition: [(false) (nil)] @diagnostic.warning)
  (#set! message "Loop never runs"))

((repeat_statement
  condition: (true) @diagnostic.hint)
  (#set! message "Loop body runs once"))

; Empty bodies

((if_statement
  !consequence) @diagnostic.hint
  (#set! message "Empty `if` body"))

((for_statement
  !body) @diagnostic.hint
  (#set! message "Empty loop body"))

((while_statement
  !body) @diagnostic.hint
  (#set! message "Empty loop body"))

((do_statement
  !body) @diagnostic.hint
  (#set! message "Empty `do` block"))

; `pcall(f())` calls `f` before `pcall` can protect it

((function_call
  name: (identifier) @_pcall
  arguments: (arguments
    .
    (function_call) @diagnostic.warning))
  (#any-of? @_pcall "pcall" "xpcall")
  (#set! message "The call runs before `pcall` can catch its error; pass the function and its arguments"))

; Debugging left in

((function_call
  name: (dot_index_expression
    table: (identifier) @_library
    field: (identifier) @_name) @diagnostic.warning)
  (#eq? @_library "debug")
  (#any-of? @_name "debug" "sethook")
  (#set! message "Debug call left in"))

; Leftover markers

((comment) @diagnostic.information
  (#lua-match? @diagnostic.information "^%-%-+%s*FIXME")
  (#set! message "Unresolved FIXME"))

((comment) @diagnostic.information
  (#lua-match? @diagnostic.information "^%-%-+%s*XXX")
  (#set! message "Unresolved XXX"))

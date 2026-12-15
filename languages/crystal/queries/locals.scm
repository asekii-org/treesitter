; Crystal locals for tree-sitter-crystal (crystal-lang-tools/tree-sitter-crystal).
;
; Methods, macros, C functions and type bodies see no local variables from outside; blocks and procs are closures
; and do.

; Scopes

([
  (method_def)
  (abstract_method_def)
  (macro_def)
  (fun_def)
  (class_def)
  (struct_def)
  (module_def)
  (enum_def)
  (lib_def)
] @local.scope
  (#set! local.scope-inherits false))

[
  (block)
  (proc)
  (macro_for)
] @local.scope

; Parameters

(param
  name: (identifier) @local.definition.parameter)

[
  (splat_param name: (identifier) @local.definition.parameter)
  (double_splat_param name: (identifier) @local.definition.parameter)
  (block_param name: (identifier) @local.definition.parameter)
  (fun_param name: (identifier) @local.definition.parameter)
]

(rescue
  variable: (identifier) @local.definition.parameter)

(macro_for
  var: (identifier) @local.definition.parameter)

; Variables

; Assigning a variable an enclosing scope (a block's method) defined earlier reuses it
((assign
  lhs: (identifier) @local.definition.var)
  (#set! definition.var.scope existing))

(type_declaration
  var: (identifier) @local.definition.var)

; References: identifiers in expression position only, never method names, named-argument keys or definitions

[
  (and (identifier) @local.reference)
  (argument_list (identifier) @local.reference)
  (array (identifier) @local.reference)
  (block_argument (identifier) @local.reference)
  (conditional (identifier) @local.reference)
  (double_splat (identifier) @local.reference)
  (expressions (identifier) @local.reference)
  (hash_entry (identifier) @local.reference)
  (interpolation (identifier) @local.reference)
  (macro_expression (identifier) @local.reference)
  (modifier_ensure (identifier) @local.reference)
  (modifier_if (identifier) @local.reference)
  (modifier_rescue (identifier) @local.reference)
  (modifier_unless (identifier) @local.reference)
  (not (identifier) @local.reference)
  (or (identifier) @local.reference)
  (out (identifier) @local.reference)
  (pointerof (identifier) @local.reference)
  (range (identifier) @local.reference)
  (splat (identifier) @local.reference)
  (then (identifier) @local.reference)
  (tuple (identifier) @local.reference)
  (typeof (identifier) @local.reference)
]

[
  (assign_call receiver: (identifier) @local.reference)
  (call receiver: (identifier) @local.reference)
  (index_call receiver: (identifier) @local.reference)
  (method_proc receiver: (identifier) @local.reference)

  (asm_operand expression: (identifier) @local.reference)
  (assign rhs: (identifier) @local.reference)
  (const_assign rhs: (identifier) @local.reference)
  (op_assign rhs: (identifier) @local.reference)

; `x += 1` updates an existing variable (Crystal rejects it on an undefined one)
(op_assign
  lhs: (identifier) @local.reference)
  (param default: (identifier) @local.reference)
  (type_declaration value: (identifier) @local.reference)
  (yield with: (identifier) @local.reference)

  (case cond: (identifier) @local.reference)
  (elsif cond: (identifier) @local.reference)
  (if cond: (identifier) @local.reference)
  (in cond: (identifier) @local.reference)
  (macro_elsif cond: (identifier) @local.reference)
  (macro_for cond: (identifier) @local.reference)
  (macro_if cond: (identifier) @local.reference)
  (macro_unless cond: (identifier) @local.reference)
  (unless cond: (identifier) @local.reference)
  (until cond: (identifier) @local.reference)
  (when cond: (identifier) @local.reference)
  (while cond: (identifier) @local.reference)
]

(named_expr
  ":"
  (identifier) @local.reference)

(macro_var
  "{"
  (identifier) @local.reference)

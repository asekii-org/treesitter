; (defn name ...), (defmethod ...), etc.  The form symbol selects the kind;
; the following symbol is the defined name. @definition.* captures the whole
; form; @name captures the defined symbol within it, without its metadata
; (^:private) and namespace.
((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.function
 (#any-of? @_kw "defn" "defn-" "defmethod" "defmulti"))

((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.macro
 (#eq? @_kw "defmacro"))

((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.interface
 (#any-of? @_kw "defprotocol" "definterface"))

((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.struct
 (#any-of? @_kw "defrecord" "deftype" "defstruct"))

((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.module
 (#eq? @_kw "ns"))

((list_lit
  (sym_lit) @_kw
  .
  (sym_lit name: (sym_name) @name)) @definition.constant
 (#any-of? @_kw "def" "defonce"))

; Every other symbol refers to something: a called function, or one passed as
; a value.
((sym_lit name: (sym_name) @name) @reference.call
 (#not-any-of? @name
  "defn" "defn-" "defmethod" "defmulti" "defmacro" "defprotocol" "definterface"
  "defrecord" "deftype" "defstruct" "ns" "def" "defonce"))

(** Python identifiers for the variables, operations and labels of a program,
    and tags for its labels. *)

val is_identifier_start : char -> bool
(** [is_identifier_start c] holds if [c] is an ASCII letter or [_], a character
    that may start a Python identifier in ASCII. *)

val is_identifier_char : char -> bool
(** [is_identifier_char c] holds if [c] is an ASCII letter, digit or [_], a
    character of a Python identifier in ASCII. *)

val is_reserved : string -> bool
(** [is_reserved name] holds if [name] is a Python keyword, the name of a
    builtin of Python that begins with a lowercase letter or with two
    underscores, or begins with [tempore_] or [_tempore_], the prefixes of the
    names of the runtime and of the declarations of the compiled program. *)

val protocol_names : string list
(** The names that a protocol defines besides the compiled program, or that its
    binding file must define: [metadata], [requirements], [run] and [setup]. *)

val identifier : string -> string
(** [identifier name] is the name [name] of a variable of the source made a
    Python identifier: a name of letters, digits, underscores and primes is
    kept, a prime written [_p]; an operator is [op_] followed by the words of
    its characters joined by [_], such as [op_at] for [@]; any other character
    is [_u] followed by its code point in hexadecimal, and [v] is prepended to
    an empty name or one that starts with a digit. It may be reserved
    ({!is_reserved}). *)

val variable : Language.Ast.variable -> string
(** [variable x] is the preferred Python name of [x]: its {!identifier}, or for
    a variable the desugarer introduced, [arg] for the parameter of a function
    by cases and [tmp] for any other. *)

val symbol : string -> string
(** [symbol name] is [name] if it consists of ASCII letters and digits with
    single underscores between them, and otherwise the name escaped as by
    {!identifier}, its runs of underscores reduced to one, followed by [_], the
    bytes of the name in hexadecimal and [_]. Distinct names have distinct
    symbols. *)

val operation : Language.Ast.operation -> string
(** [operation op] is the identifier of the declaration of [op] in the compiled
    program: [tempore_op_] followed by the {!symbol} of the name of [op]. *)

val constructor : Language.Ast.label -> string
(** [constructor l] is the identifier of the class of the label [l] in the
    compiled program: [tempore_con_nil] and [tempore_con_cons] for the list
    constructors, and otherwise [tempore_con_] followed by the {!symbol} of the
    name of [l]. *)

type labels
(** The tags of the labels of a program. *)

val labels_of_commands : ('rho, 'eps) Language.Ast.command list -> labels
(** [labels_of_commands commands] numbers the labels of [commands], those of the
    lists included, from [0] in the order {!Language.Ast.Label.compare}, so that
    the order of tags is the order of labels the comparison primitives use. *)

val label_rank : labels -> Language.Ast.label -> int
(** [label_rank labels l] is the tag of [l]. *)

val label_list : labels -> Language.Ast.label list
(** [label_list labels] is the labels, in the order of their tags. *)

(** Free variables of terms, the top-level definitions a program uses, and the
    performers of the operations its [run] commands may perform: a handler of
    the run's code, a binding function, a default implementation, or none.

    The performers are found by a syntactic analysis of the desugared commands.
    The code of a run is its computation and the top-level definitions it uses,
    directly or through other definitions, and, where default implementations
    are run, the default implementations, declared above it, of the operations
    that code performs and that no handler in it has a case for. An operation
    the code of a run may perform is handled if a handler in that code has a
    case for it; the analysis does not decide whether every call of the
    operation is inside such a handler. An operation that no handler in that
    code has a case for is performed outside every handler whenever it is
    performed. *)

val pattern_variables :
  ('rho, 'eps) Language.Ast.pattern -> Language.Ast.VariableSet.t
(** [pattern_variables p] is the variables [p] binds. *)

val free_in_expression :
  ('rho, 'eps) Language.Ast.expression -> Language.Ast.VariableSet.t
(** [free_in_expression e] is the free variables of [e]. *)

val free_in_computation :
  ('rho, 'eps) Language.Ast.computation -> Language.Ast.VariableSet.t
(** [free_in_computation c] is the free variables of [c]. *)

val free_in_abstraction :
  ('rho, 'eps) Language.Ast.abstraction -> Language.Ast.VariableSet.t
(** [free_in_abstraction (p, c)] is the free variables of [c] that [p] does not
    bind. *)

val reachable :
  ('rho, 'eps) Language.Ast.command list ->
  ('rho, 'eps) Language.Ast.command list
(** [reachable commands] is [commands] without the top-level definitions that no
    [run] command and no default implementation of an operation uses, directly
    or through other definitions. *)

(** {1 Performers of operations} *)

(** Where the runs execute. *)
type target =
  | Interpreter
      (** a run without the device, as in the interpreter: an operation call
          that no handler handles is performed by the default implementation of
          the operation declared above the run, if there is one *)
  | Device of (string -> bool)
      (** a run on the device, with the binding functions of the operations, by
          name, of which the predicate holds: an operation call that no handler
          handles is performed by the binding function of the operation, if
          there is one; default implementations are not run *)

(** What performs a call of an operation outside every handler of the run's
    code. *)
type performer =
  | Binding  (** the binding function of the operation *)
  | Default  (** the default implementation of the operation *)
  | Handler
      (** nothing, but a handler in the run's code has a case for the operation,
          so that only a call outside every such handler fails, at run time *)
  | Nobody
      (** nothing, and no handler in the run's code has a case for the operation
      *)

type operation = {
  name : string;
  performer : performer;
  handled : bool;  (** whether a handler in the run's code has a case for it *)
  default : bool;
      (** whether it has a default implementation declared above the run *)
}
(** An operation that the code of a run may perform. *)

type run = {
  number : int;  (** the position of the run among the [run] commands, from 1 *)
  at : Utils.Location.t;  (** the location of the [run] command *)
  operations : operation list;  (** in the order of their names *)
}

val performer : target -> handled:bool -> default:bool -> string -> performer
(** [performer target ~handled ~default op] is the performer of the operation
    [op] under [target], [handled] being whether a handler in the run's code has
    a case for it and [default] whether it has a default implementation: under
    [Device bound], [Binding] if [bound op], and else [Handler] if [handled],
    and else [Nobody]; under [Interpreter], [Default] if [default], and else
    [Handler] if [handled], and else [Nobody]. *)

val runs : target -> ('rho, 'eps) Language.Ast.command list -> run list
(** [runs target commands] is the operations of each [run] command of
    [commands], in order, each with its performer under [target]. Under
    [Interpreter] the code of a run includes the default implementations,
    declared above it, of the operations it performs that no handler in its code
    has a case for; under [Device _] it includes none. *)

(** {1 Messages} *)

val describe : device:bool -> operation -> string
(** [describe ~device op] is the performer of [op] in words, under a target
    [Device _] if [device] and under [Interpreter] otherwise, such as
    ["performed by its default implementation"] or
    ["no handler or default implementation, the run stopping at a call of it
     outside every handler"]. *)

val print_runs : device:bool -> run list -> Format.formatter -> unit
(** [print_runs ~device runs] prints, for each of [runs], a line [Run n:]
    followed by a line for each of its operations, indented, with its name and
    {!describe}, or the line [  no operations]. *)

val default_only : string
(** The clause stating that an operation has a default implementation only,
    which performs it in the interpreter and not on the device. *)

(** Tail-resumptive operation cases of handlers.

    An operation case of a handler is tail-resumptive when its continuation is
    resumed exactly once on every path through the case, in tail position, and
    is used in no other way. Such a case is equivalent to a function from the
    argument of the operation to the value the continuation is resumed with, run
    where the operation is performed with the handlers outside its own
    installed, so that a backend can compile it to a direct call. The check is
    syntactic and works on the desugared terms, in which [continue k with v] is
    [unbox k as k' in k' v]. *)

val bound_variable :
  ('rho, 'eps) Language.Ast.pattern -> Language.Ast.variable option
(** [bound_variable p] is the variable [p] binds if it is a variable, possibly
    annotated. *)

val case_patterns :
  ('rho, 'eps) Language.Ast.pattern ->
  (('rho, 'eps) Language.Ast.pattern * ('rho, 'eps) Language.Ast.pattern) option
(** [case_patterns p] is the patterns of the argument and of the continuation of
    the pattern [p] of an operation case, if it is a pair. *)

val continuation_variable :
  ('rho, 'eps) Language.Ast.pattern -> Language.Ast.variable option option
(** [continuation_variable k] is the continuation that the pattern [k] binds:
    [Some (Some x)] for a variable [x], [Some None] for [_], and [None] for any
    other pattern. *)

val continuation_set :
  Language.Ast.variable option -> Language.Ast.VariableSet.t
(** [continuation_set k] is the set of the variables denoting the continuation
    [k], if it is named. *)

(** Why an operation case is not tail-resumptive. *)
type not_resuming =
  | Resumed_outside_tail
      (** its continuation is resumed outside tail position *)
  | Used_otherwise
      (** its continuation is used other than by a resumption in tail position
      *)
  | Not_resumed  (** a branch of the case ends without resuming it *)

type failure = {
  at : Utils.Location.t;
      (** the offending occurrence of the continuation, or the end of the branch
          that does not resume it *)
  op : Language.Ast.operation;
  k : Language.Ast.variable option;  (** the continuation, if it is named *)
  reason : not_resuming;
}
(** An operation case that is not tail-resumptive. *)

exception Not_tail_resumptive of failure

val not_resuming_text :
  case:string -> k:Language.Ast.variable option -> not_resuming -> string
(** [not_resuming_text ~case ~k reason] states the failure [reason] of the case
    described by [case], such as ["the case of `Op`"], whose continuation is [k]
    if it is named, as a clause beginning in lower case. *)

val resumed :
  op:Language.Ast.operation ->
  k:Language.Ast.variable option ->
  Language.Ast.VariableSet.t ->
  ('rho, 'eps) Language.Ast.computation ->
  ('rho, 'eps) Language.Ast.computation
(** [resumed ~op ~k ks c] is the body [c] of a case of the operation [op], whose
    continuation is [k] if it is named and is denoted by the variables [ks],
    with its resumption in tail position [continue k with v] replaced by
    [return v], so that the result of the computation is the value the
    continuation is resumed with; [do x <- c' in return x] is [c'], and the
    application of a function literal is a [do].

    @raise Not_tail_resumptive at the first offending occurrence of [k]. *)

val reject : failure -> 'a
(** [reject failure] raises the compilation error of [failure], at its location:
    the case, the reason, and that the handler cannot be compiled to direct
    calls. *)

val first_not_tail_resumptive :
  ('rho, 'eps) Language.Ast.abstraction Language.Ast.OpNameMap.t ->
  failure option
(** [first_not_tail_resumptive cases] is the first of the operation cases
    [cases], in the order {!Language.Ast.OpName.compare}, that is not
    tail-resumptive, if any. A case whose continuation is bound by a pattern
    other than a variable or [_] is not checked. *)

(** How a handler written in a top-level definition is named. *)
type handler_name =
  | Top_level  (** by the definition *)
  | Let_bound of Language.Ast.variable  (** by a [let] in it *)
  | Anonymous

val expression_handlers :
  ?name:handler_name ->
  (handler_name
  * ('rho, 'eps) Language.Ast.abstraction Language.Ast.OpNameMap.t)
  list ->
  ('rho, 'eps) Language.Ast.expression ->
  (handler_name
  * ('rho, 'eps) Language.Ast.abstraction Language.Ast.OpNameMap.t)
  list
(** [expression_handlers ?name acc e] is the operation cases of the handlers
    written in [e], each with its name, prepended in reverse order to [acc].
    [name] is the name of [e], if it is a handler, and of the handlers its
    functions return. *)

(** The fragment of Tempore that the Arduino backend compiles, and its typed
    intermediate representation.

    A program accepted by the typechecker is checked against the fragment
    definition by definition, starting from its roots and, if requested, its
    [run] commands, and continuing with the definitions of the program or of the
    standard library they use. The roots are the top-level definitions of the
    sources named by a device manifest, its task functions and initial
    functions, or, without a manifest, all the top-level definitions of the
    sources; a definition that is not reached from them is not compiled, and is
    checked only as below. The fragment consists of:

    - top-level functions, possibly curried, applied to all their arguments; the
      arguments of a curried application may be supplied through intermediate
      variables;
    - top-level constants, built from constants, tuples, constructors and
      closures;
    - anonymous functions [fun p -> c] as values, each with its environment, the
      values of its free variables, and their applications to an argument; the
      body of such a function is not in tail position of the definition;
    - [let] and [do], [if] and [match], with patterns over tuples, constructors,
      constants and successors [n + k];
    - natural numbers, integers of 32 bits, floats, booleans, the unit and
      tuples, and the constructors of datatypes without type parameters whose
      definitions are not recursive;
    - the primitives of arithmetic and comparison, comparisons at every type of
      the fragment;
    - recursive calls of a function to itself in tail position;
    - [box] and [unbox], whose grades are erased;
    - operation calls and [delay], compiled to calls of external functions;
      string constants are allowed in the arguments of operation calls only;
    - [handle c with h] for a tail-resumptive handler [h] known at compilation:
      a top-level handler, possibly of first-order parameters and applied to all
      of them, or a handler written at the [handle] or bound to a variable by
      [let], whose free variables are values.

    A handler is tail-resumptive if the continuation [k] of each of its
    operation cases occurs in the case only as the function of a resumption
    [continue k with v] in tail position: the case is a [let], [do], [match],
    [delay], [box], [unbox] or operation call each of whose continuations, or
    branches, is tail-resumptive, and the bound computations, the subjects and
    [v] do not mention [k]. A case of a handler that is not tail-resumptive is
    rejected at the offending occurrence of [k], or at the end of a branch that
    does not resume [k]. The return case is not constrained.

    Under roots, the handlers written in the top-level definitions of the
    sources that are not reached are checked for tail-resumption alone: a
    top-level handler, possibly of parameters, a handler bound by [let] in a
    definition, or a handler written at a [handle] or elsewhere in it. One that
    is not tail-resumptive is reported by a warning at the offending occurrence
    of its continuation, or at the end of a branch that does not resume it, not
    by a rejection, since it is not compiled. The handlers of the standard
    library and of the [run] commands are not checked.

    Rejected are, among others, local recursive functions, top-level functions
    and handlers used as values, partial applications, datatypes whose
    constructors take functions, comparisons of functions, handlers that are not
    tail-resumptive, lists, strings elsewhere (also as results of operations and
    arguments of constructors), recursive calls outside tail position (also
    inside a [handle] and its handler), and natural number and integer literals
    of more than 32 bits. A rejection is a compilation {!Utils.Diagnostic.t} at
    the construct.

    Types are reconstructed by unification, with the top-level definitions
    generalised over the type variables of their types. A polymorphic definition
    is compiled once for each type it is used at. A type variable that no use
    determines is the unit type. *)

(** {1 Types} *)

type ty =
  | Nat
  | Int  (** an integer of 32 bits *)
  | Float
  | Bool
  | String
  | Tuple of ty list  (** the unit type is the empty tuple *)
  | Data of Language.Ast.ty_name
      (** a datatype without type parameters, not recursive *)
  | Arrow of ty * ty  (** a function, represented by its closures *)
  | Meta of int  (** a type variable of the reconstruction *)

val compare_ty : ty -> ty -> int
(** A total order on types. *)

val substitute : (int -> ty option) -> ty -> ty
(** [substitute f ty] replaces each type variable [Meta i] of [ty] for which [f]
    gives a type by that type. *)

val has_string : ty -> bool
(** [has_string ty] is whether [ty] has a string component. The datatypes of the
    fragment have none. *)

val has_function : ty -> bool
(** [has_function ty] is whether [ty] has a function component. *)

val type_variables : ty list -> int list
(** [type_variables tys] is the type variables of [tys], in the order of their
    first occurrences. *)

(** {1 Terms} *)

type global = {
  variable : Language.Ast.variable;  (** a top-level definition *)
  instance : ty list;
      (** the types of the quantified type variables of the definition *)
}
(** A use of a top-level definition at an instance of its type. *)

type value = { value : value_node; ty : ty }

and value_node =
  | Local of Language.Ast.variable
  | Global of global  (** a top-level constant *)
  | Constant of Language.Const.t
  | Tuple_value of value list
  | Construct of Language.Ast.label * value option
  | Closure of closure  (** an anonymous function and its environment *)

and closure = {
  closure_name : Language.Ast.variable;  (** a fresh variable *)
  closure_at : Utils.Location.t;
  environment : (Language.Ast.variable * ty) list;
      (** the free variables of the function, with their types *)
  closure_parameter : pattern;
  closure_body : computation;
}

and pattern = { pattern : pattern_node; pattern_ty : ty }

and pattern_node =
  | PVar of Language.Ast.variable
  | PAs of pattern * Language.Ast.variable
  | PTuple of pattern list
  | PConstruct of Language.Ast.label * pattern option
  | PConstant of Language.Const.t
  | PSucc of pattern * Z.t  (** [p + k] *)
  | PAny

and callee =
  | Self  (** the function being defined, called in tail position *)
  | Function of global  (** a top-level function *)
  | Primitive of Language.Primitives.primitive

and computation = { computation : computation_node; result : ty }

and computation_node =
  | Return of value
  | Bind of pattern * computation * computation
  | Match of value * (pattern * computation) list
      (** the cases, in order; the last applies if none before it does *)
  | Call of callee * value list
      (** all the arguments of the function; the single argument of a primitive
      *)
  | Apply of value * value  (** the application of a closure to its argument *)
  | Perform of Language.Ast.operation * value
  | Delay of Grades.Rational.t * computation
  | Handle of handler_use * computation
      (** the computation in the context of the handler *)

and handler_use = {
  source : handler_source;
  arguments : value list;  (** the values of the parameters of the handler *)
}
(** A handler at a [handle]. *)

and handler_source =
  | Defined of global  (** a top-level handler *)
  | Inline of Language.Ast.variable * handler
      (** a handler written in a definition, named by a fresh variable; its
          parameters are its free variables *)

and handler = {
  handler_parameters : pattern list;
  return_case : pattern * computation;
  operation_cases : operation_case list;
      (** in the order {!Language.Ast.OpName.compare} *)
}
(** A tail-resumptive handler. *)

and operation_case = {
  case_operation : Language.Ast.operation;
  case_parameter : pattern;
  case_body : computation;
      (** the case, its resumption [continue k with v] replaced by [return v]:
          its result is the value the continuation is resumed with *)
}

(** {1 Programs} *)

type body =
  | Function_body of {
      parameters : pattern list;
      body : computation;
      recursive : bool;  (** whether the body calls the function itself *)
    }
  | Constant_body of value
  | Handler_body of handler  (** a top-level handler, of its parameters *)

val map_computation : (ty -> ty) -> computation -> computation
(** [map_computation f c] is [c] with [f] applied to each of its types. *)

val map_body : (ty -> ty) -> body -> body
(** [map_body f b] is [b] with [f] applied to each of its types. *)

type definition = {
  variable : Language.Ast.variable;
  at : Utils.Location.t;
  in_sources : bool;
      (** whether the definition is in the program's sources rather than in the
          standard library *)
  quantified : int list;  (** the type variables the type is generalised over *)
  definition_body : body;
}

val function_type : definition -> (ty list * ty) option
(** [function_type d] is the types of the parameters and of the result of [d],
    if it is a function. *)

type datatype = {
  type_name : Language.Ast.ty_name;
  constructors : (Language.Ast.label * ty option) list;
      (** in the order {!Language.Ast.Label.compare} *)
  type_at : Utils.Location.t;  (** the location of the type definition *)
}

type operation = {
  operation : Language.Ast.operation;
  argument : ty;
  result_ty : ty;
}

type program = {
  definitions : definition list;  (** each after the definitions it uses *)
  runs : computation list;  (** the [run] commands, if requested, in order *)
  datatypes : datatype list;  (** those of the program and the library *)
  operations : operation list;  (** those the definitions and runs perform *)
  defaults : Language.Ast.OpNameSet.t;
      (** the operations with a default implementation in the library or the
          sources, which the interpreter runs and the compiled code does not *)
  entries : Language.Ast.VariableSet.t;
      (** the top-level definitions of the sources that are entry points: those
          named by [roots]; without [roots], those that the [run] commands of
          the sources mention outside the handled computation of every [handle],
          or all of them if the sources have no [run] command *)
  warnings : Utils.Diagnostic.t list;
      (** under [roots], a warning for each handler that is not tail-resumptive
          among those written in the top-level definitions of the sources that
          are not reached, in order *)
}

val check :
  ?roots:string list ->
  runs:bool ->
  library:('rho, 'eps) Language.Ast.command list ->
  ('rho, 'eps) Language.Ast.command list ->
  program
(** [check ?roots ~runs ~library sources] is the program of the desugared
    commands [library] of the standard library and [sources], accepted by the
    typechecker: the top-level definitions of [sources] named by [roots], the
    last of each name, or all the top-level definitions of [sources] if [roots]
    is not given, with the [run] commands of [sources] if [runs], and the
    definitions they use. A name of [roots] that [sources] does not define is
    ignored.

    @raise Utils.Error.Error
      at the first construct outside the fragment, or at a use of a definition
      whose types cannot be reconstructed. *)

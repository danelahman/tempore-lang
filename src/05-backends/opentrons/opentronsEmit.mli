(** Compilation of Tempore programs to direct-style Python.

    A program compiles to Python definitions over a runtime, {!runtime}, that is
    included verbatim before them. A computation is a sequence of statements
    that returns its value. Grades are erased: [box] and [unbox] bind the value
    they box or unbox, under the name of that value where it is a variable.

    {2 Values}

    Runtime names are given below without their prefix [tempore_].

    A natural number is an [int], an integer an [Int], a subclass of [int], a
    float a [float], a string a [str], a boolean a [bool] and a tuple a [tuple],
    the unit value [()]. Each label of the program is represented by a subclass
    of [Con], declared once by [con_Label = constructor("Label", tag)], where
    [tag] numbers the label in the order of labels the comparison primitives use
    ({!OpentronsNames.constructor}). A value of a constructor is an instance
    [con_Label(arg)] of its class, [con_Label()] for a constant constructor, and
    a pattern of the constructor tests [type(v) is con_Label]. A list literal is
    [list(v1, ..., vn)] and [v :: l] is [cons(v, l)], over the classes [con_nil]
    and [con_cons]. The components of a value nested deeper than a fixed bound
    are bound to variables, as Python limits the nesting of parentheses.

    {2 Functions and computations}

    A function bound by a [let] or a top-level definition is a Python function
    [def f(x1, ..., xn)] of the parameters of its curried form, a unit parameter
    left out, under the name of the variable; an application to all its
    parameters is a call [f(v1, ..., vn)], and any other use of it a lambda of
    each remaining parameter. Any other function is a Python function of one
    parameter, a lambda where its body is an expression. Each variable is named
    by its {!OpentronsNames.variable}, followed by [_] if that is a keyword, a
    builtin or a name the module reserves, and by a number from 2 where the name
    is already taken in its Python scope, so that each name of a scope is bound
    by one variable, or by one variable on each branch of a match.

    A [let] of a computation is an assignment of its value, a sequence is a
    sequence of statements, and a match is a chain of tests of its subject in
    [if] and [elif], the last case in [else], the match being exhaustive, its
    variables bound by assignments; the cases of a match nested in more than a
    fixed number of blocks are compiled to local functions, as Python limits the
    levels of indentation. A computation the desugarer binds to a variable to
    use it once, as in an argument [f (g x)], is inlined where that keeps the
    order of evaluation, as in [f(g(x))], and is otherwise assigned to a
    variable. The functions of the standard library that apply a primitive to
    their parameters, the identity and the boolean negation, conjunction and
    disjunction are inlined: a primitive is an operator of Python where it has
    the same semantics, as [x + y] for natural numbers, and otherwise a function
    of the runtime with the interpreter's semantics, except that [to_string]
    prints functions and handlers as [<fun>] and [<handler>]. Only the top-level
    definitions that the [run] commands and the default implementations use are
    compiled.

    Recursion is recursion of Python functions. A self tail call of a function
    whose body creates no function is an iteration of a loop [while True:] that
    assigns the arguments to the parameters, and runs at any depth; any other
    recursion runs within the depth of the Python stack, beyond which the run
    ends with a run-time error.

    {2 Operations and delays}

    Each operation is declared once by [op_Op = Operation("Op", bounds)]
    ({!OpentronsNames.operation}), with the bounds of its running time if it has
    any other than [\[0, ∞)], and is referred to by [op_Op] in handlers, default
    implementations and binding dictionaries. An operation call [perform Op v]
    is the call [op_Op(v)], [op_Op()] for the unit value, which performs it: by
    the innermost installed handler that has a case for it, else by the binding
    function of the operation, if the runtime has one, monitored against the
    bounds of the running time of the operation if it has any other than
    [\[0, ∞)]; otherwise, where the runtime runs default implementations, as
    {!plain_program} does and a protocol on the robot does not, by the default
    implementation of the operation declared above the [run] command, with no
    handler installed; otherwise the run ends at the call. A [delay q] is
    [delay(q)], which delays for [q] units of the program, converted to seconds
    by the runtime's time unit.

    {2 Handlers}

    The handlers of the compiled code must be tail-resumptive
    ({!TailResumptive}): each operation case resumes its continuation exactly
    once on every path, in tail position, and uses it in no other way. A case is
    then a function from the argument of the operation to the value the
    continuation is resumed with, its resumption [continue k with v] the
    statement [return v], and a handler is [Handler(cases, ret)], its cases by
    operation and its return case, omitted where it returns its input.
    [handle c with h] is the block [with handling(h):] around the statements of
    [c], followed by the return case applied to their value unless it is known
    to return its input. Handlers are deep: the runtime keeps a stack of the
    installed handlers, a case runs with the handlers outside its own installed,
    and an operation that a handler has no case for is forwarded to the handlers
    outside it, so that a function performs its operations under the handlers
    installed where it is called. *)

val runtime : string
(** The source of the runtime. Its global names begin with [tempore_] or
    [_tempore_]. *)

val python_string : string -> string
(** [python_string s] is a Python string literal, in ASCII, of the UTF-8 string
    [s]; a byte not part of a well-formed UTF-8 sequence is the lone surrogate
    that the [surrogateescape] error handler encodes back to it. *)

val dictionary : (string * string) list -> string
(** [dictionary entries] is a Python dictionary display of [entries], each a
    key, written as a {!python_string}, and a Python expression. *)

val fraction : Grades.Rational.t -> string
(** [fraction q] is a Python expression of the exact rational [q], a [Fraction].
*)

val compile :
  ?avoid:string list ->
  operations:
    (Language.Ast.operation
    * (Grades.Rational.t Grades.Grade.bound
      * Grades.Rational.t Grades.Grade.bound)
      option)
    list ->
  ('rho, 'eps) Language.Ast.command list ->
  string
(** [compile ?avoid ~operations commands] is the Python source of the compiled
    desugared [commands], accepted by the typechecker, of a program, the
    standard library's included, whose declared operations are [operations],
    each with the bounds of its running time if it has any, the upper end
    possibly infinite. It declares the classes of the labels of the program, in
    the order of their tags, and the operations [operations], in order,
    followed, without bounds, by those the program refers to that [operations]
    lacks; defines the program's top-level definitions and default
    implementations, and a function [run_n] for each [run] command; and binds
    [tempore_RUNS] to the tuple of its [run] commands, each a [tempore_Run] of
    its function and the default implementations declared above it. The names it
    defines at the top level of the module avoid [avoid], the names of the
    binding file, and [metadata], [requirements], [run] and [setup].

    @raise Utils.Error.Error
      a compilation error at the first operation case of a handler of the
      compiled code that is not tail-resumptive, at the offending occurrence of
      its continuation or at the end of the branch that does not resume it, or
      at a continuation bound by a pattern other than a variable or [_]. *)

val plain_program :
  operations:
    (Language.Ast.operation
    * (Grades.Rational.t Grades.Grade.bound
      * Grades.Rational.t Grades.Grade.bound)
      option)
    list ->
  ('rho, 'eps) Language.Ast.command list ->
  string
(** [plain_program ~operations commands] is a Python program of the runtime and
    the {!compile}d [commands] that, run as a script, executes the [run]
    commands in order on a virtual clock, without binding functions, and prints
    the outcome of each as the command-line interpreter prints it, without the
    final state of its resources: a header [=== Run n ===], the line [return v]
    and an empty line, or for a run that ends at an unhandled operation call the
    header [=== Run n (unhandled operation) ===], the call with its continuation
    printed as [<continuation>] and an empty line. Functions and handlers print
    as [<fun>] and [<handler>], and a stuck run ends the program without output.
    A run-time error is reported on the standard error as the interpreter
    reports it, and ends the program. As for the command-line interpreter, the
    exit code is 3 if a run has failed and 0 otherwise. Imported as a module, it
    executes nothing.

    @raise Utils.Error.Error as {!compile}. *)

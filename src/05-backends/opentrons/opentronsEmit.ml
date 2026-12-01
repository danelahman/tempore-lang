module Ast = Language.Ast
module Const = Language.Const
module Primitives = Language.Primitives
module Names = OpentronsNames
module VariableSet = Ast.VariableSet
module VariableMap = Ast.VariableMap
module StringSet = Set.Make (String)
module IntMap = Map.Make (Int)

let runtime = Opentrons_runtime.contents

(* Literals. *)

(* A Python string literal of the UTF-8 string [s], in ASCII: a byte that is
   not part of a well-formed UTF-8 sequence becomes the lone surrogate the
   runtime encodes back to it. *)
let python_string s =
  let char u =
    match Uchar.to_int u with
    | 0x22 -> "\\\""
    | 0x5C -> "\\\\"
    | c when c >= 0x20 && c < 0x7F -> String.make 1 (Char.chr c)
    | c when c < 0x100 -> Printf.sprintf "\\x%02x" c
    | c when c < 0x10000 -> Printf.sprintf "\\u%04x" c
    | c -> Printf.sprintf "\\U%08x" c
  in
  let rec escaped i acc =
    if i >= String.length s then String.concat "" (List.rev acc)
    else
      let d = String.get_utf_8_uchar s i in
      if Uchar.utf_decode_is_valid d then
        escaped
          (i + Uchar.utf_decode_length d)
          (char (Uchar.utf_decode_uchar d) :: acc)
      else escaped (i + 1) (Printf.sprintf "\\udc%02x" (Char.code s.[i]) :: acc)
  in
  "\"" ^ escaped 0 [] ^ "\""

let python_float f =
  match Float.classify_float f with
  | FP_nan -> "tempore_math.nan"
  | FP_infinite -> if f > 0. then "tempore_math.inf" else "-tempore_math.inf"
  | FP_normal | FP_subnormal | FP_zero ->
      let s = Printf.sprintf "%.17g" f in
      if String.exists (fun c -> c = '.' || c = 'e') s then s else s ^ ".0"

(* An exact rational as a Python [Fraction]. *)
let fraction q =
  Printf.sprintf "tempore_Fraction(%s, %s)"
    (Z.to_string (Grades.Rational.num q))
    (Z.to_string (Grades.Rational.den q))

let dictionary entries =
  "{"
  ^ String.concat ", "
      (List.map (fun (key, value) -> python_string key ^ ": " ^ value) entries)
  ^ "}"

(* Python expressions. A hole stands for the value of a computation whose
   evaluation is pending: it is replaced by the computation's expression or
   by the name of a variable bound to its value ({!settle}). *)
type expr =
  | Name of string
  | Atom of string  (** a literal *)
  | Call of expr * expr list
  | Tuple of expr list
  | Attribute of expr * string
  | Subscript of expr * int
  | Binary of string * int * expr * expr
      (** a left-associative binary operator and its precedence *)
  | Compare of string * expr * expr
  | Unary of string * int * expr
  | Lambda of string list * expr
  | Hole of int

(* The precedences of Python, from the lowest. *)
let precedence = function
  | Lambda _ -> 0
  | Binary (_, p, _, _) | Unary (_, p, _) -> p
  | Compare _ -> 4
  | Call _ | Attribute _ | Subscript _ -> 14
  | Atom s when s <> "" && s.[0] = '-' -> 11
  | Name _ | Atom _ | Tuple _ | Hole _ -> 15

let rec print e =
  match e with
  | Name s | Atom s -> s
  | Call (f, args) ->
      operand 14 f ^ "(" ^ String.concat ", " (List.map print args) ^ ")"
  | Tuple [] -> "()"
  | Tuple [ e ] -> "(" ^ print e ^ ",)"
  | Tuple es -> "(" ^ String.concat ", " (List.map print es) ^ ")"
  | Attribute (e, a) -> operand 14 e ^ "." ^ a
  | Subscript (e, i) -> operand 14 e ^ "[" ^ string_of_int i ^ "]"
  | Binary (op, p, l, r) -> operand p l ^ " " ^ op ^ " " ^ operand (p + 1) r
  | Compare (op, l, r) -> operand 5 l ^ " " ^ op ^ " " ^ operand 5 r
  | Unary (op, p, e) -> op ^ operand p e
  | Lambda (ps, body) ->
      "lambda"
      ^ (match ps with [] -> "" | _ -> " " ^ String.concat ", " ps)
      ^ ": " ^ print body
  | Hole _ -> invalid_arg "OpentronsEmit.print: a pending value"

and operand p e = if precedence e < p then "(" ^ print e ^ ")" else print e

let call name args = Call (Name name, args)

(* Whether [e] is a literal of a natural number, an integer, a string or a
   boolean, whose comparison with a value of its type by the operators of
   Python is that of the comparison primitives. *)
let exact_literal = function
  | Atom s ->
      s <> ""
      && (s.[0] = '"'
         || String.for_all (function '0' .. '9' | '-' -> true | _ -> false) s)
  | Name ("True" | "False") -> true
  | Call (Name "tempore_Int", [ Atom _ ]) -> true
  | _ -> false

(* Whether evaluating [e] has no effect: it calls no function other than the
   constructors of values. *)
let rec pure = function
  | Name _ | Atom _ | Lambda _ -> true
  | Call (Name f, args)
    when String.starts_with ~prefix:"tempore_con_" f
         || List.mem f [ "tempore_Int"; "tempore_list"; "tempore_cons" ] ->
      List.for_all pure args
  | Tuple es -> List.for_all pure es
  | Attribute (e, _) | Subscript (e, _) -> pure e
  | Call _ | Binary _ | Compare _ | Unary _ | Hole _ -> false

let rec has_hole = function
  | Hole _ -> true
  | Name _ | Atom _ -> false
  | Call (f, args) -> has_hole f || List.exists has_hole args
  | Tuple es -> List.exists has_hole es
  | Attribute (e, _) | Subscript (e, _) | Unary (_, _, e) | Lambda (_, e) ->
      has_hole e
  | Binary (_, _, l, r) | Compare (_, l, r) -> has_hole l || has_hole r

(* The greatest nesting of parentheses in [e]. *)
let rec nesting = function
  | Name _ | Atom _ | Hole _ -> 0
  | Call (f, args) ->
      max (nesting f) (1 + List.fold_left max 0 (List.map nesting args))
  | Tuple es -> 1 + List.fold_left max 0 (List.map nesting es)
  | Attribute (e, _) | Unary (_, _, e) | Lambda (_, e) -> nesting e
  | Subscript (e, _) -> 1 + nesting e
  | Binary (_, _, l, r) | Compare (_, l, r) -> 1 + max (nesting l) (nesting r)

(* The greatest nesting of parentheses of a component of a value; a component
   nested deeper is bound to a variable. CPython accepts at most 200 nested
   parentheses. *)
let max_nesting = 90

(* The greatest number of blocks around a statement; the body of a case or a
   handled computation nested deeper is compiled to a local function. CPython
   accepts at most 100 levels of indentation. *)
let max_depth = 40

(* Python statements. *)
type stmt =
  | Line of string
  | Block of string * stmt list
  | If of (expr * stmt list) list * stmt list
      (** the conditions and bodies of the branches, and the body of [else], if
          not empty *)
  | Bracket of string * stmt list * string
      (** a line opening a bracket, the lines inside it and the line closing it
      *)
  | Blank

(* The lines of a statement, indented by [indent], prepended to [acc] in
   reverse order. The [else] of an [If] whose body is an [If] is an
   [elif]. *)
let rec lines indent acc = function
  | Line s -> (indent ^ s) :: acc
  | Blank -> "" :: acc
  | Block (header, body) ->
      body_lines (indent ^ "    ") ((indent ^ header) :: acc) body
  | Bracket (opening, items, closing) ->
      (indent ^ closing)
      :: List.fold_left
           (lines (indent ^ "    "))
           ((indent ^ opening) :: acc)
           items
  | If (branches, otherwise) ->
      let rec flatten branches = function
        | [ If (branches', otherwise') ] ->
            flatten (branches @ branches') otherwise'
        | otherwise -> (branches, otherwise)
      in
      let branches, otherwise = flatten branches otherwise in
      let acc, _ =
        List.fold_left
          (fun (acc, keyword) (condition, body) ->
            ( body_lines (indent ^ "    ")
                ((indent ^ keyword ^ " " ^ print condition ^ ":") :: acc)
                body,
              "elif" ))
          (acc, "if") branches
      in
      if otherwise = [] then acc
      else body_lines (indent ^ "    ") ((indent ^ "else:") :: acc) otherwise

and body_lines indent acc = function
  | [] -> (indent ^ "pass") :: acc
  | body -> List.fold_left (lines indent) acc body

let render stmts =
  String.concat "\n" (List.rev (List.fold_left (lines "") [] stmts)) ^ "\n"

(* Terms. *)

let rec strip_pattern (p : _ Ast.pattern) =
  match p.it with Ast.PAnnotated (p, _) -> strip_pattern p | _ -> p

let rec strip_expression (e : _ Ast.expression) =
  match e.it with Ast.Annotated (e, _) -> strip_expression e | _ -> e

let bound_variable = TailResumptive.bound_variable

let is_unit_pattern p =
  match (strip_pattern p).it with Ast.PTuple [] -> true | _ -> false

(* Whether [p] binds no variable and matches every value of its type that is
   not tested: a wildcard or the unit pattern. *)
let binds_nothing p =
  match (strip_pattern p).it with
  | Ast.PNonbinding | Ast.PTuple [] -> true
  | _ -> false

(* The number of occurrences of the variable [x] in a term. *)
let rec occurrences_expression x (e : _ Ast.expression) =
  match e.it with
  | Ast.Var y -> if Ast.Variable.equal x y then 1 else 0
  | _ ->
      Ast.fold_expression
        ~expression:(fun e n -> n + occurrences_expression x e)
        ~abstraction:(fun (_, c) n -> n + occurrences x c)
        e 0

and occurrences x (c : _ Ast.computation) =
  Ast.fold_computation
    ~expression:(fun e n -> n + occurrences_expression x e)
    ~computation:(fun c n -> n + occurrences x c)
    ~abstraction:(fun (_, c) n -> n + occurrences x c)
    c 0

(* The variable [p] binds if it is a variable the desugarer introduced and
   [c] uses it once. *)
let single_use_synthetic p c =
  match bound_variable p with
  | Some t when Ast.Variable.is_synthetic t && occurrences t c = 1 -> Some t
  | _ -> None

(* Whether the return case [(p, c)] returns its input. *)
let identity_return ((p, c) : _ Ast.abstraction) =
  match (bound_variable p, c.it) with
  | Some x, Ast.Return e -> (
      match (strip_expression e).it with
      | Ast.Var y -> Ast.Variable.equal x y
      | _ -> false)
  | _ -> false

(* The emission. *)

(* How a known function is called: [Unit] parameters are left out of its
   Python parameters, so that a function of the unit value is a function of
   no parameters. *)
type param = Unit | Plain

(* A function whose every application to all its parameters is compiled to
   [build] of the arguments, one per parameter: a function defined by [def],
   named [name], whose self tail calls are iterations of a loop if [loop], or
   a function of the standard library inlined. *)
type known = {
  name : string option;
  params : param list;
  param_names : string list;  (** preferred names of the parameters *)
  build : expr list -> expr;
  loop : bool;
}

(* What a variable denotes. *)
type binding =
  | Value of expr  (** a Python expression without holes *)
  | Known of known
  | Handler_value of expr * bool
      (** a handler, and whether its return case returns its input *)
  | Pending of int  (** the value of a pending computation *)

(* A pending computation: an expression with an effect, whose evaluation is
   ordered, a pure expression, or a partial application of a known
   function. *)
type entry = Effect of expr | Pure of expr | Partial of known * expr list

type ctx = {
  env : binding VariableMap.t;
  globals : VariableSet.t;  (** the top-level definitions *)
  top : bool;  (** whether the code emitted is at the top level of the module *)
  loop : bool;
      (** whether a self tail call of a known function of [loop] is an iteration
      *)
  loop_params : string list;
  depth : int;
  avoid : StringSet.t;  (** further names avoided at the top level *)
}

(* The emission state: the names taken in the current Python scope, the
   supply of identifiers of pending computations, the pending computations in
   order of evaluation, those bound to variables, the operations referred to,
   the top-level definitions referred to, whether a function was defined and
   whether a self tail call was compiled to an iteration. *)
type state = {
  scope : StringSet.t;
  next : int;
  pending : (int * entry) list;
  flushed : string IntMap.t;
  operations : Ast.OpNameSet.t;
  references : VariableSet.t;
  closures : bool;
  looped : bool;
}

let reserved ctx name =
  Names.is_reserved name || (ctx.top && StringSet.mem name ctx.avoid)

(* A fresh name of the current scope for [base]: [base], with [_] appended if
   it is reserved, followed by a number from 2 if it is taken. *)
let allocate ctx st base =
  let base = if reserved ctx base then base ^ "_" else base in
  let candidate i =
    if i = 1 then base
    else if base.[String.length base - 1] = '_' then base ^ string_of_int i
    else Printf.sprintf "%s_%d" base i
  in
  let rec go i =
    let n = candidate i in
    if reserved ctx n || StringSet.mem n st.scope then go (i + 1) else n
  in
  let n = go 1 in
  (n, { st with scope = StringSet.add n st.scope })

let operation op st =
  ( Names.operation op,
    { st with operations = Ast.OpNameSet.add op st.operations } )

let bind ctx x b = { ctx with env = VariableMap.add x b ctx.env }

(* The names a binding refers to. *)
let rec names acc = function
  | Name n -> StringSet.add n acc
  | Atom _ | Hole _ -> acc
  | Call (f, args) -> List.fold_left names (names acc f) args
  | Tuple es -> List.fold_left names acc es
  | Attribute (e, _) | Subscript (e, _) | Unary (_, _, e) | Lambda (_, e) ->
      names acc e
  | Binary (_, _, l, r) | Compare (_, l, r) -> names (names acc l) r

(* A new Python scope for a function of the free variables [free]: the names
   of the free variables are taken. The pending computations of the
   enclosing scope are kept apart. *)
let enter ctx st free =
  let scope =
    VariableSet.fold
      (fun x acc ->
        match VariableMap.find_opt x ctx.env with
        | Some (Value e | Handler_value (e, _)) -> names acc e
        | Some (Known { name = Some n; _ }) -> StringSet.add n acc
        | Some (Known { name = None; _ }) | Some (Pending _) | None -> acc)
      free StringSet.empty
  in
  ( { ctx with top = false; loop = false; loop_params = []; depth = 0 },
    { st with scope; pending = []; flushed = IntMap.empty } )

(* The state after a function, back in the scope of [outer]. *)
let leave ~outer st =
  {
    st with
    scope = outer.scope;
    pending = outer.pending;
    flushed = outer.flushed;
  }

let entry st id = List.assoc_opt id st.pending
let remove st id = { st with pending = List.remove_assoc id st.pending }

let push st e =
  ( { st with next = st.next + 1; pending = st.pending @ [ (st.next, e) ] },
    Pending st.next )

(* The holes of [e] whose computations have an effect, in the order Python
   evaluates them, each with whether its evaluation is deferred: inside a
   lambda or the right operand of [and] or [or]. *)
let rec holes st deferred acc = function
  | Hole id -> (
      match entry st id with
      | Some (Effect e) -> (id, deferred) :: holes st deferred acc e
      | Some (Pure _ | Partial _) | None -> acc)
  | Name _ | Atom _ -> acc
  | Call (f, args) ->
      List.fold_left (holes st deferred) (holes st deferred acc f) args
  | Tuple es -> List.fold_left (holes st deferred) acc es
  | Attribute (e, _) | Subscript (e, _) | Unary (_, _, e) ->
      holes st deferred acc e
  | Lambda (_, e) -> holes st true acc e
  | Binary (("and" | "or"), _, l, r) ->
      holes st true (holes st deferred acc l) r
  | Binary (_, _, l, r) | Compare (_, l, r) ->
      holes st deferred (holes st deferred acc l) r

let rec substitute st = function
  | Hole id -> (
      match IntMap.find_opt id st.flushed with
      | Some n -> Name n
      | None -> (
          match entry st id with
          | Some (Effect e | Pure e) -> substitute st e
          | Some (Partial _) | None ->
              invalid_arg "OpentronsEmit.substitute: no pending value"))
  | (Name _ | Atom _) as e -> e
  | Call (f, args) -> Call (substitute st f, List.map (substitute st) args)
  | Tuple es -> Tuple (List.map (substitute st) es)
  | Attribute (e, a) -> Attribute (substitute st e, a)
  | Subscript (e, i) -> Subscript (substitute st e, i)
  | Unary (op, p, e) -> Unary (op, p, substitute st e)
  | Lambda (ps, e) -> Lambda (ps, substitute st e)
  | Binary (op, p, l, r) -> Binary (op, p, substitute st l, substitute st r)
  | Compare (op, l, r) -> Compare (op, substitute st l, substitute st r)

(* [settle ctx st es] is the expressions [es], evaluated in order by a
   statement, with their holes replaced. If Python evaluates the pending
   computations with an effect in [es] exactly once each, in the order they
   are pending and not deferred, each hole is replaced by its computation;
   otherwise each such computation is first bound to a variable, in order,
   and each hole is replaced by its variable. *)
let settle ctx st es =
  let order = List.rev (List.fold_left (holes st false) [] es) in
  let effects =
    List.filter_map
      (function id, Effect _ -> Some id | _, (Pure _ | Partial _) -> None)
      st.pending
  in
  if
    List.for_all (fun (_, deferred) -> not deferred) order
    && List.map fst order = effects
  then
    let es = List.map (substitute st) es in
    (List.fold_left remove st effects, [], es)
  else
    let st, stmts =
      List.fold_left
        (fun (st, stmts) id ->
          let e = substitute st (Hole id) in
          let name, st = allocate ctx st "tmp" in
          ( { (remove st id) with flushed = IntMap.add id name st.flushed },
            Line (name ^ " = " ^ print e) :: stmts ))
        (st, []) effects
    in
    (st, List.rev stmts, List.map (substitute st) es)

(* Primitives. *)

let primitive_function = function
  | Primitives.CompareEq -> "tempore_prim_compare_eq"
  | Primitives.CompareLt -> "tempore_prim_compare_lt"
  | Primitives.CompareGt -> "tempore_prim_compare_gt"
  | Primitives.CompareLe -> "tempore_prim_compare_le"
  | Primitives.CompareGe -> "tempore_prim_compare_ge"
  | Primitives.CompareNe -> "tempore_prim_compare_ne"
  | Primitives.NatAdd -> "tempore_prim_nat_add"
  | Primitives.NatMul -> "tempore_prim_nat_mul"
  | Primitives.NatSub -> "tempore_prim_nat_sub"
  | Primitives.NatDiv -> "tempore_prim_nat_div"
  | Primitives.NatMod -> "tempore_prim_nat_mod"
  | Primitives.FloatAdd -> "tempore_prim_float_add"
  | Primitives.FloatMul -> "tempore_prim_float_mul"
  | Primitives.FloatSub -> "tempore_prim_float_sub"
  | Primitives.FloatDiv -> "tempore_prim_float_div"
  | Primitives.FloatPow -> "tempore_prim_float_pow"
  | Primitives.FloatNeg -> "tempore_prim_float_neg"
  | Primitives.FloatOfNat -> "tempore_prim_float_of_nat"
  | Primitives.NatOfFloat -> "tempore_prim_nat_of_float"
  | Primitives.FloatSqrt -> "tempore_prim_float_sqrt"
  | Primitives.FloatAtan -> "tempore_prim_float_atan"
  | Primitives.FloatAtan2 -> "tempore_prim_float_atan2"
  | Primitives.IntAdd -> "tempore_prim_int_add"
  | Primitives.IntMul -> "tempore_prim_int_mul"
  | Primitives.IntSub -> "tempore_prim_int_sub"
  | Primitives.IntDiv -> "tempore_prim_int_div"
  | Primitives.IntMod -> "tempore_prim_int_mod"
  | Primitives.IntNeg -> "tempore_prim_int_neg"
  | Primitives.IntOfNat -> "tempore_prim_int_of_nat"
  | Primitives.NatOfInt -> "tempore_prim_nat_of_int"
  | Primitives.FloatOfInt -> "tempore_prim_float_of_int"
  | Primitives.IntOfFloat -> "tempore_prim_int_of_float"
  | Primitives.ToString -> "tempore_prim_to_string"

(* The application of the primitive [p] to [a], by the operators of Python
   or the functions of the runtime of the same semantics. *)
let primitive p a =
  let comparison op f x y =
    if exact_literal x || exact_literal y then Compare (op, x, y)
    else call f [ x; y ]
  in
  let int e = call "tempore_Int" [ e ] in
  match (p, a) with
  | Primitives.CompareEq, Tuple [ x; y ] -> comparison "==" "tempore_eq" x y
  | Primitives.CompareNe, Tuple [ x; y ] -> comparison "!=" "tempore_ne" x y
  | Primitives.CompareLt, Tuple [ x; y ] -> comparison "<" "tempore_lt" x y
  | Primitives.CompareGt, Tuple [ x; y ] -> comparison ">" "tempore_gt" x y
  | Primitives.CompareLe, Tuple [ x; y ] -> comparison "<=" "tempore_le" x y
  | Primitives.CompareGe, Tuple [ x; y ] -> comparison ">=" "tempore_ge" x y
  | (Primitives.NatAdd | Primitives.FloatAdd), Tuple [ x; y ] ->
      Binary ("+", 9, x, y)
  | (Primitives.NatMul | Primitives.FloatMul), Tuple [ x; y ] ->
      Binary ("*", 10, x, y)
  | Primitives.FloatSub, Tuple [ x; y ] -> Binary ("-", 9, x, y)
  | Primitives.NatSub, Tuple [ x; y ] ->
      call "max" [ Atom "0"; Binary ("-", 9, x, y) ]
  | Primitives.NatDiv, Tuple [ x; y ] -> call "tempore_nat_div" [ x; y ]
  | Primitives.NatMod, Tuple [ x; y ] -> call "tempore_nat_mod" [ x; y ]
  | Primitives.FloatDiv, Tuple [ x; y ] -> call "tempore_float_div" [ x; y ]
  | Primitives.FloatPow, Tuple [ x; y ] -> call "tempore_float_pow" [ x; y ]
  | Primitives.FloatAtan2, Tuple [ y; x ] ->
      Call (Attribute (Name "tempore_math", "atan2"), [ y; x ])
  | Primitives.IntAdd, Tuple [ x; y ] -> int (Binary ("+", 9, x, y))
  | Primitives.IntMul, Tuple [ x; y ] -> int (Binary ("*", 10, x, y))
  | Primitives.IntSub, Tuple [ x; y ] -> int (Binary ("-", 9, x, y))
  | Primitives.IntDiv, Tuple [ x; y ] -> call "tempore_int_div" [ x; y ]
  | Primitives.IntMod, Tuple [ x; y ] -> call "tempore_int_mod" [ x; y ]
  | Primitives.FloatNeg, x -> Unary ("-", 11, x)
  | Primitives.FloatOfNat, x -> call "tempore_float_of_nat" [ x ]
  | Primitives.NatOfFloat, x -> call "tempore_nat_of_float" [ x ]
  | Primitives.FloatSqrt, x -> call "tempore_float_sqrt" [ x ]
  | Primitives.FloatAtan, x ->
      Call (Attribute (Name "tempore_math", "atan"), [ x ])
  | Primitives.IntNeg, x -> int (Unary ("-", 11, x))
  | Primitives.IntOfNat, x -> int x
  | Primitives.NatOfInt, x -> call "max" [ Atom "0"; call "int" [ x ] ]
  | Primitives.FloatOfInt, x -> call "tempore_float_of_int" [ x ]
  | Primitives.IntOfFloat, x -> call "tempore_int_of_float" [ x ]
  | Primitives.ToString, x -> call "tempore_to_string" [ x ]
  | _, a -> call (primitive_function p) [ a ]

let primitive_of_variable x = Primitives.of_name (Ast.Variable.string_of x)

let primitive_known p =
  {
    name = None;
    params = [ Plain ];
    param_names = [ "x" ];
    build = (function [ a ] -> primitive p a | _ -> invalid_arg "primitive");
    loop = false;
  }

(* The functions of the standard library compiled inline: the identity, the
   functions that apply a primitive to their parameters, and the boolean
   negation, conjunction and disjunction. *)
let inlined ~bound (e : _ Ast.expression) =
  let variable p =
    match (strip_pattern p).it with Ast.PVar x -> Some x | _ -> None
  in
  let is x (e : _ Ast.expression) =
    match (strip_expression e).it with
    | Ast.Var y -> Ast.Variable.equal x y
    | _ -> false
  in
  let constant b (e : _ Ast.expression) =
    match (strip_expression e).it with
    | Ast.Const (Const.Boolean b') -> b = b'
    | _ -> false
  in
  let boolean_case b (p, (c : _ Ast.computation)) =
    match ((strip_pattern p).it, c.it) with
    | Ast.PConst (Const.Boolean b'), Ast.Return e when b = b' -> Some e
    | _ -> None
  in
  let by_cases = function
    | [ c1; c2 ] -> (
        match
          ( List.find_map (boolean_case true) [ c1; c2 ],
            List.find_map (boolean_case false) [ c1; c2 ] )
        with
        | Some t, Some f -> Some (t, f)
        | _ -> None)
    | _ -> None
  in
  let known params param_names build =
    Some { name = None; params; param_names; build; loop = false }
  in
  match (strip_expression e).it with
  | Ast.Lambda abs | Ast.PureLambda abs -> (
      let ps, (body : _ Ast.computation) = Ast.curried_layers abs in
      let vars = List.map variable ps in
      match (vars, body.it) with
      | [ Some x ], Ast.Return e when is x e ->
          known [ Plain ] [ "x" ] (function
            | [ a ] -> a
            | _ -> invalid_arg "id")
      | _, Ast.Apply (f, arg) when List.for_all Option.is_some vars -> (
          let vars = List.map Option.get vars in
          match ((strip_expression f).it, (strip_expression arg).it) with
          | Ast.Var p, _ when not (bound p || List.exists (fun x -> is x f) vars)
            -> (
              match primitive_of_variable p with
              | None -> None
              | Some prim -> (
                  let n = List.length vars in
                  let names = List.map Ast.Variable.string_of vars in
                  match (strip_expression arg).it with
                  | Ast.Var _ when n = 1 && is (List.hd vars) arg ->
                      known [ Plain ] names (function
                        | [ a ] -> primitive prim a
                        | _ -> invalid_arg "inlined")
                  | Ast.Tuple es
                    when List.length es = n && List.for_all2 is vars es ->
                      known
                        (List.map (fun _ -> Plain) vars)
                        names
                        (fun args -> primitive prim (Tuple args))
                  | _ -> None))
          | _ -> None)
      | [ Some x ], Ast.Match (s, cases) when is x s -> (
          match by_cases cases with
          | Some (t, f) when constant false t && constant true f ->
              known [ Plain ] [ "x" ] (function
                | [ a ] -> Unary ("not ", 3, a)
                | _ -> invalid_arg "not")
          | _ -> None)
      | [ Some x; Some y ], Ast.Match (s, cases) when is x s -> (
          match by_cases cases with
          | Some (t, f) when is y t && constant false f ->
              known [ Plain; Plain ] [ "x"; "y" ] (function
                | [ a; b ] -> Binary ("and", 2, a, b)
                | _ -> invalid_arg "and")
          | Some (t, f) when constant true t && is y f ->
              known [ Plain; Plain ] [ "x"; "y" ] (function
                | [ a; b ] -> Binary ("or", 1, a, b)
                | _ -> invalid_arg "or")
          | _ -> None)
      | _ -> None)
  | _ -> None

(* Values and computations. *)

(* The result of a computation compiled to an expression: the expression of
   a value, which has no effect, an expression with an effect, a partial
   application of a known function, or an application of the function
   compiled as a loop to all its parameters. *)
type result =
  | Pure_expr of expr
  | Effect_expr of expr
  | Partial_app of known * expr list
  | Self_call of known * expr list

(* Where the value of a computation goes: returned, discarded, or given to a
   function that binds it. *)
type dest = Return | Discard | Assign of (state -> expr -> state * stmt list)

let constant = function
  | Const.Nat n -> Atom (Z.to_string n)
  | Const.Int n -> call "tempore_Int" [ Atom (Z.to_string n) ]
  | Const.String s -> Atom (python_string s)
  | Const.Boolean b -> Name (if b then "True" else "False")
  | Const.Float f -> Atom (python_float f)

let duration q =
  if Z.equal (Grades.Rational.den q) Z.one then
    Atom (Z.to_string (Grades.Rational.num q))
  else
    call "tempore_Fraction"
      [
        Atom (Z.to_string (Grades.Rational.num q));
        Atom (Z.to_string (Grades.Rational.den q));
      ]

(* The name of the parameter of a function bound by the pattern [p]: the name
   of its variable, the label of a constructor in lower case with an
   underscore before each other capital, [_] for a wildcard and [arg]
   otherwise. *)
let parameter_base (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PVar x -> Names.variable x
  | Ast.PAs (_, x) -> Names.variable x
  | Ast.PNonbinding | Ast.PTuple [] -> "_"
  | Ast.PVariant (l, _) ->
      let label = Ast.Label.string_of l in
      let b = Buffer.create (String.length label) in
      String.iteri
        (fun i c ->
          match c with
          | 'A' .. 'Z' ->
              if i > 0 then Buffer.add_char b '_';
              Buffer.add_char b (Char.lowercase_ascii c)
          | c when Names.is_identifier_char c -> Buffer.add_char b c
          | _ -> ())
        label;
      if Buffer.length b = 0 || not (Names.is_identifier_start (Buffer.nth b 0))
      then "arg"
      else Buffer.contents b
  | _ -> "arg"

(* Whether [p] is a target of a Python assignment: variables, wildcards and
   tuples of them. *)
let rec is_target (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PVar _ | Ast.PNonbinding -> true
  | Ast.PTuple ps -> List.for_all is_target ps
  | _ -> false

let rec has_variables (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PVar _ | Ast.PAs _ -> true
  | Ast.PTuple ps -> List.exists has_variables ps
  | Ast.PVariant (_, Some p) | Ast.PSucc (p, _) -> has_variables p
  | _ -> false

(* The names of the variables of [p] in the current scope. *)
let rec bind_pattern_names ctx st (p : _ Ast.pattern) =
  match p.it with
  | Ast.PVar x ->
      let n, st = allocate ctx st (Names.variable x) in
      (bind ctx x (Value (Name n)), st)
  | Ast.PAs (p, x) ->
      let n, st = allocate ctx st (Names.variable x) in
      bind_pattern_names (bind ctx x (Value (Name n))) st p
  | Ast.PAnnotated (p, _) | Ast.PVariant (_, Some p) | Ast.PSucc (p, _) ->
      bind_pattern_names ctx st p
  | Ast.PTuple ps ->
      List.fold_left
        (fun (ctx, st) p -> bind_pattern_names ctx st p)
        (ctx, st) ps
  | Ast.PVariant (_, None) | Ast.PConst _ | Ast.PNonbinding -> (ctx, st)

let variable_name ctx x =
  match VariableMap.find_opt x ctx.env with
  | Some (Value (Name n)) -> n
  | _ -> invalid_arg "OpentronsEmit.variable_name"

let rec target ctx (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PVar x -> variable_name ctx x
  | Ast.PTuple ps when has_variables p ->
      "(" ^ String.concat ", " (List.map (target ctx) ps) ^ ")"
  | _ -> "_"

let top_target ctx (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PTuple (_ :: _ :: _ as ps) ->
      String.concat ", " (List.map (target ctx) ps)
  | _ -> target ctx p

(* The tests of a match of [p] on the value at [path], in order, a test of a
   subterm after the tests that ensure it exists. *)
let rec tests path (p : _ Ast.pattern) acc =
  match p.it with
  | Ast.PVar _ | Ast.PNonbinding -> acc
  | Ast.PAnnotated (p, _) | Ast.PAs (p, _) -> tests path p acc
  | Ast.PTuple ps ->
      List.fold_left
        (fun acc (i, p) -> tests (Subscript (path, i)) p acc)
        acc
        (List.mapi (fun i p -> (i, p)) ps)
  | Ast.PVariant (l, arg) ->
      let acc =
        Compare ("is", call "type" [ path ], Name (Names.constructor l)) :: acc
      in
      Option.fold ~none:acc
        ~some:(fun p -> tests (Attribute (path, "arg")) p acc)
        arg
  | Ast.PConst (Const.Boolean true) -> path :: acc
  | Ast.PConst (Const.Boolean false) -> Unary ("not ", 3, path) :: acc
  | Ast.PConst c -> Compare ("==", path, constant c) :: acc
  | Ast.PSucc (p, k) ->
      tests
        (Binary ("-", 9, path, Atom (Z.to_string k)))
        p
        (Compare (">=", path, Atom (Z.to_string k)) :: acc)

(* The assignments that bind the variables of [p], whose names are in [ctx],
   to the parts of the value at [path], as targets and values. *)
let rec bindings ctx path (p : _ Ast.pattern) acc =
  match p.it with
  | _ when is_target p && has_variables p -> (top_target ctx p, path) :: acc
  | Ast.PAs (p, x) -> bindings ctx path p ((variable_name ctx x, path) :: acc)
  | Ast.PAnnotated (p, _) -> bindings ctx path p acc
  | Ast.PTuple ps ->
      List.fold_left
        (fun acc (i, p) -> bindings ctx (Subscript (path, i)) p acc)
        acc
        (List.mapi (fun i p -> (i, p)) ps)
  | Ast.PVariant (_, Some p) -> bindings ctx (Attribute (path, "arg")) p acc
  | Ast.PSucc (p, k) ->
      bindings ctx (Binary ("-", 9, path, Atom (Z.to_string k))) p acc
  | Ast.PVar _ | Ast.PVariant (_, None) | Ast.PConst _ | Ast.PNonbinding -> acc

let assignment (name, e) = Line (name ^ " = " ^ print e)

let rec replace subject by = function
  | Name n when n = subject -> by
  | (Name _ | Atom _ | Hole _) as e -> e
  | Call (f, args) ->
      Call (replace subject by f, List.map (replace subject by) args)
  | Tuple es -> Tuple (List.map (replace subject by) es)
  | Attribute (e, a) -> Attribute (replace subject by e, a)
  | Subscript (e, i) -> Subscript (replace subject by e, i)
  | Unary (op, p, e) -> Unary (op, p, replace subject by e)
  | Lambda (ps, e) -> Lambda (ps, replace subject by e)
  | Binary (op, p, l, r) ->
      Binary (op, p, replace subject by l, replace subject by r)
  | Compare (op, l, r) ->
      Compare (op, replace subject by l, replace subject by r)

let rec count_name subject = function
  | Name n -> if n = subject then 1 else 0
  | Atom _ | Hole _ -> 0
  | Call (f, args) ->
      List.fold_left
        (fun n e -> n + count_name subject e)
        (count_name subject f) args
  | Tuple es -> List.fold_left (fun n e -> n + count_name subject e) 0 es
  | Attribute (e, _) | Subscript (e, _) | Unary (_, _, e) | Lambda (_, e) ->
      count_name subject e
  | Binary (_, _, l, r) | Compare (_, l, r) ->
      count_name subject l + count_name subject r

let conjunction = function
  | [] -> Name "True"
  | t :: ts -> List.fold_left (fun acc t -> Binary ("and", 2, acc, t)) t ts

(* The statement of the value [e] of a computation for the destination
   [dest]. *)
let finish_value st dest e =
  match dest with
  | Return -> (st, [ Line ("return " ^ print e) ])
  | Discard -> (st, if pure e then [] else [ Line (print e) ])
  | Assign bind -> bind st e

let rec value ctx st (e : _ Ast.expression) : state * stmt list * expr =
  match e.it with
  | Ast.Var x -> reference ctx st x
  | Ast.Const c -> (st, [], constant c)
  | Ast.Annotated (e, _) -> value ctx st e
  | Ast.Tuple es ->
      let st, defs, es = components ctx st es in
      (st, defs, Tuple es)
  | Ast.Variant (l, arg) -> (
      match list_elements e with
      | Some es ->
          let st, defs, es = components ctx st es in
          (st, defs, call "tempore_list" es)
      | None -> (
          match (arg, Option.map (fun e -> (strip_expression e).it) arg) with
          | Some _, Some (Ast.Tuple [ h; t ])
            when Ast.Label.equal l Ast.cons_label ->
              let st, defs, es = components ctx st [ h; t ] in
              (st, defs, call "tempore_cons" es)
          | None, _ -> (st, [], call (Names.constructor l) [])
          | Some arg, _ ->
              let st, defs, es = components ctx st [ arg ] in
              (st, defs, call (Names.constructor l) es)))
  | Ast.Lambda abs | Ast.PureLambda abs -> lambda_value ctx st abs
  | Ast.RecLambda (f, _, abs) ->
      let name, st = allocate ctx st (Names.variable f) in
      let st, def, known = known_function ctx st ~name ~self:(Some f) abs in
      let st, e = eta ctx st known [] in
      (st, [ def ], e)
  | Ast.Handler (ret, ops) ->
      let name, st = allocate ctx st "handler" in
      let st, defs = handler_definition ctx st name (ret, ops) in
      (st, defs, Name name)

(* The elements of the list literal [e], if it is one: a chain of [::]
   ending in [[]]. *)
and list_elements (e : _ Ast.expression) =
  match (strip_expression e).it with
  | Ast.Variant (l, None) when Ast.Label.equal l Ast.nil_label -> Some []
  | Ast.Variant (l, Some arg) when Ast.Label.equal l Ast.cons_label -> (
      match (strip_expression arg).it with
      | Ast.Tuple [ h; t ] -> Option.map (fun es -> h :: es) (list_elements t)
      | _ -> None)
  | _ -> None

(* The components of a value, each nested at most [max_nesting] deep or
   else bound to a variable. *)
and components ctx st es =
  let st, defs, es =
    List.fold_left
      (fun (st, defs, es) e ->
        let st, defs', e = value ctx st e in
        if nesting e > max_nesting && not (has_hole e) then
          let v, st = allocate ctx st "tmp" in
          (st, [ assignment (v, e) ] :: defs' :: defs, Name v :: es)
        else (st, defs' :: defs, e :: es))
      (st, [], []) es
  in
  (st, List.concat (List.rev defs), List.rev es)

(* The value of the variable [x]. *)
and reference ctx st x =
  let st =
    if VariableSet.mem x ctx.globals then
      { st with references = VariableSet.add x st.references }
    else st
  in
  match VariableMap.find_opt x ctx.env with
  | Some (Value e | Handler_value (e, _)) -> (st, [], e)
  | Some (Known k) ->
      let st, e = eta ctx st k [] in
      (st, [], e)
  | Some (Pending id) -> (
      match IntMap.find_opt id st.flushed with
      | Some n -> (st, [], Name n)
      | None -> (
          match entry st id with
          | Some (Effect _) -> (st, [], Hole id)
          | Some (Pure e) -> (remove st id, [], e)
          | Some (Partial (k, args)) ->
              let st, e = eta ctx (remove st id) k args in
              (st, [], e)
          | None ->
              invalid_arg
                ("OpentronsEmit.reference: pending variable "
               ^ Ast.Variable.string_of x)))
  | None -> (
      match primitive_of_variable x with
      | Some p -> (st, [], Name (primitive_function p))
      | None ->
          invalid_arg ("OpentronsEmit.reference: " ^ Ast.Variable.string_of x))

(* The known function [k] applied to [args], fewer than its parameters, as a
   function of its remaining parameters, each of one parameter. *)
and eta ctx st k args =
  let remaining = List.filteri (fun i _ -> i >= List.length args) k.params in
  let remaining_names =
    List.filteri (fun i _ -> i >= List.length args) k.param_names
  in
  match (k.name, k.params, args) with
  | Some n, [ Plain ], [] -> (st, Name n)
  | _ ->
      let st, params =
        List.fold_left2
          (fun (st, params) kind base ->
            match kind with
            | Unit -> (st, "_" :: params)
            | Plain ->
                let n, st = allocate ctx st base in
                (st, n :: params))
          (st, []) remaining remaining_names
      in
      let params = List.rev params in
      let arguments =
        List.map2
          (fun kind n -> match kind with Unit -> Tuple [] | Plain -> Name n)
          remaining params
      in
      let body = k.build (args @ arguments) in
      ( { st with closures = st.closures || not ctx.top },
        List.fold_right (fun p body -> Lambda ([ p ], body)) params body )

(* The application of [e1] to [e2]. *)
and apply ctx st e1 e2 : state * stmt list * result =
  let extend st k args a =
    let args = args @ [ a ] in
    if List.length args < List.length k.params then (st, Partial_app (k, args))
    else if k.loop && ctx.loop then (st, Self_call (k, args))
    else (st, Effect_expr (k.build args))
  in
  let head = strip_expression e1 in
  match head.it with
  | Ast.Var x -> (
      let known =
        match VariableMap.find_opt x ctx.env with
        | Some (Known k) -> Some (k, [], st)
        | Some (Pending id) when not (IntMap.mem id st.flushed) -> (
            match entry st id with
            | Some (Partial (k, args)) -> Some (k, args, remove st id)
            | _ -> None)
        | None ->
            Option.map
              (fun p -> (primitive_known p, [], st))
              (primitive_of_variable x)
        | Some (Value _ | Handler_value _ | Pending _) -> None
      in
      match known with
      | Some (k, args, st) ->
          let st =
            if VariableSet.mem x ctx.globals then
              { st with references = VariableSet.add x st.references }
            else st
          in
          let st, defs, a = value ctx st e2 in
          let st, r = extend st k args a in
          (st, defs, r)
      | None ->
          let st, defs1, f = value ctx st e1 in
          let st, defs2, a = value ctx st e2 in
          (st, defs1 @ defs2, Effect_expr (Call (f, [ a ]))))
  | _ ->
      let st, defs1, f = value ctx st e1 in
      let st, defs2, a = value ctx st e2 in
      (st, defs1 @ defs2, Effect_expr (Call (f, [ a ])))

and result_expr ctx st = function
  | Pure_expr e | Effect_expr e -> (st, e)
  | Partial_app (k, args) -> eta ctx st k args
  | Self_call (k, args) -> (st, k.build args)

(* The computation [c] as a Python expression, preceded by definitions, if
   it is one: a value, an application, an operation call, a delay, a box or
   an unbox that binds a variable to a value used at most once, and a [do]
   whose variable, introduced by the desugarer, is used once. The
   computations the expression evaluates later than they occur are
   pending. *)
and comp_expr ctx st (c : _ Ast.computation) =
  match c.it with
  | Ast.Return e ->
      let st, defs, e = value ctx st e in
      Some (st, defs, Pure_expr e)
  | Ast.Apply (e1, e2) -> (
      match (strip_expression e1).it with
      | Ast.Lambda abs | Ast.PureLambda abs ->
          comp_expr ctx st
            (Ast.located c.at (Ast.Do (Ast.located c.at (Ast.Return e2), abs)))
      | _ -> Some (apply ctx st e1 e2))
  | Ast.Perform (op, e, (p, { it = Ast.Return r; _ }))
    when match (bound_variable p, (strip_expression r).it) with
         | Some x, Ast.Var y -> Ast.Variable.equal x y
         | _ -> false ->
      let st, defs, a = value ctx st e in
      let name, st = operation op st in
      let args = match a with Tuple [] -> [] | a -> [ a ] in
      Some (st, defs, Effect_expr (call name args))
  | Ast.Delay (q, { it = Ast.Return e; _ })
    when match (strip_expression e).it with Ast.Tuple [] -> true | _ -> false ->
      Some (st, [], Effect_expr (call "tempore_delay" [ duration q ]))
  | Ast.Do (c1, (p, c2)) -> (
      match single_use_synthetic p c2 with
      | None -> None
      | Some t -> (
          match comp_expr ctx st c1 with
          | None -> None
          | Some (st, defs1, r) -> (
              let st, b = pend st r in
              match comp_expr (bind ctx t b) st c2 with
              | None -> None
              | Some (st, defs2, r) -> Some (st, defs1 @ defs2, r))))
  | Ast.Box (_, e, (p, { it = Ast.Return r; _ }))
  | Ast.Unbox (e, (p, { it = Ast.Return r; _ }))
    when match (bound_variable p, (strip_expression r).it) with
         | Some x, Ast.Var y -> Ast.Variable.equal x y
         | _ -> false ->
      let st, defs, e = value ctx st e in
      Some (st, defs, Pure_expr e)
  | Ast.Box (_, e, (p, c')) | Ast.Unbox (e, (p, c')) -> (
      match bound_variable p with
      | Some x ->
          let st, defs, e = value ctx st e in
          if has_hole e then None
          else if pure e && (occurrences x c' <= 1 || nesting e = 0) then
            Option.map
              (fun (st, defs', r) -> (st, defs @ defs', r))
              (comp_expr (bind ctx x (Value e)) st c')
          else None
      | None -> None)
  | Ast.Match _ | Ast.Delay _ | Ast.Perform _ | Ast.Handle _ -> None

(* The binding of a variable to the result [r] of a computation, pending. *)
and pend st r =
  match r with
  | Pure_expr e when not (has_hole e) -> push st (Pure e)
  | Pure_expr e | Effect_expr e -> push st (Effect e)
  | Partial_app (k, args) -> push st (Partial (k, args))
  | Self_call (k, args) -> push st (Effect (k.build args))

(* The statements of [c], its value going to [dest]. *)
and stmts ctx st dest (c : _ Ast.computation) : state * stmt list =
  match (dest, c.it) with
  | Return, Ast.Delay (q, { it = Ast.Return e; _ })
    when match (strip_expression e).it with Ast.Tuple [] -> true | _ -> false ->
      let st, flush, _ = settle ctx st [] in
      ( st,
        flush
        @ [
            Line (print (call "tempore_delay" [ duration q ])); Line "return ()";
          ] )
  | _ -> (
      match comp_expr ctx st c with
      | Some (st, defs, r) ->
          let st, out = finish ctx st dest r in
          (st, defs @ out)
      | None -> structural ctx st dest c)

(* The statements of the result [r] for [dest]. *)
and finish ctx st dest r =
  match (dest, r) with
  | Return, Self_call (k, args) when ctx.loop -> (
      let args = List.filteri (fun i _ -> List.nth k.params i = Plain) args in
      let st, flush, args = settle ctx st args in
      let changed =
        List.filter
          (fun (p, a) -> match a with Name n -> n <> p | _ -> true)
          (List.combine ctx.loop_params args)
      in
      let st = { st with looped = true } in
      ( st,
        flush
        @
        match changed with
        | [] -> []
        | _ ->
            [
              Line
                (String.concat ", " (List.map fst changed)
                ^ " = "
                ^ String.concat ", " (List.map (fun (_, a) -> print a) changed)
                );
            ] ))
  | _ ->
      let st, e = result_expr ctx st r in
      let st, flush, es = settle ctx st [ e ] in
      let st, out = finish_value st dest (List.hd es) in
      (st, flush @ out)

and structural ctx st dest (c : _ Ast.computation) =
  match c.it with
  | Ast.Do (c1, (p, c2)) -> (
      let let_bound =
        match (c1.it, bound_variable p) with
        | Ast.Return e, Some x -> (
            match (strip_expression e).it with
            | Ast.Lambda _ | Ast.PureLambda _ | Ast.RecLambda _ | Ast.Handler _
              ->
                Some (x, e)
            | _ -> None)
        | _ -> None
      in
      match (single_use_synthetic p c2, let_bound) with
      | Some t, _ when Option.is_some (comp_expr ctx st c1) ->
          let st, defs1, r = Option.get (comp_expr ctx st c1) in
          let st, b = pend st r in
          let st, rest = stmts (bind ctx t b) st dest c2 in
          (st, defs1 @ rest)
      | _, Some (x, e) ->
          let ctx, st, defs = definition ctx st x e in
          let st, rest = stmts ctx st dest c2 in
          (st, defs @ rest)
      | _ when binds_nothing p ->
          let st, s1 = stmts ctx st Discard c1 in
          let st, s2 = stmts ctx st dest c2 in
          (st, s1 @ s2)
      | _ ->
          let ctx', st = bind_pattern_names ctx st p in
          let bind st e = bind_value ctx' st p e in
          let st, s1 = stmts ctx st (Assign bind) c1 in
          let st, s2 = stmts ctx' st dest c2 in
          (st, s1 @ s2))
  | Ast.Match (e, cases) -> match_stmts ctx st dest e cases
  | Ast.Delay (q, c') ->
      let st, flush, _ = settle ctx st [] in
      let st, rest = stmts ctx st dest c' in
      (st, flush @ (Line (print (call "tempore_delay" [ duration q ])) :: rest))
  | Ast.Box (_, e, (p, c')) | Ast.Unbox (e, (p, c')) -> (
      let st, defs, v = value ctx st e in
      let st, flush, vs = settle ctx st [ v ] in
      let v = List.hd vs in
      match bound_variable p with
      | Some x when nesting v = 0 && pure v ->
          let st, rest = stmts (bind ctx x (Value v)) st dest c' in
          (st, defs @ flush @ rest)
      | _ ->
          let ctx', st = bind_pattern_names ctx st p in
          let st, binds = bind_value ctx' st p v in
          let st, rest = stmts ctx' st dest c' in
          (st, defs @ flush @ binds @ rest))
  | Ast.Perform (op, e, abs) ->
      let x = Ast.Variable.fresh_synthetic "op_var" in
      let identity =
        ( Ast.located c.at (Ast.PVar x),
          Ast.located c.at (Ast.Return (Ast.located c.at (Ast.Var x))) )
      in
      stmts ctx st dest
        (Ast.located c.at
           (Ast.Do (Ast.located c.at (Ast.Perform (op, e, identity)), abs)))
  | Ast.Handle (c', h) -> handle_stmts ctx st dest c' h
  | Ast.Apply (e1, e2) -> (
      match (strip_expression e1).it with
      | Ast.Lambda abs | Ast.PureLambda abs ->
          stmts ctx st dest
            (Ast.located c.at (Ast.Do (Ast.located c.at (Ast.Return e2), abs)))
      | _ -> invalid_arg "OpentronsEmit.structural")
  | Ast.Return _ -> invalid_arg "OpentronsEmit.structural"

(* The binding of the variables of the pattern [p], whose names are in
   [ctx], to the value [e]. *)
and bind_value ctx st p e =
  if not (has_variables p) then (st, if pure e then [] else [ Line (print e) ])
  else if is_target p then
    let t = top_target ctx p in
    (st, if e = Name t then [] else [ Line (t ^ " = " ^ print e) ])
  else
    let st, path, pre =
      match e with
      | Name _ -> (st, e, [])
      | _ ->
          let v, st = allocate ctx st (parameter_base p) in
          (st, Name v, [ assignment (v, e) ])
    in
    (st, pre @ List.map assignment (List.rev (bindings ctx path p [])))

(* A function or handler bound to the variable [x]. *)
and definition ctx st x (e : _ Ast.expression) =
  match (strip_expression e).it with
  | Ast.Handler (ret, ops) ->
      let name, st = allocate ctx st (Names.variable x) in
      let st, defs = handler_definition ctx st name (ret, ops) in
      (bind ctx x (Handler_value (Name name, identity_return ret)), st, defs)
  | Ast.RecLambda (f, _, abs) ->
      let name, st = allocate ctx st (Names.variable x) in
      let st, def, known = known_function ctx st ~name ~self:(Some f) abs in
      (bind (bind ctx f (Known known)) x (Known known), st, [ def ])
  | Ast.Lambda abs | Ast.PureLambda abs ->
      let name, st = allocate ctx st (Names.variable x) in
      let st, def, known = known_function ctx st ~name ~self:None abs in
      (bind ctx x (Known known), st, [ def ])
  | _ -> invalid_arg "OpentronsEmit.definition"

(* The parameters of a function bound by the patterns [ps]: the parameters
   of the Python function, the bindings of the variables of patterns other
   than variables, and the kinds of the parameters. A unit parameter is left
   out if [known], and is [_] otherwise. *)
and parameters ctx st ~known ps =
  List.fold_left
    (fun (ctx, st, names, binds, kinds) p ->
      if known && is_unit_pattern p then
        (ctx, st, names, binds, kinds @ [ Unit ])
      else
        match (strip_pattern p).it with
        | Ast.PVar x ->
            let n, st = allocate ctx st (Names.variable x) in
            ( bind ctx x (Value (Name n)),
              st,
              names @ [ n ],
              binds,
              kinds @ [ Plain ] )
        | _ ->
            let n, st = allocate ctx st (parameter_base p) in
            let ctx, st = bind_pattern_names ctx st p in
            let st, b = bind_value ctx st p (Name n) in
            (ctx, st, names @ [ n ], binds @ b, kinds @ [ Plain ]))
    (ctx, st, [], [], []) ps

(* The definition [def name(...)] of the function [abs], called as a known
   function, recursive under [self] if given, its self tail calls compiled
   to iterations of a loop if it has a parameter and creates no function. *)
and known_function ctx st ~name ~self abs =
  let ps, body = Ast.curried_layers abs in
  let free =
    VariableSet.union
      (Performers.free_in_abstraction abs)
      (Option.fold ~none:VariableSet.empty ~some:VariableSet.singleton self)
  in
  let kinds =
    List.map (fun p -> if is_unit_pattern p then Unit else Plain) ps
  in
  let param_names = List.map parameter_base ps in
  let drop args = List.filteri (fun i _ -> List.nth kinds i = Plain) args in
  let known =
    {
      name = Some name;
      params = kinds;
      param_names;
      build = (fun args -> call name (drop args));
      loop = false;
    }
  in
  let outer = st in
  let ctx', st = enter ctx st free in
  let st = { st with scope = StringSet.add name st.scope } in
  let ctx', st, names, binds, _ = parameters ctx' st ~known:true ps in
  let compile ~loop =
    let ctx' =
      match self with
      | Some f -> bind ctx' f (Known { known with loop })
      | None -> ctx'
    in
    let ctx' = { ctx' with loop; loop_params = names } in
    let st = { st with closures = false; looped = false } in
    stmts ctx' st Return body
  in
  let header = Printf.sprintf "def %s(%s):" name (String.concat ", " names) in
  let st', body' =
    match self with
    | Some _ when names <> [] ->
        let st', body' = compile ~loop:true in
        if st'.looped && not st'.closures then
          (st', [ Block ("while True:", binds @ body') ])
        else
          let st', body' = compile ~loop:false in
          (st', binds @ body')
    | _ ->
        let st', body' = compile ~loop:false in
        (st', binds @ body')
  in
  let st' =
    {
      (leave ~outer st') with
      closures = outer.closures || not ctx.top;
      looped = outer.looped;
    }
  in
  (st', Block (header, body'), known)

(* A function of one parameter called by unknown callers: a lambda if its
   parameter is a variable or a wildcard and its body an expression without
   definitions, and otherwise a definition [def function(...)]. *)
and lambda_value ctx st ((p, body) as abs : _ Ast.abstraction) =
  let outer = st in
  let free = Performers.free_in_abstraction abs in
  let as_lambda () =
    let ctx', st = enter ctx st free in
    let param, ctx', st =
      match (strip_pattern p).it with
      | Ast.PVar x ->
          let n, st = allocate ctx' st (Names.variable x) in
          (Some n, bind ctx' x (Value (Name n)), st)
      | Ast.PNonbinding | Ast.PTuple [] -> (Some "_", ctx', st)
      | _ -> (None, ctx', st)
    in
    match param with
    | None -> None
    | Some param -> (
        match comp_expr ctx' st body with
        | Some (st, [], r) ->
            let st, e = result_expr ctx' st r in
            let order = List.rev (holes st false [] e) in
            let effects =
              List.filter_map
                (function id, Effect _ -> Some id | _ -> None)
                st.pending
            in
            if
              List.for_all (fun (_, d) -> not d) order
              && List.map fst order = effects
            then Some (st, Lambda ([ param ], substitute st e))
            else None
        | _ -> None)
  in
  match as_lambda () with
  | Some (st, e) ->
      ( { (leave ~outer st) with closures = outer.closures || not ctx.top },
        [],
        e )
  | None ->
      let name, st = allocate ctx st "function" in
      let st, def = unknown_function ctx st ~name abs in
      (st, [ def ], Name name)

(* The definition [def name(...)] of the function [abs] of one parameter,
   called by unknown callers. *)
and unknown_function ctx st ~name ((p, body) as abs : _ Ast.abstraction) =
  let outer = st in
  let ctx', st = enter ctx st (Performers.free_in_abstraction abs) in
  let ctx', st, names, binds, _ = parameters ctx' st ~known:false [ p ] in
  let st, body = stmts ctx' st Return body in
  ( { (leave ~outer st) with closures = outer.closures || not ctx.top },
    Block
      ( Printf.sprintf "def %s(%s):" name (String.concat ", " names),
        binds @ body ) )

(* The definitions of the handler [(ret, ops)] bound to [name]: a function
   for each operation case, from the argument of the operation to the value
   its continuation is resumed with, the return case if it does not return
   its input, and the handler. *)
and handler_definition ctx st name ((ret, ops) : _ Ast.abstraction * _) =
  let st, defs, cases =
    List.fold_left
      (fun (st, defs, cases) (op, (p, body)) ->
        let argument, k =
          match TailResumptive.case_patterns p with
          | Some (argument, k) -> (argument, k)
          | None -> invalid_arg "operation case without a continuation"
        in
        let k =
          match TailResumptive.continuation_variable k with
          | Some k -> k
          | None ->
              Utils.Error.compilation ~loc:k.at
                "The Opentrons backend does not support patterns of \
                 continuations other than variables"
        in
        let body =
          try
            TailResumptive.resumed ~op ~k
              (TailResumptive.continuation_set k)
              body
          with TailResumptive.Not_tail_resumptive failure ->
            TailResumptive.reject failure
        in
        let case, st =
          allocate ctx st (name ^ "_" ^ Names.symbol (Ast.OpName.string_of op))
        in
        let st, def = unknown_function ctx st ~name:case (argument, body) in
        let op, st = operation op st in
        (st, defs @ [ def ], cases @ [ Line (op ^ ": " ^ case ^ ",") ]))
      (st, [], [])
      (Ast.OpNameMap.bindings ops)
  in
  let st, defs, closing =
    if identity_return ret then (st, defs, "})")
    else
      let r, st = allocate ctx st (name ^ "_return") in
      let st, def = unknown_function ctx st ~name:r ret in
      (st, defs @ [ def ], "}, " ^ r ^ ")")
  in
  (st, defs @ [ Bracket (name ^ " = tempore_Handler({", cases, closing) ])

(* The statements of a match. The subject is named unless the tests and
   bindings of the cases use it at most once; the last case is not tested,
   the match being exhaustive. *)
and match_stmts ctx st dest e cases =
  let st, defs, s = value ctx st e in
  match cases with
  | [] ->
      let st, flush, _ = settle ctx st [ s ] in
      let st, out = finish_value st dest (call "tempore_match_failure" []) in
      (st, defs @ flush @ out)
  | _ ->
      let subject = "\000" in
      (* each case with the names of its variables, its tests and bindings;
         the cases after the first that has no test are left out *)
      let prepare st cases =
        let n = List.length cases in
        let st, prepared =
          List.fold_left
            (fun (st, acc) (i, (p, c)) ->
              let scope = st.scope in
              let ctx', st' = bind_pattern_names ctx st p in
              let ts =
                if i = n - 1 then [] else List.rev (tests (Name subject) p [])
              in
              let bs = List.rev (bindings ctx' (Name subject) p []) in
              ({ st' with scope }, (ctx', st'.scope, ts, bs, c) :: acc))
            (st, [])
            (List.mapi (fun i c -> (i, c)) cases)
        in
        (st, List.rev prepared)
      in
      let cases =
        let _, prepared = prepare st cases in
        let rec upto = function
          | [] -> []
          | ((_, _, [], _, _), case) :: _ -> [ case ]
          | (_, case) :: rest -> case :: upto rest
        in
        upto (List.combine prepared cases)
      in
      let n = List.length cases in
      let uses =
        let _, prepared = prepare st cases in
        List.fold_left
          (fun acc (_, _, ts, bs, _) ->
            List.fold_left (fun acc t -> acc + count_name subject t) acc ts
            + List.fold_left
                (fun acc (_, b) -> acc + count_name subject b)
                acc bs)
          0 prepared
      in
      let st, flush, ss = settle ctx st [ s ] in
      let s = List.hd ss in
      let st, pre, s =
        match s with
        | Name _ | Atom _ -> (st, [], s)
        | _ when uses = 0 -> (st, (if pure s then [] else [ Line (print s) ]), s)
        | _ when uses = 1 -> (st, [], s)
        | _ ->
            let v, st = allocate ctx st "tmp" in
            (st, [ assignment (v, s) ], Name v)
      in
      let st, prepared = prepare st cases in
      let scope0 = st.scope in
      let st, branches, scope =
        List.fold_left
          (fun (st, branches, scope) (i, (ctx', case_scope, ts, bs, c)) ->
            let st = { st with scope = StringSet.union scope0 case_scope } in
            let last = i = n - 1 in
            let binds =
              List.map (fun (t, b) -> assignment (t, replace subject s b)) bs
            in
            let ctx' =
              {
                ctx' with
                depth =
                  (if last && binds = [] then ctx.depth else ctx.depth + 1);
              }
            in
            let st, body = branch ctx' st dest c in
            ( st,
              (List.map (replace subject s) ts, binds @ body) :: branches,
              StringSet.union scope st.scope ))
          (st, [], scope0)
          (List.mapi (fun i c -> (i, c)) prepared)
      in
      let st = { st with scope } in
      let branches = List.rev branches in
      let code =
        match branches with
        | [ (_, body) ] -> body
        | _ ->
            let tested, last =
              ( List.filteri (fun i _ -> i < n - 1) branches,
                List.nth branches (n - 1) )
            in
            [
              If
                ( List.map (fun (ts, body) -> (conjunction ts, body)) tested,
                  snd last );
            ]
      in
      (st, defs @ flush @ pre @ code)

(* The statements of the body [c] of a case or of a handled computation,
   compiled to a local function if it is nested [max_depth] blocks deep. *)
and branch ctx st dest c =
  if ctx.depth <= max_depth then stmts ctx st dest c
  else
    let name, st = allocate ctx st "branch" in
    let outer = st in
    let ctx', st = enter ctx st (Performers.free_in_computation c) in
    let st, body = stmts ctx' st Return c in
    let st = { (leave ~outer st) with closures = true } in
    let st, out = finish ctx st dest (Effect_expr (call name [])) in
    (st, Block (Printf.sprintf "def %s():" name, body) :: out)

(* The statements of [handle c with h]: [c] in a [with] block that installs
   the handler, its value given to the return case of the handler unless it
   is known to return its input. *)
and handle_stmts ctx st dest c h =
  let identity =
    match (strip_expression h).it with
    | Ast.Var x -> (
        match VariableMap.find_opt x ctx.env with
        | Some (Handler_value (_, identity)) -> identity
        | _ -> false)
    | Ast.Handler (ret, _) -> identity_return ret
    | _ -> false
  in
  let st, defs, he = value ctx st h in
  let st, flush, hs = settle ctx st [ he ] in
  let he = List.hd hs in
  let inner = { ctx with loop = false; depth = ctx.depth + 1 } in
  if identity then
    let st, body = branch inner st dest c in
    ( st,
      defs @ flush
      @ [ Block ("with tempore_handling(" ^ print he ^ "):", body) ] )
  else
    let st, pre, he =
      match he with
      | Name _ -> (st, [], he)
      | _ ->
          let v, st = allocate ctx st "handler" in
          (st, [ assignment (v, he) ], Name v)
    in
    let r, st = allocate ctx st "result" in
    let st, body =
      branch inner st (Assign (fun st e -> (st, [ assignment (r, e) ]))) c
    in
    let st, out =
      finish_value st dest (Call (Attribute (he, "ret"), [ Name r ]))
    in
    ( st,
      defs @ flush @ pre
      @ (Block ("with tempore_handling(" ^ print he ^ "):", body) :: out) )

(* The bounds of the running time of an operation as a runtime [Bounds]
   value, an infinite upper end as [None]. *)
let bounds ((lo, hi) : Grades.Rational.t Grades.Grade.bound * _) =
  let value_end = function
    | Grades.Grade.Closed q -> (fraction q, "True")
    | Grades.Grade.Open q -> (fraction q, "False")
    | Grades.Grade.Unbounded -> ("None", "False")
  in
  let lo, lo_closed = value_end lo and hi, hi_closed = value_end hi in
  Printf.sprintf "tempore_Bounds(%s, %s, %s, %s)" lo lo_closed hi hi_closed

(* Whether the bounds [b] constrain the running time: they are not [\[0, ∞)]. *)
let constraining = function
  | Grades.Grade.Closed q, Grades.Grade.Unbounded -> Grades.Rational.sign q <> 0
  | _ -> true

(* A top-level command compiled: its statements, the top-level definitions
   it defines and those it refers to, and whether it is a run or a default
   implementation, which is always kept. *)
type item = {
  code : stmt list;
  defines : VariableSet.t;
  refers : VariableSet.t;
  root : bool;
}

(* The emission of the commands: the items, the last first, the runs, each
   the name of its function and its default implementations, the last first,
   and the default implementations declared so far, by operation. *)
type commands = {
  items : item list;
  runs : (string * (string * string) list) list;
  defaults : string Ast.OpNameMap.t;
}

let command (ctx, st, acc) (cmd : _ Ast.command) =
  let st = { st with references = VariableSet.empty } in
  let item ?(root = false) ?(defines = VariableSet.empty) st code =
    { code; defines; refers = st.references; root }
  in
  match cmd.it with
  | Ast.TyDef _ | Ast.OpSig _ -> (ctx, st, acc)
  | Ast.TopLet (x, e) -> (
      let ctx = { ctx with globals = VariableSet.add x ctx.globals } in
      match
        ( inlined ~bound:(fun y -> VariableMap.mem y ctx.env) e,
          (strip_expression e).it )
      with
      | Some k, _ -> (bind ctx x (Known k), st, acc)
      | None, (Ast.Lambda _ | Ast.PureLambda _ | Ast.RecLambda _ | Ast.Handler _)
        ->
          let ctx, st, defs = definition ctx st x e in
          let ctx =
            match (strip_expression e).it with
            | Ast.RecLambda (f, _, _) ->
                { ctx with globals = VariableSet.add f ctx.globals }
            | _ -> ctx
          in
          ( ctx,
            st,
            {
              acc with
              items =
                item ~defines:(VariableSet.singleton x) st defs :: acc.items;
            } )
      | None, _ ->
          let st, defs, v = value ctx st e in
          let n, st = allocate ctx st (Names.variable x) in
          ( bind ctx x (Value (Name n)),
            st,
            {
              acc with
              items =
                item ~defines:(VariableSet.singleton x) st
                  (defs @ [ assignment (n, v) ])
                :: acc.items;
            } ))
  | Ast.OpDefault (op, abs) ->
      let name, st =
        allocate ctx st ("default_" ^ Names.symbol (Ast.OpName.string_of op))
      in
      let st, def = unknown_function ctx st ~name abs in
      let _, st = operation op st in
      ( ctx,
        st,
        {
          acc with
          items = item ~root:true st [ def ] :: acc.items;
          defaults = Ast.OpNameMap.add op name acc.defaults;
        } )
  | Ast.TopDo c ->
      let name, st =
        allocate ctx st (Printf.sprintf "run_%d" (List.length acc.runs + 1))
      in
      let outer = st in
      let ctx', st = enter ctx st (Performers.free_in_computation c) in
      let st, body = stmts ctx' st Return c in
      let st = leave ~outer st in
      let defaults =
        List.map
          (fun (op, name) -> (Names.operation op, name))
          (Ast.OpNameMap.bindings acc.defaults)
      in
      ( ctx,
        st,
        {
          acc with
          items =
            item ~root:true st [ Block (Printf.sprintf "def %s():" name, body) ]
            :: acc.items;
          runs = (name, defaults) :: acc.runs;
        } )

(* The items kept: the runs, the default implementations and the
   definitions they refer to, directly or through other definitions. *)
let kept items =
  snd
    (List.fold_left
       (fun (needed, kept) item ->
         if item.root || not (VariableSet.disjoint item.defines needed) then
           (VariableSet.union needed item.refers, item :: kept)
         else (needed, kept))
       (VariableSet.empty, []) items)

(* The statements of the items, a blank line around each definition. *)
let spaced code =
  let multiline = function Line _ | Blank -> false | _ -> true in
  let rec go acc = function
    | [] -> List.rev acc
    | s :: rest -> (
        match acc with
        | prev :: _ when multiline s || multiline prev ->
            go (s :: Blank :: acc) rest
        | _ -> go (s :: acc) rest)
  in
  go [] code

let compile ?(avoid = []) ~operations commands =
  let commands = Performers.reachable commands in
  let labels = Names.labels_of_commands commands in
  let ctx =
    {
      env = VariableMap.empty;
      globals = VariableSet.empty;
      top = true;
      loop = false;
      loop_params = [];
      depth = 0;
      avoid = StringSet.of_list (Names.protocol_names @ avoid);
    }
  in
  let st =
    {
      scope = StringSet.empty;
      next = 0;
      pending = [];
      flushed = IntMap.empty;
      operations = Ast.OpNameSet.empty;
      references = VariableSet.empty;
      closures = false;
      looped = false;
    }
  in
  let _, st, { items; runs; _ } =
    List.fold_left command
      (ctx, st, { items = []; runs = []; defaults = Ast.OpNameMap.empty })
      commands
  in
  let constructors =
    List.map
      (fun l ->
        Line
          (Printf.sprintf "%s = tempore_constructor(%s, %d)"
             (Names.constructor l)
             (python_string (Ast.label_string_of l))
             (Names.label_rank labels l)))
      (Names.label_list labels)
  in
  let declared op =
    List.exists
      (fun (op', _) -> Ast.OpName.string_of op' = Ast.OpName.string_of op)
      operations
  in
  let operations =
    List.map
      (fun (op, b) ->
        (op, Option.bind b (fun b -> if constraining b then Some b else None)))
      operations
    @ List.filter_map
        (fun op -> if declared op then None else Some (op, None))
        (Ast.OpNameSet.elements st.operations)
  in
  let operations =
    List.map
      (fun (op, b) ->
        let name = python_string (Ast.OpName.string_of op) in
        Line
          (Printf.sprintf "%s = tempore_Operation(%s)" (Names.operation op)
             (Option.fold ~none:name ~some:(fun b -> name ^ ", " ^ bounds b) b)))
      operations
  in
  let run (name, defaults) =
    match defaults with
    | [] -> Line (Printf.sprintf "tempore_Run(%s, {})," name)
    | _ ->
        Bracket
          ( Printf.sprintf "tempore_Run(%s, {" name,
            List.map (fun (op, d) -> Line (op ^ ": " ^ d ^ ",")) defaults,
            "})," )
  in
  render
    (constructors @ operations
    @ (Blank :: spaced (List.concat_map (fun item -> item.code) (kept items)))
    @ [ Blank; Bracket ("tempore_RUNS = (", List.rev_map run runs, ")") ])

let plain_program ~operations commands =
  String.concat "\n"
    [
      runtime;
      "# The compiled program.";
      "";
      compile ~operations commands;
      "";
      "if __name__ == \"__main__\":";
      "    tempore_run_plain(tempore_RUNS)";
      "";
    ]

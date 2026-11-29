module Ast = Language.Ast
module VariableSet = Ast.VariableSet

let rec pattern_variables (p : _ Ast.pattern) =
  match p.it with
  | Ast.PVar x -> VariableSet.singleton x
  | Ast.PAs (p, x) -> VariableSet.add x (pattern_variables p)
  | Ast.PAnnotated (p, _) | Ast.PVariant (_, Some p) | Ast.PSucc (p, _) ->
      pattern_variables p
  | Ast.PTuple ps ->
      List.fold_left
        (fun xs p -> VariableSet.union xs (pattern_variables p))
        VariableSet.empty ps
  | Ast.PVariant (_, None) | Ast.PConst _ | Ast.PNonbinding -> VariableSet.empty

let unions f xs =
  List.fold_left (fun acc x -> VariableSet.union acc (f x)) VariableSet.empty xs

let rec free_in_expression (e : _ Ast.expression) =
  match e.it with
  | Ast.Var x -> VariableSet.singleton x
  | Ast.Const _ -> VariableSet.empty
  | Ast.Annotated (e, _) -> free_in_expression e
  | Ast.Tuple es -> unions free_in_expression es
  | Ast.Variant (_, e) ->
      Option.fold ~none:VariableSet.empty ~some:free_in_expression e
  | Ast.Lambda abs | Ast.PureLambda abs -> free_in_abstraction abs
  | Ast.RecLambda (f, _, abs) -> VariableSet.remove f (free_in_abstraction abs)
  | Ast.Handler (ret, ops) ->
      Ast.OpNameMap.fold
        (fun _ abs acc -> VariableSet.union acc (free_in_abstraction abs))
        ops (free_in_abstraction ret)

and free_in_computation (c : _ Ast.computation) =
  match c.it with
  | Ast.Return e -> free_in_expression e
  | Ast.Do (c, abs) ->
      VariableSet.union (free_in_computation c) (free_in_abstraction abs)
  | Ast.Match (e, cases) ->
      VariableSet.union (free_in_expression e)
        (unions free_in_abstraction cases)
  | Ast.Apply (e1, e2) ->
      VariableSet.union (free_in_expression e1) (free_in_expression e2)
  | Ast.Delay (_, c) -> free_in_computation c
  | Ast.Box (_, e, abs) | Ast.Unbox (e, abs) | Ast.Perform (_, e, abs) ->
      VariableSet.union (free_in_expression e) (free_in_abstraction abs)
  | Ast.Handle (c, e) ->
      VariableSet.union (free_in_computation c) (free_in_expression e)

and free_in_abstraction (p, c) =
  VariableSet.diff (free_in_computation c) (pattern_variables p)

(* The commands kept, walking [commands] from the last: every command but a
   top-level definition is kept, a definition only if a command kept after it
   uses it. Each kept command adds the variables it uses to [needed]. *)
let reachable commands =
  let keep (cmd : _ Ast.command) (needed, kept) =
    match cmd.it with
    | Ast.TopLet (x, e) when VariableSet.mem x needed ->
        (VariableSet.union needed (free_in_expression e), cmd :: kept)
    | Ast.TopLet _ -> (needed, kept)
    | Ast.TopDo c ->
        (VariableSet.union needed (free_in_computation c), cmd :: kept)
    | Ast.OpDefault (_, abs) ->
        (VariableSet.union needed (free_in_abstraction abs), cmd :: kept)
    | Ast.TyDef _ | Ast.OpSig _ -> (needed, cmd :: kept)
  in
  snd (List.fold_right keep commands (VariableSet.empty, []))

module OperationSet = Set.Make (String)

(* The operations a term performs and those its handlers have a case for. *)
type usage = { performed : OperationSet.t; handled : OperationSet.t }

let no_usage = { performed = OperationSet.empty; handled = OperationSet.empty }

let union u u' =
  {
    performed = OperationSet.union u.performed u'.performed;
    handled = OperationSet.union u.handled u'.handled;
  }

let usages f xs = List.fold_left (fun acc x -> union acc (f x)) no_usage xs

let rec expression_usage (e : _ Ast.expression) =
  match e.it with
  | Ast.Var _ | Ast.Const _ -> no_usage
  | Ast.Annotated (e, _) -> expression_usage e
  | Ast.Tuple es -> usages expression_usage es
  | Ast.Variant (_, e) -> Option.fold ~none:no_usage ~some:expression_usage e
  | Ast.Lambda abs | Ast.PureLambda abs | Ast.RecLambda (_, _, abs) ->
      abstraction_usage abs
  | Ast.Handler (ret, ops) ->
      Ast.OpNameMap.fold
        (fun op abs acc ->
          union
            {
              acc with
              handled = OperationSet.add (Ast.OpName.string_of op) acc.handled;
            }
            (abstraction_usage abs))
        ops (abstraction_usage ret)

and computation_usage (c : _ Ast.computation) =
  match c.it with
  | Ast.Return e -> expression_usage e
  | Ast.Do (c, abs) -> union (computation_usage c) (abstraction_usage abs)
  | Ast.Match (e, cases) ->
      union (expression_usage e) (usages abstraction_usage cases)
  | Ast.Apply (e1, e2) -> union (expression_usage e1) (expression_usage e2)
  | Ast.Delay (_, c) -> computation_usage c
  | Ast.Box (_, e, abs) | Ast.Unbox (e, abs) ->
      union (expression_usage e) (abstraction_usage abs)
  | Ast.Perform (op, e, abs) ->
      let u = union (expression_usage e) (abstraction_usage abs) in
      {
        u with
        performed = OperationSet.add (Ast.OpName.string_of op) u.performed;
      }
  | Ast.Handle (c, e) -> union (computation_usage c) (expression_usage e)

and abstraction_usage (_, c) = computation_usage c

type target = Interpreter | Device of (string -> bool)
type performer = Binding | Default | Handler | Nobody

type operation = {
  name : string;
  performer : performer;
  handled : bool;
  default : bool;
}

type run = { number : int; at : Utils.Location.t; operations : operation list }

let performer target ~handled ~default op =
  match target with
  | Device bound when bound op -> Binding
  | Interpreter when default -> Default
  | Device _ | Interpreter -> if handled then Handler else Nobody

(* The usage of a term of usage [own] and free variables [free], with that of
   the top-level definitions among [free], by [definitions]. *)
let closed definitions own free =
  VariableSet.fold
    (fun x acc ->
      match Ast.VariableMap.find_opt x definitions with
      | Some u -> union acc u
      | None -> acc)
    free own

(* The usage [u] with that of the default implementations in [defaults] of the
   operations it performs and no handler of it has a case for, up to a fixed
   point. The default implementation of an operation that a handler has a case
   for runs only if a call escapes every such handler, which the analysis does
   not decide; the operations it performs are left out. *)
let rec with_defaults defaults (u : usage) =
  let u' =
    OperationSet.fold
      (fun op acc ->
        match List.assoc_opt op defaults with
        | Some d when not (OperationSet.mem op u.handled) -> union acc d
        | Some _ | None -> acc)
      u.performed u
  in
  if OperationSet.equal u'.performed u.performed then u'
  else with_defaults defaults u'

(* Walking [commands] in order: the usages of the top-level definitions, with
   those of the definitions they use, and of the default implementations
   declared so far, the last first. *)
let runs target commands =
  let step (definitions, defaults, runs) (cmd : _ Ast.command) =
    match cmd.it with
    | Ast.TopLet (x, e) ->
        let u =
          closed definitions (expression_usage e) (free_in_expression e)
        in
        (Ast.VariableMap.add x u definitions, defaults, runs)
    | Ast.OpDefault (op, abs) ->
        let u =
          closed definitions (abstraction_usage abs) (free_in_abstraction abs)
        in
        (definitions, (Ast.OpName.string_of op, u) :: defaults, runs)
    | Ast.TopDo c ->
        let u =
          closed definitions (computation_usage c) (free_in_computation c)
        in
        let u =
          match target with
          | Interpreter -> with_defaults defaults u
          | Device _ -> u
        in
        let operation name =
          let handled = OperationSet.mem name u.handled
          and default = List.mem_assoc name defaults in
          {
            name;
            performer = performer target ~handled ~default name;
            handled;
            default;
          }
        in
        let run =
          {
            number = List.length runs + 1;
            at = cmd.at;
            operations = List.map operation (OperationSet.elements u.performed);
          }
        in
        (definitions, defaults, run :: runs)
    | Ast.TyDef _ | Ast.OpSig _ -> (definitions, defaults, runs)
  in
  let _, _, runs =
    List.fold_left step (Ast.VariableMap.empty, [], []) commands
  in
  List.rev runs

(* Messages. *)

let describe ~device op =
  match (op.performer, op.handled) with
  | Binding, false -> "performed by its binding function"
  | Default, false -> "performed by its default implementation"
  | Binding, true ->
      "performed by a handler of the run's code, otherwise by its binding \
       function"
  | Default, true ->
      "performed by a handler of the run's code, otherwise by its default \
       implementation"
  | Handler, _ ->
      "performed by a handler of the run's code only, the run failing at a \
       call outside every such handler"
  | Nobody, _ when not device ->
      "no handler or default implementation, the run stopping at a call of it \
       outside every handler"
  | Nobody, _ when op.default ->
      "no handler or binding function, and a default implementation that is \
       not run on the device"
  | Nobody, _ -> "no handler or binding function"

let print_runs ~device runs ppf =
  List.iter
    (fun run ->
      Format.fprintf ppf "Run %d:@." run.number;
      match run.operations with
      | [] -> Format.fprintf ppf "  no operations@."
      | operations ->
          List.iter
            (fun op ->
              Format.fprintf ppf "  %s: %s@." op.name (describe ~device op))
            operations)
    runs

let default_only =
  "it has a default implementation only, which performs it in the interpreter \
   and not on the device"

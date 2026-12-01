module Ast = Language.Ast
module Error = Utils.Error

let rec strip_expression (e : _ Ast.expression) =
  match e.it with Ast.Annotated (e, _) -> strip_expression e | _ -> e

let rec strip_pattern (p : _ Ast.pattern) =
  match p.it with Ast.PAnnotated (p, _) -> strip_pattern p | _ -> p

(* The continuation of a case is denoted by the variables of [ks]: the
   variable of the case and those it is unboxed to. An occurrence of one of
   them is reported with whether it is the subject of an [unbox], that is, a
   resumption. *)

let rec expression_occurrence ks (e : _ Ast.expression) =
  match e.it with
  | Ast.Var x -> if Ast.VariableSet.mem x ks then Some (e.at, false) else None
  | Ast.Const _ -> None
  | Ast.Annotated (e, _) -> expression_occurrence ks e
  | Ast.Tuple es -> List.find_map (expression_occurrence ks) es
  | Ast.Variant (_, arg) -> Option.bind arg (expression_occurrence ks)
  | Ast.Lambda (_, c) | Ast.PureLambda (_, c) | Ast.RecLambda (_, _, (_, c)) ->
      computation_occurrence ks c
  | Ast.Handler ((_, c), cases) ->
      List.find_map
        (computation_occurrence ks)
        (c :: List.map (fun (_, (_, c)) -> c) (Ast.OpNameMap.bindings cases))

and computation_occurrence ks (c : _ Ast.computation) =
  let first f g = match f () with Some _ as o -> o | None -> g () in
  match c.it with
  | Ast.Return e -> expression_occurrence ks e
  | Ast.Do (c1, (_, c2)) ->
      first
        (fun () -> computation_occurrence ks c1)
        (fun () -> computation_occurrence ks c2)
  | Ast.Match (e, cases) ->
      first
        (fun () -> expression_occurrence ks e)
        (fun () ->
          List.find_map (fun (_, c) -> computation_occurrence ks c) cases)
  | Ast.Apply (e1, e2) ->
      first
        (fun () -> expression_occurrence ks e1)
        (fun () -> expression_occurrence ks e2)
  | Ast.Delay (_, c) -> computation_occurrence ks c
  | Ast.Box (_, e, (_, c)) | Ast.Perform (_, e, (_, c)) ->
      first
        (fun () -> expression_occurrence ks e)
        (fun () -> computation_occurrence ks c)
  | Ast.Unbox (e, (_, c)) ->
      first
        (fun () ->
          match expression_occurrence ks e with
          | Some (at, _) -> Some (at, true)
          | None -> None)
        (fun () -> computation_occurrence ks c)
  | Ast.Handle (c, e) ->
      first
        (fun () -> computation_occurrence ks c)
        (fun () -> expression_occurrence ks e)

let rec bound_variable (p : _ Ast.pattern) =
  match p.it with
  | Ast.PVar x -> Some x
  | Ast.PAnnotated (p, _) -> bound_variable p
  | _ -> None

let case_patterns (p : _ Ast.pattern) =
  match (strip_pattern p).it with
  | Ast.PTuple [ argument; continuation ] -> Some (argument, continuation)
  | _ -> None

let continuation_variable (k : _ Ast.pattern) =
  match (strip_pattern k).it with
  | Ast.PVar x -> Some (Some x)
  | Ast.PNonbinding -> Some None
  | _ -> None

let continuation_set k =
  Option.fold ~none:Ast.VariableSet.empty ~some:Ast.VariableSet.singleton k

type not_resuming = Resumed_outside_tail | Used_otherwise | Not_resumed

type failure = {
  at : Utils.Location.t;
  op : Ast.operation;
  k : Ast.variable option;
  reason : not_resuming;
}

exception Not_tail_resumptive of failure

let not_resuming_text ~case ~k reason =
  let continuation = Option.fold ~none:"" ~some:Ast.Variable.string_of k in
  match (reason, k) with
  | Resumed_outside_tail, _ ->
      Printf.sprintf
        "the continuation `%s` of %s is resumed outside tail position"
        continuation case
  | Used_otherwise, _ ->
      Printf.sprintf
        "the continuation `%s` of %s is used other than by its resumption in \
         tail position"
        continuation case
  | Not_resumed, Some _ ->
      Printf.sprintf "%s ends here without resuming its continuation `%s`" case
        continuation
  | Not_resumed, None ->
      Printf.sprintf "%s ends here without resuming its continuation" case

let rec resumed ~op ~k ks (c : _ Ast.computation) =
  let located it = Ast.located c.at it in
  let absent occurrence =
    Option.iter
      (fun (at, resumption) ->
        raise
          (Not_tail_resumptive
             {
               at;
               op;
               k;
               reason =
                 (if resumption then Resumed_outside_tail else Used_otherwise);
             }))
      occurrence
  in
  let ends () =
    absent (computation_occurrence ks c);
    raise (Not_tail_resumptive { at = c.at; op; k; reason = Not_resumed })
  in
  let is_continuation e =
    match (strip_expression e).it with
    | Ast.Var x -> Ast.VariableSet.mem x ks
    | _ -> false
  in
  let continue_with c = resumed ~op ~k ks c in
  match c.it with
  | Ast.Apply (e1, e2) when is_continuation e1 ->
      absent (expression_occurrence ks e2);
      located (Ast.Return e2)
  | Ast.Apply (e1, e2) -> (
      match (strip_expression e1).it with
      | Ast.Lambda abs | Ast.PureLambda abs ->
          continue_with (located (Ast.Do (located (Ast.Return e2), abs)))
      | _ -> ends ())
  | Ast.Unbox (e, (p, c')) when is_continuation e ->
      let ks =
        Option.fold ~none:ks
          ~some:(fun z -> Ast.VariableSet.add z ks)
          (bound_variable p)
      in
      resumed ~op ~k ks c'
  | Ast.Do ({ it = Ast.Do (c0, (p0, c1)); at }, abs) ->
      continue_with
        (located (Ast.Do (c0, (p0, Ast.located at (Ast.Do (c1, abs))))))
  | Ast.Do (c1, (p, { it = Ast.Return e; _ }))
    when match (bound_variable p, (strip_expression e).it) with
         | Some x, Ast.Var y -> Ast.Variable.equal x y
         | _ -> false ->
      continue_with c1
  | Ast.Do (c1, (p, c2)) ->
      absent (computation_occurrence ks c1);
      located (Ast.Do (c1, (p, continue_with c2)))
  | Ast.Match (e, cases) ->
      absent (expression_occurrence ks e);
      located
        (Ast.Match (e, List.map (fun (p, c) -> (p, continue_with c)) cases))
  | Ast.Delay (q, c') -> located (Ast.Delay (q, continue_with c'))
  | Ast.Box (rho, e, (p, c')) ->
      absent (expression_occurrence ks e);
      located (Ast.Box (rho, e, (p, continue_with c')))
  | Ast.Unbox (e, (p, c')) ->
      absent (expression_occurrence ks e);
      located (Ast.Unbox (e, (p, continue_with c')))
  | Ast.Perform (op', e, (p, c')) ->
      absent (expression_occurrence ks e);
      located (Ast.Perform (op', e, (p, continue_with c')))
  | Ast.Return _ | Ast.Handle _ -> ends ()

let reject { at; op; k; reason } =
  Error.compilation ~loc:at
    "%s, so the handler cannot be compiled to direct calls"
    (String.capitalize_ascii
       (not_resuming_text
          ~case:(Printf.sprintf "the case of `%s`" (Ast.OpName.string_of op))
          ~k reason))

let first_not_tail_resumptive cases =
  List.find_map
    (fun (op, (p, body)) ->
      match
        Option.bind (case_patterns p) (fun (_, k) -> continuation_variable k)
      with
      | Some k -> (
          match resumed ~op ~k (continuation_set k) body with
          | _ -> None
          | exception Not_tail_resumptive failure -> Some failure)
      | None -> None)
    (Ast.OpNameMap.bindings cases)

type handler_name = Top_level | Let_bound of Ast.variable | Anonymous

let rec expression_handlers ?(name = Anonymous) acc (e : _ Ast.expression) =
  match e.it with
  | Ast.Var _ | Ast.Const _ -> acc
  | Ast.Annotated (e, _) -> expression_handlers ~name acc e
  | Ast.Tuple es -> List.fold_left (expression_handlers ?name:None) acc es
  | Ast.Variant (_, arg) ->
      Option.fold ~none:acc ~some:(expression_handlers acc) arg
  | Ast.Lambda (_, c) | Ast.PureLambda (_, c) -> (
      match c.it with
      | Ast.Return e -> expression_handlers ~name acc e
      | _ -> computation_handlers acc c)
  | Ast.RecLambda (_, _, (_, c)) -> computation_handlers acc c
  | Ast.Handler ((_, c), cases) ->
      List.fold_left computation_handlers ((name, cases) :: acc)
        (c :: List.map (fun (_, (_, c)) -> c) (Ast.OpNameMap.bindings cases))

and computation_handlers acc (c : _ Ast.computation) =
  match c.it with
  | Ast.Return e -> expression_handlers acc e
  | Ast.Do ({ it = Ast.Return e; _ }, (p, c2)) ->
      let name =
        match ((strip_expression e).it, bound_variable p) with
        | Ast.Handler _, Some x -> Let_bound x
        | _ -> Anonymous
      in
      computation_handlers (expression_handlers ~name acc e) c2
  | Ast.Do (c1, (_, c2)) ->
      computation_handlers (computation_handlers acc c1) c2
  | Ast.Match (e, cases) ->
      List.fold_left
        (fun acc (_, c) -> computation_handlers acc c)
        (expression_handlers acc e)
        cases
  | Ast.Apply (e1, e2) -> expression_handlers (expression_handlers acc e1) e2
  | Ast.Delay (_, c) -> computation_handlers acc c
  | Ast.Box (_, e, (_, c)) | Ast.Unbox (e, (_, c)) | Ast.Perform (_, e, (_, c))
    ->
      computation_handlers (expression_handlers acc e) c
  | Ast.Handle (c, e) -> expression_handlers (computation_handlers acc c) e

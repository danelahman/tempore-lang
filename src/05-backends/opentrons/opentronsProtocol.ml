module Ast = Language.Ast
module Names = OpentronsNames

type robot = Flex

type options = {
  robot : robot;
  api_level : string;
  time_unit : Grades.Rational.t;
  monitor : Utils.Monitor.t;
  name : string;
  source : string;
}

let default_api_level = function Flex -> "2.30"
let robot_type = function Flex -> "Flex"
let reserved_prefixes = [ "tempore_"; "_tempore_" ]
let protocol_names = [ "metadata"; "requirements"; "run" ]

(* Identifiers. *)

(* The identifier at the start of [s], if any, and the rest of [s]. *)
let identifier s =
  let n = String.length s in
  let rec stop i =
    if i < n && Names.is_identifier_char s.[i] then stop (i + 1) else i
  in
  if n > 0 && Names.is_identifier_start s.[0] then
    let i = stop 1 in
    Some (String.sub s 0 i, String.sub s i (n - i))
  else None

let words s = List.filter (( <> ) "") (String.split_on_char ' ' s)

(* The names [targets], a comma-separated list of identifiers, binds; [None]
   if it is not one. *)
let target_names targets =
  let names =
    List.map
      (fun t ->
        match identifier (String.trim t) with
        | Some (x, "") -> Some x
        | _ -> None)
      (String.split_on_char ',' targets)
  in
  if List.for_all Option.is_some names then Some (List.filter_map Fun.id names)
  else None

(* The names an import clause [a.b as c, d] binds: the alias, or else the
   first component of the module path. *)
let import_names clause =
  List.filter_map
    (fun item ->
      match words (String.trim item) with
      | [ _; "as"; alias ] when identifier alias <> None -> Some alias
      | [ path ] -> (
          match identifier path with Some (x, _) -> Some x | None -> None)
      | _ -> None)
    (String.split_on_char ',' clause)

(* [after ~marker s] is the part of [s] after the first occurrence of
   [marker], if any. *)
let after ~marker s =
  let n = String.length s and m = String.length marker in
  let rec find i =
    if i + m > n then None
    else if String.sub s i m = marker then
      Some (String.sub s (i + m) (n - i - m))
    else find (i + 1)
  in
  find 0

(* The names the line [line] binds at the top level of a module, if it starts
   at column 0 with one of the forms the check recognises: a definition by
   [def], [async def] or [class], an import, or an assignment to names. *)
let line_names line =
  let first_identifier s =
    match identifier s with Some (x, _) -> [ x ] | None -> []
  in
  let indented = line = "" || line.[0] = ' ' || line.[0] = '\t' in
  match words line with
  | _ when indented -> []
  | ("def" | "class") :: name :: _ | "async" :: "def" :: name :: _ ->
      first_identifier name
  | "import" :: _ -> import_names (String.sub line 6 (String.length line - 6))
  | "from" :: _ -> (
      match after ~marker:" import " line with
      | Some clause ->
          let clause =
            String.map (fun c -> if c = '(' || c = ')' then ' ' else c) clause
          in
          if String.trim clause = "*" then [] else import_names clause
      | None -> [])
  | _ -> (
      let targets =
        match String.index_opt line '=' with
        | Some i when i + 1 >= String.length line || line.[i + 1] <> '=' ->
            Some (String.sub line 0 i)
        | _ -> None
      in
      match targets with
      | Some targets -> (
          let targets =
            match String.index_opt targets ':' with
            | Some j -> String.sub targets 0 j
            | None -> targets
          in
          match target_names targets with Some names -> names | None -> [])
      | None -> [])

(* [top_level_names source] is the names the lines of the Python [source]
   define at the top level, each with its line number. *)
let top_level_names source =
  List.concat
    (List.mapi
       (fun i line -> List.map (fun x -> (x, i + 1)) (line_names line))
       (String.split_on_char '\n' source))

(* [code_identifiers source] is the identifiers of the Python [source] outside
   its comments and string literals, each with its line number, in order. *)
let code_identifiers source =
  let n = String.length source in
  let at i s =
    i + String.length s <= n && String.sub source i (String.length s) = s
  in
  let rec stop i =
    if i < n && Names.is_identifier_char source.[i] then stop (i + 1) else i
  in
  let rec code i line acc =
    if i >= n then List.rev acc
    else
      match source.[i] with
      | '\n' -> code (i + 1) (line + 1) acc
      | '#' -> comment i line acc
      | ('"' | '\'') as q ->
          let triple = String.make 3 q in
          let quote = if at i triple then triple else String.make 1 q in
          literal (i + String.length quote) line quote acc
      | c when Names.is_identifier_start c ->
          let j = stop i in
          code j line ((String.sub source i (j - i), line) :: acc)
      | c when Names.is_identifier_char c -> code (stop i) line acc
      | _ -> code (i + 1) line acc
  and comment i line acc =
    if i >= n then List.rev acc
    else if source.[i] = '\n' then code i line acc
    else comment (i + 1) line acc
  and literal i line quote acc =
    if i >= n then List.rev acc
    else if at i quote then code (i + String.length quote) line acc
    else
      let width = if source.[i] = '\\' && i + 1 < n then 2 else 1 in
      let lines =
        if String.contains (String.sub source i width) '\n' then 1 else 0
      in
      literal (i + width) (line + lines) quote acc
  in
  code 0 1 []

(* The prefixes of the identifiers of the declarations of the compiled
   program, each with the kind of the declarations. *)
let declaration_prefixes =
  [ ("tempore_con_", "constructor"); ("tempore_op_", "operation") ]

(* The checks of the binding file. *)

let binding_errors ~compiled ~binding_name binding =
  let defined = top_level_names binding in
  let compiled_names = List.map fst (top_level_names compiled) in
  let undeclared =
    List.fold_left
      (fun acc (x, line) ->
        match
          List.find_opt
            (fun (prefix, _) -> String.starts_with ~prefix x)
            declaration_prefixes
        with
        | Some (_, kind)
          when (not (List.mem x compiled_names))
               && not (List.exists (fun (x', _, _) -> x' = x) acc) ->
            (x, line, kind) :: acc
        | _ -> acc)
      [] (code_identifiers binding)
  in
  let undeclared_error (x, line, kind) =
    Printf.sprintf "%s, line %d: the name `%s` names no %s of the program"
      binding_name line x kind
  in
  let check (x, line) =
    if
      List.exists (fun prefix -> String.starts_with ~prefix x) reserved_prefixes
    then
      Some
        (Printf.sprintf
           "%s, line %d: the name `%s` begins with `tempore_` or `_tempore_`, \
            which are reserved for the runtime and the compiled program"
           binding_name line x)
    else if List.mem x protocol_names then
      Some
        (Printf.sprintf "%s, line %d: the name `%s` is defined by the protocol"
           binding_name line x)
    else None
  in
  List.filter_map check defined
  @ List.rev_map undeclared_error undeclared
  @
  if List.mem_assoc "setup" defined then []
  else [ Printf.sprintf "%s: no function `setup` is defined" binding_name ]

(* The checks of the operations of the runs. *)

(* The errors and the warnings about the operations of the runs of
   [commands] on the device, in the order of the runs and of the operations'
   names ({!Performers.runs}): an operation without a binding function that
   no handler in the run's code has a case for is an error, and one that such
   a handler has a case for a warning if it is atomic and neither if it is
   [compound]. *)
let operation_diagnostics ~bound ~compound ~binding_name commands =
  let diagnostic (run : Performers.run) (op : Performers.operation) =
    match op.performer with
    | Performers.Binding | Performers.Default -> None
    | Performers.Handler when compound op.name -> None
    | Performers.Handler ->
        Some
          (Either.Right
             (Printf.sprintf
                "Operation `%s`, which run %d may perform, has no binding \
                 function in %s%s; a handler in the run's code has a case for \
                 it, so the run fails only if it performs it outside every \
                 such handler"
                op.name run.number binding_name
                (if op.default then
                   ", and its default implementation is not run on the device"
                 else "")))
    | Performers.Nobody when compound op.name ->
        Some
          (Either.Left
             (Printf.sprintf
                "Operation `%s`, which run %d may perform, is compound, and no \
                 handler in the run's code has a case for it"
                op.name run.number))
    | Performers.Nobody ->
        Some
          (Either.Left
             (Printf.sprintf
                "Operation `%s`, which run %d may perform outside every \
                 handler, has no binding function in %s%s"
                op.name run.number binding_name
                (if op.default then ": " ^ Performers.default_only else "")))
  in
  Performers.runs (Performers.Device bound) commands
  |> List.concat_map (fun (run : Performers.run) ->
      List.filter_map (diagnostic run) run.operations)
  |> List.partition_map Fun.id

(* The protocol. *)

let python_string = OpentronsEmit.python_string
let dictionary = OpentronsEmit.dictionary

(* The Python expression of the monitor policy [m]. *)
let monitor m =
  "tempore_Monitor." ^ String.uppercase_ascii (Utils.Monitor.name m)

(* Whether the binding file [binding] defines the binding function of the
   operation of a name, one of [operations]. *)
let bound_by ~operations binding =
  let defined = List.map fst (top_level_names binding) in
  let declared = List.map (fun (op, _) -> Ast.OpName.string_of op) operations in
  fun op -> List.mem op declared && List.mem op defined

let performers ~operations ~binding commands =
  Performers.runs
    (Performers.Device (bound_by ~operations binding))
    (Performers.reachable commands)

let protocol options ~operations ~compound ~binding_name ~binding commands =
  let avoid =
    List.map fst (top_level_names binding)
    @ List.map fst (code_identifiers binding)
  in
  let compiled = OpentronsEmit.compile ~avoid ~operations commands in
  let bound = bound_by ~operations binding
  and compound op =
    List.exists (fun op' -> Ast.OpName.string_of op' = op) compound
  in
  let errors, warnings =
    operation_diagnostics ~bound ~compound ~binding_name
      (Performers.reachable commands)
  in
  match binding_errors ~compiled ~binding_name binding @ errors with
  | _ :: _ as errors -> Error errors
  | [] ->
      let bindings =
        List.map fst operations
        |> List.filter (fun op -> bound (Ast.OpName.string_of op))
        |> List.sort_uniq (fun op op' ->
            String.compare (Ast.OpName.string_of op) (Ast.OpName.string_of op'))
        |> List.map (fun op -> (Names.operation op, Ast.OpName.string_of op))
      in
      let metadata =
        dictionary
          [
            ("protocolName", python_string options.name);
            ( "description",
              python_string ("Compiled by Tempore from " ^ options.source) );
          ]
      and requirements =
        dictionary
          [
            ("robotType", python_string (robot_type options.robot));
            ("apiLevel", python_string options.api_level);
          ]
      in
      let source =
        String.concat "\n"
          [
            "# An Opentrons protocol compiled by Tempore from " ^ options.source
            ^ ".";
            "";
            "metadata = " ^ metadata;
            "requirements = " ^ requirements;
            "";
            OpentronsEmit.runtime;
            "# The binding file " ^ binding_name ^ ".";
            "";
            binding;
            "# The compiled program.";
            "";
            compiled;
            "";
            "def run(protocol):";
            "    tempore_run_protocol(";
            "        protocol,";
            "        tempore_RUNS,";
            "        setup,";
            (match bindings with
            | [] -> "        {},"
            | _ ->
                String.concat "\n"
                  ("        {"
                   :: List.map
                        (fun (op, f) ->
                          Printf.sprintf "            %s: %s," op f)
                        bindings
                  @ [ "        }," ]));
            "        time_unit="
            ^ OpentronsEmit.fraction options.time_unit
            ^ ",";
            "        monitor=" ^ monitor options.monitor ^ ",";
            "    )";
            "";
            "";
            "if __name__ == \"__main__\":";
            "    tempore_run_plain(tempore_RUNS)";
            "";
          ]
      in
      Ok (source, warnings)

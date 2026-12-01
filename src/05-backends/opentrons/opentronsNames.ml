module Ast = Language.Ast
module LabelMap = Map.Make (Ast.Label)
module StringSet = Set.Make (String)

let is_identifier_start = function
  | 'a' .. 'z' | 'A' .. 'Z' | '_' -> true
  | _ -> false

let is_identifier_char = function
  | '0' .. '9' -> true
  | c -> is_identifier_start c

let keywords =
  [
    "False";
    "None";
    "True";
    "and";
    "as";
    "assert";
    "async";
    "await";
    "break";
    "class";
    "continue";
    "def";
    "del";
    "elif";
    "else";
    "except";
    "finally";
    "for";
    "from";
    "global";
    "if";
    "import";
    "in";
    "is";
    "lambda";
    "nonlocal";
    "not";
    "or";
    "pass";
    "raise";
    "return";
    "try";
    "while";
    "with";
    "yield";
  ]

(* The names of the builtins of Python 3.10 to 3.13 that begin with a
   lowercase letter or with two underscores, and the names Python binds in
   every module. *)
let builtins =
  [
    "__build_class__";
    "__builtins__";
    "__debug__";
    "__doc__";
    "__file__";
    "__import__";
    "__loader__";
    "__name__";
    "__package__";
    "__spec__";
    "__annotations__";
    "__cached__";
    "__dict__";
    "abs";
    "aiter";
    "all";
    "anext";
    "any";
    "ascii";
    "bin";
    "bool";
    "breakpoint";
    "bytearray";
    "bytes";
    "callable";
    "chr";
    "classmethod";
    "compile";
    "complex";
    "copyright";
    "credits";
    "delattr";
    "dict";
    "dir";
    "divmod";
    "enumerate";
    "eval";
    "exec";
    "exit";
    "filter";
    "float";
    "format";
    "frozenset";
    "getattr";
    "globals";
    "hasattr";
    "hash";
    "help";
    "hex";
    "id";
    "input";
    "int";
    "isinstance";
    "issubclass";
    "iter";
    "len";
    "license";
    "list";
    "locals";
    "map";
    "max";
    "memoryview";
    "min";
    "next";
    "object";
    "oct";
    "open";
    "ord";
    "pow";
    "print";
    "property";
    "quit";
    "range";
    "repr";
    "reversed";
    "round";
    "set";
    "setattr";
    "slice";
    "sorted";
    "staticmethod";
    "str";
    "sum";
    "super";
    "tuple";
    "type";
    "vars";
    "zip";
  ]

let reserved_words = StringSet.of_list (keywords @ builtins)

let is_reserved name =
  StringSet.mem name reserved_words
  || String.starts_with ~prefix:"tempore_" name
  || String.starts_with ~prefix:"_tempore_" name

let protocol_names = [ "metadata"; "requirements"; "run"; "setup" ]

(* The escape of the Unicode scalar value [u] in a name: an ASCII letter,
   digit or underscore is kept, a prime is [_p], and any other character is
   [_u] followed by its code point in hexadecimal. *)
let escape u =
  let code = Uchar.to_int u in
  if code < 128 && is_identifier_char (Char.chr code) then
    String.make 1 (Char.chr code)
  else if code = Char.code '\'' then "_p"
  else Printf.sprintf "_u%x" code

let escaped_name name =
  let rec escaped i acc =
    if i >= String.length name then String.concat "" (List.rev acc)
    else
      let d = String.get_utf_8_uchar name i in
      escaped
        (i + Uchar.utf_decode_length d)
        (escape (Uchar.utf_decode_uchar d) :: acc)
  in
  escaped 0 []

(* The word of a character of an operator. *)
let operator_word = function
  | '+' -> Some "plus"
  | '-' -> Some "minus"
  | '*' -> Some "star"
  | '/' -> Some "slash"
  | '=' -> Some "equal"
  | '<' -> Some "less"
  | '>' -> Some "greater"
  | '@' -> Some "at"
  | '|' -> Some "bar"
  | '&' -> Some "amp"
  | '~' -> Some "tilde"
  | '!' -> Some "bang"
  | '.' -> Some "dot"
  | '^' -> Some "caret"
  | '%' -> Some "percent"
  | '$' -> Some "dollar"
  | ':' -> Some "colon"
  | '?' -> Some "question"
  | _ -> None

let is_operator name =
  name <> "" && String.for_all (fun c -> operator_word c <> None) name

let identifier name =
  if is_operator name then
    "op_"
    ^ String.concat "_"
        (List.filter_map operator_word (List.of_seq (String.to_seq name)))
  else
    match escaped_name name with
    | "" -> "v"
    | s when not (is_identifier_start s.[0]) -> "v" ^ s
    | s -> s

let variable x =
  if Ast.Variable.is_synthetic x then
    match Ast.Variable.string_of x with "arg" | "rf" -> "arg" | _ -> "tmp"
  else identifier (Ast.Variable.string_of x)

(* Whether [name] consists of ASCII letters and digits with single underscores
   between them. *)
let is_plain name =
  name <> ""
  && List.for_all
       (fun part -> part <> "" && String.for_all is_identifier_char part)
       (String.split_on_char '_' name)

(* The bytes of [name] in hexadecimal, two lowercase digits each. *)
let hexadecimal name =
  String.concat ""
    (List.map
       (fun c -> Printf.sprintf "%02x" (Char.code c))
       (List.of_seq (String.to_seq name)))

let symbol name =
  if is_plain name then name
  else
    let words =
      List.filter (( <> ) "") (String.split_on_char '_' (escaped_name name))
    in
    String.concat "_" (words @ [ hexadecimal name ]) ^ "_"

let operation op = "tempore_op_" ^ symbol (Ast.OpName.string_of op)

let constructor l =
  if Ast.Label.equal l Ast.nil_label then "tempore_con_nil"
  else if Ast.Label.equal l Ast.cons_label then "tempore_con_cons"
  else "tempore_con_" ^ symbol (Ast.Label.string_of l)

(* Labels. *)

(* The labels of [p], prepended to [acc]. *)
let rec pattern_labels acc (p : _ Ast.pattern) =
  match p.it with
  | Ast.PVariant (l, p) ->
      Option.fold ~none:(l :: acc) ~some:(pattern_labels (l :: acc)) p
  | Ast.PAs (p, _) | Ast.PAnnotated (p, _) | Ast.PSucc (p, _) ->
      pattern_labels acc p
  | Ast.PTuple ps -> List.fold_left pattern_labels acc ps
  | Ast.PVar _ | Ast.PConst _ | Ast.PNonbinding -> acc

(* The labels of a term, prepended to [acc]. *)
let rec expression acc (e : _ Ast.expression) =
  match e.it with
  | Ast.Var _ | Ast.Const _ -> acc
  | Ast.Annotated (e, _) -> expression acc e
  | Ast.Tuple es -> List.fold_left expression acc es
  | Ast.Variant (l, e) ->
      Option.fold ~none:(l :: acc) ~some:(expression (l :: acc)) e
  | Ast.Lambda abs | Ast.PureLambda abs | Ast.RecLambda (_, _, abs) ->
      abstraction acc abs
  | Ast.Handler (ret, ops) ->
      Ast.OpNameMap.fold
        (fun _ abs acc -> abstraction acc abs)
        ops (abstraction acc ret)

and computation acc (c : _ Ast.computation) =
  match c.it with
  | Ast.Return e -> expression acc e
  | Ast.Do (c, abs) -> abstraction (computation acc c) abs
  | Ast.Match (e, cases) -> List.fold_left abstraction (expression acc e) cases
  | Ast.Apply (e1, e2) -> expression (expression acc e1) e2
  | Ast.Delay (_, c) -> computation acc c
  | Ast.Box (_, e, abs) | Ast.Unbox (e, abs) | Ast.Perform (_, e, abs) ->
      abstraction (expression acc e) abs
  | Ast.Handle (c, e) -> expression (computation acc c) e

and abstraction acc (p, c) = computation (pattern_labels acc p) c

let ty_def_labels labels (_, _, ty_def) =
  match ty_def with
  | Ast.TySum cases -> List.fold_left (fun acc (l, _) -> l :: acc) labels cases
  | Ast.TyInline _ -> labels

let command labels (cmd : _ Ast.command) =
  match cmd.it with
  | Ast.TyDef (_, defs) -> List.fold_left ty_def_labels labels defs
  | Ast.OpSig _ -> labels
  | Ast.OpDefault (_, abs) -> abstraction labels abs
  | Ast.TopLet (_, e) -> expression labels e
  | Ast.TopDo c -> computation labels c

type labels = { ranks : int LabelMap.t; sorted : Ast.label list }

let labels_of_commands commands =
  let labels = List.fold_left command [] commands in
  let sorted =
    List.sort_uniq Ast.Label.compare (Ast.nil_label :: Ast.cons_label :: labels)
  in
  {
    ranks =
      List.fold_left
        (fun ranks (i, l) -> LabelMap.add l i ranks)
        LabelMap.empty
        (List.mapi (fun i l -> (i, l)) sorted);
    sorted;
  }

let label_rank labels l = LabelMap.find l labels.ranks
let label_list labels = labels.sorted

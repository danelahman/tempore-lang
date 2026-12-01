type entry = {
  group : string;
  title : string;
  grade : string;
  resources : string option;
  path : string;
  description : string;
  backend : string;
  also : string list;
  settings : (string * string) list;
}

type summary = { label : string; short : string; summary : string }
type line = Example of entry | Summary of summary | Default of string

(* The settings field: [key=value] pairs separated by blanks. *)
let settings_of_string field =
  String.split_on_char ' ' field
  |> List.concat_map (String.split_on_char '\t')
  |> List.filter (( <> ) "")
  |> List.map (fun pair ->
      match String.index_opt pair '=' with
      | Some i when i > 0 ->
          ( String.sub pair 0 i,
            String.sub pair (i + 1) (String.length pair - i - 1) )
      | _ ->
          failwith
            (Printf.sprintf "malformed setting of the example index: %s" pair))

(* The grades field: the effect grade algebra, optionally followed by [->] and
   the resource grade algebra. *)
let grades_of_string field =
  match String.index_opt field '>' with
  | Some i when i > 0 && field.[i - 1] = '-' ->
      ( String.trim (String.sub field 0 (i - 1)),
        Some
          (String.trim (String.sub field (i + 1) (String.length field - i - 1)))
      )
  | _ -> (field, None)

(* The backends field: the backend, followed by blanks and the further
   backends whose galleries list the example. *)
let backends_of_string field =
  match
    String.split_on_char ' ' field
    |> List.concat_map (String.split_on_char '\t')
    |> List.filter (( <> ) "")
  with
  | backend :: also -> (backend, also)
  | [] -> failwith "an empty backend field of the example index"

let example group title grades path description backends settings =
  let grade, resources = grades_of_string grades in
  let backend, also = backends_of_string backends in
  Example
    {
      group;
      title;
      grade;
      resources;
      path = "examples/" ^ path;
      description;
      backend;
      also;
      settings;
    }

let line_of_string line =
  let trimmed = String.trim line in
  if trimmed = "" || trimmed.[0] = '#' then None
  else
    match List.map String.trim (String.split_on_char '|' line) with
    | [ "default"; path ] -> Some (Default ("examples/" ^ path))
    | [ "group"; label; short; summary ] ->
        Some (Summary { label; short; summary })
    | [ group; title; grade; path; description ] ->
        Some
          (example group title grade path description
             BackendRegistry.default.key [])
    | [ group; title; grade; path; description; backend ] ->
        Some (example group title grade path description backend [])
    | [ group; title; grade; path; description; backend; settings ] ->
        Some
          (example group title grade path description backend
             (settings_of_string settings))
    | _ ->
        failwith (Printf.sprintf "malformed line of the example index: %s" line)

(* A text input is given by the path of its file, relative to examples/, and
   kept relative to the project root. *)
let checked_setting (backend : BackendRegistry.entry) path (key, value) =
  match
    List.find_opt
      (fun (input : BackendRegistry.input) -> input.key = key)
      backend.inputs
  with
  | None ->
      failwith
        (Printf.sprintf
           "the example index sets the input `%s`, unknown to %s, for %s" key
           backend.name path)
  | Some { kind = Text; _ } -> (key, "examples/" ^ value)
  | Some { kind = Choice choices; _ } ->
      if List.mem value choices then (key, value)
      else
        failwith
          (Printf.sprintf
             "the example index sets the input `%s` to `%s`, not one of its \
              choices, for %s"
             key value path)

let checked (entry : entry) =
  if not (List.mem_assoc entry.grade Grades.GradeRegistry.grade_modules) then
    failwith
      (Printf.sprintf "the example index names the unknown grade `%s` for %s"
         entry.grade entry.path);
  Option.iter
    (fun resources ->
      if
        not
          (List.mem resources
             (Grades.GradeSystemRegistry.resources_of entry.grade))
      then
        failwith
          (Printf.sprintf
             "the example index names the grade algebra `%s` with the resource \
              grade algebra `%s`, which no registered grade system pairs, for \
              %s"
             entry.grade resources entry.path))
    entry.resources;
  let backend key =
    match BackendRegistry.find key with
    | None ->
        failwith
          (Printf.sprintf
             "the example index names the unknown backend `%s` for %s" key
             entry.path)
    | Some backend -> backend
  in
  List.iter
    (fun key ->
      ignore
        (List.map (checked_setting (backend key) entry.path) entry.settings))
    entry.also;
  {
    entry with
    settings =
      List.map
        (checked_setting (backend entry.backend) entry.path)
        entry.settings;
  }

let read index_path =
  let lines =
    In_channel.with_open_text index_path In_channel.input_lines
    |> List.filter_map line_of_string
  in
  ( List.filter_map
      (function Summary summary -> Some summary | _ -> None)
      lines,
    List.filter_map
      (function Example entry -> Some (checked entry) | _ -> None)
      lines,
    List.filter_map (function Default path -> Some path | _ -> None) lines )

let group_entries entries =
  let groups =
    List.fold_left
      (fun groups (entry : entry) ->
        match groups with
        | (label, front) :: rest when label = entry.group ->
            (label, entry :: front) :: rest
        | _ -> (entry.group, [ entry ]) :: groups)
      [] entries
  in
  List.rev_map (fun (label, front) -> (label, List.rev front)) groups

let summarised summaries groups =
  List.iter
    (fun { label; short; _ } ->
      if not (List.mem_assoc label groups) then
        failwith
          (Printf.sprintf
             "the example index summarises the group `%s` of no example" label);
      if
        List.exists
          (fun (s : summary) -> s.short = short && s.label <> label)
          summaries
      then
        failwith
          (Printf.sprintf
             "the example index gives the short form `%s` to two groups" short))
    summaries;
  List.map
    (fun (label, entries) ->
      match List.filter (fun (s : summary) -> s.label = label) summaries with
      | [ summary ] -> (summary, entries)
      | [] ->
          failwith
            (Printf.sprintf
               "the example index gives no summary of the group `%s`" label)
      | _ ->
          failwith
            (Printf.sprintf
               "the example index gives more than one summary of the group `%s`"
               label))
    groups

let defaults entries paths =
  let pairs =
    List.map
      (fun path ->
        match
          List.find_opt (fun (entry : entry) -> entry.path = path) entries
        with
        | Some entry ->
            List.map
              (fun backend -> (backend, path))
              (entry.backend :: entry.also)
        | None ->
            failwith
              (Printf.sprintf "the default %s is not a listed example" path))
      paths
    |> List.concat
  in
  List.iter
    (fun (backend, _) ->
      if List.length (List.filter (fun (b, _) -> b = backend) pairs) > 1 then
        failwith
          (Printf.sprintf
             "the example index gives more than one default example of the \
              backend `%s`"
             backend))
    pairs;
  if not (List.mem_assoc BackendRegistry.default.key pairs) then
    failwith
      (Printf.sprintf
         "the example index gives no default example of the backend `%s`"
         BackendRegistry.default.key);
  pairs

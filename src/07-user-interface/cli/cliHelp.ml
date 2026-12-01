type section = Running | Grades | Grade_systems | Opentrons | Arduino | Help

type entry = {
  key : string;
  metavar : string;
  sections : section * section list;
  summary : string option;
  doc : string;
  spec : Arg.spec;
}

let topics =
  [
    ("grades", Grades);
    ("grade-systems", Grade_systems);
    ("opentrons", Opentrons);
    ("arduino", Arduino);
  ]

let topic_names = List.map fst topics @ [ "all" ]

(* The name of the topic of the section [section], if it has one. *)
let topic_of section =
  List.find_map
    (fun (name, s) -> if s = section then Some name else None)
    topics

let in_section section e =
  let first, further = e.sections in
  first = section || List.mem section further

(* The number of characters of the UTF-8 string [s]. *)
let char_length s =
  String.fold_left
    (fun n c -> if Char.code c land 0xC0 = 0x80 then n else n + 1)
    0 s

(* Greedy line filling of the words of [text] to lines of at most [width]
   columns: the first line starts at column [first], the following lines at
   column [indent]. Lines are broken at spaces only, and a word wider than
   the line stands alone. *)
let wrap ~width ~first ~indent text =
  let words = List.filter (( <> ) "") (String.split_on_char ' ' text) in
  let rec fill column line = function
    | [] -> [ line ]
    | w :: ws when line = "" -> fill (column + char_length w) w ws
    | w :: ws when column + 1 + char_length w <= width ->
        fill (column + 1 + char_length w) (line ^ " " ^ w) ws
    | w :: ws -> line :: fill (indent + char_length w) w ws
  in
  String.concat ("\n" ^ String.make indent ' ') (fill first "" words)

(* The width of the help text, in columns. *)
let help_width = 80

(* [text] filled from column [indent], with [indent] spaces before it. *)
let paragraph ?(indent = 0) text =
  String.make indent ' ' ^ wrap ~width:help_width ~first:indent ~indent text

(* The names [names] listed, the last two joined by "and". *)
let enumerate names =
  match List.rev names with
  | [] -> ""
  | [ name ] -> name
  | last :: before -> String.concat ", " (List.rev before) ^ " and " ^ last

(* The option of [e] with the name of its argument. *)
let label e = if e.metavar = "" then e.key else e.key ^ " " ^ e.metavar

(* The longest label beside which a description starts. *)
let max_label = 28

(* The column of the descriptions of the options of [entries]: two columns
   after the longest label of at most [max_label] characters, indented by
   two. *)
let column entries =
  List.fold_left
    (fun n e ->
      let l = String.length (label e) in
      if l <= max_label then max n l else n)
    0 entries
  + 4

(* The line of the option [e] with the description [text], filled from
   [column]; a label that does not fit before [column] stands on a line of its
   own, the description below it. *)
let option_line ~column e text =
  let description = wrap ~width:help_width ~first:column ~indent:column text in
  if String.length (label e) + 4 > column then
    Printf.sprintf "  %s\n%s%s" (label e) (String.make column ' ') description
  else Printf.sprintf "  %-*s%s" (column - 2) (label e) description

(* The heading [title] followed by the lines [lines]. *)
let heading title lines = String.concat "\n" ((title ^ ":") :: lines)

let section_title = function
  | Running -> "Running"
  | Grades -> "Grade algebras"
  | Grade_systems -> "Grade systems"
  | Opentrons -> "Opentrons backend"
  | Arduino -> "Arduino backend"
  | Help -> "Help"

(* An example command: what it does, and the command as its lines, joined by
   continuation lines. *)
type example = { purpose : string; command : string list }

let examples list =
  heading "Examples, from the root of the repository"
    (List.map
       (fun { purpose; command } ->
         paragraph ~indent:2 purpose
         ^ "\n    "
         ^ String.concat " \\\n      " command)
       list)

(* The accepted grades, grouped as the web selector groups them, each with its
   title in a column after the longest name. The representation and inclusion
   test of a regular grade are given on an indented line below the label of
   its group where they are the same for every grade of the group, and below
   the grade otherwise. *)
let grades_catalogue =
  let listed = Grades.GradeRegistry.listed in
  let width =
    List.fold_left max 0
      (List.concat_map
         (fun g -> List.map (fun (name, _) -> String.length name) (listed g))
         Grades.GradeRegistry.groups)
  in
  let title_column = 4 + width + 1 in
  let implementation (info : Grades.GradeRegistry.info) =
    Option.map
      (fun (i : Grades.GradeRegistry.implementation) ->
        paragraph ~indent:6
          (Printf.sprintf "%s; inclusion by %s" i.representation_short
             i.inclusion_short))
      info.implementation
  in
  let line ~own (name, (info : Grades.GradeRegistry.info)) =
    Printf.sprintf "    %-*s %s%s" width name
      (wrap ~width:help_width ~first:title_column ~indent:title_column
         info.title)
      (match implementation info with
      | Some text when own -> "\n" ^ text
      | _ -> "")
  in
  let group (g : Grades.GradeRegistry.group) =
    match listed g with
    | [] -> []
    | grades ->
        let shared =
          match List.map (fun (_, info) -> implementation info) grades with
          | (Some _ as first) :: (_ :: _ as rest)
            when List.for_all (( = ) first) rest ->
              first
          | _ -> None
        in
        [
          String.concat "\n"
            ((("  " ^ g.label ^ ":") :: Option.to_list shared)
            @ List.map (line ~own:(shared = None)) grades);
        ]
  in
  String.concat "\n" (List.concat_map group Grades.GradeRegistry.groups)

let grades_note =
  paragraph
    "Further implementations of the regular grades, kept for benchmarking, are \
     accepted by --grades with the suffixes -letter-automata, \
     -symbolic-by-letters and -letter-derivatives in place of -symbolic, and \
     -rational-automata in place of -rational-symbolic."

(* The accepted resource grades, grouped by resource algebra in the order of
   the registry, each with one clause per set of effect grade algebras of
   --grades sharing a description; the algebras ending in "-rational" whose
   clauses are those of the algebra without the suffix, over the "-rational"
   effect algebras, are listed together in a closing entry. *)
let resource_grades_catalogue =
  let groups = Grades.GradeSystemRegistry.by_resources in
  let suffix = "-rational" in
  let base name =
    if String.ends_with ~suffix name then
      Some (String.sub name 0 (String.length name - String.length suffix))
    else None
  in
  let counterpart clauses =
    List.map
      (fun (effects, m) -> (List.map (fun e -> e ^ suffix) effects, m))
      clauses
  in
  let bundled (name, clauses) =
    match Option.bind (base name) (fun b -> List.assoc_opt b groups) with
    | Some base_clauses -> counterpart base_clauses = clauses
    | None -> false
  in
  let plain, rational = List.partition (fun g -> not (bundled g)) groups in
  let alternatives effects =
    match List.rev effects with
    | [] -> ""
    | [ e ] -> e
    | last :: before -> String.concat ", " (List.rev before) ^ " or " ^ last
  in
  let clause (effects, description) =
    "    "
    ^ wrap ~width:help_width ~first:4 ~indent:6
        (Printf.sprintf "with --grades %s: %s" (alternatives effects)
           description)
  in
  let listing (name, clauses) =
    String.concat "\n" (("  " ^ name) :: List.map clause clauses)
  in
  let closing =
    match rational with
    | [] -> []
    | _ ->
        [
          paragraph ~indent:2 (String.concat ", " (List.map fst rational))
          ^ "\n    as above, with the -rational algebras of --grades";
        ]
  in
  String.concat "\n" (List.map listing plain @ closing)

(* The paragraphs of the section [section] after its options. *)
let section_notes = function
  | Running | Help -> []
  | Grades ->
      [
        "The names accepted by --grades, by family:\n" ^ grades_catalogue;
        grades_note;
      ]
  | Grade_systems ->
      [
        paragraph
          "The names accepted by --resource-grades, each with the grade \
           algebras of --grades it forms a grade system with and the resource \
           grade of an effect grade in that system:"
        ^ "\n" ^ resource_grades_catalogue;
      ]
  | Opentrons ->
      [
        examples
          [
            {
              purpose =
                "Write the protocol of elisa.tpe to \
                 _opentrons/protocols/elisa.py and run it with the Opentrons \
                 simulator, installed by 'make opentrons-deps'; without \
                 --simulate, the protocol is only written:";
              command =
                [
                  "./tempore --grades time-interval";
                  "--emit-opentrons elisa.py";
                  "--bind examples/opentrons/elisa_bindings.py";
                  "--time-unit minutes";
                  "--simulate";
                  "examples/opentrons/elisa.tpe";
                ];
            };
            {
              purpose =
                "Write lower_bound.tpe, which --emit-opentrons refuses since a \
                 handler resumes its continuation outside tail position, to \
                 _opentrons/protocols/lower_bound.py as a Python program run \
                 by the abstract machine:";
              command =
                [
                  "./tempore --grades time-lower-bound";
                  "--emit-opentrons-abstract-machine lower_bound.py";
                  "examples/handlers/lower_bound.tpe";
                ];
            };
          ];
        paragraph "See src/05-backends/opentrons/README.md.";
      ]
  | Arduino ->
      [
        paragraph
          "The options --package and --board also apply to runs of the \
           interpreter.";
        examples
          [
            {
              purpose =
                "Run starter.tpe with the interpreter, under the packages and \
                 the board of its device:";
              command =
                [
                  "./tempore --grades timed-regex-interval-rational";
                  "--package m5-imu --package m5-display";
                  "--package m5-touch --package m5-speaker";
                  "--board m5stack-cores3";
                  "examples/arduino/starter/starter.tpe";
                ];
            };
            {
              purpose =
                "Write the PlatformIO project of the device of starter.tpe to \
                 _arduino/projects/starter, and simulate it on the host for 50 \
                 seconds:";
              command =
                [
                  "./tempore --grades timed-regex-interval-rational";
                  "--emit-arduino starter";
                  "--device examples/arduino/starter/starter.device.json";
                  "--host-simulate 50";
                  "examples/arduino/starter/starter.tpe";
                ];
            };
          ];
        paragraph "See src/05-backends/arduino/README.md.";
      ]

(* The options of [entries] in the section [section], with their
   descriptions filled from [column], followed by the notes of the section. *)
let section_text ~column entries section =
  heading (section_title section)
    (List.filter_map
       (fun e ->
         if in_section section e then Some (option_line ~column e e.doc)
         else None)
       entries)
  :: section_notes section

let usage ~program =
  Printf.sprintf "Usage: %s [OPTION]... [FILE]...\n%s" program
    (paragraph
       "Load the standard library and the files FILE, typecheck them, and run \
        their run commands, printing each result with its final resource \
        state.")

(* The lines of the overview of the options of [entries] in the sections
   [sections] that have a summary, each pointing to the topic of its first
   section. *)
let summaries ~column entries sections =
  List.filter_map
    (fun e ->
      match (e.summary, topic_of (fst e.sections)) with
      | Some summary, Some topic
        when List.exists (fun s -> in_section s e) sections ->
          Some
            (option_line ~column e
               (Printf.sprintf "%s; see --help %s" summary topic))
      | _ -> None)
    entries

let overview_examples =
  examples
    [
      {
        purpose = "Run a file under the default grade algebra:";
        command = [ "./tempore examples/basics/nat.tpe" ];
      };
      {
        purpose =
          "Typecheck a file under the grade algebra time-interval, without \
           running it:";
        command =
          [
            "./tempore --typecheck-only --grades time-interval";
            "examples/time/intervals.tpe";
          ];
      };
    ]

let page blocks = String.concat "\n\n" blocks ^ "\n"

(* The options listed by [--help]: those of {!Running} and {!Help}, and those
   with a summary. *)
let in_overview e =
  in_section Running e || in_section Help e || e.summary <> None

(* The column of the descriptions of [--help], and of its sections under
   [--help all]. *)
let overview_column entries = column (List.filter in_overview entries)

(* The column of the descriptions of the section [section]. *)
let section_column entries section =
  column (List.filter (in_section section) entries)

let overview ~program entries =
  let column = overview_column entries in
  page
    ((usage ~program :: section_text ~column entries Running)
    @ [
        heading "Grades" (summaries ~column entries [ Grades; Grade_systems ]);
        heading "Backends" (summaries ~column entries [ Opentrons; Arduino ]);
      ]
    @ section_text ~column entries Help
    @ [ overview_examples ])

let topic ~program entries name =
  match name with
  | "all" ->
      let column = overview_column entries in
      Some
        (page
           ((usage ~program :: section_text ~column entries Running)
           @ List.concat_map
               (fun (_, s) ->
                 section_text ~column:(section_column entries s) entries s)
               topics
           @ section_text ~column entries Help
           @ [ overview_examples ]))
  | _ ->
      Option.map
        (fun section ->
          page
            (section_text
               ~column:(section_column entries section)
               entries section))
        (List.assoc_opt name topics)

let topics_of entries keys =
  List.filter_map
    (fun (name, section) ->
      if
        List.exists
          (fun e -> List.mem e.key keys && in_section section e)
          entries
      then Some name
      else None)
    topics

(* The commands are kept whole on a line: their spaces are filled as
   characters of a word, NUL, and restored after filling. *)
let pointer ~program topics =
  let command topic =
    Printf.sprintf "'%s --help%s'" program
      (match topic with Some t -> " " ^ t | None -> "")
    |> String.map (fun c -> if c = ' ' then '\000' else c)
  in
  paragraph
    ("See "
    ^ enumerate (command None :: List.map (fun t -> command (Some t)) topics)
    ^ ".")
  |> String.map (fun c -> if c = '\000' then ' ' else c)

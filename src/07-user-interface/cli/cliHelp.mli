(** The help texts of the command line, produced from the table of its options.
*)

(** The sections of the help. *)
type section =
  | Running  (** The options of a run, listed by [--help] *)
  | Grades  (** The grade algebra, the topic [grades] *)
  | Grade_systems  (** The resource grade algebra, the topic [grade-systems] *)
  | Opentrons  (** The Opentrons backend, the topic [opentrons] *)
  | Arduino  (** The Arduino backend, the topic [arduino] *)
  | Help  (** The help option, listed by [--help] *)

type entry = {
  key : string;  (** The option, e.g. ["--grades"]. *)
  metavar : string;
      (** The name of its argument in the help, e.g. ["NAME"], or [""] for an
          option without an argument. *)
  sections : section * section list;
      (** The sections that list the option with its description: the first and
          any further ones. *)
  summary : string option;
      (** For an option of a topic, a description of one line listed by [--help]
          with a reference to the topic of its first section. *)
  doc : string;  (** The description. *)
  spec : Arg.spec;  (** What [Arg] does with the option. *)
}
(** An option of the command line. *)

val topic_names : string list
(** The topics of [--help TOPIC]: [grades], [grade-systems], [opentrons],
    [arduino] and [all]. *)

val overview : program:string -> entry list -> string
(** [overview ~program entries] is the text of [--help]: the usage of the
    executable [program], the options of {!Running} and {!Help} with their
    descriptions, the summaries of the options of the topics, and examples. *)

val topic : program:string -> entry list -> string -> string option
(** [topic ~program entries name] is the text of [--help name], the options of
    the section of the topic [name] with their descriptions followed by its
    listings, notes and examples, or, for [all], the usage and every section in
    turn; [None] if [name] is not a topic. *)

val topics_of : entry list -> string list -> string list
(** [topics_of entries keys] is the topics of the sections listing an option of
    [keys], in the order of {!topic_names}. *)

val pointer : program:string -> string list -> string
(** [pointer ~program topics] is the line referring to [--help] and to
    [--help t] for each topic [t] of [topics], filled to 80 columns with each
    command kept on one line. *)

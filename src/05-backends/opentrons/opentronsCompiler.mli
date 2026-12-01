(** The compilations of the Opentrons backend as values, so that the command
    line and the web interface treat the direct-style compilation and the
    compilation to effect trees run by an abstract machine alike. *)

type operations =
  (Language.Ast.operation
  * (Grades.Rational.t Grades.Grade.bound
    * Grades.Rational.t Grades.Grade.bound)
    option)
  list
(** The declared operations of a program, each with the bounds of its running
    time if it has any, the upper end possibly infinite. *)

type t = {
  plain_program :
    'rho 'eps.
    operations:operations -> ('rho, 'eps) Language.Ast.command list -> string;
      (** the plain Python program of the desugared commands, as
          {!OpentronsEmit.plain_program} *)
  protocol :
    'rho 'eps.
    OpentronsProtocol.options ->
    operations:operations ->
    compound:Language.Ast.operation list ->
    binding_name:string ->
    binding:string ->
    ('rho, 'eps) Language.Ast.command list ->
    (string * string list, string list) result;
      (** the protocol of the desugared commands, as
          {!OpentronsProtocol.protocol} *)
  performers :
    'rho 'eps.
    operations:operations ->
    binding:string ->
    ('rho, 'eps) Language.Ast.command list ->
    Performers.run list;
      (** the performers of the operations of the runs on the device, as
          {!OpentronsProtocol.performers} *)
}
(** A compilation of the Opentrons backend. *)

val direct : t
(** The direct-style compilation, of programs whose handlers are tail-resumptive
    ({!OpentronsEmit}, {!OpentronsProtocol}). *)

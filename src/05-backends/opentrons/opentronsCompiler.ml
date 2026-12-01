type operations =
  (Language.Ast.operation
  * (Grades.Rational.t Grades.Grade.bound
    * Grades.Rational.t Grades.Grade.bound)
    option)
  list

type t = {
  plain_program :
    'rho 'eps.
    operations:operations -> ('rho, 'eps) Language.Ast.command list -> string;
  protocol :
    'rho 'eps.
    OpentronsProtocol.options ->
    operations:operations ->
    compound:Language.Ast.operation list ->
    binding_name:string ->
    binding:string ->
    ('rho, 'eps) Language.Ast.command list ->
    (string * string list, string list) result;
  performers :
    'rho 'eps.
    operations:operations ->
    binding:string ->
    ('rho, 'eps) Language.Ast.command list ->
    Performers.run list;
}

let direct =
  {
    plain_program = OpentronsEmit.plain_program;
    protocol = OpentronsProtocol.protocol;
    performers = OpentronsProtocol.performers;
  }

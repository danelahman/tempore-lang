open Grade

(* A grade is a rational in [[0, 1]]. *)
module ErrorBounds = struct
  type t = Rational.t

  module Delay = Delay.Rational

  let name = "error-bounds"
  let one = Rational.zero
  let top = Rational.of_int 1

  (* The error introduced by a delay of one time unit. *)
  let decoherence_rate = Rational.make 1 1000

  (** [cap e] is [e], or [1] if [e] exceeds it. *)
  let cap e = if Rational.compare e top <= 0 then e else top

  let mul e e' = cap (Rational.add e e')
  let leq _bounds e e' = Rational.compare e e' <= 0
  let leq_symbol = "<="
  let join e e' = if Rational.compare e e' <= 0 then e' else e
  let compare = Rational.compare
  let equal _bounds = Rational.equal
  let is_top _bounds = Rational.equal top
  let hash = Rational.hash
  let counterexample _bounds _ _ = None
  let unit_least = true

  (* The closure of a positive bound is [1], that of [0] itself. *)
  let plus e = Some (if Rational.equal e one then one else top)
  let commutative = true
  let needs_op_bounds = false
  let duration_ends = Grade.Both_ends

  (* An operation introduces an error, not a duration, so that no grade bounds
     the duration of a computation. *)
  let duration_bounds _bounds _ = None
  let vacuous _bounds _ = None
  let inhabited bounds e = Grade.inhabited_of vacuous bounds e
  let events _ = []

  (** [of_number lit q] is the bound [q] of the numeric literal [lit].

      @raise Invalid_literal if [q] is outside [[0, 1]]. *)
  let of_number lit q =
    if Rational.sign q < 0 then invalid_lit lit "grades must be non-negative"
    else if Rational.compare q top > 0 then
      invalid_lit lit "grades must be at most 1"
    else q

  let of_lit = function
    | Top -> top
    | Int n as lit -> of_number lit (Rational.of_int n)
    | Rat q as lit -> of_number lit q
    | lit ->
        invalid_lit lit "grades are plain numbers between 0 and 1, not %s"
          (describe_lit lit)

  let accepts = reads_lit of_lit
  let of_delay d = cap (Rational.mul decoherence_rate d)

  let of_bounds (_, hi) =
    match hi with Closed d | Open d -> of_delay d | Unbounded -> top

  let is_atomic _name _ = true
  let show = Rational.show

  (* The witnesses of the delays for the constants and [1] that are at most
     [1], and [1]. *)
  let witnesses ~degree _bounds es =
    let ds, completeness = Delay.witnesses ~degree (top :: es) in
    ( List.filter (fun d -> Rational.compare d top < 0) ds @ [ top ],
      completeness )
end

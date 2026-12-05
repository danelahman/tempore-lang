(** The error bounds: how much error a computation introduces, each operation
    introducing a bounded error, as the gates and the entanglement of a quantum
    device do. *)

(** The error bounds, ["error-bounds"], over {!Delay.Rational}: a grade [e] is
    "an error of at most [e]", [e] a rational in [[0, 1]], ordered by [<=].

    - Sequencing adds the bounds, saturating at [1]: [e · e' = min(1, e + e')].
      The sum is associative, as
      [min(1, min(1, e + e') + e'') = min(1, e + e' + e'')], and monotone; the
      join is the greater bound, over which it distributes, the order being
      total.
    - The unit [0] is least, the top [1] absorbs products, and [mul] commutes.
    - The closure of a positive bound is [1], that of [0] itself: [w · w ≤ w]
      holds at [0] and [1] alone.
    - [of_delay] and [of_bounds] are constantly the unit, delays introducing no
      error, and [duration_bounds] is [None].
    - A grade is written as a number, an integer or a fraction, written as a
      decimal such as [0.001] or a quotient such as [1/8], between [0] and [1];
      the top is also written [⊤] (ASCII [top]). A number is printed as an
      integer, as a decimal if its expansion terminates, and otherwise as a
      quotient.
    - No counterexample is offered.

    {2 Witnesses}

    Each side of a condition is [min(1, max_i (c_i + a_i·j))], [c_i] a sum of
    constants and [a_i] the number of occurrences of the rigid [j] in a product,
    so that the condition changes its truth value only where two of the pieces
    [c_i + a_i·j] and the constant [1] meet below [1], at
    [j = (c' - c)/(a - a')] with [0 ≤ c' - c ≤ 1]. The witnesses are those of
    {!Delay.Rational} for the constants and [1], whose grid contains these
    points, restricted to [[0, 1]], and [1]; they are complete when those of
    {!Delay.Rational} are. *)
module ErrorBounds :
  Grade.S with type t = Rational.t and type Delay.t = Delay.Rational.t

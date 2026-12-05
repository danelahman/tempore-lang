(* Unit tests of the laws of the delays, the lattice grade, the product
   construction and its counterexamples, the witnesses of closed conditions,
   the interpretation of literals by the grades of
   [GradeRegistry.grade_modules], the laws and the declared flags of these
   grades on samples of each family of grades, the grades indexed by names,
   the mode grades, the watermarks, the call-time sets, the laws of the
   components and actions of the semidirect products, the laws of the finite
   grades on all their elements, the declared grade lattices, the duration
   bounds, the timed regex grades, the closures of the timed regex grades, of
   the regular trace languages, of the finite run sets and of the inter-arrival
   grades, the time with an energy budget, the error bounds, and the laws of
   the morphisms of the registered grade systems. *)

module Grade = Grades.Grade
module TimeGrades = Grades.TimeGrades
module RationalTimeGrades = Grades.RationalTimeGrades
module Rational = Grades.Rational
module BankedTraceGrades = Grades.BankedTraceGrades
module FiniteRunSetGrades = Grades.FiniteRunSetGrades
module LatticeGrades = Grades.LatticeGrades
module GradeConstructions = Grades.GradeConstructions
module GradeRegistry = Grades.GradeRegistry
open LawChecks

let show_bool = string_of_bool
let show_names names = "[" ^ String.concat "; " names ^ "]"

let bounds =
  {
    Grade.running_time =
      (fun _ -> Rational.(Grade.Closed (of_int 1), Grade.Closed (of_int 2)));
    operations = [];
  }

(* [contains s sub] is whether [sub] occurs in [s]. *)
let contains s sub =
  let n = String.length s and k = String.length sub in
  let rec from i = i + k <= n && (String.sub s i k = sub || from (i + 1)) in
  from 0

(* [reads name grade lit expected] checks that [grade] reads [lit] as the grade
   it shows as [expected]. *)
let reads name (module G : Grade.S) lit expected =
  match G.of_lit lit with
  | rho -> expect (G.name ^ ": " ^ name) Fun.id ~expected (G.show rho)
  | exception Grade.Invalid_literal (_, reason) ->
      check (G.name ^ ": " ^ name) false ("rejected: " ^ reason)

(* [rejects name grade lit fragment] checks that [grade] rejects [lit] for a
   reason containing [fragment]. *)
let rejects name (module G : Grade.S) lit fragment =
  match G.of_lit lit with
  | rho -> check (G.name ^ ": " ^ name) false ("read as " ^ G.show rho)
  | exception Grade.Invalid_literal (_, reason) ->
      check
        (G.name ^ ": " ^ name)
        (contains reason fragment)
        ("the reason '" ^ reason ^ "' does not mention '" ^ fragment ^ "'")

let lattice =
  let module L = LatticeGrades.Lattice in
  let low = L.of_lit (Grade.Name "Low")
  and high = L.of_lit (Grade.Name "High") in
  let show = L.show in
  [
    check "lattice: Low below High" (L.leq bounds low high) "Low ≾ High";
    check "lattice: High not below Low"
      (not (L.leq bounds high low))
      "High ≾ Low";
    check "lattice: reflexive" (L.leq bounds high high) "High ≾ High";
    expect "lattice: join" show ~expected:high (L.join low high);
    expect "lattice: join of Low" show ~expected:low (L.join low low);
    expect "lattice: product is the join" show ~expected:high (L.mul high low);
    expect "lattice: unit" show ~expected:low L.one;
    expect "lattice: top" show ~expected:high L.top;
    expect "lattice: delays touch no element" show ~expected:low
      (L.of_delay (Rational.of_int 5));
    expect "lattice: no delay is the unit" show ~expected:L.one
      (L.of_delay Rational.zero);
    expect "lattice: time shadow" show ~expected:low
      (L.of_bounds Rational.(Grade.Closed (of_int 1), Grade.Closed (of_int 2)));
    check "lattice: equal" (L.equal bounds high high) "High = High";
    expect "lattice: unit least" show_bool ~expected:true L.unit_least;
    expect "lattice: commutative" show_bool ~expected:true L.commutative;
    expect "lattice: no running-time bounds" show_bool ~expected:false
      L.needs_op_bounds;
    expect "lattice: atomic" show_bool ~expected:true (L.is_atomic "Send" high);
    expect "lattice: no events" show_names ~expected:[] (L.events high);
  ]

module TimeLattice = LatticeGrades.TimeLowerBoundLattice
module UpperLattice = LatticeGrades.TimeUpperBoundLattice

(* The grade lattice over the whole-step delays of the trace grades. *)
module NatLattice = LatticeGrades.Make (Grades.Delay.Nat)

module TraceLattice =
  GradeConstructions.Product (BankedTraceGrades.UpperBound) (NatLattice.Lattice)

module RegexLattice =
  GradeConstructions.Product
    (Grades.RegularTraceLanguagesDerivative)
    (NatLattice.Lattice)

let lit_of_pair n element = Grade.Tuple [ Grade.Int n; Grade.Name element ]

(* [span l h] is the interval literal from [l] to [h], an endpoint [⊤] below
   or [∞] above standing for an infinite one. *)
let span l h =
  Grade.Interval
    ( (match l with Grade.Top -> Grade.Unbounded | l -> Grade.Closed l),
      match h with Grade.Inf -> Grade.Unbounded | h -> Grade.Closed h )

(* Counterexamples: in the component where the order fails, with the other
   component of the lesser grade, and none from grades that offer none. *)
let counterexamples =
  let regex r element =
    RegexLattice.of_lit (Grade.Tuple [ Grade.Braces r; Grade.Name element ])
  in
  let read = Grade.Letter "Read" and write = Grade.Letter "Write" in
  let show = function Some e -> RegexLattice.show e | None -> "none" in
  let time n element = TimeLattice.of_lit (lit_of_pair n element) in
  [
    expect "counterexample: in the first component" Fun.id
      ~expected:"({Write}, Low)"
      (show
         (RegexLattice.counterexample bounds
            (regex (Grade.Union (read, write)) "Low")
            (regex read "High")));
    expect "counterexample: none from the second component" Fun.id
      ~expected:"none"
      (show
         (RegexLattice.counterexample bounds (regex read "High")
            (regex (Grade.Union (read, write)) "Low")));
    expect "counterexample: none where the order holds" Fun.id ~expected:"none"
      (show
         (RegexLattice.counterexample bounds (regex read "Low")
            (regex (Grade.Union (read, write)) "High")));
    check "counterexample: none from time and elements"
      (Option.is_none
         (TimeLattice.counterexample bounds (time 2 "High") (time 3 "Low")))
      "";
  ]

(* Counterexamples of a semidirect product: the lesser grade itself where the
   order fails in the second component alone, and none where it holds or where
   it fails in a first component that offers none. *)
let semidirect_counterexamples =
  let flow element sink sink_element =
    LatticeGrades.FlowSensitiveLevels.of_lit
      (Grade.Tuple
         [
           Grade.Name element;
           Grade.Tuple [ Grade.Name sink; Grade.Name sink_element ];
         ])
  in
  let module F = LatticeGrades.FlowSensitiveLevels in
  let show = function Some e -> F.show e | None -> "none" in
  let low_high = flow "Low" "Board" "High" in
  [
    expect "counterexample: in the second component of a semidirect product"
      Fun.id ~expected:(F.show low_high)
      (show (F.counterexample bounds low_high (flow "High" "Board" "Low")));
    expect "counterexample: none where a semidirect order holds" Fun.id
      ~expected:"none"
      (show (F.counterexample bounds low_high (flow "High" "Board" "High")));
    expect "counterexample: none from a first component that offers none" Fun.id
      ~expected:"none"
      (show
         (F.counterexample bounds
            (flow "High" "Board" "Low")
            (flow "Low" "Board" "High")));
  ]

let products =
  let p n element = TimeLattice.of_lit (lit_of_pair n element) in
  let show = TimeLattice.show in
  let traces r element =
    TraceLattice.of_lit (Grade.Tuple [ Grade.Braces r; element ])
  in
  let send = Grade.Letter "Send" in
  let send_top = traces send Grade.Top in
  let send_low = traces send (Grade.Name "Low") in
  let send_then_tick =
    traces (Grade.Seq (send, Grade.Tick 1)) (Grade.Name "Low")
  in
  [
    expect "product: name" Fun.id ~expected:"time-lower-bound-lattice"
      TimeLattice.name;
    expect "product: generic name" Fun.id
      ~expected:"banked-traces-upper-bound×lattice" TraceLattice.name;
    check "product: at least as long and as low"
      (TimeLattice.leq bounds (p 3 "Low") (p 2 "High"))
      "(3, Low) ≾ (2, High)";
    check "product: too short"
      (not (TimeLattice.leq bounds (p 2 "Low") (p 3 "Low")))
      "(2, Low) ≾ (3, Low)";
    check "product: too high"
      (not (TimeLattice.leq bounds (p 3 "High") (p 3 "Low")))
      "(3, High) ≾ (3, Low)";
    expect "product: join" Fun.id ~expected:"(3, High)"
      (show (TimeLattice.join (p 3 "Low") (p 5 "High")));
    expect "product: product" Fun.id ~expected:"(8, High)"
      (show (TimeLattice.mul (p 3 "Low") (p 5 "High")));
    expect "product: unit" Fun.id ~expected:"(0, Low)" (show TimeLattice.one);
    expect "product: top" Fun.id ~expected:"(0, High)" (show TimeLattice.top);
    expect "product: ticks" Fun.id ~expected:"(4, Low)"
      (show (TimeLattice.of_delay 4));
    expect "product: time shadow" Fun.id ~expected:"(1, Low)"
      (show (TimeLattice.of_bounds (Grade.Closed 1, Grade.Closed 2)));
    check "product: equal"
      (TimeLattice.equal bounds (p 3 "Low")
         (TimeLattice.of_lit (lit_of_pair 3 "Low")))
      "(3, Low) = (3, Low)";
    expect "product: unit least iff in both" show_bool ~expected:false
      TimeLattice.unit_least;
    expect "product: unit least in both" show_bool ~expected:true
      UpperLattice.unit_least;
    expect "product: commutative in both" show_bool ~expected:true
      TimeLattice.commutative;
    expect "product: commutative iff in both" show_bool ~expected:false
      TraceLattice.commutative;
    expect "product: mixed order symbols" Fun.id ~expected:"≾"
      TimeLattice.leq_symbol;
    expect "product: shared order symbol" Fun.id ~expected:"<="
      UpperLattice.leq_symbol;
    expect "product: running-time bounds from either component" show_bool
      ~expected:true TraceLattice.needs_op_bounds;
    expect "product: no running-time bounds in neither" show_bool
      ~expected:false TimeLattice.needs_op_bounds;
    expect "product: events of either component" show_names ~expected:[ "Send" ]
      (TraceLattice.events send_top);
    expect "product: atomic in both" show_bool ~expected:true
      (TraceLattice.is_atomic "Send" send_low);
    expect "product: atomic iff in both" show_bool ~expected:false
      (TraceLattice.is_atomic "Send" send_then_tick);
    expect "product: duration bounds"
      (function
        | Some (lo, hi) -> Grade.show_interval Rational.show lo hi
        | None -> "None")
      ~expected:
        (Some Rational.(Grade.Closed (of_int 1), Grade.Closed (of_int 2)))
      (TraceLattice.duration_bounds bounds send_low);
    expect "product: element component" Fun.id ~expected:"(3, High)"
      (show (p 3 "High"));
  ]

let time_lower = (module TimeGrades.LowerBound : Grade.S)
let time_upper = (module TimeGrades.UpperBound : Grade.S)
let time_interval = (module TimeGrades.Interval : Grade.S)
let rational_lower = (module RationalTimeGrades.LowerBound : Grade.S)
let rational_upper = (module RationalTimeGrades.UpperBound : Grade.S)
let rational_interval = (module RationalTimeGrades.Interval : Grade.S)
let traces_lower = (module BankedTraceGrades.LowerBound : Grade.S)
let traces_upper = (module BankedTraceGrades.UpperBound : Grade.S)
let traces_interval = (module BankedTraceGrades.Interval : Grade.S)

let rational_banked_traces_lower =
  (module BankedTraceGrades.Rational.LowerBound : Grade.S)

let rational_banked_traces_upper =
  (module BankedTraceGrades.Rational.UpperBound : Grade.S)

let rational_banked_traces_interval =
  (module BankedTraceGrades.Rational.Interval : Grade.S)

let inclusion_upper = (module FiniteRunSetGrades.UpperBound : Grade.S)

let rational_inclusion_upper =
  (module FiniteRunSetGrades.Rational.UpperBound : Grade.S)

let regex_upper = (module Grades.RegularTraceLanguagesDerivative : Grade.S)

let rational_regex_upper =
  (module Grades.RegularTraceLanguagesRational : Grade.S)

let rational_banked_regex_lower =
  (module Grades.BankedRegexGradesRational.LowerBound : Grade.S)

let rational_banked_regex_upper =
  (module Grades.BankedRegexGradesRational.UpperBound : Grade.S)

let rational_banked_regex_interval =
  (module Grades.BankedRegexGradesRational.Interval : Grade.S)

let lattice_grade = (module LatticeGrades.Lattice : Grade.S)
let watermarks = (module Grades.WatermarkGrades.Watermarks : Grade.S)
let call_time_sets = (module Grades.CallTimeSetGrades.CallTimeSets : Grade.S)
let flow_sensitive_levels = (module LatticeGrades.FlowSensitiveLevels : Grade.S)
let at_most_counts = (module Grades.CountGrades.AtMost : Grade.S)
let at_least_counts = (module Grades.CountGrades.AtLeast : Grade.S)

let time_upper_energy =
  (module Grades.EnergyGrades.TimeUpperBoundEnergy : Grade.S)

let error_bounds = (module Grades.ErrorGrades.ErrorBounds : Grade.S)

let mode_switch_costs =
  (module Grades.ModeSwitchCostGrades.ModeSwitchCosts : Grade.S)

let mode_times = (module Grades.ModeTimeGrades.ModeTimes : Grade.S)
let time_lower_lattice = (module TimeLattice : Grade.S)
let time_upper_lattice = (module UpperLattice : Grade.S)

let literals =
  let open Grade in
  let seq r s = Seq (r, s) and union r s = Union (r, s) in
  let send = Letter "Send" in
  [
    rejects "negative integer" time_lower (Int (-1)) "must be non-negative";
    rejects "fraction, whole steps" time_upper
      (Rat (Rational.make 3 2))
      "not fractions such as `3/2`";
    rejects "fractional endpoint, whole steps" time_interval
      (Interval (Closed (Rat (Rational.make 1 3)), Unbounded))
      "endpoints are integers";
    reads "fraction, decimal" rational_upper (Rat (Rational.make 3 2)) "1.5";
    reads "fraction, quotient" rational_lower (Rat (Rational.make 1 3)) "1/3";
    reads "integer, rational" rational_upper (Int 2) "2";
    reads "infinity, rational" rational_upper Inf "∞";
    reads "open interval, rational" rational_interval
      (Interval (Closed (Rat (Rational.make 1 3)), Unbounded))
      "[1/3, ∞)";
    reads "interval, rational" rational_interval
      (Interval (Closed (Rat (Rational.make 1 8)), Closed (Int 2)))
      "[0.125, 2]";
    rejects "negative fraction" rational_upper
      (Rat (Rational.make (-1) 2))
      "must be non-negative";
    rejects "reversed interval, rational" rational_interval
      (Interval (Closed (Rat (Rational.make 3 2)), Closed (Int 1)))
      "must satisfy n <= m";
    rejects "pair, rational" rational_upper
      (Tuple [ Int 1; Int 2 ])
      "upper bounds start at a closed 0";
    rejects "negative interval endpoint" time_interval
      (Interval (Closed (Int (-1)), Closed (Int 5)))
      "must be non-negative";
    rejects "interval unbounded below" time_interval
      (Interval (Unbounded, Closed (Int 5)))
      "must be non-negative";
    reads "pair for an open interval" time_interval
      (Tuple [ Int 1; Int 5 ])
      "[2, 4]";
    reads "half-open interval" time_interval
      (Interval (Closed (Int 1), Open (Int 5)))
      "[1, 4]";
    reads "interval open below" time_interval
      (Interval (Open (Int 1), Unbounded))
      "[2, ∞)";
    rejects "open interval of no step" time_interval
      (Tuple [ Int 1; Int 2 ])
      "the interval contains no integer";
    rejects "empty open interval" time_interval
      (Interval (Closed (Int 2), Open (Int 2)))
      "n < m at an open endpoint";
    reads "pair for an open interval, rational" rational_interval
      (Tuple [ Rat (Rational.make 1 2); Inf ])
      "(0.5, ∞)";
    reads "open interval, rational" rational_interval
      (Tuple [ Rat (Rational.make 1 2); Int 3 ])
      "(0.5, 3)";
    reads "half-open interval, rational" rational_interval
      (Interval (Open (Rat (Rational.make 1 2)), Closed (Int 3)))
      "(0.5, 3]";
    reads "interval open above, rational" rational_interval
      (Interval (Closed (Int 0), Open (Rat (Rational.make 1 3))))
      "[0, 1/3)";
    rejects "empty open interval, rational" rational_interval
      (Tuple [ Rat (Rational.make 1 2); Rat (Rational.make 1 2) ])
      "n < m at an open endpoint";
    rejects "empty half-open interval, rational" rational_interval
      (Interval (Open (Int 1), Closed (Int 1)))
      "n < m at an open endpoint";
    reads "lower bound, closed" rational_lower
      (Interval (Closed (Rat (Rational.make 1 3)), Unbounded))
      "1/3";
    reads "lower bound, open" rational_lower
      (Interval (Open (Rat (Rational.make 1 2)), Unbounded))
      "(0.5, ∞)";
    reads "lower bound, pair" rational_lower (Tuple [ Int 1; Inf ]) "(1, ∞)";
    reads "lower bound, open at 0" rational_lower
      (Interval (Open (Int 0), Unbounded))
      "(0, ∞)";
    rejects "lower bound, bounded above" rational_lower
      (Interval (Closed (Int 1), Closed (Int 2)))
      "lower bounds are unbounded above";
    rejects "lower bound, negative" rational_lower
      (Interval (Open (Int (-1)), Unbounded))
      "must be non-negative";
    reads "upper bound, closed" rational_upper
      (Interval (Closed (Int 0), Closed (Rat (Rational.make 3 2))))
      "1.5";
    reads "upper bound, open" rational_upper
      (Interval (Closed (Int 0), Open (Int 2)))
      "[0, 2)";
    reads "upper bound, open at a fraction" rational_upper
      (Interval (Closed (Int 0), Open (Rat (Rational.make 1 3))))
      "[0, 1/3)";
    reads "upper bound, unbounded" rational_upper
      (Interval (Closed (Int 0), Unbounded))
      "∞";
    rejects "upper bound, open at 0" rational_upper
      (Interval (Closed (Int 0), Open (Int 0)))
      "n < m at an open endpoint";
    rejects "upper bound, open below" rational_upper
      (Interval (Open (Int 0), Closed (Int 2)))
      "upper bounds start at a closed 0";
    rejects "upper bound, positive lower end" rational_upper
      (Interval (Closed (Int 1), Open (Int 2)))
      "upper bounds start at a closed 0";
    reads "lower bound, closed" time_lower
      (Interval (Closed (Int 2), Unbounded))
      "2";
    reads "lower bound, open" time_lower
      (Interval (Open (Int 2), Unbounded))
      "3";
    reads "lower bound, pair" time_lower (Tuple [ Int 0; Inf ]) "1";
    reads "upper bound, closed" time_upper
      (Interval (Closed (Int 0), Closed (Int 3)))
      "3";
    reads "upper bound, open" time_upper
      (Interval (Closed (Int 0), Open (Int 3)))
      "2";
    reads "upper bound, open at 1" time_upper
      (Interval (Closed (Int 0), Open (Int 1)))
      "0";
    reads "upper bound, unbounded" time_upper
      (Interval (Closed (Int 0), Unbounded))
      "∞";
    rejects "upper bound, open at 0" time_upper
      (Interval (Closed (Int 0), Open (Int 0)))
      "n < m at an open endpoint";
    rejects "upper bound, open below" time_upper
      (Interval (Open (Int 0), Closed (Int 3)))
      "upper bounds start at a closed 0";
    reads "release" watermarks (Tuple [ Int (-1); Int 0 ]) "(-1, 0)";
    reads "unbounded peak" watermarks (Tuple [ Int (-3); Inf ]) "(-3, ∞)";
    reads "top" watermarks Top "(∞, ∞)";
    rejects "peak below the change" watermarks
      (Tuple [ Int 2; Int 1 ])
      "at least the net change";
    rejects "negative peak" watermarks
      (Tuple [ Int (-2); Int (-1) ])
      "at least 0";
    rejects "unbounded change" watermarks (Tuple [ Inf; Int 3 ]) "needs a peak";
    rejects "integer" watermarks (Int 3) "not plain integers";
    rejects "level" watermarks (Tuple [ Int 1; Name "Low" ]) "in the peak";
    reads "resource" watermarks
      (Tuple [ Name "Files"; Int 1; Int 1 ])
      "(Files, 1, 1)";
    reads "resources" watermarks
      (Tuple
         [
           Tuple [ Name "Sockets"; Int 0; Int 1 ];
           Tuple [ Name "Files"; Int 0; Int 2 ];
         ])
      "((Files, 0, 2), (Sockets, 0, 1))";
    reads "other resources" watermarks
      (Tuple
         [
           Tuple [ Name "Files"; Int 0; Int 2 ];
           Tuple [ Name "_"; Int 0; Int 1 ];
         ])
      "((Files, 0, 2), (_, 0, 1))";
    reads "infinite net change" watermarks (Tuple [ Inf; Inf ]) "(∞, ∞)";
    reads "explicit trough" watermarks
      (Tuple [ Int (-1); Int 0; Int 0 ])
      "(-1, 0, 0)";
    reads "implied trough" watermarks
      (Tuple [ Int (-1); Int (-1); Int 0 ])
      "(-1, 0)";
    reads "range" watermarks
      (Tuple [ Interval (Closed (Int 0), Closed (Int 1)); Int 1 ])
      "([0, 1], 1)";
    reads "range with a trough" watermarks
      (Tuple [ Int (-2); Interval (Closed (Int (-1)), Closed (Int 1)); Int 2 ])
      "(-2, [-1, 1], 2)";
    reads "range unbounded above" watermarks
      (Tuple [ Interval (Closed (Int 0), Unbounded); Inf ])
      "([0, ∞), ∞)";
    reads "range unbounded below" watermarks
      (Tuple [ Interval (Unbounded, Closed (Int 0)); Int 0 ])
      "((-∞, 0], 0)";
    reads "unbounded trough" watermarks
      (Tuple [ Top; Int 0; Int 0 ])
      "(⊤, 0, 0)";
    reads "unbounded everywhere" watermarks
      (Tuple [ Interval (Unbounded, Unbounded); Inf ])
      "(∞, ∞)";
    reads "pair for an open range" watermarks
      (Tuple [ Tuple [ Int (-1); Int 2 ]; Int 1 ])
      "([0, 1], 1)";
    reads "half-open range" watermarks
      (Tuple [ Interval (Unbounded, Open (Int 1)); Int 0 ])
      "((-∞, 0], 0)";
    rejects "open range of no integer" watermarks
      (Tuple [ Tuple [ Int 0; Int 1 ]; Int 1 ])
      "in the net change, the interval contains no integer";
    rejects "fractional end of a range" watermarks
      (Tuple
         [ Interval (Closed (Rat (Rational.make 1 2)), Closed (Int 1)); Int 1 ])
      "the ends of net changes are integers";
    rejects "trough above 0" watermarks
      (Tuple [ Int 1; Int 1; Int 1 ])
      "the trough must be at most 0";
    rejects "trough above the net change" watermarks
      (Tuple [ Int (-1); Int (-2); Int 0 ])
      "at most the net change";
    rejects "reversed range" watermarks
      (Tuple [ Interval (Closed (Int 2), Closed (Int 1)); Int 2 ])
      "in the net change, interval endpoints must satisfy n <= m";
    rejects "peak below the range" watermarks
      (Tuple [ Interval (Closed (Int 0), Closed (Int 2)); Int 1 ])
      "the peak must be at least 0 and at least the net change";
    rejects "infinite trough" watermarks
      (Tuple [ Inf; Int 0; Int 0 ])
      "in the trough, troughs are integers or `⊤`, not `∞`";
    rejects "infinite least net change" watermarks
      (Tuple [ Interval (Closed Inf, Closed (Int 1)); Int 1 ])
      "in the net change, the ends of net changes are integers, not `∞`";
    rejects "infinite exact net change with a trough" watermarks
      (Tuple [ Int 0; Inf; Inf ])
      "in the net change, net changes are integers or ranges";
    rejects "four components" watermarks
      (Tuple [ Int 0; Int 0; Int 0; Int 0 ])
      "not tuples";
    reads "resource with a trough" watermarks
      (Tuple [ Name "Files"; Int (-1); Int 0; Int 0 ])
      "(Files, -1, 0, 0)";
    reads "resource with a range" watermarks
      (Tuple [ Name "Files"; Interval (Closed (Int 0), Closed (Int 1)); Int 1 ])
      "(Files, [0, 1], 1)";
    reads "resource with a range unbounded below" watermarks
      (Tuple [ Name "Files"; Interval (Unbounded, Closed (Int 0)); Int 0 ])
      "(Files, (-∞, 0], 0)";
    reads "other resources with a trough" watermarks
      (Tuple
         [
           Tuple [ Name "Files"; Int 0; Int 2 ];
           Tuple [ Name "_"; Int (-1); Int 0; Int 0 ];
         ])
      "((Files, 0, 2), (_, -1, 0, 0))";
    rejects "resource trough above 0" watermarks
      (Tuple [ Name "Files"; Int 1; Int 1; Int 1 ])
      "in the entry of `Files`, the trough must be at most 0";
    reads "resource at the unit" watermarks
      (Tuple [ Name "Files"; Int 0; Int 0 ])
      "(0, 0)";
    rejects "resource peak below the change" watermarks
      (Tuple [ Name "Files"; Int 2; Int 1 ])
      "in the entry of `Files`, the peak must be at least 0";
    rejects "resource listed twice" watermarks
      (Tuple
         [
           Tuple [ Name "Files"; Int 1; Int 1 ];
           Tuple [ Name "Files"; Int 0; Int 1 ];
         ])
      "listed twice";
    reads "duration" call_time_sets (Int 3) "3";
    reads "interval of durations" call_time_sets
      (Interval (Closed (Int 2), Closed (Int 5)))
      "[2, 5]";
    reads "unbounded durations" call_time_sets
      (Interval (Closed (Int 2), Unbounded))
      "[2, ∞)";
    reads "interval of durations and times" call_time_sets
      (Tuple
         [
           Interval (Closed (Int 0), Closed (Int 2));
           Tuple [ Name "Send"; Braces (Tick 0) ];
         ])
      "([0, 2], (Send, {0}))";
    reads "pair for an open interval of durations" call_time_sets
      (Tuple [ Int 2; Int 5 ])
      "[3, 4]";
    reads "durations open below" call_time_sets
      (Interval (Open (Int 2), Unbounded))
      "[3, ∞)";
    rejects "open interval of no durations" call_time_sets
      (Tuple [ Int 2; Int 3 ])
      "the interval contains no integer";
    rejects "fractional end of durations" call_time_sets
      (Interval (Closed (Int 0), Closed (Rat (Rational.make 1 2))))
      "interval endpoints are integers";
    reads "set of durations" call_time_sets
      (Braces (union (Tick 1) (Tick 3)))
      "{1 | 3}";
    reads "durations and times" call_time_sets
      (Tuple [ Int 1; Tuple [ Name "Send"; Braces (Tick 0) ] ])
      "(1, (Send, {0}))";
    reads "times of two operations" call_time_sets
      (Tuple
         [
           Int 10;
           Tuple [ Name "Sense"; Braces (Tick 0) ];
           Tuple [ Name "Send"; Braces (union (Tick 4) (Tick 5)) ];
         ])
      "(10, (Send, {4 | 5}), (Sense, {0}))";
    reads "times of any operation" call_time_sets
      (Tuple
         [
           Int 3;
           Tuple [ Name "_"; Braces (Tick 2) ];
           Tuple [ Name "Send"; Braces (Tick 0) ];
         ])
      "(3, (Send, {0}), (_, {2}))";
    reads "times by single ticks" call_time_sets
      (Tuple [ Int 1; Tuple [ Name "Send"; Braces (seq Any Any) ] ])
      "(1, (Send, {2}))";
    reads "times by a bounded repetition" call_time_sets
      (Tuple
         [
           Int 1;
           Tuple
             [
               Name "Send";
               Braces (Repeat (Tick 2, Grades.Count.make 1 (Some 3)));
             ];
         ])
      "(1, (Send, {2^[1, 3]}))";
    reads "top" call_time_sets Top "⊤";
    rejects "operation in the times" call_time_sets
      (Tuple [ Int 1; Tuple [ Name "Send"; Braces send ] ])
      "name no operation such as `Send`";
    rejects "unnamed times" call_time_sets
      (Tuple [ Int 1; Braces (Tick 0) ])
      "times are given by operation";
    rejects "operation listed twice" call_time_sets
      (Tuple
         [
           Int 1;
           Tuple [ Name "Send"; Braces (Tick 0) ];
           Tuple [ Name "Send"; Braces (Tick 1) ];
         ])
      "listed twice";
    rejects "reversed interval" call_time_sets
      (Interval (Closed (Int 7), Closed (Int 1)))
      "must satisfy n <= m";
    rejects "negative duration" call_time_sets (Int (-1)) "must be non-negative";
    rejects "no durations" call_time_sets
      (Braces (Inter (Tick 1, Tick 2)))
      "is empty";
    rejects "element" call_time_sets (Name "Low") "not names such as `Low`";
    reads "element" flow_sensitive_levels (Name "High") "High";
    reads "outputs" flow_sensitive_levels
      (Tuple
         [
           Name "High";
           Tuple [ Name "Board"; Name "Low" ];
           Tuple [ Name "Audit"; Name "High" ];
         ])
      "(High, (Audit, High), (Board, Low))";
    reads "top" flow_sensitive_levels Top "⊤";
    reads "other outputs" flow_sensitive_levels
      (Tuple
         [
           Name "High";
           Tuple [ Name "_"; Name "Low" ];
           Tuple [ Name "Board"; Name "High" ];
         ])
      "(High, (Board, High), (_, Low))";
    rejects "output listed twice" flow_sensitive_levels
      (Tuple
         [
           Name "High";
           Tuple [ Name "Board"; Name "Low" ];
           Tuple [ Name "Board"; Name "High" ];
         ])
      "listed twice";
    rejects "unknown element of an output" flow_sensitive_levels
      (Tuple [ Name "Low"; Tuple [ Name "Board"; Name "Medium" ] ])
      "unknown element `Medium`";
    rejects "output without an element" flow_sensitive_levels
      (Tuple [ Name "Low"; Name "Board" ])
      "outputs are pairs";
    rejects "integer" flow_sensitive_levels (Int 3)
      "tuples `(l, (Output, l1), ...)`";
    reads "count" at_most_counts (Tuple [ Name "Send"; Int 3 ]) "(Send, 3)";
    reads "counts" at_most_counts
      (Tuple [ Tuple [ Name "Send"; Int 3 ]; Tuple [ Name "Auth"; Int 1 ] ])
      "((Auth, 1), (Send, 3))";
    reads "unbounded count" at_most_counts
      (Tuple [ Tuple [ Name "Send"; Inf ]; Tuple [ Name "_"; Int 1 ] ])
      "((Send, ∞), (_, 1))";
    reads "every operation" at_most_counts (Int 2) "2";
    reads "top" at_most_counts Top "∞";
    rejects "negative count" at_most_counts
      (Tuple [ Name "Send"; Int (-1) ])
      "in the entry of `Send`, grades must be non-negative";
    rejects "element" at_most_counts (Name "Low") "not names such as `Low`";
    reads "count" at_least_counts (Tuple [ Name "Rinse"; Int 3 ]) "(Rinse, 3)";
    reads "counts" at_least_counts
      (Tuple [ Tuple [ Name "Test"; Int 1 ]; Tuple [ Name "Approve"; Int 2 ] ])
      "((Approve, 2), (Test, 1))";
    reads "count unbounded above" at_least_counts
      (Tuple [ Name "Rinse"; Interval (Closed (Int 3), Unbounded) ])
      "(Rinse, 3)";
    reads "open count" at_least_counts
      (Tuple [ Name "Rinse"; Interval (Open (Int 3), Unbounded) ])
      "(Rinse, 4)";
    reads "other operations" at_least_counts
      (Tuple [ Tuple [ Name "Rinse"; Int 3 ]; Tuple [ Name "_"; Int 1 ] ])
      "((Rinse, 3), (_, 1))";
    reads "every operation" at_least_counts (Int 2) "2";
    reads "top" at_least_counts Top "0";
    rejects "unbounded count" at_least_counts
      (Tuple [ Name "Rinse"; Inf ])
      "in the entry of `Rinse`, grades are plain integers, not `∞`";
    rejects "count bounded above" at_least_counts
      (Tuple [ Name "Rinse"; Interval (Closed (Int 1), Closed (Int 3)) ])
      "lower bounds are unbounded above";
    rejects "negative count" at_least_counts
      (Tuple [ Name "Rinse"; Int (-1) ])
      "in the entry of `Rinse`, grades must be non-negative";
    reads "time and energy" time_upper_energy
      (Tuple [ Int 5; Int 12 ])
      "(5, 12)";
    reads "unbounded energy" time_upper_energy (Tuple [ Int 5; Inf ]) "(5, ∞)";
    reads "open time bound" time_upper_energy
      (Tuple [ Interval (Closed (Int 0), Open (Int 5)); Int 2 ])
      "(4, 2)";
    reads "top" time_upper_energy Top "(∞, ∞)";
    rejects "energy alone" time_upper_energy (Int 3) "grades are pairs";
    rejects "negative energy" time_upper_energy
      (Tuple [ Int 5; Int (-1) ])
      "in the second component (`energy`), grades must be non-negative";
    reads "decimal" error_bounds (Rat (Rational.make 1 1000)) "0.001";
    reads "quotient" error_bounds (Rat (Rational.make 1 3)) "1/3";
    reads "zero" error_bounds (Int 0) "0";
    reads "one" error_bounds (Int 1) "1";
    reads "top" error_bounds Top "1";
    rejects "above one" error_bounds
      (Rat (Rational.make 3 2))
      "grades must be at most 1";
    rejects "negative" error_bounds
      (Rat (Rational.make (-1) 2))
      "grades must be non-negative";
    rejects "infinity" error_bounds Inf "not `∞`";
    rejects "interval" error_bounds
      (Interval (Closed (Int 0), Closed (Rat (Rational.make 1 2))))
      "not intervals";
    reads "cost in every mode" mode_switch_costs (Int 3) "3";
    reads "transition" mode_switch_costs
      (Tuple [ Name "Off"; Name "On"; Int 2 ])
      "(Off, On, 2)";
    reads "transitions" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "On"; Name "On"; Int 3 ];
           Tuple [ Name "Off"; Name "Off"; Inf ];
         ])
      "((Off, Off, ∞), (On, On, 3))";
    reads "stuck from a mode" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "Off"; Name "Off"; Int 18 ];
           Tuple [ Name "On"; Name "Stuck"; Int 6 ];
         ])
      "((Off, Off, 18), (On, Stuck, 6))";
    reads "stuck at no cost left implicit" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "Off"; Name "On"; Int 2 ];
           Tuple [ Name "On"; Name "Stuck"; Int 0 ];
         ])
      "(Off, On, 2)";
    reads "stuck besides another trace" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "On"; Name "On"; Int 2 ];
           Tuple [ Name "On"; Name "Stuck"; Int 0 ];
         ])
      "((On, On, 2), (On, Stuck, 0))";
    reads "stuck everywhere" mode_switch_costs
      (Tuple [ Name "Stuck"; Name "Stuck"; Int 0 ])
      "(Stuck, Stuck, 0)";
    reads "stuck in every mode named" mode_switch_costs
      (Tuple [ Name "On"; Name "Stuck"; Int 0 ])
      "(Stuck, Stuck, 0)";
    reads "the stuck row" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "Off"; Name "Off"; Int 1 ];
           Tuple [ Name "Stuck"; Name "Stuck"; Int 0 ];
         ])
      "(Off, Off, 1)";
    reads "top" mode_switch_costs Top "⊤";
    rejects "change of mode at no cost" mode_switch_costs
      (Tuple [ Name "On"; Name "Off"; Int 0 ])
      "in the cost from `On` to `Off`, a change of mode costs at least 1";
    rejects "leaving the stuck mode" mode_switch_costs
      (Tuple [ Name "Stuck"; Name "On"; Int 1 ])
      "no trace leaves the mode `Stuck`";
    rejects "staying stuck at a cost" mode_switch_costs
      (Tuple [ Name "Stuck"; Name "Stuck"; Int 1 ])
      "which it keeps at cost 0";
    rejects "negative cost" mode_switch_costs
      (Tuple [ Name "Off"; Name "On"; Int (-1) ])
      "in the cost from `Off` to `On`, costs must be non-negative";
    rejects "pair listed twice" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "On"; Name "On"; Int 3 ];
           Tuple [ Name "On"; Name "On"; Int 4 ];
         ])
      "listed twice";
    reads "modes not named" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "On"; Name "On"; Int 2 ];
           Tuple [ Name "_"; Name "_"; Int 1 ];
           Tuple [ Name "_"; Name "Stuck"; Int 0 ];
         ])
      "((On, On, 2), (_, _, 1), (_, Stuck, 0))";
    reads "to and from the modes not named" mode_switch_costs
      (Tuple
         [
           Tuple [ Name "On"; Name "_"; Int 1 ];
           Tuple [ Name "_"; Name "On"; Int 2 ];
           Tuple [ Name "_"; Name "≠"; Inf ];
         ])
      "((On, _, 1), (_, On, 2), (_, ≠, ∞))";
    rejects "change to a mode not named at no cost" mode_switch_costs
      (Tuple [ Name "On"; Name "_"; Int 0 ])
      "in the cost from `On` to `_`, a change of mode costs at least 1";
    rejects "change between modes not named at no cost" mode_switch_costs
      (Tuple [ Name "_"; Name "≠"; Int 0 ])
      "a change of mode costs at least 1";
    rejects "another mode not named after a mode named" mode_switch_costs
      (Tuple [ Name "On"; Name "≠"; Int 1 ])
      "only an entry from `_` ends in `≠`";
    rejects "pair" mode_switch_costs (Tuple [ Int 1; Int 2 ]) "not pairs";
    reads "operation in every mode" mode_times (Braces (Letter "Take")) "{Take}";
    reads "operation changing the mode" mode_times
      (Tuple [ Braces (Letter "Take"); Name "Cold"; Name "Out" ])
      "({Take}, Cold, Out)";
    reads "operation of several modes" mode_times
      (Tuple
         [
           Braces (Letter "Mix");
           Tuple [ Name "Out"; Name "Out" ];
           Tuple [ Name "Cold"; Name "Cold" ];
         ])
      "({Mix}, (Cold, Cold), (Out, Out))";
    reads "delay" mode_times (Int 3) "3";
    reads "interval of delays" mode_times
      (Interval (Closed (Int 1), Closed (Rat (Rational.make 5 2))))
      "[1, 2.5]";
    reads "specification" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Interval (Closed (Int 0), Closed (Int 30)) ];
         ])
      "(Cold, Cold, (Out, [0, 30]))";
    reads "specification with a total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Out";
           Tuple [ Name "Out"; Int 0 ];
           Interval (Closed (Int 1), Unbounded);
         ])
      "(Cold, Out, (Out, 0), [1, ∞))";
    reads "specifications with the modes not named" mode_times
      (Tuple
         [
           Tuple [ Name "Cold"; Name "Cold" ];
           Tuple
             [
               Name "_";
               Name "_";
               Tuple [ Name "_"; Interval (Closed (Int 0), Closed (Int 5)) ];
             ];
           Tuple [ Name "_"; Name "Stuck" ];
         ])
      "((Cold, Cold), (_, _, (_, [0, 5])), (_, Stuck))";
    reads "bounds at most the total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Interval (Closed (Int 0), Closed (Int 60)) ];
           Interval (Closed (Int 0), Closed (Int 30));
         ])
      "(Cold, Cold, [0, 30])";
    reads "stuck everywhere" mode_times
      (Tuple [ Name "Stuck"; Name "Stuck" ])
      "(Stuck, Stuck)";
    reads "top" mode_times Top "⊤";
    rejects "change of mode at no time" mode_times
      (Tuple [ Name "On"; Name "Off"; Int 0 ])
      "in the entry from `On` to `Off`, a change of mode takes a positive time";
    rejects "time in a mode beyond the total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Int 40 ];
           Interval (Closed (Int 0), Closed (Int 30));
         ])
      "the time in `Out` exceeds the total time";
    rejects "time in the stuck mode" mode_times
      (Tuple [ Name "Cold"; Name "Cold"; Tuple [ Name "Stuck"; Int 1 ] ])
      "no time is spent in the mode `Stuck`";
    rejects "leaving the stuck mode" mode_times
      (Tuple [ Name "Stuck"; Name "On" ])
      "no trace leaves the mode `Stuck`";
    rejects "two totals" mode_times
      (Tuple [ Name "Cold"; Name "Cold"; Int 1; Int 2 ])
      "the total time is bounded twice";
    rejects "a mode bounded twice" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Int 1 ];
           Tuple [ Name "Out"; Int 2 ];
         ])
      "the time in `Out` is bounded twice";
    rejects "pair listed twice" mode_times
      (Tuple
         [
           Tuple [ Name "On"; Name "On" ]; Tuple [ Name "On"; Name "On"; Int 2 ];
         ])
      "listed twice";
    rejects "open interval" mode_times
      (Interval (Open (Int 1), Closed (Int 2)))
      "intervals of times are closed";
    rejects "negative delay" mode_times (Int (-1)) "times must be non-negative";
    rejects "operation of a sequence" mode_times
      (Tuple [ Braces (Seq (Letter "A", Letter "B")); Name "On"; Name "Off" ])
      "an operation is written `{X}` of a single operation `X`, not `{A; B}`";
    rejects "operation of a cost" mode_times
      (Tuple [ Braces (Letter "A"); Name "On"; Int 1 ])
      "the modes of an operation are written";
    rejects "another mode not named after a mode named" mode_times
      (Tuple [ Name "On"; Name "≠" ])
      "only an entry from `_` ends in `≠`";
    rejects "element" mode_times (Name "Low") "not names such as `Low`";
    rejects "times in the modes above the total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Interval (Closed (Int 5), Closed (Int 9)) ];
           Tuple [ Name "Hot"; Interval (Closed (Int 5), Closed (Int 9)) ];
           Interval (Closed (Int 0), Closed (Int 8));
         ])
      "in the entry from `Cold` to `Cold`, the times in the modes sum to no \
       time within the total time";
    rejects "times in the modes below the total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Cold"; Interval (Closed (Int 0), Closed (Int 1)) ];
           Tuple [ Name "_"; Int 0 ];
           Interval (Closed (Int 5), Closed (Int 6));
         ])
      "the times in the modes sum to no time within the total time";
    reads "times in the modes below the total, another mode unconstrained"
      mode_times
      (Tuple
         [
           Tuple
             [
               Name "Cold";
               Name "Cold";
               Tuple [ Name "Cold"; Interval (Closed (Int 0), Closed (Int 1)) ];
               Tuple [ Name "_"; Int 0 ];
               Interval (Closed (Int 5), Closed (Int 6));
             ];
           Tuple [ Name "Hot"; Name "Hot" ];
         ])
      "((Cold, Cold, (Cold, [0, 1]), (_, 0), [5, 6]), (Hot, Hot))";
    reads "times in the modes summing within the total" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "Out"; Interval (Closed (Int 2), Closed (Int 5)) ];
           Tuple [ Name "Hot"; Interval (Closed (Int 2), Closed (Int 5)) ];
           Interval (Closed (Int 0), Closed (Int 8));
         ])
      "(Cold, Cold, (Hot, [2, 5]), (Out, [2, 5]), [0, 8])";
    rejects "change of mode without time in its start mode" mode_times
      (Tuple [ Name "Cold"; Name "Out"; Tuple [ Name "Cold"; Int 0 ] ])
      "in the entry from `Cold` to `Out`, a change of mode spends a positive \
       time in its start mode `Cold`";
    rejects "change from a mode not named without time in it" mode_times
      (Tuple [ Name "_"; Name "Out"; Tuple [ Name "_"; Int 0 ] ])
      "a change of mode spends a positive time in its start mode `_`";
    reads "change into a mode not named" mode_times
      (Tuple [ Name "Cold"; Name "_"; Tuple [ Name "_"; Int 0 ] ])
      "(Cold, _, (_, 0))";
    rejects "modes not named bounded from a positive time" mode_times
      (Tuple
         [
           Name "Cold";
           Name "Cold";
           Tuple [ Name "_"; Interval (Closed (Int 1), Closed (Int 2)) ];
         ])
      "the time in `_` has the lower end 0";
    reads "integer" time_lower (Int 3) "3";
    reads "top" time_lower Top "0";
    rejects "infinity" time_lower Inf "not `∞`";
    rejects "pair" time_lower (Tuple [ Int 1; Int 5 ]) "unbounded above";
    reads "infinity" time_upper Inf "∞";
    reads "top" time_upper Top "∞";
    rejects "name" time_upper (Name "Low") "not names such as `Low`";
    reads "interval" time_interval
      (Interval (Closed (Int 1), Closed (Int 5)))
      "[1, 5]";
    reads "open interval" time_interval
      (Interval (Closed (Int 3), Unbounded))
      "[3, ∞)";
    reads "top" time_interval Top "[0, ∞)";
    rejects "reversed interval" time_interval
      (Interval (Closed (Int 5), Closed (Int 3)))
      "n <= m";
    rejects "infinite lower end" time_interval
      (Interval (Closed Inf, Unbounded))
      "endpoints";
    reads "pair" time_interval (Tuple [ Int 3; Inf ]) "[4, ∞)";
    rejects "pair of a name" time_interval
      (Tuple [ Name "Low"; Int 3 ])
      "not pairs";
    rejects "integer" time_interval (Int 3) "not plain integers";
    reads "top" traces_lower Top "{skip}";
    reads "sequences" traces_lower
      (Braces (union (seq send (Tick 3)) (Letter "Read")))
      "{Read | Send; 3}";
    reads "top" traces_upper Top "⊤";
    reads "the empty trace" traces_upper
      (Braces (union send Skip))
      "{skip | Send}";
    reads "the empty trace and the delay 0" traces_upper
      (Braces (union (seq send Skip) (Tick 0)))
      "{skip | Send}";
    reads "concatenation of a union" traces_upper
      (Braces (seq (union send (Tick 2)) (Tick 1)))
      "{Send; 1 | 3}";
    rejects "repetition" traces_upper (Braces (Star send)) "repetition `*`";
    rejects "intersection" traces_upper (Braces (Inter (send, send))) "`&`";
    rejects "complement" traces_upper (Braces (Compl send)) "`~`";
    rejects "wildcard" traces_upper (Braces (seq Any send)) "`_`";
    rejects "pair" traces_upper (Tuple [ Int 1; Int 2 ]) "not pairs";
    reads "top" traces_interval Top "[{skip}, ∞)";
    reads "unbounded upper component" traces_interval (span (Braces send) Inf)
      "[{Send}, ∞)";
    reads "top upper component" traces_interval
      (Interval (Closed (Braces send), Closed Top))
      "[{Send}, ∞)";
    reads "interval of integers" traces_interval (span (Int 1) (Int 2))
      "[{1}, {2}]";
    reads "integer" traces_interval (Int 2) "[{2}, {2}]";
    rejects "reversed interval" traces_interval (span (Int 5) (Int 3)) "n <= m";
    reads "open interval of integers" traces_interval
      (Tuple [ Int 1; Int 4 ])
      "[{2}, {3}]";
    reads "interval of integers open below" traces_interval
      (Interval (Open (Int 1), Unbounded))
      "[{2}, ∞)";
    rejects "open interval of no integer" traces_interval
      (Tuple [ Int 1; Int 2 ])
      "the interval contains no integer";
    rejects "open endpoint of a set of traces" traces_interval
      (Interval (Open (Braces send), Closed (Braces send)))
      "an endpoint that is not a number is closed";
    rejects "pair" traces_interval
      (Tuple [ Braces send; Braces send ])
      "intervals are written `[L, U]` or `[L, ∞)`, not as pairs `(L, U)`";
    rejects "interval unbounded below" traces_interval (span Top (Braces send))
      "intervals are bounded below, written `[L, U]` or `[L, ∞)`";
    rejects "fractional delay" traces_upper
      (Braces (seq send (Frac (Rational.make 1 2))))
      "whole numbers of time steps";
    rejects "fraction" traces_lower (Rat (Rational.make 1 2)) "not fractions";
    rejects "fraction" traces_interval (Rat (Rational.make 1 2)) "not fractions";
    rejects "name" traces_interval (Name "Send")
      "grades are intervals `[{...}, {...}]` of sets of traces";
    rejects "fractional delay" regex_upper
      (Braces (Star (Frac (Rational.make 1 2))))
      "whole numbers of time steps";
    rejects "fractional delay" call_time_sets
      (Braces (Frac (Rational.make 1 2)))
      "whole numbers of time steps";
    rejects "fractional interval of delays" regex_upper
      (Braces
         (Seq (send, Delays (Closed Rational.zero, Open (Rational.make 1 2)))))
      "whole numbers of time steps";
    rejects "interval of no whole delay" regex_upper
      (Braces
         (Seq (send, Delays (Open Rational.zero, Open (Rational.of_int 1)))))
      "the interval `(0, 1)` contains no whole number of time steps";
    reads "interval of ticks" call_time_sets
      (Braces (Delays (Open (Rational.of_int 1), Unbounded)))
      "[2, ∞)";
    reads "bounded interval of ticks" call_time_sets
      (Braces (Delays (Open (Rational.of_int 1), Open (Rational.of_int 5))))
      "[2, 4]";
    rejects "interval of delays" rational_banked_traces_upper
      (Braces (Delays (Closed Rational.zero, Closed (Rational.make 1 2))))
      "without the interval of delays `[0, 0.5]`";
    reads "interval of delays" rational_regex_upper
      (Braces
         (Seq (send, Delays (Open Rational.zero, Closed (Rational.make 1 2)))))
      "{Send; (0, 0.5]}";
    reads "open interval of delays" rational_regex_upper
      (Braces (Delays (Open (Rational.make 1 2), Open (Rational.of_int 3))))
      "{(0.5, 3)}";
    reads "fraction" rational_regex_upper (Rat (Rational.make 3 2)) "{1.5}";
    reads "top" rational_regex_upper Top "⊤";
    reads "all timed words" rational_regex_upper (Braces (Star Any)) "⊤";
    reads "complement of a delay" rational_regex_upper (Braces (Compl (Tick 1)))
      "{~1}";
    reads "repeated fraction" rational_regex_upper
      (Braces (Star (Frac (Rational.make 1 2))))
      "{(0.5)*}";
    rejects "empty language" rational_regex_upper
      (Braces (Inter (send, Delays (Closed Rational.zero, Unbounded))))
      "denotes the empty language";
    rejects "negative delay" rational_regex_upper
      (Braces (Frac (Rational.make (-1) 2)))
      "delays are non-negative";
    rejects "negative fraction" rational_regex_upper
      (Rat (Rational.make (-1) 2))
      "must be non-negative";
    reads "fractional delays" rational_banked_traces_lower
      (Braces
         (union
            (seq send (Frac (Rational.make 1 2)))
            (seq (Frac (Rational.make 1 3)) (Tick 1))))
      "{Send; 0.5 | 4/3}";
    reads "fraction" rational_banked_traces_upper
      (Rat (Rational.make 3 2))
      "{1.5}";
    reads "top" rational_banked_traces_upper Top "⊤";
    reads "adjacent delays merged" rational_banked_traces_upper
      (Braces (seq (Frac (Rational.make 1 2)) (Frac (Rational.make 1 2))))
      "{1}";
    rejects "negative fraction" rational_banked_traces_upper
      (Rat (Rational.make (-1) 2))
      "must be non-negative";
    rejects "repetition" rational_banked_traces_upper (Braces (Star send))
      "repetition `*`";
    reads "interval of fractions" rational_banked_traces_interval
      (span (Rat (Rational.make 1 2)) (Rat (Rational.make 3 2)))
      "[{0.5}, {1.5}]";
    reads "fraction" rational_banked_traces_interval
      (Rat (Rational.make 1 4))
      "[{0.25}, {0.25}]";
    rejects "reversed interval of fractions" rational_banked_traces_interval
      (span (Rat (Rational.make 3 2)) (Int 1))
      "n <= m";
    rejects "pair of fractions" rational_banked_traces_interval
      (Tuple [ Rat (Rational.make 1 2); Rat (Rational.make 3 2) ])
      "an open endpoint denotes an infinite set of traces, which these grades \
       do not express";
    rejects "half-open interval of fractions" rational_banked_traces_interval
      (Interval (Closed (Rat (Rational.make 1 2)), Open (Int 2)))
      "an open endpoint denotes an infinite set of traces";
    reads "top" inclusion_upper Top "⊤";
    reads "concatenation of a union" inclusion_upper
      (Braces (seq (union send (Tick 2)) (Tick 1)))
      "{Send; 1 | 3}";
    reads "integer" inclusion_upper (Int 2) "{2}";
    rejects "repetition" inclusion_upper (Braces (Star send)) "repetition `*`";
    rejects "pair" inclusion_upper (Tuple [ Int 1; Int 2 ]) "not pairs";
    rejects "negative integer" inclusion_upper (Int (-1)) "must be non-negative";
    rejects "fraction" inclusion_upper (Rat (Rational.make 1 2)) "not fractions";
    reads "fraction" rational_inclusion_upper (Rat (Rational.make 3 2)) "{1.5}";
    reads "adjacent delays merged" rational_inclusion_upper
      (Braces (seq (Frac (Rational.make 1 2)) (Frac (Rational.make 1 2))))
      "{1}";
    reads "Low" lattice_grade (Name "Low") "Low";
    reads "High" lattice_grade (Name "High") "High";
    reads "top" lattice_grade Top "High";
    rejects "unknown element" lattice_grade (Name "Medium")
      "unknown element `Medium`";
    rejects "integer" lattice_grade (Int 0) "not plain integers";
    reads "pair" time_lower_lattice (lit_of_pair 3 "High") "(3, High)";
    reads "top" time_lower_lattice Top "(0, High)";
    reads "component tops" time_lower_lattice (Tuple [ Top; Top ]) "(0, High)";
    reads "pair" time_upper_lattice (Tuple [ Inf; Name "Low" ]) "(∞, Low)";
    reads "top" time_upper_lattice Top "(∞, High)";
    rejects "first component" time_lower_lattice
      (Tuple [ Name "Low"; Name "Low" ])
      "in the first component (`time-lower-bound`)";
    rejects "second component" time_upper_lattice (lit_of_pair 3 "Medium")
      "in the second component (`lattice`), unknown element";
    rejects "integer" time_lower_lattice (Int 3) "grades are pairs";
    rejects "triple" time_lower_lattice
      (Tuple [ Int 3; Name "Low"; Int 1 ])
      "not tuples";
  ]

(* Negative delays in brace literals, which the parser does not produce, are
   rejected by the regular trace languages and the call-time sets. *)
let negative_delays =
  let open Grade in
  let q n = Rational.of_int n in
  let grades =
    [
      (module Grades.RegularTraceLanguages : Grade.S);
      (module Grades.RegularTraceLanguagesPlain : Grade.S);
      (module Grades.RegularTraceLanguagesDerivative : Grade.S);
      (module Grades.RegularTraceLanguagesRational : Grade.S);
      (module Grades.RegularTraceLanguagesRational.Automata : Grade.S);
      call_time_sets;
    ]
  in
  let literals =
    [
      ("negative delay", Braces (Tick (-2)));
      ("negative delay in a sequence", Braces (Seq (Tick 1, Tick (-1))));
      ("negative fraction", Braces (Frac (Rational.make (-1) 2)));
      ( "interval from a negative delay",
        Braces (Delays (Closed (q (-1)), Closed (q 2))) );
      ( "interval open at a negative delay",
        Braces (Delays (Open (q (-1)), Unbounded)) );
      ("interval unbounded below", Braces (Delays (Unbounded, Closed (q 2))));
    ]
  in
  List.concat_map
    (fun grade ->
      List.map
        (fun (name, lit) -> rejects name grade lit "delays are non-negative")
        literals)
    grades

(* Every grade reads its own top back from the literal [⊤]. *)
let tops =
  List.concat_map
    (fun (name, (module G : Grade.S)) ->
      [
        check
          (name ^ ": ⊤ is the top")
          (G.equal bounds (G.of_lit Grade.Top) G.top)
          (G.show (G.of_lit Grade.Top));
      ])
    GradeRegistry.grade_modules

let registry =
  [
    expect "registry: the default comes first" Fun.id
      ~expected:"time-lower-bound"
      (fst (List.hd GradeRegistry.grade_modules));
    expect "registry: grades reading an element" show_names
      ~expected:[ "lattice"; "flow-sensitive-levels" ]
      (GradeRegistry.accepting (Grade.Name "High"));
    expect "registry: grades reading a pair of a time and an element" show_names
      ~expected:[ "time-lower-bound-lattice"; "time-upper-bound-lattice" ]
      (GradeRegistry.accepting (lit_of_pair 3 "High"));
    expect "registry: grades reading an open interval" show_names
      ~expected:
        [
          "time-lower-bound";
          "time-interval";
          "time-lower-bound-rational";
          "time-interval-rational";
          "banked-traces-interval";
          "banked-traces-interval-rational";
          "banked-regex-interval-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-interval";
          "timed-regex-interval-rational";
          "timed-regex-finite-interval";
          "timed-regex-finite-interval-rational";
          "call-time-sets";
          "mode-times";
          "at-least-counts";
          "at-least-counts-with-top";
          "inter-arrival";
        ]
      (GradeRegistry.accepting (span (Grade.Int 3) Grade.Inf));
    expect "registry: grades reading an interval of brace literals" show_names
      ~expected:
        [
          "banked-traces-interval";
          "banked-traces-interval-rational";
          "banked-regex-interval-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-interval";
          "timed-regex-interval-rational";
          "timed-regex-finite-interval";
          "timed-regex-finite-interval-rational";
        ]
      (GradeRegistry.accepting
         (span (Grade.Braces (Grade.Letter "A"))
            (Grade.Braces (Grade.Letter "B"))));
    expect "registry: grades reading a pair of brace literals" show_names
      ~expected:[]
      (GradeRegistry.accepting
         (Grade.Tuple
            [ Grade.Braces (Grade.Letter "A"); Grade.Braces (Grade.Letter "B") ]));
    expect "registry: grades reading a pair of a number and `∞`" show_names
      ~expected:
        [
          "time-lower-bound";
          "time-interval";
          "time-lower-bound-rational";
          "time-interval-rational";
          "banked-traces-interval";
          "banked-regex-interval-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-interval";
          "timed-regex-interval-rational";
          "timed-regex-finite-interval";
          "timed-regex-finite-interval-rational";
          "time-upper-bound-energy";
          "watermarks";
          "call-time-sets";
          "at-least-counts";
          "at-least-counts-with-top";
          "inter-arrival";
        ]
      (GradeRegistry.accepting (Grade.Tuple [ Grade.Int 3; Grade.Inf ]));
    expect "registry: grades reading an interval unbounded below" show_names
      ~expected:[]
      (GradeRegistry.accepting (span Grade.Top (Grade.Int 3)));
    expect "registry: grades reading a fraction" show_names
      ~expected:
        [
          "time-lower-bound-rational";
          "time-upper-bound-rational";
          "finite-run-sets-rational";
          "banked-traces-lower-bound-rational";
          "banked-traces-upper-bound-rational";
          "banked-traces-interval-rational";
          "regular-trace-languages-rational-symbolic";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
          "timed-regex-finite-lower-bound-rational";
          "timed-regex-finite-upper-bound-rational";
          "timed-regex-finite-interval-rational";
          "mode-times";
          "inter-arrival";
        ]
      (GradeRegistry.accepting (Grade.Rat (Rational.make 3 2)));
    expect "registry: grades reading a fractional delay in braces" show_names
      ~expected:
        [
          "finite-run-sets-rational";
          "banked-traces-lower-bound-rational";
          "banked-traces-upper-bound-rational";
          "banked-traces-interval-rational";
          "regular-trace-languages-rational-symbolic";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
          "timed-regex-finite-lower-bound-rational";
          "timed-regex-finite-upper-bound-rational";
          "timed-regex-finite-interval-rational";
          "inter-arrival";
        ]
      (GradeRegistry.accepting (Grade.Braces (Grade.Frac (Rational.make 1 2))));
    expect "registry: grades reading fractional running-time bounds" show_names
      ~expected:
        [
          "banked-traces-lower-bound-rational";
          "banked-traces-upper-bound-rational";
          "banked-traces-interval-rational";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
          "timed-regex-finite-lower-bound-rational";
          "timed-regex-finite-upper-bound-rational";
          "timed-regex-finite-interval-rational";
          "mode-times";
          "inter-arrival";
        ]
      (GradeRegistry.accepting_bounds (Grade.Rat (Rational.make 1 2)));
    expect "registry: grades with a fractional delay" show_names
      ~expected:
        [
          "time-lower-bound-rational";
          "time-upper-bound-rational";
          "time-interval-rational";
          "finite-run-sets-rational";
          "banked-traces-lower-bound-rational";
          "banked-traces-upper-bound-rational";
          "banked-traces-interval-rational";
          "regular-trace-languages-rational-symbolic";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
          "timed-regex-finite-lower-bound-rational";
          "timed-regex-finite-upper-bound-rational";
          "timed-regex-finite-interval-rational";
          "lattice";
          "time-interval-lattice";
          "flow-sensitive-levels";
          "mode-times";
          "error-bounds";
          "inter-arrival";
        ]
      (GradeRegistry.accepting_delay (Grade.Rat (Rational.make 1 2)));
    expect "registry: every grade has a whole delay" show_names
      ~expected:
        (List.concat_map
           (fun (g : GradeRegistry.group) ->
             List.filter_map
               (fun (name, (info : GradeRegistry.info)) ->
                 if info.visibility = Everywhere then Some name else None)
               g.grades)
           GradeRegistry.groups)
      (GradeRegistry.accepting_delay (Grade.Int 2));
    expect "registry: grades reading a repetition" show_names
      ~expected:
        [
          "regular-trace-languages-symbolic";
          "regular-trace-languages-rational-symbolic";
          "banked-regex-lower-bound-symbolic";
          "banked-regex-upper-bound-symbolic";
          "banked-regex-interval-symbolic";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound";
          "timed-regex-upper-bound";
          "timed-regex-interval";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
        ]
      (GradeRegistry.accepting (Grade.Braces (Grade.Star (Grade.Letter "A"))));
    expect "registry: grades reading an interval of delays" show_names
      ~expected:
        [
          "regular-trace-languages-rational-symbolic";
          "banked-regex-lower-bound-rational-symbolic";
          "banked-regex-upper-bound-rational-symbolic";
          "banked-regex-interval-rational-symbolic";
          "timed-regex-lower-bound-rational";
          "timed-regex-upper-bound-rational";
          "timed-regex-interval-rational";
          "timed-regex-finite-lower-bound-rational";
          "timed-regex-finite-upper-bound-rational";
          "timed-regex-finite-interval-rational";
          "inter-arrival";
        ]
      (GradeRegistry.accepting
         (Grade.Braces
            (Grade.Delays
               (Grade.Open Rational.zero, Grade.Open (Rational.of_int 1)))));
    expect "registry: grades accepted but listed nowhere" show_names
      ~expected:
        [
          "regular-trace-languages-letter-automata";
          "regular-trace-languages-rational-automata";
          "regular-trace-languages-symbolic-by-letters";
          "regular-trace-languages-letter-derivatives";
          "banked-regex-lower-bound-letter-automata";
          "banked-regex-upper-bound-letter-automata";
          "banked-regex-interval-letter-automata";
          "banked-regex-lower-bound-rational-automata";
          "banked-regex-upper-bound-rational-automata";
          "banked-regex-interval-rational-automata";
          "banked-regex-lower-bound-symbolic-by-letters";
          "banked-regex-upper-bound-symbolic-by-letters";
          "banked-regex-interval-symbolic-by-letters";
          "banked-regex-lower-bound-letter-derivatives";
          "banked-regex-upper-bound-letter-derivatives";
          "banked-regex-interval-letter-derivatives";
        ]
      (List.concat_map
         (fun (g : GradeRegistry.group) ->
           List.filter_map
             (fun (name, (info : GradeRegistry.info)) ->
               if info.visibility = Hidden then Some name else None)
             g.grades)
         GradeRegistry.groups);
    expect "registry: the regular grades describe their implementations"
      show_names
      ~expected:
        (List.filter
           (fun name ->
             List.exists
               (fun prefix -> String.starts_with ~prefix name)
               [
                 "regular-trace-languages-";
                 "banked-regex-";
                 "timed-regex-";
                 "timed-regex-finite-";
               ])
           (List.map fst GradeRegistry.grade_modules))
      (List.concat_map
         (fun (g : GradeRegistry.group) ->
           List.filter_map
             (fun (name, (info : GradeRegistry.info)) ->
               Option.map (fun _ -> name) info.implementation)
             g.grades)
         GradeRegistry.groups);
    expect "registry: distinct groups have distinct short forms" show_names
      ~expected:
        (List.sort_uniq String.compare
           (List.map
              (fun (g : GradeRegistry.group) -> g.short)
              GradeRegistry.groups))
      (List.sort String.compare
         (List.map
            (fun (g : GradeRegistry.group) -> g.short)
            GradeRegistry.groups));
  ]

(* ------------------------------------------------------------------ *)
(* Witnesses                                                           *)
(* ------------------------------------------------------------------ *)

(* Conditions [lhs ≾ rhs] in one rigid [j] over a grade [G], evaluated at
   the witnesses of their constants and, by brute force, at the grades of
   [D.values]; [D.constant] draws a random constant. *)
module Conditions
    (G : Grade.S)
    (D : sig
      val constant : Random.State.t -> G.t
      val values : G.t list
    end) =
struct
  type exp = Rigid | Const of G.t | Mul of exp * exp | Join of exp * exp

  let rec eval j = function
    | Rigid -> j
    | Const c -> c
    | Mul (e, e') -> G.mul (eval j e) (eval j e')
    | Join (e, e') -> G.join (eval j e) (eval j e')

  let rec constants = function
    | Rigid -> []
    | Const c -> [ c ]
    | Mul (e, e') | Join (e, e') -> constants e @ constants e'

  let rec occurrences = function
    | Rigid -> 1
    | Const _ -> 0
    | Mul (e, e') | Join (e, e') -> occurrences e + occurrences e'

  let rec show = function
    | Rigid -> "j"
    | Const c -> G.show c
    | Mul (e, e') -> "(" ^ show e ^ " · " ^ show e' ^ ")"
    | Join (e, e') -> "(" ^ show e ^ " ⊔ " ^ show e' ^ ")"

  let rec random st depth =
    if depth = 0 || Random.State.int st 3 = 0 then
      if Random.State.bool st then Rigid else Const (D.constant st)
    else
      let e = random st (depth - 1) and e' = random st (depth - 1) in
      if Random.State.bool st then Mul (e, e') else Join (e, e')

  let holds (lhs, rhs) j = G.leq bounds (eval j lhs) (eval j rhs)

  let witnesses (lhs, rhs) =
    let degree = Int.max (occurrences lhs) (occurrences rhs) in
    fst (G.witnesses ~degree bounds (constants lhs @ constants rhs))

  (* Whether [cond] holds at every witness. *)
  let at_witnesses cond = List.for_all (holds cond) (witnesses cond)

  (* A condition of [count] random ones of depth at most 3 that holds at
     every witness and fails at a grade of [D.values]. *)
  let incomplete ~count =
    let st = Random.State.make [| 42 |] in
    List.find_opt
      (fun cond ->
        at_witnesses cond && not (List.for_all (holds cond) D.values))
      (List.init count (fun _ -> (random st 3, random st 3)))

  let complete ~count =
    let name = G.name ^ ": witnesses complete on random conditions" in
    match incomplete ~count with
    | None -> check name true ""
    | Some (lhs, rhs) -> check name false (show lhs ^ " ≾ " ^ show rhs)
end

let nat n = Grade.Int n
let up_to n = List.init (n + 1) Fun.id

module Lower_conditions =
  Conditions
    (TimeGrades.LowerBound)
    (struct
      let constant st =
        TimeGrades.LowerBound.of_lit (nat (Random.State.int st 5))

      let values = List.map TimeGrades.LowerBound.of_delay (up_to 60)
    end)

module Upper_conditions =
  Conditions
    (TimeGrades.UpperBound)
    (struct
      let constant st =
        TimeGrades.UpperBound.of_lit
          (if Random.State.int st 8 = 0 then Grade.Inf
           else nat (Random.State.int st 5))

      let values =
        TimeGrades.UpperBound.top
        :: List.map TimeGrades.UpperBound.of_delay (up_to 60)
    end)

(* The intervals [[n, m]] with [n ≤ m ≤ bound], and those from [n] on. *)
let intervals bound =
  List.concat_map
    (fun n ->
      span (nat n) Grade.Inf
      :: List.map
           (fun m -> span (nat n) (nat m))
           (List.init (bound - n + 1) (( + ) n)))
    (up_to bound)

module Interval_conditions =
  Conditions
    (TimeGrades.Interval)
    (struct
      let constant st =
        let n = Random.State.int st 4 in
        TimeGrades.Interval.of_lit
          (span (nat n)
             (if Random.State.int st 6 = 0 then Grade.Inf
              else nat (n + Random.State.int st 3)))

      let values = List.map TimeGrades.Interval.of_lit (intervals 40)
    end)

module Lattice_conditions =
  Conditions
    (TimeLattice)
    (struct
      let element st = if Random.State.bool st then "Low" else "High"

      let constant st =
        TimeLattice.of_lit (lit_of_pair (Random.State.int st 5) (element st))

      let values =
        List.concat_map
          (fun n ->
            [
              TimeLattice.of_lit (lit_of_pair n "Low");
              TimeLattice.of_lit (lit_of_pair n "High");
            ])
          (up_to 60)
    end)

module Flow = LatticeGrades.FlowSensitiveLevels

(* The elements [Low] and [High] of the default lattice. *)
let elements_low_high =
  LatticeGrades.(
    List.map Lattice.of_lit [ Grade.Name "Low"; Grade.Name "High" ])

(* The flow-sensitive grades over the outputs [sinks], each written at an
   element or not at all, and the top. *)
let flow_grades sinks =
  let outputs =
    List.fold_left
      (fun outputs sink ->
        List.concat_map
          (fun ws ->
            ws
            :: List.map
                 (fun element -> ws @ [ (sink, element) ])
                 elements_low_high)
          outputs)
      [ [] ] sinks
  in
  Flow.top
  :: List.concat_map
       (fun element ->
         List.map
           (fun ws ->
             ( element,
               GradeConstructions.Indexed.of_list
                 ~compare:LatticeGrades.WrittenAt.compare ~others:None
                 (List.map (fun (s, l) -> (s, Some l)) ws) ))
           outputs)
       elements_low_high

module Flow_conditions =
  Conditions
    (Flow)
    (struct
      let named = Array.of_list (flow_grades [ "Audit"; "Board" ])
      let constant st = named.(Random.State.int st (Array.length named))
      let values = flow_grades [ "Audit"; "Board"; "Other" ]
    end)

(* The rationals [x/d] in [[0, 30]] with [d ≤ 48], in increasing order. *)
let rational_values =
  List.sort_uniq Rational.compare
    (List.concat_map
       (fun d -> List.init ((30 * d) + 1) (fun x -> Rational.make x d))
       (List.init 48 (( + ) 1)))

(* A random rational with a denominator of at most 4, below 8. *)
let random_rational st =
  Rational.make (Random.State.int st 8) (1 + Random.State.int st 4)

(* The rational lower bound [q], closed, or open where [lo_open] holds. *)
let lower_of ?(lo_open = false) q =
  let lo = Grade.rational_lit q in
  RationalTimeGrades.LowerBound.of_lit
    (Grade.Interval
       ((if lo_open then Grade.Open lo else Grade.Closed lo), Grade.Unbounded))

(* The rational upper bound [q], closed, or open where [hi_open] holds and [q]
   is positive. *)
let upper_of ?(hi_open = false) q =
  let hi = Grade.rational_lit q in
  RationalTimeGrades.UpperBound.of_lit
    (Grade.Interval
       ( Grade.Closed (Grade.Int 0),
         if hi_open && Rational.sign q > 0 then Grade.Open hi
         else Grade.Closed hi ))

(* The lower and the upper bounds at the rationals with denominators up to 6
   in [[0, 6]], closed and open. *)
let coarse_rationals =
  List.filter
    (fun q ->
      Rational.compare q (Rational.of_int 6) <= 0
      && 6 mod Rational.denominator q = 0)
    rational_values

module Rational_lower_conditions =
  Conditions
    (RationalTimeGrades.LowerBound)
    (struct
      let constant st =
        lower_of ~lo_open:(Random.State.bool st) (random_rational st)

      let values =
        List.map RationalTimeGrades.LowerBound.of_delay rational_values
        @ List.map (lower_of ~lo_open:true) coarse_rationals
    end)

module Rational_upper_conditions =
  Conditions
    (RationalTimeGrades.UpperBound)
    (struct
      let constant st =
        if Random.State.int st 8 = 0 then
          RationalTimeGrades.UpperBound.of_lit Grade.Inf
        else upper_of ~hi_open:(Random.State.bool st) (random_rational st)

      let values =
        RationalTimeGrades.UpperBound.top
        :: List.map RationalTimeGrades.UpperBound.of_delay rational_values
        @ List.map (upper_of ~hi_open:true)
            (List.filter (fun q -> Rational.sign q > 0) coarse_rationals)
    end)

(* The rational interval from [q] to [r], [r] possibly [∞], closed at its
   finite endpoints, or open at those where [lo_open] and [hi_open] hold. *)
let interval_of ?(lo_open = false) ?(hi_open = false) q r =
  let lo = Grade.rational_lit q in
  RationalTimeGrades.Interval.of_lit
    (Grade.Interval
       ( (if lo_open then Grade.Open lo else Grade.Closed lo),
         match r with
         | Grade.Inf -> Grade.Unbounded
         | r -> if hi_open then Grade.Open r else Grade.Closed r ))

module Rational_interval_conditions =
  Conditions
    (RationalTimeGrades.Interval)
    (struct
      let constant st =
        let q = random_rational st in
        let width = Random.State.int st 3 in
        let lo_open = width > 0 && Random.State.bool st
        and hi_open = width > 0 && Random.State.bool st in
        interval_of ~lo_open ~hi_open q
          (if Random.State.int st 6 = 0 then Grade.Inf
           else Grade.rational_lit (Rational.add q (Rational.make width 2)))

      (* The endpoints of an ordering are compared separately: the intervals
         [[q, ∞)], [(q, ∞)], [[0, r]] and [[0, r)], and the intervals
         between the rationals with denominators up to 6 in [[0, 6]], closed
         or open at either endpoint. *)
      let values =
        let coarse =
          List.filter
            (fun q -> Rational.compare q (Rational.of_int 6) <= 0)
            (List.filter
               (fun q -> 6 mod Rational.denominator q = 0)
               rational_values)
        in
        let flags =
          [ (false, false); (true, false); (false, true); (true, true) ]
        in
        List.concat_map
          (fun q ->
            [ interval_of q Grade.Inf; interval_of ~lo_open:true q Grade.Inf ])
          rational_values
        @ List.concat_map
            (fun r ->
              interval_of Rational.zero (Grade.rational_lit r)
              ::
              (if Rational.sign r > 0 then
                 [
                   interval_of ~hi_open:true Rational.zero
                     (Grade.rational_lit r);
                 ]
               else []))
            rational_values
        @ List.concat_map
            (fun q ->
              List.concat_map
                (fun r ->
                  match Rational.compare q r with
                  | 0 -> [ interval_of q (Grade.rational_lit r) ]
                  | c when c < 0 ->
                      List.map
                        (fun (lo_open, hi_open) ->
                          interval_of ~lo_open ~hi_open q (Grade.rational_lit r))
                        flags
                  | _ -> [])
                coarse)
            coarse
    end)

(* The error bounds at random rationals with denominators up to 8 in
   [[0, 1]], against the rationals with denominators up to 48 there. *)
module Error_conditions =
  Conditions
    (Grades.ErrorGrades.ErrorBounds)
    (struct
      let constant st =
        let d = 1 + Random.State.int st 8 in
        Rational.make (Random.State.int st (d + 1)) d

      let values =
        List.filter
          (fun q -> Rational.compare q (Rational.of_int 1) <= 0)
          rational_values
    end)

(* [1·j ≾ 1 ⊔ jᵏ], which fails exactly for [j] in [(0, 1/(k-1))]. *)
let power_condition k =
  let open Rational_upper_conditions in
  let one =
    Const (RationalTimeGrades.UpperBound.of_delay (Rational.of_int 1))
  in
  let rec power k = if k = 1 then Rigid else Mul (Rigid, power (k - 1)) in
  (Mul (one, Rigid), Join (one, power k))

(* Conditions [lhs ≾ rhs] in one rigid [j] over a rational time grade [G],
   built from constants with open and closed ends whose denominators divide
   [2]. They are every condition with at most two leaves on either side over
   [A.constants], and every one with three leaves on one side and at most two
   on the other over [A.small]. A condition is settled if it holds at every
   candidate and the witnesses are complete. A settled condition is checked at
   [A.fine ~top ~den], the grades with ends at the multiples of [1/den] up to
   [top], [top] the sum of the finite ends of its constants plus [2] and [den]
   four times the least common multiple of [1], ..., its degree, so that every
   cell between the crossings of its sides contains such an end. *)
module Settled_conditions
    (G : Grade.S)
    (A : sig
      val constants : G.t list
      val small : G.t list
      val fine : top:int -> den:int -> G.t list
    end) =
struct
  include
    Conditions
      (G)
      (struct
        let pool = Array.of_list A.constants
        let constant st = pool.(Random.State.int st (Array.length pool))
        let values = []
      end)

  (* The candidates of [RigidScope.candidates] for a rigid, the unit, the
     top, and the grade of the delay [1], without repetition, then the
     witnesses of the constants, with their completeness. *)
  let candidates ~degree cs =
    let base =
      List.fold_left
        (fun kept c ->
          if List.exists (G.equal bounds c) kept then kept else kept @ [ c ])
        []
        (G.one :: G.top
        :: Option.to_list (Option.map G.of_delay (G.Delay.read (Grade.Int 1))))
    in
    let supplied, completeness = G.witnesses ~degree bounds cs in
    (base, supplied, completeness)

  let finite = function
    | Grade.Closed q | Grade.Open q -> Some q
    | Grade.Unbounded -> None

  (* The finite ends of the durations of a grade, the lower end of a grade
     unbounded above, and the finite upper end. *)
  let ends c =
    match G.duration_bounds bounds c with
    | Some (lo, hi) -> List.filter_map finite [ lo; hi ]
    | None -> []

  let lower_end c =
    match G.duration_bounds bounds c with
    | Some (lo, Grade.Unbounded) -> finite lo
    | _ -> None

  let upper_end c =
    Option.bind (G.duration_bounds bounds c) (fun (_, hi) -> finite hi)

  (* [without_tail ws] is [ws] without the witnesses at the greatest positive
     lower end and at the greatest positive upper end, the tail witnesses. *)
  let without_tail ws =
    let greatest key =
      List.fold_left
        (fun g w ->
          match (key w, g) with
          | Some q, None when Rational.sign q > 0 -> Some q
          | Some q, Some q' when Rational.compare q q' > 0 -> Some q
          | _ -> g)
        None ws
    in
    let at key g w =
      match (key w, g) with
      | Some q, Some q' -> Rational.equal q q'
      | _ -> false
    in
    let lo = greatest lower_end and hi = greatest upper_end in
    List.filter (fun w -> not (at lower_end lo w || at upper_end hi w)) ws

  let atoms pool = Rigid :: List.map (fun c -> Const c) pool

  let binary xs ys =
    List.concat_map
      (fun x -> List.concat_map (fun y -> [ Mul (x, y); Join (x, y) ]) ys)
      xs

  (* The sides with at most two leaves, and those with exactly three. *)
  let small_sides pool = atoms pool @ binary (atoms pool) (atoms pool)

  let three_sides pool =
    let a = atoms pool in
    binary a (binary a a) @ binary (binary a a) a

  let conditions =
    let sides = small_sides A.constants
    and small = small_sides A.small
    and three = three_sides A.small in
    List.filter
      (fun (l, r) -> occurrences l + occurrences r > 0)
      (List.concat_map (fun l -> List.map (fun r -> (l, r)) sides) sides
      @ List.concat_map
          (fun l -> List.concat_map (fun r -> [ (l, r); (r, l) ]) three)
          small)

  let rec gcd a b = if b = 0 then a else gcd b (a mod b)

  let finer (lhs, rhs) =
    let s =
      List.fold_left Rational.add Rational.zero
        (List.concat_map ends (constants lhs @ constants rhs))
    in
    let top = Z.to_int (Z.cdiv (Rational.num s) (Rational.den s)) + 2 in
    let degree = Int.max (occurrences lhs) (occurrences rhs) in
    let lcm =
      List.fold_left (fun m k -> m * k / gcd m k) 1 (List.init degree (( + ) 1))
    in
    A.fine ~top ~den:(4 * lcm)

  (* The first settled condition that fails at a grade of [finer], with that
     grade, and the number of conditions settled by the candidates without the
     tail witnesses that fail at such a grade. *)
  let run () =
    List.fold_left
      (fun (failure, control) ((lhs, rhs) as cond) ->
        let degree = Int.max (occurrences lhs) (occurrences rhs) in
        let base, supplied, completeness =
          candidates ~degree (constants lhs @ constants rhs)
        in
        let holds_at = List.for_all (holds cond) in
        let complete = completeness = Grade.Complete && holds_at base in
        let settled = complete && holds_at supplied in
        let fails () =
          List.find_opt (fun j -> not (holds cond j)) (finer cond)
        in
        let failure =
          match failure with
          | None when settled -> Option.map (fun j -> (cond, j)) (fails ())
          | _ -> failure
        in
        let settled_without_tail =
          settled || (complete && holds_at (without_tail supplied))
        in
        ( failure,
          if settled_without_tail && Option.is_some (fails ()) then control + 1
          else control ))
      (None, 0) conditions

  let checks () =
    let failure, control = run () in
    [
      (let name =
         G.name ^ ": settled conditions hold at open and closed ends"
       in
       match failure with
       | None -> check name true ""
       | Some ((lhs, rhs), j) ->
           check name false
             (show lhs ^ " ≾ " ^ show rhs ^ " fails at j = " ^ G.show j));
      check
        (G.name ^ ": without the tail witnesses a settled condition fails")
        (control > 0) "every condition holds";
    ]
end

let rational (n, d) = Rational.make n d

(* The ends [0], [1/2], [1] and [2] of the constants, and [0] and [1/2] of
   those of the conditions with three leaves on a side. *)
let constant_ends = List.map rational [ (0, 1); (1, 2); (1, 1); (2, 1) ]
let small_ends = List.map rational [ (0, 1); (1, 2) ]

(* The multiples of [1/den] in [[0, top]]. *)
let multiples ~top ~den =
  List.init ((top * den) + 1) (fun k -> Rational.make k den)

(* The lower bounds at [qs], closed and open, and the upper bounds at [qs],
   closed and open where positive, and [∞]. *)
let lower_ends qs =
  List.concat_map (fun q -> [ lower_of q; lower_of ~lo_open:true q ]) qs

let upper_ends qs =
  RationalTimeGrades.UpperBound.top
  :: List.concat_map
       (fun q ->
         upper_of q
         :: (if Rational.sign q > 0 then [ upper_of ~hi_open:true q ] else []))
       qs

module Settled_lower =
  Settled_conditions
    (RationalTimeGrades.LowerBound)
    (struct
      let constants = lower_ends constant_ends
      let small = lower_ends small_ends
      let fine ~top ~den = lower_ends (multiples ~top ~den)
    end)

module Settled_upper =
  Settled_conditions
    (RationalTimeGrades.UpperBound)
    (struct
      let constants = upper_ends constant_ends
      let small = upper_ends small_ends
      let fine ~top ~den = upper_ends (multiples ~top ~den)
    end)

(* The intervals [(lo_open, q, hi_open, r)] from [q] to [r], or to [∞] if [r]
   is [None], open at the ends so marked. *)
let intervals_at =
  List.map (fun (lo_open, q, hi_open, r) ->
      interval_of ~lo_open ~hi_open (rational q)
        (match r with
        | Some r -> Grade.rational_lit (rational r)
        | None -> Grade.Inf))

(* The intervals between two of [qs] and from one of [qs] to [∞], each
   finite end closed or open. *)
let interval_ends qs =
  List.concat_map
    (fun q ->
      List.concat_map
        (fun lo_open ->
          interval_of ~lo_open q Grade.Inf
          :: List.concat_map
               (fun r ->
                 match Rational.compare q r with
                 | 0 when not lo_open ->
                     [ interval_of q (Grade.rational_lit r) ]
                 | c when c < 0 ->
                     List.map
                       (fun hi_open ->
                         interval_of ~lo_open ~hi_open q (Grade.rational_lit r))
                       [ false; true ]
                 | _ -> [])
               qs)
        [ false; true ])
    qs

module Settled_interval =
  Settled_conditions
    (RationalTimeGrades.Interval)
    (struct
      (* Intervals with ends at [0], [1/2], [1], [2] and [∞], with every
         combination of closed and open ends. *)
      let constants =
        intervals_at
          [
            (false, (0, 1), false, Some (0, 1));
            (false, (0, 1), true, Some (1, 2));
            (true, (0, 1), false, Some (1, 1));
            (false, (1, 2), false, Some (1, 2));
            (true, (1, 2), true, Some (1, 1));
            (false, (1, 2), false, Some (2, 1));
            (true, (1, 1), false, Some (2, 1));
            (false, (1, 1), false, Some (1, 1));
            (false, (0, 1), false, None);
            (true, (0, 1), false, None);
            (true, (1, 2), false, None);
            (false, (1, 1), false, None);
          ]

      let small =
        intervals_at
          [
            (false, (0, 1), false, Some (0, 1));
            (false, (0, 1), false, None);
            (true, (0, 1), false, None);
          ]

      (* The lower ends paired with [∞], [0] paired with the upper ends, and
         the intervals with ends at [1/4], [3/4], [3/2] and [5/2]. *)
      let fine ~top ~den =
        List.concat_map
          (fun t ->
            interval_of t Grade.Inf
            :: interval_of ~lo_open:true t Grade.Inf
            :: interval_of Rational.zero (Grade.rational_lit t)
            ::
            (if Rational.sign t > 0 then
               [
                 interval_of ~hi_open:true Rational.zero (Grade.rational_lit t);
               ]
             else []))
          (multiples ~top ~den)
        @ interval_ends (List.map rational [ (1, 4); (3, 4); (3, 2); (5, 2) ])
    end)

let settled_conditions =
  Settled_lower.checks () @ Settled_upper.checks () @ Settled_interval.checks ()

let witnesses =
  let module L = TimeGrades.LowerBound in
  let lower n = L.of_lit (nat n) in
  let five_ge_one_j =
    ( Lower_conditions.Const (lower 5),
      Lower_conditions.Mul (Const (lower 1), Rigid) )
  in
  let completeness (module G : Grade.S) =
    match snd (G.witnesses ~degree:1 bounds []) with
    | Grade.Complete -> "complete"
    | Grade.Partial -> "partial"
  in
  [
    check "time-lower-bound: 5 >= 1 · j fails at a witness"
      (not (Lower_conditions.at_witnesses five_ge_one_j))
      "5 >= 1 · j";
    check "time-lower-bound: 5 >= 1 · j fails at j = 5"
      (List.exists
         (fun j ->
           L.equal bounds j (lower 5)
           && not (Lower_conditions.holds five_ge_one_j j))
         (Lower_conditions.witnesses five_ge_one_j))
      "5 >= 1 + 5";
    check "time-lower-bound: 1 · j >= j holds at every witness"
      (Lower_conditions.at_witnesses (Mul (Const (lower 1), Rigid), Rigid))
      "1 · j >= j";
    check "time-lower-bound: 5 >= 5 ⊔ j holds at every witness"
      (Lower_conditions.at_witnesses
         (Const (lower 5), Join (Const (lower 5), Rigid)))
      "5 >= min(5, j)";
    Lower_conditions.complete ~count:2000;
    Upper_conditions.complete ~count:2000;
    Interval_conditions.complete ~count:1000;
    Lattice_conditions.complete ~count:1000;
    Flow_conditions.complete ~count:3000;
    Rational_lower_conditions.complete ~count:1000;
    Rational_upper_conditions.complete ~count:1000;
    Rational_interval_conditions.complete ~count:500;
    Error_conditions.complete ~count:2000;
    all "time-upper-bound-rational: 1·j ≾ 1 ⊔ jᵏ refuted at a witness"
      string_of_int
      (fun k ->
        not (Rational_upper_conditions.at_witnesses (power_condition k)))
      (List.init 9 (( + ) 2));
    check
      "time-upper-bound-rational: 1·j ≾ 1 ⊔ j³ holds at the witnesses of \
       degree 1"
      (let lhs, rhs = power_condition 3 in
       List.for_all
         (Rational_upper_conditions.holds (lhs, rhs))
         (fst
            (RationalTimeGrades.UpperBound.witnesses ~degree:1 bounds
               Rational_upper_conditions.(constants lhs @ constants rhs))))
      "1·j <= 1 ⊔ j·j·j";
    check
      "flow-sensitive-levels: a failure at an unnamed output shows at a witness"
      (not
         (Flow_conditions.at_witnesses
            (Flow_conditions.Rigid, Const (Flow.of_lit (Grade.Name "High")))))
      "j <= High";
    expect "witnesses: time grades complete" Fun.id ~expected:"complete"
      (completeness time_interval);
    expect "witnesses: rational time grades complete" Fun.id
      ~expected:"complete"
      (completeness rational_interval);
    expect "witnesses: elements complete" Fun.id ~expected:"complete"
      (completeness (module LatticeGrades.Lattice));
    expect "witnesses: product of complete grades complete" Fun.id
      ~expected:"complete"
      (completeness (module UpperLattice));
    expect "witnesses: traces partial" Fun.id ~expected:"partial"
      (completeness traces_upper);
    expect "witnesses: rational traces partial" Fun.id ~expected:"partial"
      (completeness rational_banked_traces_interval);
    expect "witnesses: traces by inclusion partial" Fun.id ~expected:"partial"
      (completeness inclusion_upper);
    expect "witnesses: product with a partial grade partial" Fun.id
      ~expected:"partial"
      (completeness (module TraceLattice));
    expect "witnesses: watermarks partial" Fun.id ~expected:"partial"
      (completeness watermarks);
    expect "witnesses: call-time sets partial" Fun.id ~expected:"partial"
      (completeness call_time_sets);
    expect "witnesses: flow-sensitive-levels complete" Fun.id
      ~expected:"complete"
      (completeness (module Flow));
    expect "witnesses: counts complete" Fun.id ~expected:"complete"
      (completeness at_most_counts);
    expect "witnesses: mode-switch costs partial" Fun.id ~expected:"partial"
      (completeness mode_switch_costs);
    expect "witnesses: mode times partial" Fun.id ~expected:"partial"
      (completeness mode_times);
    check "counts: delays count nothing"
      Grades.CountGrades.AtMost.(equal bounds (of_delay 5) one)
      "";
    expect "witnesses: at-least counts complete" Fun.id ~expected:"complete"
      (completeness at_least_counts);
    check "at-least counts: delays count nothing"
      Grades.CountGrades.AtLeast.(equal bounds (of_delay 5) one)
      "";
    check "at-least counts: the unit is the top"
      Grades.CountGrades.AtLeast.(is_top bounds one)
      "";
    check "at-least counts: the unit is not least"
      (not Grades.CountGrades.AtLeast.unit_least)
      "";
    expect "witnesses: time and energy complete" Fun.id ~expected:"complete"
      (completeness time_upper_energy);
    expect "witnesses: error bounds complete" Fun.id ~expected:"complete"
      (completeness error_bounds);
  ]

(* ------------------------------------------------------------------ *)
(* Laws of the registered grades                                       *)
(* ------------------------------------------------------------------ *)

(* The running times of the operations [A], [B] and [C]. *)
let running_times =
  let table = [ ("A", (1, 3)); ("B", (2, 2)); ("C", (0, 5)) ] in
  {
    Grade.running_time =
      (fun o ->
        let lo, hi = List.assoc o table in
        ( (if lo = 0 then Grade.Open Rational.zero
           else Grade.Closed (Rational.of_int lo)),
          Grade.Closed (Rational.of_int hi) ));
    operations = List.map fst table;
  }

(* The families of the registered grades, by the literals they read. *)
type family =
  | Time
  | Inclusion_traces
  | Rational_inclusion_traces
  | Traces
  | Rational_traces
  | Regex
  | Rational_regex
  | Rational_banked_regex
  | Lattice
  | Timed_lattice
  | Interval_lattice
  | Flow
  | Resources
  | Schedules
  | Modes
  | Mode_times
  | Counts
  | Lower_counts
  | Energy
  | Error_bounds
  | Inter_arrival

(* [family name] is the family of the registered grade [name], if known. *)
let family name =
  let prefix p = String.starts_with ~prefix:p name in
  let finite = prefix "timed-regex-finite-" in
  let timed_regex =
    prefix "banked-regex-" || (prefix "timed-regex-" && not finite)
  in
  let banked_traces = prefix "banked-traces-" || finite in
  match name with
  | "lattice" -> Some Lattice
  | "time-lower-bound-lattice" | "time-upper-bound-lattice" ->
      Some Timed_lattice
  | "time-interval-lattice" -> Some Interval_lattice
  | "flow-sensitive-levels" -> Some Flow
  | "watermarks" -> Some Resources
  | "call-time-sets" -> Some Schedules
  | "mode-switch-costs" -> Some Modes
  | "mode-times" -> Some Mode_times
  | "at-most-counts" -> Some Counts
  | "at-least-counts" | "at-least-counts-with-top" -> Some Lower_counts
  | "time-upper-bound-energy" -> Some Energy
  | "error-bounds" -> Some Error_bounds
  | "inter-arrival" -> Some Inter_arrival
  | "finite-run-sets" -> Some Inclusion_traces
  | "finite-run-sets-rational" -> Some Rational_inclusion_traces
  | "regular-trace-languages-rational-symbolic" -> Some Rational_regex
  | _
    when timed_regex
         && (String.ends_with ~suffix:"-rational-symbolic" name
            || prefix "timed-regex-"
               && String.ends_with ~suffix:"-rational" name) ->
      Some Rational_banked_regex
  | _ when prefix "regular-trace-languages-" || timed_regex -> Some Regex
  | _ when banked_traces && String.ends_with ~suffix:"-rational" name ->
      Some Rational_traces
  | _ when banked_traces -> Some Traces
  | _ when prefix "time-" -> Some Time
  | _ -> None

let rat n d = Grade.rational_lit (Rational.make n d)
let pair l l' = Grade.Tuple [ l; l' ]
let closed l l' = Grade.Interval (Grade.Closed l, Grade.Closed l')
let entry name components = Grade.Tuple (Grade.Name name :: components)
let pick st xs = List.nth xs (Random.State.int st (List.length xs))
let letter_a = Grade.Letter "A"
let letter_b = Grade.Letter "B"
let letter_c = Grade.Letter "C"

(* [cover family] is the literals of the cases [family] distinguishes: for the
   time grades, integers, fractions, [∞] and intervals such as '[0, ∞)'; for the
   trace grades without running times, sets of traces of which some include
   others; for the trace and regular grades, the operations of [running_times],
   delays, unions, sequences and, for the regular grades, repetitions, the
   catch-all letter, intersections and complements; the two elements; pairs of
   times and elements; elements with named outputs and the others written;
   releases, acquisitions, ranges of net changes, explicit and unbounded troughs
   and the resources not named; durations with the times of named and other
   operations; partial operations, changes of mode, traces stuck at a cost,
   round trips and the modes not named; operations of modes and specifications
   of the times in modes with totals; counts of several operations, of the
   others, [0] and [∞]; pairs of time and energy bounds; error bounds from [0]
   to [1]; and occurrences,
   delays, intervals of delays and
   specifications of inter-arrival bounds, of one operation and of several with a total
   duration. *)
let cover =
  let open Grade in
  let element l = Name l in
  function
  | Time ->
      [
        Int 1;
        Int 3;
        rat 1 2;
        rat 5 3;
        Inf;
        span (Int 0) Inf;
        span (Int 0) (Int 0);
        span (Int 1) (Int 3);
        span (Int 2) Inf;
        span (rat 1 2) (rat 5 3);
        span (rat 1 3) Inf;
        span (Int 1) (rat 5 2);
        Interval (Open (rat 1 2), Closed (rat 5 3));
        Interval (Closed (Int 1), Open (Int 3));
        Interval (Open (Int 0), Open (rat 1 2));
        Interval (Open (rat 1 3), Unbounded);
        Tuple [ rat 1 3; Int 2 ];
        Tuple [ Int 1; Inf ];
        Interval (Closed (Int 0), Open (Int 2));
        Interval (Closed (Int 0), Open (rat 5 3));
        Interval (Closed (Int 0), Closed (rat 1 2));
      ]
  | Traces ->
      [
        Braces letter_a;
        Braces (Seq (letter_b, Tick 1));
        Braces (Union (letter_a, Tick 2));
        Braces (Union (Tick 1, Tick 3));
        Braces (Seq (letter_a, letter_b));
        Braces (Union (Seq (letter_c, letter_a), letter_b));
        closed (Braces letter_a) (Braces (Union (letter_a, Tick 3)));
        closed (Int 1) (Int 3);
        span (Braces (Tick 0)) Inf;
        Int 2;
      ]
  | Inclusion_traces ->
      [
        Braces letter_a;
        Braces (Union (letter_a, letter_b));
        Braces (Union (letter_a, Seq (letter_b, Tick 1)));
        Braces (Union (Seq (letter_a, letter_b), letter_a));
        Braces (Seq (Tick 1, Seq (Tick 2, letter_c)));
        Braces (Union (Tick 1, Tick 3));
        Braces (Seq (Union (letter_a, Tick 1), letter_b));
        Braces (Tick 0);
        Int 3;
      ]
  | Rational_inclusion_traces ->
      let frac n d = Frac (Rational.make n d) in
      [
        Braces letter_a;
        Braces (Union (letter_a, Seq (letter_b, frac 1 2)));
        Braces (Seq (letter_b, frac 1 2));
        Braces (Union (frac 1 3, Tick 1));
        Braces (Seq (frac 1 2, frac 1 2));
        Braces (Seq (letter_a, Seq (frac 1 4, letter_b)));
        Braces (Union (Seq (letter_a, Seq (frac 1 4, letter_b)), letter_c));
        rat 5 4;
      ]
  | Rational_traces ->
      let frac n d = Frac (Rational.make n d) in
      [
        Braces letter_a;
        Braces (Seq (letter_b, frac 1 2));
        Braces (Union (letter_a, frac 5 2));
        Braces (Union (frac 1 3, Tick 1));
        Braces (Seq (letter_a, Seq (frac 1 4, letter_b)));
        Braces (Union (Seq (letter_c, letter_a), frac 3 4));
        closed (Braces letter_a) (Braces (Union (letter_a, frac 7 2)));
        closed (rat 1 2) (rat 3 2);
        span (Braces (Tick 0)) Inf;
        rat 5 4;
      ]
  | Regex ->
      [
        Braces letter_a;
        Braces (Seq (letter_b, Tick 1));
        Braces (Union (letter_a, Tick 2));
        Braces (Star (Seq (letter_a, Tick 1)));
        Braces Any;
        Braces (Seq (letter_a, Seq (Any, letter_b)));
        Braces (Inter (Any, Compl letter_a));
        Braces (Seq (Star (Union (letter_a, letter_b)), letter_c));
        Braces (Star (Tick 1));
        Braces (Union (letter_c, Tick 0));
        closed (Braces letter_a) (Braces (Union (letter_a, Tick 3)));
        closed (Braces (Tick 1)) (Braces (Star Any));
        Braces
          (Seq
             (letter_a, Delays (Open Rational.zero, Closed (Rational.of_int 2))));
        Braces (Seq (Delays (Closed (Rational.of_int 1), Unbounded), letter_b));
        Tuple [ Int 1; Int 4 ];
        Interval (Open (Int 0), Closed (Braces letter_a));
        Braces (Inter (Above (Closed Rational.zero), Compl letter_a));
        Braces
          (Seq
             ( letter_a,
               Seq
                 ( Inter
                     ( Below (Closed (Rational.of_int 2)),
                       Union (letter_b, letter_c) ),
                   letter_b ) ));
        Braces
          (Seq
             ( Inter (Above (Closed (Rational.of_int 1)), Compl letter_c),
               letter_b ));
      ]
  | (Rational_regex | Rational_banked_regex) as family ->
      let frac n d = Frac (Rational.make n d) in

      [
        Braces letter_a;
        Braces (Seq (letter_b, frac 1 2));
        Braces
          (Union
             (letter_a, Delays (Closed Rational.zero, Open (Rational.of_int 1))));
        Braces
          (Seq
             ( letter_b,
               Delays (Open (Rational.make 1 2), Closed (Rational.of_int 2)) ));
        Braces (Star (Seq (letter_a, frac 1 2)));
        Braces Any;
        Braces (Seq (letter_a, Seq (Any, letter_b)));
        Braces (Inter (Any, Compl letter_a));
        Braces (Compl (Tick 1));
        Braces (Delays (Open Rational.zero, Open (Rational.of_int 1)));
        Braces (Star (frac 1 2));
        Braces
          (Star
             (Delays (Closed (Rational.of_int 1), Closed (Rational.of_int 2))));
        Braces (Seq (Star (Union (letter_a, letter_b)), letter_c));
        Braces (Union (letter_c, Tick 0));
        Braces
          (Seq
             ( Delays (Closed (Rational.make 3 2), Unbounded),
               Seq (letter_a, Star Any) ));
        rat 3 2;
        Braces (Inter (Above (Closed Rational.zero), Compl letter_a));
        Braces
          (Seq
             ( letter_a,
               Seq
                 ( Inter
                     ( Below (Open (Rational.make 5 2)),
                       Union (letter_b, letter_c) ),
                   letter_b ) ));
        Braces
          (Seq
             (Inter (Above (Open (Rational.make 1 2)), Compl letter_c), letter_b));
      ]
      @
      if family = Rational_banked_regex then
        [
          closed (Braces letter_a)
            (Braces
               (Union
                  ( letter_a,
                    Delays (Closed Rational.zero, Open (Rational.make 5 2)) )));
          Tuple [ rat 4 5; Int 3 ];
          Interval (Open (rat 1 2), Closed (rat 3 2));
          closed (rat 1 2) (rat 3 2);
          span (Braces (Tick 0)) Inf;
        ]
      else []
  | Lattice -> [ element "Low"; element "High" ]
  | Timed_lattice ->
      [
        pair (Int 3) (element "High");
        pair (Int 1) (element "Low");
        pair Inf (element "Low");
        pair (Int 2) Top;
        pair Top (element "Low");
      ]
  | Interval_lattice ->
      [
        pair (span (Int 0) (Int 0)) (element "Low");
        pair (span (rat 1 2) (Int 2)) (element "Low");
        pair (Interval (Open (Int 0), Closed (rat 1 10))) (element "High");
        pair (Interval (Open (rat 1 2), Open (rat 5 3))) (element "Low");
        pair (span (Int 1) Inf) (element "High");
        pair (Interval (Open (rat 1 3), Unbounded)) Top;
        pair Top (element "Low");
      ]
  | Flow ->
      [
        element "High";
        Tuple [ element "Low"; entry "Board" [ element "Low" ] ];
        Tuple
          [
            element "Low";
            entry "Board" [ element "High" ];
            entry "_" [ element "Low" ];
          ];
        Tuple
          [
            element "High";
            entry "Audit" [ element "High" ];
            entry "Board" [ element "Low" ];
          ];
        Tuple [ element "Low"; entry "_" [ element "High" ] ];
      ]
  | Resources ->
      [
        pair (Int (-1)) (Int 0);
        pair (Int 1) (Int 1);
        pair (span (Int 0) (Int 1)) (Int 1);
        Tuple [ Int (-1); Int 0; Int 0 ];
        Tuple [ Top; Int 0; Int 0 ];
        pair (span Top (Int 0)) (Int 0);
        pair (Int (-3)) Inf;
        entry "Files" [ Int (-1); Int 0 ];
        entry "Files" [ Int 1; Int 1 ];
        entry "Sockets" [ span (Int 0) (Int 2); Int 3 ];
        entry "Files" [ Int (-2); span (Int (-1)) (Int 1); Int 2 ];
        Tuple
          [
            entry "Files" [ Int 0; Int 2 ];
            entry "_" [ span (Int (-1)) Inf; Inf ];
          ];
      ]
  | Schedules ->
      [
        Int 1;
        span (Int 2) (Int 5);
        span (Int 2) Inf;
        Braces (Union (Tick 1, Tick 3));
        pair (Int 1) (entry "A" [ Braces (Tick 0) ]);
        Tuple
          [
            Int 3; entry "A" [ Braces (Tick 0) ]; entry "_" [ Braces (Tick 2) ];
          ];
        Tuple
          [
            span (Int 0) (Int 2);
            entry "A" [ Braces (Union (Tick 0, Tick 1)) ];
            entry "B" [ Braces (Star (Tick 2)) ];
          ];
        pair (Int 0) (entry "B" [ Braces (Tick 0) ]);
      ]
  | Modes ->
      let mode p q c = entry p [ Name q; c ] in
      [
        mode "On" "On" (Int 4);
        mode "Off" "On" (Int 2);
        mode "On" "Off" (Int 1);
        Tuple [ mode "Off" "Off" (Int 18); mode "On" "Stuck" (Int 6) ];
        Tuple [ mode "On" "Off" (Int 1); mode "Off" "On" (Int 1) ];
        Int 1;
        Tuple [ mode "On" "On" (Int 2); mode "On" "Stuck" (Int 0) ];
        mode "Stuck" "Stuck" (Int 0);
        Tuple
          [
            mode "On" "On" (Int 2);
            mode "_" "_" (Int 1);
            mode "_" "Stuck" (Int 0);
          ];
        Tuple [ mode "On" "_" (Int 1); mode "_" "On" (Int 2); mode "_" "≠" Inf ];
      ]
  | Mode_times ->
      let op x modes = Tuple (Braces (Letter x) :: modes) in
      let modes p q = Tuple [ Name p; Name q ] in
      let spec p q bounds = Tuple (Name p :: Name q :: bounds) in
      [
        Braces letter_a;
        op "B" [ Name "On"; Name "Off" ];
        op "C" [ Name "Off"; Name "On" ];
        op "A" [ modes "On" "On"; modes "Off" "Off" ];
        op "B" [ modes "_" "_"; modes "On" "Stuck" ];
        op "C" [ modes "On" "_"; modes "_" "On" ];
        op "A" [ Name "_"; Name "≠" ];
        spec "On" "On" [ entry "Off" [ span (Int 0) (Int 3) ] ];
        spec "Off" "On"
          [ entry "Off" [ span (Int 1) (Int 5) ]; span (Int 1) (Int 8) ];
        Tuple
          [
            spec "_" "_" [ entry "_" [ span (Int 0) (Int 4) ] ];
            modes "_" "Stuck";
          ];
        Tuple [ modes "On" "Off"; spec "Off" "On" [ span (Int 1) Inf ] ];
        modes "Stuck" "Stuck";
        Int 2;
        span (Int 1) (Int 3);
        rat 1 2;
      ]
  | Counts ->
      [
        entry "A" [ Int 3 ];
        Tuple [ entry "A" [ Int 1 ]; entry "B" [ Int 3 ] ];
        Tuple [ entry "B" [ Inf ]; entry "_" [ Int 1 ] ];
        Int 2;
        entry "C" [ Int 0 ];
        Tuple [ entry "A" [ Int 1 ]; entry "B" [ Inf ]; entry "C" [ Int 0 ] ];
      ]
  | Lower_counts ->
      [
        entry "A" [ Int 3 ];
        Tuple [ entry "A" [ Int 1 ]; entry "B" [ Int 3 ] ];
        Tuple [ entry "B" [ span (Int 2) Inf ]; entry "_" [ Int 1 ] ];
        Int 2;
        entry "C" [ Interval (Open (Int 0), Unbounded) ];
        Tuple [ entry "A" [ Int 1 ]; entry "B" [ Int 4 ]; entry "C" [ Int 0 ] ];
      ]
  | Energy ->
      [
        pair (Int 1) (Int 2);
        pair (Int 2) (Int 5);
        pair (Int 3) Inf;
        pair Inf (Int 4);
        pair (Interval (Closed (Int 0), Open (Int 3))) (Int 1);
        pair (Int 0) (Int 0);
      ]
  | Error_bounds ->
      [ Int 0; rat 1 1000; rat 1 8; rat 1 3; rat 1 2; rat 3 4; Int 1; Top ]
  | Inter_arrival ->
      let gaps lo hi = closed (Int lo) (Int hi) in
      [
        Braces letter_a;
        Braces (Seq (letter_a, Seq (Tick 1, letter_b)));
        Braces (Union (letter_a, Seq (letter_b, Tick 2)));
        rat 1 2;
        closed (Int 1) (Int 2);
        Interval (Open (Int 0), Closed (Int 3));
        entry "A" [ gaps 0 5 ];
        entry "A" [ Interval (Closed (Int 2), Unbounded) ];
        entry "B" [ Int 0; gaps 0 4; gaps 0 4 ];
        Tuple [ entry "A" [ gaps 0 6 ]; entry "B" [ gaps 1 8 ]; gaps 0 20 ];
        entry "C" [ Interval (Closed (rat 1 2), Open (Int 3)) ];
      ]

(* [interval_atom k q] is the interval atom of the delays below, up to,
   above or from [q], for [k] = 0, 1, 2 or 3; no delay is below [0], and the
   empty language is written [~_*]. *)
let interval_atom k q =
  let zero = Grade.Closed Rational.zero in
  if k = 0 && Rational.sign q = 0 then Grade.Compl (Grade.Star Grade.Any)
  else
    let lo, hi =
      match k with
      | 0 -> (zero, Grade.Open q)
      | 1 -> (zero, Grade.Closed q)
      | 2 -> (Grade.Open q, Grade.Unbounded)
      | _ -> (Grade.Closed q, Grade.Unbounded)
    in
    Grade.Delays (lo, hi)

(* [random family st] is a random literal of the forms of [cover family], over
   the operations [A], [B] and [C] of [running_times]. *)
let random family st =
  let open Grade in
  let int n = Random.State.int st n in
  let tick () = Tick (int 4) in
  let letter () = pick st [ letter_a; letter_b; letter_c ] in
  let rec regex ~star depth =
    match int (if depth = 0 then 2 else if star then 7 else 4) with
    | 0 -> letter ()
    | 1 -> tick ()
    | 2 -> Seq (regex ~star (depth - 1), regex ~star (depth - 1))
    | 3 -> Union (regex ~star (depth - 1), regex ~star (depth - 1))
    | 4 -> Star (regex ~star (depth - 1))
    | 5 -> Any
    | _ -> Inter (Any, Compl (regex ~star (depth - 1)))
  in
  let braces ~star = Braces (regex ~star 2) in
  let rec timed depth =
    match int (if depth = 0 then 4 else 9) with
    | 0 -> letter ()
    | 1 -> rational_tick (Rational.make (int 7) (1 + int 4))
    | 2 ->
        interval_atom
          (pick st [ 0; 1; 2; 3 ])
          (Rational.make (int 7) (1 + int 4))
    | 3 -> Any
    | 4 -> Seq (timed (depth - 1), timed (depth - 1))
    | 5 -> Union (timed (depth - 1), timed (depth - 1))
    | 6 -> Star (timed (depth - 1))
    | 7 -> Inter (timed (depth - 1), timed (depth - 1))
    | _ -> Compl (timed (depth - 1))
  in
  let rec fractional depth =
    match int (if depth = 0 then 2 else 4) with
    | 0 -> letter ()
    | 1 -> rational_tick (Rational.make (int 7) (1 + int 4))
    | 2 -> Seq (fractional (depth - 1), fractional (depth - 1))
    | _ -> Union (fractional (depth - 1), fractional (depth - 1))
  in
  let element () = Name (pick st [ "Low"; "High" ]) in
  let entries names component =
    match List.filter (fun _ -> Random.State.bool st) names with
    | [] -> component ()
    | [ name ] -> entry name [ component () ]
    | names -> Tuple (List.map (fun name -> entry name [ component () ]) names)
  in
  match family with
  | Time -> (
      let number () =
        match int 3 with
        | 0 -> Int (int 6)
        | 1 -> rat (int 9) (2 + int 3)
        | _ -> Inf
      in
      let open_end = function
        | Closed a when Random.State.bool st -> Open a
        | b -> b
      in
      if Random.State.bool st then number ()
      else
        match span (number ()) (number ()) with
        | Interval (lo, hi) -> Interval (open_end lo, open_end hi)
        | lit -> lit)
  | Inclusion_traces -> braces ~star:false
  | Traces ->
      if Random.State.bool st then braces ~star:false
      else closed (braces ~star:false) (braces ~star:false)
  | Rational_inclusion_traces -> Braces (fractional 2)
  | Rational_traces ->
      if Random.State.bool st then Braces (fractional 2)
      else closed (Braces (fractional 2)) (Braces (fractional 2))
  | Regex ->
      if int 4 > 0 then braces ~star:true
      else closed (braces ~star:true) (braces ~star:true)
  | Rational_regex -> Braces (timed 2)
  | Rational_banked_regex ->
      if int 4 > 0 then Braces (timed 2)
      else closed (Braces (timed 2)) (Braces (timed 2))
  | Lattice -> element ()
  | Timed_lattice -> pair (pick st [ Int (int 5); Inf; Top ]) (element ())
  | Interval_lattice ->
      let number () = rat (int 9) (1 + int 3) in
      let end_ a = if Random.State.bool st then Open a else Closed a in
      let hi = if int 4 = 0 then Unbounded else end_ (number ()) in
      pair (Interval (end_ (number ()), hi)) (element ())
  | Flow -> (
      match
        List.filter_map
          (fun sink ->
            if Random.State.bool st then Some (entry sink [ element () ])
            else None)
          [ "Audit"; "Board"; "_" ]
      with
      | [] -> element ()
      | outputs -> Tuple (element () :: outputs))
  | Resources -> (
      let lower () = pick st [ Top; Int (int 3 - 2) ] in
      let change () =
        if Random.State.bool st then Int (int 5 - 2)
        else span (lower ()) (pick st [ Int (int 3); Inf ])
      in
      let peak () = pick st [ Int (int 4); Inf ] in
      let usage () =
        if Random.State.bool st then [ change (); peak () ]
        else [ lower (); change (); peak () ]
      in
      if int 3 = 0 then Tuple (usage ())
      else
        match List.filter (fun _ -> Random.State.bool st) [ "Files"; "_" ] with
        | [] -> entry "Sockets" (usage ())
        | names ->
            Tuple
              (List.map
                 (fun name -> entry name (usage ()))
                 ("Sockets" :: names)))
  | Schedules -> (
      let durations () =
        match int 3 with
        | 0 -> Int (int 4)
        | 1 ->
            let n = int 3 in
            span (Int n) (if Random.State.bool st then Inf else Int (n + int 3))
        | _ -> Braces (Union (tick (), tick ()))
      in
      let times () =
        Braces
          (match int 3 with
          | 0 -> tick ()
          | 1 -> Union (tick (), tick ())
          | _ -> Seq (tick (), Star (tick ())))
      in
      match
        List.filter_map
          (fun name ->
            if Random.State.bool st then Some (entry name [ times () ])
            else None)
          [ "A"; "B"; "_" ]
      with
      | [] -> durations ()
      | entries -> Tuple (durations () :: entries))
  | Modes ->
      let mode () =
        entry
          (pick st [ "Off"; "On"; "_" ])
          [
            Name (pick st [ "Off"; "On"; "_"; "Stuck"; "≠" ]);
            pick st [ Int (int 4); Inf ];
          ]
      in
      if int 4 = 0 then Int (int 3)
      else if Random.State.bool st then mode ()
      else Tuple [ mode (); mode () ]
  | Mode_times -> (
      let name () = pick st [ "Off"; "On"; "_" ] in
      let target () = pick st [ "Off"; "On"; "_"; "Stuck"; "≠" ] in
      let time () =
        let n = int 4 in
        pick st [ Int n; span (Int n) (Int (n + int 4)); span (Int n) Inf ]
      in
      let spec () =
        Tuple
          (Name (name ())
           :: Name (target ())
           :: List.filter_map
                (fun m ->
                  if Random.State.bool st then Some (entry m [ time () ])
                  else None)
                [ "Off"; "On"; "_" ]
          @ if Random.State.bool st then [ time () ] else [])
      in
      match int 4 with
      | 0 -> time ()
      | 1 ->
          Tuple
            [
              Braces (letter ());
              Tuple [ Name (name ()); Name (target ()) ];
              Tuple [ Name (name ()); Name (target ()) ];
            ]
      | 2 -> spec ()
      | _ -> Tuple [ spec (); spec () ])
  | Counts ->
      entries [ "A"; "B"; "C"; "_" ] (fun () -> pick st [ Int (int 4); Inf ])
  | Lower_counts ->
      entries [ "A"; "B"; "C"; "_" ] (fun () ->
          pick st [ Int (int 4); span (Int (int 4)) Inf ])
  | Energy ->
      let bound () = pick st [ Int (int 6); Inf ] in
      pair (bound ()) (bound ())
  | Error_bounds ->
      let d = 1 + int 8 in
      rat (int (d + 1)) d
  | Inter_arrival -> (
      let interval () =
        let lo = int 4 in
        closed (Int lo) (Int (lo + int 6))
      in
      match int 3 with
      | 0 -> Braces (fractional 2)
      | 1 -> interval ()
      | _ -> (
          let inter_arrival name =
            entry name
              (if Random.State.bool st then [ interval () ]
               else [ interval (); interval (); interval () ])
          in
          match
            List.filter (fun _ -> Random.State.bool st) [ "A"; "B"; "C" ]
          with
          | [] -> inter_arrival "A"
          | [ name ] -> inter_arrival name
          | names -> Tuple (List.map inter_arrival names)))

(* [distinct compare xs] is [xs] without the elements equal under [compare]
   to an earlier one. *)
let distinct compare =
  List.fold_left
    (fun cs c ->
      if List.exists (fun c' -> compare c c' = 0) cs then cs else cs @ [ c ])
    []

(* [samples (module G) family] is [G]'s unit, top and grades of one and two
   time steps, the grades of [cover family], the first six further distinct
   grades read from random literals of [family], and products and joins of
   pairs of these, the grades being inhabited under [running_times]. *)
let samples (type a) (module G : Grade.S with type t = a) family : a list =
  let st = Random.State.make [| 11 |] in
  let read lit =
    match G.of_lit lit with
    | c when G.inhabited running_times c -> Some c
    | _ | (exception Grade.Invalid_literal _) -> None
  in
  let delay n =
    Option.to_list (Option.map G.of_delay (G.Delay.read (Grade.Int n)))
  in
  let covered =
    distinct G.compare
      ([ G.one; G.top ] @ delay 1
      @ List.filter_map read (cover family)
      @ delay 2)
  in
  let base =
    first
      (List.length covered + 6)
      (distinct G.compare
         (covered
         @ List.filter_map read (List.init 400 (fun _ -> random family st))))
  in
  let nth i = List.nth base (i mod List.length base) in
  base
  @ List.init 3 (fun i -> G.mul (nth (i + 4)) (nth (i + 5)))
  @ List.init 3 (fun i -> G.join (nth (i + 4)) (nth (i + 6)))

let registered_laws =
  let context = "A:(1, 3), B:(2, 2), C:(0, 5)" in
  all "registry: every grade has a family of samples" Fun.id
    (fun name -> Option.is_some (family name))
    (List.map fst GradeRegistry.grade_modules)
  :: List.concat_map
       (fun (name, (module G : Grade.S)) ->
         match family name with
         | None -> []
         | Some family ->
             let samples = samples (module G) family in
             order_laws ~thirds:12 (module G) ~context running_times samples
             @ algebra_laws ~width:10 (module G) ~context running_times samples
             @ declared_laws (module G) ~context running_times samples
             @ counterexample_laws
                 (module G)
                 ~offered:false ~context running_times samples
             @ of_delay_laws (module G) running_times ()
             @ of_bounds_laws (module G) running_times
             @ consistency_laws (module G) ~context running_times samples)
       GradeRegistry.grade_modules

(* Bounded repetition in every registered grade: a brace literal with
   repetitions and its unrolling are read alike, as equal grades, or both
   rejected; and the laws hold on the samples with repetitions a grade reads,
   with their products and joins, but for the finite sets of traces, whose
   products of these samples are large. *)
let registered_repetitions =
  let open Grade in
  let count m n = Grades.Count.make m n in
  let rec unroll = function
    | Repeat (r, c) -> unrolled (unroll r) c
    | Seq (r, s) -> Seq (unroll r, unroll s)
    | Union (r, s) -> Union (unroll r, unroll s)
    | Inter (r, s) -> Inter (unroll r, unroll s)
    | Star r -> Star (unroll r)
    | Compl r -> Compl (unroll r)
    | Idle r -> Idle (unroll r)
    | (Letter _ | Skip | Tick _ | Frac _ | Delays _ | Any | Below _ | Above _)
      as r ->
        r
  in
  let a = Letter "A" and b = Letter "B" and c = Letter "C" in
  let literals =
    [
      Repeat (a, count 3 (Some 3));
      Repeat (Seq (a, Tick 1), count 0 (Some 2));
      Seq (Repeat (Union (a, Seq (b, Tick 2)), count 1 (Some 3)), c);
      Repeat (a, count 2 None);
      Repeat (Seq (Idle (Tick 1), a), count 2 (Some 2));
      Repeat (Seq (Repeat (a, count 2 (Some 2)), b), count 2 (Some 2));
      Repeat (Union (Skip, Seq (a, b)), count 4 (Some 4));
      Repeat (Seq (Frac (Rational.make 1 2), a), count 3 (Some 3));
      Seq (Repeat (Union (Tick 1, a), count 0 (Some 3)), Tick 2);
      Union
        ( Seq (c, Seq (Repeat (Seq (a, Idle (Tick 1)), count 1 (Some 2)), b)),
          Seq (c, Seq (Repeat (Seq (a, Idle (Tick 1)), count 2 (Some 4)), b)) );
      Union
        ( Seq (Repeat (a, count 0 (Some 2)), c),
          Seq (Repeat (a, count 4 (Some 5)), c) );
      Repeat
        ( Seq
            (Delays (Closed (Rational.of_int 1), Closed (Rational.of_int 2)), b),
          count 1 (Some 2) );
    ]
  in
  List.concat_map
    (fun (name, (module G : Grade.S)) ->
      let read r = read_lit G.of_lit (Braces r) in
      let pairs = List.map (fun r -> (r, read r, read (unroll r))) literals in
      let agree =
        List.map
          (fun (r, rho, rho') ->
            let text = show_regex r in
            match (rho, rho') with
            | Ok rho, Ok rho' ->
                check
                  (name ^ ": {" ^ text ^ "} is its unrolling")
                  (G.equal running_times rho rho')
                  (G.show rho ^ " vs " ^ G.show rho')
            | Error _, Error _ -> check (name ^ ": {" ^ text ^ "}") true ""
            | Ok _, Error _ | Error _, Ok _ ->
                check
                  (name ^ ": {" ^ text ^ "} read as its unrolling")
                  false "one of them is rejected")
          pairs
      in
      let samples =
        List.filter_map
          (fun (_, rho, _) ->
            match rho with
            | Ok rho when G.inhabited running_times rho -> Some rho
            | _ -> None)
          pairs
      in
      let samples =
        match samples with
        | x :: y :: z :: _ -> samples @ [ G.mul x y; G.join y z; G.mul z x ]
        | _ -> samples
      in
      let context = "A:(1, 3), B:(2, 2), C:(0, 5), repetitions" in
      agree
      @
      if
        List.length samples < 2
        || String.equal name "finite-run-sets"
        || String.equal name "finite-run-sets-rational"
        || String.starts_with ~prefix:"banked-traces-" name
        || String.starts_with ~prefix:"timed-regex-finite-" name
      then []
      else
        order_laws ~thirds:8 (module G) ~context running_times samples
        @ algebra_laws ~width:8 (module G) ~context running_times samples)
    GradeRegistry.grade_modules

(* The running times of the operations [A], [B] and [C], with fractional
   running-time bounds. *)
let fractional_running_times =
  let table =
    [
      ("A", ((1, 2), (3, 2))); ("B", ((2, 3), (2, 3))); ("C", ((0, 1), (5, 2)));
    ]
  in
  {
    Grade.running_time =
      (fun o ->
        let (n, d), (n', d') = List.assoc o table in
        (Grade.Closed (Rational.make n d), Grade.Closed (Rational.make n' d')));
    operations = List.map fst table;
  }

(* The laws of the trace grades over rational delays under
   [fractional_running_times]. *)
let fractional_laws =
  let context = "A:(1/2, 3/2), B:(2/3, 2/3), C:(0, 5/2)" in
  List.concat_map
    (fun (module G : Grade.S) ->
      let samples = samples (module G) Rational_traces in
      order_laws ~thirds:12 (module G) ~context fractional_running_times samples
      @ algebra_laws ~width:10
          (module G)
          ~context fractional_running_times samples
      @ declared_laws (module G) ~context fractional_running_times samples
      @ of_delay_laws (module G) fractional_running_times ()
      @ of_bounds_laws (module G) fractional_running_times
      @ consistency_laws (module G) ~context fractional_running_times samples)
    [
      rational_banked_traces_lower;
      rational_banked_traces_upper;
      rational_banked_traces_interval;
    ]

(* The running times of the operations [A], [B] and [C], whole and other than
   those of [running_times]. *)
let other_running_times =
  let table = [ ("A", (2, 4)); ("B", (0, 1)); ("C", (3, 3)) ] in
  {
    Grade.running_time =
      (fun o ->
        let lo, hi = List.assoc o table in
        (Grade.Closed (Rational.of_int lo), Grade.Closed (Rational.of_int hi)));
    operations = List.map fst table;
  }

(* The laws of the morphisms of the registered grade systems on the samples of
   their effect grades, over the grade lattice [Low < High] where they are
   built on one, under the running times [running_times] and
   [other_running_times], and, over rational delays, also
   [fractional_running_times]; and the failures of the reflection of the order
   at the unit of the systems that do not declare it. *)
let system_laws =
  let rational name = String.ends_with ~suffix:"-rational" name in
  List.concat_map
    (fun (e : Grades.GradeSystemRegistry.entry) ->
      let (module GS) = e.system in
      let module M = Morphism (GS) in
      let samples = samples (module GS.E) (Option.get (family GS.E.name)) in
      List.concat_map
        (fun (context, bounds) -> M.laws ~context bounds samples)
        ([
           ("A:(1, 3), B:(2, 2), C:(0, 5)", running_times);
           ("A:[2, 4], B:[0, 1], C:[3, 3]", other_running_times);
         ]
        @
        if rational GS.E.name then
          [
            ("A:[1/2, 3/2], B:[2/3, 2/3], C:[0, 5/2]", fractional_running_times);
          ]
        else []))
    Grades.GradeSystemRegistry.systems
  @
  let not_reflecting (module GS : Grades.GradeSystem.S) lit =
    let e = GS.E.of_lit lit in
    let image = GS.map running_times e in
    check
      (GS.E.name ^ " to " ^ GS.R.name ^ ": not unit reflecting")
      ((not GS.unit_reflecting)
      && GS.R.leq running_times image GS.R.one
      && not (GS.E.leq running_times e GS.E.one))
      (GS.E.show e ^ " to " ^ GS.R.show image)
  in
  let find effects resources =
    Option.get (Grades.GradeSystemRegistry.find ~effects ~resources ())
  in
  [
    not_reflecting (find "timed-regex-lower-bound" "time-lower-bound") Grade.Top;
    not_reflecting
      (find "timed-regex-finite-lower-bound-rational"
         "time-lower-bound-rational")
      Grade.Top;
    not_reflecting
      (find "finite-run-sets" "at-most-counts")
      (Grade.Braces (Grade.Tick 3));
    not_reflecting
      (find "finite-run-sets" "at-least-counts-with-top")
      (Grade.Braces (Grade.Tick 3));
    not_reflecting
      (find "time-lower-bound-lattice" "time-lower-bound")
      (Grade.Tuple [ Grade.Int 0; Grade.Name "High" ]);
    not_reflecting
      (find "time-interval" "time-lower-bound")
      (closed (Grade.Int 0) (Grade.Int 5));
    not_reflecting
      (find "time-interval-rational" "time-lower-bound-rational")
      (closed (Grade.Int 0) (Grade.Int 5));
    not_reflecting
      (find "timed-regex-interval" "time-interval")
      (Grade.Interval
         (Grade.Closed Grade.Top, Grade.Closed (Grade.Braces Grade.Skip)));
    not_reflecting
      (find "timed-regex-interval-rational" "time-interval-rational")
      (Grade.Interval
         (Grade.Closed Grade.Top, Grade.Closed (Grade.Braces Grade.Skip)));
  ]

(* The grades by inclusion and the rational regex grades: inclusion of the
   normal forms, ignoring the running-time bounds of [running_times], a
   counterexample to every failure, and the laws under
   [fractional_running_times]. *)
let inclusion_laws =
  let module U = FiniteRunSetGrades.UpperBound in
  let read r = U.of_lit (Grade.Braces r) in
  let a = Grade.Letter "A" and b = Grade.Letter "B" in
  let show = function Some e -> U.show e | None -> "none" in
  [
    check "traces by inclusion: a subset below"
      (U.leq running_times (read a) (read (Grade.Union (a, b))))
      "{A} <= {A | B}";
    check "traces by inclusion: a superset not below"
      (not (U.leq running_times (read (Grade.Union (a, b))) (read a)))
      "{A | B} <= {A}";
    check "traces by inclusion: delays paying for no operation"
      (not (U.leq running_times (read a) (read (Grade.Tick 3))))
      "{A} <= {3}";
    check "traces by inclusion: delays merged"
      (U.equal running_times
         (read (Grade.Seq (Grade.Tick 1, Grade.Tick 1)))
         (read (Grade.Tick 2)))
      "{1; 1} = {2}";
    check "traces by inclusion: top absorbing"
      (U.is_top running_times (U.mul (read a) U.top))
      "{A} · ⊤ = ⊤";
    expect "traces by inclusion: counterexample" Fun.id ~expected:"{B}"
      (show
         (U.counterexample running_times (read (Grade.Union (a, b))) (read a)));
    expect "traces by inclusion: no counterexample where the order holds" Fun.id
      ~expected:"none"
      (show
         (U.counterexample running_times (read a) (read (Grade.Union (a, b)))));
  ]
  @ List.concat_map
      (fun ((module G : Grade.S), family) ->
        let samples = samples (module G) family in
        let context = "A:(1, 3), B:(2, 2), C:(0, 5)" in
        counterexample_laws
          (module G)
          ~offered:true ~context running_times samples
        @ order_laws ~thirds:12
            (module G)
            ~context:"fractional bounds" fractional_running_times samples
        @ algebra_laws ~width:10
            (module G)
            ~context:"fractional bounds" fractional_running_times samples)
      [
        (inclusion_upper, Inclusion_traces);
        (rational_inclusion_upper, Rational_inclusion_traces);
        (rational_regex_upper, Rational_regex);
        (rational_banked_regex_lower, Rational_banked_regex);
        (rational_banked_regex_upper, Rational_banked_regex);
        (rational_banked_regex_interval, Rational_banked_regex);
      ]

(* The declared flags of the registered grades that are false with no
   refutation on the samples. *)
let registered_notes =
  List.concat_map
    (fun (name, (module G : Grade.S)) ->
      match family name with
      | None -> []
      | Some family ->
          flag_notes (module G) running_times (samples (module G) family))
    GradeRegistry.grade_modules

(* ------------------------------------------------------------------ *)
(* Grades indexed by names                                             *)
(* ------------------------------------------------------------------ *)

module Indexed = GradeConstructions.Indexed
module ByName = Indexed.OfGrade (TimeGrades.UpperBound)
module IntervalsByName = Indexed.OfGrade (TimeGrades.Interval)
module RegexByName = Indexed.OfGrade (Grades.RegularTraceLanguagesDerivative)

(* The maps giving the name [s] the upper bound [v], the others [0]. *)
let single s v =
  Indexed.of_list ~compare:TimeGrades.UpperBound.compare
    ~others:(TimeGrades.UpperBound.of_delay 0)
    [ (s, v) ]

let bound n = TimeGrades.UpperBound.of_delay n
let bounds_up_to n = TimeGrades.UpperBound.top :: List.map bound (up_to n)

module ByName_conditions =
  Conditions
    (ByName)
    (struct
      let constant st =
        let v () =
          if Random.State.int st 8 = 0 then TimeGrades.UpperBound.top
          else bound (Random.State.int st 4)
        in
        match Random.State.int st 3 with
        | 0 -> Indexed.everywhere (v ())
        | 1 -> single (if Random.State.bool st then "A" else "B") (v ())
        | _ ->
            Indexed.of_list ~compare:TimeGrades.UpperBound.compare
              ~others:(v ())
              [ ("A", v ()); ("B", v ()) ]

      let values =
        List.map Indexed.everywhere (bounds_up_to 30)
        @ List.concat_map
            (fun s -> List.map (single s) (bounds_up_to 30))
            [ "A"; "B"; "Other" ]
        @ List.concat_map
            (fun a ->
              List.map
                (fun b ->
                  Indexed.of_list ~compare:TimeGrades.UpperBound.compare
                    ~others:(bound 0)
                    [ ("A", a); ("B", b) ])
                (bounds_up_to 5))
            (bounds_up_to 5)
    end)

(* [indexed_samples (module G) lits] is the unit, the top and the grades read
   from [lits], and the products and joins of the first four with each. *)
let indexed_samples (type a) (module G : Grade.S with type t = a) lits : a list
    =
  let base = G.one :: G.top :: List.map G.of_lit lits in
  base
  @ List.concat_map
      (fun x -> List.concat_map (fun y -> [ G.mul x y; G.join x y ]) base)
      (List.filteri (fun i _ -> i < 4) base)

let indexed =
  let open Grade in
  let entry name component = Tuple [ Name name; component ] in
  let by_name = (module ByName : Grade.S) in
  let intervals = (module IntervalsByName : Grade.S) in
  let upper_samples =
    indexed_samples
      (module ByName)
      [
        entry "A" (Int 3);
        Tuple [ entry "A" (Int 1); entry "B" Inf ];
        Int 2;
        Tuple [ entry "B" (Int 4); entry "C" (Int 0) ];
      ]
  in
  let regex_samples =
    indexed_samples
      (module RegexByName)
      [
        entry "A" (Braces (Seq (Letter "Send", Tick 1)));
        Tuple [ entry "A" (Int 1); entry "B" (Braces (Star (Tick 2))) ];
        Braces (Union (Tick 1, Letter "Recv"));
      ]
  in
  let context = "no running times" in
  [
    reads "entry" by_name (entry "A" (Int 3)) "(A, 3)";
    reads "entries" by_name
      (Tuple [ entry "B" Inf; entry "A" (Int 3) ])
      "((A, 3), (B, ∞))";
    reads "everywhere" by_name (Int 4) "4";
    reads "unit entries dropped" by_name
      (Tuple [ entry "A" (Int 0); entry "B" (Int 2) ])
      "(B, 2)";
    reads "top" by_name Top "∞";
    reads "entry of an interval" intervals
      (entry "A" (span (Int 1) (Int 2)))
      "(A, [1, 2])";
    reads "entry of an unbounded interval" intervals
      (entry "A" (span (Int 1) Inf))
      "(A, [1, ∞))";
    reads "entry of a pair" intervals
      (Tuple [ Name "A"; Int 1; Int 4 ])
      "(A, [2, 3])";
    rejects "entry of an empty pair" intervals
      (Tuple [ Name "A"; Int 1; Int 2 ])
      "in the entry of `A`, the interval contains no integer";
    rejects "name listed twice" by_name
      (Tuple [ entry "A" (Int 1); entry "A" (Int 2) ])
      "listed twice";
    rejects "component" by_name (entry "A" (Name "Low")) "in the entry of `A`";
    expect "default printed as an entry" Fun.id ~expected:"((A, 1), (_, 3))"
      (ByName.show
         (Indexed.of_list ~compare:TimeGrades.UpperBound.compare
            ~others:(bound 3)
            [ ("A", bound 1) ]));
    ByName_conditions.complete ~count:1000;
    expect "witnesses: complete over a complete grade" Fun.id
      ~expected:"complete"
      (match snd (ByName.witnesses ~degree:1 bounds []) with
      | Grade.Complete -> "complete"
      | Grade.Partial -> "partial");
    expect "witnesses: partial over a partial grade" Fun.id ~expected:"partial"
      (match snd (RegexByName.witnesses ~degree:1 bounds []) with
      | Grade.Complete -> "complete"
      | Grade.Partial -> "partial");
  ]
  @ order_laws (module ByName) ~context bounds upper_samples
  @ algebra_laws (module ByName) ~context bounds upper_samples
  @ of_delay_laws (module ByName) bounds ~monotone:true ()
  @ order_laws (module RegexByName) ~context bounds regex_samples
  @ algebra_laws (module RegexByName) ~context bounds regex_samples
  @ laws (module RegexByName) ~context bounds regex_samples

(* [Reader (G)] reads the literals of [G] by the parser, in the grade position
   of a box. *)
module Reader (G : Grade.S) = struct
  module Grammar = Parser.Grammar.Make (Grades.GradeSystem.Identity (G))

  let parse text =
    let lexbuf = Lexing.from_string ("box " ^ text ^ " ()") in
    match Grammar.payload (Parser.Lexer.tokens ()) lexbuf with
    | { it = SugaredAst.GenBox ({ it = SugaredAst.GradeLit rho; _ }, _); _ } ->
        Ok rho
    | _ -> Error "not a box of a literal"
    | exception Grammar.Error -> Error "parser error"
    | exception Utils.Error.Error d -> Error d.Utils.Diagnostic.message
end

(* The laws of the timed regex grades: products checked for monotonicity; the
   delays as a monoid morphism on either side; the unit, which is not the top
   of the lower bounds; and the verdicts on time spans and idle waits, the
   guarantees of the lower bounds given explicit flanks [≥0]. *)
let timed_regex_laws =
  let module G = Grades.TimedRegexGrades in
  let running_times =
    let table =
      [
        ("H", (2, 2));
        ("S", (1, 1));
        ("C", (3, 4));
        ("L", (1, 1));
        ("O", (1, 1));
        ("K", (1, 1));
        ("R", (1, 1));
        ("A", (1, 1));
        ("B", (0, 2));
      ]
    in
    {
      Grade.running_time =
        (fun o ->
          let lo, hi = List.assoc o table in
          ( (if lo = 0 then Grade.Open Rational.zero
             else Grade.Closed (Rational.of_int lo)),
            Grade.Closed (Rational.of_int hi) ));
      operations = List.map fst table;
    }
  in
  (* [letters text] is the space-separated letters of [text], an idle wait
     [idle d] one letter. *)
  let letters text =
    let rec join = function
      | "idle" :: d :: rest -> ("idle " ^ d) :: join rest
      | w :: rest -> w :: join rest
      | [] -> []
    in
    join (String.split_on_char ' ' text)
  in
  let braces text = "{" ^ String.concat "; " (letters text) ^ "}" in
  (* [flanked text] is [text] with [≥0] before every letter and at the end. *)
  let flanked text =
    "{"
    ^ String.concat "; "
        (List.concat_map (fun t -> [ "≥0"; t ]) (letters text) @ [ "≥0" ])
    ^ "}"
  in
  let checks (type a) (module M : Grade.S with type t = a) =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    let leq name x y expected =
      expect
        (M.name ^ ": " ^ name ^ ": " ^ x ^ " <= " ^ y)
        show_bool ~expected
        (M.leq running_times (lit x) (lit y))
    in
    let product name (x, x') (y, y') expected =
      expect
        (M.name ^ ": " ^ name)
        show_bool ~expected
        (M.leq running_times (M.mul (lit x) (lit x')) (M.mul (lit y) (lit y')))
    in
    let delay n = Option.get (M.Delay.read (Grade.Int n)) in
    (lit, leq, product, delay)
  in
  let upper (type a) (module M : Grade.S with type t = a) =
    let lit, leq, product, delay = checks (module M) in
    [
      leq "monotone product: premise" "{1}" "{1}" true;
      leq "monotone product: premise" "{1}" "{idle 1; 1}" true;
      product "monotone product: {1}·{1} <= {1; idle 1; 1}" ("{1}", "{1}")
        ("{1}", "{idle 1; 1}") true;
      leq "monotone product: the product read" "{1; 1}" "{1; idle 1; 1}" true;
      leq "window rule: both sets" "{C}" "{(2 & C); (2 & (A | C))}" true;
      leq "window rule: a set without it" "{C}" "{(2 & C); (2 & A)}" false;
      leq "a restricted time span into a wider one" "{(2 & A)}" "{2 & (A | C)}"
        true;
      leq "a time span into a restricted one" "{2}" "{2 & (A | C)}" false;
      leq "an excluded operation" "{A; S; A}" "{A; (3 & ~S); A}" false;
      product "window rule: monotone"
        ("{idle 1; (1 & A)}", "{(1 & A); idle 1}")
        ("{idle 1; (1 & (A | C))}", "{(1 & A); idle 1}")
        true;
      leq "skip below the delay 0" "{skip}" "{0}" true;
      leq "the delay 0 below skip" "{0}" "{skip}" true;
      leq "an optional operation below a union with skip" "{A?}" "{A | skip}"
        true;
      leq "a union with skip below an optional operation" "{A | skip}" "{A?}"
        true;
      check
        (M.name ^ ": delays are a monoid morphism")
        (M.equal running_times
           (M.mul (M.of_delay (delay 1)) (M.of_delay (delay 1)))
           (M.of_delay (delay 2)))
        "of_delay 1 · of_delay 1 = of_delay 2";
      check (M.name ^ ": the top") (M.is_top running_times (lit "{≥0}")) "{≥0}";
      check
        (M.name ^ ": the unit is below a budget")
        (M.leq running_times M.one (lit "{3}"))
        "{skip} <= {3}";
    ]
    @ List.map
        (fun (name, p, b, expected) -> leq name (braces p) (braces b) expected)
        [
          ("traces budget stir", "H idle 2 S C", "H 3 C", true);
          ("traces strict stir", "H idle 2 S C", "H idle 3 C", false);
          ("logged", "H L idle 2 C", "H 3 C", true);
          ("uncooled", "H idle 3", "H 3 C", false);
          ("kind", "idle 5", "5", true);
          ("kind", "5", "idle 5", false);
          ("strict and budget", "A idle 2 3", "A 5", true);
          ("strict and budget", "A 5", "A idle 2 3", false);
          ("too long a wait", "idle 3 A", "idle 1 1 A", false);
          ("wait into a budget", "idle 2 A", "idle 1 1 A", true);
          ("budget into a wait", "1 A", "idle 2 A", false);
          ("binding strict", "K idle 7 S R", "K idle 10 R", false);
          ("binding budget", "K idle 7 S R", "K 10 R", true);
          ("unused strict", "1", "idle 1 1", true);
          ("operation across an idle wait", "B", "1 idle 1 1", true);
          ("wait across budgets", "idle 2", "1 1", true);
        ]
  in
  let lower (type a) (module M : Grade.S with type t = a) =
    let lit, leq, product, delay = checks (module M) in
    [
      leq "monotone product: premise" "{1; idle 1}" "{1; idle 1}" true;
      leq "monotone product: premise fails" "{1; idle 1}" "{idle 1}" false;
      product "monotone product: {1; idle 1}·{1; idle 1} <= {1; idle 2}"
        ("{1; idle 1}", "{1; idle 1}")
        ("{1; idle 2}", "{skip}") false;
      check
        (M.name ^ ": delays are a monoid morphism")
        (M.equal running_times
           (M.mul (M.of_delay (delay 1)) (M.of_delay (delay 1)))
           (M.of_delay (delay 2)))
        "of_delay 1 · of_delay 1 = of_delay 2";
      check
        (M.name ^ ": the unit is not the top")
        (not (M.is_top running_times M.one))
        "{skip}";
      check (M.name ^ ": the top") (M.is_top running_times (lit "{≥0}")) "{≥0}";
      leq "skip below the delay 0, the stretch ≥0" "{skip}" "{0}" true;
      leq "the delay 0, the stretch ≥0, not below skip" "{0}" "{skip}" false;
      leq "the delay 0 is the stretch ≥0" "{≥0}" "{0}" true;
      leq "an optional operation below a union with skip" "{A?}" "{A | skip}"
        true;
      leq "a union with skip below an optional operation" "{A | skip}" "{A?}"
        true;
      leq "no flank" "{A; idle 5; C; B}" "{A; idle 5; B}" false;
      leq "window rule: both sets" "{C}" "{(1 & C); (1 & (A | C))}" true;
      leq "window rule: a set without it" "{C}" "{(1 & C); (1 & A)}" false;
      leq "an excluded operation" "{A; S; A}" "{A; (≥0 & ~S); A}" false;
      leq "a restricted flank" "{A; idle 2; B}" "{(≥0 & ~S); A; idle ≥2; B}"
        true;
    ]
    @ List.map
        (fun (name, r, g, expected) -> leq name (braces r) (flanked g) expected)
        [
          ("stirred wait", "A C C B", "A idle 5 B", false);
          ("wait", "A idle 5 B", "A idle 5 B", true);
          ("longer wait", "A idle 6 B", "A idle 5 B", true);
          ("undisturbed", "A idle 2 C idle 3 B", "A idle 5 B", false);
          ("budget for a wait", "A 5 B", "A idle 5 B", false);
          ("operations for a budget", "A C C B", "A 5 B", true);
          ("operation for a budget", "A C idle 2 B", "A 1 idle 2 B", true);
          ("wait for a budget", "A idle 3 B", "A 1 idle 2 B", true);
          ("flank", "A idle 5 C B", "A idle 5 B", true);
          ("kind", "idle 5", "5", true);
          ("kind", "5", "idle 5", false);
          ("strict and budget", "A idle 2 3", "A 5", true);
          ("strict and budget", "A 5", "A idle 2 3", false);
          ("settled", "O idle 5 L", "O idle 5 L", true);
          ("stirred", "O C C L", "O idle 5 L", false);
          ("leading flank", "A idle 1", "idle 1", true);
        ]
  in
  upper (module G.UpperBound)
  @ upper (module G.Rational.UpperBound)
  @ upper (module G.Finite.UpperBound)
  @ upper (module G.Finite.Rational.UpperBound)
  @ lower (module G.LowerBound)
  @ lower (module G.Rational.LowerBound)
  @ lower (module G.Finite.LowerBound)
  @ lower (module G.Finite.Rational.LowerBound)

(* An item that overflows a stretch of an upper bound into a later stretch of
   the same gap, an idle wait between them passed at length 0.
   [x = {idle ≤1; (≤2 & A)}] is below
   [y = {(≤2 & A); idle ≤1; (≤1 & A)}]: a word of [x] of a wait [a ≤ 1] and an
   [A]-stretch [b ≤ 2] fits [y] with the idle wait at length 0, the first
   stretch of length [min (a + b) 2] and the last of the rest, at most 1, the
   [A]-stretch of [x] overlapping both, which admit it. The contrasts: a word
   of duration 4, the sum of the caps of [y], fixes the idle wait at [[2, 3]]
   inside the [A]-stretch or the operation [A] of [x]; and a last stretch
   without [A] admits no overflow. The interval instance reads the same
   literals by their hulls; its lower components are ordered, every stretch
   being [≥0]. *)
let timed_regex_overflow =
  let module G = Grades.TimedRegexGrades in
  (* [running_times hi] is the running time [[1, hi]] of [A] and [[1, 1]] of
     [B]. *)
  let running_times hi =
    {
      Grade.running_time =
        (fun o ->
          ( Grade.Closed (Rational.of_int 1),
            Grade.Closed (if o = "A" then hi else Rational.of_int 1) ));
      operations = [ "A"; "B" ];
    }
  in
  let checks (type a) (module M : Grade.S with type t = a) cases =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    List.map
      (fun (name, hi, x, y, expected) ->
        expect
          (M.name ^ ": " ^ name ^ ": " ^ x ^ " <= " ^ y)
          show_bool ~expected
          (M.leq (running_times hi) (lit x) (lit y)))
      cases
  in
  let n = Rational.of_int and q = Rational.make in
  let y = "{(≤2 & A); idle ≤1; (≤1 & A)}" in
  let whole =
    [
      (* A stretch of [x] fits [y] whatever the running time of [A]. *)
      ("stretch overflow", n 2, "{idle ≤1; (≤2 & A)}", y, true);
      ("stretch overflow", n 1, "{idle ≤1; (≤2 & A)}", y, true);
      (* [A] of [hi(A) = 2] after a wait of 1 spans [[1, 3]]. *)
      ("operation overflow", n 2, "{idle ≤1; A}", y, true);
      (* [A] of [hi(A) = 3] after a wait of 1 spans [[1, 4]] around the
         idle wait. *)
      ("operation over an idle wait", n 3, "{idle ≤1; A}", y, false);
      ("stretch over an idle wait", n 2, "{idle ≤1; (≤3 & A)}", y, false);
      (* The rest of the [A]-stretch falls into an idle wait or a stretch
         without [A]. *)
      ( "overflow into another set",
        n 2,
        "{idle ≤1; (≤2 & A)}",
        "{(≤2 & A); idle ≤1; (≤1 & B)}",
        false );
    ]
  in
  (* The same cases at half the lengths. *)
  let rational =
    let y = "{(≤1 & A); idle ≤1/2; (≤1/2 & A)}" in
    [
      ("half: stretch overflow", n 1, "{idle ≤1/2; (≤1 & A)}", y, true);
      ("half: operation overflow", n 1, "{idle ≤1/2; A}", y, true);
      ("half: operation over an idle wait", q 3 2, "{idle ≤1/2; A}", y, false);
      ( "half: stretch over an idle wait",
        n 1,
        "{idle ≤1/2; (≤3/2 & A)}",
        y,
        false );
    ]
  in
  let interval =
    let y = "{([0, 2] & A); idle [0, 1]; ([0, 1] & A)}" in
    [
      ("interval: stretch overflow", n 2, "{idle [0, 1]; ([0, 2] & A)}", y, true);
      ("interval: operation overflow", n 2, "{idle [0, 1]; A}", y, true);
      ( "interval: operation over an idle wait",
        n 3,
        "{idle [0, 1]; A}",
        y,
        false );
      ( "interval: stretch over an idle wait",
        n 2,
        "{idle [0, 1]; ([0, 3] & A)}",
        y,
        false );
    ]
  in
  checks (module G.UpperBound) whole
  @ checks (module G.Finite.UpperBound) whole
  @ checks (module G.Rational.UpperBound) (whole @ rational)
  @ checks (module G.Finite.Rational.UpperBound) (whole @ rational)
  @ checks (module G.Interval) interval
  @ checks (module G.Finite.Interval) interval
  @ checks (module G.Rational.Interval) interval
  @ checks (module G.Finite.Rational.Interval) interval

(* The running times [(0, 1]] of [A] and [[1, 2)] of [B]. *)
let star_running_times =
  {
    Grade.running_time =
      (fun o ->
        if o = "A" then
          (Grade.Open (Rational.of_int 0), Grade.Closed (Rational.of_int 1))
        else (Grade.Closed (Rational.of_int 1), Grade.Open (Rational.of_int 2)));
    operations = [ "A"; "B" ];
  }

(* The timed regex orders over the rationals with open ends and star, at
   {!star_running_times}. Open ends add up: [idle <1; (<1 & A)] has the word
   of a wait [5/6] and an [A] of [1/3], of duration [7/6], and [m] stretches
   [(<1 & A)] have words of every duration below [m]; over whole steps [<1] is
   [0], and both orders hold. An unbounded stretch is below the star of a
   bounded one, but below no word of it. The star-free cases hold of the
   finite traces likewise. *)
let timed_regex_star =
  let module G = Grades.TimedRegexGrades in
  let checks (type a) (module M : Grade.S with type t = a) cases =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    List.map
      (fun (x, y, expected) ->
        expect
          (M.name ^ ": " ^ x ^ " <= " ^ y)
          show_bool ~expected
          (M.leq star_running_times (lit x) (lit y)))
      cases
  in
  let stretches m = String.concat "; " (List.init m (fun _ -> "(<1 & A)")) in
  let repeated =
    List.concat_map
      (fun m ->
        [
          ("{" ^ stretches m ^ "}", Printf.sprintf "{(≤%d & A)}" (m - 1), false);
          ("{" ^ stretches m ^ "}", Printf.sprintf "{(<%d & A)}" m, true);
        ])
      [ 2; 3; 4 ]
  in
  let star_free =
    [
      ("{idle <1; (<1 & A)}", "{(≤1 & A)}", false);
      ("{idle <1; (<1 & A)}", "{(<2 & A)}", true);
    ]
    @ repeated
  in
  let with_star =
    [
      ("{idle <1; (<1 & A)}", "{(≤1 & A)*}", true);
      ("{idle <1; (<1 & A)}", "{(<1 & A)*}", true);
      ("{" ^ stretches 2 ^ "}", "{(<1 & A)*}", true);
      ("{" ^ stretches 3 ^ "}", "{(<1 & A)*}", true);
      ("{(≤∞ & (A | B))}", "{(<2 & (A | B))*}", true);
      ("{(≤∞ & (A | B))}", "{(<2 & (A | B))}", false);
      ("{(≤∞ & (A | B))}", "{(<2 & A)*}", false);
      ("{(≤∞ & (A | B))}", "{(A | B)*}", false);
      ("{(<2 & (A | B))*}", "{(≤∞ & (A | B))}", true);
      ("{(A | B)*}", "{(<2 & (A | B))*}", true);
      ("{(<2 & (A | B))*}", "{(A | B)*}", false);
      ("{(A; idle <1)*}", "{((≤1 & A); idle ≤1)*}", true);
      ("{(A; idle <1)*}", "{(≤1 & A)*}", true);
      ("{(A; idle <1)*}", "{A*}", false);
    ]
  in
  let whole =
    [
      ("{idle <1; (<1 & A)}", "{(≤1 & A)}", true);
      ("{" ^ stretches 2 ^ "}", "{(≤1 & A)}", true);
    ]
  in
  checks (module G.Rational.UpperBound) (star_free @ with_star)
  @ checks (module G.Finite.Rational.UpperBound) star_free
  @ checks (module G.UpperBound) whole

(* The timed regex orders over the rationals with star against the verdicts of
   an independent reference decision over the rationals, computed offline on
   random pairs of expressions and their perturbations
   ([timed_regex_star_reference.tsv]), at {!star_running_times}. *)
let timed_regex_star_reference =
  let module G = Grades.TimedRegexGrades in
  let decide (type a) (module M : Grade.S with type t = a) x y =
    let module P = Reader (M) in
    match (P.parse x, P.parse y) with
    | Ok x, Ok y -> Ok (M.leq star_running_times x y)
    | Error e, _ | _, Error e -> Error e
  in
  let rows =
    In_channel.with_open_text "timed_regex_star_reference.tsv"
      In_channel.input_lines
    |> List.filter (fun line -> line <> "" && line.[0] <> '#')
  in
  let disagreements, accepted =
    List.fold_left
      (fun (disagreements, accepted) line ->
        match String.split_on_char '\t' line with
        | [ side; x; y; verdict ] ->
            let expected = bool_of_string verdict in
            let verdict =
              if side = "u" then decide (module G.Rational.UpperBound) x y
              else decide (module G.Rational.LowerBound) x y
            in
            if verdict = Ok expected then
              (disagreements, if expected then accepted + 1 else accepted)
            else ((side, x, y, expected, verdict) :: disagreements, accepted)
        | _ -> failwith ("timed_regex_star_reference.tsv: " ^ line))
      ([], 0) rows
  in
  let name =
    Printf.sprintf
      "timed regex rational orders with star against the reference (%d of %d \
       accepted)"
      accepted (List.length rows)
  in
  match List.rev disagreements with
  | [] -> [ check name true "" ]
  | (side, x, y, expected, verdict) :: _ ->
      [
        check name false
          (Printf.sprintf
             "%d disagreements, e.g. %s: %s <= %s: reference %b, %s"
             (List.length disagreements)
             side x y expected
             (match verdict with
             | Ok v -> string_of_bool v
             | Error e -> "error: " ^ e));
      ]

(* The closures of the timed regex grades: [r⁺] is [r; r*] on either side and
   [(l, u)⁺] is [(l⁺, u⁺)], printed in normal form and equal to the expected
   grades: of an operation, a time span, an idle wait, an alternation, a star,
   which is its own closure, the unit, and the top. The finite grades declare
   none. Besides, the closure laws on the samples of the grades with
   repetition under [other_running_times] and [star_running_times], and, over
   rational delays, [fractional_running_times]. *)
let timed_regex_closures =
  let module G = Grades.TimedRegexGrades in
  let closes (type a) (module M : Grade.S with type t = a) cases =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    List.concat_map
      (fun (x, shown, y) ->
        let name = M.name ^ ": the closure of " ^ x in
        match M.plus (lit x) with
        | None -> [ check name false "none declared" ]
        | Some p ->
            [
              expect (name ^ " printed") Fun.id ~expected:shown (M.show p);
              check
                (name ^ " is " ^ y)
                (M.equal running_times p (lit y))
                (M.show p);
            ])
      cases
  in
  let none (type a) (module M : Grade.S with type t = a) =
    let module P = Reader (M) in
    List.map
      (fun x ->
        check
          (M.name ^ ": no closure of " ^ x)
          (match P.parse x with
          | Ok rho -> Option.is_none (M.plus rho)
          | Error _ -> false)
          "")
      [ "{A}"; "{skip}"; "⊤" ]
  in
  let shared =
    [
      ("{A}", "{A; A*}", "{A; A*}");
      ("{A | B}", "{(A | B); (A | B)*}", "{(A | B); (A | B)*}");
      ("{skip}", "{skip}", "{skip}");
      ("⊤", "{≥0}", "⊤");
    ]
  in
  let upper =
    shared
    @ [
        ("{(A; 1)*}", "{(A; ≤1)*}", "{(A; 1)*}");
        ("{≤2}", "{≥0}", "⊤");
        ("{idle ≤2}", "{idle ≥0}", "{idle ≥0}");
      ]
  in
  let lower =
    shared
    @ [
        ("{(A; 1)*}", "{(A; ≥1)*}", "{(A; 1)*}");
        ("{≥2}", "{≥2; ≥2?}", "{≥2}");
        ("{idle ≥2}", "{idle ≥2; (idle ≥2)?}", "{idle ≥2}");
      ]
  in
  let interval =
    shared
    @ [
        ("{(A; 1)*}", "{(A; 1)*}", "{(A; 1)*}");
        ( "[{≥0; A}, {A; ≤3}]",
          "[{≥0; A; (≥0; A)*}, {A; ≤3; (A; ≤3)*}]",
          "[{≥0; A; (≥0; A)*}, {A; ≤3; (A; ≤3)*}]" );
      ]
  in
  let laws (type a) (module M : Grade.S with type t = a) =
    let name = M.name in
    let family = Option.get (family name) in
    let samples = samples (module M) family in
    List.concat_map
      (fun (context, bounds) -> closure_laws (module M) ~context bounds samples)
      ([
         ("A:[2, 4], B:[0, 1], C:[3, 3]", other_running_times);
         ("A:(0, 1], B:[1, 2)", star_running_times);
       ]
      @
      if String.ends_with ~suffix:"-rational" name then
        [ ("A:[1/2, 3/2], B:[2/3, 2/3], C:[0, 5/2]", fractional_running_times) ]
      else [])
  in
  closes (module G.UpperBound) upper
  @ closes (module G.Rational.UpperBound) upper
  @ closes (module G.LowerBound) lower
  @ closes (module G.Rational.LowerBound) lower
  @ closes (module G.Interval) interval
  @ closes (module G.Rational.Interval) interval
  @ none (module G.Finite.UpperBound)
  @ none (module G.Finite.LowerBound)
  @ none (module G.Finite.Interval)
  @ none (module G.Finite.Rational.UpperBound)
  @ none (module G.Finite.Rational.LowerBound)
  @ none (module G.Finite.Rational.Interval)
  @ laws (module G.UpperBound)
  @ laws (module G.Rational.UpperBound)
  @ laws (module G.LowerBound)
  @ laws (module G.Rational.LowerBound)
  @ laws (module G.Interval)
  @ laws (module G.Rational.Interval)

(* The closures of the regular trace languages in every implementation: [L⁺]
   is [L; L*], printed and equal to the expected grades: of an operation, an
   alternation, a delay, a star, which is its own closure, the unit, the top,
   and an optional operation, whose closure is its star, printed in normal
   form but over rational delays. Besides, the
   closure laws on samples with stars, with their products and joins; the
   registered laws check them on the samples of the family. *)
let regular_trace_closures =
  let closes (type a) (module M : Grade.S with type t = a) cases =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    let cases =
      List.concat_map
        (fun (x, shown, y) ->
          let name = M.name ^ ": the closure of " ^ x in
          match M.plus (lit x) with
          | None -> [ check name false "none declared" ]
          | Some p ->
              [
                expect (name ^ " printed") Fun.id ~expected:shown (M.show p);
                check
                  (name ^ " is " ^ y)
                  (M.equal running_times p (lit y))
                  (M.show p);
              ])
        cases
    in
    let base =
      List.map lit
        [
          "{A}";
          "{A*}";
          "{A; B}";
          "{(A | B)*; A}";
          "{A | skip}";
          "{skip}";
          "⊤";
          "{1}";
          "{[1, 2]; A}";
        ]
    in
    let samples =
      base
      @ List.concat_map
          (fun x -> List.concat_map (fun y -> [ M.mul x y; M.join x y ]) base)
          base
    in
    cases
    @ closure_laws (module M) ~context:"given samples" running_times samples
  in
  let cases =
    [
      ("{A}", "{A; A*}", "{A; A*}");
      ("{A | B}", "{(A | B); (A | B)*}", "{(A | B); (A | B)*}");
      ("{2}", "{2; 2*}", "{2; 2*}");
      ("{(A; 1)*}", "{(A; 1)*}", "{(A; 1)*}");
      ("{skip}", "{skip}", "{skip}");
      ("⊤", "⊤", "⊤");
    ]
  in
  let optional shown = [ ("{A | skip}", shown, "{A*}") ] in
  let symbolic = cases @ optional "{A*}" in
  let rational = cases @ optional "{(A | skip)*}" in
  closes (module Grades.RegularTraceLanguagesDerivative) symbolic
  @ closes (module Grades.RegularTraceLanguagesDerivative.Concrete) symbolic
  @ closes (module Grades.RegularTraceLanguages) symbolic
  @ closes (module Grades.RegularTraceLanguagesPlain) symbolic
  @ closes (module Grades.RegularTraceLanguagesRational) rational
  @ closes (module Grades.RegularTraceLanguagesRational.Automata) rational

(* The closures of the finite run sets: a set of empty runs and [⊤] are their
   own closures, and every other set has the closure [⊤], printed and equal to
   the expected grades: of the unit, written also as a zero delay or a
   sequence of zero delays, of an operation, a delay, a set with the empty run
   and another run, and the top. Besides, the closure laws on samples with
   their products and joins; the registered laws check them on the samples of
   the family. *)
let finite_run_set_closures =
  let closes (type a) (module M : Grade.S with type t = a) cases extra =
    let module P = Reader (M) in
    let lit text =
      match P.parse text with
      | Ok rho -> rho
      | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
    in
    let cases =
      List.concat_map
        (fun (x, shown, y) ->
          let name = M.name ^ ": the closure of " ^ x in
          match M.plus (lit x) with
          | None -> [ check name false "none declared" ]
          | Some p ->
              [
                expect (name ^ " printed") Fun.id ~expected:shown (M.show p);
                check
                  (name ^ " is " ^ y)
                  (M.equal running_times p (lit y))
                  (M.show p);
              ])
        cases
    in
    let base =
      List.map lit
        ([ "{skip}"; "{A}"; "{A | skip}"; "{A; B | 2}"; "{1}"; "⊤" ] @ extra)
    in
    let samples =
      base
      @ List.concat_map
          (fun x -> List.concat_map (fun y -> [ M.mul x y; M.join x y ]) base)
          base
    in
    cases
    @ closure_laws (module M) ~context:"given samples" running_times samples
  in
  let cases =
    [
      ("{skip}", "{skip}", "{skip}");
      ("{0}", "{skip}", "{skip}");
      ("{0; 0 | skip}", "{skip}", "{skip}");
      ("{A}", "⊤", "⊤");
      ("{2}", "⊤", "⊤");
      ("{skip | A; 1}", "⊤", "⊤");
      ("⊤", "⊤", "⊤");
    ]
  in
  closes (module FiniteRunSetGrades.UpperBound) cases []
  @ closes
      (module FiniteRunSetGrades.Rational.UpperBound)
      (cases
      @ [
          ("{0/2; 0.0}", "{skip}", "{skip}");
          ("{1/2}", "⊤", "⊤");
          ("{skip | 1/3; A}", "⊤", "⊤");
        ])
      [ "{1/2}"; "{1/2; A | skip}" ]

(* The closures of the inter-arrival grades under the running times
   [running_times], printed, with the printed summary they evaluate to and
   equal to the expected grades: the unit, a delay, an occurrence, a round of
   two occurrences with delays, a round of two operations, a specification
   that is not closed under sequencing, whose closure is the top, a loop
   invariant, its own closure, and the top. Besides, the closure laws on
   samples with their products and joins; the registered laws check them on
   the samples of the family. *)
let inter_arrival_closures =
  let module M = Grades.InterArrivalGrades in
  let module P = Reader (M) in
  let lit text =
    match P.parse text with
    | Ok rho -> rho
    | Error e -> failwith (M.name ^ ": " ^ text ^ ": " ^ e)
  in
  let evaluated p = M.show (M.Terms.fixed (M.Terms.evaluate running_times p)) in
  let cases =
    List.concat_map
      (fun (x, shown, summary, y) ->
        let name = M.name ^ ": the closure of " ^ x in
        match M.plus (lit x) with
        | None -> [ check name false "none declared" ]
        | Some p ->
            [
              expect (name ^ " printed") Fun.id ~expected:shown (M.show p);
              expect (name ^ " evaluated") Fun.id ~expected:summary
                (evaluated p);
            ]
            @ Option.fold ~none:[]
                ~some:(fun y ->
                  [
                    check
                      (name ^ " is " ^ y)
                      (M.equal running_times p (lit y))
                      (M.show p);
                  ])
                y)
      [
        ("{skip}", "0", "0", Some "{skip}");
        ("{1}", "[1, ∞)", "[1, ∞)", Some "[1, ∞)");
        ("{[1, 2]; 1/2}", "[1.5, ∞)", "[1.5, ∞)", Some "[3/2, ∞)");
        ( "{A}",
          "{A^[1, ∞)}",
          "⟨A: active ([0, 0], [1, 3], [1, 3]); _: silent [1, ∞); total [1, ∞)⟩",
          None );
        ( "{A; 2; A; 1}",
          "{(A; 2; A; 1)^[1, ∞)}",
          "⟨A: active ([2, ∞), [0, 0], [2, 5], [2, 4]); _: silent [5, ∞); \
           total [5, ∞)⟩",
          None );
        ( "{A; 1; B}",
          "{(A; 1; B)^[1, ∞)}",
          "⟨A: active ([0, 0], [4, 6], [4, 6]); B: active ([2, 4], [4, 6], [2, \
           2]); _: silent [4, ∞); total [4, ∞)⟩",
          None );
        ("(A, [0, 5])", "⊤", "⊤", Some "⊤");
        ( "(A, [0, 0], [0, 5], [0, 5])",
          "(A, [0, 0], [0, 5], [0, 5])",
          "(A, [0, 0], [0, 5], [0, 5])",
          Some "(A, [0, 0], [0, 5], [0, 5])" );
        ("⊤", "⊤", "⊤", Some "⊤");
      ]
  in
  let base =
    List.map lit
      [
        "{skip}";
        "{1}";
        "{A}";
        "{A; 2; A; 1}";
        "{A; 1; B | 2}";
        "{A | skip}";
        "(A, [0, 5])";
        "(A, [0, 0], [0, 5], [0, 5])";
        "((1, B, [0, 1], [1, 3]), [0, 10])";
        "⊤";
      ]
  in
  let samples =
    base
    @ List.concat_map
        (fun x -> List.concat_map (fun y -> [ M.mul x y; M.join x y ]) base)
        base
  in
  cases @ closure_laws (module M) ~context:"given samples" running_times samples

(* The laws of the mode-switch costs on grades over the modes [Off], [On] and
   [Idle], the modes not named and [Stuck]: changes of mode, operations
   performed only in some modes, traces stuck at a cost, entries of the modes
   not named, the unit and the top, and the products and joins of the partial
   operations and changes of mode. Besides, the product of two partial
   operations; the totality of the products, a grade [x] having a trace from
   every mode iff [(Stuck, Stuck, 0) ≾ x · (Stuck, Stuck, 0)]; the reading
   back of the printed grades; the closures of grades naming no mode, one
   mode, two modes and five modes in a chain, of loops of positive cost and of
   cost [0], and of changes into [Stuck], each printed and equal to the
   closure computed by hand; and the closure laws on the samples and their
   closures. *)
let mode_laws =
  let module M = Grades.ModeSwitchCostGrades.ModeSwitchCosts in
  let open Grade in
  let entry p q c = Tuple [ Name p; Name q; c ] in
  let send = entry "On" "On" (Int 4)
  and radio_on = entry "Off" "On" (Int 2)
  and radio_off = entry "On" "Off" (Int 1)
  and stuck_after =
    Tuple [ entry "Off" "Off" (Int 18); entry "On" "Stuck" (Int 6) ]
  and round_trip =
    Tuple [ entry "On" "Off" (Int 1); entry "Off" "On" (Int 1) ]
  in
  let partial =
    List.map M.of_lit [ send; radio_on; radio_off; stuck_after; round_trip ]
  in
  let lits =
    [
      send;
      radio_on;
      radio_off;
      stuck_after;
      round_trip;
      Tuple [ entry "Off" "Off" (Int 1); entry "On" "On" (Int 3) ];
      Int 1;
      Tuple [ entry "Idle" "On" Inf; entry "On" "Idle" (Int 1) ];
      Tuple [ entry "On" "On" (Int 2); entry "On" "Stuck" (Int 0) ];
      entry "Stuck" "Stuck" (Int 0);
      Tuple
        [
          entry "On" "On" (Int 2);
          entry "_" "_" (Int 1);
          entry "_" "Stuck" (Int 0);
        ];
      Tuple
        [ entry "On" "_" (Int 1); entry "_" "On" (Int 2); entry "_" "≠" Inf ];
    ]
  in
  let samples =
    distinct M.compare
      ((M.one :: M.top :: List.map M.of_lit lits)
      @ List.concat_map
          (fun x ->
            List.concat_map (fun y -> [ M.mul x y; M.join x y ]) partial)
          (M.top :: M.of_lit (Int 1) :: partial))
  in
  let stuck = M.of_lit (entry "Stuck" "Stuck" (Int 0)) in
  let total x = M.leq bounds stuck (M.mul x stuck) in
  let send = M.of_lit send and radio_on = M.of_lit radio_on in
  let reads_back x =
    let module R = Reader (M) in
    match R.parse (M.show x) with
    | Ok x' -> M.compare x x' = 0
    | Error _ -> false
  in
  let context = "mode-switch costs" in
  let read text =
    let module R = Reader (M) in
    match R.parse text with
    | Ok x -> x
    | Error e -> failwith ("mode-switch-costs: " ^ text ^ ": " ^ e)
  in
  let closure_cases =
    List.concat_map
      (fun (x, expected) ->
        let name = "mode-switch-costs: the closure of " ^ x in
        match M.plus (read x) with
        | None -> [ check name false "none declared" ]
        | Some p ->
            [
              expect name Fun.id ~expected (M.show p);
              check
                (name ^ " computed by hand")
                (M.equal bounds p (read expected))
                (M.show p);
            ])
      [
        ("0", "0");
        ("1", "∞");
        ("(Stuck, Stuck, 0)", "(Stuck, Stuck, 0)");
        ("(On, On, 0)", "(On, On, 0)");
        ("(On, On, 4)", "(On, On, ∞)");
        ("(Off, On, 2)", "((Off, On, 2), (Off, Stuck, 2))");
        ("((On, On, 2), (On, Stuck, 0))", "((On, On, ∞), (On, Stuck, ∞))");
        ( "((Off, Off, 0), (Off, On, 2))",
          "((Off, Off, 0), (Off, On, 2), (Off, Stuck, 2))" );
        ( "((On, Off, 1), (Off, On, 1))",
          "((Off, Off, ∞), (Off, On, ∞), (On, Off, ∞), (On, On, ∞))" );
        ( "((On, On, 2), (_, _, 1), (_, Stuck, 0))",
          "((On, On, ∞), (_, _, ∞), (_, Stuck, ∞))" );
        ("((On, _, 1), (_, On, 2), (_, ≠, ∞))", "((_, _, ∞), (_, ≠, ∞))");
        ( "((A, B, 1), (B, C, 2), (C, D, 3), (D, E, 4))",
          "((A, B, 1), (A, C, 3), (A, D, 6), (A, E, 10), (A, Stuck, 10), (B, \
           C, 2), (B, D, 5), (B, E, 9), (B, Stuck, 9), (C, D, 3), (C, E, 7), \
           (C, Stuck, 7), (D, E, 4), (D, Stuck, 4))" );
        ("⊤", "⊤");
      ]
  in
  let closed = samples @ List.filter_map M.plus samples in
  [
    expect "mode-switch-costs: a partial operation, then another" Fun.id
      ~expected:"(On, Stuck, 4)"
      (M.show (M.mul send radio_on));
    expect "mode-switch-costs: a partial operation, then another, not the unit"
      show_bool ~expected:false
      (M.leq bounds (M.mul send radio_on) M.one);
    all "mode-switch-costs: products total"
      (fun (x, y) -> M.show x ^ ", " ^ M.show y)
      (fun (x, y) -> total (M.mul x y))
      (pairs samples);
    all "mode-switch-costs: printed grades read back" M.show reads_back
      (samples @ List.concat_map (fun x -> List.map (M.mul x) samples) samples);
  ]
  @ closure_cases
  @ closure_laws (module M) ~context bounds closed
  @ order_laws (module M) ~context bounds samples
  @ algebra_laws (module M) ~context bounds samples
  @ of_delay_laws (module M) bounds ()

(* The mode times: the reading back of the printed literals of the operations,
   the delays and the specifications; the running time of an operation counted
   in the mode it starts from; the durations; and a brute-force oracle over the
   modes [Cold], [Out] and [Warm] and two modes not named, [Dry] and [Wet]:
   for random sequences of delays and operations of exact running times, the
   time in each mode and the total time of each trace, computed directly, lie
   within the entry of the evaluated grade for the start and the end mode of
   the trace, and a random specification is above the grade iff every trace
   satisfies it. Besides, the closures of delays, of loops at no time and at
   positive times, of changes into a mode from which no entry starts, of a
   cycle of two modes, of modes not named and of operations, each printed and
   equal to the closure computed by hand; and the closure laws on the samples
   and their closures. *)
let mode_time_laws =
  let module M = Grades.ModeTimeGrades.ModeTimes in
  let module S = Grades.ModeTimeGrades.Summary in
  let module R = Reader (M) in
  let open Grade in
  let pair p q = Tuple [ Name p; Name q ] in
  let op x pairs = Tuple (Braces (Letter x) :: pairs) in
  let reads_back x =
    match R.parse (M.show x) with
    | Ok x' -> M.compare x x' = 0
    | Error _ -> false
  in
  let leaves =
    List.filter_map
      (fun lit -> try Some (M.of_lit lit) with Invalid_literal _ -> None)
      (cover Mode_times)
  in
  let exact table =
    {
      running_time =
        (fun x ->
          let d = List.assoc x table in
          (Closed d, Closed d));
      operations = List.map fst table;
    }
  in
  let two = Rational.of_int 2 in
  let take = M.of_lit (op "Take" [ Name "Cold"; Name "Out" ]) in
  let after_take =
    S.times
      (Grades.ModeTimeGrades.evaluate (exact [ ("Take", two) ]) take)
      "Cold" "Out"
  in
  let named = [ "Cold"; "Out"; "Warm" ] in
  let universe = named @ [ "Dry"; "Wet" ] in
  let st = Random.State.make [| 23 |] in
  let int n = Random.State.int st n in
  let duration () = Rational.make (1 + int 6) 2 in
  (* A deterministic behaviour: at most one pair from each mode named and from
     the modes not named. *)
  let behaviour () =
    List.filter_map
      (fun p ->
        match int 4 with
        | 0 -> None
        | 1 -> Some (p, "Stuck")
        | _ when String.equal p "_" && Random.State.bool st -> Some ("_", "_")
        | _ -> Some (p, pick st named))
      ("_" :: named)
  in
  let program i =
    List.init
      (1 + int 5)
      (fun j ->
        if int 3 = 0 then `Delay (Rational.make (int 5) (1 + int 2))
        else `Op (Printf.sprintf "Op%d_%d" i j, behaviour (), duration ()))
  in
  let grade_of steps =
    List.fold_left
      (fun g step ->
        M.mul g
          (match step with
          | `Delay d -> M.of_delay d
          | `Op (x, [], _) -> M.of_lit (op x [ Name "Stuck"; Name "Stuck" ])
          | `Op (x, b, _) ->
              M.of_lit (op x (List.map (fun (p, q) -> pair p q) b))))
      M.one steps
  in
  let bounds_of steps =
    exact
      (List.filter_map
         (function `Op (x, _, d) -> Some (x, d) | `Delay _ -> None)
         steps)
  in
  let time times m =
    Option.value (List.assoc_opt m times) ~default:Rational.zero
  in
  let add m d times =
    (m, Rational.add d (time times m)) :: List.remove_assoc m times
  in
  (* The trace from [start]: its end mode, the time in each mode and the total
     time; an operation from a mode its behaviour does not start from gets
     stuck, at no time. *)
  let run steps start =
    List.fold_left
      (fun ((mode, times, total) as state) step ->
        match (mode, step) with
        | "Stuck", _ -> state
        | m, `Delay d -> (m, add m d times, Rational.add total d)
        | m, `Op (_, b, d) -> (
            let modes =
              List.filter
                (fun p -> not (List.mem p [ "_"; "Stuck" ]))
                (List.concat_map (fun (p, q) -> [ p; q ]) b)
            in
            match List.assoc_opt (if List.mem m modes then m else "_") b with
            | None | Some "Stuck" -> ("Stuck", times, total)
            | Some q ->
                ( (if String.equal q "_" then m else q),
                  add m d times,
                  Rational.add total d )))
      (start, [], Rational.zero) steps
  in
  let member q i = Grades.DurationIntervals.(subset (point q) i) in
  let sound steps =
    let g = Grades.ModeTimeGrades.evaluate (bounds_of steps) (grade_of steps) in
    List.for_all
      (fun s ->
        let e, times, total = run steps s in
        match S.times g s e with
        | Some (within, all) ->
            member total all
            && List.for_all (fun m -> member (time times m) (within m)) universe
        | None -> false)
      universe
  in
  (* A random specification: entries from a mode named or not named to a mode
     named, not named, another or [Stuck], with random bounds. *)
  let interval () =
    let lo = int 8 in
    match int 3 with
    | 0 -> Int lo
    | 1 -> closed (Int lo) (Int (lo + int 8))
    | _ -> span (Int lo) Inf
  in
  let spec_entry () =
    let p = pick st ("_" :: named) in
    let q =
      pick st
        (("_" :: "Stuck" :: named) @ if String.equal p "_" then [ "≠" ] else [])
    in
    Tuple
      (Name p :: Name q
       :: List.filter_map
            (fun m ->
              if int 3 = 0 then Some (entry m [ interval () ]) else None)
            ("_" :: named)
      @ if Random.State.bool st then [ interval () ] else [])
  in
  let spec () =
    match List.init (1 + int 3) (fun _ -> spec_entry ()) with
    | [ e ] -> e
    | es -> Tuple es
  in
  let read_interval = Grades.DurationIntervals.of_lit in
  let unconstrained = Grades.DurationIntervals.unbounded in
  (* Whether the trace from [s] to [e] satisfies the specification [lit]: an
     entry of the pair of modes bounds the time in each mode and the total; a
     mode from which no entry starts gets stuck at no time. *)
  let satisfies lit s (e, times, total) =
    let entries =
      List.map
        (function
          | Tuple (Name p :: Name q :: bounds) -> ((p, q), bounds)
          | _ -> invalid_arg "satisfies")
        (match lit with Tuple (Tuple _ :: _ as es) -> es | lit -> [ lit ])
    in
    let spec_named =
      List.filter
        (fun m -> not (List.mem m [ "_"; "≠"; "Stuck" ]))
        (List.concat_map
           (fun ((p, q), bounds) ->
             p :: q
             :: List.filter_map
                  (function Tuple [ Name m; _ ] -> Some m | _ -> None)
                  bounds)
           entries)
    in
    let name m = if List.mem m spec_named then m else "_" in
    let key =
      match (name s, e) with
      | "_", "Stuck" -> ("_", "Stuck")
      | "_", e when not (List.mem e spec_named) ->
          ("_", if String.equal s e then "_" else "≠")
      | p, e -> (p, if String.equal e "Stuck" then e else name e)
    in
    match List.assoc_opt key entries with
    | Some bounds ->
        let bound m =
          Option.value ~default:unconstrained
            (List.find_map
               (function
                 | Tuple [ Name m'; i ] when String.equal m m' ->
                     Some (read_interval i)
                 | _ -> None)
               bounds)
        in
        let total_bound =
          Option.value ~default:unconstrained
            (List.find_map
               (function Tuple _ -> None | i -> Some (read_interval i))
               bounds)
        in
        member total total_bound
        && List.for_all
             (fun m -> member (time times m) (bound (name m)))
             universe
    | None ->
        String.equal e "Stuck"
        && (not
              (List.exists
                 (fun ((p, _), _) -> String.equal p (fst key))
                 entries))
        && Rational.sign total = 0
  in
  let accepted steps =
    List.filter_map
      (fun lit ->
        match M.of_lit lit with
        | specification ->
            let expected =
              List.for_all (fun s -> satisfies lit s (run steps s)) universe
            in
            Some
              ( lit,
                expected,
                M.leq (bounds_of steps) (grade_of steps) specification )
        | exception Invalid_literal _ -> None)
      (List.init 4 (fun _ -> spec ()))
  in
  let programs = List.init 300 program in
  let acceptances = List.concat_map accepted programs in
  let show_point = function
    | Closed q, Closed q' when Rational.equal q q' -> Rational.show q
    | _ -> "an interval"
  in
  let read text =
    match R.parse text with
    | Ok x -> x
    | Error e -> failwith ("mode-times: " ^ text ^ ": " ^ e)
  in
  (* The closure of [x], printed [shown] and equal under [bounds], every
     operation taking [[1, 2]], to the grade [by_hand]. *)
  let closure_case (x, shown, by_hand) =
    let name = "mode-times: the closure of " ^ x in
    match M.plus (read x) with
    | None -> [ check name false "none declared" ]
    | Some p ->
        [
          expect name Fun.id ~expected:shown (M.show p);
          check
            (name ^ " computed by hand")
            (M.equal bounds p (read by_hand))
            (M.show p);
        ]
  in
  let closures =
    List.map
      (fun (x, expected) -> (x, expected, expected))
      [
        (* The unit, the grade stuck at no time from every mode and the top
           are their own closures. *)
        ("0", "0");
        ("(Stuck, Stuck)", "(Stuck, Stuck)");
        ("⊤", "⊤");
        (* One or more delays of 1 take 1, 2, 3, …: the hull [[1, ∞)]. *)
        ("1", "[1, ∞)");
        (* One or more delays within [[0, 2]] take any time. *)
        ("[0, 2]", "[0, ∞)");
        (* A loop at no time stays at no time. *)
        ("(Cold, Cold, 0)", "(Cold, Cold, 0)");
        (* Each repetition may spend up to 30 out of the cold block, so the
           time out of it has no bound. *)
        ("(Cold, Cold, (Out, [0, 30]))", "(Cold, Cold)");
        (* A second repetition starts from [Out], from which no entry starts:
           it gets stuck at no time. *)
        ("(Cold, Out, [1, 2])", "((Cold, Out, [1, 2]), (Cold, Stuck, [1, 2]))");
        (* The round trip from [Cold] takes 3 and spends 1 in [Cold] and 2 in
           [Out], each leg leaving the other modes at most its total; [n]
           round trips spend at least [n] in [Cold] and [2n] in [Out]. *)
        ( "((Cold, Out, (Cold, 1), 1), (Out, Cold, (Out, 2), 2))",
          "((Cold, Cold, (Cold, [1, ∞)), (Out, [2, ∞)), [3, ∞)), (Cold, Out, \
           (Cold, [1, ∞)), [1, ∞)), (Out, Cold, (Out, [2, ∞)), [2, ∞)), (Out, \
           Out, (Cold, [1, ∞)), (Out, [2, ∞)), [3, ∞)))" );
        (* From a mode not named, the repetitions keep it, at 2 each, or get
           stuck after any number of them. *)
        ("((_, _, 2), (_, Stuck, 0))", "((_, _, [2, ∞)), (_, Stuck))");
        (* One change between modes not named takes 1; two or more may return
           to the start mode. *)
        ("(_, ≠, 1)", "((_, _, [2, ∞)), (_, ≠, [1, ∞)))");
      ]
    @ [
        (* An operation in [Cold] taking [[1, 2]] in it, repeated: the time
           in [Cold] and the total time have no bound, no time is spent in
           another mode, and every other mode gets stuck at no time. *)
        ( "({Mix}, Cold, Cold)",
          "(({Mix}, Cold, Cold))^[1, ∞)",
          "(Cold, Cold, (Cold, [1, ∞)), (_, 0), [1, ∞))" );
        (* The second repetition starts from [Out] and gets stuck there. *)
        ( "({Take}, Cold, Out)",
          "(({Take}, Cold, Out))^[1, ∞)",
          "((Cold, Out, (Cold, [1, 2]), (Out, 0), (_, 0), [1, 2]), (Cold, \
           Stuck, (Cold, [1, 2]), (Out, 0), (_, 0), [1, 2]))" );
      ]
  in
  let grades =
    List.concat_map (fun (x, _, by_hand) -> [ read x; read by_hand ]) closures
  in
  let samples =
    distinct M.compare
      ((M.one :: M.top :: leaves) @ grades
      @ List.concat_map
          (fun x -> List.map (M.mul x) [ take; M.of_delay two ])
          grades)
  in
  let with_closures = samples @ List.filter_map M.plus samples in
  [
    all "mode-times: printed leaves read back" M.show reads_back
      (M.one :: M.top :: leaves);
    expect "mode-times: an operation" Fun.id ~expected:"({Take}, Cold, Out)"
      (M.show take);
    expect "mode-times: a product" Fun.id ~expected:"({Take}, Cold, Out) · 3"
      (M.show (M.mul take (M.of_delay (Rational.of_int 3))));
    expect "mode-times: delays added" Fun.id ~expected:"[3, 5]"
      (M.show
         (M.mul
            (M.of_delay (Rational.of_int 2))
            (M.of_lit (closed (Int 1) (Int 3)))));
    expect "mode-times: a running time counted in the mode it starts from"
      Fun.id ~expected:"2, 0, 2"
      (match after_take with
      | Some (within, total) ->
          String.concat ", "
            [
              show_point (within "Cold");
              show_point (within "Out");
              show_point total;
            ]
      | None -> "no trace");
    expect "mode-times: atomic" show_bool ~expected:true
      (M.is_atomic "Take" take);
    expect "mode-times: events" show_names ~expected:[ "A"; "Take" ]
      (M.events (M.join take (M.of_lit (Braces (Letter "A")))));
    check "mode-times: durations of an operation"
      (M.duration_bounds running_times (M.of_lit (Braces (Letter "A")))
      = Some (Closed (Rational.of_int 1), Closed (Rational.of_int 3)))
      "{A} within [1, 3]";
    check "mode-times: durations of a specification"
      (M.duration_bounds running_times
         (M.of_lit (Tuple [ Name "Cold"; Name "Cold"; span (Int 1) Inf ]))
      = Some (Closed (Rational.of_int 1), Unbounded))
      "(Cold, Cold, [1, ∞))";
    all "mode-times: traces within the evaluated grade"
      (fun steps -> M.show (grade_of steps))
      sound programs;
    all "mode-times: specifications accept exactly the traces satisfying them"
      (fun (lit, expected, _) ->
        M.show (M.of_lit lit) ^ ": expected " ^ show_bool expected)
      (fun (_, expected, actual) -> expected = actual)
      acceptances;
    check "mode-times: specifications both accepted and rejected"
      (List.exists (fun (_, e, _) -> e) acceptances
      && List.exists (fun (_, e, _) -> not e) acceptances)
      (string_of_int (List.length acceptances));
  ]
  @ List.concat_map closure_case closures
  @ closure_laws
      (module M)
      ~context:"every operation [1, 2]" bounds with_closures

(* The laws of the watermark grades on grades acquiring and releasing the
   resources [Files] and [Sockets], with ranges of net changes, explicit and
   unbounded troughs and an entry of the resources not named, the unit and the
   top; and the products and joins of a release and an acquisition with these.
   Besides, the order of a release and an acquisition, and the reading back of
   the printed grades. *)

let resource_laws =
  let module P = Grades.WatermarkGrades.Watermarks in
  let module R = Reader (P) in
  let open Grade in
  let release = entry "Files" [ Int (-1); Int 0 ]
  and acquisition = entry "Files" [ Int 1; Int 1 ] in
  let lits =
    [
      release;
      acquisition;
      entry "Sockets" [ span (Int 0) (Int 2); Int 3 ];
      entry "Files" [ Int (-1); Int 0; Int 0 ];
      entry "Files" [ Int (-2); span (Int (-1)) (Int 1); Int 2 ];
      entry "Sockets" [ Int 1; Int 2 ];
      entry "Files" [ Top; Int 0; Int 0 ];
      Tuple
        [ entry "Files" [ Int (-1); Int 0 ]; entry "Sockets" [ Int 1; Int 1 ] ];
      Tuple
        [
          entry "Files" [ Int 0; Int 2 ]; entry "_" [ span (Int (-1)) Inf; Inf ];
        ];
    ]
  in
  let close = P.of_lit release and open_ = P.of_lit acquisition in
  let base = P.one :: P.top :: List.map P.of_lit lits in
  let samples =
    distinct P.compare
      (base
      @ List.concat_map
          (fun x ->
            [
              P.mul x close;
              P.mul close x;
              P.mul x open_;
              P.mul open_ x;
              P.join x close;
              P.join x open_;
            ])
          base)
  in
  let reads_back x =
    match R.parse (P.show x) with
    | Ok x' -> P.compare x x' = 0
    | Error _ -> false
  in
  let context = "watermarks" in
  [
    expect "watermarks: not commutative" show_bool ~expected:false P.commutative;
    expect "watermarks: unit not least" show_bool ~expected:false P.unit_least;
    expect "watermarks: a release, then an acquisition" Fun.id
      ~expected:"(Files, -1, 0, 0)"
      (P.show (P.mul close open_));
    expect "watermarks: an acquisition, then a release" Fun.id
      ~expected:"(Files, 0, 1)"
      (P.show (P.mul open_ close));
    all "watermarks: printed grades read back" P.show reads_back samples;
  ]
  @ order_laws (module P) ~context running_times samples
  @ algebra_laws (module P) ~context running_times samples

(* The printed grades of the interval grades with banked delays, on their
   samples, read back as equal grades: a lower bound of all traces prints as '⊤'
   and reads back as the top '{skip}' of the lower order, equal to it. *)
let interval_read_back =
  List.concat_map
    (fun (name, (module G : Grade.S)) ->
      match family name with
      | Some family
        when String.starts_with ~prefix:"banked-" name
             && contains name "-interval" ->
          let module R = Reader (G) in
          let reads_back x =
            match R.parse (G.show x) with
            | Ok x' -> G.equal running_times x x'
            | Error _ -> false
          in
          [
            all
              (name ^ ": printed grades read back")
              G.show reads_back
              (samples (module G) family);
          ]
      | _ -> [])
    GradeRegistry.grade_modules

(* The time grades on their samples: the printed grades read back as the same
   representations, and the order is the inclusion of the durations. *)
let time_grade_laws =
  let attained = function Grade.Closed _ -> true | _ -> false in
  let lower_within lo lo' =
    let c = Rational.compare (Grade.end_value lo') (Grade.end_value lo) in
    c < 0 || (c = 0 && (attained lo' || not (attained lo)))
  in
  let upper_within hi hi' =
    match (hi, hi') with
    | _, Grade.Unbounded -> true
    | Grade.Unbounded, _ -> false
    | _ ->
        let c = Rational.compare (Grade.end_value hi) (Grade.end_value hi') in
        c < 0 || (c = 0 && (attained hi' || not (attained hi)))
  in
  List.concat_map
    (fun (name, (module G : Grade.S)) ->
      match family name with
      | Some Time ->
          let module R = Reader (G) in
          let samples = samples (module G) Time in
          let durations c = Option.get (G.duration_bounds running_times c) in
          let included (x, y) =
            let lo, hi = durations x and lo', hi' = durations y in
            lower_within lo lo' && upper_within hi hi'
          in
          let reads_back x =
            match R.parse (G.show x) with
            | Ok x' -> G.compare x x' = 0
            | Error _ -> false
          in
          [
            all
              (name ^ ": printed grades read back as the same representations")
              G.show reads_back samples;
            all
              (name ^ ": the order is the inclusion of the durations")
              (fun (x, y) -> G.show x ^ ", " ^ G.show y)
              (fun (x, y) -> G.leq running_times x y = included (x, y))
              (pairs samples);
          ]
      | _ -> [])
    GradeRegistry.grade_modules

(* ------------------------------------------------------------------ *)
(* Constructions                                                       *)
(* ------------------------------------------------------------------ *)

module Resources = Grades.WatermarkGrades

(* The bounds [-∞], [-2], ..., [2] and [∞]. *)
let peak_bounds =
  (Resources.Minus_inf :: List.init 5 (fun d -> Resources.Fin (d - 2)))
  @ [ Resources.Plus_inf ]

(* [half_laws (module H) changes] checks, on all the pairs of the net changes
   [changes] and the extremes [peak_bounds], the laws of the half [H] of the
   watermark grades but the unit-product law, which it lacks; the laws of its
   semilattice of extremes; and the laws A1-A6 of its action. *)
let half_laws
    (module H : Grade.S with type t = Resources.bound * Resources.bound) changes
    =
  let elements =
    List.concat_map (fun d -> List.map (fun e -> (d, e)) peak_bounds) changes
  in
  let width = List.length elements in
  let context = "all pairs of bounds from -2 to 2" in
  order_laws ~width ~unit_product:false (module H) ~context bounds elements
  @ algebra_laws ~width (module H) ~context bounds elements
  @ declared_laws (module H) ~context bounds elements
  @ semilattice_laws ~width:(List.length peak_bounds)
      (acted (module H) bounds)
      peak_bounds
  @ action_laws (action_of_semidirect (module H) bounds) changes peak_bounds

(* The grades of one resource with bounds from [-1] to [1]: the troughs [t],
   ranges [[d1, d2]] of net changes and peaks [h] with [t ≤ min(0, d1)],
   [d1 ≤ d2] and [h ≥ max(0, d2)]. *)
let one_resource_grades =
  let open Resources in
  let leq b b' =
    match (b, b') with
    | Minus_inf, _ | _, Plus_inf -> true
    | _, Minus_inf | Plus_inf, _ -> false
    | Fin d, Fin d' -> d <= d'
  in
  let range xs = List.map (fun d -> Fin d) xs in
  List.concat_map
    (fun t ->
      List.concat_map
        (fun d1 ->
          List.concat_map
            (fun d2 ->
              List.filter_map
                (fun h ->
                  if leq t d1 && leq d1 d2 && leq d2 h then
                    Some ((d1, t), (d2, h))
                  else None)
                (range [ 0; 1 ] @ [ Plus_inf ]))
            (range [ -1; 0; 1 ] @ [ Plus_inf ]))
        (Minus_inf :: range [ -1; 0; 1 ]))
    (Minus_inf :: range [ -1; 0 ])

module Schedules = Grades.CallTimeSetGrades

(* Durations: single numbers, intervals, finite and infinite sets, and all
   numbers. *)
let schedule_durations =
  let open Grade in
  List.map Schedules.Durations.of_lit
    [
      Int 0;
      Int 1;
      Int 2;
      span (Int 1) (Int 3);
      span (Int 2) Inf;
      Braces (Union (Tick 1, Tick 3));
      Braces (Star (Tick 2));
      Top;
    ]

(* Times: none, single times, finite and infinite sets, and all times. *)
let schedule_times =
  let open Grade in
  Schedules.Times.bottom :: Schedules.Times.top
  :: List.map Schedules.Times.of_lit
       [
         Braces (Tick 0);
         Braces (Union (Tick 1, Tick 3));
         Braces (Seq (Tick 2, Star (Tick 1)));
         Braces (Star (Tick 2));
       ]

(* The times of the operations [A] and [B] and of the others, and the top. *)
let schedule_times_by_name =
  let times = Array.of_list schedule_times in
  Schedules.TimesByName.top
  :: List.concat_map
       (fun others ->
         List.concat_map
           (fun a ->
             List.map
               (fun b ->
                 Indexed.of_list ~compare:Schedules.Times.compare ~others
                   [ ("A", times.(a)); ("B", times.(b)) ])
               [ 0; 5 ])
           [ 0; 2; 3; 4 ])
       [ times.(0); times.(2) ]

let schedule_laws =
  let module D = Schedules.Durations in
  let context = "durations" in
  let shift =
    action_of_components
      (module D)
      (module Schedules.TimesByName)
      Schedules.ShiftByName.act bounds
  in
  let schedules =
    List.concat_map
      (fun d ->
        List.map
          (fun e -> (d, e))
          (List.filteri (fun i _ -> i < 5) schedule_times_by_name))
      (List.filteri (fun i _ -> i < 4) schedule_durations)
  in
  semilattice_laws
    ~width:(List.length schedule_times)
    (module Schedules.Times)
    schedule_times
  @ semilattice_laws
      ~width:(List.length schedule_times_by_name)
      (module Schedules.TimesByName)
      schedule_times_by_name
  @ order_laws
      ~width:(List.length schedule_durations)
      (module D)
      ~context bounds schedule_durations
  @ algebra_laws
      ~width:(List.length schedule_durations)
      (module D)
      ~context bounds schedule_durations
  @ declared_laws (module D) ~context bounds schedule_durations
  @ action_laws shift schedule_durations schedule_times_by_name
  @ semidirect_laws (module Schedules.CallTimeSets) shift bounds schedules

let resource_construction_laws =
  let changes = List.init 5 (fun d -> Resources.Fin (d - 2)) in
  let context = "troughs, ranges and peaks from -1 to 1" in
  half_laws (module Resources.Upper) (changes @ [ Resources.Plus_inf ])
  @ half_laws (module Resources.Lower) (Resources.Minus_inf :: changes)
  @ order_laws
      ~width:(List.length one_resource_grades)
      (module Resources.OneResource)
      ~context bounds one_resource_grades
  @ algebra_laws
      ~width:(List.length one_resource_grades)
      (module Resources.OneResource)
      ~context bounds one_resource_grades
  @ declared_laws
      (module Resources.OneResource)
      ~context bounds one_resource_grades

(* ------------------------------------------------------------------ *)
(* Finite grades, on all their elements                                *)
(* ------------------------------------------------------------------ *)

module Lattice = LatticeGrades.Lattice

let written_elements = None :: List.map Option.some elements_low_high

(* The outputs [Audit] and [Board] and the other outputs, each unwritten or
   written at an element: every element over these outputs. *)
let all_outputs =
  List.concat_map
    (fun others ->
      List.concat_map
        (fun audit ->
          List.map
            (fun board ->
              Indexed.of_list ~compare:LatticeGrades.WrittenAt.compare ~others
                [ ("Audit", audit); ("Board", board) ])
            written_elements)
        written_elements)
    written_elements

let all_flow_sensitive_levels =
  List.concat_map
    (fun element -> List.map (fun outputs -> (element, outputs)) all_outputs)
    elements_low_high

let finite_laws =
  let elements = elements_low_high in
  let raise =
    action_of_components
      (module Lattice)
      (module LatticeGrades.Outputs)
      LatticeGrades.Raise.act bounds
  in
  let context = "all elements" in
  let flow_context = "all elements over the outputs Audit, Board and _" in
  let width = List.length all_flow_sensitive_levels in
  order_laws ~width:2 (module Lattice) ~context bounds elements
  @ algebra_laws ~width:2 (module Lattice) ~context bounds elements
  @ declared_laws (module Lattice) ~context bounds elements
  @ semilattice_laws ~width:3 (module LatticeGrades.WrittenAt) written_elements
  @ semilattice_laws ~width:(List.length all_outputs)
      (module LatticeGrades.Outputs)
      all_outputs
  @ order_laws ~width
      (module Flow)
      ~context:flow_context bounds all_flow_sensitive_levels
  @ algebra_laws ~width
      (module Flow)
      ~context:flow_context bounds all_flow_sensitive_levels
  @ declared_laws
      (module Flow)
      ~context:flow_context bounds all_flow_sensitive_levels
  @ action_laws raise elements all_outputs
  @ semidirect_laws (module Flow) raise bounds all_flow_sensitive_levels

(* The grade lattice declared by [chains]. *)
let declared_lattice chains =
  let pos = { Utils.Location.line = 1; column = 1; offset = 0 } in
  let at = { Utils.Location.filename = ""; start = pos; stop = pos } in
  Grades.GradeLattice.of_chains ~at
    (List.map (List.map (fun it -> { Utils.Location.it; at })) chains)

(* A diamond and a chain of three elements. *)
let declared_lattices =
  [
    ( "the diamond Public < Team < Confidential, Public < Partner < Confidential",
      declared_lattice
        [
          [ "Public"; "Team"; "Confidential" ];
          [ "Public"; "Partner"; "Confidential" ];
        ] );
    ( "the chain Public < Internal < Secret",
      declared_lattice [ [ "Public"; "Internal"; "Secret" ] ] );
  ]

(* The laws of the grades of the registry built on a grade lattice, over the
   declared lattice [lattice] described by [label], on samples read from
   literals, the laws of the morphisms of the registered grade systems built
   on a grade lattice over it, and the laws of the components and the action of the
   flow-sensitive grades on all elements over the output [Board] and the
   others. *)
let declared_laws_over (label, lattice) =
  let module GradeLattice = Grades.GradeLattice in
  let elements = GradeLattice.elements lattice in
  let names = List.map (GradeLattice.label lattice) elements in
  let element name = Grade.Name name in
  let context = "the samples over " ^ label in
  let laws (module G : Grade.S) lits =
    let samples = List.map G.of_lit lits in
    let width = List.length samples in
    order_laws ~width (module G) ~context bounds samples
    @ algebra_laws ~width (module G) ~context bounds samples
    @ declared_laws (module G) ~context bounds samples
  in
  let grade name = Option.get (GradeRegistry.over_lattice name lattice) in
  let timed =
    List.concat_map
      (fun n ->
        List.map (fun l -> Grade.Tuple [ Grade.Int n; element l ]) names)
      [ 0; 1; 3 ]
  in
  let intervals =
    let open Grade in
    let r n d = rational_lit (Rational.make n d) in
    List.concat_map
      (fun i -> List.map (fun l -> Tuple [ i; element l ]) names)
      [
        Interval (Closed (Int 0), Closed (Int 0));
        Interval (Open (Int 0), Closed (r 1 10));
        Interval (Closed (r 1 2), Closed (Int 2));
        Interval (Open (r 1 2), Open (r 3 2));
        Interval (Closed (Int 1), Unbounded);
      ]
  in
  let written sink l = Grade.Tuple [ Grade.Name sink; element l ] in
  let flows =
    List.concat_map
      (fun l ->
        element l
        :: List.concat_map
             (fun w ->
               [
                 Grade.Tuple [ element l; written "Board" w ];
                 Grade.Tuple [ element l; written "Audit" w; written "Board" l ];
               ])
             names)
      names
  in
  let module V = LatticeGrades.Over (struct
    let lattice = lattice
  end) in
  let written_elements = None :: List.map Option.some elements in
  let outputs =
    List.concat_map
      (fun others ->
        List.map
          (fun board ->
            Indexed.of_list ~compare:V.WrittenAt.compare ~others
              [ ("Board", board) ])
          written_elements)
      written_elements
  in
  let all_flows =
    List.concat_map (fun l -> List.map (fun o -> (l, o)) outputs) elements
  in
  let raise =
    action_of_components
      (module V.Lattice)
      (module V.Outputs)
      V.Raise.act bounds
  in
  let systems =
    List.concat_map
      (fun (e : Grades.GradeSystemRegistry.entry) ->
        match e.over_lattice with
        | None -> []
        | Some over ->
            let (module GS) = over lattice in
            let module M = Morphism (GS) in
            let read lit =
              match GS.E.of_lit lit with
              | c -> Some c
              | exception Grade.Invalid_literal _ -> None
            in
            check
              (GS.E.name ^ " to " ^ GS.R.name ^ ": the declared lattice")
              (Option.equal Grades.GradeLattice.equal GS.lattice (Some lattice))
              label
            :: M.laws ~context bounds
                 (List.filter_map read (Grade.Top :: timed)))
      Grades.GradeSystemRegistry.systems
  in
  systems
  @ laws (grade "lattice") (Grade.Top :: List.map element names)
  @ laws (grade "time-lower-bound-lattice") timed
  @ laws (grade "time-upper-bound-lattice") timed
  @ laws (grade "time-interval-lattice") (Grade.Top :: intervals)
  @ laws (grade "flow-sensitive-levels") (Grade.Top :: flows)
  @ semilattice_laws
      ~width:(List.length written_elements)
      (module V.WrittenAt)
      written_elements
  @ semilattice_laws ~width:(List.length outputs) (module V.Outputs) outputs
  @ action_laws raise elements outputs
  @ semidirect_laws (module V.FlowSensitiveLevels) raise bounds all_flows

let declared_lattice_laws = List.concat_map declared_laws_over declared_lattices

(* The order, the joins, the numbering, the equality and the descriptions of
   declared lattices. *)
let declared_lattice_structure =
  let module L = Grades.GradeLattice in
  let diamond = snd (List.hd declared_lattices) in
  let chain = snd (List.nth declared_lattices 1) in
  let element name = Option.get (L.index diamond name) in
  let show = L.label diamond in
  let all = L.elements diamond in
  [
    expect "declared lattice: join of Team and Partner" Fun.id
      ~expected:"Confidential"
      (show (L.join diamond (element "Team") (element "Partner")));
    check "declared lattice: Team and Partner are incomparable"
      ((not (L.leq diamond (element "Team") (element "Partner")))
      && not (L.leq diamond (element "Partner") (element "Team")))
      "comparable";
    expect "declared lattice: least" Fun.id ~expected:"Public"
      (show (L.bottom diamond));
    expect "declared lattice: greatest" Fun.id ~expected:"Confidential"
      (show (L.top diamond));
    check "declared lattice: the numbering extends the order"
      (List.for_all
         (fun i ->
           List.for_all (fun j -> (not (L.leq diamond i j)) || i <= j) all)
         all)
      "not a linear extension";
    check "declared lattice: equal however the chains are ordered"
      (L.equal diamond
         (declared_lattice
            [
              [ "Public"; "Partner"; "Confidential" ];
              [ "Public"; "Team"; "Confidential" ];
            ]))
      "not equal";
    check "declared lattice: Low < High is the default"
      (L.equal L.default (declared_lattice [ [ "Low"; "High" ] ]))
      "not equal";
    check "declared lattice: a diamond is not a chain"
      (not (L.equal diamond chain))
      "equal";
    expect "declared lattice: few elements listed" Fun.id
      ~expected:"its elements are `Public`, `Internal` and `Secret`"
      (L.its_elements chain);
    expect "declared lattice: many elements summarised" Fun.id
      ~expected:"its 5 elements range from `P` to `T`"
      (L.its_elements (declared_lattice [ [ "P"; "Q"; "R"; "S"; "T" ] ]));
    expect "declared lattice: one element" Fun.id ~expected:"the element `Only`"
      (L.the_elements (declared_lattice [ [ "Only" ] ]));
  ]

(* The laws of the instances of the delays. *)
let delay_laws =
  stepped_delay_laws ~name:"natural delays" (module Grades.Delay.Nat)
  @ measured_delay_laws ~name:"rational delays" (module Grades.Delay.Rational)

(* [out_of_range f] is whether [f ()] is rejected as out of range by a typing
   error. *)
let out_of_range f =
  match f () with
  | _ -> false
  | exception Utils.Error.Error { kind = Utils.Diagnostic.Typing; message; _ }
    ->
      contains message "exceeds the supported range"

(* The arithmetic of delays beyond the integers of the machine, and the
   witnesses of constants whose grid is not representable. *)
let ranges =
  let module N = Grades.Delay.Nat in
  let module Q = Grades.Delay.Rational in
  let completeness = function
    | Grades.Delay.Complete -> "complete"
    | Grades.Delay.Partial -> "partial"
  in
  let huge = Rational.of_z (Z.pow (Z.of_int 10) 20) in
  [
    expect "natural delays: 2 + 3" string_of_int ~expected:5 (N.add 2 3);
    check "natural delays: max_int + 1 is out of range"
      (out_of_range (fun () -> N.add max_int 1))
      "accepted";
    check "natural delays: max_int + 0 is in range"
      (N.add max_int 0 = max_int)
      "rejected";
    expect "natural delays: witnesses of 1 and 2" completeness
      ~expected:Grades.Delay.Complete
      (snd (N.witnesses ~degree:1 [ 1; 2 ]));
    expect "natural delays: witnesses of max_int and 1" completeness
      ~expected:Grades.Delay.Partial
      (snd (N.witnesses ~degree:1 [ max_int; 1 ]));
    check "natural delays: partial witnesses include a positive delay"
      (List.exists
         (fun d -> d > 0)
         (fst (N.witnesses ~degree:1 [ max_int; 1 ])))
      "none positive";
    expect "rational delays: witnesses of 1/2 and 1/3" completeness
      ~expected:Grades.Delay.Complete
      (snd (Q.witnesses ~degree:2 [ Rational.make 1 2; Rational.make 1 3 ]));
    expect "rational delays: witnesses of 10^20" completeness
      ~expected:Grades.Delay.Partial
      (snd (Q.witnesses ~degree:1 [ huge ]));
    expect "rational delays: witnesses of 1/2^62 and 1/3" completeness
      ~expected:Grades.Delay.Partial
      (snd
         (Q.witnesses ~degree:1
            [ Rational.make_z Z.one (Z.shift_left Z.one 62); Rational.make 1 3 ]));
    check "rational delays: partial witnesses include a positive delay"
      (List.exists
         (fun d -> Rational.sign d > 0)
         (fst (Q.witnesses ~degree:1 [ huge ])))
      "none positive";
  ]

(* The bounds of durations of grades: those the time grades denote, those
   the trace grades with banked delays imply, the intersection of a
   product's, and none for the grades that do not bound durations. *)
let duration_bounds =
  let show = function
    | Some (lo, hi) -> Grade.show_interval Rational.show lo hi
    | None -> "None"
  in
  let durations name (module G : Grade.S) lit expected =
    expect
      ("duration bounds: " ^ name)
      show ~expected
      (G.duration_bounds bounds (G.of_lit lit))
  in
  let closed n = Grade.Closed (Rational.of_int n) in
  let interval lo hi = Grade.Interval (lo, hi) in
  [
    durations "time-lower-bound" time_lower (Grade.Int 3)
      (Some (closed 3, Grade.Unbounded));
    durations "time-upper-bound" time_upper (Grade.Int 3)
      (Some (closed 0, closed 3));
    durations "time-upper-bound, infinite" time_upper Grade.Inf
      (Some (closed 0, Grade.Unbounded));
    durations "time-interval" time_interval
      (interval (Grade.Closed (Grade.Int 2)) (Grade.Closed (Grade.Int 4)))
      (Some (closed 2, closed 4));
    durations "time-interval, open over whole steps" time_interval
      (interval (Grade.Open (Grade.Int 2)) (Grade.Open (Grade.Int 6)))
      (Some (closed 3, closed 5));
    durations "time-interval-rational, open" rational_interval
      (interval (Grade.Open (Grade.Int 2)) (Grade.Open (Grade.Int 4)))
      (Some (Grade.Open (Rational.of_int 2), Grade.Open (Rational.of_int 4)));
    durations "time-interval-rational, unbounded" rational_interval
      (interval (Grade.Closed (Grade.Rat (Rational.make 1 2))) Grade.Unbounded)
      (Some (Grade.Closed (Rational.make 1 2), Grade.Unbounded));
    durations "banked-traces-lower-bound, implied" traces_lower
      (Grade.Braces (Grade.Seq (Grade.Letter "Send", Grade.Tick 3)))
      (Some (closed 4, closed 5));
    durations "banked-traces-interval, infinite above" traces_interval
      (interval (Grade.Closed (Grade.Braces (Grade.Letter "Send")))
         Grade.Unbounded)
      (Some (closed 1, Grade.Unbounded));
    durations "banked-traces-upper-bound, the top" traces_upper Grade.Top
      (Some (closed 0, Grade.Unbounded));
    durations "time-upper-bound-lattice, the time component"
      (module UpperLattice : Grade.S)
      (lit_of_pair 5 "High")
      (Some (closed 0, closed 5));
    durations "lattice, none"
      (module LatticeGrades.Lattice : Grade.S)
      (Grade.Name "High") None;
    expect "duration bounds: intersection of a product's components" show
      ~expected:(Some (closed 3, closed 5))
      (Grade.intersect_durations
         (Some (closed 3, Grade.Unbounded))
         (Some (closed 0, closed 5)));
  ]

(* The product of the time upper bounds and the energy budgets. *)
let energy_products =
  let module E = Grades.EnergyGrades.TimeUpperBoundEnergy in
  let show = E.show in
  let te t e = E.of_lit (Grade.Tuple [ Grade.Int t; Grade.Int e ]) in
  let durations = function
    | Some (lo, hi) -> Grade.show_interval Rational.show lo hi
    | None -> "None"
  in
  [
    expect "time and energy: delays draw no energy" Fun.id ~expected:"(5, 0)"
      (show (E.of_delay 5));
    expect "time and energy: product" Fun.id ~expected:"(3, 7)"
      (show (E.mul (te 1 2) (te 2 5)));
    expect "time and energy: join" Fun.id ~expected:"(2, 5)"
      (show (E.join (te 1 5) (te 2 2)));
    check "time and energy: order componentwise"
      (E.leq bounds (te 1 2) (te 2 5) && not (E.leq bounds (te 1 6) (te 2 5)))
      "(1, 2) <= (2, 5), not (1, 6) <= (2, 5)";
    expect "time and energy: closure" Fun.id ~expected:"(∞, ∞)"
      (match E.plus (te 1 2) with Some c -> show c | None -> "None");
    expect "time and energy: durations of the time component" durations
      ~expected:(Some Rational.(Grade.Closed zero, Grade.Closed (of_int 2)))
      (E.duration_bounds bounds (te 2 5));
    expect "time and energy: time shadow" Fun.id ~expected:"(2, 0)"
      (show (E.of_bounds (Grade.Closed 1, Grade.Closed 2)));
    expect "time and energy: unit least" show_bool ~expected:true E.unit_least;
    expect "time and energy: no running-time bounds" show_bool ~expected:false
      E.needs_op_bounds;
  ]

(* The error bounds: a sum saturating at [1], a delay [d] introducing the error
   [min(1, d/1000)]. *)
let error_bound_laws =
  let module E = Grades.ErrorGrades.ErrorBounds in
  let e n d = E.of_lit (Grade.rational_lit (Rational.make n d)) in
  [
    expect "error bounds: product" Fun.id ~expected:"0.005"
      (E.show (E.mul (e 1 1000) (e 4 1000)));
    expect "error bounds: product saturating at 1" Fun.id ~expected:"1"
      (E.show (E.mul (e 3 4) (e 1 2)));
    check "error bounds: the top absorbs products"
      (E.is_top bounds (E.mul E.top (e 1 8)))
      "1 · 1/8 = 1";
    expect "error bounds: join" Fun.id ~expected:"0.5"
      (E.show (E.join (e 1 2) (e 1 3)));
    check "error bounds: order"
      (E.leq bounds (e 1 3) (e 1 2) && not (E.leq bounds (e 1 2) (e 1 3)))
      "1/3 <= 1/2, not 1/2 <= 1/3";
    expect "error bounds: decoherence rate" Fun.id ~expected:"0.001"
      (Rational.show E.decoherence_rate);
    expect "error bounds: a delay of 5" Fun.id ~expected:"0.005"
      (E.show (E.of_delay (Rational.of_int 5)));
    expect "error bounds: a fractional delay" Fun.id ~expected:"1/3000"
      (E.show (E.of_delay (Rational.make 1 3)));
    expect "error bounds: a delay saturating at 1" Fun.id ~expected:"1"
      (E.show (E.of_delay (Rational.of_int 2000)));
    check "error bounds: of_delay monotone"
      (E.leq bounds
         (E.of_delay (Rational.of_int 2))
         (E.of_delay (Rational.of_int 3)))
      "of_delay 2 <= of_delay 3";
    expect "error bounds: time shadow of the upper end" Fun.id ~expected:"0.003"
      (E.show
         (E.of_bounds
            (Grade.Closed (Rational.of_int 1), Grade.Open (Rational.of_int 3))));
    expect "error bounds: time shadow of unbounded bounds" Fun.id ~expected:"1"
      (E.show (E.of_bounds (Grade.Closed Rational.zero, Grade.Unbounded)));
    expect "error bounds: closure of a positive bound" Fun.id ~expected:"1"
      (match E.plus (e 1 1000) with Some c -> E.show c | None -> "None");
    expect "error bounds: closure of the unit" Fun.id ~expected:"0"
      (match E.plus E.one with Some c -> E.show c | None -> "None");
    check "error bounds: no durations"
      (Option.is_none (E.duration_bounds bounds (e 1 2)))
      "";
    expect "error bounds: unit least" show_bool ~expected:true E.unit_least;
  ]

(* The flow-sensitive grades print [⊤] for the top alone. *)
let flow_tops =
  let module F = LatticeGrades.FlowSensitiveLevels in
  [
    expect "flow-sensitive-levels: the top prints as ⊤" Fun.id ~expected:"⊤"
      (F.show F.top);
    check
      "flow-sensitive-levels: a low element with every output written is not ⊤"
      (F.show (LatticeGrades.Lattice.one, LatticeGrades.Outputs.top) <> "⊤")
      (F.show (LatticeGrades.Lattice.one, LatticeGrades.Outputs.top));
  ]

let () =
  let checks =
    delay_laws @ lattice @ products @ counterexamples
    @ semidirect_counterexamples @ witnesses @ settled_conditions @ literals
    @ negative_delays @ tops @ registry @ registered_laws
    @ registered_repetitions @ fractional_laws @ inclusion_laws @ indexed
    @ mode_laws @ resource_laws @ interval_read_back @ time_grade_laws
    @ schedule_laws @ resource_construction_laws @ finite_laws
    @ declared_lattice_laws @ declared_lattice_structure @ ranges @ flow_tops
    @ duration_bounds @ mode_time_laws @ timed_regex_laws @ timed_regex_overflow
    @ timed_regex_star @ timed_regex_star_reference @ timed_regex_closures
    @ regular_trace_closures @ finite_run_set_closures @ inter_arrival_closures
    @ energy_products @ error_bound_laws @ system_laws
  in
  let failures = List.filter (fun c -> not c.passed) checks in
  List.iter (Printf.printf "note: %s\n") registered_notes;
  List.iter (fun c -> Printf.printf "FAIL %s: %s\n" c.name c.detail) failures;
  Printf.printf "%d of %d checks passed\n"
    (List.length checks - List.length failures)
    (List.length checks);
  if failures <> [] then exit 1

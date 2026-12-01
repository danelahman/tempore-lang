Programs with operations, handlers, default implementations and delays,
compiled to Python, print the results of their runs as the interpreter prints
them, without the final state of the resources of each run. A run that ends at
an unhandled operation call prints its continuation, whose source the Python
program does not keep, as <continuation>; the interpreter's continuation is
replaced by it before the comparison.

  $ normalise () {
  >   awk '/^State:/ { skip = 1 } /^$/ { skip = 0 } !skip' |
  >   awk '/^perform / { sub(/ \(op_var\..*/, " (<continuation>)"); print; skip = 1; next }
  >        /^$/ { skip = 0 } !skip'
  > }
  $ parity () {
  >   ../../tempore --grades "$1" "$2" 2>&1 | normalise > interpreter.out
  >   ../../tempore --grades "$1" --emit-opentrons program.py "$2" > /dev/null &&
  >   python3 _opentrons/protocols/program.py > python.out 2>&1
  >   diff interpreter.out python.out && cat python.out
  > }

The handler examples whose handlers are tail-resumptive.

  $ parity time-lower-bound ../../examples/handlers/nested.tpe
  === Run 1 ===
  return 7
  
  $ parity time-lower-bound ../../examples/handlers/3d_printing.tpe
  === Run 1 ===
  return (Complete (UvCured (Cooled (Fresh (Model "Sword")))), 
          Complete (UvCured (Cooled (Fresh (Model "Hammer")))))
  
  $ parity banked-traces-interval ../../examples/banked_traces/3d_printing.tpe
  === Run 1 ===
  return (Mounted (Printed (Cooled (Extruded (Heated (Model "Sword"))))))
  
  === Run 2 ===
  return ("Sword #1", Printed (Cooled (Extruded (Heated (Model "Sword")))))
  
  === Run 3 ===
  return (Model "Sword")
  
  === Run 4 ===
  return Epoxy
  

Handlers whose cases run outside them, operations forwarded past a handler,
return cases, a closure called under a handler other than the one it was
created under, handlers returned by a function, and a case whose operation no
handler handles.

  $ parity time-lower-bound handlers_tail.tpe
  === Run 1 ===
  return 40
  
  === Run 2 ===
  return 7
  
  === Run 3 ===
  return 102
  
  === Run 4 ===
  return 201
  
  === Run 5 ===
  return 6
  
  === Run 6 ===
  return (6, 10)
  
  === Run 7 ===
  return 60
  
  === Run 8 (unhandled operation) ===
  perform Log 3 (<continuation>)
  

Continuations that bind the same variable one inside the other, as the calls
of one function nested in each other give them.

  $ parity time-lower-bound handlers_shadowing.tpe
  === Run 1 ===
  return 2
  
  === Run 2 ===
  return 8
  

Default implementations: those declared above a run, run outside every
handler; and runs that end at an unhandled operation call.

  $ parity time-lower-bound defaults.tpe
  === Run 1 (unhandled operation) ===
  perform Measure 3 (<continuation>)
  
  === Run 2 (unhandled operation) ===
  perform Measure 3 (<continuation>)
  
  === Run 3 (unhandled operation) ===
  perform Log "calibrated" (<continuation>)
  
  === Run 4 ===
  return (Reading 8)
  
  === Run 5 ===
  return (Reading 9)
  
  === Run 6 ===
  return (Reading 105)
  
  === Run 7 ===
  return (Some (Reading 5))
  

As the interpreter, the Python program ends with exit code 3 when a run fails:

  $ ../../tempore defaults.tpe > /dev/null
  [3]
  $ python3 _opentrons/protocols/program.py > /dev/null
  [3]

Operations with running-time bounds and no binding functions: their runs end
at the unhandled call, or run the default implementation.

  $ parity banked-traces-interval-rational monitors.tpe
  === Run 1 (unhandled operation) ===
  perform CC 1 (<continuation>)
  
  === Run 2 (unhandled operation) ===
  perform OO 1 (<continuation>)
  
  === Run 3 (unhandled operation) ===
  perform CO 1 (<continuation>)
  
  === Run 4 (unhandled operation) ===
  perform OC 1 (<continuation>)
  
  === Run 5 ===
  return 2
  

The monitors of binding functions on the virtual clock: a call is checked
against the bounds of its operation, each end closed or open; outside them it
aborts the run under the policy abort, and is reported and recorded under warn.
Delays and declared durations advance the clock, scaled by the time unit.

  $ ../../tempore --grades banked-traces-interval-rational --emit-opentrons monitors.py monitors.tpe &&
  > python3 monitor_driver.py _opentrons/protocols/monitors.py
  Wrote _opentrons/protocols/monitors.py
  Policy abort:
    CC [2, 4], 1 s: aborts: Operation `CC` took 1 s, outside its running-time bounds [2, 4] s
    CC [2, 4], 2 s: returns 2
    CC [2, 4], 3 s: returns 2
    CC [2, 4], 4 s: returns 2
    CC [2, 4], 5 s: aborts: Operation `CC` took 5 s, outside its running-time bounds [2, 4] s
    OO (2, 4), 1 s: aborts: Operation `OO` took 1 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 2 s: aborts: Operation `OO` took 2 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 3 s: returns 2
    OO (2, 4), 4 s: aborts: Operation `OO` took 4 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 5 s: aborts: Operation `OO` took 5 s, outside its running-time bounds (2, 4) s
    CO [2, 4), 1 s: aborts: Operation `CO` took 1 s, outside its running-time bounds [2, 4) s
    CO [2, 4), 2 s: returns 2
    CO [2, 4), 3 s: returns 2
    CO [2, 4), 4 s: aborts: Operation `CO` took 4 s, outside its running-time bounds [2, 4) s
    CO [2, 4), 5 s: aborts: Operation `CO` took 5 s, outside its running-time bounds [2, 4) s
    OC (2, 4], 1 s: aborts: Operation `OC` took 1 s, outside its running-time bounds (2, 4] s
    OC (2, 4], 2 s: aborts: Operation `OC` took 2 s, outside its running-time bounds (2, 4] s
    OC (2, 4], 3 s: returns 2
    OC (2, 4], 4 s: returns 2
    OC (2, 4], 5 s: aborts: Operation `OC` took 5 s, outside its running-time bounds (2, 4] s
  Policy warn:
    CC [2, 4], 1 s: returns 2
      reported: Operation `CC` took 1 s, outside its running-time bounds [2, 4] s
    CC [2, 4], 2 s: returns 2
    CC [2, 4], 3 s: returns 2
    CC [2, 4], 4 s: returns 2
    CC [2, 4], 5 s: returns 2
      reported: Operation `CC` took 5 s, outside its running-time bounds [2, 4] s
    OO (2, 4), 1 s: returns 2
      reported: Operation `OO` took 1 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 2 s: returns 2
      reported: Operation `OO` took 2 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 3 s: returns 2
    OO (2, 4), 4 s: returns 2
      reported: Operation `OO` took 4 s, outside its running-time bounds (2, 4) s
    OO (2, 4), 5 s: returns 2
      reported: Operation `OO` took 5 s, outside its running-time bounds (2, 4) s
    CO [2, 4), 1 s: returns 2
      reported: Operation `CO` took 1 s, outside its running-time bounds [2, 4) s
    CO [2, 4), 2 s: returns 2
    CO [2, 4), 3 s: returns 2
    CO [2, 4), 4 s: returns 2
      reported: Operation `CO` took 4 s, outside its running-time bounds [2, 4) s
    CO [2, 4), 5 s: returns 2
      reported: Operation `CO` took 5 s, outside its running-time bounds [2, 4) s
    OC (2, 4], 1 s: returns 2
      reported: Operation `OC` took 1 s, outside its running-time bounds (2, 4] s
    OC (2, 4], 2 s: returns 2
      reported: Operation `OC` took 2 s, outside its running-time bounds (2, 4] s
    OC (2, 4], 3 s: returns 2
    OC (2, 4], 4 s: returns 2
    OC (2, 4], 5 s: returns 2
      reported: Operation `OC` took 5 s, outside its running-time bounds (2, 4] s
  Policy off:
    CC, 5 s: returns 2, 0 monitored calls
  Exact durations:
    Wait, 0.5 s: returns 2
    Wait, 1.5 s: returns 2
    Wait, 1.500000001 s: aborts: Operation `Wait` took 1.500000001 s, outside its running-time bounds [0.5, 1.5] s
  Time unit of 60 s:
    CC, 150 s: returns 2
    CC, 100 s: aborts: Operation `CC` took 100 s, outside its running-time bounds [120, 240] s
  Timeline:
    At 0 s: operation `CC` took 3 s, within its running-time bounds [2, 4] s
    At 3 s: operation `OO` took 5 s, outside its running-time bounds (2, 4) s
    At 8 s: operation `CO` took 2 s, within its running-time bounds [2, 4) s
    At 10 s: operation `OC` took 4 s, within its running-time bounds (2, 4] s
    clock at the end: 16.75 s
  Delays and the default of Wait, time unit 60 s:
    returns 2 at 165 s, 0 monitored calls

The bounds of a compound operation are those its grade implies, read over the
bounds of the operations it names, compound ones included.

  $ cat > compound.tpe <<'TPE'
  > operation A : unit ~> unit ! {A} within [1, 2]
  > operation B : unit ~> unit ! {A; A}
  > operation C : unit ~> unit ! {B; A}
  > run return ()
  > TPE
  $ ../../tempore --grades banked-traces-upper-bound --emit-opentrons compound.py compound.tpe &&
  > grep '^tempore_op_C ' _opentrons/protocols/compound.py
  Wrote _opentrons/protocols/compound.py
  tempore_op_C = tempore_Operation("C", tempore_Bounds(tempore_Fraction(3, 1), True, tempore_Fraction(6, 1), True))

A handler compiles to direct calls only if it is tail-resumptive: each of its
operation cases resumes its continuation exactly once on every path, in tail
position, and uses it in no other way. A handler of the code of a run, or of a
default implementation, that is not is refused at the offending occurrence of
the continuation, or at the end of a branch that does not resume it, with the
messages of the Arduino backend:

  $ refuse () { ../../tempore --grades "$1" --emit-opentrons refused.py "$2"; echo "exit $?"; }

  $ refuse time-lower-bound ../../examples/handlers/lower_bound.tpe
  File "../../examples/handlers/lower_bound.tpe", line 61, characters 23-24:
  61 |       let y = continue k with 42 in
                              ^
  Compilation error: The continuation `k` of the case of `Get` is resumed outside tail position, so the handler cannot be compiled to direct calls
  exit 1

  $ cat > twice.tpe <<'TPE'
  > operation Ping : unit ~> nat ! 0
  > let twice =
  >   handler
  >   | x -> x
  >   | Ping () k -> let a = continue k with 1 in continue k with a
  > run handle perform Ping () with twice
  > TPE
  $ refuse time-lower-bound twice.tpe
  File "twice.tpe", line 5, characters 34-35:
  5 |   | Ping () k -> let a = continue k with 1 in continue k with a
                                        ^
  Compilation error: The continuation `k` of the case of `Ping` is resumed outside tail position, so the handler cannot be compiled to direct calls
  exit 1

  $ cat > never.tpe <<'TPE'
  > operation Ping : nat ~> nat ! 0
  > let branch =
  >   handler
  >   | x -> x
  >   | Ping n k -> if n = 0 then continue k with 1 else 0
  > run handle perform Ping 1 with branch
  > TPE
  $ refuse time-upper-bound never.tpe
  File "never.tpe", line 5, characters 53-54:
  5 |   | Ping n k -> if n = 0 then continue k with 1 else 0
                                                           ^
  Compilation error: The case of `Ping` ends here without resuming its continuation `k`, so the handler cannot be compiled to direct calls
  exit 1

  $ cat > passed.tpe <<'TPE'
  > operation Ping : unit ~> nat ! 0
  > let passed =
  >   handler
  >   | x -> x
  >   | Ping () k -> let resume c = continue c with 1 in resume k
  > run handle perform Ping () with passed
  > TPE
  $ refuse time-lower-bound passed.tpe
  File "passed.tpe", line 5, characters 60-61:
  5 |   | Ping () k -> let resume c = continue c with 1 in resume k
                                                                  ^
  Compilation error: The continuation `k` of the case of `Ping` is used other than by its resumption in tail position, so the handler cannot be compiled to direct calls
  exit 1

A handler that no run and no default implementation uses is not compiled, nor
checked:

  $ cat > unused.tpe <<'TPE'
  > operation Ping : unit ~> nat ! 0
  > let twice =
  >   handler
  >   | x -> x
  >   | Ping () k -> let a = continue k with 1 in continue k with a
  > run return 0
  > TPE
  $ refuse time-lower-bound unused.tpe
  Wrote _opentrons/protocols/refused.py
  exit 0

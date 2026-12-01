The backend of Python effect trees run by an abstract machine, which supports
general handlers, written by --emit-opentrons-abstract-machine: the programs
print the results of their runs as the interpreter prints them, without the
final state of the resources of each run. A run that ends at an unhandled
operation call prints its continuation as <continuation>; the interpreter's
continuation is replaced by it before the comparison.

  $ normalise () {
  >   awk '/^State:/ { skip = 1 } /^$/ { skip = 0 } !skip' |
  >   awk '/^perform / { sub(/ \(op_var\..*/, " (<continuation>)"); print; skip = 1; next }
  >        /^$/ { skip = 0 } !skip'
  > }
  $ parity () {
  >   ../../tempore --grades "$1" "$2" 2>&1 | normalise > interpreter.out
  >   ../../tempore --grades "$1" --emit-opentrons-abstract-machine program.py "$2" > /dev/null &&
  >   python3 _opentrons/protocols/program.py > python.out 2>&1
  >   diff interpreter.out python.out && cat python.out
  > }

The handler examples, those whose cases are not tail-resumptive included,
which --emit-opentrons refuses:

  $ ../../tempore --emit-opentrons refused.py ../../examples/handlers/lower_bound.tpe 2>&1 | tail -1
  Compilation error: The continuation `k` of the case of `Get` is resumed outside tail position, so the handler cannot be compiled to direct calls

  $ parity time-lower-bound ../../examples/handlers/lower_bound.tpe
  === Run 1 ===
  return 48
  
  === Run 2 ===
  return 23
  
  === Run 3 (unhandled operation) ===
  perform Set 42 (<continuation>)
  

As the interpreter, the Python program ends with exit code 3 when a run fails:

  $ python3 _opentrons/protocols/program.py > /dev/null
  [3]
  $ parity time-lower-bound ../../examples/handlers/nested.tpe
  === Run 1 ===
  return 7
  

  $ parity time-upper-bound ../../examples/handlers/upper_bound.tpe
  === Run 1 ===
  return 45
  
  === Run 2 ===
  return 0
  
  === Run 3 ===
  return 46
  
  === Run 4 ===
  return 42
  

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
  

Continuations resumed twice, nested handlers forwarding operations to the outer
one, and deep handling of every call in the continuation.

  $ parity time-lower-bound handlers_resume.tpe
  === Run 1 ===
  return (3::2::2::1::2::1::1::0::[])
  
  === Run 2 ===
  return ((1, 1)::(1, 0)::(0, 1)::(0, 0)::[], 1::11::10::0::11::10::[])
  
  === Run 3 ===
  return ((1, 1::[])::(0, 0::[])::[])
  
  === Run 4 ===
  return (0, 4::3::2::1::0::[])
  
  === Run 5 ===
  return "done"
  

Continuations dropped, with the frames inside the handler.

  $ parity time-upper-bound handlers_drop.tpe
  === Run 1 ===
  return (Some 3)
  
  === Run 2 ===
  return None
  
  === Run 3 ===
  return (None, "after")
  
  === Run 4 ===
  return None
  
  === Run 5 ===
  return (Some 43)
  

A handler applied to 100000 calls, its continuation growing with them, runs in
Python without a bound on the depth of the stack.

  $ ../../tempore --emit-opentrons-abstract-machine deep_effects.py effects_deep.tpe &&
  > python3 _opentrons/protocols/deep_effects.py
  Wrote _opentrons/protocols/deep_effects.py
  === Run 1 ===
  return 4999950000
  

Recursion 100000 deep, beyond the reach of the interpreter in a test, runs in
Python without a bound on the depth of the stack.

  $ ../../tempore --emit-opentrons-abstract-machine deep.py deep.tpe &&
  > python3 _opentrons/protocols/deep.py
  Wrote _opentrons/protocols/deep.py
  === Run 1 ===
  return 100000
  
  === Run 2 ===
  return 5000050000
  
  === Run 3 ===
  return 100000
  
  === Run 4 ===
  return 10000100000
  

Protocols: with --bind, the program is written as an Opentrons protocol whose
operations are performed by the functions of the binding file, here run with
the stub opentrons package of ../opentrons/stub, whose protocol context prints
the commands it is given, on the virtual clock. Each call of a binding function
is checked against the running-time bounds of its operation:

  $ simulate () {
  >   python3 ../opentrons/protocol_driver.py "_opentrons/protocols/$1"
  > }
  $ ../../tempore --grades time-interval --emit-opentrons-abstract-machine ok.py \
  >   --bind ../opentrons/protocol_bindings.py ../opentrons/protocol_ok.tpe
  Warning: Operation `Probe`, which run 2 may perform, has no binding function in ../opentrons/protocol_bindings.py; a handler in the run's code has a case for it, so the run fails only if it performs it outside every such handler
  Wrote _opentrons/protocols/ok.py
  $ simulate ok.py
  requirements: {'robotType': 'Flex', 'apiLevel': '2.30'}
  comment: setup
  comment: Tempore run 1
  comment: pipette 1
  comment: Tempore timeline: At 0 s: operation `Pipette` took 1 s, within its running-time bounds [1, 2] s
  comment: Tempore run 1 returns 2
  comment: Tempore run 2
  comment: Tempore run 2 returns 7
  comment: Tempore run 3
  comment: Tempore timeline: At 1 s: delay of 3 s
  delay(seconds=3.0)
  comment: shake
  comment: Tempore timeline: At 4 s: operation `Shake` took 1 s, within its running-time bounds [0, 5] s
  comment: pipette 2
  comment: Tempore timeline: At 5 s: operation `Pipette` took 1 s, within its running-time bounds [1, 2] s
  comment: Tempore run 3 returns 3

A binding function outside the bounds of its operation ends the protocol under
the policy abort, after the comment of the call, and is reported by a comment
under warn:

  $ PIPETTE_SECONDS=3 simulate ok.py
  requirements: {'robotType': 'Flex', 'apiLevel': '2.30'}
  comment: setup
  comment: Tempore run 1
  comment: pipette 1
  comment: Tempore timeline: At 0 s: operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  error: tempore_BoundViolation: Operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  $ ../../tempore --grades time-interval --emit-opentrons-abstract-machine ok_warn.py \
  >   --monitor warn --bind ../opentrons/protocol_bindings.py \
  >   ../opentrons/protocol_ok.tpe 2> /dev/null
  Wrote _opentrons/protocols/ok_warn.py
  $ PIPETTE_SECONDS=3 simulate ok_warn.py
  requirements: {'robotType': 'Flex', 'apiLevel': '2.30'}
  comment: setup
  comment: Tempore run 1
  comment: pipette 1
  comment: Tempore timeline: At 0 s: operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  comment: Tempore warning: Operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  comment: Tempore run 1 returns 2
  comment: Tempore run 2
  comment: Tempore run 2 returns 7
  comment: Tempore run 3
  comment: Tempore timeline: At 3 s: delay of 3 s
  delay(seconds=3.0)
  comment: shake
  comment: Tempore timeline: At 6 s: operation `Shake` took 1 s, within its running-time bounds [0, 5] s
  comment: pipette 2
  comment: Tempore timeline: At 7 s: operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  comment: Tempore warning: Operation `Pipette` took 3 s, outside its running-time bounds [1, 2] s
  comment: Tempore run 3 returns 3

An operation that a run may perform outside every handler without a binding
function refuses the protocol, also if it has a default implementation, since
default implementations are not run on the device:

  $ ../../tempore --grades time-interval --emit-opentrons-abstract-machine lost.py \
  >   --bind ../opentrons/protocol_bindings.py ../opentrons/protocol_lost.tpe
  Error: Operation `Lost`, which run 1 may perform outside every handler, has no binding function in ../opentrons/protocol_bindings.py
  Error: Operation `Read`, which run 1 may perform outside every handler, has no binding function in ../opentrons/protocol_bindings.py: it has a default implementation only, which performs it in the interpreter and not on the device
  [1]
  $ test -e _opentrons/protocols/lost.py
  [1]

Under --debug, the operations of each run are listed with what performs them
on the device:

  $ ../../tempore --grades time-interval --no-stdlib --debug \
  >   --emit-opentrons-abstract-machine lost.py \
  >   --bind ../opentrons/protocol_bindings.py ../opentrons/protocol_lost.tpe \
  >   2> /dev/null | sed -n '/Performers/,$p'
  === Performers of the operations of the runs ===
  Run 1:
    Lost: no handler or binding function
    Read: no handler or binding function, and a default implementation that is not run on the device
  

Run as a script, a protocol executes its program as the interpreter does,
without the binding file:

  $ python3 _opentrons/protocols/ok.py
  === Run 1 (unhandled operation) ===
  perform Pipette 1 (<continuation>)
  
  === Run 2 ===
  return 7
  
  === Run 3 (unhandled operation) ===
  perform Pipette 2 (<continuation>)
  
  [3]

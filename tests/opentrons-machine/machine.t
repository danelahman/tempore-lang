The backend of Python effect trees run by an abstract machine, which supports
general handlers and which the command line does not offer: programs compiled
by machine_emit.exe print the results of their runs as the interpreter prints
them, without the final state of the resources of each run. A run that ends at
an unhandled operation call prints its continuation as <continuation>; the
interpreter's continuation is replaced by it before the comparison.

  $ normalise () {
  >   awk '/^State:/ { skip = 1 } /^$/ { skip = 0 } !skip' |
  >   awk '/^perform / { sub(/ \(op_var\..*/, " (<continuation>)"); print; skip = 1; next }
  >        /^$/ { skip = 0 } !skip'
  > }
  $ parity () {
  >   ../../tempore --grades "$1" "$2" 2>&1 | normalise > interpreter.out
  >   ./machine_emit.exe "$1" "$2" program.py &&
  >   python3 program.py > python.out 2>&1
  >   diff interpreter.out python.out && cat python.out
  > }

The handler examples, those whose cases are not tail-resumptive included.

  $ parity time-lower-bound ../../examples/handlers/lower_bound.tpe
  === Run 1 ===
  return 48
  
  === Run 2 ===
  return 23
  
  === Run 3 (unhandled operation) ===
  perform Set 42 (<continuation>)
  

As the interpreter, the Python program ends with exit code 3 when a run fails:

  $ python3 program.py > /dev/null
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

  $ ./machine_emit.exe time-lower-bound effects_deep.tpe deep_effects.py &&
  > python3 deep_effects.py
  === Run 1 ===
  return 4999950000
  

Recursion 100000 deep, beyond the reach of the interpreter in a test, runs in
Python without a bound on the depth of the stack.

  $ ./machine_emit.exe time-lower-bound deep.tpe deep.py && python3 deep.py
  === Run 1 ===
  return 100000
  
  === Run 2 ===
  return 5000050000
  
  === Run 3 ===
  return 100000
  
  === Run 4 ===
  return 10000100000
  

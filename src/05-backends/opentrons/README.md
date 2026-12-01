# Opentrons backend

The proof-of-concept Opentrons backend compiles a Tempore program to a
single-file Opentrons Python protocol for the Opentrons Flex, accepted by the
Opentrons App and by the simulator `opentrons_simulate`.

- Grades are erased.
- The program compiles to direct-style Python: functions are Python
  functions, a `let` is an assignment and a match a chain of `if` tests, so
  that the protocol can be read as the program.
- Handlers must be tail-resumptive, and compile to Python functions that the
  runtime calls where an operation is performed.
- The calls of the binding functions are monitored against the running-time
  bounds of their operations while the protocol runs.

## Protocols and binding files

A protocol consists of the `metadata` and `requirements` of the protocol,
the runtime, the binding file, the compiled program and the function `run`
that the robot and the simulator call. Run as a script,
`python3 _opentrons/protocols/protocol.py`, the file executes the program as
the interpreter does, without the binding file and with the default
implementations of the operations.

The binding file, in Python, defines

- `setup(protocol)`, which loads the labware, pipettes and modules and
  returns a context object;
- for an operation `Op`, a function `Op(ctx, arg)` that performs the
  operation on the context object and the argument and returns its result.

A binding function declares the nominal duration of its action by
`tempore_elapse(seconds)`. It builds a value of a constructor `Label` by
`tempore_con_Label(arg)`, or `tempore_con_Label()` for a constant
constructor.

The binding file must not define the names `metadata`, `requirements` and
`run`, nor names beginning with `tempore_` or `_tempore_`. Every name
`tempore_con_X` or `tempore_op_X` it uses must be declared by the compiled
program. The compiled program names its definitions so that they avoid the
names of the binding file.

## The compiled program

The compiled program declares each constructor `Label` of the program as a
class `tempore_con_Label` and each operation `Op` as a `tempore_Operation`
value `tempore_op_Op`, with the running-time bounds of the operation. A name
other than ASCII letters and digits with single underscores between them is
escaped and followed by its bytes in hexadecimal, so that `Show'` is declared
as `tempore_op_Show_p_53686f7727_`.

The definitions follow, in the order of the program, each under the name of
its variable. The bead clean-up of
[`cleanup.tpe`](../../../examples/opentrons/cleanup.tpe), for example,
compiles to

    def cleanup_steps_Bind(beads):
        name = beads.arg
        tempore_op_AddBeads()
        tempore_delay(7)
        tempore_op_MagnetOn()
        return tempore_con_Beads(name)

    ...

    cleanup_steps = tempore_Handler({
        tempore_op_Bind: cleanup_steps_Bind,
        tempore_op_Wash: cleanup_steps_Wash,
        tempore_op_EluteDNA: cleanup_steps_EluteDNA,
    })

    def cleanup(beads):
        settling = tempore_op_Bind(beads)
        tempore_delay(4)
        drying = tempore_op_Wash(settling)
        tempore_delay(3)
        return tempore_op_EluteDNA(drying)

    def run_1():
        with tempore_handling(cleanup_steps):
            return cleanup(tempore_con_Beads("beads"))

## From programs to protocols

- Values. A `nat` is an `int`, an `int` a `tempore_Int`, a subclass of
  `int`, a `float` a `float`, a `string` a `str`, a tuple a `tuple`, and `()`
  the unit value. A value of a constructor `Label` is an instance of
  `tempore_con_Label`, its argument the attribute `arg`. A list literal is
  `tempore_list(...)`.
- Functions. A function defined by a `let` is a Python function of the
  parameters of its curried form, a unit parameter left out, called with all
  its arguments at once. A partial application is a lambda. A variable keeps
  its name, followed by `_` if it is a keyword or a builtin of Python and by a
  number if the name is already taken in its scope. The operators of the
  standard library are operators of Python where their semantics agree, such
  as `+` on natural numbers, and functions of the runtime otherwise, such as
  `tempore_eq` for structural equality.
- Computations. A `let` is an assignment, a sequence is a sequence of
  statements, and a match a chain of `if` and `elif` tests of its subject,
  the last case in `else`, as every match is exhaustive. A subcomputation of
  an argument, as in `f (g x)`, is a nested call `f(g(x))`.
- Operations. `perform Op v` is the call `tempore_op_Op(v)`. An operation call
  that no handler handles calls the binding function of the operation. Default
  implementations, which model the device for runs without it, are not run on
  the robot or in the simulator. The file run as a script runs them, with no
  handler installed, in place of the binding functions.
- Delays. `delay q` is `tempore_delay(q)`, which calls `protocol.delay` for
  `q` units of duration.
- Boxes. `box` and `unbox` are erased: the variable they bind is the value
  boxed or unboxed, and neither generates an action.

## Handlers

A handler compiles only if it is tail-resumptive: each of its operation cases
resumes its continuation exactly once on every path, in tail position, and
uses it in no other way. The check is shared with the Arduino backend. A case
is then a Python function from the argument of the operation to the value the
continuation is resumed with, `continue k with v` being `return v`, and the
handler a `tempore_Handler` of its cases by operation and of its return case,
if that does not return its input.

`handle c with h` is a block `with tempore_handling(h):` around the code of
`c`, followed by the return case applied to its value. The runtime keeps the
stack of the installed handlers, so that handlers are deep, as in the
interpreter:

- an operation is handled by the innermost installed handler that has a case
  for it, and forwarded past those that have none;
- a case runs with the handlers outside its own installed, so that the
  operations it performs go to them, and then to the binding functions;
- a function performs its operations under the handlers installed where it is
  called, not where it is created.

The stack of handlers is dynamic, rather than specialised per handler at
compile time as in the Arduino backend, since Python functions are values: a
closure or a handler passed to a function needs no copy of the code for each
context, and each definition of the program is one Python definition.

## Recursion

Recursion is recursion of Python functions. A self tail call of a function
whose body creates no function is an iteration of a loop, so that it runs at
any depth. Any other recursion runs within the depth of the Python stack,
about a thousand nested calls. Beyond it the run ends with the run-time error
`Recursion deeper than the Python interpreter allows`. The examples recurse
at most a few levels deep.

## Refused programs

A program is refused when a handler of the code of its runs or of its default
implementations is not tail-resumptive. The error is reported at the
offending occurrence of the continuation, or at the end of the branch that
does not resume it:

    File "never.tpe", line 5, characters 53-54:
    5 |   | Ping n k -> if n = 0 then continue k with 1 else 0
                                                             ^
    Compilation error: The case of `Ping` ends here without resuming its
    continuation `k`, so the handler cannot be compiled to direct calls

The protocol is refused when

- the binding file defines no `setup` or defines a reserved name,
- the binding file uses a name `tempore_con_X` or `tempore_op_X` that names
  no constructor or operation of the program, or
- the code of a `run` command may perform an operation that has no binding
  function and that no handler in that code has a case for, also if it has a
  default implementation.

For an operation `Pause` with a default implementation, the error reads

    Error: Operation `Pause`, which run 1 may perform outside every handler,
    has no binding function in bindings.py: it has a default implementation
    only, which performs it in the interpreter and not on the device

Such an operation that a handler does have a case for is a warning if it is
atomic, since a call may escape the handlers, and ends the protocol with an
error if one does. It is accepted silently if it is compound, since a
compound operation is performed by handlers only.

A compilation to effect trees run by an abstract machine, which supports
general handlers, is in [`../opentrons-machine`](../opentrons-machine/README.md).
It is selected by `--emit-opentrons-abstract-machine` in place of
`--emit-opentrons`, with the same further options, and by the backend
Opentrons (abstract machine) of the web interface.

## Monitors and the time unit

Each call of a binding function is monitored against the running-time
bounds of its operation: those it declares by `within`, or else the
interval of durations its grade determines, such as `[2, 4]` for `! [2, 4]`
under `time-interval`. An operation with neither is not monitored.

A call outside its bounds ends the protocol with an error, is reported by a
comment, or is not checked, according to the monitor policy `abort`, `warn`
or `off`. Each run command is announced by a comment, each monitored call is
commented as it completes, and the value of the run is commented at its end.

In simulation the clock is virtual: it advances only by the delays of the
program and by the durations that binding functions declare. On the robot it
is the monotonic clock of the host, on which `tempore_elapse` has no effect.
A unit of duration of the program is a second unless `--time-unit` sets it.

## The simulator

The simulator is `opentrons_simulate` of the `opentrons` Python package
(tested with version 10.0.0), which needs Python 3.10 or later. Under Python
3.13 its installation builds NumPy from source, which needs a C compiler and
the Python development headers.
`make opentrons-deps` installs it in the virtual environment `_opentrons`,
and `make clean-opentrons` removes it, with the protocols in
`_opentrons/protocols`. A simulator installed otherwise is named by
`--simulator` or found on the `PATH`. A protocol run as a script needs only
Python 3.10 or later.

## Command line

    ./tempore --grades <grades> \
      --emit-opentrons protocol.py \
      --bind bindings.py \
      file.tpe

writes the protocol to `_opentrons/protocols/protocol.py`, creating the
directory if needed, and prints the path written.

A file name without a directory names a file in `_opentrons/protocols` of
the current directory, which git does not track; a name with a directory,
such as `./protocol.py`, is used as given.

Without `--bind`, only the compiled program is written. The options below
require `--bind`; `./tempore --help opentrons` lists them:

- `--api-level <level>` sets the `apiLevel` (default 2.30);
- `--robot flex` sets the robot (default `flex`, the only one);
- `--time-unit <unit>` sets the length of a unit of duration: `seconds` (the
  default), `minutes`, `hours` or a positive number of seconds;
- `--monitor abort|warn|off` sets the monitor policy (default `abort`);
- `--simulate` runs the protocol with the simulator and exits with its exit
  code; `--simulator <path>` names the executable, by default
  `opentrons_simulate` on the `PATH`, or else that of the virtual
  environment `_opentrons` in the directory of `tempore` or in the current
  directory.

For example,

    ./tempore --grades time-interval \
      --emit-opentrons elisa.py \
      --bind examples/opentrons/elisa_bindings.py \
      --time-unit minutes \
      --simulate \
      examples/opentrons/elisa.tpe

writes the ELISA protocol to `_opentrons/protocols/elisa.py` and simulates
it.

### Make targets

Each example `NAME` has the targets

- `make opentrons-NAME-emit`, which writes its protocol to
  `_opentrons/protocols/NAME.py`;
- `make opentrons-NAME-simulate`, which also simulates it, installing the
  simulator by `make opentrons-deps` first.

Further targets and variables:

- `make opentrons-simulate-all` simulates every example;
- `make examples-help` lists the targets;
- `MONITOR=warn` sets the monitor policy.

### Fragments
<!-- web-skip -->

The targets are defined by
[`examples/examples.mk`](../../../examples/examples.mk) from a fragment
`examples/opentrons/NAME.mk` next to the example, which sets its grades and
its unit of duration:

    EXAMPLE_GRADES = time-interval
    EXAMPLE_TIME_UNIT = minutes

## Examples

The directory [`examples/opentrons/`](../../../examples/opentrons/) holds the
following examples, each with a binding file `NAME_bindings.py`, a fragment
`NAME.mk` and a rejected variant `NAME_reject.tpe`. The unit of duration of
each is a minute.

- [`elisa.tpe`](../../../examples/opentrons/elisa.tpe): an enzyme-linked
  immunosorbent assay under `time-interval`. The typechecker proves, under
  the declared running times of the operations:
  - the diluted detection antibody is added within 20 minutes of its
    dilution;
  - the plate is washed only after at least 60 minutes with the antibody;
  - the development is stopped 15 to 20 minutes after the substrate is
    added.
- [`washes.tpe`](../../../examples/opentrons/washes.tpe): a bead clean-up
  with two or more ethanol washes, under
  `timed-regex-interval-rational`, each wash followed by a
  fresh tip and nothing else, with an idle binding, an idle air-dry and no
  removal of liquid off the magnet. The typechecker proves, under the
  declared running times of the operations:
  - the plate goes onto the magnet 5 to 10 minutes after the beads are mixed
    in, with only waiting in between;
  - the supernatant is removed, and the eluates transferred, after 2 to 5
    minutes of settling on the magnet, waiting only;
  - the elution buffer is added only after at least two washes, each but the
    last followed by a fresh tip and nothing else;
  - the last wash is followed by an air-dry of 2 to 3 minutes, waiting only,
    and a fresh tip;
  - the beads release the DNA off the magnet for 2 to 5 minutes, waiting
    only;
  - no supernatant is removed, no wash made and no eluate transferred while
    the plate is off the magnet.
- [`contamination.tpe`](../../../examples/opentrons/contamination.tpe): a
  ddPCR plate set-up under `time-upper-bound-lattice`, whose master mix is
  boxed `(30, High)` and unboxed for each dispensing. The typechecker
  proves, under the declared running times of the operations:
  - a tip is used only while it has touched nothing contaminated since it
    was put on, so that a tip that touched the test article is not used
    again;
  - the master mix is dispensed, each time, within 30 minutes of its
    preparation.
- [`reagents.tpe`](../../../examples/opentrons/reagents.tpe): a tagmentation
  with reagents boxed `[0, 30]`, under `time-interval`. The typechecker
  proves, under the declared running times of the operations:
  - each thawed reagent is dispensed within 30 minutes of its thawing;
  - a reagent taken from its window is dispensed before any further step.
- [`staggered.tpe`](../../../examples/opentrons/staggered.tpe): a fixation
  of columns at staggered times, under `time-interval`. The typechecker
  proves, under the declared running times of the operations:
  - each column, of any number, is rinsed 12 to 20 minutes after its
    fixative is added.
- [`beads.tpe`](../../../examples/opentrons/beads.tpe): a bead clean-up
  whose steps take the beads and return them, boxed `[5, ∞)` while they
  bind, `[3, ∞)` while they settle, `[2, 3]` while they air-dry and
  `[2, ∞)` while they release the DNA, under `time-interval`. The
  typechecker proves, under the declared running times of the operations:
  - the plate goes onto the magnet only after the beads have bound for at
    least 5 minutes;
  - the supernatant is removed, and the eluate transferred, only after the
    beads have been on the magnet at least 3 minutes;
  - the plate is moved off the magnet for the elution buffer 2 to 3 minutes
    after the last ethanol wash.
- [`binding.tpe`](../../../examples/opentrons/binding.tpe): a bead binding
  whose beads are mixed every 2 to 5 minutes, under `inter-arrival`. The
  typechecker proves, under the declared running times of the operations:
  - the beads are first mixed 1 to 2 minutes after the binding starts;
  - consecutive mixes start 2 to 5 minutes apart;
  - the binding ends at most 5 minutes after the start of the last mix.
- [`enzyme.tpe`](../../../examples/opentrons/enzyme.tpe): a reaction set-up
  whose enzyme mix is at most 30 minutes out of the cold block in total,
  under `mode-times`. The typechecker proves, under the declared running
  times of the operations:
  - each round returns the enzyme mix to the cold block at most 7 minutes
    after taking it out;
  - over the set-up the enzyme mix is out of the cold block at most
    30 minutes in total, and is back on it at the end;
  - a plate of reactions is loaded, filled and unloaded only while the
    enzyme mix is out, the block being free.
- [`stopread.tpe`](../../../examples/opentrons/stopread.tpe): a stop and
  read with plates boxed `[0, 30]`, under `time-interval`. The typechecker
  proves, under the declared running times of the operations:
  - each plate is read within 30 minutes of its stop;
  - the simulated reader keeps within the running times of Stop and Read,
    so that the bound holds under it.
- [`cleanup.tpe`](../../../examples/opentrons/cleanup.tpe): a bead clean-up
  whose compound operations are performed by a handler through the atomic
  operations, under `timed-regex-interval-rational`. The
  typechecker proves, under the declared running times of the operations:
  - each compound step performs the atomic operations its declaration names,
    in order and within its delays;
  - the supernatant is removed only after the beads have settled on the
    magnet for 3 to 5 minutes;
  - the elution buffer is added only after exactly two ethanol washes and an
    air-dry of 2 to 3 minutes.
- [`purification.tpe`](../../../examples/opentrons/purification.tpe): a
  bead purification under `timed-regex-interval-rational` whose operations
  that end a phase take the beads and return them boxed with the whole of
  the next phase, the operations inside a phase taking unit, exactly two
  washes accepted, all within the box of a token for the time the samples
  spend at room temperature, which the transfer to the cold block takes. The
  typechecker proves, under the declared running times of the operations:
  - the beads bind for 5 to 10 minutes before the plate goes on the magnet,
    and settle for 3 to 5 minutes before the supernatant is removed;
  - there are exactly two ethanol washes, the ethanol of each standing 0.5
    to 1.5 minutes, waiting only;
  - the beads air-dry for 3 to 5 minutes before the plate is moved off the
    magnet for the elution buffer;
  - the eluates are taken after 2 to 5 minutes in the buffer and 2 to 5
    minutes of settling on the magnet;
  - the eluates reach the cold block at most 40 minutes after the samples
    are taken out of the cold, with no other step before the transfer, and
    take the master mix 2 to 5 minutes later.

## Adding an example
<!-- web-skip -->

An example is a program `examples/opentrons/NAME.tpe` with its binding file
`NAME_bindings.py` and a fragment `NAME.mk`, which gives it its targets. Its
header gives the command that simulates it; `tests/make/examples.t` checks
that every example has a fragment and that its target `-simulate` runs that
command.

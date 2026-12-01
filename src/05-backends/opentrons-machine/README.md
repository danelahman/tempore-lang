# The Opentrons backend of effect trees

This directory holds an alternative compilation of Tempore programs to Python
for the Opentrons backend. A computation compiles to an effect tree
(`tempore_Ret`, `tempore_Bind`, `tempore_App`, `tempore_Perform`,
`tempore_Handle`, `tempore_Delay`), which an abstract machine in the runtime,
`tempore_execute`, runs with explicit stacks of frames and handlers. It
supports general handlers: a case may resume its continuation any number of
times, outside tail position, or not at all, and neither recursion nor a
growing continuation consumes Python stack.

It is selected on the command line by `--emit-opentrons-abstract-machine
FILE`, which takes the further options of `--emit-opentrons` (`--bind`,
`--time-unit`, `--monitor`, `--api-level`, `--robot`, `--simulate` and
`--simulator`) with the same meaning, and in the web interface by the backend
Opentrons (abstract machine), whose gallery lists the Opentrons examples and
an example of general handlers. The direct-style backend of
[`../opentrons`](../opentrons/README.md), of `--emit-opentrons` and of the
backend Opentrons, accepts tail-resumptive handlers only, and writes readable
Python. Protocols of both make the same calls of the binding functions, and
are refused for the same operations without binding functions.

- `machineEmit.ml`: the compilation to effect trees, and the plain Python
  program of a compiled program.
- `machineProtocol.ml`: the Opentrons protocol of a compiled program and its
  binding file.
- `machineNames.ml`: the Python identifiers of variables, operations and
  labels.
- `machine_runtime.py`: the runtime, embedded in the library.
- `machineCompiler.ml`: the compilation as a value of the type the command
  line and the web interface share with the direct-style backend.

The tests in [`tests/opentrons-machine`](../../../tests/opentrons-machine)
compile programs by `--emit-opentrons-abstract-machine` and compare their runs
with the interpreter, those with handlers that drop or resume their
continuations several times included, and run protocols with the stub of the
opentrons package.

# The Opentrons backend of effect trees

This directory holds an alternative compilation of Tempore programs to Python
for the Opentrons backend. A computation compiles to an effect tree
(`tempore_Ret`, `tempore_Bind`, `tempore_App`, `tempore_Perform`,
`tempore_Handle`, `tempore_Delay`), which an abstract machine in the runtime,
`tempore_execute`, runs with explicit stacks of frames and handlers. It
supports general handlers: a case may resume its continuation any number of
times, outside tail position, or not at all, and neither recursion nor a
growing continuation consumes Python stack.

It is not selectable from the command line or the web interface, which compile
with the direct-style backend of [`../opentrons`](../opentrons/README.md). That
backend accepts tail-resumptive handlers only, and writes readable Python.

- `machineEmit.ml`: the compilation to effect trees, and the plain Python
  program of a compiled program.
- `machineProtocol.ml`: the Opentrons protocol of a compiled program and its
  binding file.
- `machineNames.ml`: the Python identifiers of variables, operations and
  labels.
- `machine_runtime.py`: the runtime, embedded in the library.

The tests in [`tests/opentrons-machine`](../../../tests/opentrons-machine)
compile programs through this library and compare their runs with the
interpreter, those with handlers that drop or resume their continuations
several times included.

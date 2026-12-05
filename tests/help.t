The help of the command line: --help lists the options of a run, the grade
and backend options with a reference to their topics, and examples; --help
TOPIC and --help=TOPIC give the help on a topic. The help is printed on the
standard output with exit code 0.

  $ ../tempore --help
  Usage: ../tempore [OPTION]... [FILE]...
  Load the standard library and the files FILE, typecheck them, and run their run
  commands, printing each result with its final resource state.
  
  Running:
    --typecheck-only        Typecheck the files without running them
    --debug                 Print the inferred type schemes of the definitions of
                            the standard library and of the files, and what
                            performs each operation that each run may perform
                            outside its handlers
    --timeline              Print the timeline of each run after its result: its
                            delays and calls of operations performed by their
                            default implementations, with the events of these
                            indented below them, each with its grade, and the
                            resources boxed, with their grades, and unboxed, each
                            row with the grade accumulated before it; long grades
                            are shortened
    --timeline-full         Print the timelines of --timeline with their grades in
                            full; implies --timeline
    --no-stdlib             Do not load the standard library
  
  Grades:
    --grades NAME           Select the grade algebra (default: time-lower-bound);
                            see --help grades
    --resource-grades NAME  Select the grade algebra of the grades of boxes and
                            box types (default: the algebra of --grades); see
                            --help grade-systems
  
  Backends:
    --emit-opentrons FILE   Compile the files to Python, direct-style or with
                            general handlers; see --help opentrons
    --emit-arduino DIR      Compile the files to C++; see --help arduino
  
  Help:
    --help [TOPIC]          Print this help, or the help on TOPIC, one of grades,
                            grade-systems, opentrons, arduino, all
  
  Examples, from the root of the repository:
    Run a file under the default grade algebra:
      ./tempore examples/basics/nat.tpe
    Typecheck a file under the grade algebra time-interval, without running it:
      ./tempore --typecheck-only --grades time-interval \
        examples/time/intervals.tpe

  $ ../tempore --help grades
  Grade algebras:
    --grades NAME  Select the grade algebra (default: time-lower-bound)
  
  The names accepted by --grades, by family:
    Time:
      time-lower-bound                           Lower bounds
      time-upper-bound                           Upper bounds
      time-interval                              Intervals
      time-lower-bound-rational                  Lower bounds (rational)
      time-upper-bound-rational                  Upper bounds (rational)
      time-interval-rational                     Intervals (rational)
    Finite run sets:
      finite-run-sets                            Upper bounds
      finite-run-sets-rational                   Upper bounds (rational)
    Trace grades with banked delays:
      banked-traces-lower-bound                  Lower bounds
      banked-traces-upper-bound                  Upper bounds
      banked-traces-interval                     Intervals
      banked-traces-lower-bound-rational         Lower bounds (rational)
      banked-traces-upper-bound-rational         Upper bounds (rational)
      banked-traces-interval-rational            Intervals (rational)
    Regular trace languages:
      regular-trace-languages-symbolic           Upper bounds (symbolic)
        symbolic expressions over letter sets; inclusion by gap derivatives by
        minterms, depth-first
      regular-trace-languages-rational-symbolic  Upper bounds (rational, symbolic)
        symbolic expressions over letter and delay sets; inclusion by gap
        derivatives by minterms, depth-first
    Regex grades with banked delays:
      banked-regex-lower-bound-symbolic          Lower bounds (symbolic)
        symbolic expressions over letter sets; inclusion by gap derivatives with a
        closure reader, breadth-first
      banked-regex-upper-bound-symbolic          Upper bounds (symbolic)
        symbolic expressions over letter sets; inclusion by gap derivatives with a
        closure reader, breadth-first
      banked-regex-interval-symbolic             Intervals (symbolic)
        symbolic expressions over letter sets; inclusion by gap derivatives with a
        closure reader, breadth-first
      banked-regex-lower-bound-rational-symbolic Lower bounds (rational, symbolic)
        symbolic expressions over letter and delay sets; inclusion by gap
        derivatives with a closure reader, breadth-first
      banked-regex-upper-bound-rational-symbolic Upper bounds (rational, symbolic)
        symbolic expressions over letter and delay sets; inclusion by gap
        derivatives with a closure reader, breadth-first
      banked-regex-interval-rational-symbolic    Intervals (rational, symbolic)
        symbolic expressions over letter and delay sets; inclusion by gap
        derivatives with a closure reader, breadth-first
    Timed regex grades:
        expressions over time spans, idle waits and operation sets; inclusion by
        partial derivatives with a time span reader, breadth-first
      timed-regex-lower-bound                    Lower bounds
      timed-regex-upper-bound                    Upper bounds
      timed-regex-interval                       Intervals
      timed-regex-lower-bound-rational           Lower bounds (rational)
      timed-regex-upper-bound-rational           Upper bounds (rational)
      timed-regex-interval-rational              Intervals (rational)
    Finite timed regex grades:
        expressions over time spans, idle waits and operation sets; inclusion by
        partial derivatives with a time span reader, breadth-first
      timed-regex-finite-lower-bound             Lower bounds
      timed-regex-finite-upper-bound             Upper bounds
      timed-regex-finite-interval                Intervals
      timed-regex-finite-lower-bound-rational    Lower bounds (rational)
      timed-regex-finite-upper-bound-rational    Upper bounds (rational)
      timed-regex-finite-interval-rational       Intervals (rational)
    Grade lattices:
      lattice                                    Grade lattice
      time-lower-bound-lattice                   Lower bounds × lattice
                                                 (embargoes)
      time-upper-bound-lattice                   Upper bounds × lattice (expiring
                                                 capabilities)
      time-interval-lattice                      Intervals × lattice
    Time with an energy budget:
      time-upper-bound-energy                    Upper bounds × energy
    Semidirect products:
      flow-sensitive-levels                      Flow-sensitive levels
      watermarks                                 Watermark grades
      call-time-sets                             Call-time sets
    Mode grades:
      mode-switch-costs                          Mode-switch costs
      mode-times                                 Mode times
    Counts:
      at-most-counts                             At-most counts
      at-least-counts                            At-least counts
      at-least-counts-with-top                   At-least counts with a top
    Error bounds:
      error-bounds                               Error bounds
    Inter-arrival grades:
      inter-arrival                              Inter-arrival grades
  
  Further implementations of the regular grades, kept for benchmarking, are
  accepted by --grades with the suffixes -letter-automata, -symbolic-by-letters
  and -letter-derivatives in place of -symbolic, and -rational-automata in place
  of -rational-symbolic.

  $ ../tempore --help grade-systems
  Grade systems:
    --resource-grades NAME  Select the grade algebra of the grades of boxes and
                            box types (default: the algebra of --grades)
  
  The names accepted by --resource-grades, each with the grade algebras of
  --grades it forms a grade system with and the resource grade of an effect grade
  in that system:
    time-lower-bound
      with --grades time-interval: the lower end of an effect grade, [d, a]
        becoming [d, ∞)
      with --grades timed-regex-lower-bound or timed-regex-finite-lower-bound: the
        least duration of the runs of an effect grade, by the running times of its
        operations
      with --grades banked-traces-lower-bound: the least total running time of the
        traces of an effect grade
      with --grades time-lower-bound-lattice: the time component of an effect
        grade
    time-lower-bound-rational
      with --grades time-interval-rational: the lower end of an effect grade, [d,
        a] becoming [d, ∞)
      with --grades timed-regex-lower-bound-rational or
        timed-regex-finite-lower-bound-rational: the least duration of the runs of
        an effect grade, by the running times of its operations
      with --grades banked-traces-lower-bound-rational: the least total running
        time of the traces of an effect grade
    time-upper-bound
      with --grades time-interval: the upper end of an effect grade, [d, a]
        becoming [0, a]
      with --grades timed-regex-upper-bound or timed-regex-finite-upper-bound: the
        greatest duration of the runs of an effect grade, by the running times of
        its operations
      with --grades banked-traces-upper-bound: the greatest total running time of
        the traces of an effect grade
    time-interval
      with --grades timed-regex-interval or timed-regex-finite-interval: the least
        and the greatest duration of the runs of an effect grade, by the running
        times of its operations
      with --grades banked-traces-interval: the least and the greatest total
        running time of the traces of an effect grade
    at-most-counts
      with --grades finite-run-sets: for each operation, the greatest number of
        its calls in a run of an effect grade
    at-least-counts-with-top
      with --grades finite-run-sets: for each operation, the least number of its
        calls in a run of an effect grade, the top kept
    at-least-counts
      with --grades banked-traces-lower-bound: for each operation, the least
        number of its calls in a trace of an effect grade
    lattice
      with --grades time-lower-bound-lattice: the lattice component of an effect
        grade
    time-upper-bound-rational, time-interval-rational
      as above, with the -rational algebras of --grades

  $ ../tempore --help opentrons
  Opentrons backend:
    --emit-opentrons FILE  Typecheck the files and write them, compiled to
                           direct-style Python, to FILE, without running them; the
                           handlers the runs use must be tail-resumptive, and a
                           file name without a directory names a file in
                           _opentrons/protocols
    --emit-opentrons-abstract-machine FILE
                           Write the files as --emit-opentrons does, compiled to
                           effect trees run by an abstract machine in the written
                           file, which supports general handlers, in less readable
                           Python
    --bind FILE            With either emit option above, write an Opentrons
                           protocol whose operations are performed by the
                           functions of the Python binding file FILE
    --time-unit UNIT       Set the length of a unit of duration of the protocol
                           written with --bind: seconds, minutes, hours or a
                           positive number of seconds (default: seconds)
    --monitor POLICY       Set what a protocol written with --bind or a device
                           written with --device does when an operation's running
                           time is outside its bounds, or a step of a periodic
                           task takes its period or longer: abort, warn or off
                           (default: abort)
    --api-level LEVEL      Set the apiLevel of the protocol written with --bind
                           (default: 2.30)
    --robot ROBOT          Set the robot of the protocol written with --bind: flex
                           (default: flex)
    --simulate             Run the Opentrons simulator on the protocol written
                           with --bind, passing its run log through and exiting
                           with its exit code
    --simulator FILE       Use the executable FILE as the Opentrons simulator of
                           --simulate (default: opentrons_simulate on the PATH, or
                           else in _opentrons)
  
  Examples, from the root of the repository:
    Write the protocol of elisa.tpe to _opentrons/protocols/elisa.py and run it
    with the Opentrons simulator, installed by 'make opentrons-deps'; without
    --simulate, the protocol is only written:
      ./tempore --grades time-interval \
        --emit-opentrons elisa.py \
        --bind examples/opentrons/elisa_bindings.py \
        --time-unit minutes \
        --simulate \
        examples/opentrons/elisa.tpe
    Write lower_bound.tpe, which --emit-opentrons refuses since a handler resumes
    its continuation outside tail position, to _opentrons/protocols/lower_bound.py
    as a Python program run by the abstract machine:
      ./tempore --grades time-lower-bound \
        --emit-opentrons-abstract-machine lower_bound.py \
        examples/handlers/lower_bound.tpe
  
  See src/05-backends/opentrons/README.md.

  $ ../tempore --help arduino
  Arduino backend:
    --emit-arduino DIR       Typecheck the files and write them, compiled to C++,
                             to the directory DIR, without running them; a name
                             without a directory component names a directory in
                             _arduino/projects
    --device FILE            With --emit-arduino, write a PlatformIO project of
                             the device described by the manifest FILE, of the
                             definitions reached from its tasks
    --package NAME           Load the declarations of the operations of the
                             peripheral package NAME of the Arduino backend before
                             the files, so that the program may perform them, run
                             by their default implementations; repeatable; the
                             packages of a device written with --device are those
                             of its manifest
    --board NAME             With --package, type the program under the
                             running-time bounds of the operations of the packages
                             on the board NAME of the Arduino backend, where they
                             give them (default: the bounds of their
                             declarations); a device written with --device has the
                             board of its manifest
    --host-runs              With --emit-arduino, also compile the run commands,
                             and write a main program for the host that executes
                             them and prints their results as the interpreter does
    --host-simulate SECONDS  With --device, build the project for the host with
                             c++ and run its tasks for SECONDS seconds of
                             simulated time, printing the log of the device with
                             the events of its tasks
    --profile                Build the project written with --device with the
                             profile of the running times of its operations and
                             periodic tasks, logged every 5 seconds in place of
                             the trace under --host-simulate
    --monitor POLICY         Set what a protocol written with --bind or a device
                             written with --device does when an operation's
                             running time is outside its bounds, or a step of a
                             periodic task takes its period or longer: abort, warn
                             or off (default: abort)
    --build                  Build the project written with --device with
                             PlatformIO, passing its output through and exiting
                             with its exit code
    --upload                 Build the project written with --device with
                             PlatformIO and upload it to the board, passing its
                             output through and exiting with its exit code
    --port PORT              Upload through the serial port PORT under --upload
                             (default: the port PlatformIO detects), and read it
                             under --capture
    --capture SECONDS        After --upload, or without an upload with --device,
                             read the serial port of --port at the baud rate of
                             the board for SECONDS seconds, printing its lines,
                             and then, under --profile, the last complete profile
                             among them, if any
    --pio FILE               Use the executable FILE as the PlatformIO of --build
                             and --upload (default: pio on the PATH, or else in
                             _arduino/venv)
  
  The options --package and --board also apply to runs of the interpreter.
  
  Examples, from the root of the repository:
    Run starter.tpe with the interpreter, under the packages and the board of its
    device:
      ./tempore --grades timed-regex-interval-rational \
        --package m5-imu --package m5-display \
        --package m5-touch --package m5-speaker \
        --board m5stack-cores3 \
        examples/arduino/starter/starter.tpe
    Write the PlatformIO project of the device of starter.tpe to
    _arduino/projects/starter, and simulate it on the host for 50 seconds:
      ./tempore --grades timed-regex-interval-rational \
        --emit-arduino starter \
        --device examples/arduino/starter/starter.device.json \
        --host-simulate 50 \
        examples/arduino/starter/starter.tpe
  
  See src/05-backends/arduino/README.md.

The form --help=TOPIC gives the same text, and an argument after --help that
is an option or a .tpe file is not taken for a topic:

  $ ../tempore --help opentrons > separate
  $ ../tempore --help=opentrons | cmp - separate
  $ ../tempore --help > overview
  $ ../tempore --help ../examples/basics/nat.tpe | cmp - overview
  $ ../tempore --typecheck-only --help --debug | cmp - overview

The topic all gives the usage, the sections of --help with every topic in
between, and the examples of --help; it contains every line of every other
topic:

  $ ../tempore --help all > all
  $ for topic in grades grade-systems opentrons arduino; do
  >   ../tempore --help $topic
  > done | grep -vxF -f all | wc -l | tr -d ' '
  0
  $ head -n 3 all
  Usage: ../tempore [OPTION]... [FILE]...
  Load the standard library and the files FILE, typecheck them, and run their run
  commands, printing each result with its final resource state.
  $ grep -E '^[A-Z].*:$' all
  Running:
  Grade algebras:
  The names accepted by --grades, by family:
  Grade systems:
  Opentrons backend:
  Examples, from the root of the repository:
  Arduino backend:
  Examples, from the root of the repository:
  Help:
  Examples, from the root of the repository:

Every option the parser accepts is listed under --help all: each option name
quoted in the source of the command line that the parser does not report as
unknown is listed at the start of a line of the help.

  $ grep -o '"--[a-z-]*' ../src/07-user-interface/cli/cli.ml | tr -d '"' | sort -u > names
  $ for name in $(cat names); do
  >   ../tempore "$name" < /dev/null 2>&1 > /dev/null | grep -q "unknown option '$name'" || echo "$name"
  > done > accepted
  $ wc -l < accepted | tr -d ' '
  29
  $ for name in $(cat accepted); do
  >   grep -qE "^  $name( |$)" all || echo "not listed: $name"
  > done

An unknown topic is an error listing the topics, on the standard error with
exit code 2:

  $ ../tempore --help nonsense
  ../tempore: option '--help': 'nonsense' is not one of grades, grade-systems, opentrons, arduino, all.
  See '../tempore --help'.
  [2]
  $ ../tempore --help=nonsense 2> /dev/null
  [2]

A malformed command line prints the error and a reference to --help, and to
the topic of the offending option where it has one, with exit code 2:

  $ ../tempore --frobnicate ../examples/basics/nat.tpe
  ../tempore: unknown option '--frobnicate'.
  See '../tempore --help'.
  [2]
  $ ../tempore -help
  ../tempore: unknown option '-help'.
  See '../tempore --help'.
  [2]
  $ ../tempore --emit-opentrons
  ../tempore: option '--emit-opentrons' needs an argument.
  See '../tempore --help' and '../tempore --help opentrons'.
  [2]
  $ ../tempore --grades
  ../tempore: option '--grades' needs an argument.
  See '../tempore --help' and '../tempore --help grades'.
  [2]
  $ ../tempore --monitor sometimes ../examples/basics/nat.tpe
  ../tempore: option '--monitor': 'sometimes' is not one of abort, warn, off.
  See '../tempore --help', '../tempore --help opentrons' and
  '../tempore --help arduino'.
  [2]
  $ ../tempore --bind bindings.py ../examples/basics/nat.tpe
  ../tempore: option '--bind' requires '--emit-opentrons' or '--emit-opentrons-abstract-machine'.
  See '../tempore --help' and '../tempore --help opentrons'.
  [2]
  $ ../tempore --emit-opentrons p.py --emit-opentrons-abstract-machine q.py ../examples/basics/nat.tpe
  ../tempore: option '--emit-opentrons-abstract-machine' cannot be used with '--emit-opentrons'.
  See '../tempore --help' and '../tempore --help opentrons'.
  [2]
  $ ../tempore --emit-arduino d --emit-opentrons-abstract-machine q.py ../examples/basics/nat.tpe
  ../tempore: option '--emit-arduino' cannot be used with '--emit-opentrons-abstract-machine'.
  See '../tempore --help', '../tempore --help opentrons' and
  '../tempore --help arduino'.
  [2]
  $ ../tempore --emit-opentrons-abstract-machine q.py --timeline ../examples/basics/nat.tpe
  ../tempore: option '--timeline' cannot be used with '--emit-opentrons-abstract-machine'.
  See '../tempore --help' and '../tempore --help opentrons'.
  [2]
  $ ../tempore --emit-opentrons-abstract-machine q.py --simulate ../examples/basics/nat.tpe
  ../tempore: option '--simulate' requires '--bind'.
  See '../tempore --help' and '../tempore --help opentrons'.
  [2]
  $ ../tempore --emit-arduino d --emit-opentrons p.py ../examples/basics/nat.tpe
  ../tempore: option '--emit-arduino' cannot be used with '--emit-opentrons'.
  See '../tempore --help', '../tempore --help opentrons' and
  '../tempore --help arduino'.
  [2]

An unknown grade algebra keeps its error, listing the accepted names, and
exit code 1, with a reference to the topic grades:

  $ ../tempore --grades nonsense ../examples/basics/nat.tpe 2> error
  [1]
  $ cut -c 1-60 error
  Unknown grade algebra `nonsense`. Accepted: `time-lower-boun
  See '../tempore --help' and '../tempore --help grades'.

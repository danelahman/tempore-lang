# Runtime of the Python programs compiled from Tempore.
#
# Every global name of the runtime begins with `tempore_` or `_tempore_`, so
# that a binding file included in the same module keeps the other names; the
# compiled program names its definitions so that they avoid the names of the
# runtime, of Python and of the binding file.
#
# Values are represented as follows:
#   nat -> int, int -> tempore_Int, a subclass of int, float -> float,
#   string -> str, bool -> bool,
#   tuples -> tuple (the unit value is ()),
#   constructors -> tempore_con_Label(arg), an instance of the subclass of
#     tempore_Con that the compiled program declares for the label, arg
#     omitted for a constant constructor; lists are built by tempore_list and
#     tempore_cons,
#   functions -> Python functions,
#   handlers -> tempore_Handler(cases, ret), the cases by operation.
#
# The compiled program is direct-style Python: a computation is a sequence of
# statements that returns its value. Operations are tempore_Operation values,
# declared by the compiled program as tempore_op_Op; calling one performs the
# operation. The runtime `tempore_rt` holds the configuration of a run: the
# binding functions of operations, the clock, the time unit and the policy of
# the monitors of running-time bounds, and the state of the run: the stack of
# installed handlers and the default implementations of its operations.
# Durations are exact rationals, in units of the program, converted to
# seconds by the runtime's time unit.

import enum as tempore_enum
import math as tempore_math
import sys as tempore_sys
import time as tempore_time
from collections.abc import Callable as tempore_Callable
from fractions import Fraction as tempore_Fraction


class tempore_RuntimeError(Exception):
    """A run-time error of a Tempore program."""


class tempore_Stuck(Exception):
    """A computation that has no reduction: a match no case of which matches
    its subject."""


class tempore_UnhandledOperation(Exception):
    """A call of an operation that no handler, binding function or default
    implementation handles, default implementations being run if
    `defaults`."""

    def __init__(self, op, arg, defaults=True):
        if defaults:
            message = (
                "Operation `%s` has no handler, binding function or default "
                "implementation" % op
            )
        else:
            message = (
                "Operation `%s` has no handler or binding function, and "
                "default implementations are not run on the device" % op
            )
        super().__init__(message)
        self.op = op
        self.arg = arg


class tempore_BoundViolation(Exception):
    """A call of a binding function whose running time is outside the
    running-time bounds of its operation."""

    def __init__(self, op, elapsed, bounds):
        super().__init__(tempore_violation_message(op, elapsed, bounds))
        self.op = op
        self.elapsed = elapsed
        self.bounds = bounds


# Values.


def _tempore_identity(value):
    return value


class tempore_Handler:
    """A handler: its operation cases `cases`, a mapping from operations to
    functions from the argument of the operation to the value its
    continuation is resumed with, and its return case `ret`, a function, the
    identity unless given."""

    __slots__ = ("cases", "ret")

    def __init__(self, cases, ret=_tempore_identity):
        self.cases = cases
        self.ret = ret


class tempore_Con:
    """A value of a constructor, an instance of the subclass of its label:
    the class attributes `label` and `tag` are the name of the label and its
    rank in the order of labels of the compiler, and the attribute `arg` is
    the argument, None for a constant constructor."""

    __slots__ = ("arg",)

    def __init__(self, arg=None):
        self.arg = arg


def tempore_constructor(label, tag):
    """The subclass of tempore_Con of the label `label` of tag `tag`. The list
    constructors are the labels "[]" and "::"."""
    attributes = {"__slots__": (), "label": label, "tag": tag}
    return type(label, (tempore_Con,), attributes)


def tempore_cons(head, tail):
    """The list of the element `head` followed by the list `tail`."""
    return tempore_con_cons((head, tail))


def tempore_list(*elements):
    """The list of the elements `elements`, in order."""
    result = tempore_con_nil()
    for element in reversed(elements):
        result = tempore_con_cons((element, result))
    return result


# Operations, each with the bounds of its running time, those it declares or
# else those its grade implies.


class tempore_Bounds:
    """The bounds [lo, hi] of the running time of an operation, in units of
    the program, each end closed or open; hi is None for no upper bound."""

    __slots__ = ("lo", "lo_closed", "hi", "hi_closed")

    def __init__(self, lo, lo_closed, hi, hi_closed):
        self.lo = lo
        self.lo_closed = lo_closed
        self.hi = hi
        self.hi_closed = hi_closed

    def scaled(self, unit):
        """The bounds with their ends multiplied by `unit`."""
        hi = None if self.hi is None else self.hi * unit
        return tempore_Bounds(
            self.lo * unit, self.lo_closed, hi, self.hi_closed
        )

    def contains(self, x):
        above = self.lo <= x if self.lo_closed else self.lo < x
        if self.hi is None:
            return above
        below = x <= self.hi if self.hi_closed else x < self.hi
        return above and below

    def __str__(self):
        if self.hi is None:
            return "%s%s, ∞)" % (
                "[" if self.lo_closed else "(",
                tempore_format_quantity(self.lo),
            )
        return "%s%s, %s%s" % (
            "[" if self.lo_closed else "(",
            tempore_format_quantity(self.lo),
            tempore_format_quantity(self.hi),
            "]" if self.hi_closed else ")",
        )


class tempore_Operation:
    """An operation of the program: its name and the bounds of its running
    time, a tempore_Bounds, or None if they do not constrain it. It prints as
    its name, and calling it on an argument, the unit value unless given,
    performs it by the runtime `tempore_rt`."""

    __slots__ = ("name", "bounds")

    def __init__(self, name, bounds=None):
        self.name = name
        self.bounds = bounds

    def __str__(self):
        return self.name

    def __call__(self, arg=()):
        return tempore_rt.perform(self, arg)


def tempore_format_quantity(x):
    """The number `x`: an exact rational as an integer, a finite decimal or a
    fraction n/d, a float as %g prints it with 12 significant digits."""
    if isinstance(x, float):
        return "%.12g" % x
    x = tempore_Fraction(x)
    if x.denominator == 1:
        return str(x.numerator)
    d = x.denominator
    while d % 2 == 0:
        d //= 2
    while d % 5 == 0:
        d //= 5
    if d != 1:
        return "%d/%d" % (x.numerator, x.denominator)
    digits = 0
    scaled = x
    while scaled.denominator != 1:
        scaled *= 10
        digits += 1
    sign = "-" if scaled < 0 else ""
    text = str(abs(scaled.numerator)).rjust(digits + 1, "0")
    return sign + text[:-digits] + "." + text[-digits:]


def tempore_violation_message(op, elapsed, bounds):
    return "Operation `%s` took %s s, outside its running-time bounds %s s" % (
        op,
        tempore_format_quantity(elapsed),
        bounds,
    )


# Clocks, in seconds.

# A number of seconds: an integer, a float, a pair (n, d) of integers, read as
# n/d, or a Fraction.
tempore_Seconds = int | float | tuple[int, int] | tempore_Fraction


def tempore_exact(x: tempore_Seconds) -> tempore_Fraction:
    """The number `x` as an exact rational: a pair (n, d) as n/d, a float as
    the binary fraction it represents exactly, so that 0.1 is not 1/10 but
    3602879701896397/36028797018963968."""
    if isinstance(x, tuple):
        return tempore_Fraction(x[0], x[1])
    return tempore_Fraction(x)


class tempore_VirtualClock:
    """A clock that advances only by the delays of the program and by the
    durations binding functions declare. Its time is an exact rational."""

    def __init__(self):
        self.time = tempore_Fraction(0)

    def now(self):
        return self.time

    def advance(self, seconds):
        self.time += tempore_exact(seconds)


class tempore_RealClock:
    """The monotonic clock of the host, measured from its creation; delays and
    declared durations do not advance it, as the time they take passes."""

    def __init__(self):
        self.origin = tempore_time.monotonic()

    def now(self):
        return tempore_time.monotonic() - self.origin

    def advance(self, seconds):
        pass


# The runtime: the configuration of runs, the monitors of binding calls, and
# the performance of operations.


class tempore_Event:
    """A monitored call of a binding function: the clock's time at its start,
    the operation, its running time and the bounds, in seconds."""

    __slots__ = ("start", "op", "elapsed", "bounds")

    def __init__(self, start, op, elapsed, bounds):
        self.start = start
        self.op = op
        self.elapsed = elapsed
        self.bounds = bounds

    def within(self):
        return self.bounds.contains(self.elapsed)

    def __str__(self):
        text = (
            "At %s s: operation `%s` took %s s, %s its running-time bounds "
            "%s s"
        )
        return text % (
            tempore_format_quantity(self.start),
            self.op,
            tempore_format_quantity(self.elapsed),
            "within" if self.within() else "outside",
            self.bounds,
        )


class tempore_Wait:
    """A delay outside every default implementation: the clock's time at its
    start and its length, in seconds."""

    __slots__ = ("start", "duration")

    def __init__(self, start, duration):
        self.start = start
        self.duration = duration

    def __str__(self):
        return "At %s s: delay of %s s" % (
            tempore_format_quantity(self.start),
            tempore_format_quantity(self.duration),
        )


class tempore_Monitor(tempore_enum.Enum):
    """The policy of the monitors of running-time bounds."""

    ABORT = "abort"
    WARN = "warn"
    OFF = "off"


def _tempore_warn_to_stderr(message):
    tempore_sys.stderr.write("Warning: %s\n" % message)


class tempore_Runtime:
    """The configuration of the runs of a program.

    binding: the binding functions, a mapping from operations to functions
      f(ctx, arg) returning the result of the operation;
    ctx: the context passed to the binding functions;
    clock: the clock, tempore_VirtualClock() unless given;
    time_unit: the length of one unit of duration of the program in seconds;
    monitor: what a call of a binding function outside the running-time
      bounds of its operation does, a tempore_Monitor: ABORT raises
      tempore_BoundViolation, WARN records it and reports it by `report`, OFF
      neither checks nor records calls;
    on_delay: a function called with the length in seconds of each delay,
      which waits that long, or None;
    on_event: a function called with each monitored call as it completes,
      before its violation is acted on, or None;
    on_wait: a function called with each delay outside every default
      implementation, as a tempore_Wait, before it waits, or None;
    report: the function that reports a warning, given its message.

    The timeline lists the monitored calls in order, and violations those
    outside their bounds that did not abort.

    The state of a run: `handlers`, the installed handlers from the
    innermost, as nested pairs (handler, outside) ending in None; `defaults`,
    the default implementations of the operations, by operation, or None if
    default implementations are not run; and `running`, the number of default
    implementations that have not returned."""

    def __init__(self):
        self.configure()

    def configure(
        self,
        binding: dict[tempore_Operation, tempore_Callable] | None = None,
        ctx: object = None,
        clock: object = None,
        time_unit: tempore_Seconds = 1,
        monitor: tempore_Monitor = tempore_Monitor.ABORT,
        on_delay: tempore_Callable[[float], object] | None = None,
        on_event: tempore_Callable[[tempore_Event], object] | None = None,
        on_wait: tempore_Callable[[tempore_Wait], object] | None = None,
        report: tempore_Callable[[str], object] = _tempore_warn_to_stderr,
    ) -> None:
        if not isinstance(monitor, tempore_Monitor):
            raise ValueError("unknown monitor policy " + repr(monitor))
        self.binding = dict(binding or {})
        self.ctx = ctx
        self.clock = tempore_VirtualClock() if clock is None else clock
        self.time_unit = tempore_exact(time_unit)
        self.monitor = monitor
        self.on_delay = on_delay
        self.on_event = on_event
        self.on_wait = on_wait
        self.report = report
        self.timeline = []
        self.violations = []
        self.start(None)

    def start(self, defaults):
        """Starts a run whose operations have the default implementations
        `defaults`, by operation, or none if None."""
        self.handlers = None
        self.defaults = defaults
        self.running = 0

    def seconds(self, duration):
        """The length in seconds of the duration `duration` of the program."""
        return tempore_exact(duration) * self.time_unit

    def now(self):
        return self.clock.now()

    def delay(self, duration, nested=False):
        """Delays for `duration` units of the program, inside a default
        implementation if `nested`."""
        seconds = self.seconds(duration)
        if not nested and self.on_wait is not None:
            self.on_wait(tempore_Wait(self.clock.now(), seconds))
        if self.on_delay is not None:
            self.on_delay(float(seconds))
        self.clock.advance(seconds)

    def elapse(self, seconds: tempore_Seconds) -> None:
        """Declares that `seconds` seconds pass, as a binding function does for
        the nominal duration of the action it performs."""
        self.clock.advance(seconds)

    def call(self, op, function, arg):
        """The result of the binding function `function` of the operation
        `op` on `arg`, monitored if `op` declares running-time bounds."""
        bounds = op.bounds
        if bounds is None or self.monitor is tempore_Monitor.OFF:
            return function(self.ctx, arg)
        start = self.clock.now()
        value = function(self.ctx, arg)
        elapsed = self.clock.now() - start
        event = tempore_Event(
            start, op, elapsed, bounds.scaled(self.time_unit)
        )
        self.timeline.append(event)
        if self.on_event is not None:
            self.on_event(event)
        if not event.within():
            if self.monitor is tempore_Monitor.ABORT:
                raise tempore_BoundViolation(op, event.elapsed, event.bounds)
            self.violations.append(event)
            self.report(
                tempore_violation_message(op, event.elapsed, event.bounds)
            )
        return value

    def perform(self, op, arg):
        """The result of the operation `op` on `arg`. Handlers are deep: the
        innermost installed handler that has a case for `op` handles it, its
        case running with the handlers outside it installed, and its result is
        the result of the operation. An operation that no installed handler
        has a case for calls its binding function, or else runs its default
        implementation with no handler installed, or else raises
        tempore_UnhandledOperation."""
        stack = self.handlers
        while stack is not None:
            handler, outside = stack
            case = handler.cases.get(op)
            if case is not None:
                inside = self.handlers
                self.handlers = outside
                try:
                    return case(arg)
                finally:
                    self.handlers = inside
            stack = outside
        function = self.binding.get(op)
        if function is not None:
            return self.call(op, function, arg)
        default = None if self.defaults is None else self.defaults.get(op)
        if default is None:
            raise tempore_UnhandledOperation(op, arg, self.defaults is not None)
        inside = self.handlers
        self.handlers = None
        self.running += 1
        try:
            return default(arg)
        finally:
            self.running -= 1
            self.handlers = inside


tempore_rt = tempore_Runtime()


class tempore_handling:
    """Installs the handler `handler` innermost for the duration of a with
    block."""

    __slots__ = ("handler", "outside")

    def __init__(self, handler):
        self.handler = handler

    def __enter__(self):
        self.outside = tempore_rt.handlers
        tempore_rt.handlers = (self.handler, self.outside)

    def __exit__(self, kind, value, traceback):
        tempore_rt.handlers = self.outside
        return False


def tempore_delay(duration):
    """Delays for `duration` units of the program, an integer or a Fraction,
    by the runtime `tempore_rt`."""
    tempore_rt.delay(duration, tempore_rt.running > 0)
    return ()


def tempore_match_failure():
    raise tempore_Stuck("A match has no case for its subject")


# Comparison: the structural order of values, constants compared as OCaml
# compares them (floats by Float.compare, strings by code point, which is
# their byte order in well-formed UTF-8).


def _tempore_float_compare(x, y):
    if x < y:
        return -1
    if x > y:
        return 1
    if x == y:
        return 0
    x_nan = x != x
    y_nan = y != y
    if x_nan and y_nan:
        return 0
    return -1 if x_nan else 1


def tempore_compare(a, b):
    """-1, 0 or 1 as a is less than, equal to or greater than b, two values
    of one type. Tuples are ordered lexicographically, constructors by tag and
    then by argument."""
    pending = [(a, b)]
    while pending:
        x, y = pending.pop()
        if x is y:
            continue
        cls = x.__class__
        if cls is bool or cls is int or cls is tempore_Int or cls is str:
            if x != y:
                return -1 if x < y else 1
        elif cls is float:
            c = _tempore_float_compare(x, y)
            if c != 0:
                return c
        elif cls is tuple:
            for i in range(len(x) - 1, -1, -1):
                pending.append((x[i], y[i]))
        elif isinstance(x, tempore_Con):
            if x.tag != y.tag:
                return -1 if x.tag < y.tag else 1
            if x.arg is None or y.arg is None:
                c = (x.arg is not None) - (y.arg is not None)
                if c != 0:
                    return c
            else:
                pending.append((x.arg, y.arg))
        else:
            raise tempore_RuntimeError(
                "Incomparable expression `%s`" % tempore_to_string(x)
            )
    return 0


def tempore_eq(a, b):
    return tempore_compare(a, b) == 0


def tempore_ne(a, b):
    return tempore_compare(a, b) != 0


def tempore_lt(a, b):
    return tempore_compare(a, b) < 0


def tempore_gt(a, b):
    return tempore_compare(a, b) > 0


def tempore_le(a, b):
    return tempore_compare(a, b) <= 0


def tempore_ge(a, b):
    return tempore_compare(a, b) >= 0


# Arithmetic on natural numbers, subtraction truncated at zero.


def tempore_nat_div(a, b):
    if b == 0:
        raise tempore_RuntimeError("Division by zero")
    return a // b


def tempore_nat_mod(a, b):
    if b == 0:
        raise tempore_RuntimeError("Modulo by zero")
    return a % b


# Arithmetic on floats, with the IEEE 754 results of C where Python raises.


def tempore_float_div(x, y):
    if y != 0.0:
        return x / y
    if x != x or x == 0.0:
        return tempore_math.nan
    sign = tempore_math.copysign(1.0, y)
    return tempore_math.copysign(tempore_math.inf, x) * sign


def _tempore_is_odd_integer(y):
    return (
        tempore_math.isfinite(y)
        and y == tempore_math.floor(y)
        and tempore_math.fmod(y, 2.0) != 0.0
    )


def tempore_float_pow(x, y):
    try:
        return tempore_math.pow(x, y)
    except OverflowError:
        negative = x < 0.0 and _tempore_is_odd_integer(y)
        return -tempore_math.inf if negative else tempore_math.inf
    except ValueError:
        if x == 0.0:
            negative = (
                tempore_math.copysign(1.0, x) < 0.0
                and _tempore_is_odd_integer(y)
            )
            return -tempore_math.inf if negative else tempore_math.inf
        return tempore_math.nan


def tempore_float_sqrt(x):
    return tempore_math.nan if x < 0.0 else tempore_math.sqrt(x)


# Conversions between natural numbers and floats: a natural number to the
# nearest float, infinity beyond the range of floats; a float to the natural
# number truncated toward zero, zero for a negative float and for NaN, and a
# run-time error for infinity.


def tempore_float_of_nat(n):
    try:
        return float(n)
    except OverflowError:
        return tempore_math.inf


def tempore_nat_of_float(x):
    if not x > 0.0:
        return 0
    if x == tempore_math.inf:
        raise tempore_RuntimeError(
            "Conversion of infinity to a natural number"
        )
    return int(x)


# Arithmetic on integers, unbounded, as values of the subclass tempore_Int of
# int, which the printer marks with the suffix i. Division and modulo truncate
# toward zero, as in C: the remainder has the sign of the dividend.


class tempore_Int(int):
    __slots__ = ()


def _tempore_int_quotient(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q


def tempore_int_div(a, b):
    if b == 0:
        raise tempore_RuntimeError("Division by zero")
    return tempore_Int(_tempore_int_quotient(a, b))


def tempore_int_mod(a, b):
    if b == 0:
        raise tempore_RuntimeError("Modulo by zero")
    return tempore_Int(a - b * _tempore_int_quotient(a, b))


# Conversions of integers: a natural number to the same integer; an integer to
# the same natural number, zero for a negative integer; an integer to the
# nearest float, infinity beyond the range of floats; a float to the integer
# truncated toward zero, zero for NaN, and a run-time error for infinity.


def tempore_float_of_int(n):
    try:
        return float(n)
    except OverflowError:
        return tempore_math.inf if n > 0 else -tempore_math.inf


def tempore_int_of_float(x):
    if x != x:
        return tempore_Int(0)
    if x == tempore_math.inf or x == -tempore_math.inf:
        raise tempore_RuntimeError("Conversion of infinity to an integer")
    return tempore_Int(int(x))


# The primitives as functions of one argument, the pair of the operands of a
# binary primitive, for the programs that use a primitive other than by
# applying it to a pair.

tempore_prim_compare_eq = lambda v: tempore_eq(v[0], v[1])
tempore_prim_compare_lt = lambda v: tempore_lt(v[0], v[1])
tempore_prim_compare_gt = lambda v: tempore_gt(v[0], v[1])
tempore_prim_compare_le = lambda v: tempore_le(v[0], v[1])
tempore_prim_compare_ge = lambda v: tempore_ge(v[0], v[1])
tempore_prim_compare_ne = lambda v: tempore_ne(v[0], v[1])
tempore_prim_nat_add = lambda v: v[0] + v[1]
tempore_prim_nat_mul = lambda v: v[0] * v[1]
tempore_prim_nat_sub = lambda v: max(0, v[0] - v[1])
tempore_prim_nat_div = lambda v: tempore_nat_div(v[0], v[1])
tempore_prim_nat_mod = lambda v: tempore_nat_mod(v[0], v[1])
tempore_prim_float_add = lambda v: v[0] + v[1]
tempore_prim_float_mul = lambda v: v[0] * v[1]
tempore_prim_float_sub = lambda v: v[0] - v[1]
tempore_prim_float_div = lambda v: tempore_float_div(v[0], v[1])
tempore_prim_float_pow = lambda v: tempore_float_pow(v[0], v[1])
tempore_prim_float_neg = lambda x: -x
tempore_prim_float_of_nat = tempore_float_of_nat
tempore_prim_nat_of_float = tempore_nat_of_float
tempore_prim_float_sqrt = tempore_float_sqrt
tempore_prim_float_atan = lambda x: tempore_math.atan(x)
tempore_prim_float_atan2 = lambda v: tempore_math.atan2(v[0], v[1])
tempore_prim_int_add = lambda v: tempore_Int(v[0] + v[1])
tempore_prim_int_mul = lambda v: tempore_Int(v[0] * v[1])
tempore_prim_int_sub = lambda v: tempore_Int(v[0] - v[1])
tempore_prim_int_div = lambda v: tempore_int_div(v[0], v[1])
tempore_prim_int_mod = lambda v: tempore_int_mod(v[0], v[1])
tempore_prim_int_neg = lambda n: tempore_Int(-n)
tempore_prim_int_of_nat = lambda n: tempore_Int(n)
tempore_prim_nat_of_int = lambda n: max(0, int(n))
tempore_prim_float_of_int = tempore_float_of_int
tempore_prim_int_of_float = tempore_int_of_float
tempore_prim_to_string = lambda v: tempore_to_string(v)


# The pretty-printing engine of OCaml's Format module (Oppen, Prettyprinting,
# 1980), restricted to text, break hints and boxes, with Format's default
# margin 78 and maximal indentation 68. Widths count Unicode scalar values.

(
    _tempore_HBOX,
    _tempore_VBOX,
    _tempore_HVBOX,
    _tempore_HOVBOX,
    _tempore_BOX,
    _tempore_FITS,
) = range(6)
_tempore_PP_INFINITY = 1000000010
_tempore_TEXT, _tempore_BREAK, _tempore_BEGIN, _tempore_END = range(4)


class _tempore_Token:
    __slots__ = ("size", "kind", "data", "length")

    def __init__(self, size, kind, data, length):
        self.size = size
        self.kind = kind
        self.data = data
        self.length = length


class _tempore_Formatter:
    def __init__(self, margin=78, min_space_left=10):
        self.margin = margin
        self.max_indent = margin - min_space_left
        self.out = []
        self.queue = []
        self.head = 0
        self.format_stack = []
        self.space_left = margin
        self.current_indent = 0
        self.is_new_line = True
        self.left_total = 1
        self.right_total = 1
        self.depth = 0
        self._reset_scan_stack()
        self.open_box(0, _tempore_HOVBOX)

    def _reset_scan_stack(self):
        self.scan_stack = [(-1, _tempore_Token(-1, _tempore_TEXT, "", 0))]

    # Output.

    def _break_new_line(self, offset, width):
        self.out.append("\n")
        self.is_new_line = True
        indent = min(self.max_indent, self.margin - width + offset)
        self.current_indent = indent
        self.space_left = self.margin - indent
        self.out.append(" " * indent)

    def _break_same_line(self, width):
        self.space_left -= width
        self.out.append(" " * width)

    def _force_break_line(self):
        if not self.format_stack:
            self.out.append("\n")
            return
        box_type, width = self.format_stack[-1]
        fits = box_type in (_tempore_FITS, _tempore_HBOX)
        if width > self.space_left and not fits:
            self._break_new_line(0, width)

    def _format_token(self, size, token):
        kind = token.kind
        if kind == _tempore_TEXT:
            self.space_left -= size
            self.out.append(token.data)
            self.is_new_line = False
        elif kind == _tempore_BEGIN:
            offset, box_type = token.data
            if self.margin - self.space_left > self.max_indent:
                self._force_break_line()
            width = self.space_left - offset
            if box_type != _tempore_VBOX and size <= self.space_left:
                box_type = _tempore_FITS
            self.format_stack.append((box_type, width))
        elif kind == _tempore_END:
            if self.format_stack:
                self.format_stack.pop()
        else:
            fits, offset = token.data
            if not self.format_stack:
                return
            box_type, width = self.format_stack[-1]
            if box_type == _tempore_HOVBOX:
                if size > self.space_left:
                    self._break_new_line(offset, width)
                else:
                    self._break_same_line(fits)
            elif box_type == _tempore_BOX:
                if self.is_new_line:
                    self._break_same_line(fits)
                elif size > self.space_left:
                    self._break_new_line(offset, width)
                elif self.current_indent > self.margin - width + offset:
                    self._break_new_line(offset, width)
                else:
                    self._break_same_line(fits)
            elif box_type in (_tempore_HVBOX, _tempore_VBOX):
                self._break_new_line(offset, width)
            else:
                self._break_same_line(fits)

    def _advance_left(self):
        queue = self.queue
        while self.head < len(queue):
            token = queue[self.head]
            pending = self.right_total - self.left_total
            if token.size < 0 and pending < self.space_left:
                return
            self.head += 1
            size = token.size if token.size >= 0 else _tempore_PP_INFINITY
            self._format_token(size, token)
            self.left_total += token.length
        del queue[:]
        self.head = 0

    # The scanning stack: the sizes of boxes and break hints.

    def _enqueue(self, token):
        self.right_total += token.length
        self.queue.append(token)

    def _set_size(self, break_hint):
        left_total, token = self.scan_stack[-1]
        if left_total < self.left_total:
            self._reset_scan_stack()
            return
        if token.kind == _tempore_BREAK:
            if break_hint:
                token.size = self.right_total + token.size
                self.scan_stack.pop()
        elif token.kind == _tempore_BEGIN:
            if not break_hint:
                token.size = self.right_total + token.size
                self.scan_stack.pop()

    def _scan_push(self, break_hint, token):
        if break_hint:
            self.queue.append(token)
            self._set_size(True)
            self.right_total += token.length
        else:
            self._enqueue(token)
        self.scan_stack.append((self.right_total, token))

    # The interface: text, boxes and break hints.

    def text(self, s):
        size = len(s)
        self._enqueue(_tempore_Token(size, _tempore_TEXT, s, size))
        self._advance_left()

    def open_box(self, indent, box_type):
        self.depth += 1
        token = _tempore_Token(
            -self.right_total, _tempore_BEGIN, (indent, box_type), 0
        )
        self._scan_push(False, token)

    def close_box(self):
        if self.depth > 1:
            self._enqueue(_tempore_Token(0, _tempore_END, None, 0))
            self._set_size(True)
            self._set_size(False)
            self.depth -= 1

    def cut(self):
        self.brk(0, 0)

    def brk(self, fits, offset):
        token = _tempore_Token(
            -self.right_total, _tempore_BREAK, (fits, offset), fits
        )
        self._scan_push(True, token)

    def flush(self, newline):
        """The text formatted so far, followed by a newline if `newline`."""
        while self.depth > 1:
            self.close_box()
        self.right_total = _tempore_PP_INFINITY
        self._advance_left()
        if newline:
            self.out.append("\n")
        return "".join(self.out)


# Printing of values, as the interpreter prints value expressions: the levels
# of precedence of constructor applications parenthesised as there, and
# functions and handlers, whose source is not kept, as <fun> and <handler>.


def _tempore_escaped(s):
    parts = ['"']
    for byte in s.encode("utf-8", "surrogateescape"):
        if byte == 0x22:
            parts.append('\\"')
        elif byte == 0x5C:
            parts.append("\\\\")
        elif byte == 0x0A:
            parts.append("\\n")
        elif byte == 0x09:
            parts.append("\\t")
        elif byte == 0x0D:
            parts.append("\\r")
        elif byte == 0x08:
            parts.append("\\b")
        elif 0x20 <= byte <= 0x7E:
            parts.append(chr(byte))
        else:
            parts.append("\\%03d" % byte)
    parts.append('"')
    return "".join(parts)


def tempore_float_to_string(x):
    """The float `x` as OCaml's %F prints it."""
    if x != x:
        return "nan"
    if tempore_math.isinf(x):
        return "infinity" if x > 0 else "neg_infinity"
    s = "%.12g" % x
    if "." in s or "e" in s or "E" in s:
        return s
    return s + "."


_tempore_MAX_LEVEL = tempore_sys.maxsize
(
    _tempore_PRINT_VALUE,
    _tempore_PRINT_TEXT,
    _tempore_PRINT_OPEN,
    _tempore_PRINT_CLOSE,
    _tempore_PRINT_CUT,
) = range(5)


def _tempore_print_value(fmt, value, max_level):
    work = [(_tempore_PRINT_VALUE, value, max_level)]
    while work:
        item = work.pop()
        kind = item[0]
        if kind == _tempore_PRINT_VALUE:
            _, v, level = item
            cls = v.__class__
            if cls is bool:
                fmt.text("true" if v else "false")
            elif cls is int:
                fmt.text(str(v))
            elif cls is tempore_Int:
                fmt.text("%di" % v)
            elif cls is float:
                fmt.text(tempore_float_to_string(v))
            elif cls is str:
                fmt.text(_tempore_escaped(v))
            elif cls is tuple:
                if not v:
                    fmt.text("()")
                    continue
                items = [(_tempore_PRINT_TEXT, "("), (_tempore_PRINT_OPEN,)]
                for i, component in enumerate(v):
                    if i > 0:
                        items.append((_tempore_PRINT_TEXT, ", "))
                        items.append((_tempore_PRINT_CUT,))
                    items.append(
                        (_tempore_PRINT_VALUE, component, _tempore_MAX_LEVEL)
                    )
                items.append((_tempore_PRINT_CLOSE,))
                items.append((_tempore_PRINT_TEXT, ")"))
                work.extend(reversed(items))
            elif isinstance(v, tempore_Con):
                if v.arg is None:
                    fmt.text(v.label)
                    continue
                pair = v.arg.__class__ is tuple and len(v.arg) == 2
                if v.label == "::" and pair:
                    items = [
                        (_tempore_PRINT_VALUE, v.arg[0], 0),
                        (_tempore_PRINT_TEXT, "::"),
                        (_tempore_PRINT_VALUE, v.arg[1], 1),
                    ]
                else:
                    items = [
                        (_tempore_PRINT_TEXT, v.label + " "),
                        (_tempore_PRINT_VALUE, v.arg, 0),
                    ]
                if level < 1:
                    items = (
                        [(_tempore_PRINT_TEXT, "(")]
                        + items
                        + [(_tempore_PRINT_TEXT, ")")]
                    )
                work.extend(reversed(items))
            elif cls is tempore_Handler:
                fmt.text("<handler>")
            elif callable(v):
                fmt.text("<fun>")
            else:
                raise TypeError("not a value: " + repr(v))
        elif kind == _tempore_PRINT_TEXT:
            fmt.text(item[1])
        elif kind == _tempore_PRINT_OPEN:
            fmt.open_box(0, _tempore_HOVBOX)
        elif kind == _tempore_PRINT_CLOSE:
            fmt.close_box()
        else:
            fmt.cut()


def tempore_to_string(value):
    """The value as the primitive to_string prints it."""
    fmt = _tempore_Formatter()
    _tempore_print_value(fmt, value, _tempore_MAX_LEVEL)
    return fmt.flush(False)


def tempore_returned(value):
    """The line `return v` the command-line interpreter prints for a run that
    returns the value `v`, with its newline."""
    fmt = _tempore_Formatter()
    fmt.text("return ")
    _tempore_print_value(fmt, value, 0)
    return fmt.flush(True)


def tempore_unhandled(op, arg):
    """The lines the command-line interpreter prints for a run that ends at
    the unhandled call of `op` on `arg`, with the continuation, whose source
    is not kept, as <continuation>."""
    fmt = _tempore_Formatter()
    fmt.text("perform %s " % op)
    _tempore_print_value(fmt, arg, 0)
    fmt.text(" (<continuation>)")
    return fmt.flush(True)


# The run commands of a program.


class tempore_Run:
    """A run command: the function that executes its computation and returns
    its value, and the default implementations declared above it, by
    operation."""

    __slots__ = ("comp", "defaults")

    def __init__(self, comp, defaults):
        self.comp = comp
        self.defaults = defaults


def tempore_execute_run(run: tempore_Run, defaults: bool = True) -> object:
    """The value of the run command `run`, executed by the runtime
    `tempore_rt`, with the default implementations declared above it if
    `defaults`, and else with none. A recursion deeper than the Python
    interpreter allows is a run-time error."""
    tempore_rt.start(run.defaults if defaults else None)
    try:
        return run.comp()
    except RecursionError:
        raise tempore_RuntimeError(
            "Recursion deeper than the Python interpreter allows"
        ) from None
    finally:
        tempore_rt.start(None)


# The exit code of a program whose run has failed, as that of the
# command-line interpreter.
tempore_RUN_FAILURE = 3


def tempore_run_plain(runs: tuple[tempore_Run, ...], **configuration) -> None:
    """Executes the run commands `runs` in order with the runtime `tempore_rt`
    configured by `configuration`, by default on a virtual clock that delays do
    not wait for, and reports each as the command-line interpreter reports it,
    without the final state of its resources. A run that ends at an unhandled
    operation call is reported as such and the next one follows; a stuck run
    ends the execution; a run-time error or a violation of running-time bounds
    is reported on the standard error and ends the execution. The program
    ends with the exit code tempore_RUN_FAILURE if a run has failed in one of
    these ways."""
    tempore_rt.configure(**configuration)
    failed = False
    for number, run in enumerate(runs, 1):
        try:
            value = tempore_execute_run(run)
        except tempore_UnhandledOperation as call:
            tempore_sys.stdout.write(
                "=== Run %d (unhandled operation) ===\n" % number
            )
            tempore_sys.stdout.write(tempore_unhandled(call.op, call.arg))
            tempore_sys.stdout.write("\n")
            failed = True
            continue
        except tempore_Stuck:
            tempore_sys.stdout.flush()
            tempore_sys.exit(tempore_RUN_FAILURE)
        except tempore_RuntimeError as error:
            tempore_sys.stdout.flush()
            tempore_sys.stderr.write("Run-time error: %s\n" % error)
            tempore_sys.exit(tempore_RUN_FAILURE)
        except tempore_BoundViolation as violation:
            tempore_sys.stdout.flush()
            tempore_sys.stderr.write("Monitor error: %s\n" % violation)
            tempore_sys.exit(tempore_RUN_FAILURE)
        tempore_sys.stdout.write("=== Run %d ===\n" % number)
        tempore_sys.stdout.write(tempore_returned(value))
        tempore_sys.stdout.write("\n")
    if failed:
        tempore_sys.stdout.flush()
        tempore_sys.exit(tempore_RUN_FAILURE)


def tempore_elapse(seconds: tempore_Seconds) -> None:
    """Declares that `seconds` seconds pass on the clock of the runtime, as a
    binding function does for the nominal duration of the action it
    performs; on the real clock, which measures the time that passes, it has
    no effect. A float counts as the binary fraction it represents exactly,
    and a pair (n, d) of integers as n/d."""
    tempore_rt.elapse(seconds)


def tempore_run_protocol(
    protocol: object,
    runs: tuple[tempore_Run, ...],
    setup: tempore_Callable[[object], object],
    binding: dict[tempore_Operation, tempore_Callable],
    time_unit: tempore_Seconds = 1,
    monitor: tempore_Monitor = tempore_Monitor.ABORT,
) -> None:
    """Executes the run commands `runs` in order as the Opentrons protocol
    `protocol`, the binding functions `binding`, by operation, given the
    context `setup(protocol)` returns; default implementations are not run,
    so that an operation call that neither a handler nor a binding function
    handles ends the protocol with an error. In simulation the clock is
    virtual, and on the robot it is the monotonic clock of the host. A delay
    calls `protocol.delay`, and a warning of a monitor `protocol.comment`.
    Each run is announced by a comment, each monitored call is commented as
    it completes, each delay before it waits, and the value of the run is
    commented at its end; an error of
    a run, a violation of running-time bounds under the policy ABORT
    included, ends the protocol with that error, after the comment of the
    call that violated them."""
    ctx = setup(protocol)
    if protocol.is_simulating():
        clock = tempore_VirtualClock()
    else:
        clock = tempore_RealClock()
    tempore_rt.configure(
        binding=binding,
        ctx=ctx,
        clock=clock,
        time_unit=time_unit,
        monitor=monitor,
        on_delay=lambda seconds: protocol.delay(seconds=seconds),
        on_event=lambda event: protocol.comment(
            "Tempore timeline: %s" % event
        ),
        on_wait=lambda wait: protocol.comment("Tempore timeline: %s" % wait),
        report=lambda message: protocol.comment(
            "Tempore warning: " + message
        ),
    )
    for number, run in enumerate(runs, 1):
        protocol.comment("Tempore run %d" % number)
        value = tempore_execute_run(run, defaults=False)
        protocol.comment(
            "Tempore run %d returns %s" % (number, tempore_to_string(value))
        )

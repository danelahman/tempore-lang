The compiled program is direct-style Python, which the following programs
show, without the declarations of their constructors.

  $ compiled () {
  >   ../../tempore --grades "$1" --emit-opentrons readable.py "$2" > /dev/null &&
  >   sed -n '/^# The compiled program\.$/,$p' _opentrons/protocols/readable.py |
  >   grep -v '^tempore_con_'
  > }

A function of several parameters is a Python function of them wherever each
of its applications is to all of them, a partial application being a lambda.
The functions of the standard library that apply a primitive are operators of
Python, a list literal is a call of tempore_list, a match is a chain of tests
of the constructor, and a self tail call is an iteration of a loop:

  $ cat > functions.tpe <<'TPE'
  > let add3 x y z = x + y + z
  > 
  > let rec count n acc =
  >   match n with
  >   | 0 -> acc
  >   | m + 1 -> count m (acc + 1)
  > 
  > let rec size xs =
  >   match xs with
  >   | [] -> 0
  >   | _ :: rest -> 1 + size rest
  > 
  > run
  >   let partial = add3 1 2 in
  >   (partial 10, count 3 0, size [1; 2; 3])
  > TPE
  $ compiled time-lower-bound functions.tpe
  # The compiled program.
  
  
  def add3(x, y, z):
      return x + y + z
  
  def count(n, acc):
      while True:
          if n == 0:
              return acc
          else:
              m = n - 1
              n, acc = m, acc + 1
  
  def size(xs):
      if type(xs) is tempore_con_nil:
          return 0
      else:
          _, rest = xs.arg
          return 1 + size(rest)
  
  def run_1():
      partial = lambda z: add3(1, 2, z)
      return (partial(10), count(3, 0), size(tempore_list(1, 2, 3)))
  
  tempore_RUNS = (
      tempore_Run(run_1, {}),
  )
  
  
  if __name__ == "__main__":
      tempore_run_plain(tempore_RUNS)

A handler is an object of the runtime that maps each operation to the function
of its case, from the argument to the value its continuation is resumed with,
and a handle is a with block that installs it. An operation is called as a
function, boxes and unboxes are erased, and a delay is a call of
tempore_delay:

  $ cat > effects.tpe <<'TPE'
  > operation Fill : nat ~> nat ! [1, 2]
  > operation Mix : unit ~> unit ! [1, 1]
  > 
  > default Fill n = delay 1; n
  > default Mix () = delay 1
  > 
  > let mixing =
  >   handler
  >   | x -> (x, "mixed")
  >   | Fill n k -> perform Mix (); continue k with n + 1
  > 
  > let prepare volume =
  >   let filled = box [3/2, 3/2] (perform Fill volume) in
  >   delay 3/2;
  >   unbox filled as f in
  >   f
  > 
  > run handle prepare 50 with mixing
  > TPE
  $ compiled time-interval-rational effects.tpe
  # The compiled program.
  
  tempore_op_Fill = tempore_Operation("Fill", tempore_Bounds(tempore_Fraction(1, 1), True, tempore_Fraction(2, 1), True))
  tempore_op_Mix = tempore_Operation("Mix", tempore_Bounds(tempore_Fraction(1, 1), True, tempore_Fraction(1, 1), True))
  
  def default_Fill(n):
      tempore_delay(1)
      return n
  
  def default_Mix(_):
      tempore_delay(1)
      return ()
  
  def mixing_Fill(n):
      tempore_op_Mix()
      return n + 1
  
  def mixing_return(x):
      return (x, "mixed")
  
  mixing = tempore_Handler({
      tempore_op_Fill: mixing_Fill,
  }, mixing_return)
  
  def prepare(volume):
      filled = tempore_op_Fill(volume)
      tempore_delay(tempore_Fraction(3, 2))
      return filled
  
  def run_1():
      with tempore_handling(mixing):
          result = prepare(50)
      return mixing.ret(result)
  
  tempore_RUNS = (
      tempore_Run(run_1, {
          tempore_op_Fill: default_Fill,
          tempore_op_Mix: default_Mix,
      }),
  )
  
  
  if __name__ == "__main__":
      tempore_run_plain(tempore_RUNS)

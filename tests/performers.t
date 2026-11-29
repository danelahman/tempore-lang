What performs the operations that a run may perform outside every handler: a
handler of the run's code, a default implementation declared above the run,
or nothing. Under --debug the interpreter lists them for each run, as
information only.

  $ cat > performers.tpe <<'TPE'
  > operation Heat : unit ~> unit ! 1
  > operation Cool : unit ~> unit ! 1
  > operation Probe : unit ~> nat ! 1
  > 
  > default Heat () = delay 1; perform Cool ()
  > default Cool () = delay 1
  > 
  > let probe = handler | x -> x | Probe () k -> delay 1; continue k with 7
  > 
  > run perform Heat ()
  > run handle perform Probe () with probe
  > run handle (perform Cool (); perform Probe ()) with probe
  > run 2
  > TPE
  $ ../tempore --no-stdlib --debug performers.tpe
  === Top-level definitions ===
  probe :
    ∀ α ε₀. α ! ε₀ ⇛ α ! 0
  
  === Performers of the operations of the runs ===
  Run 1:
    Cool: performed by its default implementation
    Heat: performed by its default implementation
  Run 2:
    Probe: performed by a handler of the run's code only, the run failing at a call outside every such handler
  Run 3:
    Cool: performed by its default implementation
    Probe: performed by a handler of the run's code only, the run failing at a call outside every such handler
  Run 4:
    no operations
  
  === Run 1 ===
  return ()
  State: [
    1,
    1
  ]
  
  === Run 2 ===
  return 7
  State: [
    { resource_1 ↦ <fun> ! 1 },
    1
  ]
  
  === Run 3 ===
  return 7
  State: [
    1,
    { resource_1 ↦ <fun> ! 1 },
    1
  ]
  
  === Run 4 ===
  return 2
  State: []
  

An operation that nothing performs is listed as one at which the run stops,
and the run is executed until it stops there, as every other run is:

  $ cat > stops.tpe <<'TPE'
  > operation Heat : unit ~> unit ! 1
  > operation Cool : unit ~> unit ! 1
  > operation Lost : unit ~> unit ! 1
  > 
  > let lose () = perform Lost ()
  > 
  > run perform Heat ()
  > default Heat () = delay 1; perform Cool ()
  > run lose (); perform Heat ()
  > default Cool () = delay 1
  > run perform Heat ()
  > TPE
  $ ../tempore --no-stdlib --debug stops.tpe
  === Top-level definitions ===
  lose :
    unit → unit ! 1
  
  === Performers of the operations of the runs ===
  Run 1:
    Heat: no handler or default implementation, the run stopping at a call of it outside every handler
  Run 2:
    Cool: no handler or default implementation, the run stopping at a call of it outside every handler
    Heat: performed by its default implementation
    Lost: no handler or default implementation, the run stopping at a call of it outside every handler
  Run 3:
    Cool: performed by its default implementation
    Heat: performed by its default implementation
  
  === Run 1 (unhandled operation) ===
  perform Heat () (op_var. return op_var)
  
  === Run 2 (unhandled operation) ===
  perform Lost () (op_var.
    (return op_var;
     perform Heat () (op_var. return op_var)))
  
  === Run 3 ===
  return ()
  State: [
    1,
    1
  ]
  
  [3]

(* Compiles a program with the backend of Python effect trees run by an
   abstract machine, which the command line does not offer:

     machine_emit.exe GRADES SOURCE OUTPUT

   typechecks SOURCE, with the standard library, under the identity grade
   system of the grade algebra GRADES, and writes the plain Python program of
   the backend to OUTPUT. A rejected program is reported on the standard
   error with exit code 1. *)

let () =
  match Sys.argv with
  | [| _; grades; source; output |] ->
      let lattice = TestPrograms.lattice_of_file source in
      let (module GS : Grades.GradeSystem.S) =
        TestPrograms.grade_system ?lattice grades
      in
      let module B = CliInterpreter.Make (GS) in
      let module L = Loader.Loader (B) in
      let program =
        try L.load_program ~use_stdlib:true [ L.parse_file source ]
        with Utils.Error.Error d ->
          Utils.Diagnostic.print d Format.err_formatter;
          exit 1
      in
      if program.diagnostics <> [] then begin
        List.iter
          (fun d -> Utils.Diagnostic.print d Format.err_formatter)
          program.diagnostics;
        exit 1
      end;
      Out_channel.with_open_text output (fun oc ->
          output_string oc
            (OpentronsMachine.MachineEmit.plain_program
               ~operations:program.operations program.commands))
  | _ ->
      prerr_endline "Usage: machine_emit.exe GRADES SOURCE OUTPUT";
      exit 2

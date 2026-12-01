(** The compilation to effect trees run by an abstract machine as a compilation
    of the Opentrons backend. *)

val compiler : OpentronsBackend.OpentronsCompiler.t
(** The compilation of {!MachineEmit} and {!MachineProtocol}, which supports
    general handlers. The options of a protocol are those of the direct-style
    compilation, with the same meaning. *)

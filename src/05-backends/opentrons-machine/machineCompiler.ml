module Direct = OpentronsBackend.OpentronsProtocol

let options (o : Direct.options) =
  {
    MachineProtocol.robot =
      (match o.robot with Direct.Flex -> MachineProtocol.Flex);
    api_level = o.api_level;
    time_unit = o.time_unit;
    monitor = o.monitor;
    name = o.name;
    source = o.source;
  }

let compiler =
  {
    OpentronsBackend.OpentronsCompiler.plain_program = MachineEmit.plain_program;
    protocol = (fun o -> MachineProtocol.protocol (options o));
    performers = MachineProtocol.performers;
  }

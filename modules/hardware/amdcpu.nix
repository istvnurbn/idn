{
  den.aspects.amdcpu = {
    nixos = {
      lib,
      config,
      ...
    }: {
      hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

      boot = {
        kernelModules = ["kvm-amd"];
      };
    };
  };
}

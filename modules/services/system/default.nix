{ config, ... }: {
  services = {
    gvfs.enable = true;
    udisks2.enable = true;
    devmon.enable = true;
    # thermald is Intel-only; it exits with "Unsupported cpu model" on AMD
    thermald.enable = config.hardware.cpu.intel.updateMicrocode;
  };
  services.hardware.bolt = {
    enable = true;
  };
}

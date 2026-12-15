_: {
  # Intel i7-10875H specific optimizations
  hardware.cpu.intel.updateMicrocode = true;

  # Intel-specific power management
  services.thermald.enable = true;
}

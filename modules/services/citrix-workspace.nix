{ config, lib, pkgs, ... }:

let
  inherit (lib) mkOption mkIf mkEnableOption mkDefault types optional;
  cfg = config.services.citrix-workspace;
in
{
  options.services.citrix-workspace = {
    enable = mkEnableOption "Citrix Workspace";

    package = mkOption {
      type = types.package;
      default = pkgs.citrix-workspace;
      description = "Citrix Workspace package to use";
    };

    acceptLicense = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Accept the Citrix Workspace End User License Agreement.

        WARNING: By setting this to true, you accept the Citrix EULA.
        You must manually download the tarball from Citrix if required.
      '';
    };
  };

  config = mkIf cfg.enable {
    nixpkgs.config.allowUnfree = true;

    # The requireFile tarball joins the system closure: GC keeps it, and deploy-via-p620 copies it to razer (#3744).
    system.extraDependencies = [ cfg.package.src ];

    # Environment configuration
    environment = {
      # Install Citrix Workspace and required dependencies
      systemPackages = with pkgs; [
        cfg.package

        # Required system libraries per Citrix documentation (no gtk2: the client links gtk3, and gtk2 is now marked
        # broken ahead of its removal; allowBroken used to hide it)
        gtk3
        libva
        json_c # JSON-C library for configuration parsing
        curl # Required for cloud authentication (7.68+ with OpenSSL)

        # Audio codecs (Speex and Vorbis)
        speex
        libvorbis

        # Multimedia support (GStreamer for multimedia redirection)
        gst_all_1.gstreamer
        gst_all_1.gst-plugins-base
        gst_all_1.gst-plugins-good
        gst_all_1.gst-plugins-bad
        gst_all_1.gst-plugins-ugly
      ];

      # Required for Citrix ICA client
      etc = {
        "ica_section_userexperience".text = ''
          [WFClient]
          Version=2
        '';
      };

      # Required libraries for Citrix Workspace
      variables = {
        ICAROOT = "${cfg.package}/opt/Citrix/ICAClient";
      };
    };

    # System services
    services = {
      # Enable required system services
      dbus.enable = true;
      udisks2.enable = true;

      # Desktop integration
      xserver.desktopManager.xterm.enable = mkDefault true;
    };

    # USB support (udev is enabled by default in NixOS)
    services.udev.enable = true;

    # Hardware support
    hardware = {
      # OpenGL/Video acceleration (required for HDX)
      graphics.enable = true;
    };

    # Add Citrix certificates if needed
    security.pki.certificateFiles = mkIf cfg.acceptLicense [
      # Add custom Citrix certificates here if required
    ];

    # Desktop integration
    xdg.mime.enable = true;

    # Warnings and assertions
    warnings = optional (!cfg.acceptLicense) ''
      Citrix Workspace requires accepting the EULA.
      Set services.citrix-workspace.acceptLicense = true after reviewing the license.
    '';

    assertions = [
      {
        assertion = cfg.enable -> config.services.xserver.enable;
        message = "Citrix Workspace requires a desktop environment (X11)";
      }
      {
        assertion = cfg.enable -> cfg.acceptLicense;
        message = ''
          Citrix Workspace requires EULA acceptance.
          Set services.citrix-workspace.acceptLicense = true after reviewing:
          https://www.citrix.com/downloads/workspace-app/linux/workspace-app-for-linux-latest.html
        '';
      }
    ];
  };

  meta.maintainers = with lib.maintainers; [ ];
}

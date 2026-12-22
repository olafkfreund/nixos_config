{ pkgs, ... }: {
  environment.systemPackages = with pkgs.gst_all_1; [
    # GStreamer full plugin set — explicit system-level install so
    # gst-inspect-1.0 / gst-launch-1.0 and ad-hoc media tooling find
    # codecs reliably (GNOME pulls these in transitively but only
    # exposes them inside app wrappers, not on the system GST_PLUGIN_PATH).
    # Tracks nixpkgs-unstable's current GStreamer 1.26.x stable.
    #
    # NOTE: `gstreamer` itself has `meta.outputsToInstall = ["bin"]` —
    # the default add gives ONLY the gst-* CLI tools, NOT the core
    # plugins (coreelements: fakesink, identity, queue, tee, …). We must
    # explicitly add `gstreamer.out` to get libgstcoreelements.so onto
    # GST_PLUGIN_SYSTEM_PATH_1_0. Without it, anything using `fakesink`
    # (e.g. YetAnotherRadio's playbin3 video-sink stub) fails with
    # "GStreamer plugin missing".
    gstreamer
    gstreamer.out
    gst-plugins-base
    gst-plugins-good
    gst-plugins-bad
    gst-plugins-ugly
    gst-libav
    # gst-plugin-pipewire is NOT in gst_all_1 — the PipeWire GStreamer
    # plugin ships inside the pipewire package itself (libgstpipewire.so
    # under pipewire's lib output). The active services.pipewire wires it.
    # gst-vaapi removed in GStreamer 1.28 — VAAPI HW accel now lives in the
    # `va` plugin inside gst-plugins-bad (already listed above).
    gst-plugins-rs
  ];
}

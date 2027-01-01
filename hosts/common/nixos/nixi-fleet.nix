# Nixi fleet board (#168): the hosts that report to it, and the token they share.
# `nixiFleet` is the one list: it drives services.nixi-status (allowedCallers =
# the other companion hosts), the home-manager companion peers (every other
# host) and the shared token. A member decrypts the token: companion hosts read
# it as the user, p510 (no companion) only as root.
#
# Nixi visits (#4026): the companion hosts, p620 and razer, also ask each other's
# Nixi. services.nixi-visit is the door for that, on the tailnet address only,
# with a key that only this pair can decrypt. Its service runs as a fixed user,
# not DynamicUser: its group owns the folder the door shares with the desktop's
# Nixi, so it has to exist before the service starts. p510 sets nothing here.
#
# The same two may also ask for the four commands in `commands` (#4048), with a second key. `allow` runs at once, also
# on a locked screen; `ask` waits for a click on the machine that does it.
{ config
, inputs
, ...
}:
let
  fleet = import ../fleet.nix;
  nixiFleet = [
    {
      name = "p620";
      address = fleet.p620.tailnet;
      companion = true;
    }
    {
      name = "p510";
      address = fleet.p510.tailnet;
      companion = false;
    }
    {
      name = "razer";
      address = fleet.razer.tailnet;
      companion = true;
    }
  ];
  me = builtins.filter (h: h.name == config.networking.hostName) nixiFleet;
  others = h: builtins.filter (o: o.name != h.name) nixiFleet;
  visitors = h: builtins.filter (o: h.companion && o.companion) (others h);
  commands = {
    lock = "allow";
    pause = "allow";
    restart-nixi = "ask";
    suspend = "ask";
  };
in
{
  imports = [
    inputs.nixi-companion.nixosModules.status
    inputs.nixi-companion.nixosModules.visit
  ];

  age.secrets = builtins.listToAttrs (
    map
      (h: {
        name = "nixi-status-token";
        value = {
          file = ../../../secrets/nixi-status-token.age;
          owner = if h.companion then "olafkfreund" else "root";
          mode = "0400";
        };
      })
      me
    ++ builtins.concatMap
      (_: map
        (name: {
          inherit name;
          value = {
            file = ../../../secrets + "/${name}.age";
            owner = "olafkfreund";
            mode = "0400";
          };
        }) [ "nixi-visit-p620-razer" "nixi-command-p620-razer" ])
      (builtins.filter (h: h.companion) me)
  );

  services.nixi-status = builtins.foldl'
    (_: h: {
      enable = true;
      inherit (h) address;
      allowedCallers = map (o: o.address) (builtins.filter (o: o.companion) (others h));
      tokenFile = config.age.secrets.nixi-status-token.path;
    })
    { }
    me;

  services.nixi-visit = builtins.foldl'
    (_: h: {
      enable = true;
      inherit (h) address;
      user = "olafkfreund";
      callers = map
        (o: {
          inherit (o) name address;
          keyFile = config.age.secrets.nixi-visit-p620-razer.path;
          commandKeyFile = config.age.secrets.nixi-command-p620-razer.path;
          inherit commands;
        })
        (visitors h);
    })
    { }
    (builtins.filter (h: h.companion) me);

  home-manager.users.olafkfreund.services.nixi.companion = builtins.foldl'
    (
      _: h:
        if h.companion then
          {
            peers = map
              (o: { inherit (o) name address; }
                // (if o.companion then {
                visitKeyFile = config.age.secrets.nixi-visit-p620-razer.path;
                commandKeyFile = config.age.secrets.nixi-command-p620-razer.path;
              } else { }))
              (others h);
            peerTokenFile = config.age.secrets.nixi-status-token.path;
            settings.visits_on = true;
          }
        else
          { }
    )
    { }
    me;
}

# Wakapi: local, WakaTime-compatible editor time tracking (#3425).
# Loopback only; the editor clients are in home/development/wakatime.nix.
{ config
, lib
, ...
}:
let
  cfg = config.features.wakapi;
in
{
  options.features.wakapi = {
    enable = lib.mkEnableOption "Wakapi editor time tracking (loopback only)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 3456;
      description = "Loopback port Wakapi listens on.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Holds WAKAPI_PASSWORD_SALT.
    age.secrets.wakapi-salt = {
      file = ../../secrets/wakapi-salt.age;
      mode = "0400";
      owner = "root";
    };

    services.wakapi = {
      enable = true;
      environmentFiles = [ config.age.secrets.wakapi-salt.path ];
      settings = {
        # settings.db reaches Wakapi's config; database.dialect only orders the PostgreSQL units.
        db.dialect = "sqlite3";
        server = {
          listen_ipv4 = "127.0.0.1";
          listen_ipv6 = "-";
          inherit (cfg) port;
          public_url = "http://127.0.0.1:${toString cfg.port}";
        };
        security.allow_signup = true; # off again once the owner has an account
        app.leaderboard_enabled = false;
      };
    };

    # Upstream sets "full" at normal priority, so mkDefault would lose.
    systemd.services.wakapi.serviceConfig.ProtectSystem = lib.mkForce "strict";
  };
}

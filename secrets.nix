# This file defines which keys can decrypt which secrets
# Run: agenix -e <secret-name>.age
let
  # User public keys
  olafkfreund = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILeccj+vW/qyKepgXK0oXZfVFMf1kwmqj4uBHmjU2fz8 olafkfreund";

  # Host public keys, kept in hosts/common/fleet-ssh-host-keys.nix
  inherit (import ./hosts/common/fleet-ssh-host-keys.nix) p620 razer p510;

  # Key groups
  allUsers = [ olafkfreund ];
  allHosts = [ p620 razer p510 ];
  workstations = [ p620 razer ];
in
{
  # User passwords
  "secrets/user-password-olafkfreund.age".publicKeys = allUsers ++ allHosts;

  # Syncthing GUI password (#3677), plaintext, for services.syncthing.guiPasswordFile. Every host runs Syncthing.
  "secrets/syncthing-gui.age".publicKeys = allUsers ++ allHosts;

  # API Keys - Available on all hosts for development/AI tools
  "secrets/api-openai.age".publicKeys = allUsers ++ allHosts;
  "secrets/api-gemini.age".publicKeys = allUsers ++ allHosts;
  "secrets/api-anthropic.age".publicKeys = allUsers ++ allHosts;
  # ElevenLabs, for omarchy-voice's cloud TTS. The local Piper voice is the
  # fallback, so losing this key costs voice quality rather than voice.
  "secrets/api-elevenlabs.age".publicKeys = allUsers ++ allHosts;
  "secrets/api-groq.age".publicKeys = allUsers ++ allHosts;
  # daily.dev API token (#1862). Consumed at runtime from /run/agenix only.
  "secrets/api-daily-dev.age".publicKeys = allUsers ++ allHosts;
  # Ollama cloud-models API key (Ollama Turbo / hosted models). Exposed to the
  # ollama systemd daemon on hosts that opt in via
  # `features.ollama-server.cloudApiKeyFile`, and to interactive shells as
  # OLLAMA_API_KEY via load-api-keys. Edit: agenix -e secrets/api-ollama.age
  "secrets/api-ollama.age".publicKeys = allUsers ++ allHosts;
  # Deepgram speech-to-text API key, for nixarchy-meetingai (deepgram-stt) on any
  # host. Read at runtime from /run/agenix/api-deepgram; not exported to shells.
  # Edit: agenix -e secrets/api-deepgram.age
  "secrets/api-deepgram.age".publicKeys = allUsers ++ allHosts;
  "secrets/api-github-token.age".publicKeys = allUsers ++ allHosts;
  # The agent user's pre-enrolled bus identity (#3677): MATRIX_USER_ID and MATRIX_ACCESS_TOKEN lines, minted by the
  # owner with scripts/agent-bus-enrol.sh.
  "secrets/agent-bus.age".publicKeys = allUsers ++ [ p620 ];
  # Cachix auth token (JWT). Decrypted to /run/agenix/cachix-auth-token on
  # every host and exported as CACHIX_AUTH_TOKEN via load-api-keys, so
  # `cachix push` works from any shell without a per-host `cachix authtoken`.
  "secrets/cachix-auth-token.age".publicKeys = allUsers ++ allHosts;
  # Factory GitOps PAT. Distinct from api-github-token above ON PURPOSE: that
  # slot is the general GitHub credential every host reads, and swapping it
  # would silently change what those hosts authenticate with. This one is the
  # token the Factory repo stores as the GITOPS_PAT Actions secret, which
  # cli-freshness.yml uses to open the agent-CLI bump PRs in AIFactory,
  # PFactory and TFactory (Factory#693 -- that gate had never once passed
  # before this token existed). Kept here so a host rebuild does not lose it.
  # Edit: agenix -e secrets/factory-gitops-pat.age
  "secrets/factory-gitops-pat.age".publicKeys = allUsers ++ allHosts;
  # Synechron GitHub API token (PAT). All hosts; exported as
  # SYNECHRON_GITHUB_API_TOKEN via load-api-keys. Edit: agenix -e secrets/synechron-github-api.age
  "secrets/synechron-github-api.age".publicKeys = allUsers ++ allHosts;
  # Synechron AWS long-lived IAM key for the `synechron-terraform-cli` user
  # (account 796973489124, AdministratorAccess) used for migration/Terraform
  # provisioning. Contents: an AWS credentials-file block under [synechron-tf].
  # Consume via AWS_SHARED_CREDENTIALS_FILE=/run/agenix/aws-synechron-terraform.
  # ROTATE/DELETE when migration provisioning is done. Edit:
  #   agenix -e secrets/aws-synechron-terraform.age
  "secrets/aws-synechron-terraform.age".publicKeys = allUsers ++ allHosts;
  # gogcli refresh-token export (gog auth tokens export). Decrypted to
  # /run/agenix/gogcli-token, imported into gog's file keyring on every host.
  "secrets/gogcli-token.age".publicKeys = allUsers ++ allHosts;
  # Password for gog's file keyring backend (headless-friendly). Without it
  # the non-interactive token import fails ("no TTY for password prompt").
  "secrets/gogcli-keyring-password.age".publicKeys = allUsers ++ allHosts;
  # gog OAuth client credentials (client_id/secret JSON). Dropped into
  # GOG_HOME/credentials.json so gog can mint access tokens from the refresh
  # token on every host.
  "secrets/gogcli-credentials.json.age".publicKeys = allUsers ++ allHosts;
  "secrets/obsidian-api-key.age".publicKeys = allUsers ++ workstations;
  "secrets/api-linkedin-cookie.age".publicKeys = allUsers ++ workstations;
  # Brave Search key for the reference-engine demo (scripts/demo.sh reads /run/agenix/api-brave-search).
  "secrets/api-brave-search.age".publicKeys = allUsers ++ workstations;
  # ServiceNow demo instance (calitiiltddemo3) for Siphon's ServiceNow
  # integration tests (siphon #73-#76). An env file, not wired to any service:
  #   SERVICENOW_INSTANCE_URL
  #   SERVICENOW_CLIENT_ID / _SECRET   the "Siphon" OAuth app (client credentials)
  #   SERVICENOW_INTEGRATION_USER      the user that app acts as
  #   SERVICENOW_WEBHOOK_KEY / _SECRET the Business Rule key (bare) / Siphon's whsec_ form
  #   SERVICENOW_USERNAME / _PASSWORD  admin login, for instance setup only
  #   SERVICENOW_MCP_CLIENT_ID / _SECRET / _URL  the "Siphon MCP" app (auth code) for the official MCP server
  #   SERVICENOW_APP_ID / _SECRET, SNOW_TOKEN, SNOW_TOOLID  from the sarc .envrc
  # Read with: age -d -i ~/.ssh/id_ed25519 secrets/servicenow-calitti-env.age
  "secrets/servicenow-calitti-env.age".publicKeys = allUsers ++ workstations;

  # System secrets
  "secrets/wifi-password.age".publicKeys = allUsers ++ workstations;
  "secrets/tailscale-auth-key.age".publicKeys = allUsers ++ allHosts;

  # GNOME Remote Desktop RDP password. Plaintext, applied to grdctl at
  # user login via the systemd-user oneshot in
  # modules/desktop/gnome-remote-desktop.nix. Single shared password
  # across hosts — each host has its own libsecret keyring entry, but
  # the source-of-truth here means we don't hand-type per host.
  "secrets/grd-rdp-password.age".publicKeys = allUsers ++ allHosts;

  # LiteLLM router master key (p620 only — self-hosted Anthropic-compat
  # proxy for Ollama coding models). Plaintext rotation: see docs/plans/2026-05-22-ollama-p620-litellm-design.md §5.
  "secrets/litellm-master-key.age".publicKeys = allUsers ++ [ p620 ];

  # Wakapi password salt (p620 only, #3425): WAKAPI_PASSWORD_SALT=<random>.
  "secrets/wakapi-salt.age".publicKeys = allUsers ++ [ p620 ];

  # Wakapi API key for the WakaTime clients and the Nexus dashboard (all hosts).
  "secrets/wakapi-api-key.age".publicKeys = allUsers ++ allHosts;

  # Per-host virtual bearer keys for the LiteLLM router. Same plaintext as
  # the master, encrypted to each client host so the apiKeyHelper script
  # on that host can read it. (Phase 3 of the Ollama+LiteLLM design.)
  "secrets/api-router-p620.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/api-router-razer.age".publicKeys = allUsers ++ [ razer ];

  # Nix store signing keys, so an untrusted user's remote builds and copies are accepted (#2758).
  "secrets/nix-signing-key-p620.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/nix-signing-key-razer.age".publicKeys = allUsers ++ [ razer ];

  # HuggingFace read token for the meeting-transcribe pipeline (p620 only —
  # only the processor needs it; whisperX uses it to download the
  # pyannote/speaker-diarization-3.1 weights on first run). Setup:
  #   1. Create account at https://huggingface.co/join
  #   2. Accept terms at https://huggingface.co/pyannote/speaker-diarization-3.1
  #      AND https://huggingface.co/pyannote/segmentation-3.0
  #   3. Generate read token at https://huggingface.co/settings/tokens
  #   4. ./scripts/manage-secrets.sh create api-huggingface  (paste token)
  "secrets/api-huggingface.age".publicKeys = allUsers ++ [ p620 ];

  # Plex auth token for the Plex MCP server (features.plex-mcp on p510).
  # Contains ONLY the X-Plex-Token value. Set the real token with:
  #   agenix -e secrets/plex-token.age
  "secrets/plex-token.age".publicKeys = allUsers ++ [ p510 ];

  # Backstage developer portal (features.backstage on p510 — epic #731).
  # Each file holds a single value, no leading/trailing whitespace.
  # Rotation procedure: docs/backstage.md "Secret rotation" section.
  "secrets/backstage-postgres-password.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-github-token.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-github-oauth-client-id.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-github-oauth-client-secret.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-gitlab-token.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-mcp-token.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/backstage-github-webhook-secret.age".publicKeys = allUsers ++ [ p510 ];

  # SABnzbd confidential settings (ConfigObj INI) merged via
  # services.sabnzbd.secretFiles on p510 — holds the Easynews news-server
  # username/password. Edit with: agenix -e secrets/sabnzbd-secrets.age
  "secrets/sabnzbd-secrets.age".publicKeys = allUsers ++ [ p510 ];

  # arr-suite-mcp environment file (EnvironmentFile) on p510 — *arr API keys
  # (SONARR/RADARR/PROWLARR/OVERSEERR_API_KEY) for the MCP daemon. Refresh with:
  #   agenix -e secrets/arr-suite-mcp-env.age
  "secrets/arr-suite-mcp-env.age".publicKeys = allUsers ++ [ p510 ];

  # audiobook-mcp environment file (EnvironmentFile) on p510 — backend API
  # keys for the audiobook MCP server: PROWLARR_API_KEY, SABNZBD_API_KEY and
  # (optional) ABS_API_KEY for Audiobookshelf library lookups. Edit with:
  #   agenix -e secrets/audiobook-mcp-env.age
  "secrets/audiobook-mcp-env.age".publicKeys = allUsers ++ [ p510 ];

  # Matrix homeserver registration token (continuwuity). Gates account creation:
  # continuwuity has no HTTP admin API, so a token is the only scriptable way to
  # provision agent accounts.
  #
  # On every host, not just p510: each Claude Code session registers its own
  # identity on first use, so the workstations need it too. A registration token
  # can only create accounts -- it cannot impersonate an existing one, which is
  # why this rather than an appservice token is the credential that gets spread.
  #   agenix -e secrets/matrix-registration-token.age
  "secrets/matrix-registration-token.age".publicKeys = allUsers ++ allHosts;
  # Matrix access token for @agent-p510, which created the rooms and is the
  # server admin. Kept because losing it would lose room administration -- and
  # since #1687 it is load-bearing rather than merely archived: `#agents` is
  # invite-only, so a freshly registered session invites itself with this
  # token before joining. Every host that registers identities therefore needs
  # it, which is why this is allHosts and no longer p510 alone.
  #
  # This token IS the boundary. An outside agent is given the registration
  # token (public, by design, so #nixarchy-agents is self-serve) and never
  # this one -- which is exactly why it cannot reach #agents.
  #   agenix -e secrets/agent-bus-matrix-token.age
  "secrets/agent-bus-matrix-token.age".publicKeys = allUsers ++ allHosts;

  # Nixi's fleet status token (nixi-nixarchy#168): the companion on p620 and
  # razer sends it to nixi-status on every fleet host. Read-only status only.
  #   head -c 32 /dev/urandom | base64 | agenix -e secrets/nixi-status-token.age
  "secrets/nixi-status-token.age".publicKeys = allUsers ++ allHosts;

  # The key p620's and razer's Nixi visit each other with (#4026). One per pair, so p510 can't read it.
  #   head -c 32 /dev/urandom | base64 | agenix -e secrets/nixi-visit-p620-razer.age
  "secrets/nixi-visit-p620-razer.age".publicKeys = allUsers ++ workstations;

  # A second key for the same pair, for the four commands in nixi-fleet.nix (nixoarchy-snowflake#298).
  # The key above can only ask questions. Made in the same way.
  "secrets/nixi-command-p620-razer.age".publicKeys = allUsers ++ workstations;

  # ntfy-sh environment file (EnvironmentFile) on p510 — push notification
  # server. Contains: NTFY_AUTH_DEFAULT_ACCESS (deny-all for public instance).
  # Add admin user post-deploy with: ssh p510 -- sudo ntfy user add --role=admin <user>
  # Edit with:
  #   agenix -e secrets/ntfy-env.age
  "secrets/ntfy-env.age".publicKeys = allUsers ++ [ p510 ];

  # media-bot environment file (EnvironmentFile) on p510 — household
  # Telegram bot. Contains: TELEGRAM_BOT_TOKEN, OLLAMA_BASE_URL,
  # OLLAMA_MODEL, plus *arr API keys and PLEX_TOKEN (duplicated from
  # arr-suite-mcp-env + plex-token for single-EnvironmentFile simplicity;
  # rotate in both places). Edit with:
  #   agenix -e secrets/media-bot-env.age
  "secrets/media-bot-env.age".publicKeys = allUsers ++ [ p510 ];

  # media-bot user whitelist (YAML) on p510 — maps Telegram user IDs to
  # display names and Plex usernames. Reloadable at runtime via
  # `systemctl reload media-bot` (SIGHUP). Edit with:
  #   agenix -e secrets/media-bot-users.age
  "secrets/media-bot-users.age".publicKeys = allUsers ++ [ p510 ];

  # Kometa (Plex Meta Manager) environment file (EnvironmentFile) for the
  # oci-containers.containers.kometa unit on p510. Contains
  # TMDB_API_KEY + PLEX_TOKEN (latter duplicated from plex-token.age for
  # single-EnvironmentFile simplicity; rotate in both places). Edit with:
  #   agenix -e secrets/kometa-env.age
  # Once you've filled in the real TMDB key:
  #   sudo systemctl restart podman-kometa.service
  "secrets/kometa-env.age".publicKeys = allUsers ++ [ p510 ];

  # Plex-Auto-Languages container env file. PLEX_URL + PLEX_TOKEN (token
  # duplicated from plex-token.age). Edit with:
  #   agenix -e secrets/plex-auto-languages-env.age
  "secrets/plex-auto-languages-env.age".publicKeys = allUsers ++ [ p510 ];

  # GoDaddy account login (sign-in name, password, customer-service PIN,
  # service email). Plain account credentials — NOT an API key. Stored here
  # for safekeeping / disaster recovery. To enable scripted DNS management
  # you separately need an API key+secret from https://developer.godaddy.com/keys
  # (gated behind the paid tier as of 2024). Edit with:
  #   ./scripts/manage-secrets.sh edit godaddy-account
  "secrets/godaddy-account.age".publicKeys = allUsers ++ [ p620 ];

  # GoDaddy Production API key + secret (developer.godaddy.com/keys).
  # Format: 4 lines — "Key" / <key> / "Secret" / <secret>. Used for scripted
  # DNS management (Terraform n3integration/godaddy provider, ad-hoc curl).
  # Endpoint: https://api.godaddy.com/  (NOT api.ote-godaddy.com — that's the
  # test sandbox). Edit with:
  #   ./scripts/manage-secrets.sh edit api-godaddy
  "secrets/api-godaddy.age".publicKeys = allUsers ++ [ p620 ];

  # Tailscale Kubernetes Operator OAuth client credentials. JSON blob:
  #   {"client_id":"…","client_secret":"…"}
  # Create the OAuth client at https://login.tailscale.com/admin/settings/oauth
  # with scopes: Devices Core, Auth Keys, Services (write); tag tag:k8s-operator.
  # Then: ./scripts/manage-secrets.sh create tailscale-k8s-operator-oauth
  # Consumed by modules/containers/k3d.nix on p510; the k3d bootstrap unit
  # turns it into the tailscale/operator-oauth Secret the Tailscale operator
  # Helm chart expects (keys: client_id, client_secret).
  "secrets/tailscale-k8s-operator-oauth.age".publicKeys = allUsers ++ [ p510 p620 ];

  # NZBGet ControlPassword. Loaded into a MainConfigInclude file at
  # service preStart so the value never appears in the systemd unit's
  # ExecStart (where the previous plaintext was visible via /proc).
  # Sonarr/Radarr/audiobook-import-import are configured against the
  # current value — DO NOT rotate without updating those callers too.
  # Edit with: agenix -e secrets/nzbget-password.age
  "secrets/nzbget-password.age".publicKeys = allUsers ++ [ p510 ];

  # Transmission RPC password (p510 only). JSON blob {"rpc-password":"…"} merged
  # into settings.json at service preStart via services.transmission.credentialsFile.
  # Guards the public transmission.freundcloud.org.uk Cloudflare-tunnel endpoint
  # (rpc-authentication-required = true). Rotate with:
  #   agenix -e secrets/transmission-rpc.age
  "secrets/transmission-rpc.age".publicKeys = allUsers ++ [ p510 ];

  # ProtonVPN WireGuard PrivateKey (p510 only). Confines Transmission's peer
  # traffic to a VPN-only network namespace — see features.torrentVpn. Holds the
  # [Interface] PrivateKey line and nothing else. Downloading a fresh config
  # from Proton issues a new key, so rotate both together:
  #   agenix -e secrets/proton-wireguard-key.age
  "secrets/proton-wireguard-key.age".publicKeys = allUsers ++ [ p510 ];

  # Cloudflare Tunnel credentials for p510 — public ingress under
  # freundcloud.org.uk (Cloudflare-managed zone), behind Starlink CGNAT.
  # One-time bootstrap procedure documented in
  # modules/services/cloudflared.nix header. Both files are produced by the
  # cloudflared CLI:
  #   cert.pem       — from `cloudflared login` (zone-scoped Cloudflare API token)
  #   credentials.json — from `cloudflared tunnel create p510-home` (tunnel-specific)
  # Edit with:
  #   ./scripts/manage-secrets.sh edit cloudflared-cert
  #   ./scripts/manage-secrets.sh edit cloudflared-credentials
  "secrets/cloudflared-cert.age".publicKeys = allUsers ++ [ p510 ];
  "secrets/cloudflared-credentials.age".publicKeys = allUsers ++ [ p510 ];

  # ── Factory k8s namespace bootstrap secrets (#807) ───────────────────────
  # Each .age file holds a complete kubectl-applicable Secret manifest. The
  # k3d-cluster-bootstrap unit on p510 reads these via age and
  # `kubectl apply -f` each one, so a cluster delete + recreate restores
  # SkillAI / shared factory-secrets durably (no out-of-band
  # `kubectl create secret` step required).
  #
  # Edit any of these by hand if you need to rotate a value:
  #   ./scripts/manage-secrets.sh edit factory-secret-<name>
  # The value MUST remain a valid k8s Secret YAML (metadata.namespace must
  # be `factory`, .data values must be base64). On next k3d-cluster-bootstrap
  # restart, kubectl apply picks up the change idempotently.
  "secrets/factory-secret-cloudflared-factory.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-factory-secrets.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-factory-cli-creds.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-ghcr-pull.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-skillai-db.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-skillai-app.age".publicKeys = allUsers ++ [ p510 p620 ];
  # Per-factory postgres DATABASE_URLs, minio S3 creds, oauth2-proxy clients,
  # observability + cockpit API keys — previously seeded out-of-band and lost on
  # a cluster reset; now durable so k3d-cluster-bootstrap restores them.
  "secrets/factory-secret-factory-db-aifactory.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-factory-db-pfactory.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-factory-db-tfactory.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-minio-creds.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-oauth2-proxy-cfactory.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-oauth2-proxy-observe.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-oauth2-proxy-odin.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-observe-root.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-otel-otlp-auth.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-cfactory-api-keys.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-odin-ssh-key.age".publicKeys = allUsers ++ [ p510 p620 ];

  # Out-of-band cluster Secrets — created by hand on p510 and never captured
  # declaratively, so they existed only as live objects and did not survive the
  # move to p620 (every referencing pod sat in CreateContainerConfigError).
  # factory-gitops references all three by name but deliberately does not carry
  # their material; agenix keeps that property (encrypted at rest, decrypted
  # only into /run/agenix at activation) while making them reproducible.
  #
  # Each decrypts to a complete kubectl-applicable Secret YAML with
  # metadata.namespace stripped, exactly like the factory-secret-* slots — the
  # k3d bootstrap pins the namespace with `kubectl apply -n`.
  "secrets/factory-secret-odin-api-keys.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-azure-demo-creds.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/factory-secret-gcp-demo-creds.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/k3d-secret-fides-secrets.age".publicKeys = allUsers ++ [ p510 p620 ];
  "secrets/k3d-secret-fides-reporter-token.age".publicKeys = allUsers ++ [ p510 p620 ];
  # MinIO KMS master key. Encrypted out-of-band in the factory-gitops repo and
  # imported here, so it was already sealed to olafkfreund + p510 before this
  # entry existed — declaring it is what makes it rekeyable from now on.
  "secrets/factory-secret-minio-kms.age".publicKeys = allUsers ++ [ p510 p620 ];

  # RFactory desktops (#3, KubeVirt in k3d): CA, runner/guard/client mTLS, profile master key
  "secrets/rfactory-desktops-ca-crt.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-desktops-ca-key.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-guard-tls-crt.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-guard-tls-key.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-profile-key.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-runner-client-crt.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-runner-client-key.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-runner-tls-crt.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-runner-tls-key.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-web-client-crt.age".publicKeys = allUsers ++ [ p620 ];
  "secrets/rfactory-web-client-key.age".publicKeys = allUsers ++ [ p620 ];

  # razer's root reaches p620's staged closure with this, through a forced command (nixarchy#1946).
  "secrets/guarded-stage-key.age".publicKeys = allUsers ++ [ razer ];
}

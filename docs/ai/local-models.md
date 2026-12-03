# Local models

## What it is

Three services run models on the owner's own hardware. The design is in
[the Ollama and LiteLLM design note](../plans/2026-05-22-ollama-p620-litellm-design.md).

| Service | What it serves | Port | Module |
| ------- | -------------- | ---- | ------ |
| Ollama | Coding models over its HTTP API, and the OpenAI-compatible `/v1` API | `11434` | [`ollama.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/ollama.nix) |
| LiteLLM router | An Anthropic-compatible API in front of Ollama, with model aliases such as `claude-sonnet-4-6`, so Claude Code can use a local model | `4000` | [`litellm-router.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/litellm-router.nix) |
| whisper.cpp | Speech to text: `POST /inference` with an audio file | `9300` | [`whisper-server.nix`](https://github.com/olafkfreund/nixos_config/blob/main/modules/services/whisper-server.nix) |

**Ollama.** One model is loaded at a time (`OLLAMA_MAX_LOADED_MODELS=1`), so switching evicts the loaded model first.
`persistentModels` and `onDemandModels` are both pulled by the model loader at activation; neither picks a default, so
the client names the model it wants. The loader does not rerun on a switch (`restartIfChanged = false`), so a model
added to a list on an existing install arrives on the next boot or a manual start of `ollama-model-loader`. After
`keepAlive` of idle time a model is unloaded, so the GPU is free for desktop work. The default package is
`pkgs.ollama-rocm`, the ROCm build for AMD GPUs such as the one in p620; an NVIDIA host sets `pkgs.ollama-cuda`
instead. The model files go to `modelsDir`. The cloud key, when set, is read at service start from a runtime file and
never enters the Nix store.

**LiteLLM router.** Claude Code speaks the Anthropic API, so setting `ANTHROPIC_BASE_URL` per repository (the
`claude-router` CLI does it) sends it to the router, which maps the Claude model names to local Ollama models. A
single master bearer key is loaded at run time from the agenix secret `litellm-master-key`; each client host holds its
own copy as `api-router-<host>`. The module opens the port in the firewall on the tailnet interface and, if set, one
LAN interface. The unit's own address filter answers only loopback, the tailnet and `allowedSubnets`, whatever the
host firewall does, so a LAN client needs its range listed there.

**whisper.cpp.** The `local` backend of the `voice-input` client sends audio here; p620 and razer use the `groq`
backend at the time of writing. The unit's address filter answers only loopback, the tailnet and `allowedSubnets`,
whatever the host firewall does (p620 runs with it off); the module also adds a firewall allow rule for the tailnet
interface. The model download runs in a separate `whisper-model-fetch` unit that retries up to 10 times, 30 seconds
apart, before the server starts.

Ollama has no authentication of its own. Bind it wider than loopback only behind a firewall or tailnet ACLs.

## Enable it

p620 runs Ollama and whisper. The LiteLLM router is switched off there at the time of writing, with a comment that
says why, so the `claude-router` backend is unavailable until it comes back. p510 has its Ollama block but keeps it
disabled; p620 serves the models for both.

```nix
features.ollama-server = {
  enable = true;
  host = "0.0.0.0";
  modelsDir = "/mnt/data/ollama/models";
  persistentModels = [ "qwen3.8:27b" ];
};

features.whisper-server = {
  enable = true;
  model = "base.en";
  vulkan = true;
};
```

These are excerpts from `hosts/p620/configuration.nix`. Do not set the removed `services.ollama.acceleration`; the
module chooses the package.

## Options

The options of all three services are in the
[Local models section of the configuration reference](configuration.md#local-models).

## Who can reach Ollama

Ollama has no authentication, so `ollama-ingress-guard.service` loads an nftables table, `inet ollama_guard`, before
Ollama starts. It judges only incoming TCP to port 11434: loopback, the tailnet (`100.64.0.0/10`,
`fd7a:115c:a1e0::/48`) and the ranges in `features.ollama-server.allowedSubnets` are accepted, and everything else gets
a TCP reset. Ollama's own model pulls and cloud requests go out unfiltered. p620 adds `172.18.0.0/16`, the
`k3d-factory` cluster's Docker bridge. A new client on another network needs its range added there; clients on other
hosts should use p620's tailnet address.

p620 has no `nft` on its `PATH` (its firewall is off), so the commands take it from nixpkgs:

```bash
# On p620
systemctl is-active ollama-ingress-guard ollama
nix shell nixpkgs#nftables -c sudo nft list table inet ollama_guard
curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://127.0.0.1:11434/api/version              # 200
docker exec k3d-factory-server-0 wget -qO- -T 5 http://172.18.0.1:11434/api/version            # a version

# From another host
curl -sS -m 5 --noproxy '*' http://192.168.1.222:11434/api/version                           # LAN: "Connection refused"
curl -s -m 5 --noproxy '*' -o /dev/null -w '%{http_code}\n' http://100.69.100.115:11434/api/version   # tailnet: 200
```

Ollama `requires` the guard, so stopping the guard stops Ollama too. To drop the filter while Ollama keeps running,
run `nix shell nixpkgs#nftables -c sudo nft destroy table inet ollama_guard`; afterwards the guard unit still reports
`active`. `sudo systemctl restart ollama-ingress-guard` puts the filter back and restarts Ollama.

## Check it works

```bash
systemctl status ollama
curl -s localhost:11434/v1/models
systemctl status whisper-server
curl -s localhost:9300/inference -F file=@sample.wav      # any short WAV file
systemctl status litellm-router                           # only where the router is enabled
```

`claude-router status` shows which backend a repository is configured to use; it does not contact the router. To
check that the router answers, send an authenticated request from a client holding the key:

```bash
curl -s -H "Authorization: Bearer $(cat "$KEY_FILE")" "http://$ROUTER_HOST:4000/v1/models"
```

where `ROUTER_HOST` is the router's host name and `KEY_FILE` is the runtime path of the client's
`api-router-<host>` secret.

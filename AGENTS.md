# AGENTS.md

Notes for AI coding agents working in this repo or operating a Halo box set up
with it. Human docs: `README.md`, `docs/setup.md`, `docs/operations.md`.

## What this is

A recipe for serving vLLM on ROCm (`vllm-strix`, `gfx1151`) on the AMD Ryzen AI
Halo Developer Platform, as a rootless podman quadlet named `amd-halo-vllm`
that serves an OpenAI-compatible API on port 8000.

## Operating the box

- Service health: `systemctl --user status amd-halo-vllm` and
  `journalctl --user -u amd-halo-vllm -b 0`. A high `NRestarts` means a crash loop.
- `No CUDA GPUs are available` means the container lost GPU access: the
  service user must be in `render` and `video` (check with `id`).
- After a reboot, vLLM needs ~150 s before `/v1/models` answers.
- Unexpected reboots usually come from Halo Center forcing a security update;
  see `~/.cache/halo-lp/notifier.log`.
- When working on the box, check
  `curl -s http://127.0.0.1:10000/api/update-available` and tell the user if
  `security_update_available` is true.

## Ask first

Get confirmation before anything that needs root or sudo, applying updates,
rebooting, or BIOS/firmware changes. Read-only diagnostics are fine.

## Editing this repo

- Keep `deploy/amd-halo-vllm.container`, `deploy/compose.yaml`,
  `deploy/env.example` and `scripts/serve.sh` in sync; they describe the same
  service.
- Do not commit hostnames, IP addresses, tailnet names, tokens or other
  details of a specific network. Use `<halo-host>` in docs.

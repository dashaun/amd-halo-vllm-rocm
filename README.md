# vLLM on ROCm for the AMD Ryzen AI Halo Developer Platform

Serve a large model as an OpenAI-compatible endpoint on the AMD Ryzen AI Halo
Developer Platform (Ryzen AI Max+ PRO 495, Radeon 8065S `gfx1151`, 192 GB
unified memory), headless, as a rootless podman service that survives reboots.

This repo is a working recipe from one machine, written so you can repeat it on
yours. It runs `Qwen/Qwen4-35B-A3B` in full BF16 with a DFlash2 speculative
decoding drafter, 262K context, and prefix caching for many concurrent agents.

## Results on one box

| Measure | Value |
| --- | --- |
| GPU-addressable memory after `ttm-config 90` | 169.7 GiB GTT + 4.0 GiB VRAM |
| Model | `Qwen4-35B-A3B` BF16 + DFlash2 (mean acceptance length ~3.1) |
| Context | 262K |
| Single request, cold | 22.9 tok/s |
| 4 concurrent requests | 42.7 tok/s aggregate |
| Time from boot to serving | ~150 s |

This box is built for capacity and concurrency rather than peak single-stream
speed: 192 GB lets you run models that don't fit on most single GPUs.

## Quick start

All commands run on the Halo box unless shown with `ssh`. Details for each step
are in [`docs/setup.md`](docs/setup.md).

1. **Raise the GPU memory limit.** Out of the box the GPU sees about 94 GiB.
   Raise it to ~170 GiB (no BIOS visit needed):

   ```
   sudo /usr/libexec/amd-halo-box/ttm-config 90 && sudo reboot
   ```

2. **Build the image** from [`charlie12345/vLLM-AMD`](https://github.com/charlie12345/vLLM-AMD),
   which carries native RDNA 3.5 BF16 MoE and DFlash2 kernels for `gfx1151`:

   ```
   git clone --depth 1 https://github.com/charlie12345/vLLM-AMD.git ~/src/vLLM-AMD
   cd ~/src/vLLM-AMD
   podman build --build-arg MAX_JOBS=16 --build-arg INSTALL_VLLM_ERNIE=0 -t localhost/vllm-strix:gfx1151 .
   ```

3. **Download the model** (~107 GiB):

   ```
   sudo mkdir -p /var/lib/amd-halo && sudo chown "$USER": /var/lib/amd-halo
   ./scripts/get-model.sh
   ```

4. **Try it in the foreground:** `./scripts/serve.sh`

5. **Install it as a service** (rootless podman quadlet with lingering):

   ```
   sudo usermod -aG render,video "$USER"
   sudo loginctl enable-linger "$USER"
   mkdir -p ~/.config/containers/systemd
   cp deploy/amd-halo-vllm.container ~/.config/containers/systemd/
   systemctl --user daemon-reload && systemctl --user start amd-halo-vllm
   ```

6. **Verify:**

   ```
   ./scripts/verify-rocm.sh
   curl -s http://localhost:8000/v1/models
   URL=http://localhost:8000/v1/chat/completions N=4 ./scripts/bench.sh
   ```

## Layout

| Path | What it is |
| --- | --- |
| `docs/setup.md` | Step-by-step setup, with what to verify after each step |
| `docs/model.md` | Why this model, alternatives, and the memory budget |
| `docs/operations.md` | Reboots, GPU access, security updates, logs, troubleshooting |
| `deploy/amd-halo-vllm.container` | Podman quadlet for systemd |
| `deploy/compose.yaml` | The same service for `podman-compose` |
| `deploy/env.example` | Every tunable setting in one place |
| `scripts/` | Verify ROCm, fetch the model, serve, benchmark |
| `AGENTS.md` | Notes for AI coding agents operating the box |

## Security note

vLLM serves without authentication by default and the service listens on
`0.0.0.0:8000`. Keep the box on a private network (a VPN such as Tailscale,
or a dedicated VLAN), or add `--api-key <key>` to `EXTRA_ARGS`. The container
also runs with seccomp and SELinux labels turned off so it can reach the GPU.

Run headless, the platform does not install security updates on its own. See
[`docs/operations.md`](docs/operations.md#security-updates).

## Credits

- [`charlie12345/vLLM-AMD`](https://github.com/charlie12345/vLLM-AMD) for the `vllm-strix` image and `gfx1151` kernels.
- [vLLM](https://github.com/vllm-project/vllm) and the ROCm team.
- Qwen for the model, RadixArk for the DFlash2 drafter.

## License

[Apache License 2.0](LICENSE)

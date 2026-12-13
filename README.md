# vLLM on ROCm for AMD Ryzen AI Halo (gfx1151, Strix Halo): serve big LLMs on 192 GB unified memory

Run [vLLM](https://github.com/vllm-project/vllm) on ROCm as an
OpenAI-compatible API server on the AMD Ryzen AI Halo Developer Platform
(Ryzen AI Max+ PRO 495, Radeon 8065S iGPU, `gfx1151`, 192 GB unified memory).
It runs headless as a rootless podman + systemd service that survives reboots
and serves many concurrent AI agents.

This is a tested, step-by-step recipe from one machine, written so you can
repeat it on yours. It serves `Qwen/Qwen4-35B-A3B` in full BF16 (no
quantization) with DFlash2 speculative decoding, 262K context, and prefix
caching. It covers the parts that are not obvious:

- Raising the GPU memory limit from ~94 GiB to ~170 GiB without a BIOS change.
- Building a `gfx1151` vLLM image with native RDNA 3.5 MoE kernels.
- Keeping GPU access in a rootless container after a headless reboot.
- Stopping AMD Halo Center from rebooting the box under load.

The full story, with every wall I hit along the way, is on my blog:
[192 GB of Unified Memory: vLLM on ROCm on the AMD Ryzen AI Halo](https://dashaun.com/posts/vllm-rocm-amd-ryzen-ai-halo/).

## Results on one box

| Measure | Value |
| --- | --- |
| GPU-addressable memory after `ttm-config 90` | 169.7 GiB GTT + 4.0 GiB VRAM |
| Model | `Qwen4-35B-A3B` BF16 + DFlash2 (mean acceptance length ~3.1) |
| Context | 262K |
| 1 request | 23.4 tok/s |
| 4 concurrent requests | 48.3 tok/s aggregate |
| 8 concurrent requests | 64.2 tok/s aggregate |
| 16 concurrent requests | 105.7 tok/s aggregate, all 16 running at once |
| Time from boot to serving | ~150 s |

Measured 2026-12-13 with `scripts/bench.sh` (default prompt, ~1,000 to 1,800
output tokens per request, streaming) through an OpenAI-compatible gateway.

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

## Will this work on my machine?

It was built and measured on the Ryzen AI Max+ PRO 495 Halo Developer Platform
with AMD's "rex" Linux image. Other `gfx1151` (Strix Halo) systems, such as
Ryzen AI Max+ 395 mini PCs and laptops, use the same GPU architecture, so the
vLLM image, the model settings and the podman service should carry over. Two
parts are specific to the Halo Developer Platform: the `ttm-config` helper
(elsewhere, set `ttm.pages_limit` yourself) and Halo Center. Smaller memory
configurations need a smaller model or a quantized one; see
[`docs/model.md`](docs/model.md).

## FAQ

**Why does ROCm only see ~94 GiB of GPU memory on a 192 GB machine?**
The TTM `pages_limit` in `/etc/modprobe.d/ttm.conf` caps GTT at about half of
system memory. Raise it with `sudo /usr/libexec/amd-halo-box/ttm-config 90`
and reboot. See [setup step 1](docs/setup.md#1-raise-the-gpu-memory-pool).

**vLLM fails with `RuntimeError: No CUDA GPUs are available` after a reboot.**
ROCm reuses the CUDA wording. The rootless container could reach `/dev/kfd`
only through a desktop login. Add the service user to `render` and `video`.
See [setup step 5](docs/setup.md#5-run-it-as-a-systemd-service).

**The machine rebooted on its own while serving.**
AMD Halo Center forces security updates after a 5-day countdown when someone is
logged into the desktop. See [security updates](docs/operations.md#security-updates).

**Can I use it from OpenAI-compatible clients and coding agents?**
Yes. Point any OpenAI-compatible client at `http://<halo-host>:8000/v1` with
model `Qwen4-35B-A3B`. Tool calling, reasoning and vision are enabled.

**Is it fast?**
It is built for capacity and concurrency: 23.4 tok/s for one request and
105.7 tok/s across 16 at once, on a full-precision model that would not fit on
most single GPUs.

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

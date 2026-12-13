# Setup

Tested on the AMD Ryzen AI Halo Developer Platform as shipped: OS "AMD Ryzen AI
Developer Platform 1 (rex)", kernel `7.2.7+rex-amd64`, ROCm preinstalled in
`/opt/rocm`, podman 5.4.2 with a `docker` shim. Every step can be done over SSH;
no monitor is needed.

## 0. Check the starting point

```
./scripts/verify-rocm.sh
```

`rocminfo` should list the `gfx1151` Radeon 8065S (40 CUs) and the `aie2p` NPU.
`free -h` shows about 184 GiB. If you have LM Studio or another server holding
GPU memory, stop or remove it first.

## 1. Raise the GPU memory pool

Out of the box the GPU can address only about 94 GiB GTT plus 4 GiB VRAM,
roughly half of the 192 GB. The limit comes from `/etc/modprobe.d/ttm.conf`:

```
options ttm pages_limit=24692260
```

The rex distro has no `/etc/default/grub`. It ships a helper, also used by AMD
Halo Center, that sets the limit as a percentage (1 to 90), rebuilds the
initramfs, and takes effect on reboot:

```
sudo /usr/libexec/amd-halo-box/ttm-config 90
sudo reboot
```

Verify after the reboot:

```
cat /etc/modprobe.d/ttm.conf                 # options ttm pages_limit=44492040
rocm-smi --showmeminfo vram gtt              # ~4.0 GiB VRAM + ~169.7 GiB GTT
```

## 2. Build the `vllm-strix` image

`Qwen4MoeForConditionalGeneration` needs vLLM 0.36 or newer, and it runs much
faster with native RDNA 3.5 (`gfx1151`) wave32 HIP/WMMA kernels than with the
generic Triton path. [`charlie12345/vLLM-AMD`](https://github.com/charlie12345/vLLM-AMD)
targets this exact machine and bundles the BF16 MoE and DFlash2 kernels.

Build it on the box, as the user that will run the service (the image lands in
that user's rootless podman storage):

```
git clone --depth 1 https://github.com/charlie12345/vLLM-AMD.git ~/src/vLLM-AMD
cd ~/src/vLLM-AMD
podman build --build-arg MAX_JOBS=16 --build-arg INSTALL_VLLM_ERNIE=0 -t localhost/vllm-strix:gfx1151 .
```

The result is about 9 GB.

## 3. Download the model and drafter

See [`model.md`](model.md) for the choice and memory budget. The script runs
`hf download` inside the image, so nothing needs installing on the host. Set
`HF_TOKEN` if you hit rate limits.

```
sudo mkdir -p /var/lib/amd-halo && sudo chown "$USER": /var/lib/amd-halo
./scripts/get-model.sh
```

Change `MODELS_DIR` and `CACHE_DIR` to use other paths, and update the volumes
in the quadlet to match.

## 4. Serve in the foreground

```
./scripts/serve.sh
```

The `vllm-strix` entrypoint reads these settings (all in `deploy/env.example`):

| Setting | Effect |
| --- | --- |
| `ROLE=single` | Single node, `TP=1`, USB4 transport off |
| `PROFILE=qwen4bf16` | Native BF16 MoE kernels, 256K context, vision (32 images), tool calling, reasoning |
| `DRAFT_MODEL_PATH` | Turns on DFlash2 speculative decoding (`num_speculative_tokens=7`) |
| `KV_CACHE_GB=20` | 20 GiB BF16 KV cache (~840K tokens), leaving ~10 GiB host headroom |
| `VLLM_STRIX_MOE_BF16_PAD=0` | Skips a padding copy that briefly breaks the 8 GiB memory-guard floor on a single 192 GB node |
| `EXTRA_ARGS` | Extra vLLM flags; defaults to `--enable-prefix-caching --max-num-seqs 16` |

The `vllm-strix` profile passes its own `--max-num-seqs 4`; the value in
`EXTRA_ARGS` comes later on the command line and wins. In the quadlet, quote the
whole assignment (`Environment="EXTRA_ARGS=..."`): systemd splits `Environment=`
on spaces, and an unquoted line silently drops `--max-num-seqs 16`.

The first start compiles kernels and takes several minutes. Later starts take
about 150 s.

Smoke test:

```
curl -s localhost:8000/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"Qwen4-35B-A3B","messages":[{"role":"user","content":"ping"}]}'
```

## 5. Run it as a systemd service

Use a user quadlet so the service reuses the image already in your rootless
storage. Three things make it start at boot with nobody logged in:

1. **Lingering**, so your user's systemd instance starts at boot.
2. **`render` and `video` group membership.** `/dev/kfd` and
   `/dev/dri/renderD128` are `root:render 0660`. A desktop login grants access
   through ACLs, which hides this problem until the first headless reboot, when
   vLLM crash-loops with `RuntimeError: No CUDA GPUs are available`.
3. **`GroupAdd=keep-groups`** in the quadlet, so the container keeps those groups.

```
sudo usermod -aG render,video "$USER"
sudo loginctl enable-linger "$USER"
mkdir -p ~/.config/containers/systemd
cp deploy/amd-halo-vllm.container ~/.config/containers/systemd/
podman rm -f amd-halo-vllm 2>/dev/null
systemctl --user daemon-reload
systemctl --user start amd-halo-vllm
```

Log out and back in (or reboot) after `usermod` so the new groups apply.
Quadlets are enabled through their `[Install]` section; no `systemctl enable`
is needed.

Test it properly: reboot, don't log into the desktop, and check from another
machine:

```
ssh <halo-host> 'systemctl --user show amd-halo-vllm -p ActiveState -p NRestarts'
curl -s http://<halo-host>:8000/v1/models
```

## 6. Benchmark

```
URL=http://<halo-host>:8000/v1/chat/completions N=4 ./scripts/bench.sh
```

This is a concurrency check, not a peak-speed test. Run it with `N=1` first for
a baseline. On the reference box, with about 1,000 to 1,800 output tokens per
request:

| Concurrent requests | Wall time | Aggregate |
| --- | --- | --- |
| 1 | ~60 s | 23.4 tok/s |
| 4 | ~120 s | 48.3 tok/s |
| 8 | ~150 s | 64.2 tok/s |
| 16 | ~200 s | 105.7 tok/s |

Requests stream by default (`STREAM=true`). Without streaming, a proxy such as
Cloudflare returns HTTP 524 for any request that runs past its 100 s limit.

Each request is sent as its own agent (`x-agent-name: bench-<i>`,
`x-app-name: bench`). To run through an OpenAI-compatible LLM gateway that
labels its metrics by agent (for example agentgateway), point `URL` at the
gateway and give it a token, either `TOKEN=...` or an OAuth2
`client_credentials` grant:

```
URL=https://<gateway-host>/v1/chat/completions \
TOKEN_URL=https://<idp-host>/oauth2/token CLIENT_ID=<client> CLIENT_SECRET=<secret> \
N=4 ./scripts/bench.sh
```

The script prints the run's UTC start and end, so you can set a dashboard's
time range to exactly one run. `MAX_TOKENS`, `AGENT_PREFIX` and `APP_NAME`
are optional; see the header of `scripts/bench.sh`.

## Tuning ideas

- Raise `KV_CACHE_GB` or `--max-num-seqs` after watching memory under real
  agent load; the budget in `model.md` leaves ~10 GiB host headroom.
- For a server role, consider switching to `multi-user.target` and masking the
  sleep targets.
- `PROFILE=qwen4` with `RadixArk/Qwen4-35B-A3B-NVFP4` trades precision for
  faster decode and more free memory.

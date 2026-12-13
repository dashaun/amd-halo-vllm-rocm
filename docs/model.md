# Model choice: Qwen4-35B-A3B (Full Lossless BF16 + DFlash2)

This recipe runs **Qwen4-35B-A3B** unquantized in full native BF16 with DFlash2
speculative decoding, taking advantage of 192 GB unified memory to run a
frontier multimodal hybrid-attention MoE model at 100% lossless precision with
deep context and high concurrency.

## Selected: `Qwen/Qwen4-35B-A3B` (BF16) + `RadixArk/Qwen4-35B-A3B-Dflash2`

- Architecture: `Qwen4MoeForConditionalGeneration` (35B MoE with 3B active,
  plus 20B Per-Layer N-gram embedding table, 2B MTP, and vision encoder).
- Hybrid layers: 40 layers interleaving 3x Gated DeltaNet (linear attention) +
  1x Qwen Sparse Attention (QSA), enabling a tiny KV cache and native 1M
  context (configured at 256K by default).
- Full BF16 weights on disk: **105.85 GiB** (~72.7 GB GPU-resident weights +
  ~41 GB N-gram table in host RAM) plus **0.74 GiB** for the DFlash2 drafter.
- Native RDNA 3.5 (`gfx1151`) HIP/WMMA kernels via `vllm-strix`
  (`charlie12345/vLLM-AMD`, `PROFILE=qwen4bf16`) run BF16 MoE ~3x faster than
  Triton and pair with DFlash2 (`block_size=8`, `norm_mean`) for fast decode.
- Supports vision (up to 32 images/prompt), reasoning (`reasoning_effort`:
  `xhigh` / `high` / `low` / `none`), and tool calling.

## Also considered

- **`RadixArk/Qwen4-35B-A3B-NVFP4` (44 GiB + 0.74 GiB DFlash2):** Faster
  single-stream decode and leaves >100 GiB free, but quantized. Use
  `PROFILE=qwen4` for a speed-focused variant.
- **`QuantTrio/Qwen3-235B-A22B-Instruct-2507-AWQ` (115.6 GiB):** Previous
  generation; Qwen4-35B-A3B replaced it.
- **DeepSeek-V4.1 / larger 300-650 B models:** Require dual-node 2x192 GB over
  USB4 TP=2; out of scope for this single-node deployment.

## Memory plan (192 GB unified, verified after `ttm-config 90`)

| Asset | Size |
| --- | --- |
| Total unified | 192 GB (188 GiB physical, 184 GiB OS visible) |
| Dedicated VRAM | 4.0 GiB |
| GPU GTT (`pages_limit=44492040`) | 169.7 GiB |
| Total GPU-addressable | 173.7 GiB |
| `Qwen4-35B-A3B` BF16 GPU weights + DFlash2 | ~73.5 GiB |
| N-gram embedding table (host RAM) | ~41.0 GiB |
| BF16 KV cache (`KV_CACHE_GB=20`) | 20.0 GiB (~840K tokens) |
| Steady-state host RAM available | ~10 GiB (89.3 GiB GTT used) |

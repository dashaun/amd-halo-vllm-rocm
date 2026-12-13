#!/usr/bin/env bash
# Run vLLM on ROCm (vllm-strix) in the foreground for a manual test.
# For a persistent service use deploy/amd-halo-vllm.container as a quadlet.
set -euo pipefail

IMAGE="${IMAGE:-localhost/vllm-strix:gfx1151}"
MODELS_DIR="${MODELS_DIR:-/var/lib/amd-halo/models}"
CACHE_DIR="${CACHE_DIR:-/var/lib/amd-halo/cache}"
MODEL_PATH="${MODEL_PATH:-/models/Qwen4-35B-A3B}"
DRAFT_MODEL_PATH="${DRAFT_MODEL_PATH:-/models/Qwen4-35B-A3B-Dflash2}"
SERVED_NAME="${SERVED_NAME:-Qwen4-35B-A3B}"
PORT="${PORT:-8000}"
KV_CACHE_GB="${KV_CACHE_GB:-20}"
EXTRA_ARGS="${EXTRA_ARGS:---enable-prefix-caching --max-num-seqs 16}"

mkdir -p "$MODELS_DIR" "$CACHE_DIR/vllm" "$CACHE_DIR/huggingface"

podman run --rm -it \
  --name amd-halo-vllm \
  --ipc=host \
  --security-opt seccomp=unconfined \
  --security-opt label=disable \
  --ulimit memlock=-1:-1 \
  --device /dev/kfd --device /dev/dri \
  --group-add keep-groups \
  -v "$MODELS_DIR:/models" \
  -v "$CACHE_DIR/vllm:/root/.cache/vllm" \
  -v "$CACHE_DIR/huggingface:/root/.cache/huggingface" \
  -p "${PORT}:${PORT}" \
  -e ROLE=single \
  -e PROFILE=qwen4bf16 \
  -e MODEL_PATH="$MODEL_PATH" \
  -e DRAFT_MODEL_PATH="$DRAFT_MODEL_PATH" \
  -e SERVED_NAME="$SERVED_NAME" \
  -e API_HOST=0.0.0.0 \
  -e PORT="$PORT" \
  -e KV_CACHE_GB="$KV_CACHE_GB" \
  -e VLLM_STRIX_USB4_LOAD=0 \
  -e VLLM_STRIX_MOE_BF16_PAD=0 \
  -e EXTRA_ARGS="$EXTRA_ARGS" \
  "$IMAGE"

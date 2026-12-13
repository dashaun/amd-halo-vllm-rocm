#!/usr/bin/env bash
# Fetch Qwen4-35B-A3B (full BF16) and its DFlash2 drafter into MODELS_DIR.
set -euo pipefail

REPO="${REPO:-Qwen/Qwen4-35B-A3B}"
LOCAL_NAME="${LOCAL_NAME:-Qwen4-35B-A3B}"
DRAFT_REPO="${DRAFT_REPO:-RadixArk/Qwen4-35B-A3B-Dflash2}"
DRAFT_LOCAL_NAME="${DRAFT_LOCAL_NAME:-Qwen4-35B-A3B-Dflash2}"
MODELS_DIR="${MODELS_DIR:-/var/lib/amd-halo/models}"
CACHE_DIR="${CACHE_DIR:-/var/lib/amd-halo/cache}"
IMAGE="${IMAGE:-localhost/vllm-strix:gfx1151}"

mkdir -p "$MODELS_DIR" "$CACHE_DIR"

ENV_ARGS=()
if [ -n "${HF_TOKEN:-}" ]; then
  ENV_ARGS+=(-e "HF_TOKEN=${HF_TOKEN}")
fi

echo "Downloading $DRAFT_REPO to ${MODELS_DIR}/${DRAFT_LOCAL_NAME} (0.74 GiB)"
podman run --rm \
  "${ENV_ARGS[@]}" \
  -v "${MODELS_DIR}:/models" \
  -v "${CACHE_DIR}:/root/.cache" \
  "$IMAGE" \
  hf download "$DRAFT_REPO" \
    --local-dir "/models/${DRAFT_LOCAL_NAME}"

echo "Downloading $REPO to ${MODELS_DIR}/${LOCAL_NAME} (~105.9 GiB)"
podman run --rm \
  "${ENV_ARGS[@]}" \
  -v "${MODELS_DIR}:/models" \
  -v "${CACHE_DIR}:/root/.cache" \
  "$IMAGE" \
  hf download "$REPO" \
    --local-dir "/models/${LOCAL_NAME}"

echo "Done. Weights in ${MODELS_DIR}/${LOCAL_NAME} and ${MODELS_DIR}/${DRAFT_LOCAL_NAME}"

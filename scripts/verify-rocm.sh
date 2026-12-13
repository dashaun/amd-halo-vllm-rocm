#!/usr/bin/env bash
# Verify ROCm and unified memory on a Halo box. Run on the machine (or over SSH).
set -euo pipefail

echo "== rocminfo GPU GTT pool =="
/opt/rocm/bin/rocminfo 2>/dev/null | awk '/Marketing Name/{name=$0} /Pool 1/{f=1} f&&/Size:/{print name; print; f=0}'

echo
echo "== rocm-smi memory =="
/usr/bin/rocm-smi --showmeminfo vram gtt 2>/dev/null || /opt/rocm/bin/rocm-smi --showmeminfo vram gtt 2>/dev/null || echo "rocm-smi unavailable"

echo
echo "== memory =="
free -h

echo
echo "== gfx1151 device (kernel) =="
ls -l /dev/kfd /dev/dri/renderD* 2>/dev/null || echo "/dev/kfd or renderD* missing"

echo
echo "== TTM pages_limit & /etc/modprobe.d/ttm.conf =="
cat /sys/module/ttm/parameters/pages_limit 2>/dev/null || echo "no ttm pages_limit"
cat /etc/modprobe.d/ttm.conf 2>/dev/null || echo "no /etc/modprobe.d/ttm.conf"

echo
echo "== container can see the GPU? =="
IMAGE="${IMAGE:-localhost/vllm-strix:gfx1151}"
if command -v podman >/dev/null; then
  podman run --rm --device /dev/kfd --device /dev/dri --group-add video --group-add render \
    "$IMAGE" \
    python3 -c 'import torch; p = torch.cuda.get_device_properties(0); print(torch.__version__, torch.cuda.get_device_name(0), p.gcnArchName, f"{p.total_memory / 1024**3:.1f} GiB")' \
    2>/dev/null || echo "container GPU check skipped/failed"
fi

echo
echo "Done. If the GPU GTT pool is near 94 GiB, raise it with: sudo /usr/libexec/amd-halo-box/ttm-config 90 && sudo reboot"

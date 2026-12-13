# Operations

Commands use `<halo-host>` for the machine's SSH name.

## Is it up?

```
ssh <halo-host> 'systemctl --user status amd-halo-vllm'
curl -s http://<halo-host>:8000/v1/models
```

After a reboot, allow about 150 s before `/v1/models` answers. A high
`NRestarts` in `systemctl --user show amd-halo-vllm -p NRestarts` means a crash
loop; read the log.

## Logs

- Service: `journalctl --user -u amd-halo-vllm -b 0`
- System journal (what rebooted the box): `sudo journalctl --list-boots`, then
  `sudo journalctl -b <boot-id>`. Reading it needs sudo unless your user is in
  `systemd-journal` or `adm`.
- Halo Center notifier: `~/.cache/halo-lp/notifier.log` and `notifier-state.json`.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `RuntimeError: No CUDA GPUs are available` after a reboot | The service user is not in `render`/`video`; GPU access only worked through a desktop login | `sudo usermod -aG render,video "$USER"`, then reboot |
| GPU shows ~94 GiB GTT | TTM limit at the factory default | `sudo /usr/libexec/amd-halo-box/ttm-config 90 && sudo reboot` |
| Out of memory during load | KV cache too large, or something else holds GPU memory | Lower `KV_CACHE_GB`; check for other model servers |
| Concurrency stuck at 4 (`Running: 4 reqs, Waiting: N reqs` in the log) | Unquoted `Environment=EXTRA_ARGS=...` in the quadlet; systemd dropped `--max-num-seqs 16` | Quote the whole assignment, then `systemctl --user daemon-reload` and restart |
| HTTP 524 through Cloudflare | Non-streaming request ran past Cloudflare's 100 s limit | Stream the response (`STREAM=true` in `bench.sh`) |
| `Cubin file saved by TritonBundler not found` | Compile-cache warning | Harmless |
| Unexpected reboot | Halo Center forced a security update (below) | Check `~/.cache/halo-lp/notifier.log` |

## Security updates

AMD Halo Center (`halo-lp`) watches the `debian-security`, `nimbus-security`
and `ryai-security` repos. Its desktop notifier (`halo-lp-notifier`) runs only
inside a desktop login, and it forces security updates: a 5-day countdown, then
a 30-minute grace period (`HALO_LP_SECURITY_GRACE_MINUTES`), then it applies
the update and reboots regardless of running workloads.

Two consequences for a model server:

- If someone stays logged into the desktop, the box can reboot under load.
- If it runs headless, nothing applies security updates. Apply them on a
  schedule; weekly is a good default.

Check for pending security updates (read-only, local-only API):

```
ssh <halo-host> 'curl -s http://127.0.0.1:10000/api/update-available' | grep -o '"security_update_available":[a-z]*'
```

Apply them one of two ways:

1. **Halo Center "Update All" (preferred).** It takes a snapshot first, so a
   bad update can be rolled back. The UI listens only on localhost, so tunnel
   to it and open http://localhost:10000:

   ```
   ssh -N -L 10000:127.0.0.1:10000 <halo-host>
   ```

   It reboots twice (a short update boot, then a normal boot). Expect about
   3 minutes of downtime, including model load.

2. **apt over SSH.** Faster, with no snapshot or rollback:

   ```
   ssh -t <halo-host> 'sudo apt update && sudo apt upgrade -y'
   ```

   Reboot afterward if the kernel, ROCm, firmware or libc changed.

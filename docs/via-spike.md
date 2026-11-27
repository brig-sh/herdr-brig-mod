# How hc reaches a Brig sandbox: spike results

2026-11-27, brig v0.6.1 (e67fd2c), hc 0.1.22, macOS arm64 host, profile `herdr`
(image `ghcr.io/brig-sh/herdr-stock:latest`).

## Decision: `--via brig exec`. The ssh fallback is not built.

```
hc machine add --via 'brig -q exec <profile>@<name> -- sh -c' --name <name> --install --json
```

## What was tried

| Step | Result |
| --- | --- |
| `brig run -d --no-project herdr@viaspike` | running in 10 s |
| `hc machine add --via … --temp --install --json` | exit 0 in 2 s; installed hc 0.1.22 (Linux aarch64) in `/root/.local/bin` |
| `herdr-app do space.new {machine: viaspike, …}` | **refused:** "machines added with --temp stay out of Herdr" |
| the same add **without** `--temp` | the space opens on `viaspike`; Claude Code starts in `/root` |
| project mount, `space.new {folder: /work/viaproj}` | Claude starts in `/work/viaproj` |
| `space.new` straight after `hc machine add` | **refused** at first ("Herdr has no machine called …"), works ~1 s later |
| `hc machine rm`, then `brig rm`, then watch `brig ls` 30 s | no `brig exec` left after the rm; the sandbox did not come back; the app dropped the space by itself |

## Consequences for the build

- **No `--temp`.** The spec asked for it, but a temp machine is invisible to
  the app.
- **Wait for the machine before `space.new`.** The mod waits until
  `machines()` lists the name with layout `ready` (up to 30 s) before it runs
  `space.new`.
- **`hc machine ls --json`:** a via machine has `"via": true` and
  `"target": "brig -q exec <profile>@<name> -- sh -c"`. `list` keys on that
  target.
- The guest environment (`CLAUDE_CONFIG_DIR=/brig/claude`, credentials) reaches
  the hc core and its terminals, because the core is started by `brig exec`.
- Claude showed "Not logged in" here because the imported `claude-credentials`
  had expired (expiresAt about 45 h before the test), not because of `--via`.
  `brig secret import herdr` refreshes it, as for `herdr-brig`.

Fixtures in `test/fixtures/` follow the real output formats with names
replaced.

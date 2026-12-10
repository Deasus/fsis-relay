# fsis-relay

One small server with a fixed IP address that makes the USDA FSIS Recall API call for
[health-feeds](https://github.com/Deasus/health-feeds) and publishes FSIS's answer here.

## Why

FSIS allows Recall API clients by one fixed (static) IP address of the calling server, not by
User-Agent (FSIS API Request Team, 2026-12-10). health-feeds runs on shared runners whose addresses
change every run, so this relay makes the one call and health-feeds' `fsis` feed reads the files it
publishes.

## What it does

- Calls `https://www.fsis.usda.gov/fsis/api/recall/v/1` at most once every 6 hours (four calls a day),
  with the User-Agent `health-feeds/1.0 (+https://github.com/Deasus/health-feeds)`.
- Force-pushes one commit to the `data` branch each time:
  - `recalls.json`: FSIS's last good answer, unchanged. An error never replaces it.
  - `status.json`: `tried_at`, `ok`, `http`, `status`, `error_reference` (Akamai's reference on a
    refusal), `from_ip`, `last_ok_at`, `records_held`.
- Makes no other request to FSIS.

Read it from `https://raw.githubusercontent.com/Deasus/fsis-relay/data/status.json` and
`.../data/recalls.json`.

## Layout

| Path | What |
|---|---|
| `relay/fsis-relay.sh` | The call and the push (run by `fsis-relay.timer` as user `relay`) |
| `relay/user-data.sh` | The server's first boot: packages, users, the deploy key, the timer |
| `infra/bin/relay.mjs` | CDK stack `FsisRelay` (us-east-2): Lightsail `nano_3_0` server `fsis-relay` + static IP `fsis-relay-ip` |

## Operating it

- Deploy or change: `cd infra && npm ci && AWS_PROFILE=db-deploy npx cdk deploy -c adminCidr=<admin address>/32`.
  A change to the first-boot script replaces the server; the static IP is its own resource and stays.
- After a new server boots: add `/home/relay/.ssh/id_ed25519.pub` as a write deploy key on this
  repository (and remove the old one), then `sudo systemctl enable --now fsis-relay.timer`.
- Run once by hand: `sudo systemctl start fsis-relay.service; journalctl -u fsis-relay -n 5`.
- Only port 22 is open, and only to the admin address.

US Government work: FSIS's records are republished unchanged, FSIS named as the source.

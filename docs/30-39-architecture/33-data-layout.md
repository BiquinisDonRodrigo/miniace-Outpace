# 33 Data layout

Everything persistent lives under `data/`, bind-mounted into the containers.
The whole directory is gitignored.

```text
data/
├── gluetun/        # forwarded_port, static_port, port_forwarding, ip status files
├── acestream/
│   └── outpace/
│       ├── outpace.toml    # optional engine TOML settings (operator/API)
│       ├── identity.seed   # outpace node identity
│       ├── descriptors/    # optional catalog descriptor fallback
│       └── cache/          # optional disk piece cache
└── dash/           # optional web dashboard overlay (docker-compose.dash.yml)
    └── outpace-dash.sqlite3   # play history, uid 10001
```

| Path | Written by | Contents | Safe to delete |
|---|---|---|---|
| `gluetun/` | Gluetun + wrapper | `forwarded_port`, `static_port`, `port_forwarding`, `ip` | Yes (recreated) |
| `acestream/outpace/outpace.toml` | Operator or `POST /properties/save` | Optional outpace 1.6+ TOML settings; read at engine startup | Yes, but loses custom settings |
| `acestream/outpace/identity.seed` | outpace | Node identity | Not recommended |
| `acestream/outpace/descriptors/` | outpace | Last good catalog descriptors for live content ids | Yes (rebuilt) |
| `acestream/outpace/cache/` | outpace | Optional disk-mode piece cache and `.outpace-cache` sentinel | Yes (ephemeral) |
| `dash/outpace-dash.sqlite3` | outpace-dash | Play history of the optional dashboard (last 1000 entries per engine); must be writable by uid 10001 | Yes, loses history |

Notes:

- Docker creates missing bind-mount directories as root. Create `data/`
  yourself before the first `docker compose up` if you prefer to control
  ownership (see [12 Installation](../10-19-getting-started/12-installation.md)).
- `data/gluetun/port_forwarding` is the mode (`on`, `off` or `static`)
  written by the Gluetun wrapper entrypoint before Gluetun starts; the engine
  container mounts `data/gluetun` read-only.
- `data/gluetun/forwarded_port` is written by Gluetun in mode `on` and
  consulted only as a fallback after the control API has been reached in the
  current run.
- `data/gluetun/static_port` is written by the wrapper in mode `static` with
  the fixed provider-assigned port; it is removed in modes `on` and `off`.
  See [32 P2P port forwarding](32-p2p-port-forwarding.md).
- `acestream/outpace/outpace.toml` is the default engine config file when
  `OUTPACE_CONFIG` is unset or empty. A missing file is fine; an invalid TOML
  file stops startup. The path is resolved from `OUTPACE_DATA_DIR`; if you
  point `OUTPACE_CONFIG` elsewhere inside the container, mount that path
  persistently yourself. Explicit `OUTPACE_*` environment variables take
  precedence over file values at startup.
- The outpace cache is bounded per active stream by
  `OUTPACE_SEED_STORE_BYTES` and `OUTPACE_SEED_RETENTION_SECS`; see
  [13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md).
- `data/dash/` is only used by the optional dashboard overlay. The container
  runs as uid 10001, so create the directory with that owner before enabling
  it (`sudo chown 10001:10001 data/dash`); see
  [25 Web dashboard](../20-29-operation/25-web-dashboard.md).

## Legacy data from older versions

Versions that included Kubo, IPFS/IPNS sync and the playlist server left:

```text
data/sources.json
data/playlists/
data/ipfs/
```

These are no longer read by any container. They are safe to delete once you
have migrated any playlist definitions to your external playlist manager; see
[43 Migration](../40-49-troubleshooting/43-migration.md).

`data/acestream/state/` and `data/acestream/cache/` from versions using the
official engine were already unused by outpace and remain safe to delete.

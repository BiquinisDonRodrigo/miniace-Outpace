# 51 Repository layout

```text
.
├── docker-compose.yml            # the two-service stack (gluetun + acestream)
├── .env.example                  # outpace/stack template for .env (gitignored)
├── gluetun.env.example           # VPN provider template for gluetun.env (gitignored)
├── README.md                     # project overview
├── NOTICE                        # third-party notices (outpace / AGPL)
├── docs/                         # this documentation (Johnny Decimal)
├── data/                         # runtime data (gitignored)
├── gluetun/
│   └── entrypoint.sh             # publishes VPN_PORT_FORWARDING=on|off|static (+ static port) then execs /gluetun-entrypoint
├── images/
│   └── outpace/                  # the only custom image
│       ├── Dockerfile            # multi-arch outpace runtime + supervisor
│       ├── entrypoint.sh         # container entrypoint (foreground supervisor)
│       ├── outpace.sh            # port/mode resolution + outpace supervisor
│       └── healthcheck.sh        # outpace /healthz probe
└── .github/
    └── workflows/docker.yml      # CI: validate, build and publish the multi-arch image
```

Tracked vs ignored:

| Path | Tracked in git |
|---|---|
| `docker-compose.yml`, `.env.example`, `gluetun.env.example`, `README.md`, `NOTICE`, `docs/` | yes |
| `gluetun/`, `images/`, `.github/`, `AGENTS.md` | yes |
| `.env`, `gluetun.env` | no |
| `*.conf`, `*.ovpn`, `nopublish/` | no |
| `data/` | no (entirely) |

Where to look next:

- Change the stack → [13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md)
  and [14 Gluetun configuration](../10-19-getting-started/14-gluetun-configuration.md)
- Work on the image → [52 The engine image](52-engine-image.md)
- CI and releases → [53 CI/CD](53-ci-cd.md)
- Updating the engine dependency → [54 Updating outpace](54-updating-outpace.md)

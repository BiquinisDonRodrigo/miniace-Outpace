# 51 Repository layout

```text
.
├── docker-compose.yml            # the two-service stack (gluetun + acestream)
├── docker-compose.dash.yml       # optional overlay adding the outpace-dash web dashboard
├── config/
│   └── dash.toml.example         # dashboard engine config template for config/dash.toml (gitignored)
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
├── tests/
│   ├── integration/              # supervisor tests + isolated Compose validation
│   └── image-smoke.sh            # built-image version/tool/config smoke checks
└── .github/
    └── workflows/docker.yml      # CI: validate, test, build and publish the multi-arch image
```

Tracked vs ignored:

| Path | Tracked in git |
|---|---|
| `docker-compose.yml`, `docker-compose.dash.yml`, `.env.example`, `gluetun.env.example`, `README.md`, `NOTICE`, `docs/` | yes |
| `gluetun/`, `images/`, `tests/`, `.github/`, `config/dash.toml.example`, `AGENTS.md` | yes |
| `.env`, `gluetun.env`, `config/dash.toml` | no |
| `*.conf`, `*.ovpn`, `nopublish/` | no |
| `data/` | no (entirely) |

Where to look next:

- Change the stack → [13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md)
  and [14 Gluetun configuration](../10-19-getting-started/14-gluetun-configuration.md)
- Work on the image and diagnostics → [52 The engine image](52-engine-image.md)
- CI and releases → [53 CI/CD](53-ci-cd.md)
- Run local validation → `bash tests/integration/run.sh` and
  `bash tests/image-smoke.sh <image>`
- Updating the engine dependency → [54 Updating outpace](54-updating-outpace.md)

# miniace-Outpace documentation

miniace-Outpace runs [outpace](https://github.com/outpace-stream/outpace-engine),
an AceStream-compatible P2P engine, behind a Gluetun-managed VPN tunnel. The
engine supports VPN providers with and without port forwarding; playlist
management, IPFS/IPNS and M3U serving are handled by an external project. The
default stack is two containers driven by Docker Compose; an optional overlay
adds a third:

| Service | Image | Role |
|---|---|---|
| gluetun | `qmcgaw/gluetun` (official) | VPN tunnel, firewall/kill switch, optional port forwarding, published port |
| acestream | `ghcr.io/biquinisdonrodrigo/miniace-outpace` (built by CI) | outpace engine + Gluetun/VPN port supervisor |
| dash | `ghcr.io/outpace-stream/outpace-dash` (optional overlay) | outpace-dash web dashboard; not started by default |

## Quick start

```sh
git clone https://github.com/BiquinisDonRodrigo/miniace-Outpace.git
cd miniace-Outpace
cp .env.example .env
cp gluetun.env.example gluetun.env          # configure your provider
docker compose pull && docker compose up -d
```

Full walkthrough: [12 Installation](10-19-getting-started/12-installation.md).
Verify the result with [15 First run](10-19-getting-started/15-first-run.md).

## Documentation map

Areas group documents by purpose; categories are the numbered files inside
each area.

### 10-19 Getting started

| ID | Document |
|----|----------|
| 11 | [Requirements](10-19-getting-started/11-requirements.md) |
| 12 | [Installation](10-19-getting-started/12-installation.md) |
| 13 | [Outpace configuration](10-19-getting-started/13-outpace-configuration.md) |
| 14 | [Gluetun configuration](10-19-getting-started/14-gluetun-configuration.md) |
| 15 | [First run](10-19-getting-started/15-first-run.md) |

### 20-29 Operation

| ID | Document |
|----|----------|
| 21 | [HTTP API](20-29-operation/21-http-api.md) |
| 22 | [Clients](20-29-operation/22-clients.md) |
| 23 | [Maintenance](20-29-operation/23-maintenance.md) |
| 24 | [Advanced configuration](20-29-operation/24-advanced-configuration.md) |
| 25 | [Web dashboard](20-29-operation/25-web-dashboard.md) |

### 30-39 Architecture

| ID | Document |
|----|----------|
| 31 | [Architecture](30-39-architecture/31-architecture.md) |
| 32 | [P2P port forwarding](30-39-architecture/32-p2p-port-forwarding.md) |
| 33 | [Data layout](30-39-architecture/33-data-layout.md) |
| 34 | [Engine supervisor](30-39-architecture/34-engine-supervisor.md) |

### 40-49 Troubleshooting

| ID | Document |
|----|----------|
| 41 | [Common issues](40-49-troubleshooting/41-common-issues.md) |
| 42 | [Diagnostics](40-49-troubleshooting/42-diagnostics.md) |
| 43 | [Migration](40-49-troubleshooting/43-migration.md) |

### 50-59 Development

| ID | Document |
|----|----------|
| 51 | [Repository layout](50-59-development/51-repository-layout.md) |
| 52 | [The engine image](50-59-development/52-engine-image.md) |
| 53 | [CI/CD](50-59-development/53-ci-cd.md) |
| 54 | [Updating outpace](50-59-development/54-updating-outpace.md) |

## How this documentation is organized

The `docs/` tree uses a lightweight [Johnny Decimal](https://johnnydecimal.com/)
scheme:

- **Areas** are folders numbered in blocks of ten:
  `10-19-getting-started/`, `20-29-operation/`, `30-39-architecture/`,
  `40-49-troubleshooting/`, `50-59-development/`. A new area is added only
  when no existing one fits.
- **Categories** are the files inside an area, named `NN-topic.md` with `NN`
  unique inside its area (`11`, `12`, …). The category number is the stable
  address of the document: links always point to `docs/.../NN-topic.md`.
- If a category outgrows a single page, split it into IDs `NN.01-topic.md`,
  `NN.02-topic.md`, … inside an `NN-topic/` folder and keep `NN` in the map
  above.

Conventions for contributors:

- One topic per file; relative Markdown links between documents.
- Keep the tables in this file in sync when adding or renaming a document.
- Commands are written for the repository root (`docker compose ...`).

## Related

- Project README: [`../README.md`](../README.md)
- Issue tracker: <https://github.com/BiquinisDonRodrigo/miniace-Outpace/issues>

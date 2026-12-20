# 54 Updating outpace

The engine binary and its configuration contract come from the official
[outpace project](https://github.com/outpace-stream/outpace-engine). The image
currently uses **1.5.1**.

## 1. Read the release notes

Review upstream changes, especially:

- `docs/configuration.md` and delegated pages (`live-audio.md`,
  `srt-ingest.md`, `private-peer-mode.md`, `support-operation.md`,
  `timeshift.md`);
- `docs/native-api.md` and protocol compatibility notes;
- new, renamed or removed `OUTPACE_*` variables and changed defaults;
- new optional build features (for example SRT) or runtime tools (FFmpeg);
- changes to `outpace healthcheck` or listener semantics.

## 2. Pin the new release digest

Use a release tag (`X.Y.Z`) multi-arch index digest, never an `edge` or
`sha-<commit>` tag (those are amd64-only and break ARM builds). Update the
`FROM ghcr.io/outpace-stream/outpace-engine@sha256:...` line in
`images/outpace/Dockerfile` and the version/source references in `NOTICE`,
`images/outpace/NOTICE`, this documentation and `README.md`.

## 3. Update the configuration template

Compare the upstream configuration reference against
[.env.example](../../.env.example) and
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md):

- add every new operational variable with a comment, default and accepted
  values;
- remove retired variables (keep deprecated aliases only with a migration
  note);
- keep test-only variables (`OUTPACE_TEST_*`, `OUTPACE_RUN_*`,
  `OUTPACE_DHT_COMPARE_*`, `OUTPACE_CAST_LIVE`) out of the template;
- preserve the four-space/comment conventions and the existing sections.

The current template exposes all operational outpace 1.5.1 variables; do not
let it drift.

## 4. Update the supervisor only when needed

`images/outpace/outpace.sh` only depends on:

- Gluetun endpoints `/v1/vpn/status` and `/v1/portforward` (mode `on` only);
- the Gluetun mode file `/tmp/gluetun/port_forwarding` and static port file
  `/tmp/gluetun/static_port`;
- `outpace healthcheck --addr <OUTPACE_BIND> --timeout 3`;
- the integration overrides (`OUTPACE_PEER_LISTEN` in `on`/`static` modes,
  `OUTPACE_ENABLE_INBOUND=0` in `off` mode, `OUTPACE_ENABLE_PORT_MAPPING=0`).

If an upstream release changes `outpace healthcheck` or inbound/port-mapping
semantics, update the script, `healthcheck.sh` and the docs together. Avoid
duplicating upstream validation in the shell supervisor.

## 5. Validate

Follow the validation checklist in
[52 The engine image](52-engine-image.md#validation-checklist), including all
three port-forwarding modes (`on`, `static`, `off`), rotation, loss/recovery,
stale-file rejection and a multi-arch build. Also run the CI validation step
locally:

```sh
bash -n images/outpace/entrypoint.sh images/outpace/outpace.sh images/outpace/healthcheck.sh
sh -n gluetun/entrypoint.sh
cp .env.example .env
cp gluetun.env.example gluetun.env
docker compose config --quiet
```

Do not commit the concrete `.env`/`gluetun.env` created for validation.

# 54 Updating outpace

The engine binary and its configuration contract come from the official
[outpace project](https://github.com/outpace-stream/outpace-engine). The image
currently uses **1.8.0**.

## 1. Read the release notes

Review upstream changes, especially:

- `docs/configuration.md` and delegated pages (`live-audio.md`,
  `srt-ingest.md`, `private-peer-mode.md`, `support-operation.md`,
  `timeshift.md`);
- the properties/property-reference documentation and `outpace config schema`
  output (dotted paths, accepted types, live/reload/restart behavior);
- `docs/native-api.md`, release notes and protocol compatibility notes;
- new, renamed or removed `OUTPACE_*` variables and changed defaults;
- config-file/defaults-file layers (`OUTPACE_CONFIG`, `OUTPACE_DEFAULTS_FILE`)
  and runtime property APIs;
- new optional build features (for example SRT) or runtime tools (FFmpeg);
- changes to `outpace healthcheck` or listener semantics;
- new security implications, especially unauthenticated settings changes.

## 2. Pin the new release digest

Use a release tag (`X.Y.Z`) multi-arch index digest, never an `edge` or
`sha-<commit>` tag (those are amd64-only and break ARM builds). Update the
`FROM ghcr.io/outpace-stream/outpace-engine@sha256:...` line in
`images/outpace/Dockerfile` and the version/source references in `NOTICE`,
`images/outpace/NOTICE`, this documentation, `README.md` and the expected
version/assertions in `tests/image-smoke.sh`.

This image copies only `/usr/local/bin/outpace` and
`/usr/share/doc/outpace/LICENSE` from the upstream image. It does **not**
inherit the upstream image's `ENV` (`OUTPACE_DEFAULTS_FILE`,
`OUTPACE_CONFIG`) or its `/usr/share/outpace/image-defaults.toml`. The stack
sets its own binds/data directory through Compose and resolves `OUTPACE_CONFIG`
to `$OUTPACE_DATA_DIR/outpace.toml` in `images/outpace/outpace.sh`. Recheck
that contract when upstream changes its container defaults.

## 3. Update the configuration template

Compare the upstream configuration reference against
[.env.example](../../.env.example) and
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md):

- add every new operational variable with a comment, default and accepted
  values;
- document startup layers (`OUTPACE_CONFIG`, `OUTPACE_DEFAULTS_FILE`) and
  runtime property behavior where relevant, including the unauthenticated
  settings API's security impact;
- remove retired variables (keep deprecated aliases only with a migration
  note);
- keep test-only variables (`OUTPACE_TEST_*`, `OUTPACE_RUN_*`,
  `OUTPACE_DHT_COMPARE_*`, `OUTPACE_CAST_LIVE`) out of the template;
- preserve the four-space/comment conventions and the existing sections.

The current template exposes all operational outpace 1.8.0 variables; do not
let it drift. Check both `.env.example` and
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md);
the tracked template intentionally tunes some peer/store values above upstream
defaults, so keep that distinction explicit in documentation.

## 4. Update the supervisor only when needed

`images/outpace/outpace.sh` only depends on:

- Gluetun endpoints `/v1/vpn/status` and `/v1/portforward` (mode `on` only);
- the Gluetun mode file `/tmp/gluetun/port_forwarding` and static port file
  `/tmp/gluetun/static_port`;
- `outpace healthcheck --addr <OUTPACE_BIND> --timeout 3`;
- `outpace serve --config <resolved config path>` and the config path contract
  (`OUTPACE_CONFIG` else `$OUTPACE_DATA_DIR/outpace.toml`);
- the integration overrides (`OUTPACE_PEER_LISTEN` in `on`/`static` modes,
  `OUTPACE_ENABLE_INBOUND=0` in `off` mode, `OUTPACE_ENABLE_PORT_MAPPING=0`).

The supervisor deliberately does not run `outpace config check` before launch
with mode-independent variables, because valid proxy/inbound combinations
depend on the mode-specific overrides; it lets `outpace serve` validate the
effective startup configuration. Keep manual validation instructions in sync
with that behavior. If an upstream release changes `outpace healthcheck`,
config layering, or inbound/port-mapping semantics, update the script,
`healthcheck.sh` and the docs together. Avoid duplicating upstream validation
in the shell supervisor.

## 5. Validate

Follow the validation checklist in
[52 The engine image](52-engine-image.md#validation-checklist), including all
three port-forwarding modes (`on`, `static`, `off`), rotation, loss/recovery,
stale-file rejection, TOML config precedence/validation, diagnostic tool
smoke checks and a multi-arch build. Also run the CI validation step locally:

```sh
bash -n images/outpace/entrypoint.sh images/outpace/outpace.sh images/outpace/healthcheck.sh
sh -n gluetun/entrypoint.sh
cp .env.example .env
cp gluetun.env.example gluetun.env
docker compose config --quiet
bash tests/integration/run.sh
# after building the image:
bash tests/image-smoke.sh miniace-outpace:ci
```

Do not commit the concrete `.env`/`gluetun.env` created for validation.

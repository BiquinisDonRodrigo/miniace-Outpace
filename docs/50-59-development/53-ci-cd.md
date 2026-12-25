# 53 CI/CD

`.github/workflows/docker.yml` builds `images/outpace` and publishes it to
GHCR as `ghcr.io/biquinisdonrodrigo/miniace-outpace`.

## Triggers

| Event | Result |
|---|---|
| Push to `main` | Build and push `latest` + `sha-<short>` |
| Tag `vX.X.X` | Build and push `X.X.X` and `X.Y` (semver tags) |
| Pull request touching `images/outpace/**`, `docker-compose.yml`, `.env.example`, `gluetun.env.example`, `gluetun/**`, `tests/**` or the workflow | Validate and build only, no push |
| `workflow_dispatch` | Manual build |

Concurrency cancels in-progress runs for the same ref.

## Validation step

Before building, the job runs `bash tests/integration/run.sh`, which:

- checks Bash syntax of `images/outpace/entrypoint.sh`, `outpace.sh` and
  `healthcheck.sh`;
- checks POSIX shell syntax of `gluetun/entrypoint.sh`;
- copies `docker-compose.yml` and the templates into an isolated temporary
  project and runs `docker compose config --quiet`;
- runs `tests/integration/test_supervisor.py` against a local mock Gluetun
  control API and a fake outpace executable, covering modes `on`, `static`
  and `off`, config path resolution, port rotation, port loss/recovery,
  stale-port rejection and shutdown.

Provider credentials are not present in CI; template validation uses empty
provider placeholders and does not touch working `.env` files.

After the multi-arch build, CI builds the amd64 image locally and runs
`tests/image-smoke.sh`, which checks the outpace version, required diagnostic
commands, TOML validation/precedence and supervisor config resolution.

## Details

- Runs on `ubuntu-latest` with Buildx and QEMU.
- Builds and publishes a single multi-arch manifest for
  `linux/amd64`, `linux/arm64` and `linux/arm/v7`.
- Pushes with the workflow `GITHUB_TOKEN` (`packages: write`); pull
  requests never push.
- Layer cache: GitHub Actions cache (`type=gha`, `mode=max`). The amd64 smoke
  build reads the same cache and loads the image locally.
- OCI labels point back to the repository and describe the stack as the
  outpace engine plus Gluetun/VPN port supervision.
- `docker/metadata-action` creates the tags and labels.

The outpace binary is copied from its official image, so ARM builds do not
compile Rust or install Python; only the small `apt-get` layer (including the
diagnostic tools) runs under QEMU. The smoke test runs only the native amd64
image; arm64/armv7 compatibility is covered by the multi-arch build and the
manual checklist in [52 The engine image](52-engine-image.md#validation-checklist).

## Consuming the image

`docker-compose.yml` references
`ghcr.io/biquinisdonrodrigo/miniace-outpace:latest` **and** declares
`build: ./images/outpace`, so a local `docker compose build` overrides
the registry image. The package is public: pulling it requires no
authentication.

Docker automatically selects the manifest that matches the host
architecture; an ARM host pulls the arm64/armv7 variant of the same tag.

## Release checklist

1. Merge to `main`; CI publishes `latest`.
2. Tag and push: `git tag vX.Y.Z && git push origin vX.Y.Z`; CI publishes
   `X.Y.Z` and `X.Y`.
3. Optionally pin the new version in `docker-compose.yml` comments.
4. When bumping the outpace digest in the Dockerfile, follow
   [54 Updating outpace](54-updating-outpace.md).

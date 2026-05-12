# lakekeeper-el9

Repackaged Lakekeeper (Iceberg REST catalog) for AlmaLinux 9 / RHEL 9 /
UBI 9. Companion to `kingfadzi/cube-el9`, `kingfadzi/lightdash-el9`,
and `kingfadzi/trino-el9` — same vendoring pattern.

## What this is

Lakekeeper is an open-source implementation of the Iceberg REST Catalog
spec, written in Rust. It speaks the same REST API that Unity Catalog
3.0+, Apache Polaris, and AWS Glue's Iceberg REST endpoint implement —
so engines (Trino, Spark, Databricks, Snowflake) can read the same
Iceberg tables through any of those catalogs interchangeably.

This repo doesn't fork or modify Lakekeeper. It just **repackages** the
upstream Linux x86_64 binary into our `<name>-vX.Y.Z-el9.tar.gz`
release naming and wraps it in a slim Dockerfile we control. The
release tarball contents are byte-identical to upstream's
`lakekeeper-x86_64-unknown-linux-gnu.tar.gz`.

Why the wrapping:
- on-prem can't pull from public Docker Hub
- the runtime image base must be a UBI 9 / RHEL 9 mirror image
- we keep the build pattern symmetric with cube-el9 / lightdash-el9 / trino-el9

## Lab — cut a release

```bash
LAKEKEEPER_VERSION=0.11.6 ./build/build-release.sh
```

Takes ~30 seconds (~63 MB download). Produces:

- GitHub release `lakekeeper-v0.11.6-el9` with
  `lakekeeper-0.11.6-el9.tar.gz` + `SHA256SUMS`.
- Image `docker.butterflycluster.com/lakekeeper/lakekeeper:0.11.6-el9`.

```bash
SKIP_PUSH=1    LAKEKEEPER_VERSION=0.11.6 ./build/build-release.sh
SKIP_RELEASE=1 LAKEKEEPER_VERSION=0.11.6 ./build/build-release.sh
```

## Smoke test

The bundled `docker-compose.yml` brings up Lakekeeper + a one-shot
Postgres. To exercise it on devbox01:

```bash
docker compose run --rm --profile migrate lakekeeper-migrate
docker compose up -d lakekeeper
curl http://localhost:8181/health
```

## Configuration

Lakekeeper reads everything from env vars (`LAKEKEEPER__*` namespace).
The image bakes in **nothing** — the consuming compose (or this repo's
`docker-compose.yml` for smoke testing) is responsible for passing them.

Most relevant:

| Var | Purpose |
|---|---|
| `LAKEKEEPER__PG_HOST_R` / `_W` | Postgres host (read / write split if you want) |
| `LAKEKEEPER__PG_PORT` | Postgres port |
| `LAKEKEEPER__PG_USER` | Postgres user with full privs on the database |
| `LAKEKEEPER__PG_PASSWORD` | Postgres password |
| `LAKEKEEPER__PG_DATABASE` | Postgres database name |
| `LAKEKEEPER__BIND_IP` | Listen address (default `127.0.0.1`; use `0.0.0.0` in containers) |
| `LAKEKEEPER__BASE_URI` | Public base URI of the catalog, for response URLs |

See the upstream docs at https://docs.lakekeeper.io for the full set.

## File map

| Path | Purpose |
|---|---|
| `Dockerfile.runtime` | Slim image: EL9 base + lakekeeper binary from our GH release |
| `build/build-release.sh` | Download upstream + repackage + GH release + image build |
| `docker-compose.yml` | Standalone lakekeeper + postgres for smoke testing |
| `BUILD.md` | Detailed build / release / troubleshoot notes |

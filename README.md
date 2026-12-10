# github-runner

A self-hosted [GitHub Actions runner](https://github.com/actions/runner) in a Docker container,
run with Docker Compose. One stack per host; amd64 and arm64 hosts use the same files.

Image: `ghcr.io/blueblux/github-runner` (`linux/amd64`, `linux/arm64`).

- Actions runner 2.338.2, running as the unprivileged user `runner` (uid 1001, no sudo).
- Tools from Ubuntu 24.04's apt: git, jq, gh, ffmpeg/ffprobe, python3, curl, tar, zip/unzip, xz,
  plus libatomic1 (needed by Node.js-based installers such as pnpm's).
- The system libraries and fonts [Playwright](https://playwright.dev) 1.63.0 needs to run
  Chromium. The browser itself and Node.js are not on the image's `PATH`: jobs set up Node and
  run `playwright install chromium`, without `--with-deps` (that needs root).
- [AWS CLI v2](https://docs.aws.amazon.com/cli/) 2.43.6 (`aws`), checked against a pinned sha256
  taken from the signed release zips. No credentials are baked in: jobs supply them, e.g. with
  `aws-actions/configure-aws-credentials` or `AWS_*` environment variables.
- PostgreSQL 19 client (`psql`, `pg_dump`, `pg_restore`) from the
  [PGDG apt repository](https://wiki.postgresql.org/wiki/Apt), which works with servers up to 19.
- [yq](https://github.com/mikefarah/yq) 4.48.1 (mikefarah's Go yq; Ubuntu's `yq` package is a
  different, incompatible tool). The runner and yq downloads are checked against a pinned
  sha256.
- **No Docker.** Neither the daemon nor the CLI is in the image, and the host's Docker socket is
  never mounted. Jobs that build or run containers belong on GitHub-hosted runners.
- Persistent registration: the runner registers once and keeps its credentials in `./state`, so
  it survives restarts, image upgrades and container recreation.
- Memory-capped: the container gets a hard memory limit with no extra swap, and is the first
  thing the kernel kills if the host runs out of memory.

## Quick start

On the host, in an empty directory:

```bash
curl -fsSLO https://raw.githubusercontent.com/blueblux/github-runner/main/compose.yaml
curl -fsSL -o .env https://raw.githubusercontent.com/blueblux/github-runner/main/compose.env.example
# Edit .env: set RUNNER_URL and RUNNER_NAME.
install -d -m 700 -o 1001 -g 1001 state
docker compose pull
docker compose run --rm runner configure   # paste a registration token
docker compose up -d
```

`configure` prints where to get the token (`<RUNNER_URL>/settings/actions/runners/new`) and reads
it without echoing. It registers with the default labels (`self-hosted`, `Linux`, `X64` or
`ARM64`) and `--replace`, so reusing an existing runner name takes over that registration.

Target the runner in a workflow by architecture:

```yaml
runs-on: [self-hosted, X64]    # or [self-hosted, ARM64]
```

## Configuration

Set in `.env` next to `compose.yaml` (see [`compose.env.example`](compose.env.example)):

| Variable | Required | Default | Meaning |
|----------|----------|---------|---------|
| `RUNNER_URL` | yes | | Organization (`https://github.com/<org>`) or repository (`https://github.com/<owner>/<repo>`) URL |
| `RUNNER_NAME` | yes | | Unique runner name, e.g. `<host>-x64` |
| `RUNNER_MEMORY` | no | `2g` | Hard memory limit (Compose size, e.g. `768m`); swap is not added on top |
| `RUNNER_IMAGE_TAG` | no | `latest` | Image tag; pin `sha-<commit>` for a fixed build |

## Operation

- Logs: `docker compose logs -f runner`. A registered, idle runner logs `Listening for Jobs`.
- Upgrade: `docker compose pull && docker compose up -d`. The runner runs with
  `--disableupdate`, so GitHub stops sending it jobs once its version is too old; pull a newer
  image before that. Check that it is not running a job first
  (`docker compose exec runner pgrep -f Runner.Worker` prints nothing when idle).
- Re-register or rename (GitHub cannot rename a runner): `docker compose down`,
  `rm -f state/.runner state/.credentials*`, delete the runner in GitHub's settings, set the new
  `RUNNER_NAME`, then run `configure` again.
- Move to another host: copy `.env` and `state/` (same owner and mode). Stop the old host first,
  so the registration runs in only one place.
- The job workspace (`runner-work` volume) persists between jobs; the runner is not ephemeral.

## Security

- `state/.credentials_rsaparams` is the runner's private key. Keep `state/` mode 700, owned by
  uid 1001, and out of backups you would not trust with a credential.
- Jobs run in an unprivileged container without access to the host's Docker daemon or other
  containers, but a container is not a strong boundary against hostile code. Run only trusted
  workflows: do not attach this runner to public repositories, where pull requests from forks
  could run code on it.

## Building

Each push to `main` builds both platforms natively on GitHub-hosted runners (no emulation) and
publishes `latest` and `sha-<commit>`; pull requests build and smoke-test only. See
[`.github/workflows/image.yml`](.github/workflows/image.yml).

To build locally:

```bash
docker build -t github-runner:local .
```

To bump the runner or yq, change the version and both of its sha256 `ARG`s in the
[`Dockerfile`](Dockerfile) (from the release's asset digests).

To bump Playwright, set the `PLAYWRIGHT_VERSION` `ARG` in the [`Dockerfile`](Dockerfile) to the
version the consuming repositories pin, and update the version in this README. The build installs
that version's Chromium libraries using a Node.js image pinned by tag and digest, mounted only
for that step.

## License

[MIT](LICENSE)

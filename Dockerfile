# Self-hosted GitHub Actions runner: unprivileged, no Docker, with git, jq, yq, gh, AWS CLI, psql,
# ffmpeg and the system libraries Playwright's Chromium needs (jobs have no sudo to install them).
# Builds natively for linux/amd64 and linux/arm64. gh and ffmpeg come from Ubuntu's apt; the
# runner, yq and AWS CLI v2 are pinned releases: bump a version together with both of its sha256
# values (runner and yq: the release's asset digests; AWS CLI: sha256sum of the zips after
# checking their .sig with the AWS CLI Team key, FB5DB77FD5C118B80511ADA8A6310ACC4672475C).
# The PostgreSQL client comes from the PGDG apt repository (pgdg.asc is its signing key,
# B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8): keep PG_CLIENT_MAJOR at or above the newest server
# jobs talk to, since pg_dump refuses newer servers.
# Node is only mounted into the one step that installs those libraries; it is not in the image.
FROM node:24-slim@sha256:873f586f3794f52281bd039bf02c048a0be08fde619338f9941bad1eb6b34530 AS node

FROM ubuntu:24.04

LABEL org.opencontainers.image.source=https://github.com/blueblux/github-runner \
  org.opencontainers.image.description="Unprivileged self-hosted GitHub Actions runner with git, jq, yq, gh, AWS CLI, PostgreSQL client, ffmpeg and Playwright Chromium system libraries" \
  org.opencontainers.image.licenses=MIT

ARG TARGETARCH
ARG RUNNER_VERSION=2.338.2
ARG RUNNER_SHA256_AMD64=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40
ARG RUNNER_SHA256_ARM64=670adb2f268fe21dcbb58b3db0e0aa9d5b3bddfe2c651481336e561ff86de945
ARG YQ_VERSION=4.48.1
ARG YQ_SHA256_AMD64=99df6047f5b577a9d25f969f7c3823ada3488de2e2115b30a0abb10d9324fd9f
ARG YQ_SHA256_ARM64=0e46b5b926a9e57c526fa2bd8f8e38b7e17fbf6e2403ff1741f3b268e3363a9e
ARG AWSCLI_VERSION=2.43.6
ARG AWSCLI_SHA256_AMD64=c435cfde7e21708fb004da4e8cf18b6bb0a2b1da8069f542df5a62627759d794
ARG AWSCLI_SHA256_ARM64=c42638d9089dccc1ff2cec9c3aa7cd8559a557b37b0c5f7e9c997b46788b29e3
# Must match the Playwright version the consuming repositories pin.
ARG PLAYWRIGHT_VERSION=1.63.0
ARG PG_CLIENT_MAJOR=19

SHELL ["/bin/bash", "-Eeuo", "pipefail", "-c"]

RUN --mount=type=bind,source=apt-mirror.sh,target=/tmp/apt-mirror.sh \
  . /tmp/apt-mirror.sh \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl ffmpeg gh git gzip jq libatomic1 python3 tar unzip xz-utils zip \
  && rm -rf /var/lib/apt/lists/*

COPY --chmod=0644 pgdg.asc /usr/share/keyrings/pgdg.asc
RUN --mount=type=bind,source=apt-mirror.sh,target=/tmp/apt-mirror.sh \
  printf '%s\n' 'Types: deb' 'URIs: https://apt.postgresql.org/pub/repos/apt' \
    'Suites: noble-pgdg' 'Components: main' 'Signed-By: /usr/share/keyrings/pgdg.asc' \
    >/etc/apt/sources.list.d/pgdg.sources \
  && . /tmp/apt-mirror.sh \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    "postgresql-client-${PG_CLIENT_MAJOR}" \
  && rm -rf /var/lib/apt/lists/*

RUN --mount=type=bind,source=apt-mirror.sh,target=/tmp/apt-mirror.sh \
  case "$TARGETARCH" in \
      amd64) runner_arch=x64 runner_sha=$RUNNER_SHA256_AMD64 yq_sha=$YQ_SHA256_AMD64 \
        aws_arch=x86_64 aws_sha=$AWSCLI_SHA256_AMD64 ;; \
      arm64) runner_arch=arm64 runner_sha=$RUNNER_SHA256_ARM64 yq_sha=$YQ_SHA256_ARM64 \
        aws_arch=aarch64 aws_sha=$AWSCLI_SHA256_ARM64 ;; \
      *) echo "unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac \
  && curl -fsSL --retry 3 -o /tmp/runner.tar.gz \
    "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-${runner_arch}-${RUNNER_VERSION}.tar.gz" \
  && echo "$runner_sha  /tmp/runner.tar.gz" | sha256sum -c - \
  && mkdir -p /opt/actions-runner \
  && tar -xzf /tmp/runner.tar.gz -C /opt/actions-runner \
  && . /tmp/apt-mirror.sh \
  && /opt/actions-runner/bin/installdependencies.sh \
  && curl -fsSL --retry 3 -o /usr/local/bin/yq \
    "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${TARGETARCH}" \
  && echo "$yq_sha  /usr/local/bin/yq" | sha256sum -c - \
  && chmod 0755 /usr/local/bin/yq \
  && curl -fsSL --retry 3 -o /tmp/awscli.zip \
    "https://awscli.amazonaws.com/awscli-exe-linux-${aws_arch}-${AWSCLI_VERSION}.zip" \
  && echo "$aws_sha  /tmp/awscli.zip" | sha256sum -c - \
  && unzip -q /tmp/awscli.zip -d /tmp/awscli \
  && /tmp/awscli/aws/install --install-dir /usr/local/aws-cli --bin-dir /usr/local/bin \
  && aws --version \
  && rm -rf /tmp/runner.tar.gz /tmp/awscli.zip /tmp/awscli /var/lib/apt/lists/*

RUN --mount=type=bind,from=node,source=/usr/local,target=/opt/node \
  --mount=type=bind,source=apt-mirror.sh,target=/tmp/apt-mirror.sh \
  . /tmp/apt-mirror.sh \
  && PATH="/opt/node/bin:$PATH" npm_config_cache=/tmp/npm-cache DEBIAN_FRONTEND=noninteractive \
    npx -y "playwright@${PLAYWRIGHT_VERSION}" install-deps chromium \
  && rm -rf /tmp/npm-cache /tmp/node-compile-cache /var/lib/apt/lists/*

RUN useradd --create-home --uid 1001 --shell /bin/bash runner \
  && install -d -o runner -g runner /state /work \
  && chown -R runner:runner /opt/actions-runner

COPY --chmod=0755 entrypoint.sh /usr/local/bin/github-runner

USER runner
WORKDIR /opt/actions-runner
ENTRYPOINT ["/usr/local/bin/github-runner"]
CMD ["run"]

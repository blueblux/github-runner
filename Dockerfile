# Self-hosted GitHub Actions runner: unprivileged, no Docker, with git, jq, yq and gh.
# Builds natively for linux/amd64 and linux/arm64. Bump a version together with
# both of its sha256 values (from the release's asset digests).
FROM ubuntu:24.04

LABEL org.opencontainers.image.source=https://github.com/blueblux/github-runner \
  org.opencontainers.image.description="Unprivileged self-hosted GitHub Actions runner with git, jq, yq and gh" \
  org.opencontainers.image.licenses=MIT

ARG TARGETARCH
ARG RUNNER_VERSION=2.338.2
ARG RUNNER_SHA256_AMD64=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40
ARG RUNNER_SHA256_ARM64=670adb2f268fe21dcbb58b3db0e0aa9d5b3bddfe2c651481336e561ff86de945
ARG YQ_VERSION=4.48.1
ARG YQ_SHA256_AMD64=99df6047f5b577a9d25f969f7c3823ada3488de2e2115b30a0abb10d9324fd9f
ARG YQ_SHA256_ARM64=0e46b5b926a9e57c526fa2bd8f8e38b7e17fbf6e2403ff1741f3b268e3363a9e
ARG GH_VERSION=2.105.0
ARG GH_SHA256_AMD64=79e7ab5db738c48777b696e374f8b428f0647debfb424f44d2f426370407fe2f
ARG GH_SHA256_ARM64=b1278c75107423d818f1937fd92cafc9e5e9b606631568f68d7fb816f5885a02

SHELL ["/bin/bash", "-Eeuo", "pipefail", "-c"]

RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl git gzip jq libatomic1 python3 tar unzip xz-utils zip \
  && rm -rf /var/lib/apt/lists/*

RUN case "$TARGETARCH" in \
      amd64) runner_arch=x64 runner_sha=$RUNNER_SHA256_AMD64 yq_sha=$YQ_SHA256_AMD64 gh_sha=$GH_SHA256_AMD64 ;; \
      arm64) runner_arch=arm64 runner_sha=$RUNNER_SHA256_ARM64 yq_sha=$YQ_SHA256_ARM64 gh_sha=$GH_SHA256_ARM64 ;; \
      *) echo "unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac \
  && curl -fsSL --retry 3 -o /tmp/runner.tar.gz \
    "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-${runner_arch}-${RUNNER_VERSION}.tar.gz" \
  && echo "$runner_sha  /tmp/runner.tar.gz" | sha256sum -c - \
  && mkdir -p /opt/actions-runner \
  && tar -xzf /tmp/runner.tar.gz -C /opt/actions-runner \
  && /opt/actions-runner/bin/installdependencies.sh \
  && curl -fsSL --retry 3 -o /usr/local/bin/yq \
    "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${TARGETARCH}" \
  && echo "$yq_sha  /usr/local/bin/yq" | sha256sum -c - \
  && chmod 0755 /usr/local/bin/yq \
  && curl -fsSL --retry 3 -o /tmp/gh.tar.gz \
    "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${TARGETARCH}.tar.gz" \
  && echo "$gh_sha  /tmp/gh.tar.gz" | sha256sum -c - \
  && tar -xzf /tmp/gh.tar.gz -C /tmp \
  && install -m 0755 "/tmp/gh_${GH_VERSION}_linux_${TARGETARCH}/bin/gh" /usr/local/bin/gh \
  && rm -rf /tmp/runner.tar.gz /tmp/gh.tar.gz "/tmp/gh_${GH_VERSION}_linux_${TARGETARCH}" /var/lib/apt/lists/*

RUN useradd --create-home --uid 1001 --shell /bin/bash runner \
  && install -d -o runner -g runner /state /work \
  && chown -R runner:runner /opt/actions-runner

# Static ffmpeg and ffprobe builds (https://github.com/wader/static-ffmpeg), pinned by index digest.
COPY --from=mwader/static-ffmpeg:9.1@sha256:dd09509d8c2152bfa601c8c20e3dd166bde906d37951b9f7e8bbd922267f5ac9 /ffmpeg /ffprobe /usr/local/bin/

COPY --chmod=0755 entrypoint.sh /usr/local/bin/github-runner

USER runner
WORKDIR /opt/actions-runner
ENTRYPOINT ["/usr/local/bin/github-runner"]
CMD ["run"]

#!/usr/bin/env bash
# configure: register this runner once (prompts for a registration token).
# run:       start the registered runner.
# Registration files live in /state so they survive container recreation and image upgrades.
set -Eeuo pipefail

cd /opt/actions-runner
state_files=(.runner .credentials .credentials_rsaparams)

case "${1:-run}" in
  configure)
    if [[ -f /state/.runner ]]; then
      echo "Already registered ($(jq -r .agentName /state/.runner)). Empty ./state to re-register." >&2
      exit 1
    fi
    if [[ ! -w /state ]]; then
      echo "./state is not writable by uid $(id -u). On the host: install -d -m 700 -o 1001 -g 1001 state" >&2
      exit 1
    fi
    : "${RUNNER_URL:?Set RUNNER_URL}" "${RUNNER_NAME:?Set RUNNER_NAME}"
    echo "Get a registration token from: ${RUNNER_URL}/settings/actions/runners/new"
    read -rsp "Registration token: " token
    echo
    [[ -n "$token" ]] || { echo "Registration token is required." >&2; exit 1; }
    ./config.sh \
      --url "$RUNNER_URL" \
      --token "$token" \
      --name "$RUNNER_NAME" \
      --work /work \
      --unattended \
      --disableupdate \
      --replace
    unset token
    cp "${state_files[@]}" /state/
    echo "Registered ${RUNNER_NAME}. Start it with: docker compose up -d"
    ;;
  run)
    if [[ ! -f /state/.runner ]]; then
      echo "Runner is not registered. Run: docker compose run --rm runner configure" >&2
      exit 1
    fi
    cp "${state_files[@]/#//state/}" .
    exec ./run.sh
    ;;
  *)
    exec "$@"
    ;;
esac

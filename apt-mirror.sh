# Sourced by each Dockerfile step that uses apt: `. /tmp/apt-mirror.sh`. Fetches the package index
# from the default Ubuntu mirror or, when that fails, from a fallback serving the same signed
# archive, and fails the step if none works. The chosen mirror and the strict settings also apply to
# apt run by installers later in the step; both are undone when the step's shell exits.
case $(dpkg --print-architecture) in
  amd64) apt_fallbacks=(http://azure.archive.ubuntu.com/ubuntu/ http://mirrors.edge.kernel.org/ubuntu/) ;;
  arm64) apt_fallbacks=(http://azure.ports.ubuntu.com/ubuntu-ports/ http://mirrors.ocf.berkeley.edu/ubuntu-ports/) ;;
  *) echo "apt-mirror: unsupported architecture" >&2; exit 1 ;;
esac
apt_sources=/etc/apt/sources.list.d/ubuntu.sources
apt_conf=/etc/apt/apt.conf.d/99build-mirror
cp "$apt_sources" /tmp/ubuntu.sources.orig
trap 'cp /tmp/ubuntu.sources.orig "$apt_sources"; rm -f /tmp/ubuntu.sources.orig "$apt_conf"' EXIT
# Without Error-Mode, apt-get update exits 0 even when it could not fetch any index.
printf '%s\n' 'APT::Update::Error-Mode "any";' 'Acquire::Retries "2";' \
  'Acquire::http::Timeout "15";' >"$apt_conf"
apt_ready=
for apt_mirror in default "${apt_fallbacks[@]}"; do
  [[ $apt_mirror == default ]] || sed -i "s|^URIs: .*|URIs: $apt_mirror|" "$apt_sources"
  # The cap keeps a dead mirror, which apt retries address by address, from using up the job.
  if timeout 60 apt-get update; then apt_ready=1; break; fi
  echo "apt-mirror: apt-get update failed with the $apt_mirror mirror" >&2
done
[[ $apt_ready ]] || { echo "apt-mirror: no Ubuntu mirror is reachable" >&2; exit 1; }

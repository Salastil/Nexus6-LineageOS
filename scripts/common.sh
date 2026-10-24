# shellcheck shell=bash disable=SC2034
# Shared setup for the build scripts. Sourced, not executed.
#
# Inputs (environment):
#   NEXUS6_PROFILE   profile name from profiles/ (default: lineage-20.0)
#   NEXUS6_WORKDIR   work directory holding sources, caches and output
#   NEXUS6_JOBS      parallel jobs for sync/build (default: nproc)
#   CCACHE_SIZE      ccache size limit (default: 50G)

set -euo pipefail

NEXUS6_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEXUS6_PROFILE="${NEXUS6_PROFILE:-lineage-20.0}"
NEXUS6_WORKDIR="${NEXUS6_WORKDIR:-/work}"
NEXUS6_JOBS="${NEXUS6_JOBS:-$(nproc)}"

DEVICE=shamu
VENDOR=motorola

log()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARNING:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

profile_file="${NEXUS6_REPO}/profiles/${NEXUS6_PROFILE}.conf"
[[ -f "${profile_file}" ]] || die "unknown profile '${NEXUS6_PROFILE}' (see profiles/)"
# shellcheck source=/dev/null
source "${profile_file}"
: "${LINEAGE_BRANCH:?profile must set LINEAGE_BRANCH}"
: "${LOCAL_MANIFEST:?profile must set LOCAL_MANIFEST}"
: "${BLOB_SOURCE:?profile must set BLOB_SOURCE}"

SRC_DIR="${NEXUS6_WORKDIR}/src/${LINEAGE_BRANCH}"
CACHE_DIR="${NEXUS6_WORKDIR}/cache"
ARTIFACTS_DIR="${NEXUS6_WORKDIR}/artifacts/${NEXUS6_PROFILE}"

export HOME="${HOME:-${NEXUS6_WORKDIR}/home}"
mkdir -p "${HOME}" "${CACHE_DIR}"

# repo refuses to run without a git identity; set a neutral one if the user
# has not configured their own.
if ! git config --global user.email >/dev/null; then
    git config --global user.email "nexus6-builder@localhost"
    git config --global user.name "Nexus 6 builder"
fi
git config --global color.ui false

export USE_CCACHE=1
export CCACHE_EXEC="${CCACHE_EXEC:-$(command -v ccache || true)}"
export CCACHE_DIR="${CCACHE_DIR:-${NEXUS6_WORKDIR}/ccache}"
mkdir -p "${CCACHE_DIR}"

if [[ "${PROFILE_STATUS:-}" == experimental ]]; then
    warn "profile ${NEXUS6_PROFILE} is EXPERIMENTAL and is not expected to build as-is (docs/PORTING.md)."
fi

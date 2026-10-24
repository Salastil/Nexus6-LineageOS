#!/usr/bin/env bash
# Initialise and sync the LineageOS source tree for the selected profile,
# install the shamu local manifest, then apply any patches in
# patches/<branch>/.
#
# Set NEXUS6_FULL_HISTORY=1 to clone full git history (default is depth 1,
# which saves roughly half the disk space).

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

log "Profile ${NEXUS6_PROFILE}: ${PROFILE_DESC}"
log "Source tree: ${SRC_DIR}"
mkdir -p "${SRC_DIR}"
cd "${SRC_DIR}" || exit 1

depth_args=(--depth=1)
[[ "${NEXUS6_FULL_HISTORY:-0}" == 1 ]] && depth_args=()

if [[ ! -d .repo ]]; then
    log "repo init (${LINEAGE_BRANCH})"
    repo init -u https://github.com/LineageOS/android.git -b "${LINEAGE_BRANCH}" \
        --git-lfs "${depth_args[@]}" </dev/null
else
    log "repo already initialised; switching manifest branch to ${LINEAGE_BRANCH}"
    repo init -b "${LINEAGE_BRANCH}" </dev/null
fi

mkdir -p .repo/local_manifests
install -m 0644 "${NEXUS6_REPO}/manifests/${LOCAL_MANIFEST}" .repo/local_manifests/nexus6-shamu.xml

log "repo sync (-j${NEXUS6_JOBS}); the first sync downloads 100+ GB"
repo sync -c -j"${NEXUS6_JOBS}" --force-sync --no-clone-bundle --no-tags

"${NEXUS6_REPO}/scripts/apply-patches.sh"

log "Sync complete."

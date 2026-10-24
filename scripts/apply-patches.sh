#!/usr/bin/env bash
# Apply local patches on top of the synced tree.
#
# Layout: patches/<lineage-branch>/<project path>/NNNN-*.patch
#   e.g.  patches/lineage-23.2/device/moto/shamu/0001-fix-foo.patch
#
# Patches are applied with `git am` on a local branch named nexus6-patches,
# recreated from the manifest revision each time, so re-running is safe.

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

patch_root="${NEXUS6_REPO}/patches/${LINEAGE_BRANCH}"
if [[ ! -d "${patch_root}" ]]; then
    log "No patches for ${LINEAGE_BRANCH}"
    exit 0
fi

# Every directory directly containing *.patch files is a project path.
mapfile -t projects < <(find "${patch_root}" -name '*.patch' -printf '%h\n' | sort -u)
if [[ ${#projects[@]} -eq 0 ]]; then
    log "No patches for ${LINEAGE_BRANCH}"
    exit 0
fi

for dir in "${projects[@]}"; do
    project="${dir#"${patch_root}"/}"
    target="${SRC_DIR}/${project}"
    [[ -d "${target}/.git" || -f "${target}/.git" ]] || die "patch target ${project} is not a synced project"

    log "Patching ${project}"
    # repo points m/<manifest branch> at the revision the manifest asks for.
    base="$(git -C "${target}" rev-parse --verify -q "m/${LINEAGE_BRANCH}")" \
        || die "cannot find manifest revision m/${LINEAGE_BRANCH} in ${project}"
    git -C "${target}" am --abort >/dev/null 2>&1 || true
    git -C "${target}" checkout -q -B nexus6-patches "${base}"
    git -C "${target}" am -q --3way "${dir}"/*.patch \
        || die "patches in ${project} failed to apply; resolve in ${target} and refresh the patch files"
done

log "Patches applied."

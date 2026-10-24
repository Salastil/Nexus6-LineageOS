#!/usr/bin/env bash
# Build the flashable LineageOS zip and recovery image for shamu, then copy
# them with checksums to artifacts/<profile>/<timestamp>/.
#
#   NEXUS6_VARIANT   user | userdebug (default) | eng
#   CCACHE_SIZE      ccache size limit (default 50G)

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

variant="${NEXUS6_VARIANT:-userdebug}"
vendor_mk="${SRC_DIR}/vendor/${VENDOR}/${DEVICE}/${DEVICE}-vendor.mk"

[[ -f "${SRC_DIR}/build/envsetup.sh" ]] || die "no source tree at ${SRC_DIR}; run sync first"
[[ -f "${vendor_mk}" ]] || die "vendor blobs missing (${vendor_mk}); run blobs first"

ccache -M "${CCACHE_SIZE:-50G}" >/dev/null

cd "${SRC_DIR}" || exit 1
log "Building ${NEXUS6_PROFILE} (${variant}) with -j${NEXUS6_JOBS}"

# envsetup.sh and lunch are not written for `set -u`.
set +u
# shellcheck source=/dev/null
source build/envsetup.sh
breakfast "${DEVICE}" "${variant}"
set -u

m -j"${NEXUS6_JOBS}" bacon

out="${SRC_DIR}/out/target/product/${DEVICE}"
zip="$(find "${out}" -maxdepth 1 -name "lineage-*-${DEVICE}.zip" -printf '%T@ %p\n' | sort -n | tail -n1 | cut -d" " -f2-)"
[[ -n "${zip}" ]] || die "build finished but no lineage-*-${DEVICE}.zip found in ${out}"

dest="${ARTIFACTS_DIR}/$(date +%Y%m%d-%H%M%S)"
mkdir -p "${dest}"
cp "${zip}" "${dest}/"
for img in boot.img recovery.img; do
    [[ -f "${out}/${img}" ]] && cp "${out}/${img}" "${dest}/"
done
(cd "${dest}" && sha256sum -- * > SHA256SUMS)

log "Build artifacts:"
ls -lh "${dest}"

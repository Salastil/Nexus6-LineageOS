#!/usr/bin/env bash
# Provide the proprietary vendor blobs (vendor/motorola/shamu) for the build.
#
# BLOB_SOURCE=muppets  The local manifest already syncs TheMuppets' blob repo,
#                      so this only verifies it is present.
# BLOB_SOURCE=factory  Build the blob set from Google's final stock factory
#                      image for shamu (N6F27M, Android 7.1.1):
#   1. download and SHA-256-verify the factory image (cached)
#   2. unpack system.img without root (simg2img + debugfs)
#   3. overlay the blobs the device tree pins by hash (e.g. Widevine kanged
#      from angler) and the few files stock lacks, from TheMuppets'
#      lineage-18.1 shamu set; every pinned hash matches that set
#   4. run the device tree's own extract-files.sh against the result
#   5. check every entry in proprietary-files.txt landed in the vendor tree

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

FACTORY_ZIP=shamu-n6f27m-factory-bf5cce08.zip
FACTORY_URL="https://dl.google.com/dl/android/aosp/${FACTORY_ZIP}"
FACTORY_SHA256=bf5cce08f62344d79d5b533875c3485a03accf45bd28f45a4455154a2d83618c
MUPPETS_URL=https://github.com/TheMuppets/proprietary_vendor_motorola.git
MUPPETS_BRANCH=lineage-18.1

device_dir="${SRC_DIR}/device/moto/${DEVICE}"
vendor_dir="${SRC_DIR}/vendor/${VENDOR}/${DEVICE}"
blob_list="${device_dir}/proprietary-files.txt"

[[ -d "${device_dir}" ]] || die "${device_dir} not found; run sync first"

if [[ "${BLOB_SOURCE}" == muppets ]]; then
    [[ -f "${vendor_dir}/${DEVICE}-vendor.mk" ]] \
        || die "${vendor_dir} missing; it should have been synced from TheMuppets"
    log "Using TheMuppets blobs synced at ${vendor_dir}"
    exit 0
fi
[[ "${BLOB_SOURCE}" == factory ]] || die "unknown BLOB_SOURCE '${BLOB_SOURCE}'"

factory_dir="${CACHE_DIR}/factory"
system_dump="${factory_dir}/n6f27m-system"
muppets_dir="${CACHE_DIR}/muppets-motorola-${MUPPETS_BRANCH}"
merged="${CACHE_DIR}/blob-source-${NEXUS6_PROFILE}"
mkdir -p "${factory_dir}"

# --- 1. factory image ---------------------------------------------------------
zip_path="${factory_dir}/${FACTORY_ZIP}"
verify_zip() { echo "${FACTORY_SHA256}  ${zip_path}" | sha256sum --check --status; }
if [[ -f "${zip_path}" ]] && verify_zip; then
    log "Factory image cached: ${zip_path}"
else
    log "Downloading ${FACTORY_URL} (~970 MB)"
    curl -fL --retry 4 -o "${zip_path}.part" "${FACTORY_URL}"
    mv "${zip_path}.part" "${zip_path}"
    verify_zip || die "factory image checksum mismatch"
fi

# --- 2. unpack system.img -----------------------------------------------------
if [[ ! -f "${system_dump}/.complete" ]]; then
    log "Unpacking system.img"
    tmp="${factory_dir}/tmp"
    rm -rf "${tmp}" "${system_dump}"
    mkdir -p "${tmp}" "${system_dump}"
    unzip -p "${zip_path}" shamu-n6f27m/image-shamu-n6f27m.zip > "${tmp}/image.zip"
    unzip -p "${tmp}/image.zip" system.img > "${tmp}/system.sparse.img"
    simg2img "${tmp}/system.sparse.img" "${tmp}/system.img"
    debugfs -R "rdump / ${system_dump}" "${tmp}/system.img" 2>/dev/null
    [[ -f "${system_dump}/build.prop" ]] || die "system.img extraction failed"
    rm -rf "${tmp}"
    touch "${system_dump}/.complete"
fi

# --- 3. TheMuppets lineage-18.1 shamu blobs (sparse, shallow) -----------------
if [[ ! -d "${muppets_dir}/${DEVICE}/proprietary" ]]; then
    log "Fetching TheMuppets ${MUPPETS_BRANCH} shamu blobs"
    rm -rf "${muppets_dir}"
    git clone -q --depth 1 --filter=blob:none --sparse -b "${MUPPETS_BRANCH}" \
        "${MUPPETS_URL}" "${muppets_dir}"
    git -C "${muppets_dir}" sparse-checkout set "${DEVICE}"
fi
muppets_blobs="${muppets_dir}/${DEVICE}/proprietary"

# Parse proprietary-files.txt into "src dst hash" triples.
#   [-]src[:dst][;ARGS][|sha1[|fixup-sha1]]
parse_blob_list() {
    local line spec hash src dst
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line="${line%%#*}"
        line="${line//[[:space:]]/}"
        [[ -z "${line}" ]] && continue
        line="${line#-}"
        spec="${line%%|*}"
        hash=x
        [[ "${line}" == *"|"* ]] && { hash="${line#*|}"; hash="${hash%%|*}"; }
        spec="${spec%%;*}"
        src="${spec%%:*}"
        dst="${spec#*:}"
        printf '%s %s %s\n' "${src}" "${dst}" "${hash,,}"
    done < "${blob_list}"
}

sha1_of() { sha1sum "$1" | cut -c1-40; }

log "Assembling blob source in ${merged}"
rm -rf "${merged}"
# Hard links keep this cheap; --remove-destination below breaks the link
# before replacing a file so the cached dump is never modified.
cp -al "${system_dump}" "${merged}"
rm -f "${merged}/.complete"

overlaid=0 missing=()
while read -r src dst hash; do
    from_muppets="${muppets_blobs}/${dst}"
    if [[ "${hash}" != x ]]; then
        if [[ -f "${merged}/${dst}" && "$(sha1_of "${merged}/${dst}")" == "${hash}" ]]; then
            continue
        fi
        if [[ -f "${from_muppets}" && "$(sha1_of "${from_muppets}")" == "${hash}" ]]; then
            mkdir -p "$(dirname "${merged}/${dst}")"
            cp --remove-destination "${from_muppets}" "${merged}/${dst}"
            overlaid=$((overlaid + 1))
            continue
        fi
        warn "${dst}: no copy matches pinned sha1 ${hash}; extract-files.sh will use the stock file"
    fi
    if [[ -e "${merged}/${dst}" || -e "${merged}/${src}" ]]; then
        continue
    fi
    if [[ -f "${from_muppets}" ]]; then
        mkdir -p "$(dirname "${merged}/${dst}")"
        cp "${from_muppets}" "${merged}/${dst}"
        overlaid=$((overlaid + 1))
    else
        missing+=("${dst}")
    fi
done < <(parse_blob_list)
log "Overlaid ${overlaid} file(s) from TheMuppets ${MUPPETS_BRANCH}"
if [[ ${#missing[@]} -gt 0 ]]; then
    warn "not available from any source: ${missing[*]}"
fi

# --- 4. extract with the device tree's own tooling ----------------------------
# The stock image is odexed: extract_utils deodexes APKs/JARs with
# prebuilts/extract-tools' baksmali/smali, which needs java. Use the JDK
# shipped in the source tree unless one is already on PATH.
if ! command -v java >/dev/null; then
    jdk="$(find "${SRC_DIR}"/prebuilts/jdk -mindepth 4 -maxdepth 4 -path '*/linux-x86/bin/java' 2>/dev/null | sort -V | tail -n1)"
    [[ -n "${jdk}" ]] && PATH="$(dirname "${jdk}"):${PATH}"
fi
command -v java >/dev/null || die "java not found (expected under ${SRC_DIR}/prebuilts/jdk)"

log "Running device/moto/${DEVICE}/extract-files.sh"
(cd "${device_dir}" && ./extract-files.sh "${merged}")

# --- 5. verify ----------------------------------------------------------------
absent=()
while read -r src dst hash; do
    [[ -f "${vendor_dir}/proprietary/${dst}" ]] || absent+=("${dst}")
done < <(parse_blob_list)
if [[ ${#absent[@]} -gt 0 ]]; then
    die "missing from ${vendor_dir}: ${absent[*]}"
fi
# An APK/JAR that was odexed in stock but has no classes.dex now means
# deodexing failed, and it would crash at runtime. (Some stock APKs, such as
# MotoSignatureApp, are resource-only and never had code.)
no_dex=()
while IFS= read -r -d '' pkg; do
    unzip -l "${pkg}" 'classes*.dex' >/dev/null 2>&1 && continue
    name="$(basename "${pkg%.*}")"
    if [[ -n "$(find "${system_dump}" -name "${name}.odex" -print -quit)" ]]; then
        no_dex+=("${pkg#"${vendor_dir}"/proprietary/}")
    fi
done < <(find "${vendor_dir}/proprietary" \( -name '*.apk' -o -name '*.jar' \) -print0)
if [[ ${#no_dex[@]} -gt 0 ]]; then
    die "deodexing failed, no classes.dex in: ${no_dex[*]}"
fi
[[ -f "${vendor_dir}/${DEVICE}-vendor.mk" ]] || die "extract-files.sh did not generate ${DEVICE}-vendor.mk"

rm -rf "${merged}"
log "All $(parse_blob_list | wc -l) blobs extracted to ${vendor_dir}"

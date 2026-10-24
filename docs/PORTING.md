# Porting shamu to newer LineageOS (lineage-23.2)

The `lineage-23.2` profile is a **starting point**, not a working build. It
syncs LineageOS 23.2 (Android 16) with the newest shamu sources that exist
(rootfan's `los-20.0` device tree and kernel). It also restores the legacy
Qualcomm HALs that LineageOS has removed since then. This page lists what
is known to be in the way and the workflow for fixing it.

## Known gaps (checked against upstream)

| Area | Situation | What the profile does |
|---|---|---|
| Device tree / kernel | Newest shamu sources are rootfan `los-20.0` (Android 13, last commit Nov 2023). | Uses them as the base. |
| `hardware/qcom/display` | Commented out of the 23.x manifest. | Restores rootfan's msm8084 fork (`los-20.0`). |
| `hardware/qcom/gps`, `hardware/qcom/media` | Commented out of the 23.x manifest. msm8084 code deleted after `lineage-22.0`. | Restores them at `lineage-22.0`. |
| `hardware/qcom/audio` | Still in 23.x, but converted to `Android.bp` and its msm8084 build support is gone. | Overrides it to `lineage-22.0`. |
| Kernel | 3.10.108 with backported eBPF/binder features for Android 13. | Unchanged. Newer framework requirements may need more backports. |
| CPU | 32-bit-only ARMv7 (Krait). | Unchanged. Confirm the branch still supports `TARGET_ARCH := arm`-only products. |

Likely first failures, in rough build order: removed or renamed make
variables in `BoardConfig.mk`/`device.mk`, VINTF compatibility-matrix
errors from HIDL HAL versions in `manifest.xml` that Android 16 no longer
accepts, then compile errors in the restored HALs and in sepolicy.

## Suggested approach

1. Make sure the `lineage-20.0` profile builds and boots first, so you have
   a known-good baseline.
2. Consider stepping through intermediate versions (lineage-21.0, 22.x).
   The HALs still exist there, and each step is smaller. To add a profile,
   copy `profiles/lineage-23.2.conf` and `manifests/lineage-23.2.xml`,
   change the branch, and drop overrides the branch doesn't need.
3. Iterate:

   ```sh
   ./nexus6 -p lineage-23.2 sync
   ./nexus6 -p lineage-23.2 blobs
   ./nexus6 -p lineage-23.2 shell
   # inside: source build/envsetup.sh && breakfast shamu && m bacon
   ```

## Keeping fixes: patches/

Commit fixes in the synced project, then export them into this repository:

```sh
# inside ./nexus6 shell, e.g. for the device tree
cd device/moto/shamu
git commit -am "shamu: fix build on lineage-23.2"
git format-patch m/lineage-23.2 -o /work/patches-out
```

On the host, copy the files from `<workdir>/patches-out/` into
`patches/lineage-23.2/device/moto/shamu/` in this repository (the container
mounts this repository read-only). Every `./nexus6 sync`
re-applies `patches/<branch>/<project path>/*.patch` with `git am` on a
fresh `nexus6-patches` branch. Once the changes grow large, fork the repo
on GitHub and point the local manifest at your fork instead.

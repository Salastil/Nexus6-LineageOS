# Nexus 6 (shamu) LineageOS build environment

A reproducible, Docker-based environment that builds a flashable LineageOS
image for the Motorola Nexus 6 (`shamu`). It includes the kernel, device
configuration, hardware HALs and proprietary vendor blobs the phone needs.

```sh
./nexus6 check          # does this machine have the disk/RAM?
./nexus6 all            # sync sources, extract blobs, build (LineageOS 20)
ls ~/nexus6-lineage/artifacts/lineage-20.0/*/   # flashable zip + recovery
```

Then follow [docs/FLASHING.md](docs/FLASHING.md).

## Which LineageOS version?

The Nexus 6 has had no official LineageOS builds since **18.1** (Android 11).
The newest LineageOS branch is **23.2** (Android 16). No Nexus 6 device tree
exists for it, so it can't be built just by picking the version. This
environment ships three profiles:

| Profile | Android | Device sources | Status |
|---|---|---|---|
| `lineage-20.0` **(default)** | 13 | Community ([rootfan](https://github.com/rootfan/android_device_moto_shamu/tree/los-20.0)): device tree, 3.10 kernel with eBPF backports, msm8084 display HAL | Newest version with working shamu sources. Recommended. |
| `lineage-18.1` | 11 | Official LineageOS + TheMuppets blobs | Last official release. Known-good fallback. |
| `lineage-23.2` | 16 | 20.0 sources + restored legacy Qualcomm HALs | **Experimental porting base. Does not build as-is.** See [docs/PORTING.md](docs/PORTING.md). |

Pick one with `-p`, e.g. `./nexus6 -p lineage-18.1 all`. Run
`./nexus6 profiles` for the list.

### Why the latest release isn't a one-click build

Each of these was checked against the upstream repositories:

- LineageOS's own shamu device and kernel repos stop at `lineage-18.1`.
  The only newer trees are rootfan's `los-19.1` and `los-20.0` branches, last
  updated in 2023.
- LineageOS 23.x removed the legacy `hardware/qcom/{display,gps,media}`
  projects from its manifest. The msm8084 (Snapdragon 805) code in the gps and
  media HALs was deleted after `lineage-22.0`.
- The phone runs a 3.10 kernel on a 32-bit-only ARMv7 CPU. Newer Android
  releases expect newer kernel features; rootfan's kernel already needed eBPF
  backports to reach Android 13.

Getting to 23.2 means porting the device, so the environment includes a
profile and a patch workflow for that (see [docs/PORTING.md](docs/PORTING.md)).

## Requirements

- Linux x86-64 host (or a Linux VM / WSL2 with a real ext4 disk)
- **~300 GB free disk**, ideally SSD (source ~150 GB, output ~100 GB, ccache)
- **16 GB RAM minimum**, 32 GB+ recommended (add swap below 32 GB)
- Docker (or `--no-docker` on a host with the
  [LineageOS build packages](https://wiki.lineageos.org/devices/shamu/build/) installed)
- Time: the first sync downloads 100+ GB; the first build takes a few hours
  on 8+ cores. Later builds are much faster thanks to ccache.

## Usage

```
./nexus6 [-p PROFILE] [-w WORKDIR] [-j JOBS] <command>

  check      Check disk, RAM and Docker
  image      Build the Docker image (done automatically on first use)
  sync       repo init + local manifest + repo sync, then apply patches/
  blobs      Provide the proprietary vendor blobs
  build      breakfast shamu && m bacon, copy results to artifacts/
  all        sync + blobs + build
  shell      Interactive shell in the source tree, inside the container
  profiles   List profiles
```

Everything goes under the work directory (default `~/nexus6-lineage`, change
it with `-w` or `NEXUS6_WORKDIR`):

```
~/nexus6-lineage/
├── src/<branch>/          LineageOS source tree (one per branch)
├── cache/                 factory image + extracted stock system, blob cache
├── ccache/                compiler cache
├── artifacts/<profile>/<timestamp>/
│     lineage-…-UNOFFICIAL-shamu.zip, recovery.img, boot.img, SHA256SUMS
└── home/                  container $HOME (git/repo config)
```

Other settings: `NEXUS6_VARIANT=user|userdebug|eng` (default `userdebug`),
`CCACHE_SIZE` (default `50G`), `NEXUS6_FULL_HISTORY=1` (full git history
instead of `--depth=1`).

To work by hand inside the environment:

```sh
./nexus6 shell
source build/envsetup.sh && breakfast shamu && m bacon
```

## Where the hardware support comes from

| Component | Source |
|---|---|
| Kernel (3.10.108; eBPF, binder, ext4 encryption, bcmdhd Wi-Fi driver) | `kernel/moto/shamu` (rootfan `los-20.0`, or LineageOS for 18.1) |
| Device config, init scripts, sepolicy, camera HAL, audio/media configs, BCM4356 Bluetooth firmware | `device/moto/shamu` |
| Display / gralloc / HWC (msm8084) | `hardware/qcom/display` (rootfan fork for 20.0) |
| Audio, media (OMX), GPS HALs | LineageOS `hardware/qcom/{audio,media,gps}` |
| Time-of-day daemon | `hardware/sony/timekeep` |
| Proprietary blobs: Adreno 420 GPU, modem/RIL/IMS (VoLTE), camera, sensors, DRM, thermal, etc. | `vendor/motorola/shamu`, see below |

### Vendor blobs

- **lineage-18.1** syncs TheMuppets' `proprietary_vendor_motorola`, the same
  set the official builds used.
- **lineage-20.0 / 23.2**: TheMuppets never published a shamu set past
  18.1, and the 20.0 tree lists 33 blobs that set lacks (IMS, netmgrd, etc.).
  `./nexus6 blobs` builds the set from Google's last factory image instead:
  1. Downloads `shamu-n6f27m-factory-bf5cce08.zip` (Android 7.1.1, N6F27M)
     from `dl.google.com` and checks its SHA-256.
  2. Unpacks `system.img` without root (`simg2img` + `debugfs`).
  3. Takes the 4 blobs the device tree pins by hash from TheMuppets
     `lineage-18.1`. These are Widevine (taken from angler), mpdecision,
     thermal-engine and libqc-opt. All 4 hashes match that set exactly.
  4. Runs the device tree's own `extract-files.sh`, which also deodexes the
     stock APKs/JARs.
  5. Checks that all 321 listed blobs are present, and that every package
     that was odexed in stock now contains `classes.dex`.

  The factory image also has the matching **bootloader (72.04)** and
  **radio** images. [docs/FLASHING.md](docs/FLASHING.md) covers flashing them.

## What has been verified

This environment was tested piece by piece:

- The Docker image builds and includes every tool the scripts use.
- For all three profiles, `repo init` plus the local manifest resolve to a
  valid merged manifest with the intended repos and revisions.
- The full blob pipeline was run against the real factory image and the real
  20.0 device tree: 321/321 blobs, 12 packages deodexed, all pinned hashes
  correct.
- Local patches apply on top of a synced project, and re-running applies
  them cleanly again.
- `shellcheck` is clean.

**Not yet verified:** a complete `m bacon` of the full source tree (it needs
~300 GB and several hours), and booting the result on hardware. The
`lineage-20.0` profile uses rootfan's `los-20.0` branches. rootfan maintains
the unofficial Nexus 6 LineageOS builds on XDA. If a build fails, the
details are in `out/error.log` in the source tree.

## Caveats

- The 20.0 kernel, device tree and HALs are community-maintained and haven't
  changed since 2023. The Android framework gets LineageOS security
  updates; the kernel and vendor blobs do not.
- The stock blobs are from 2017 (N6F27M). Treat the phone as a legacy device.
- Builds are **unsigned test-key** builds. To sign with your own keys, see
  the LineageOS wiki's "Signing builds" page.
- GApps aren't included. If you want them, use a package built for the
  same Android version and **32-bit ARM**.

## Repository layout

```
nexus6               host entry point
docker/              build environment image (Ubuntu 22.04) + entrypoint
profiles/*.conf      LineageOS version profiles
manifests/*.xml      repo local manifests (device/kernel/HAL sources)
scripts/             sync, blobs, build, apply-patches (run in the container)
patches/<branch>/    optional local patches, applied after every sync
docs/                flashing and porting guides
```

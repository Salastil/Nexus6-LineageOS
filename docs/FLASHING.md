# Flashing the build onto a Nexus 6

**This wipes the phone.** Back up anything you need first.

You need `adb` and `fastboot` on your computer (Android SDK
platform-tools) and a USB data cable. The build output is in
`<workdir>/artifacts/<profile>/<timestamp>/`. Before you start, check the
files against `SHA256SUMS` with `sha256sum -c SHA256SUMS`.

## 1. Unlock the bootloader (once)

1. On the phone: Settings → About phone → tap *Build number* 7 times.
   Then in Settings → Developer options, enable **OEM unlocking** and
   **USB debugging**.
2. Reboot to the bootloader: `adb reboot bootloader` (or power off, then
   hold Volume Down + Power).
3. Run `fastboot oem unlock` and confirm on the phone. This factory-resets
   it.

## 2. Update bootloader and radio firmware (recommended)

LineageOS expects the final stock firmware. The factory image that
`./nexus6 blobs` downloaded has it, at
`<workdir>/cache/factory/shamu-n6f27m-factory-bf5cce08.zip`:

```sh
unzip shamu-n6f27m-factory-bf5cce08.zip
cd shamu-n6f27m
fastboot flash bootloader bootloader-shamu-moto-apq8084-72.04.img
fastboot reboot-bootloader
fastboot flash radio radio-shamu-d4.01-9625-05.45+fsg-9625-02.117.img
fastboot reboot-bootloader
```

The `lineage-18.1` profile doesn't download the factory image. Get it from
<https://developers.google.com/android/images#shamu> (build N6F27M).

## 3. Flash Lineage Recovery

From the bootloader:

```sh
fastboot flash recovery recovery.img
```

Then use the volume keys to select **Recovery mode** and press Power. Boot
straight into recovery now: if stock Android boots first, it may replace
the recovery.

## 4. Install LineageOS

In Lineage Recovery:

1. **Factory reset → Format data / factory reset.** This is required when
   coming from stock or another ROM, because the old encrypted `/data` can't
   be read.
2. Go back, then **Apply update → Apply from ADB**.
3. On the computer: `adb sideload lineage-*-UNOFFICIAL-shamu.zip`
   (adb may stop at ~47% with "Total xfer: 1.00x". That means success.)
4. Optional: to add GApps, choose *Advanced → Reboot to recovery* first,
   then sideload a GApps package for the **same Android version** and
   **32-bit ARM**. GApps must be installed before the first boot.
5. **Reboot system now.** The first boot takes several minutes.

## Updating to a newer build

Sideload the new zip from Lineage Recovery (*Apply update → Apply from
ADB*). You don't need to wipe if you stay on the same profile. Moving
between profiles (e.g. 18.1 → 20.0) is a major Android upgrade with
community device sources, so format data (step 4.1) to be safe.

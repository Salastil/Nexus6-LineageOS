# Front speaker volume drop: diagnosis

**Symptom.** Music plays from the front speakers at normal volume, then the
volume drops to almost nothing.

**Status.** Diagnosed on one phone. **Not fixed yet.** Nothing on the phone
was permanently changed. The fix options are at the end.

## Summary

Each front speaker has its own NXP TFA9890 "smart amp". The amp's DSP protects
the speaker by estimating the voice-coil temperature from the coil's
electrical resistance. It compares the live resistance (`Re`) with a
calibration value (`Re0`) stored in the amp's non-volatile memory (MTP) at the
factory. A higher resistance means a hotter coil, and above its limit the DSP
turns the volume down.

On this phone the **left** speaker measures 8.4–9.5 Ω, but its stored
calibration says 6.45 Ω. The DSP therefore believes the left coil is at
113–147 °C from the first second of playback and keeps cutting gain by up to
about 8 dB. The right speaker is normal.

The extra resistance is almost certainly not heat:

- It's there in the first second of playback, before a coil could warm up.
- It jumps by ±0.4 Ω between samples taken 2 s apart. The right speaker reads
  steady to ±0.02 Ω on the same signal.
- The right speaker sits at about 41 °C on the same signal.

The likely cause is added, unstable resistance in the left speaker's circuit:
a worn or oxidized contact, or a degrading speaker. This hasn't been checked
physically.

Music makes it worse. Louder, bass-heavy tracks add real heating on top of the
false baseline. The left DSP then also raises its speaker-error flag (`SPKS`),
and the kernel driver resets and reloads that DSP within 5 s. Each reset
briefly clears the DSP's temperature estimate, so the volume comes and goes.

## Test setup

| | |
|---|---|
| Phone | Nexus 6 (`shamu`), rooted with Magisk |
| Build | `18.1-20231227-NIGHTLY-shamu` (Android 11) |
| Kernel | `3.10.108-lineageos-g64431954d42` (LineageOS `android_kernel_moto_shamu`, commit `64431954d42`) |
| Driver | `sound/soc/codecs/tfa9890.c` |
| Left amp | I²C bus 8, address `0x34`, firmware `/vendor/firmware/left.boost.*` |
| Right amp | I²C bus 8, address `0x35`, firmware `/vendor/firmware/right.boost.*` |
| Mic | HyperX QuadCast S on the Linux host, placed directly over the phone |
| Host tools | `adb`, `parecord` (PipeWire), `ffmpeg`, `python3` + numpy, `clang` + `lld` |

## Exact steps

### 1. Identify the hardware

```sh
adb shell getprop ro.modversion                # 18.1-20231227-NIGHTLY-shamu
adb shell su -c 'cat /proc/asound/cards'       # apq8084-taiko-tfa9890_stereo_codec
# i2c devices; 8-0034 and 8-0035 are bound to the tfa9890 driver
adb shell su -c 'for d in /sys/bus/i2c/devices/*-*; do echo $d $(cat $d/name); done'
```

`/vendor/etc/mixer_paths.xml` drives the speakers through the `BOOST ...`
controls, which belong to the tfa9890 driver.

> `su -c '...'` with a `for` loop failed with `syntax error: unexpected 'do'`.
> Multi-statement commands were pushed to `/data/local/tmp/*.sh` as scripts
> and run with `su -c 'sh /data/local/tmp/x.sh'`.

### 2. Read the driver state

```sh
cat /sys/bus/i2c/devices/8-0034/spkr_imp        # 6  (left Re0, whole ohms)
cat /sys/bus/i2c/devices/8-0035/spkr_imp        # 7  (right)
# full register dumps (needs debugfs)
cat /sys/kernel/debug/asoc/apq8084-taiko-tfa9890_stereo_codec-snd-card/tfa9890.8-0034/codec_reg
cat /sys/kernel/debug/asoc/apq8084-taiko-tfa9890_stereo_codec-snd-card/tfa9890.8-0035/codec_reg
```

Both amps have register `0x80` (MTP) = `0x0003`, meaning calibration is done
(`MTPEX` set). Apart from live readings, both amps are configured identically.
The left and right `*_music_table.preset` files are byte-identical.

### 3. Fetch the driver source

```sh
git clone --depth 50 -b lineage-18.1 --filter=blob:none --sparse \
    https://github.com/LineageOS/android_kernel_moto_shamu kernel
cd kernel && git sparse-checkout set sound/soc/codecs && git checkout 64431954d42
```

What matters in `tfa9890.c`:

- `tfa9890_monitor()` runs every 5 s during playback. If status register
  `0x00` shows `SPKS` (bit 10), `ACS`, `WDS`, or `AMP_SWS` cleared, it queues
  `tfa9890_dsp_init()`.
- `tfa9890_dsp_init()` cold-boots the DSP and reloads the patch, speaker model,
  preset, EQ and config.
- `tfa9890_dsp_transfer()` is the DSP RPC: write module and parameter ID to
  `CF_CONTROLS`/`CF_MAD`/`CF_MEM` (`0x70`–`0x72`), raise the interrupt, check
  `CF_STATUS` (`0x73`), then read the result from `CF_MEM`.
- `GET_RE0` is `0x85` and `GET_STATE` is `0xC0`, both on the SpeakerBoost
  module (ID 1).

### 4. Log the amps during playback

`mon.sh`, run as root on the phone. It enables the driver's `pr_debug` output
and logs registers `0x00`–`0x06` of both amps every 0.5 s:

```sh
echo 'file tfa9890.c +p' > /sys/kernel/debug/dynamic_debug/control
B=/sys/kernel/debug/asoc/apq8084-taiko-tfa9890_stereo_codec-snd-card
dmesg -c >/dev/null
end=$(( $(date +%s) + ${1:-100} ))
while [ $(date +%s) -lt $end ]; do
  t=$(cat /proc/uptime | cut -d' ' -f1)
  L=$(head -7 $B/tfa9890.8-0034/codec_reg | cut -d' ' -f2 | tr '\n' ' ')
  R=$(head -7 $B/tfa9890.8-0035/codec_reg | cut -d' ' -f2 | tr '\n' ' ')
  echo "$t L[$L] R[$R]"; sleep 0.5
done
echo ---dmesg; dmesg | grep -i -E 'tfa|boost'
```

The host recorded the mic at the same time:

```sh
parecord -d alsa_input.usb-HP__Inc_HyperX_QuadCast_S-00.analog-stereo \
    --channels=1 --rate=48000 --file-format=wav run.wav
```

Test files were played with Eleven's preview activity:

```sh
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Music/<file>.wav \
    -t audio/wav -n org.lineageos.eleven/.ui.activities.preview.AudioPreviewActivity
```

Results per test:

| Test | Result |
|---|---|
| 1 kHz sine at −12 dBFS, 120 s | No change. Status `0xd05f` on both amps the whole time. The first 32 s of this recording were digital zeros (mic not yet live), so it's only partly usable. |
| Pink noise + 1 kHz pilot tone, max volume | Small drop of about 2–3 dB early on, then flat. No `SPKS`, no re-init. |
| Real music in RiMusic (*Can't Help Falling in Love*) | Left amp only: status `0xd45f` (`SPKS` set) at 967.8 s, 996.8 s and 1001.3 s. Each time the driver logged `tfa9890: Initializing DSP, status:0xd45f` and reloaded the left firmware. The right amp stayed `0xd05f`. |
| Bass-heavy synthetic music, separate pilot tones (left 1000 Hz, right 1300 Hz) | Left `SPKS` plus a re-init at about 45 s. Around that event the left pilot dipped and the noise floor rose about 8 dB, consistent with the left speaker distorting. |

The bass-heavy test file, built with Python and numpy: a 55 Hz kick every
0.5 s, an 82 Hz pulsed bass line, filtered noise, and a pilot tone on each
channel (`0.07 * sin(2π·1000t)` on L, `0.07 * sin(2π·1300t)` on R),
48 kHz/16-bit stereo, 240 s. Pilot levels were measured with a 1 s
Hann-windowed FFT every 0.5 s, taking the peak within ±3 Hz of each pilot.

### 5. Read the DSP's internal state

The status bits don't show why the gain changes, so the DSP's speaker-boost
state was read directly over I²C. The tool below repeats the driver's RPC from
userspace through `I2C_RDWR` on `/dev/i2c-8`. It only talks to an amp while
its clocks are up (`PLLS|CLKS` set in register `0x00`). It's freestanding
because the host had no Android NDK; it needs only clang and lld.

```sh
clang --target=armv7a-linux-gnueabi -marm -O2 -ffreestanding -fno-builtin \
      -fno-stack-protector -nostdlib -static -fuse-ld=lld -Wl,-e,_start \
      -o tfastate tfastate.c
adb push tfastate /data/local/tmp/
adb shell su -c '/data/local/tmp/tfastate 115 1900'     # 115 samples, 1.9 s apart
```

The first attempt failed with `open failed` (root was denied on `/dev/i2c-8`;
SELinux is enforcing and the node is `u:object_r:device:s0`). A
`magiskpolicy --live` rule was attempted, but `su -c` split the quoting and
every token was rejected with `Syntax error`. The next run of the tool opened
the device anyway. Why the first attempt failed was not confirmed.

How the values decode (24-bit signed fixed point; exponents from the driver's
`TFA9890_SPKR_IMP_EXP = 9` and NXP's TFA98xx reference code):

| Value | Formula |
|---|---|
| `Re0` (`GET_RE0` `0x85`) | raw / 2¹⁴ Ω |
| `T`, coil temperature (`STATE` word 3) | raw / 2¹⁴ °C |
| `limGain` (`STATE` word 1) | raw / 2¹⁹, linear |
| `Re`, live resistance (`STATE` word 7) | raw / 2¹⁴ Ω |
| status flags (`STATE` word 4) | raw |

Results with the bass-heavy file at max volume for 215 s (excerpt):

```
   t   | L Re0  Re    T(C)  limGain(dB) flag | R Re0  Re    T(C)  limGain(dB) flag
   0.0 | 6.45  9.54  113.5     0.0   0x51 | 7.48  7.92   95.4     0.0   0x41 |
   1.9 | 6.45  8.82  130.8     0.0   0x51 | 7.48  7.93   43.9     0.0   0x41 |
   7.7 | 6.45  8.91  137.7    -5.2   0x53 | 7.48  7.93   41.9     0.0   0x41 |
  59.6 | 6.45  8.69  126.8    -7.6   0x53 | 7.48  7.93   41.7     0.0   0x41 |
 192.0 | 6.45  8.74  124.8    -5.9   0x53 | 7.48  7.93   42.1     0.0   0x41 |
 215.1 | 6.45  9.02  133.5    -3.7   0x53 | 7.48  7.90   40.8     0.0   0x41 |
```

The right amp's first `T` reading of 95.4 °C is a one-sample startup value; it
settles to about 41 °C by the next sample.

| | Left | Right |
|---|---|---|
| Stored calibration `Re0` | 6.45 Ω | 7.48 Ω |
| Live `Re` | 8.4–9.5 Ω (+30–48%) | 7.88–7.94 Ω (about +6%) |
| DSP temperature estimate | 113–147 °C | about 41 °C |
| `limGain` | 0 to −7.6 dB, repeatedly | 0 dB |
| Status flags | `0x51` / `0x53` | `0x41` |

### 6. Attempted fix in DSP RAM only (failed)

A RAM-only correction would have been safe because the next DSP cold boot
erases it. NXP's API pairs each "get" parameter with a "set" at `id − 0x80`,
which suggests `SET_RE0 = 0x05`. Two writes were made to the left amp
(`tfastate s <addr> <value>` writes, then reads back `GET_RE0`):

```sh
adb shell su -c '/data/local/tmp/tfastate s 34 019d00'   # unchanged value: set rc=0 readback RE0:019d00
adb shell su -c '/data/local/tmp/tfastate s 34 021000'   # 8.25 ohm:        set rc=0 readback RE0:019d00
```

The DSP acknowledged both writes, but `Re0` read back unchanged. The
temperature estimate stayed at 112–122 °C, and the mic showed the same −4 to
−6 dB left/right pilot gap before and after. **`0x05` doesn't override `Re0`
on this firmware.** No error appeared in `dmesg`.

### 7. Cleanup

The phone was returned to its previous state. The only exception is media
volume, which was set to 12/15 because the original value wasn't recorded.

```sh
adb shell input keyevent KEYCODE_MEDIA_STOP
adb shell svc power stayon false           # was set to `usb` during testing
echo 'file tfa9890.c -p' > /sys/kernel/debug/dynamic_debug/control
rm /data/local/tmp/{tfastate,*.sh} /sdcard/Music/{tone1k,pink,music_sim}.wav
```

Nothing was written to either amp's MTP. `force_calib` was not used.

## Fix options (not applied)

1. **Hardware (recommended first).** Clean or reseat the left front speaker's
   contacts, or replace the left speaker. Then re-run step 5: a healthy left
   speaker should read about 6.5–7 Ω at room temperature with `limGain` near
   0 dB.
2. **Recalibrate the left amp.** The driver's own path is
   `echo 1 > /sys/bus/i2c/devices/8-0034/force_calib`. It sets `MTPOTC=1`,
   `MTPEX=0` and `CIMTP`, and the amp re-measures `Re0` and stores it in MTP.
   Notes:
   - The speaker must be at room temperature (leave the phone silent for
     about 10 minutes). The driver's comments call for an IC temperature of
     0–50 °C.
   - `tfa9890_calibaration()` digitally mutes the amp and nothing unmutes it
     until the next stream start.
   - This is a permanent write, though it can be redone. If an unstable
     contact later returns to normal, the stored `Re0` will be too high and
     the protection will *under*-estimate the coil temperature until you
     recalibrate again.
3. **Kernel patch (not written).** Make recalibration safe to trigger: wait
   for idle and a 0–50 °C IC temperature, then unmute afterwards. Also log a
   warning when `Re` at stream start is implausibly far from `Re0`. A patch
   would make option 2 safer, but on its own it doesn't fix the hardware
   drift.

<details>
<summary><code>tfastate.c</code> (exact tool used)</summary>

```c
/* Read-only TFA9890 DSP state poller (freestanding, ARM EABI, no libc).
 * Replicates tfa9890_dsp_transfer() READ path from the shamu kernel driver.
 * usage: tfastate <count> <interval_ms>   -> polls both amps (0x34 left, 0x35 right)
 * Each line: <mono_ms> <addr> RE0:<hex24> STATE:<hex24 x9>  (or ERR)
 * Also: tfastate s <addr hex> <re0 hex24> -> SetParam 0x05 then read back 0x85
 *       (the experiment in step 6; it had no effect)
 */
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned int u32;

static long sc1(long n, long a){register long r7 asm("r7")=n; register long r0 asm("r0")=a;
  asm volatile("svc 0":"+r"(r0):"r"(r7):"memory"); return r0;}
static long sc2(long n, long a, long b){register long r7 asm("r7")=n; register long r0 asm("r0")=a; register long r1 asm("r1")=b;
  asm volatile("svc 0":"+r"(r0):"r"(r7),"r"(r1):"memory"); return r0;}
static long sc3(long n, long a, long b, long c){register long r7 asm("r7")=n; register long r0 asm("r0")=a; register long r1 asm("r1")=b; register long r2 asm("r2")=c;
  asm volatile("svc 0":"+r"(r0):"r"(r7),"r"(r1),"r"(r2):"memory"); return r0;}

struct i2c_msg { u16 addr, flags, len; u8 *buf; };
struct i2c_rdwr { struct i2c_msg *msgs; u32 n; };
struct ts { long s, ns; };
#define I2C_RDWR 0x0707
static int fd;

static void out(const char *s){ int n=0; while(s[n]) n++; sc3(4,1,(long)s,n); }
static void hex(u32 v,int d){ char b[9]; for(int i=d-1;i>=0;i--){ b[i]="0123456789abcdef"[v&15]; v>>=4;} b[d]=0; out(b); }
static void dec(u32 v){ char b[12]; int i=11; b[i]=0; do{ b[--i]='0'+v%10; v/=10;}while(v); out(b+i); }
static void msleep(long ms){ struct ts t={ms/1000,(ms%1000)*1000000}; sc2(162,(long)&t,0); }
static u32 now_ms(void){ struct ts t; sc2(263,1,(long)&t); return t.s*1000+t.ns/1000000; }

static int xfer_w(u16 a, u8 *buf, int len){ struct i2c_msg m={a,0,len,buf}; struct i2c_rdwr d={&m,1}; return sc3(54,fd,I2C_RDWR,(long)&d); }
static int xfer_r(u16 a, u8 reg, u8 *buf, int len){ struct i2c_msg m[2]={{a,0,1,&reg},{a,1,len,buf}}; struct i2c_rdwr d={m,2}; return sc3(54,fd,I2C_RDWR,(long)&d); }
static int rd16(u16 a, u8 reg){ u8 b[2]; if(xfer_r(a,reg,b,2)<0) return -1; return b[0]<<8|b[1]; }
static int wr16(u16 a, u8 reg, u16 v){ u8 b[3]={reg,v>>8,v&0xff}; return xfer_w(a,b,3); }

static int setparam(u16 a, u8 param, const u8 *data, int len){
  u8 b[8]={0x70, 0x00,0x02, 0x00,0x01, 0x00, 1+128, param};
  if(xfer_w(a,b,8)<0) return -1;
  u8 w[1+3*8]; w[0]=0x72; for(int i=0;i<len;i++) w[1+i]=data[i];
  if(xfer_w(a,w,1+len)<0) return -2;
  if(wr16(a,0x70,0x0002|0x0100|0x0010)<0) return -3;
  msleep(2);
  int st=rd16(a,0x73); if(st<0 || !(st&0x100)) return -4;
  u8 c[5]={0x70,0x00,0x02,0x00,0x00}; if(xfer_w(a,c,5)<0) return -5;
  int rpc=rd16(a,0x72); if(rpc!=0) return -6;
  return 0;
}
static u32 hexv(const char *s){ u32 v=0; for(;*s;s++){ v<<=4; v|= (*s<='9')? *s-'0' : (*s|32)-'a'+10; } return v; }

/* GetParam on SpeakerBoost module (id 1) */
static int getparam(u16 a, u8 param, u8 *data, int len){
  u8 b[8]={0x70, 0x00,0x02, 0x00,0x01, 0x00, 1+128, param};
  if(xfer_w(a,b,8)<0) return -1;
  if(wr16(a,0x70,0x0002|0x0100|0x0010)<0) return -2;
  msleep(2);
  int st=rd16(a,0x73); if(st<0 || !(st&0x100)) return -3;
  u8 c[5]={0x70,0x00,0x02,0x00,0x00}; if(xfer_w(a,c,5)<0) return -4;
  int rpc=rd16(a,0x72); if(rpc!=0) return -5;
  if(wr16(a,0x71,2)<0) return -6;
  if(xfer_r(a,0x72,data,len)<0) return -7;
  return 0;
}

static int atoi_(const char *s){ int v=0; while(*s>='0'&&*s<='9') v=v*10+*s++-'0'; return v; }

void __attribute__((noreturn)) cmain(long *sp){
  int argc=sp[0]; char **argv=(char**)(sp+1);
  int count = argc>1 ? atoi_(argv[1]) : 1, iv = argc>2 ? atoi_(argv[2]) : 1000;
  fd = sc3(5,(long)"/dev/i2c-8",2,0);
  if(fd<0){ out("open failed\n"); sc1(1,1); }
  if(argc==4 && argv[1][0]=='s'){ /* tfastate s <addr hex> <re0 hex24> : SetParam 0x05 then read back 0x85 */
    u16 a=hexv(argv[2]); u32 v=hexv(argv[3]); u8 d[3]={v>>16,v>>8,v}, r[3];
    int sys=rd16(a,0); if(sys<0||(sys&0x42)!=0x42){ out("idle\n"); sc1(1,2); }
    int e=setparam(a,0x05,d,3); out("set rc="); dec(-e);
    e=getparam(a,0x85,r,3); out(" readback rc="); dec(-e); out(" RE0:"); hex(r[0]<<16|r[1]<<8|r[2],6); out("\n");
    sc1(1,0);
  }
  for(int k=0;k<count;k++){
    u32 t=now_ms();
    for(int a=0x34;a<=0x35;a++){
      u8 re0[3], st[27]; int s0;
      int sys=rd16(a,0x00);
      dec(t); out(" "); hex(a,2); out(" sys:"); hex(sys<0?0xffff:sys,4);
      /* only talk to the DSP while clocks are up (PLLS|CLKS) */
      if(sys<0 || (sys&0x42)!=0x42){ out(" idle\n"); continue; }
      s0=getparam(a,0x85,re0,3);
      if(s0){ out(" ERR"); dec(-s0); out("\n"); continue; }
      out(" RE0:"); hex(re0[0]<<16|re0[1]<<8|re0[2],6);
      s0=getparam(a,0xC0,st,27);
      if(s0){ out(" STATE_ERR"); dec(-s0); out("\n"); continue; }
      out(" STATE:");
      for(int i=0;i<9;i++){ hex(st[3*i]<<16|st[3*i+1]<<8|st[3*i+2],6); out(i<8?",":""); }
      out("\n");
    }
    if(k+1<count) msleep(iv);
  }
  sc1(1,0); for(;;);
}

asm(".global _start\n_start:\n mov r0, sp\n bl cmain\n");
```

</details>

<details>
<summary><code>dec.py</code> (decodes the <code>tfastate</code> log)</summary>

```python
import sys, math
def s24(h): v=int(h,16); return v-(1<<24) if v&0x800000 else v
rows={}
for ln in open(sys.argv[1]):
    p=ln.split()
    if len(p)<5 or not p[4].startswith('STATE'): continue
    t=int(p[0])/1000; a=p[1]; st=[s24(x) for x in p[4][6:].split(',')]; re0=s24(p[3][4:])/2**14
    rows.setdefault(t,{})[a]=(re0, st[7]/2**14, st[3]/2**14, st[1]/2**19, st[4])
t0=min(rows)
print("   t   | L Re0  Re    T(C)  limGain(dB) flag | R Re0  Re    T(C)  limGain(dB) flag")
for t in sorted(rows):
    r=rows[t]; s=f"{t-t0:6.1f} |"
    for a in ('34','35'):
        if a in r: re0,re,T,lg,fl=r[a]; s+=f" {re0:4.2f} {re:5.2f} {T:6.1f} {20*math.log10(max(lg,1e-6)):7.1f}   {fl:#04x} |"
        else: s+="   (n/a)                              |"
    print(s)
```

</details>

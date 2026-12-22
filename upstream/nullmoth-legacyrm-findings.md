# Draft issue for nullmoth/nvidia-macos-driver

Status: DRAFT, not submitted. Everything below comes from reading the source at `9b26f256` and the public issues; nothing was run on hardware. We have a GTX 1050 Mobile (GP107, hybrid Coffee Lake laptop) and can test builds on macOS 26.

---

## Title

legacyrm: NVRMLegacy::alloc never returns an RM-chosen handle; plus the list of kernel services NVAccel is missing on the legacy path

## Body

I read the legacyrm path against the logs in #777, #802 and #720. Three findings; the first one looks like a real bug, the second is a negative result that may save someone time, the third is an offer to help.

### 1. `NVRMLegacyClient::alloc` drops the handle when the caller passes `hObjectNew = 0`

`kexts/NVRMLegacy/NVRMLegacy.cpp:533-587`. `NvRmAlloc` takes the desired handle by value, so when the caller passes 0 and the RM picks a handle internally, that handle stays in the wrapper's NVOS block and never reaches `p->hObjectNew`. The root-client branch does write it back (line 540); the two other branches (lines 561 and 583) do not. `recordObj` then records handle 0, and userland's `nvRmApiAlloc` returns 0.

Consequence: on the legacy path every object allocated with a zero handle comes back as 0, and the controls that follow are issued on device/subdevice 0. That matches what #802 describes ("387 RM queries return NV_OK with zero output") and the note there that `NvRmAlloc hObjectNew not written back` had to be fixed locally. For comparison, the open RM takes `hObjectNew` by pointer (`rmapi/entry_points.c:217` in 610.57.04), so the NVRM.kext path is not affected.

I have not been able to determine which handle values the 387 RM accepts from a caller, so I cannot say whether "the bridge chooses a non-zero handle before calling the RM" is safe. @lhrMac, if your local fix is shareable, that would settle it. Otherwise a single log line printing `p->hObjectNew` before and after `NvRmAlloc`, run with `hObjectNew = 0` and with a few caller-chosen values, would tell us.

Related, from #777 Fix B: NVAccel's 30 s wait for `nvrm-claimed` runs on the same matching thread as `NVRMLegacy::start`, and a second `fPci->registerService()` after the property is set is reported to work around it.

### 2. The 610-header parameter blocks match the 387-era layouts (negative result)

The bridge is built against the 610 SDK headers and hands blocks to the 387 RM, so I expected field offsets to differ. They do not, for the blocks I could check:

| Block | 387-era SDK | 610.57.04 |
|---|---|---|
| `NV_MEMORY_ALLOCATION_PARAMS` | 128 bytes | identical, field for field |
| `NV0080_ALLOC_PARAMETERS` | 56 bytes | identical |
| `NV_VASPACE_ALLOCATION_PARAMS` (`cl90f1.h`) | | identical once comments are removed |
| `NV_CHANNEL_ALLOC_PARAMS` | `flags` at +20 | `flags` at +20; one extra field after it, which `nvk-legacy-rm.patch` already zeroes |

The 387-era headers I compared against are the ones vendored in `mikex86/LibreCuda` (they carry the Volta channel classes); NVIDIA's 387.34 Linux package does not ship the RM API headers. Control parameter blocks were not checked one by one. So if the legacy NVK gets empty answers with correct handles, the cause is not these four layouts.

### 3. What NVAccel needs on the legacy path (why #777 sees "no head and no VRAM")

NVAccel reaches the RM through seven kernel services. On the legacy path none of them exist:

| Service | Used at | Provided on the normal path by | Legacy path |
|---|---|---|---|
| `nvRmHandles` | `nvrm-accel.cpp:1929-1965` via `fFB` | `NVRMNVDAFramebuffer`, `nvrm-fb.cpp:1377` | no `fFB` ("no framebuffer has published yet") |
| `nvGpuVaAlloc/Map/Free` | `nvrm-accel.cpp:3018-3111`, sent to the RM service | `NVRM.cpp:2697-2702` → `nvrm_gpuva.cpp` | `NVRMLegacy.cpp:270`: not offered ("RM refused -- no GPU address") |
| `nvAllocVram/nvFreeVram` | `nvrm-accel.cpp:722-729`, `1308-1334` via `fFB` | `nvrm-fb.cpp:1258-1357` | none |
| `nvSurfShareRm`, `nvSurfPageoff` | `nvrm-accel.cpp:2204-2209` | `NVRM.cpp:2703-2706` | none |
| surface escapes 0xE2/0xE3 forwarded to the accelerator | userland → `NVRM.cpp:3180-3197` | NVRM's user client | `NVRMLegacyClient::esc` (`692-817`) has no such case |
| `NV_ESC_RM_DUP_OBJECT` of a shared memory | userland `nvk-macos.patch:11531` | NVRM | `NVRMLegacy.cpp:798-811` refuses a source client the connection did not create |
| headless decision | `nvrm-accel.cpp:500-532` | skips `NVRMNVDAFramebuffer` | NVIDIA's own `NVDA` framebuffer is not skipped, so on a hybrid laptop it is taken as the desktop's GPU and `MetalPluginName` stays withheld |

The GPU-VA part looks portable: `nvrm_gpuva.cpp` needs only `FERMI_VASPACE_A`, `NV50_MEMORY_VIRTUAL` and `MAP_MEMORY_DMA`, and `allocParamsSize` (`513-531`) already allows the first two and declares the exports for the third.

### What I can do

If a headless Metal device on Maxwell/Pascal (desktop on the other GPU or on NVIDIA's framebuffer, apps get the card for compute) is a direction you want, I can draft the `nvGpuVa*` handlers in `NVRMLegacy::callPlatformFunction` as a port of `nvrm_gpuva.cpp`, and test on the GTX 1050 Mobile. I would rather not send kernel code I cannot compile or run before you have looked at the shape, so: is that the design you would take, and do you want it in `NVRMLegacy` or as a separate kext?

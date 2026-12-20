<p align="center">
  <a href="icon/images.webp">
    <img src="icon/images.webp" alt="vfio.sh banner" width="100%">
  </a>
</p>

> 🖥️ **Step 2 — Looking Glass Setup**
>
> When you have completed the VFIO passthrough, the next step is to set up **Looking Glass**.
>
> 👉 [FreddeITsupport98/looking-glass-setup](https://github.com/FreddeITsupport98/looking-glass-setup)
>
> Use this repo — it auto-configures Looking Glass for you. Just follow the steps.

# vfio.sh – Safe multi‑GPU VFIO passthrough helper

## Quick links

- [What's new — RX 9070 / RDNA4 dynamic binding + Wayland render-device pinning](#whats-new--rx-9070--rdna4-dynamic-binding--wayland-render-device-pinning)
- [Keeping the RX 9070 alive: soft reboot, hard kill, and the zombie card](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card)
- [Stealth/perf VM tuning (SMBIOS / CPU / NIC / disk serials / iothreads)](#stealthperf-vm-tuning-smbios--cpu--nic--disk-serials--iothreads)
- [Why this matters for newer AMD cards](#why-this-matters-for-newer-amd-cards)
- [The two-mode choice (early vs dynamic)](#the-two-mode-choice-early-vs-dynamic)
- [How the host desktop stays alive (3 defenses)](#how-the-host-desktop-stays-alive-3-defenses)
- [Decision diagram (bind-now guard)](#decision-diagram-bind-now-guard)
- [Full VM-start flow diagram](#full-vm-start-flow-diagram)
- [Install / switch commands](#install--switch-commands)
- [GPU binding mode (early vs dynamic) — CLI reference](#gpu-binding-mode-early-vs-dynamic)
- [Unreleased / changelog](#unreleased)
- [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui)
- [Live-attach (hotplug GPU) workflow — the recommended RDNA4 path](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path)
- [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41)
- [virtio-win guest-agent installer (smart handoff)](#virtio-win-guest-agent-installer-smart-handoff)
- [SBR Phase-2 force-kill recovery (R24)](#sbr-phase-2-force-kill-recovery-r24)
- [Park-keepalive monitor](#park-keepalive-monitor)
- [Idempotency + the stale-helper fix (R26/R31)](#idempotency--the-stale-helper-fix-r26r31)
- [Interactive installer menu (--menu)](#interactive-installer-menu)
- [Self-install (--install-self / --uninstall-self) + config pickup](#self-install)
- [Ultimate-performance VM tuning (stealth-safe)](#ultimate-performance-vm-tuning-stealth-safe)
- [Table of Contents](#table-of-contents)

## Table of Contents

- [What's new — RX 9070 / RDNA4 dynamic binding + Wayland render-device pinning](#whats-new--rx-9070--rdna4-dynamic-binding--wayland-render-device-pinning)
- [Keeping the RX 9070 alive: soft reboot, hard kill, and the zombie card](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card)
- [Live-attach (hotplug GPU) workflow — the recommended RDNA4 path](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path)
- [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41)
- [virtio-win guest-agent installer (smart handoff)](#virtio-win-guest-agent-installer-smart-handoff)
- [SBR Phase-2 force-kill recovery (R24)](#sbr-phase-2-force-kill-recovery-r24)
- [Park-keepalive monitor](#park-keepalive-monitor)
- [Idempotency + the stale-helper fix (R26/R31)](#idempotency--the-stale-helper-fix-r26r31)
- [Stealth/perf VM tuning (SMBIOS / CPU / NIC / disk serials / iothreads)](#stealthperf-vm-tuning-smbios--cpu--nic--disk-serials--iothreads)
- [Why this matters for newer AMD cards](#why-this-matters-for-newer-amd-cards)
- [The two-mode choice (early vs dynamic)](#the-two-mode-choice-early-vs-dynamic)
- [How the host desktop stays alive (3 defenses)](#how-the-host-desktop-stays-alive-3-defenses)
- [Decision diagram (bind-now guard)](#decision-diagram-bind-now-guard)
- [Full VM-start flow diagram](#full-vm-start-flow-diagram)
- [Install / switch commands](#install--switch-commands)
- [GPU binding mode (early vs dynamic) — CLI reference](#gpu-binding-mode-early-vs-dynamic)
- [High-level design](#high-level-design)
- [Requirements](#requirements)
- [Installation](#installation)
- [Command-line modes](#command-line-modes)
- [Interactive installer menu (--menu)](#interactive-installer-menu)
- [Self-install (--install-self / --uninstall-self) + config pickup](#self-install)
- [Ultimate-performance VM tuning (stealth-safe)](#ultimate-performance-vm-tuning-stealth-safe)
- [Interactive wizard (default mode)](#interactive-wizard-default-mode)
- [Verification and troubleshooting](#verification-and-troubleshooting)
- [Safety model](#safety-model)
- [Known limitations](#known-limitations)
- [FAQ](#faq)
- [Contributing / customizing](#contributing--customizing)
- [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui)
- [Unreleased / changelog](#unreleased)

> **Status:** This script is a highly defensive, feature‑rich VFIO helper that has been hardened for modern Fedora/RHEL/Arch‑style setups, AMD reset quirks, and boot‑VGA framebuffer conflicts. It is designed as a _host configuration wizard_, **not** a VM manager.

This repository contains a single, self‑contained Bash script, `vfio.sh`, that guides you through setting up **GPU passthrough with VFIO** in a way that is:

- **Multi‑vendor aware** – works with AMD, NVIDIA and Intel GPUs
- **IOMMU‑aware** – adds the right kernel parameters for your CPU family
- **BDF‑centric** – binds **only the exact PCI devices you picked** to `vfio-pci`
- **Audio‑aware** – helps you keep host audio working while optionally passing HDMI/DP audio to the VM
- **Bootloader‑aware** – updates GRUB safely, or prints manual instructions for other bootloaders
- **Reversible** – generates a rollback script and has a full `--reset` mode

The script is designed to be **interactive, defensive and reversible**, so that you are much less likely to soft‑brick your desktop or leave your host without graphics/audio.

> **Important:** This script does *not* create or modify VMs. It only prepares your host so that a hypervisor (libvirt/qemu, etc.) can passthrough the selected PCI devices.

## What's new — RX 9070 / RDNA4 dynamic binding + Wayland render-device pinning

vfio 7.x makes the **VM DNS chain follow your resolved.conf — detected, not forced** (R129): every guest-GPU VM on the libvirt NAT network resolves via libvirt's dnsmasq → the HOST's `/etc/resolv.conf`, so an inert systemd-resolved (enabled but not running, or resolv.conf not pointing at its stub) silently sends VM DNS to the LAN router instead of your configured resolvers (DoT/DNSSEC/caching). Every `--install-live-attach` run now detects each condition and fixes only what is wrong — starts resolved, backs up + relinks resolv.conf to the stub, and SIGHUPs libvirt's dnsmasq so running VMs pick up the new chain immediately without a network bounce; a fully-correct host gets one ✔ line and nothing is touched. See [Live-attach (hotplug GPU) workflow](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path).

vfio 7.x makes the **system-tray toggles honest under pkexec** (R128): the tray's pkexec calls used to inherit the tray's own stdio — for a tray launched by `dex -a` (or any autostart relaunch outside the login session) that can be a terminal that has since closed, so the CLI's output died or vanished and a failed toggle showed only the generic "Check: pkexec / polkit / journalctl" popup. The tray now CAPTURES the CLI output through its `run_pkexec` helper and puts the last lines in the failure notification, and `prompt_yn` no longer dies silently without a terminal (the pkexec class): the whiptail path requires an actually-OPENABLE `/dev/tty`, and the no-input fallback says "(no input available — answering No/cancel)" before refusing — so a refused toggle now tells you WHY in the popup (e.g. "libvirt is not reachable — heal it: sudo vfio --unstuck, then retry"). See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).

vfio 7.x makes the **Looking Glass setup honest and maintenance-aware** (R127): the setup's video→`none` change used to FAIL SILENTLY when the VM's boot display carried a root-port `<address>` pin (the state maintenance mode / live-attach leave behind) or a stray second `<video>` device — `virsh define` rejected the patched XML, the error was discarded, and the "✔ Attached" line still printed, so the host side looked green while the VM XML never changed (it never flipped to none, even right after disabling maintenance). The `none`-conversion now strips the stale pin + any extra `<video>` (libvirt requires a `none` video to be address-less and the only one), and a failed define prints the real libvirt error instead of faking success. Running the setup while **maintenance mode is ON** now prints a clear notice up front, keeps/flips the VM on the **virtio boot display** instead of `none`, and tells you to disable maintenance first (`sudo vfio --maintenance-mode` or the tray icon) — re-run the setup after the maintenance session ends and the display flips to `none`. See [Live-attach (hotplug GPU) workflow](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path).

vfio 7.x survives a **VM RENAME** (R126): the live-attach per-VM state is keyed by VM name, and renaming a VM (`virsh domrename` / undefine+define) used to orphan it SILENTLY — the hook skipped (`action=skip-not-attached`), the RX card stayed on amdgpu, and Windows booted GPU-less with no popup. `--install-live-attach` now detects the orphaned state + the rename signature (a GPU-less, state-less VM carrying the live-attach markers) and migrates it automatically (profile dir, manifest, list, legacy symlinks, per-domain stamps); the hook itself NAMES the problem at start time (`skip-not-attached-possible-rename`, journal + desktop notification with the fix), and `--live-attach-status` surfaces `orphan=<name>`. See [Live-attach (hotplug GPU) workflow](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path).

vfio 7.x hardens the **system-tray hotplug toggle against mangled CLI output** (R125): the "Toggle hotplug (currently ON/OFF)" menu label is fed by `vfio --live-attach-status`, and a recognition note that printed to stdout used to land INSIDE the machine-readable `recognized=` value — the label rendered as "Toggle hotplug (currently O[2MMISMATCH:". The status chain is now clean end-to-end: recognition notes go to stderr (never into a captured value), the per-VM `xml_has_gpu`/`gpu_fragment` flags are computed locally (they always printed 0 before — the recognition ran in a subshell, so its globals never propagated), and the tray parser TOKEN-VALIDATES every value (on/off/unknown; alive/dead/unknown), falling back to the mode file on anything else — so no future CLI output regression can ever mangle the tray UI. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).

vfio 6.0 adds reliable passthrough for **RDNA4 / RX 9070** and other cards that hit the `Unknown PCI header type 127` reset bug, plus automatic Wayland render-device pinning so your host desktop no longer crashes when the VM starts. No BIOS visit required on a dual-GPU setup. **The practical headline: an RX 9070 passed through to a Windows guest now survives a soft reboot AND a hard kill of the VM** — reboot from the Start menu and the guest comes back to a live display with no host reboot, and `virsh destroy` / force-poweroff / a BSOD no longer drops the card into the `Unknown PCI header type 127` zombie state. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card) below.

vfio 7.0 adds the **live-attach (hotplug GPU) workflow** as the recommended RDNA4 path: the VM starts WITHOUT the GPU (Windows boots on a virtual display), and after a short delay the GPU is bound to `vfio-pci` and hot-attached to the RUNNING VM — sidestepping the cold-attach-at-boot death entirely. A **virtio-win guest-agent installer** (`--install-virtio-win-guest-agent`) attaches the driver ISO so the helper's `guest-ping` poll hot-attaches the GPU the MOMENT Windows is up (~15s vs the blind 30s), and a **hotplug-ready desktop notification** pops when the GPU is ready to use. A **SBR Phase-2 force-kill recovery** (R24) re-enumerates a force-killed card (`virsh destroy` / BSOD) via Secondary Bus Reset so it's reusable without a host reboot, and a **park-keepalive monitor** proactively recovers a card that dies while parked between sessions. See [Live-attach (hotplug GPU) workflow](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path) below.

An **interactive installer menu** (`--menu`) lets you pick any of those actions from a TUI menu — full configure, switch dynamic/early binding, set up live-attach/hotswap, attach the virtio-win guest-agent ISO, apply/revert stealth tuning, verify, detect, reset — without running the whole wizard or remembering individual flags, and it loops back after each action so you can do several things in one session. See [Interactive installer menu](#interactive-installer-menu).

A **self-install** (`--install-self`) puts `vfio` on PATH at `/usr/local/bin/vfio` and drops the fish/bash/zsh completions into their vendor auto-load directories (no `source` step), so you can run `vfio ...` (no `.sh`) from anywhere with working completions; `--uninstall-self` removes both. And on a fresh install, if a prior run left a `/etc/vfio-gpu-passthrough.conf.bak.<ts>` backup (e.g. after `--reset`, or cloning the repo onto a host that already had VFIO) but the live config is missing, the wizard now **detects the backup and offers to pick up the same config** (restore the guest/host GPU BDFs + binding mode and re-apply the binding) instead of re-running the whole wizard. See [Self-install](#self-install).

The self-installed CLI also works out-of-the-box for **non-root users on shells whose PATH lacks the sbin directories** (fish, linuxbrew setups, minimal desktop sessions): `modprobe` lives in `/usr/sbin`, which regular-user PATHs often exclude — so a bare `vfio` used to die with `ERROR: Missing required command: modprobe` right after `--install-self`. The script now appends `/usr/local/sbin:/usr/sbin:/sbin` to its own PATH when missing (R57), so both the dependency checks and every `modprobe` / `runuser` / `modinfo` invocation resolve for non-root callers (a no-op under sudo/root).

An **ultimate-performance VM tuning** installer (`--install-ultimate-perf-vm-tuning`) layers maximum-throughput knobs (disk `cache=none`/`io=native`/multiqueue, scaled iothreads, aggressive cputune/numatune pinning, CPU topology + cache passthrough, no startup balloon, S3/S4 disabled, optional hugepages) on each guest-GPU VM **without disturbing the stealth tuning** — the perf patcher never touches the stealth elements, and reverting perf restores a backup that still contains stealth. See [Ultimate-performance VM tuning (stealth-safe)](#ultimate-performance-vm-tuning-stealth-safe).

A **system-tray on/off toggle** for the live-attach hotplug (`--live-attach-on` / `--live-attach-off` / `--live-attach-toggle` / `--live-attach-status`) flips a real persisted mode — not the backup-restore dance — so each shut-off guest-GPU VM is redefined from its saved with-GPU or without-GPU XML variant, and a **PySide6 system-tray applet** (native StatusNotifierItem on KDE Plasma 6) toggles it from the desktop with a zenity confirmation + pkexec auth + a notify-send result. The tray's PySide6 toolkit, zenity dialogs, notify-send, and (when packaged) configured icon theme are **auto-installed** by the tray setup when missing (R59/R60/R61/R62) — no manual package prerequisites — and the tray now launches into your real desktop session (R61 fixed the install-time display-less SIGABRT crash) with a themed icon glyph even when the configured theme is missing (R62) — and on Plasma its confirmation/status dialogs use native kdialog with zenity elsewhere (R63). Install the AMD Windows driver first, then enable hotplug from the tray. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).

A **recognition + device-fragment** live-attach mode switch (R44) replaces the frozen full-domain-XML toggle so a hotplug on/off **never** wipes unrelated VM edits — the toggle edits the live XML in place, adding/removing only the GPU (+ audio) `hostdev`, so RAM/CPU/disk, Looking Glass, and stealth/perf tuning survive every toggle (with a device-diff safety invariant that refuses to define if anything else changed). See [System-tray hotplug on/off toggle](#system-tray-hotplug-onoff-toggle-r41).

A **one-pristine-backup-per-stage + reset fresh-start** model (R43) governs every VM-XML stage backup (stealth, ultimate-perf, live-attach): each VM keeps exactly ONE pristine pre-stage snapshot — taken the first time that stage touches it and never overwritten on a re-run (so a revert always restores the real pre-stage XML) — and `--reset` wipes ALL stage backups in one pass for a clean fresh start (a re-install rebuilds them from the live VM XML). See [Stealth/perf VM tuning](#stealthperf-vm-tuning-smbios--cpu--nic--disk-serials--iothreads).

A **Looking Glass ReBAR vendor gate + explicit `<video>` default** (R44/LG) makes the Looking Glass setup AMD-safe: the optional ReBAR 64-bit MMIO sub-prompt (`-fw_cfg opt/ovmf/X-PciMmio64Mb,string=65536`, the 64GB aperture that lets a resized BAR0 map into the guest) is now offered **only for NVIDIA (10de) / Intel (8086)** guest GPUs. On AMD (1002) a resized BAR0 breaks the Windows driver on cards like the RX 6900 / 9070 — the driver loads ("the device is working properly") but the display engine fails to initialize and the physical monitor stays black, confirmed empirically — so ReBAR is **not offered** for AMD (an operator with a specific need can still add the fw_cfg manually). The LG `<video>` model default is also now explicit: **`none` for cold-attach** (the GPU is present at boot = the only display via Looking Glass; no competing virtual card), while a **virtio-gpu boot display is kept ONLY for live-attach mode=on** (the proven black-screen fix — in live-attach the GPU is absent at boot, so `video=none` would leave Windows headless and the hot-attached GPU's display would silently fail). The live-attach virtio exception is intentionally preserved.

The stealth tuning now also **spoofs the MAC OUI** (the QEMU `52:54:00` prefix → a real-vendor OUI, stable per VM) and adds **SMBIOS type 2 (baseboard) / 3 (chassis) / 17 (memory)** spoofing from the host DMI (R48g) — closing the residual Windows `VM=yes` gap the MAC + missing baseboard/chassis left open. The per-VM status checklist now splits **hypervisor-hide** (the core stripes fix) from **stealth-tune** (the cosmetic extension) into separate ✔/✖ items (R48f), anchors Looking Glass detection to the `<shmem name='looking-glass'>` device specifically (no more false-positive on a different ivshmem), and appends a **`compiled ✔/✖`** marker to the Looking Glass detail showing whether the host `looking-glass-client` binary is built (R48h). The Looking Glass setup now shows a **smart compile-client-first disclaimer** — silent (one green ✔) when the client is already compiled, a full `PREREQUISITE` banner + the install command only when it is not. See [Stealth/perf VM tuning](#stealthperf-vm-tuning-smbios--cpu--nic--disk-serials--iothreads) and [Interactive menu status panel](#interactive-menu-status-panel-r48br48h).

The **interactive `--menu` is now compact** (R48k): the flat 23-option menu is a 12-option top-level menu with one prominent **Modify VM** entry that opens a sub-menu hub — **Apply to VM** (every install action: hypervisor hide + stealth/perf, ultimate-perf, Looking Glass host setup, looking-glass-client compile, virtio-win guest-agent ISO, live-attach + toggle) and **Revert changes on VM** (every revert/remove action) + **Show VFIO status**. Most VM customizations work in **BOTH** binding modes (only live-attach needs dynamic); when there is no config yet, picking any Apply action **detects your guest-GPU VM from libvirt** and writes a minimal config so you can tune in early binding without the full wizard. The per-VM checklist gained a 10th item — **`hooked-gpu ✔/✖`** (host-level: is the libvirt qemu hook installed?) — and the Modify VM hub header shows a **GPU hook checkmark** so you see at a glance whether the dynamic-binding hook is in place. See [Interactive installer menu](#interactive-installer-menu).

The **Looking Glass client compile is now self-healing, cross-distro, and shows live progress** (R48j): `--install-looking-glass-client` detects all six package managers (dnf / pacman / apt / zypper / xbps-install / emerge), installs the official Looking Glass wiki build-dependency list for each before the clone + cmake + make, tees the build output to the terminal AND `/tmp/looking-glass-client-build.log` with `Step 1/4` … `Step 4/4` indicators (instead of going silent for minutes), and is **self-healing** — if cmake configure fails on a missing pkg-config module (e.g. `fuse3>=3.10`), it parses the error, auto-installs the matching distro package, and retries (up to 3 attempts). See [Interactive menu status panel](#interactive-menu-status-panel-r48br48h).

### Keeping the RX 9070 alive: soft reboot, hard kill, and the zombie card

> **The practical result — on an RX 9070 / 9070 XT / 9070 GRE passed through to a Windows guest:**
>
> - ✅ **Windows soft reboot works.** Reboot the guest from the Start menu and it comes back to a live display — no host reboot, no frozen OVMF screen, the card never leaves the bus.
> - ✅ **Hard-killing the VM works.** `virsh destroy` / force-poweroff / a guest BSOD does not drop the card into the `Unknown PCI header type 127` zombie state; the next VM start either reuses the still-parked card or recovers it cleanly instead of crashing qemu.
> - 🔧 **The technique that makes the soft reboot reliable** is a **pre-FLR Gen1 PCIe downtrain + adaptive post-FLR link restore**: force the upstream switch port's target link speed to Gen1 *before* the function-level reset so the retrain always succeeds, then restore the link to the hardware's actual max (Gen5 on Gen5 boards, Gen4 on slower slots) with a bounded fallback. Without it, the RX 9070 family's on-card PCIe switch fails to retrain the link after an FLR and the card wedges — that is the exact failure this solves.

**Why soft reboot now works:** with `on_reboot=restart` (warm reboot), qemu never releases the vfio device, so the PCIe link stays up and the card survives — but the GPU's display engine wedges in the old guest's framebuffer and OVMF cannot re-POST (frozen screen). A systemd service (`vfio-reboot-flr.service`, installed by `--install-dynamic-binding`) watches libvirt for the guest `Rebooted` lifecycle event and does a soft function-level reset (`echo 1 > /sys/.../reset`) to clear the display wedge **without dropping the PCIe link**, then the Gen1-downtrain + adaptive restore (below) brings the link back reliably so OVMF re-POSTs on a live GPU — no host reboot needed. Gated to the RX 9070 family (vendor `1002`, device `7550` — the RX 9070, 9070 XT, and 9070 GRE all share that ID).

**Why hard kill now works:** a hard kill (`virsh destroy` / force-poweroff / BSOD) tears the VM down through the libvirt `stopped`/`release` hook. The card is left **parked on vfio-pci** (the safer default, `VFIO_DYNAMIC_REBIND_HOST=0`) so it never re-enters amdgpu and never hits the D3cold exit that drops it off the bus; if it died anyway during the kill, a release-time `remove`+`rescan` recovery is attempted immediately, and the next `--bind-now` is gated by a cooldown readiness probe + an alive-check that either waits for the card to recover or aborts the VM start cleanly with an actionable message instead of handing qemu a dead card. That is the three-layer zombie recovery detailed further below.

The rest of this section details the three mechanisms behind those two results. The hardest remaining RX 9070 / RDNA4 passthrough problems are **not** the first bind — they are what happens *after* the VM is running: the guest warm-reboot display wedge, the post-FLR Gen5 link that won't come back, and the card that dies into "zombie mode" on a rapid stop/start. vfio 6.0 has a concrete, working mitigation for each. This is the part that makes the script more than a general VFIO helper.

**1. Soft reboot keeps the card alive (reboot-FLR monitor).** With `on_reboot=restart` (warm reboot), qemu never releases the vfio device, so the PCIe link stays up and the card survives — but the GPU's display engine wedges in the old guest's framebuffer and OVMF cannot re-POST (frozen screen). A systemd service (`vfio-reboot-flr.service`, installed by `--install-dynamic-binding`) watches libvirt for guest reboot lifecycle events and does a soft function-level reset (`echo 1 > /sys/.../reset`) on the guest GPU to clear the display wedge **without dropping the PCIe link**, so OVMF re-POSTs and the guest reboots cleanly — no host reboot needed. Gated to the RX 9070 family (vendor `1002`, device `7550` — the RX 9070, 9070 XT, and 9070 GRE all share that ID).

**2. Gen1-downtrain + adaptive link restore (the technique that makes the FLR reliable).** A bare FLR on the RX 9070 family drops the link and the on-card PCIe switch fails to retrain it at Gen5. The fix, verified on ASUS TUF X570-PLUS + RX 9070:
  - **before** the FLR: force the upstream switch port's target link speed to **Gen1** (`LnkCtl2` low nibble = 1) and retrain, so the link downtrains to Gen1 immediately — Gen1 retrains fast and always succeeds;
  - **after** the FLR: adaptively restore the link to the hardware's **actual** max — Gen5 on Gen5 boards, Gen4 on slower slots — instead of blindly forcing Gen5.
  The restore reads the upstream port's sysfs `max_link_speed` / `current_link_speed`, keeps a proven slower gen when the link was already running below cap (slower slot / signal integrity / Gen4 board), and does a **bounded descent** (Gen5 → Gen4 → … → Gen1) accepting the highest gen the link actually negotiates at — so a board that only retrains Gen4 after an FLR settles at Gen4 instead of failing. Link **width** is logged too (an x16→x8 degradation from a bad slot/cable is otherwise invisible), a GPU-endpoint alive-check catches a wedged GPU behind a live link, the SKU (9070 / 9070 XT / 9070 GRE, told apart by PCI revision) is named in the log, and an optional `VFIO_REBOOT_FLR_MAX_GEN` cap (1–6) lets you pin the restore to a lower gen on boards that never retrain the card's full cap.

```mermaid
sequenceDiagram
    autonumber
    participant G as Guest OS
    participant Q as qemu + vfio-pci
    participant M as vfio-reboot-flr monitor
    participant U as upstream PCIe switch port
    participant C as RX 9070 (Navi 48)

    Note over G,C: VM running, GPU passed through, PCIe link up at Gen5.
    G->>Q: guest warm reboot (on_reboot=restart)
    Note over Q: qemu never releases the vfio device — link stays up, card survives.
    Q->>M: libvirt lifecycle Rebooted event
    M->>M: domain_has_gpu? yes → apply soft FLR
    Note over M,U: Pre-FLR Gen1 downtrain (RX 9070 family only)
    M->>U: read max/current link speed + width (sysfs)
    M->>U: set LnkCtl2 target = Gen1, retrain
    U->>C: link downtrains to Gen1 (fast, reliable)
    M->>C: echo 1 > /sys/.../reset (soft FLR, clears display wedge)
    Note over M,U: Post-FLR adaptive link restore
    M->>U: pick target = cap, or current if below cap (slower slot)
    M->>M: optional VFIO_REBOOT_FLR_MAX_GEN cap
    loop bounded descent Gen5 → Gen1
        M->>U: set LnkCtl2 target = GenN, retrain
        U->>C: link retrains
        M->>U: read current_link_speed + width
        alt negotiated >= GenN
            M->>M: accept highest stable gen, break
        else below target
            M->>M: drop one gen, retry
        end
    end
    M->>C: _gpu_alive? vendor + config not all-ff
    Note over G: OVMF re-POSTs on a live GPU — guest reboots, no host reboot.
```

**3. Zombie mode after stop/reboot, solved in practice.** A rapid VM stop/start (or a stop → reboot) can drop the RX 9070 off the PCI bus on the D3cold exit — the card looks "alive" per the cached vfio-pci driver symlink but its config space reads all `0xff`, and qemu crashes with `Unknown PCI header type 127`. vfio 6.0 handles this at three layers instead of letting qemu crash:
  - **release-time zombie recovery**: on VM stop (`--release`), if the card is already dead, attempt a `remove` + PCI `rescan` immediately while it is in a fresher state (a healthy card is never touched, so the parked-on-vfio-pci invariant is preserved);
  - **cooldown readiness probe**: on the next VM start within `VFIO_DYNAMIC_COOLDOWN_SECONDS` (default 10s), actively poll the card's liveness (`vendor` sysfs + live config space) until it recovers or the window expires — a card that recovers early proceeds immediately, a card still dead after the window fails with an actionable "card needs a host reboot" message;
  - **alive-check + clean abort**: before reporting bind success, read `vendor` sysfs + live config space (rejecting `0xffff` / all-`0xff`); a dead card gets one PCI reset + remove/rescan attempt, and if still dead the VM start is aborted cleanly so libvirt never hands qemu a dead card (the success log says `bound to vfio-pci (verified, alive)`).

```mermaid
flowchart TD
    Stop([VM stop --release]) --> Dead{card alive?<br/>vendor + config space}
    Dead -- yes --> Park([leave on vfio-pci<br/>record stop timestamp])
    Dead -- no --> RR[remove + PCI rescan<br/>release-time zombie recovery]
    RR --> Back{reappeared + alive?}
    Back -- yes --> Park
    Back -- no --> WaitDead([next bind-now reports<br/>host reboot needed])
    Start([VM start --bind-now]) --> Cool{within cooldown<br/>VFIO_DYNAMIC_COOLDOWN_SECONDS?}
    Cool -- no --> Bind([proceed to bind])
    Cool -- yes --> Probe[actively poll liveness<br/>until alive or window expires]
    Probe --> AliveNow{alive?}
    AliveNow -- yes --> Bind
    AliveNow -- no --> Abort1([abort VM start cleanly<br/>card needs a host reboot])
    Bind --> Already{already on vfio-pci?}
    Already -- no --> DoBind[unbind amdgpu, bind vfio-pci]
    Already -- yes --> Alive2{alive?<br/>alive-check}
    Alive2 -- yes --> OK([bound, verified alive])
    Alive2 -- no --> Reset[PCI FLR + remove/rescan]
    Reset --> Alive3{alive?}
    Alive3 -- yes --> OK
    Alive3 -- no --> Abort2([abort VM start cleanly<br/>Unknown PCI header type 127])
    DoBind --> OK

    classDef ok fill:#2d6a4f,stroke:#1b4332,color:#fff
    classDef bad fill:#9d0208,stroke:#6a040f,color:#fff
    classDef check fill:#003566,stroke:#001233,color:#fff
    classDef neutral fill:#3a3a3a,stroke:#111,color:#fff
    class Park,OK,Bind,DoBind ok
    class WaitDead,Abort1,Abort2 bad
    class Dead,Back,Cool,AliveNow,Alive2,Alive3,Probe,Reset,RR check
    class Stop,Start,Already neutral
```

These three mitigations run automatically once `--install-dynamic-binding` is in place — no per-reboot manual steps. Follow them live with `journalctl -t vfio-reboot-flr -f` (reboot-FLR monitor) and `journalctl -t vfio-dynamic -f` (bind/release + zombie recovery).

## Live-attach (hotplug GPU) workflow — the recommended RDNA4 path

The hardest remaining RX 9070 / RDNA4 problem is **not** the first bind — it is the **cold-attach-at-boot death**: on the first VM start (or a parked restart), qemu's attach-time bus reset kills the card before the AMD Windows driver can stabilize it. The live-attach (hotplug GPU) workflow sidesteps this entirely: the VM starts WITHOUT the GPU (Windows boots on a virtual display), and after a short delay the GPU is bound to `vfio-pci` and hot-attached to the RUNNING VM via `virsh attach-device --live` — handed to a driver-ready guest instead of cold-attached at boot. This is the recommended path for RX 9070 / RDNA4.

### The one-command dynamic-install chain (RDNA4)

A single `--install-dynamic-binding` run walks the whole RDNA4 chain in one prompted sequence:

1. **Dynamic binding** — `amdgpu` loads first, a libvirt qemu hook switches the guest GPU to `vfio-pci` only when a VM that has it attached is started.
2. **Live-attach (opt-in, default N)** — strips the GPU hostdev from the VM XML (a full backup is saved per VM), installs the live-attach helper + hook + bind script.
3. **virtio-win ISO attach (opt-in, default N, gated on live-attach)** — attaches the virtio-win driver ISO as a SATA CD-ROM to each guest-GPU VM so you can install the QEMU guest agent inside Windows.

```fish path=null start=null
sudo ./vfio.sh --install-dynamic-binding
```

The full live-attach flow on VM start:

```mermaid
flowchart TD
    HOST(["Host boot / cold boot"]) --> AMG["Card on amdgpu"]
    AMG --> VMSTART(["virsh start win11"])
    VMSTART --> HOOK["Libvirt qemu hook — prepare phase"]
    HOOK --> HELPER["Live-attach helper launches<br/>setsid-detached, anti-deadlock"]
    HELPER --> WAIT{"Windows up?"}
    WAIT -->|Agent installed| GPING["guest-ping responds (~15s)"]
    WAIT -->|No agent| FDELAY["Fixed-delay fallback (30s)"]
    GPING --> BIND["Bind GPU to vfio-pci<br/>Gen1-downtrain + FLR + Gen5-restore<br/>D0-lock"]
    FDELAY --> BIND
    BIND -->|bind fails| NBFAIL["Notify: GPU hot-plug failed (critical)"]
    NBFAIL --> ENDFAIL(["Abort — check journalctl"])
    BIND -->|bind ok| ATTACH["virsh attach-device --live (timeout 60s)"]
    ATTACH -->|success| READY["Notify: GPU hot-plug ready (normal)"]
    ATTACH -->|fail / timeout| NAFAIL["Notify: GPU hot-plug failed (critical)"]
    NAFAIL --> ENDFAIL
    READY --> SESSION(["Windows session on the GPU"])
    SESSION --> SHUT{"VM stop event"}
    SHUT -->|Clean shutdown| PARK["Card stays parked on vfio-pci<br/>D0-lock, REBIND_HOST=0"]
    SHUT -->|"Force-kill / virsh destroy / BSOD"| DEAD["Card drops off PCI bus"]
    PARK --> KEEP["Park-keepalive monitor watches"]
    DEAD --> SBR["R24 SBR Phase-2<br/>escalate to Secondary Bus Reset<br/>then rescan"]
    SBR --> PARK2["Card re-enumerated, parked on vfio-pci"]
    PARK2 --> REUSE(["Reusable by next VM start<br/>NO host reboot"])
    KEEP --> REUSE
    REUSE --> VMSTART
```

### The live-attach helper

The generated helper (`/usr/local/sbin/vfio-live-attach.sh`, launched by the libvirt hook on VM `prepare`) does three things:

- **Smart handoff via `guest-ping`**: polls the QEMU guest agent (`virsh qemu-agent-command ... guest-ping`) so the GPU hot-attaches the MOMENT Windows userspace is up — often ~15s instead of the full 30s blind fixed delay. The QEMU guest-agent `<channel>` is auto-injected into the VM XML by `install_live_attach`. **Fixed-delay fallback**: if the agent is not installed in Windows yet (or no channel), the helper proceeds after `VFIO_DYNAMIC_LIVE_ATTACH_DELAY` (default 30s) — nothing breaks until the agent is installed.
- **Hotplug-ready desktop notification**: fires `notify-send` (broadcast to every `/run/user/<uid>` via `runuser`, same pattern as the park-keepalive monitor) on attach success (*"GPU hot-plug ready — ready to use"*, normal urgency) and on bind/attach/missing-XML failures (*"GPU hot-plug failed"*, critical urgency). You see the GPU is ready without watching the journal.
- **Anti-deadlock**: launched `setsid`-detached with `</dev/null >>log 2>&1 &` so the helper does NOT hold the libvirt hook's stdout/stderr pipe open (a bare `&` child would make libvirt wait for EOF and block qemu start until the helper timed out — observed 92s-late VM start).

### virtio-win guest-agent installer (smart handoff)

`--install-virtio-win-guest-agent` resolves the virtio-win driver ISO and attaches it as a **SATA CD-ROM** to each shut-off guest-GPU VM (idempotent — skips a VM that already has it; auto-assigns a free `sdX` target; `virt-xml-validate` + `virsh define`). Then you run `virtio-win-guest-tools.exe` inside Windows to install the agent + all virtio drivers.

**Distro-aware ISO resolution** (R28b/R30):
- **Fedora/RHEL-family (dnf)**: `virtio-win` is NOT in the default repos — the script adds the fedorapeople virtio-win repo first (`curl`/`wget` the `.repo` to `/etc/yum.repos.d/virtio-win.repo`), then `dnf install virtio-win` → ISO lands at `/usr/share/virtio-win/virtio-win.iso`.
- **openSUSE (zypper)**: tries `zypper in virtio-win`; on failure points to the direct RPM download.
- **Debian/Ubuntu (apt) / Arch/CachyOS (pacman)**: no official virtio-win package → prints the links so you download the ISO yourself to `/var/lib/vfio-dynamic/virtio-win.iso` and re-runs. **No 270MB ISO auto-download** — link-only.
- A user-provided ISO at `/var/lib/vfio-dynamic/virtio-win.iso` is picked up automatically.

Driver ISO archive (all released versions): `https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/?C=M;O=A`

### SBR Phase-2 force-kill recovery (R24)

A force-killed VM (`virsh destroy` / force-poweroff / BSOD) drops the RX 9070 off the PCI bus. The lighter Phase-1 `remove+rescan` recovery often **fails** on Navi 48. The bind script and the park-keepalive monitor now **escalate to a Secondary Bus Reset** (`_secondary_bus_reset` — RST# pulse on the upstream port via BridgeCtl `0x3E` bit 6) + rescan, so the force-killed card is re-enumerated, parked back on `vfio-pci`, and reusable by the next live-attach — **without a host reboot**. Works for both live-attach and standard dynamic binding (shared release path + keepalive). LIVE-verified: the card survived `virsh destroy`, stayed parked on `vfio-pci`, and the VM restarted on the same card without a host reboot.

### Park-keepalive monitor

A systemd service (dynamic binding only, installed automatically) that periodically checks whether the guest GPU parked on `vfio-pci` between VM sessions is still alive, and proactively runs the same `remove+rescan` → SBR Phase-2 recovery if it has died — the PROACTIVE complement to the reactive release-time zombie recovery. It catches a card that dies while parked BETWEEN VM stop/start events, not just at the moment of VM stop. Disable via `VFIO_DYNAMIC_PARK_KEEPALIVE=0` in `$CONF_FILE`. Includes a systemd-sleep resume hook (S3/S4 sleep is a common D3cold trigger) and a backoff streak with a one-time notify threshold.

### Idempotency + the stale-helper fix (R26/R31)

- **R26**: a re-run of `--install-live-attach` (or accepting the dynamic-install prompt) when live-attach is already active detects the already-active state and prints the green *"✔ Live-attach is already active"* banner + returns 0, instead of a confusing *"No shut-off VMs found"* error.
- **R31**: the already-active path now **regenerates the helper + hook + bind-script before returning**. Without this, a re-run that hit the idempotency path shipped a stale helper on disk (pre-R27, no `_notify_desktop`) and the hotplug-ready desktop notification never fired even though the attach succeeded. A re-run now deploys helper code updates instead of shipping a stale helper.

### Revert / uninstall

- `sudo ./vfio.sh --install-dynamic-binding` — restores normal binding + re-attaches the GPU from the per-VM backup + detaches the virtio-win ISO CD-ROM (the uninstaller only removes a cdrom whose source is one of the two script-managed ISO paths — a real optical drive or a different ISO is never touched).
- `sudo ./vfio.sh --reset` — full cleanup (removes live-attach, the ISO CD-ROM, vBIOS pins, monitors, hook, conf).

### System-tray hotplug on/off toggle (R41)

vfio 7.2 adds a **real on/off switch** for the live-attach hotplug — a persisted mode you can flip without the per-VM XML backup-restore dance — exposed both on the CLI and from a **system-tray applet**. The workflow the user asked for: **install the AMD Windows driver first, then enable hotplug from the tray.**

**The mode switch (not backup-restore).** `install_live_attach` now saves **both** per-VM XML variants up front:
- `live-attach-vm-with-gpu-<dom>.xml` — the original dumpxml (GPU present) → used when mode = **off** (normal dynamic binding; the VM boots with the GPU);
- `live-attach-vm-without-gpu-<dom>.xml` — the GPU-stripped XML → used when mode = **on** (the VM boots on a virtual display and the helper hot-attaches the GPU once Windows is up).

Toggling just `virsh define`s the right saved variant and flips the mode — a positive, symmetric switch. The mode lives in a **world-readable** file `/var/lib/vfio-dynamic/live-attach-mode` (single line `on`/`off`, 0644) so the user-session tray applet and the libvirt hook can read it **without root** and without sourcing the root-owned conf, plus a `VFIO_LIVE_ATTACH_MODE` conf key. **Default-on fail-safe:** a missing or garbage mode file is treated as `on` (pre-R41 = hotplug active), so the hook and `--live-attach-status` never mis-report a pre-R41 setup as off. The hook launches the live-attach helper only when `mode=on` AND `VFIO_DYNAMIC_LIVE_ATTACH=1` AND the domain is in the live-attach VM list; otherwise it falls through to standard dynamic binding (`--bind-now`).

**Recognition + device fragments (R44) — unrelated VM edits survive every toggle.** The R41/R42 frozen-full-domain-XML switch above is **superseded** in vfio 7.3: a toggle no longer `virsh define`s a saved with-GPU/without-GPU dump taken at install time (which would wipe any edit made afterward in virt-manager — RAM/CPU/disk, Looking Glass `<shmem>`, stealth/perf tuning). Instead the **CURRENT libvirt domain XML** (`virsh dumpxml`) is the single source of truth, and the only on-disk state is small **device fragments** (`profiles/<dom>/devices/{gpu,gpu-audio}.xml`) + a derived manifest. A mode switch **edits the live XML in place** — adding/removing ONLY the GPU (+ audio) `hostdev` — so every unrelated device survives unchanged:
- `profile_recognize` reads the live XML and classifies the mode (has the GPU `hostdev` → `off`; no GPU but a saved fragment → `on`; neither → `unknown`), writes/updates a per-domain manifest, and reconciles the mode file (live XML wins; on a disagreement it prints a `MISMATCH` and rewrites the file).
- `profile_apply_mode` does the in-place edit: `on` extracts the GPU (+ first audio) fragment from the CURRENT XML (overwriting so `rom file=`/address tweaks stay current) then strips ONLY those `hostdev`s; `off` re-inserts them from the saved fragment. It runs **shut-off only**, enforces a **device-diff safety invariant** (a whitespace-normalized fingerprint of every `<devices>` child except the GPU/audio `hostdev`s must be identical before vs after — it REFUSES to define if anything else changed), and `virt-xml-validate`s before `virsh define`.
- **One-release fallback:** if the GPU fragment is missing on a toggle off (e.g. upgraded from a pre-R44 install), it tries ONCE to recover the fragment from an old full backup, then **refuses** rather than invent a `hostdev` from vendor:device IDs — so you re-add the GPU in virt-manager once, or re-run `--install-live-attach` (VM shut off with the GPU in its XML) to recreate the fragment.
- `live_attach_toggle` recognizes each shut-off VM, resolves the target (`on`/`off` force, or `toggle` = flip the RECOGNIZED mode), applies it, and flips the global mode file ONLY if ≥1 shut-off VM was actually redefined — a running/refused/unknown run prints a mismatch instead of silently flipping the file. The libvirt hook also gained a recognition guard (if `mode=on` but the XML already has the GPU, no second hotplug), and the tray applet shows the RECOGNIZED mode and turns yellow ("XML not updated yet") when the mode file disagrees with the recognized mode.

**Boot-display pin — keep the GPU's guest PCI slot free (R44 follow-up).** In mode=on the GPU `hostdev` is stripped from the persistent XML, so the GPU's dedicated `pcie-root-port` (e.g. guest bus 0x06) is free at boot. The live-attach boot display (a virtio-gpu, added so Windows is not headless while the GPU is absent) is now **pinned to a different `pcie-root-port`** whose bus is NOT the GPU's and NOT the audio's reserved guest bus. Without this pin libvirt auto-placed the boot display on the freed GPU slot (bus 0x06), and the later `virsh attach-device --live` of the GPU at its fixed guest address (bus 0x06, via `VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR=1`) **collided** → libvirt reassigned the hot-plugged GPU to another bus (e.g. 0x07) → Windows saw a **new** device instance instead of the one it installed the AMD driver against → Device Manager *"No drivers are installed for this device"* (Code 28), black screen. The pin leaves the GPU's slot free so the hot-plugged GPU lands at the same slot Windows knows → the AMD driver starts. Reserved buses are read from the per-VM device fragments (`profiles/<dom>/devices/{gpu,gpu-audio}.xml`) and passed to the patcher via `VFIO_LA_RESERVED_GUEST_BUSES`. **Important — a hot-plugged GPU has no UEFI GOP framebuffer** (OVMF only runs the option ROM for boot-present devices), so on a *fresh* Windows install with no AMD driver the card is still Code 28 regardless of slot: hotplug needs **one priming cold-attach boot** (`--install-dynamic-binding`, then install Adrenalin) so the driver binds to the GPU's guest slot; after that, hotplug reuses that exact slot. Cold-attach remains the reliable path.

**CLI flags:**
- `--live-attach-on` / `--live-attach-off` — set the mode explicitly (idempotent).
- `--live-attach-toggle` — flip the current mode (also what the tray calls).
- `--live-attach-status` — machine-readable: `installed=0|1`, `mode=on|off`, one `vm=<dom>:<state>` line per guest-GPU VM. Read-only; does not require root (the tray consumes it on launch).

```fish path=null start=null
sudo vfio --live-attach-on       # hotplug ON  (VM boots without GPU; helper hot-attaches)
sudo vfio --live-attach-off      # hotplug OFF (VM boots with the GPU; normal dynamic binding)
sudo vfio --live-attach-toggle   # flip the current mode (the tray uses this)
vfio --live-attach-status        # read-only state (no root needed)
```

**System-tray applet (`/usr/local/bin/vfio-hotplug-tray`).** A PySide6 `QSystemTrayIcon` app — KDE Plasma 6 uses the StatusNotifierItem protocol natively (Qt6), so the icon actually appears (XEmbed / `zenity --notification` would be invisible on Plasma 6). It reads the world-readable mode file (no root), refreshes its icon/tooltip every 2s, and the **Toggle hotplug** menu item runs a `zenity --question` confirmation → `pkexec vfio --live-attach-toggle` → `notify-send` with the result (normal urgency on success, critical on failure). A **Status…** menu item shows the full `--live-attach-status` output in a zenity info dialog. A per-user **autostart** desktop file (`~/.config/autostart/vfio-hotplug-tray.desktop`, installed for `SUDO_USER`) starts it on next Plasma login, and the installer best-effort launches one instance immediately. The icon itself is clickable — **left-click** toggles the hotplug (same zenity confirmation → pkexec → notify-send flow, so a stray click never changes anything silently), **middle-click** opens the Status dialog, and **right-click** pops the context menu (Toggle / Status / Quit).

**ReBAR / AMD-display banner (R45).** The tray applet also watches for the AMD ReBAR black-screen trap: it reads `/proc/cmdline` (world-readable, no root) + the guest GPU vendor from the conf, and when the guest GPU is AMD **and** `amdgpu.rebar=0` is missing from the kernel cmdline it shows a `⚠ ReBAR is ON — AMD display will go black` menu item — clicking it pops a zenity info dialog naming the fix (`amdgpu.rebar=0` on the kernel cmdline, or `sudo vfio --install-dynamic-binding --amd-rebar`; `amdgpu.resizable_bar` is NOT a real param and is silently ignored) — and appends a warning line to the tooltip. When the param is present the banner is absent so the tray stays clean. `--live-attach-status` now also emits `rebar_ok=0|1` (text + JSON) so non-GUI tooling can detect the at-risk state.

**Polkit policy.** A scoped policy (`/usr/share/polkit-1/actions/dev.vfio.live-attach-toggle.policy`, action `dev.vfio.live-attach-toggle`) allows `pkexec` to run **only** `/usr/local/bin/vfio --live-attach-toggle` with `auth_admin_keep` (so repeated tray toggles don't re-prompt every time) + a friendly KDE auth message + `allow_gui=true`. Without it pkexec falls back to the generic `org.freedesktop.policykit.exec` auth (still works, just re-prompts each time).

**Toggle OFF always restores the GPU to virt-manager (R43b).** Turning hotplug OFF redefines each shut-off guest-GPU VM from its saved with-GPU XML variant, so the PCIe GPU reappears in virt-manager and the VM boots normally under standard dynamic binding. If that with-GPU variant is missing or stale, `_la_ensure_with_gpu_variant` rebuilds it from the legacy backup / current XML / saved device XMLs — the operator never has to re-add the GPU by hand. (R43b fixed a latent bug where the GPU-presence check used a literal BDF grep that never matched libvirt's split `domain=/bus=/slot=/function=` attributes, so toggle OFF could skip the VM and leave the GPU removed; the check now reconstructs the BDF with awk, the same parser the install path uses.)

**Requirements (best-effort install).** The tray needs PySide6 (`python3-pyside6`), `zenity`, `pkexec`/polkit, and the self-installed `vfio` CLI (`--install-self`). **R59: PySide6 is no longer a manual prerequisite** — when it is not importable, the tray install **auto-installs the distro package first, with no prompts** (openSUSE: `python3-pyside6` — with an automatic retry using the exact versioned name for your python, e.g. `python313-pyside6`; Fedora/RHEL: `python3-pyside6`; Debian 13+/Ubuntu 24.10+: the `python3-pyside6.qtwidgets`/`.qtnetwork` module subpackages; Arch: `pyside6`; Alpine: `py3-pyside6`; Void: `python3-PySide6`), and the **import re-check** (the exact import the applet performs) decides success — not the package manager's exit code. Only if that fails (offline / repo error / package unavailable / no package manager / no sudo) does the old skip-with-hints behavior run, now with the full per-distro manual-command list; the CLI toggle still works either way. **R60: zenity is no longer a manual prerequisite either** — when `zenity` is not installed, the tray install auto-installs the distro package (`zenity`, the same name on every distro) with no prompts, with the `have_cmd zenity` re-check as the success criterion and the same never-fatal fallback; with R58+R59+R60 the tray install is fully hands-off on a fresh distro. `pkexec`/polkit is deliberately NOT auto-installed (a core systemd desktop component present wherever a system tray can exist; a missing pkexec surfaces at toggle time as the tray's critical notify). **R61 (crash fix):** the install-time launch previously inherited the display env from the sudo session (which strips `WAYLAND_DISPLAY`/`DISPLAY`), so the applet started display-less and **Qt aborted with SIGABRT** ("could not connect to display" — two coredumps observed at install time); the launch now discovers your real desktop session's display env, the applet exits cleanly with an actionable message if ever started display-less, and **notify-send** (the toggle-result notifications) is auto-installed when missing — best-effort, never blocks the tray. **R62:** the CONFIGURED icon theme is also checked: when it is missing (e.g. a third-party store theme like Snowy that is not packaged in any distro repo) the tray setup auto-installs the distro package if one exists (breeze/adwaita/papirus/yaru/hicolor), otherwise prints guidance — and the applet retries the glyph with a known-good fallback theme, so the tray icon stays themed regardless. **R63:** on KDE the applet uses **kdialog** for its confirmation/status dialogs (native Plasma look; the install-time launch forwards the desktop identity so the choice is deterministic, and kdialog is best-effort auto-installed when missing — 'kdialog' is the package name everywhere); zenity remains the universal fallback. For the one remaining manual prerequisite: if the self-installed `vfio` CLI is absent, `install_live_attach` notes it and skips the tray (the CLI toggle still works) — run `--install-self` first. The tray, polkit policy, and autostart file are removed by `--reset`, `--install-early-binding`, and `remove_live_attach` — the auto-installed PySide6, zenity, libnotify (notify-send), icon theme, and kdialog packages themselves are shared system packages and are deliberately NOT auto-removed (see `--uninstall-self` for the manual removal command). Toggling does **not** uninstall live-attach — use `--install-dynamic-binding` for a full revert.

### Stealth/perf VM tuning (SMBIOS / CPU / NIC / disk serials / iothreads)

vfio 6.0 also absorbs the Stealthy-VM tuning (MIT-licensed, by Fredrik Bäckström) so a Windows guest looks more like a real desktop PC and gets perf tuning — applied directly to the detected guest-GPU VMs at install time, with verification before anything is redefined.

**What it does** (to each shut-off VM that has the guest GPU attached):
- **Hypervisor hide** (the core): `hyperv vendor_id=GENUINE00000` + `kvm hidden` + `vmport off` (so the AMD Windows driver installs the real display driver and the VMware backdoor port does not report a VM).
- **CPU**: `host-passthrough` + the `hypervisor` CPUID bit disabled; QEMU `-cpu host,kvm=off,hypervisor=off,hv_vendor_id=null,invtsc=on`.
- **SMBIOS spoofing** from the **host's real DMI** (`/sys/class/dmi/id/*`) — BIOS vendor/version/date + system manufacturer/product + **baseboard** (type 2) + **chassis** (type 3) + **memory** (type 17), all with **stable per-VM serials** derived from the VM UUID hash so a re-tune does NOT churn the Windows hardware fingerprint / digital license. So the VM's SMBIOS matches your actual hardware, not a generic ASUS B550 (falls back to defaults if DMI is unreadable).
- **MAC OUI spoof** (R48g): the NIC model → `e1000e` AND the MAC address is replaced — the QEMU/KVM OUI prefix `52:54:00` (the single most reliable automated VM tell; a real desktop NIC never has it) is swapped for a real-vendor OUI (Intel/ASUS/Realtek/Gigabyte) with deterministic last-3-octets from the VM UUID, so a re-tune keeps the same MAC (DHCP leases / Windows network profile stay stable). A real/user-set MAC is left untouched.
- **Devices**: randomized disk serials; `memballoon=none`; tablet input removed (USB mouse kept); `hypervclock` off; TSC native.
- **Perf**: `iothreads=1`, host-aware `cputune` (vCPU/emulator/iothread pinning based on host core count), disk iothread assignment.
- **Preserves your existing `<qemu:commandline>` args** (e.g. Looking Glass `kvmfr`) — it dedupes its own `-cpu`/`-smbios` pairs instead of wiping the commandline, so re-running is idempotent.

**Honest ceiling (R48g).** The XML-level stealth above defeats the *casual* VM detection (CPUID hypervisor bit + SMBIOS 0/1/2/3/17 + MAC OUI + NIC model + vmport). Deeper tells — the SMBIOS VM bit, BIOS vendor `SeaBIOS`, ACPI OEM `BOCHS`, the FADT `QEMU` hypervisor-vendor string, the disk model `QEMU HARDDISK`, the `QEMU0001/0002/VGID` ACPI device _HIDs — require a **patched QEMU binary** (e.g. `dsecuma/qemu-anti-detection`) and cannot be defeated from libvirt XML alone. Timing attacks (RDTSC) cannot be fully hidden at all. This is cosmetic realism + perf tuning, **not** an anti-cheat bypass. (Note: "Virtualization: Enabled" in Task Manager / `msinfo32` is the CPU SVM/VT-x bit, which every modern physical PC shows — it is NOT a VM tell; `host-passthrough` deliberately passes it through so the VM looks consistent with bare metal.)

**Safety / verify-before-define**: for each VM it dumps + backs up the XML, runs the tuning on a temp copy, validates with `virt-xml-validate`, and prompts before `virsh define`. Running VMs are skipped. `--dry-run` shows a `diff -u` of the changes.

```fish path=null start=null
# During a dynamic install (opt-in prompt, default N):
sudo ./vfio.sh --install-dynamic-binding --stealth-vm-tuning

# Re-apply/refresh tuning on existing VMs without the full wizard:
sudo ./vfio.sh --install-stealth-vm-tuning

# Preview the changes without redefining (dry-run diff per VM):
sudo ./vfio.sh --install-stealth-vm-tuning --dry-run

# Revert a VM from its most recent *_stealth_*.xml backup:
sudo ./vfio.sh --reset-stealth-vm-tuning

# Check tuning status (in --detect / --verify):
sudo ./vfio.sh --verify
```

Backups go to `STEALTH_VM_BACKUP_DIR` (conf key, default `$HOME/Desktop`, falls back to `/var/lib/vfio-stealth-vm/backups`). `--reset` does NOT revert VM XMLs — use `--reset-stealth-vm-tuning` for that. This is cosmetic realism + perf tuning, **not** an anti-cheat bypass.

**VM XML backups — one pristine per stage + reset fresh-start (R43).** Every stage that modifies a guest-GPU VM's XML (stealth, ultimate-perf, live-attach) keeps exactly ONE pristine pre-stage backup per VM — taken the first time that stage touches the VM and never overwritten on a re-run, so a revert always restores the real pre-stage XML instead of an already-modified copy. The shared once-only writer (`_save_pristine_vm_backup`) skips the write when a backup already exists; stealth/perf additionally skip writing when the VM is already tuned, so a "pristine" backup is never fabricated from already-tuned XML. `--reset` wipes every stage backup in one pass (`_wipe_vm_stage_backups`) for a clean fresh start — a re-install then rebuilds each stage's single pristine backup from the live VM XML (the hugepages owned-count files are NOT backups and are freed separately). Backups are taken at every trigger point: the standalone `--install-*` flags, the `--menu` GUI, and the dynamic install flow all route through the same `install_*` functions that snapshot the pristine XML.

### Ultimate-performance VM tuning (stealth-safe)

vfio 7.1 adds a SEPARATE, more aggressive **ultimate-performance** VM tuning installer that layers maximum-throughput knobs on each shut-off guest-GPU VM, **while keeping the stealth tuning intact**. The stealth tuning (vendor_id, kvm hidden, vmport, SMBIOS, e1000e NIC, disk serials, memballoon=none, hypervclock/TSC, QEMU -cpu/-smbios) is never touched by the perf patcher — a stealth-tuned VM stays stealth-tuned through a perf pass, and reverting perf restores a pre-perf backup that still contains stealth.

**What it does** (to each shut-off VM that has the guest GPU attached):
- **Disk I/O** (the biggest safe win): `cache=none` (O_DIRECT, no double cache) + `io=native` (Linux AIO, best latency) + `discard=unmap` (SSD trim passthrough); virtio-blk multiqueue `queues=<vcpu>`; per-disk `iothread` round-robin assignment.
- **iothreads scaling**: bumps `<iothreads>` to `min(vcpu,4)` and round-robin-assigns disks across them (the stealth `iothreads=1` is upgraded, not duplicated — idempotent).
- **cputune + numatune (aggressive pinning)**: reads host topology (`lscpu` + `/sys/devices/system/node`); pins vCPUs to physical cores, `emulatorpin` to a housekeeping core, `iothreadpin` per iothread. `numatune` memory strict-pinning is added **only when NUMA-safe** (single node, or all pinned vCPUs fit one node) — otherwise skipped so the VM never fails to start. Falls back to simple `v->v` pinning if host topology is unreadable.
- **CPU topology + cache**: adds `<topology sockets/cores/threads>` matching the vCPU count + `<cache mode='passthrough'/>` under `<cpu>`. Does NOT change stealth's `host-passthrough` mode or the `hypervisor` CPUID disable.
- **currentMemory = memory**: the VM starts at full allocation (no startup balloon) — synergizes with stealth's `memballoon=none`.
- **`<pm>` S3/S4 disabled**: faster boot; avoids guest suspend breaking passthrough.
- **Hugepages (OPT-IN, the only host-RAM knob)**: when opted in, adds `<memoryBacking><hugepages>` + reserves the matching host `nr_hugepages` (prior value backed up, reverted by `--reset-ultimate-perf-vm-tuning`). Default OFF so a plain run never touches host RAM; all other perf knobs still apply without it. The reservation is hardened so a failed/short reservation never leaves a VM defined with a `<memoryBacking>` it can't satisfy:
  - **KiB units**: the `<page>` element uses libvirt's `unit="KiB"` convention (2048 KiB = 2 MiB = the standard 2MB hugepage), NOT MiB — so the page size matches what the kernel's `nr_hugepages` knob actually allocates.
  - **Reserve-first + verify**: the host `nr_hugepages` is reserved BEFORE the VM XML is defined, and the knob is re-read after the write to confirm the kernel delivered the full count. A runtime write can grant FEWER pages than requested on a fragmented host; on a shortfall the pool is reverted and hugepages is turned OFF for that run (the VM keeps every other perf knob and still starts), with a WARN naming the shortfall and the boot-time `hugepages=N` kernel-cmdline fallback (reboot-safe, can't be fragmented out).
  - **RAM-change aware**: the page count is recomputed from the VM's CURRENT `<memory>` each run (grow = add, shrink = free), instead of only ever adding. The count THIS VM owns is persisted per-VM, so a RAM shrink frees exactly this VM's surplus while preserving other tuned VMs' reservations.
  - **Reboot-safe re-reserve**: after a host reboot resets `nr_hugepages` to 0, the next run re-reserves automatically (no early skip), so a rebooted host no longer silently breaks `virsh start`.
  - **Boot-time auto re-reserve (reboot-persistent + regenerate)**: a systemd oneshot (`vfio-perf-hugepages-reserve.service`, installed automatically when hugepages is opted in) runs at every boot — *before* libvirt starts autostart VMs — and REGENERATES each per-VM owned count from the on-disk libvirt VM XML (`/etc/libvirt/qemu/<dom>.xml`), so a RAM grow/shrink between boots is honored automatically (no manual re-tune needed after a reboot + RAM change). It then reserves `nr_hugepages` = sum of all owned. A registry (`/var/lib/vfio-dynamic/perf-hugepages-dirs`) of perf backup dirs is maintained automatically; the service is removed by `--reset-ultimate-perf-vm-tuning` (when no hugepages VMs remain). `--reset` intentionally **leaves it in place** so a hugepages-backed VM still starts across reboots until you explicitly revert perf.
  - **Dynamic re-reserve at VM start**: the libvirt qemu hook's `prepare` phase now calls the same script's `--ensure-domain <dom>` mode (bounded timeout) **before** the GPU bind. It recomputes THIS VM's owned count from the live XML piped on stdin and grows `nr_hugepages` to cover the sum of all owned if needed (grow-only) — so a RAM change **without** a reboot is honored at the very moment qemu mmaps the backing store. No-op for non-hugepages VMs. On a fragmented-RAM shortfall it exits non-zero so libvirt aborts the VM start with a clear error instead of qemu's cryptic `unable to map backing store for guest RAM: Cannot allocate memory` — and **before** the GPU is ripped off the host, so a failed start leaves the host desktop untouched. (`VFIO_HOOK_HUGEPAGES_TIMEOUT` overrides the 10s ceiling.)
  - **1GB guard**: a 1GB page size (`1048576` KiB) cannot be reserved at runtime (the `nr_hugepages` knob only controls the 2MB pool); the helper warns and skips the runtime write, pointing at the `hugepagesz=1G hugepages=N` kernel-cmdline requirement.

**Stealth coexistence guarantee**: the perf patcher only touches the elements above; it never reads/writes `features/hyperv/vendor_id`, `kvm/hidden`, `vmport`, `os/smbios`, `sysinfo`, `interface/model` (e1000e), `disk/serial`, `memballoon`, `clock/timer` (hypervclock/tsc), or `qemu:commandline` (-cpu/-smbios). Reverting perf restores the pre-perf XML backup (which still contains stealth), so stealth survives a perf revert. (R50 exception: the OPT-IN `virtio-net` conversion below is the ONE deliberate exception — it changes `interface/model` on purpose, only when you ask for it.)

**Live-attach aware**: the tuner detects a guest-GPU VM by the GPU PCI hostdev in its XML **or** by membership in the live-attach VM list (`/var/lib/vfio-dynamic/live-attach-vms`). Live-attach strips the GPU hostdev from the persistent XML so the VM can boot without the GPU and hot-attach it later — so a hostdev-only check would miss an already-live-attach-configured VM and force you to revert live-attach before tuning. The live-attach fallback (shared with the stealth tuner and the virtio-win ISO installer) lets you tune a live-attach VM directly in its shut-off state without touching the live-attach setup. The perf, stealth, and status functions all use this shared detection.

**SATA→virtio-blk disk conversion (opt-in, DANGEROUS)**: the disk perf knobs (`cache=none`/`io=native`/`discard=unmap` + multiqueue + iothread) only apply to **virtio/scsi** disks — a SATA boot disk gets none of them. When you opt in (`--ultimate-perf-virtio-disk` or the `ULTIMATE_PERF_VIRTIO_DISK=1` conf key), the tuner converts each non-cdrom disk on a non-virtio/non-scsi bus to `bus='virtio'` (`sdX`→`vdX`, collision-checked, SATA `<address type='drive'>` dropped so libvirt reassigns PCI on define), then applies the perf knobs to the now-virtio disk. CDROMs are never converted. **DANGER: Windows needs the virtio-blk (viostor) driver installed FIRST** or it will BSOD with `INACCESSIBLE_BOOT_DEVICE` on the next boot. The correct sequence:
1. `sudo vfio --install-virtio-win-guest-agent` — attaches the virtio-win driver ISO as a CD-ROM
2. Boot the VM, run `virtio-win-guest-tools.exe` inside Windows (installs viostor + all virtio drivers), shut down
3. `sudo vfio --install-ultimate-perf-vm-tuning --ultimate-perf-virtio-disk` — now safe to convert

Default OFF (a plain run never changes the disk bus). Idempotent (a re-run on an already-virtio disk is a no-op).

**Emulated-NIC → virtio-net conversion (opt-in, R50)**: the emulated NIC models (`e1000`/`e1000e`/`rtl8139`/`pcnet`/…) are the old, slow, device-emulated ones. When you opt in (`--ultimate-perf-virtio-net` or the `ULTIMATE_PERF_VIRTIO_NET=1` conf key), the tuner converts each emulated NIC to `virtio-net` — the paravirtual fast path. Everything else on the `<interface>` is preserved (type/source/**MAC address**, incl. a spoofed stealth OUI — DHCP lease / Windows network profile stay stable). Idempotent (a re-run on an already-virtio NIC is a no-op). **DANGER: Windows needs the virtio-net (netkvm) driver installed FIRST** or the VM will have **NO network** — same sequence as the disk conversion: `--install-virtio-win-guest-agent` → boot → run `virtio-win-guest-tools.exe` inside Windows (installs netkvm + all virtio drivers) → shut down → re-run with this flag. **Stealth trade-off**: this deliberately replaces the stealth `e1000e` NIC model — a virtio NIC is itself a VM detection tell, so this is a perf-over-stealth choice you make explicitly. To make it stick across stealth re-runs, set `ULTIMATE_PERF_VIRTIO_NET=1` in `$CONF_FILE`: a stealth (re-)run then leaves virtio NICs alone (no e1000e downgrade, vhost driver kept) instead of reverting the perf choice; the MAC OUI spoof still applies either way.

**Offered during dynamic binding setup**: `--install-dynamic-binding` (and the full wizard's dynamic path) now prompts for ultimate-performance VM tuning (default N) right after the stealth tuning opt-in — so a dynamic install can apply both the stealth layer AND the ultimate-perf layer in one pass. Honors `--ultimate-perf-vm-tuning` / `--no-ultimate-perf-vm-tuning` for non-interactive runs. (You can still apply it standalone later with `--install-ultimate-perf-vm-tuning`.)

**Safety / verify-before-define**: for each VM it dumps + backs up the XML to `${vm}_perf_<ts>.xml`, runs the tuning on a temp copy, validates with `virt-xml-validate`, and prompts before `virsh define`. Running VMs are skipped. `--dry-run` shows a `diff -u` of the changes. Idempotent (a re-run on an already-tuned VM reports "no changes needed").

```fish path=null start=null
# Apply ultimate-performance tuning (stealth-safe) to detected guest-GPU VMs:
sudo ./vfio.sh --install-ultimate-perf-vm-tuning

# Same, but also reserve host hugepages (opt-in) for each tuned VM:
sudo ./vfio.sh --install-ultimate-perf-vm-tuning --ultimate-perf-hugepages

# Same, but also convert SATA disks to virtio-blk (DANGER: install viostor in
# Windows first via --install-virtio-win-guest-agent + virtio-win-guest-tools.exe,
# or Windows BSODs INACCESSIBLE_BOOT_DEVICE on next boot):
sudo ./vfio.sh --install-ultimate-perf-vm-tuning --ultimate-perf-virtio-disk

# Same, but also convert emulated NICs (e1000/e1000e/rtl8139/pcnet) to virtio-net
# (DANGER: install virtio-win-guest-tools.exe in Windows first or NO network):
sudo ./vfio.sh --install-ultimate-perf-vm-tuning --ultimate-perf-virtio-net

# Preview the changes without redefining (dry-run diff per VM):
sudo ./vfio.sh --install-ultimate-perf-vm-tuning --dry-run

# Revert from the most recent *_perf_*.xml backup (also restores nr_hugepages):
sudo ./vfio.sh --reset-ultimate-perf-vm-tuning

# Check perf status (in --detect / --verify):
sudo ./vfio.sh --verify
```

Backups go to `ULTIMATE_PERF_VM_BACKUP_DIR` (conf key, default `$HOME/Desktop`, falls back to `/var/lib/vfio-perf-vm/backups`), separate from `STEALTH_VM_BACKUP_DIR` so the two layers' backups never collide. Hugepages size is `ULTIMATE_PERF_HUGEPAGES_SIZE` in **KiB** (default `2048` KiB = 2 MiB = the standard 2MB hugepage; `1048576` for 1GB pages — guarded, see above). SATA→virtio disk conversion is `ULTIMATE_PERF_VIRTIO_DISK` (default empty = opt-in prompt; `1` = convert, `0` = skip). Emulated-NIC→virtio-net conversion is `ULTIMATE_PERF_VIRTIO_NET` (same semantics; `1` also makes stealth re-runs keep virtio NICs — see R50 above). `--reset` does NOT revert perf VM XMLs — use `--reset-ultimate-perf-vm-tuning` for that. Performance tuning ONLY.

### Why this matters for newer AMD cards

Newer AMD cards (RX 9070 / RX 9070 XT / RX 9070 GRE, Navi 48, RDNA4) have a reset bug: binding the guest GPU to `vfio-pci` **too early** (at host boot) can make the card fall off the PCI bus on a D3cold exit, and the first bind fails with `amdgpu: Unknown PCI header type 127`. The classic early-binding setup (`vfio-pci.ids=...` + `rd.driver.pre=vfio-pci` at boot) is exactly the path that triggers this.

A common dual-GPU topology also makes the obvious workaround dangerous: your firmware POSTs the RX 9070 as Boot VGA (`boot_vga=1`) because it is in the primary slot, while your host display is physically on a second, weaker GPU (e.g. an RX 6400 with `boot_vga=0`). On KDE Plasma Wayland, KWin renders on the `boot_vga=1` card by default — on the RX 9070, not on the card your monitor is cabled to. Binding the RX 9070 to vfio-pci at VM start then rips the GL context out from under the compositor, `kwin_wayland` segfaults mid-frame (`GLVertexBuffer::endOfFrame`), and the whole host desktop dies. vfio 6.0 solves both.

### The two-mode choice (early vs dynamic)

- **early binding** (classic, boot-time): `vfio-pci` claims the guest GPU at boot via `vfio-pci.ids` + `rd.driver.pre=vfio-pci` + a systemd unit. Works with raw qemu. Triggers the RX 9070 / RDNA4 reset bug on affected cards, and the guest GPU is not usable by the host between reboots.
- **dynamic binding** (libvirt hook, **recommended for RDNA4**): `amdgpu` loads first and the host can use the card; a libvirt qemu hook switches the guest GPU to `vfio-pci` only when a VM that has it attached is started. Avoids the reset bug (the card never sits on vfio-pci at boot), the guest GPU stays usable by the host until VM start, more reliable for RX 9070 / RDNA4. Requires libvirt-managed VMs.

Both modes keep `vfio-pci.disable_idle_d3=1` and `pcie_port_pm=off` on the kernel cmdline (these prevent the D3cold exit that drops the card off the bus).

### How the host desktop stays alive (3 defenses)

1. **Boot-VGA host-assisted escape (bind-time)**: when the VM starts, the bind script checks whether a different `HOST_GPU_BDF` has `boot_vga=0`; if so it allows the bind (mirroring the early-binding `boot_vga_guard()`). A true single-GPU topology is still hard-refused. Override: `VFIO_DYNAMIC_ALLOW_BOOT_VGA=1`.
2. **Wayland render-device pinning (install-time, durable)**: the installer writes a session env drop-in that pins the compositor to the **host** GPU so it never renders on the guest (Boot VGA) GPU — `KWIN_DRM_DEVICES` for KDE/KWin and `WLR_DRM_DEVICES` for sway/hyprland/labwc/wlroots. No-op unless the guest is `boot_vga=1`; removed by `--reset` and `--install-early-binding`.
3. **compositor-aware bind-now guard (runtime, point-in-time)**: even with the pin, if a Wayland compositor is still rendering on the guest GPU when the VM starts (e.g. you started the VM before re-logging in), the bind script refuses with an actionable message naming the detected compositor and its correct env var instead of letting kwin segfault. The guard checks the compositor's **KMS card node** (the device it holds DRM master on), not the render node (Mesa opens every render node for EGL/PRIME sharing, so a render-node check would false-positive on a healthy dual-GPU setup).

### Decision diagram (bind-now guard)

The flow below shows what the generated bind script decides at VM start (`--bind-now`). Green nodes allow the bind, red nodes refuse it cleanly so libvirt aborts the VM start and the host display stays alive, blue nodes are the safety checks.

```mermaid
flowchart TD
    Start([VM start: libvirt hook calls bind script --bind-now]) --> BV{Guest GPU boot_vga is 1?}
    BV -- no --> AllowSafe([Safe: bind to vfio-pci, host display unaffected])
    BV -- yes --> Override{VFIO_DYNAMIC_ALLOW_BOOT_VGA is 1? explicit headless override}
    Override -- yes --> AllowForce([Forced bind, host display may die, intentional])
    Override -- no --> HostAssist{Different HOST_GPU_BDF with boot_vga 0 and AUTO policy or opt-in?}
    HostAssist -- no --> RefuseSingle([REFUSE: true single-GPU, keep host display alive])
    HostAssist -- yes --> WLGuard{Wayland compositor holds guest KMS card node open? card-node check not render node}
    WLGuard -- "yes, compositor on guest" --> RefuseWL([REFUSE: actionable fix, name compositor and env var KWIN_DRM_DEVICES or WLR_DRM_DEVICES])
    WLGuard -- "no, compositor on host" --> AllowHost([ALLOW: host-assisted bind, host desktop stays on host GPU])

    AllowSafe --> Bind([GPU goes to vfio-pci, VM gets the GPU])
    AllowForce --> Bind
    AllowHost --> Bind
    RefuseSingle --> Abort([VM start aborted cleanly, host display preserved])
    RefuseWL --> Abort

    classDef allow fill:#2d6a4f,stroke:#1b4332,color:#fff
    classDef refuse fill:#9d0208,stroke:#6a040f,color:#fff
    classDef check fill:#003566,stroke:#001233,color:#fff
    classDef neutral fill:#3a3a3a,stroke:#111,color:#fff
    class AllowSafe,AllowForce,AllowHost,Bind allow
    class RefuseSingle,RefuseWL,Abort refuse
    class BV,Override,HostAssist,WLGuard check
    class Start neutral
```

### Full VM-start flow diagram

The sequence below shows the complete VM-start flow on a dual-GPU setup with the RX 9070 as the guest (Boot VGA) GPU. At boot amdgpu owns the 9070 and KWin is pinned to the host GPU via `KWIN_DRM_DEVICES`; the host desktop stays alive on the host GPU throughout.

```mermaid
sequenceDiagram
    autonumber
    participant U as You
    participant V as virt-manager or virsh
    participant L as libvirt (virtqemud)
    participant H as libvirt qemu hook
    participant B as bind script --bind-now
    participant K as KWin on host GPU
    participant G as RX 9070 guest boot_vga 1

    Note over K,G: At boot: amdgpu owns the 9070. KWin pinned to host GPU via KWIN_DRM_DEVICES.
    U->>V: Start win11
    V->>L: virDomainCreate
    L->>H: qemu hook prepare, VM XML on stdin
    H->>H: vm_uses_guest_gpu, parse XML BDFs
    H->>B: --bind-now, timeout-wrapped
    B->>B: guest boot_vga 1, host boot_vga 0, host-assisted allow
    B->>B: Wayland compositor on guest card node, no, KWin on host, safe
    B->>G: unbind from amdgpu, jlog
    B->>B: pin d3cold_allowed 0, RX 9070 reset-bug fix
    B->>B: optional PCI reset if VFIO_DYNAMIC_PCI_RESET 1
    B->>G: driver_override vfio-pci, bind, retry 3x, jlog
    B->>B: verify driver is vfio-pci
    B-->>H: rc 0
    H-->>L: ok
    L->>L: launch qemu with the GPU assigned
    L-->>V: domain running
    V-->>U: win11 booted on the RX 9070
    Note over K: Host desktop stays alive on the host GPU.
```

### Install / switch commands

```fish path=null start=null
# Full guided install (picks a binding mode, installs the render-device pin
# automatically if the guest is Boot VGA):
sudo ./vfio.sh

# Switch an existing setup to dynamic binding (RX 9070 / RDNA4 recommended):
#   regenerates the bind script with the latest guard, reinstalls the hook,
#   writes the KWIN_DRM_DEVICES / WLR_DRM_DEVICES pin.
sudo ./vfio.sh --install-dynamic-binding

# Switch back to early binding (also removes the render-device pin):
sudo ./vfio.sh --install-early-binding

# Live-attach (hotplug GPU) workflow — RECOMMENDED for RX 9070 / RDNA4.
#   The VM starts WITHOUT the GPU; after a delay the GPU is hot-attached
#   to the running VM. Requires --install-dynamic-binding first, and the
#   AMD Windows driver MUST be installed in the guest.
sudo ./vfio.sh --install-live-attach

# virtio-win guest-agent installer (smart handoff) — attaches the virtio-win
#   driver ISO to each guest-GPU VM as a SATA CD-ROM so you can run
#   virtio-win-guest-tools.exe inside Windows to install the QEMU guest agent.
#   On Fedora, adds the fedorapeople virtio-win repo first, then dnf install.
sudo ./vfio.sh --install-virtio-win-guest-agent

# Interactive installer menu — pick what to do without running the whole
#   wizard or remembering individual flags (full configure, switch binding
#   mode, live-attach, virtio-win, stealth tuning, verify, detect, reset).
sudo ./vfio.sh --menu

# Install vfio as /usr/local/bin/vfio (on PATH) + shell completions (auto-load):
sudo ./vfio.sh --install-self
# Remove the self-installed vfio + completions (separate from --reset):
sudo ./vfio.sh --uninstall-self

# Full cleanup / undo everything:
sudo ./vfio.sh --reset
```

After `--install-dynamic-binding`, log out and back in (or reboot) so the compositor picks up the render-device pin, then start the VM.

**Verification cheat-sheet** (fish):
```fish path=null start=null
# which GPU is which
lspci -nn | grep -iE 'VGA|3D'
for f in /sys/bus/pci/devices/*/boot_vga; echo (basename (dirname $f)) boot_vga=(cat $f); end

# which card is KWin rendering on? (should be the HOST card)
sudo ls -l /proc/(pgrep -x kwin_wayland)/fd | grep -oE '/dev/dri/card[0-9]+' | sort -u

# is the render-device pin in kwin's env?
sudo grep -ao 'KWIN_DRM_DEVICES=[^[:cntrl:]]*' /proc/(pgrep -x kwin_wayland)/environ

# follow the bind sequence live
journalctl -t vfio-dynamic -f
```

### Rapid stop/start and the header-127 alive-check

Rapid VM stop/start cycles (stopping the VM and starting it again within a few seconds) can still drop the RX 9070 / RDNA4 off the PCI bus via the same D3cold reset bug — that is hardware/firmware, not something any bind script can prevent. vfio 6.0 now handles this case cleanly instead of letting qemu crash:

- **Alive-check before reporting bind success**: the generated bind script's `--bind-now` path reads the guest GPU `vendor` sysfs and live `config` space (rejecting `0xffff` and all-`0xff`) before it reports success. A card that is on `vfio-pci` per the driver symlink but unreadable (fallen off the bus) is no longer reported as a successful bind.
- **Clean abort instead of `Unknown PCI header type 127`**: if the card is dead on the "already on vfio-pci" early-return or after the bind retry loop, the bind script attempts a PCI function-level reset once; if the card is still dead, it logs and exits non-zero with an actionable message ("config space all 0xff, qemu would report Unknown PCI header type 127, card needs a host reboot") so libvirt aborts the VM start cleanly before qemu ever touches the dead card. The success log now says `bound to vfio-pci (verified, alive)`.
- **Cooldown readiness probe (proactive)**: the bind script records a timestamp on every VM stop (`--release`) and, on the next `--bind-now` within `VFIO_DYNAMIC_COOLDOWN_SECONDS` (default 10s) of that stop, ACTIVELY polls the card's liveness (vendor sysfs + live config space) until it is alive OR the cooldown window expires — instead of a dumb fixed-time gate. A card that recovered early proceeds immediately (no need to wait the full window); a card that is still dead after the window fails with an actionable "card needs a host reboot" message so libvirt aborts the VM start cleanly before any sysfs writes. This is the proactive complement to the reactive alive-check — it gives the card time to recover from a rapid stop/start and only fails if it does NOT. Set `0` in `/etc/vfio-gpu-passthrough.conf` to disable; keep it below `VFIO_HOOK_BIND_TIMEOUT` (default 20) so the probe cannot hit the hook deadline.
- **Reducing the chance of the card dying between cycles**: the cooldown (above) automates the "wait a few seconds" advice. As an additional opt-in, `VFIO_DYNAMIC_PCI_RESET="1"` in `/etc/vfio-gpu-passthrough.conf` forces a PCI function-level reset on every bind (costs ~0.5s per VM start; can clear residual amdgpu state that causes the header-127 bind failure).
- **R64 — a dead GPU no longer blocks the VM (dead-GPU fallback)**: when the card is entirely dead at VM start, the bind script first tries a bare PCI rescan; if that fails it exits with the dedicated code 42 and one unified actionable message (+ desktop notification): the card dropped off the bus, it is NOT a config problem, **save your work and reboot the host when convenient** — and the VM start is NOT lost. The hook then **auto-restarts the VM WITHOUT the GPU** (a detached worker flips it to live-attach mode=on and `virsh start`s it seconds later), so the VM boots on the virtual display, and the live-attach helper **hot-attaches the GPU automatically the moment it is alive again** (after your reboot; bounded 120s wait, `VFIO_LIVE_ATTACH_GPU_ALIVE_WAIT`). Loop-guarded (one fallback per VM per 10 minutes; cleared on the next healthy bind) so it can never auto-restart-loop; opt out with `VFIO_DEAD_GPU_FALLBACK=0` in the conf. A dead card at `--release` no longer fails the VM-stop path either (it records the cooldown and exits 0).

## Built-in VM manager (--vm-tui)

A quick VM manager for day-to-day VM control — no need to remember virsh flags or run the full vfio.sh wizard. It is **built into `vfio.sh`** (R69): launch it with `vfio --vm-tui` (alias: `--vm-manager`), from the interactive **main menu (option 12)**, or with any of its CLI subcommands. It works in THREE modes, with a desktop AND fully headless:

- **Interactive TUI** — whiptail or dialog menus (auto-detected; `--tui <bin>` forces a backend). Main menu: List all VMs (running + shut off, state shown in the pickers), Start, Shutdown (graceful), Force shutdown (destroy, confirmed), Force reset (confirmed), **Start VM + Looking Glass (Ctrl lock)**, Looking Glass only, Show VM state, Quit. Every action's RESULT is shown in a dialog box (with a transient "Running…" indicator while the VM / Looking Glass waits run) — R74; nothing is lost behind the fullscreen menu.
- **Plain text** — the same numbered menus on stdin/stderr when no TUI backend exists (SSH/headless) or with `--no-tui`.
- **CLI subcommands** — scriptable, non-interactive: `vfio --vm-tui list | state <dom> | start <dom> | shutdown <dom> | destroy <dom> | reset <dom> | start-lg <dom> | lg <dom>`; `--yes` skips the destructive confirmations for automation.

**Start VM + Looking Glass (Ctrl lock)** starts the VM (no-op if already running; auto-resumes if paused), waits bounded (default 120s, `VM_TUI_WAIT_TIMEOUT`) until virsh reports running, then launches the Looking Glass client DETACHED with the input-capture preset — flags verified against the installed B7 client's option table: `captureOnFocus` + `autoCapture` (seamless mouse) + `grabKeyboard` (the Ctrl lock) + `captureOnStart`. Override the whole set with `VM_TUI_LG_ARGS`. The client resolves via vfio.sh's dual-location resolver (self-compiled `/usr/local/bin` first, then the packaged `/usr/bin` — e.g. the OBS rpm), or set `VM_TUI_LG_BIN` explicitly. A missing client never blocks the VM start.

Run it **without root**: `vfio --vm-tui ...` as your normal user (virsh talks to `qemu:///system` — add yourself to the `libvirt` group if needed) so the Looking Glass client opens in YOUR desktop session; when it runs as root (e.g. from the root main menu) the client is automatically re-launched as the sudo-originating desktop user instead of root (R61 parity — root's stripped display env would crash it).

**R70 quality-of-life upgrades:** the picker lists your **most-recently-used VMs first** (position 1 = the newest = the ENTER default, marked `(recent)` in plain mode; the list is capped at `VM_TUI_RECENT_MAX`, default 5, 0 = off), so switching between your gaming/work VM is one keystroke; and **start-lg waits for the Windows guest agent** (virtio-win guest-ping — the same handoff the live-attach helper uses) when one is installed, so the Looking Glass client opens the moment Windows is *actually* up instead of at a random mid-boot moment — a missing agent channel launches immediately with the `--install-virtio-win-guest-agent` hint, a slow boot is bounded by the same `VM_TUI_WAIT_TIMEOUT` deadline, and `VM_TUI_WAIT_AGENT=0` opts out.

**R71 reliability hardening** (a six-point risk review, all verified + fixed): the Looking Glass client is **never launched as root** — the target desktop user and their display env are resolved explicitly (`VM_TUI_LG_USER` > `SUDO_USER` > the first live graphical session; the tray's proven env-array launch form), and when no user+display can be found the launch is **refused with the fix** instead of crashing silently (including the SSH-without-a-display case). The client resolution **reports why it failed** (a distinct message for an invalid `VM_TUI_LG_BIN` override), a **dual install** (self-compiled + packaged client) says which one wins and how to force the other, and the launch is **verified to stay alive** — an early exit prints the log tail plus a diagnosis (no display / crash / the guest's LG host app not up yet → re-run `lg`). The **capture preset state is reported honestly** (ACTIVE with a self-verify hint, or an explicit "NOT forced — client defaults" note when `VM_TUI_LG_ARGS` is empty — an override that, until R71, silently re-expanded to the full preset). **destroy/reset require typing the VM name** after the y/N (the y/N shows the VM's live state; `--yes` skips both for automation), and the picker shows each running VM's **guest-agent state** (`agent ✔/✖`, `VM_TUI_SHOW_AGENT=0` hides it) so you can see which VMs support the instant handoff.

**R72 hardening round 2** (a second six-point review, each verified first — verdicts in the changelog): the launch now **verifies the client actually connected** to the VM's shared memory (`✔ Looking Glass CONNECTED…` — an /proc fd/maps scan for the IVSHMEM — with black-window guidance when it cannot confirm), **pre-validates the capture-preset flags against this client's own `--help`** so a version that renamed/removed a key is WARNed about instead of silently changing capture behavior, **retries once** when the client dies early (`VM_TUI_LG_RETRIES`, default 1 — never retried while alive, so no double windows), **validates the resolved `WAYLAND_DISPLAY` socket** (a stale value falls back to the live-socket scan and refuses precisely when nothing is live — "a stale WAYLAND_DISPLAY is not a display"), **prunes the recent-VM list** of deleted/renamed VMs at pick time and only offers an ENTER default that still exists, says plainly when the guest-agent wait was skipped or timed out (**"expect a BLACK window … re-run lg"**), and the **root menu pre-warns** when no desktop session is detectable before the manager opens. Also fixed a pre-existing R61 bug: the tray session-env helper's wayland-socket fallback was dead code (`id -u` on a literal) since R61.

**R73 — the definitive readiness signal**: start-lg waits for the Windows host app to write its **KVMFR magic into the IVSHMEM** (`VM_TUI_WAIT_SHM`, default on — read directly from the shared memory; the agent proxy can't tell you this), then reports the **attach × host-state matrix** — `CONNECTED … and the guest host app is ready (KVMFR)` / attached-but-**black-window-EXPECTED** (it will come up on its own) / not-attached+ready / neither, each with its exact recovery. **`VM_TUI_WAIT_CONNECT=N`** makes `start-lg` automation-safe: it polls up to N seconds for (attached AND ready) and **exits non-zero** otherwise. Weaknesses fixed in the self-review: newest-instance pid resolution, timeout-wrapped `--help` verification, the attached `-okey=value` flag form, stale local X11 `DISPLAY` validation, and two pre-existing R48m `_link` bugs (the hyperlink branch printed literal `"_abs"`/`"_text"`).

Safety: destructive actions (destroy/reset) require an explicit confirmation; the last used VM is remembered as the ENTER default (`~/.config/vm-tui/last-vm` — resolved to the real user's home under sudo); every virsh error is surfaced; the LG launch is logged to `/tmp/vm-tui.log`. `--uninstall-self` sweeps those runtime artifacts (including the recent-VMs list).

Environment knobs: `VM_TUI_LG_ARGS` (override the Ctrl-lock client flags; an explicitly empty value = client defaults), `VM_TUI_LG_BIN` (explicit client path), `VM_TUI_WAIT_TIMEOUT` (bounded wait, default 120s; 0 = none), `VM_TUI_WAIT_AGENT` (1 = also wait for the Windows guest agent, default), `VM_TUI_RECENT_MAX` (recent-first picker list size, default 5), `VM_TUI_LG_USER` (when run as root: force the desktop user for the client), `VM_TUI_SHOW_AGENT` (1 = show per-VM agent state in the picker, default), `VM_TUI_LG_LIVENESS_WAIT` (post-launch client liveness check, default 2s; 0 = skip), `VM_TUI_LG_RETRIES` (early-exit retry count, default 1; 0 = off).

**Fully automatic option (R79/R80):** `sudo vfio --install-lg-autostart` — or pick **option 13 (Looking Glass auto-start)** in the `--menu` TUI (context-aware: installs when absent; reinstall-vs-remove when present) — after this, every VM boot auto-launches Looking Glass with input captured and the notification above; you never click the icon again. The vm-tui manager's manual launch also prints the one-line tip pointing here.

```fish path=null start=null
vfio --vm-tui                        # interactive (TUI or plain)
vfio --vm-tui start-lg GAMING       # headless one-shot: start + wait + Looking Glass
vfio --vm-tui --yes destroy GAMING  # automation (confirmation skipped)
```

## Unreleased
- No pending unreleased README notes.
- Add upcoming updates below this line as new work lands.
- **R133**: review hardening on the docs fetch — the version discovery now accepts **stable release labels only** (an upstream RC-cycle title like "B8-rc1" is ignored; the pinned B7 list + wiki + curated lists carry the build instead of candidate deps), the `VFIO_LG_CLIENT_REF` pin is documented as tag-first **and a branch pin is now reset to the fetched origin tip** so a cached clone can't sit on a stale commit, and the top-of-file Revision header is locked to always match `SCRIPT_REVISION` (it had silently drifted two revisions behind). Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R132**: the docs fetch now **follows Looking Glass version bumps automatically (B7 → B8 → …)** — a new discovery step reads the docs landing page's `<title>` (it carries the current version label; verified live), so when upstream ships B8 the script switches to the B8 dependency list on its own and *announces the bump*. The pinned B7 page stays as a fallback layer (LG keeps old version docs online), then the curated lists. Also from the review round: **cached-clone reuse** — the source build no longer `rm -rf` + re-clones the repo and submodules on every run (pull --ff-only + submodule update; fresh clone only when that fails), and **`VFIO_LG_CLIENT_REF`** can pin the client to a stable tag (default stays `master`; remember the docs' rule — a pinned client needs the *matching* Windows host app). The scraped-names **security boundary is now documented in the code**: names never reach a shell (single argv tokens) and your package manager resolves them only against your configured signed repos — a hostile page can at worst fail a transaction, never run code. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R131**: the Looking Glass client install now **fetches the official upstream build-dependency list at run time, universally** — the official B7 docs (Debian apt block) plus the community wiki page the docs themselves point to for Fedora / openSUSE / Arch / Void / Gentoo (both URLs and formats verified live; `/docs/master/` 404s — B7 is the docs site's current stable label). Every install-command block for your distro is parsed (multi-line AND single-line forms), the pages' non-client junk is dropped (nsis / kernel-module headers / mingw / Gentoo sets), and the **PipeWire-vs-PulseAudio conflict the docs warn about is handled by detection** (pactl's Server Name — the wrong stack's dev packages are skipped; unknown server keeps both with a note). Installs are whole-batch-first with a per-package retry (one bad name can't sink the batch). **Fail-soft by design**: any fetch/parse failure falls back to the curated R130 per-distro lists, which still run — net effect curated ∪ upstream, so a new upstream dependency lands the same day the docs publish it, and git (which the docs list omits!) stays covered. Knobs: `VFIO_LG_DOCS_URL` / `VFIO_LG_WIKI_URL` override the sources; `VFIO_LG_DOCS_FETCH=0` disables the online fetch entirely. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R130**: the Looking Glass client install is now **self-sufficient on a fresh host and self-healing across Looking Glass releases** — the two live failures that drove it: a git-less Debian/SparkyLinux host installed every apt build dep green and then died at *"git is not installed"* (the apt list never contained it), and the follow-up run died at cmake's `libpipewire-0.3` error with the audio dev packages missing (the R48j-cross round had added them to dnf/zypper/xbps but missed apt/pacman/emerge). Now: **git is in every distro's dep list** (+ dev-vcs/git on Gentoo); **git + cmake themselves auto-install** when missing (the ensure_* pattern — no prompts, re-checked); **the PipeWire/PulseAudio/samplerate audio deps are in the apt/pacman/emerge lists** (the B7+ client requires them); a **future UNKNOWN pkg-config module** from a new Looking Glass release is rescued with naming-convention candidate packages (`lib<mod>-dev` / `<mod>-devel` / stem variants — each tried alone and verified via pkg-config, with the provider-search hint when nothing resolves) so "every new LG update the compile breaks until the script is updated" is over; the heal's own failures are **honest now** (a failed package-manager round says so instead of the wrong ".pc file" diagnosis; the installer is sudo-aware; the build log gets a **per-uid fallback** when a previous sudo run left it unwritable — a stale log used to blind the parser entirely); and Step 2/4 says up front that a first-attempt missing-package cmake error is **EXPECTED and self-heals**. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R123**: the S3 cooldown **timer is gone — replaced by auto-detection**. The worker now decides whether a power-clean is warranted by the card's actual state: a card on a host driver (amdgpu etc.) is already re-initialized (skip), a dead card is left to the dead-GPU fallback (skip — S3 won't revive it), and a `s3-card-clean` stamp — written by every PASS clean and removed by the hook the moment a guest session starts — tells the worker whether a VM has actually used the card since the last clean. **Manual tests (`--s3-test` / the tray) skip all gating entirely** — your explicit confirm is the guard, so the 5× protocol runs back-to-back with no waiting. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R122**: the S3 PASS and SKIPPED popups (and the CLI) now also say **when the next test is possible** — "Next test possible at HH:MM", computed from the worker's cooldown stamp (now world-readable), so the 10-minute window between protocol cycles never has to be guessed. (Superseded by R123: with no timer there is nothing to wait for.) Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R121**: the S3 test popup now **tells you exactly what to do next, every cycle** — a PASS shows *"Streak: N/5 — do it X more time(s): start the VM, use it, shut it down FROM INSIDE Windows, then run 'S3 test one cycle' again (a FAIL resets the streak to 0)"*, and the 5th pass announces *"5/5 COMPLETE: enable the automatic S3 reset cycle now"*. A run during maintenance no longer reads as a PASS: it reports *"SKIPPED — no pass recorded, the streak stays N/5"* (R123: the cooldown is gone — auto-detection replaced the timer; a too-soon re-run now just runs). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R120**: **the tray icon now comes back by itself after every update** — previously ANY rerun of `--install-live-attach` (from the menu or the CLI) killed the old tray and its replacement silently died (the session-env discovery matched kwin_wayland first, whose environ has the KDE identity keys but NO `WAYLAND_DISPLAY`/`DISPLAY`, so the relaunch was display-less) — you had to log in again to get the icon back. The discovery now keeps scanning until it finds a process whose environ actually carries the display vars (plasmashell: `WAYLAND_DISPLAY=wayland-1 DISPLAY=:0`), the relaunch is retried with a bounded liveness poll (the success message only prints when the new instance is verifiably alive), and the session DBus address + the user's own runtime dir are forwarded too. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-live-attach`. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R119**: the S3 preflight now catches the **whole anti-sleep blocker class, not just masked targets** — found live: a USB "autosuspend disabler" script (run Nov 14) had masked the four sleep targets, written `AllowSuspend=no` drop-ins (`/etc/systemd/logind.conf.d/99-disable-sleep.conf` + `/etc/systemd/sleep.conf.d/99-disable-sleep.conf`) and a polkit deny rule, AND installed a boot-time "self-heal" service (`ensure-usb-power.service`) that re-applied everything at every boot — which is why unmasking `suspend.target` alone "changed nothing": logind still answered **CanSuspend=no** (asked via `busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend` — a query that never sleeps). The preflight now asks logind directly and refuses with all three removal steps when the answer is no; the worker re-checks CanSuspend before arming the RTC alarm (the detached hook path runs no preflight) and aborts with `systemctl suspend`'s own refusal text in the journal; the CLI and tray "could NOT RUN" messages now name every cause class (masked targets / AllowSuspend=no + polkit / a boot-time re-apply service). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R118**: the S3 preflight now **detects a masked `suspend.target` and refuses with the exact fix** (`sudo systemctl unmask suspend.target` — the user must enable it; found live: your suspend.target was masked, `systemctl suspend` was refused instantly, and the tray had mislabeled the abort as a "card did not answer" FAIL while the card was alive on amdgpu all along). Aborts (a refused suspend etc.) now exit distinctly from card FAILs — the tray reports "the cycle could NOT RUN — the suspend was refused (no card verdict; the streak is unchanged)" instead of a false FAIL. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R116+R117**: the S3 **streak is now visible everywhere** — the menu label shows your progress toward the 5/5 gate while OFF (*"S3 reset cycle (currently OFF — streak N/5)"*), and every notification carries the number (test PASS → "Streak: N/5"; FAIL → "streak reset to N/5"; toggle refusal → "streak N/5 — run 5 passing test cycles first") — no CLI round-trip to see where the gate stands. Also fixed a real bug found live: **`--s3-test` under the tray (pkexec) could show a FALSE "PASS"** — the CLI's interactive confirm can't work without a terminal, silently cancelled, and returned 0, which the tray rendered as PASS while no cycle ever ran (your pass log was empty; the 0/5 refusal was the truth). The confirm now skips when stdin isn't a tty, and a genuine cancel returns 1 — a cancel can never masquerade as PASS again. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach` (the tray + worker are regenerated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R114+R115**: the S3 cycle is now **dynamic-only, start-gated, and phase-gated** — enabling it outside dynamic binding refuses (early binding has no hook to fire the worker — it would be a silent no-op), and the sweep resets the key so no stale-ON survives `--install-early-binding`/`--reset`. The **start-gate**: while a power-clean is in flight the hook *waits* (up to 45s) before binding, so a rapid VM restart can never race the clean — the VM only starts on a clean (or honestly-failed) card. The trigger now fires only on **actual stops** (never on migration/managed-save release events), and **forced shutdowns are covered** (a `virsh destroy` fires the same stopped phase — the clean runs; a card that dies at the stop is caught by the health check + the GPU-less fallback). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R113**: the S3 tray entries are **conflict-aware** — the S3 toggle **refuses during a maintenance session** ("paused for the session — the card is deliberately untouched; leave maintenance first"), the enable dialog says it **works WITH hotplug** (it power-cleans after every stop in both modes — complementary, not either/or, so the two toggles can't be misread as alternatives), the **tooltip shows the whole story** (hotplug + maintenance + S3 power-clean when ON), and the S3 **worker itself skips maintenance sessions** (the card is untouched then — a cycle would sleep the host for nothing; journaled). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R112**: the **S3 reset cycle is now in the tray** — two new entries: *S3 reset cycle (currently ON/OFF)* toggles the automatic power-clean (enable surfaces the 5/5-gate refusal with the protocol spelled out; disable is one confirm) and *S3 test one cycle…* runs one manual cycle (a strong "the whole host sleeps ~10s NOW — save your work" confirm, then PASS/FAIL notified and recorded toward the 5/5 gate). Labels refresh live from the conf; three new argv1-scoped polkit actions keep the prompts clean. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach` (the tray is regenerated + relaunched). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R111**: the card-survival clean now **guards on Boot VGA** — your guest GPU is the Boot VGA card (the desktop runs on the other GPU), and re-driving it with amdgpu mid-session is the amdgpu-crash class you hit with `REBIND_HOST=1`. The clean now skips the amdgpu rebind on Boot VGA cards (journaled `card-clean skipped reason=boot-vga`) and points at the **S3 cycle as the only safe clean on this host** (`sudo vfio --s3-test`, then `--s3-reset-on` after 5/5 passes). Non-Boot-VGA hosts keep the amdgpu rebind. Net for this host: the survivable paths are **hotplug ON** (the proven design) or **hotplug OFF + S3 after each stop**. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R110**: **toggling hotplug after a session can no longer kill the card** — the same death as R109 through a different door: a cold (hotplug-off) session parks the card on vfio-pci with guest-used state, and switching to hotplug-on after the shutdown pointed the next hot-attach at that dirty card (attach reset → AMD reset gap → dead). The survival-clean is now a shared helper and the **hotplug toggle runs it after every successful apply**: any vfio-parked card is rebound to **amdgpu** (the driver re-initializes it), so the next start attaches a clean card in BOTH directions — hotplug-on (the helper binds from amdgpu, the proven-surviving path) and hotplug-off (the clean cold first-attach). No-op when the card is already on amdgpu; journaled as `card-cleaned`. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R109**: **leaving maintenance mode can no longer kill the card** — the log dive proved the death chain: the pre-R108 maintenance session left the card parked on vfio-pci with guest-used state, and the first VM start after leaving maintenance was a cold attach on that dirty card (`vfio_bar_restore` loop → config space inaccessible → dead; the post-reboot start from amdgpu survived). The revert now rebounds any vfio-parked card to **amdgpu** (the driver re-initializes it → the next start is the clean first-attach that provably survives), and the video-remember extraction is anchored to the `<video>` block (the old code remembered your **NIC's** model — `e1000e` — as the "video" model). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R108**: maintenance mode now **truly keeps the GPU away** — the R101 flaw fixed: the flip to hotplug-on never disarmed the hot-attach helper, so the RX card still got hot-attached once Windows booted ("hotplug is ready") during maintenance sessions. The hook now skips the helper while the maintenance flag exists, the helper self-aborts as defense in depth (live-verified), and the tray shows a **blue MAINTENANCE icon + tooltip** instead of a misleading "hotplug ON" — and refuses a hotplug toggle during the session. Also: the already-active `--install-live-attach` re-run now regenerates the **tray** too (it used to skip it — why old tray code lingered). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` + `sudo vfio --install-live-attach`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R107**: the tray applet **no longer has a Quit entry** — clicking it killed the tray until the next login (the trap: users expected the icon to come back). The menu now ends after the ReBAR banner; the applet lives until the installer regenerates it or the session ends (to exit by hand: `pkill -f 'python3 /usr/local/bin/vfio-hotplug-tray'`; the autostart brings it back at next login either way). The regression suite now also syntax-checks the whole generated applet (py_compile). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-live-attach` (the tray is generated + relaunched).
- **R106**: fixed the **maintenance-mode / vm-stop refusal on this host** — the state gates compared `virsh domstate` output against English ("shut off") without pinning the locale, but this host's virsh speaks Swedish ("avstängd"), so a shut-off VM read as *running* and every run refused with "No VM was changed — shut it off and re-run". All three gates are now `LC_ALL=C`-pinned (the codebase's standing discipline; these were the only unpinned calls) and a regression guard fails the suite if any future domstate capture loses the pin. Redeploy: `sudo ./vfio.sh --install-self`, then re-run `sudo /usr/local/bin/vfio --maintenance-mode`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R105**: your Looking Glass **shmem size choice is now respected by every install path** — the size you pick in the LG setup (e.g. 512MB for 4K) is persisted (`VFIO_LG_SHMEM_SIZE`) and every auto path (`--install-dynamic-binding`, `--install-live-attach`, the hotplug auto-LG) resolves the effective size — persisted pick > the size already on the VM's shmem > the 64MB default — instead of stomping back to 64 on re-runs (the live case: a 512MB pick was reset to 64). The size menu shows the current effective size first, and re-picking replaces the saved default. Redeploy: `sudo ./vfio.sh --install-self` (then re-run any installer freely — your size stays). See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R104**: the Looking Glass **game-audio path is now the ICH9 HDA card** — the live finding that ended the in-game SPICE audio dropouts: the client's USB-audio device had dropouts; the emulated **High Definition Audio** card streaming through SPICE, set as the Windows default with **both exclusive-mode boxes unticked** (Advanced properties), is dropout-free. The setup now idempotently ensures `<sound model='ich9'/>` + the spice audio backend on every guest-GPU VM (both apply paths) and flips any other sound model to ich9, and the FINAL STEP spells out the two Windows steps. The USB-audio device stays as a non-default fallback. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R103**: the **S3 reset cycle** — the reset-bug fix that attacks the cause: real S3 (deep) sleep cuts slot power, the only reset that wipes the RX 9070's surviving firmware state. Opt-in (`VFIO_DYNAMIC_S3_RESET`, default off): after each guest-GPU VM stop a detached worker guards (other VMs / 600s cooldown / deep-sleep preflight), sets a 10s RTC alarm, suspends via `systemctl`, then probes the card on wake (PASS/FAIL recorded; FAIL falls back to the existing dead-GPU handling + notification). `sudo vfio --s3-test` runs one manual cycle (the host sleeps ~10s — run it deliberately); `sudo vfio --s3-reset-on` **enforces the 5/5 manual protocol** before the automatic mode sticks (override: `VFIO_S3_FORCE=1`); `sudo vfio --s3-reset-off` disables. Also new: `sudo vfio --vm-stop GAMING` (graceful stop — live-detaches the GPU from the running VM so qemu's release never sees a dirty card, then a normal shutdown), and the **latent setpci bug fixed** (hardcoded LnkCtl/LnkSta/LnkCtl2 offsets in both Gen1-downtrain helpers — correct on this host only by luck — now capability-relative `CAP_EXP+…`, verified equivalent live). **Kernel no-reset quirk (documented only, never automated)**: a custom kernel with `quirk_no_bus_reset` + `quirk_no_pm_reset` for `1002:7550`/`1002:ab40` lets the VM start but keeps the boot screen black until Windows login and does NOT solve the underlying firmware-state problem — it needs a self-built, Secure Boot-signed kernel; noted here for completeness only. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the hook + worker are generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R102**: the vBIOS TUI entry now **detects and shows its state** — the Modify VM → Apply to VM label reads *"Pin vBIOS ROM to the guest GPU (currently pinned / not pinned…)"* (recomputed every redraw), the per-VM state lines show the **hotplug mode** too (so "not pinned + hotplug ON" reads as the correct state it is — there is no GPU hostdev in the XML to pin until hotplug goes OFF), and the entry says exactly that with the switch command. Redeploy: `sudo ./vfio.sh --install-self`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R101**: **maintenance mode** for the VM — a smart toggle available everywhere the hotplug toggle lives (the tray notifier's menu, Modify VM → Apply to VM, and `--maintenance-mode`): ON boots the VM on the emulated **virtio display with the GPU fully away** (the RX card is never touched — exactly right for Windows updates, GPU driver installs and disk work; use the SPICE console), remembers your current hotplug mode + video model, and the next run **restores them exactly** (a failed revert retries automatically). Running VMs are skipped with instructions, every action is journal-logged, and `--reset` sweeps the state. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-live-attach` (the tray + policy are generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R100**: the **vBIOS ROM pin is now in the TUI** — Modify VM → Apply to VM → *Pin vBIOS ROM to the guest GPU*: it shows the current pin state per guest-GPU VM, explains why (no pin = OVMF has no video driver for the passthrough GPU, so the physical monitor stays dark until the Windows GPU driver loads), points you to the exact TechPowerUp dump for your card (drop the `.rom` into `VBIOS/` and re-run), and pins it only after verifying the dump against your card (PCI ID + live-ROM byte comparison + techpowerup byte-swap auto-repair). Modify VM → Revert removes the pin. Cold attach (hotplug OFF) only — with hotplug ON the card arrives after Windows boots, so firmware screens can never appear on it. Redeploy: `sudo ./vfio.sh --install-self`. See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R99**: the auto-heal watchdog now keeps a **heal-history ring** (`autoheal-history.log` in the dynamic state dir — the last 20 events, one timestamped line per real action) so the heal history survives journal rotation and journal-permission limits; `sudo vfio --unstuck` **prints the last 10 events up front** before running the live detect-and-heal pass, and `--doctor` gained a **watchdog status line** (timer ACTIVE / installed-but-inactive / not installed + the age of the last heal + the ring size). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the watchdog is generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R98**: a **libvirt auto-heal watchdog** now runs the R97 recovery recipe by itself — a systemd timer (every 2 minutes) kills any hung `vfio-libvirt-hook` process (older than 90s; R97 bounds a healthy hook to ~50s so it is never touched) and, only when a timeout-bounded `virsh list --all` probe FAILS with the daemon claiming active, restarts virtqemud/libvirtd — with a cooldown so a fully-dead card never restart-flaps, and a **desktop notification** for every action (including the honest "reboot needed" verdict; the R96 fallback boots the VM GPU-less meanwhile). New `--unstuck` runs the heal **now** (`sudo vfio --unstuck` — also the post-install live test), and **main-menu option 14** confirms the watchdog's ON/OFF state in the menu and installs/reinstalls/removes it (the option-13 pattern). Auto-installed by `--install-dynamic-binding`; swept by `--reset` / `--install-early-binding`. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the hook + watchdog are generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R97**: **every libvirt call the hook makes is timeout-bounded** (the live freeze fix): when the card zombies at VM stop, qemu dies mid-reset and virtqemud can wedge — the hook's own virsh calls previously hung against the wedged daemon and blocked libvirt's stop job (the live "VM won't close, virt-manager frozen" incident). The forensics reason (5s), the mode-restore CLI (25s), and the fallback worker's calls (30s) are all bounded now — the hook can never deepen a libvirt wedge. Recovery recipe if it ever wedges anyway: `sudo pkill -f vfio-libvirt-hook` → kill the frozen virt-manager → `sudo systemctl restart virtqemud`. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the hook is generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R96**: the dead-GPU fallback is **mode-preserving** — when the GPU zombies while you have hotplug OFF, the VM still boots GPU-less immediately (no virt-manager surgery), but now your **hotplug-off choice survives the rescue flip**: the system remembers it, and once the card is healthy again (after the host reboot) you get a desktop message — *"The RX card is back on the bus — you can use hot-attach now"* — and your setting is restored automatically at the session's end. A deliberate toggle (tray / CLI) always supersedes the auto-restore. Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the hook is generated). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R95**: **zombie forensics** — the libvirt hook now stamps every VM-session start and logs `action=vm-stopped reason='…' session=<n>s` at every actual VM stop (libvirt's own classification: graceful shutdown vs force-destroyed vs crashed, plus the session length). The RX 9070's release-time zombie wedges during the Windows driver's power-down path; after a few VM cycles, `journalctl -t vfio-dynamic | grep vm-stopped` shows which shutdown mode and session lengths actually wedge your card — hard data instead of guesswork. Also: the consolidated R82-R94 validation harness (wiped from /tmp twice) now lives in the repo as `regression/vm-tui-harness.sh` (107 checks, per-run scratch). Redeploy: `sudo ./vfio.sh --install-self` + `sudo vfio --install-dynamic-binding` (the hook is generated — reinstall to regenerate it). See [Keeping the RX 9070 alive](#keeping-the-rx-9070-alive-soft-reboot-hard-kill-and-the-zombie-card).
- **R94**: the **Modify VM → Set up Looking Glass** path now makes the whole chain seamless — it **ensures the SPICE USB redirection device** (`<redirdev bus='usb' type='spicevmc'/>`, idempotent) in every guest-GPU VM, the device the B7 client's USB-audio path needs (Windows then shows **"Looking Glass USB Audio"** speakers in Sound settings — low-latency audio independent of the emulated sound card), and the setup now **ends with the final step spelled out**: install the **Looking Glass HOST application** inside Windows (`looking-glass-host-setup.exe` matching your client version — without it the shared memory never initializes and every window stays black), pick the USB-audio speakers, and enable the seamless auto-start (`sudo vfio --install-lg-autostart`). Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R93**: every host-app readiness check now accepts **both IVSHMEM magics** — the legacy `KVMFR` header **and** the B7 host app's `LGMP` session header (verified live: your B7 host writes `LGMP` into the shared memory, which the old single-magic check never recognized — the auto-start watcher sat silent and the manager's host-app wait always timed out even with the host app running). The manager's readiness wait, the `screen ✔` picker marker, and the auto-start watcher now all see a B7 host app as ready. After redeploying, regenerate the watcher: `sudo vfio --install-lg-autostart`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R92**: the option-9 debug-log **viewer** is aligned with the windows' 200-line standard — it tails the last 200 lines (was 40), the header says so, and the live-follow hint prints `tail -n 200 -f ...`, the same backlog every debug window opens with. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R91**: the debug windows now **say what they carry** — both window titles name the backlog (`VFIO manager logs (last 200 + live)` / `VFIO journal (all tags — last 200 + live)`), and option 9's window-choice labels + the plain-mode prompt state that each window opens with the last 200 lines then follows live, so a short log reads as a short log rather than an empty-by-design window. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R90**: the **manager** debug window now opens with the **same 200-line backlog as the journal window** — all three terminal variants spawn `tail -n 200 -F <debug log> <launch log>` (before: tail's default last-10 lines), and both manual fallback notes print the same ready-to-paste command; the manager dedup guard is updated in lockstep so repeated toggles still never stack windows. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R89**: the agent-wait timeout WARN is now **self-diagnosing** — when start-lg's Windows-readiness wait times out, one final locale-stable guest-ping appends an exact verdict to the WARN ("Final check: the channel exists but Windows has NOT connected the agent (still booting, or the agent service stopped/dropped)" / "the guest agent JUST answered — Windows is up" — reported as ✔ up, not a WARN / "NO agent channel" / "no answer"), distinguishing "Windows still booting" from "the agent dropped" without opening the debug log; the verdict is also mirrored into the debug event log. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R88**: `--install-self` is now **drift-proof and session-safe** — every install prints the deployed revision it updates **from → to** (`Deployed revision updated: R86 -> R88`), the install itself is **atomic** (temp file + rename — a running manager session keeps its own stable code instead of reading a shifting file mid-run), and an anchored running-instance guard warns when a vfio process is still using the deployed copy (exit + re-open it to pick up the new revision; the watcher/tray never false-match). Redeploy: `sudo ./vfio.sh --install-self`. See [Self-install](#self-install).
- **R87**: the Looking Glass launch can no longer be **killed by its own launch log**: on modern systemd distros `fs.protected_regular=2` denies `>>` opens (which always carry `O_CREAT`) on foreign-owned files in sticky `/tmp` **even for root** — after the R75 chown "repair" made `/tmp/vm-tui.log` fb-owned, the ROOT manager's own launch redirect was EACCES-denied, and a failed redirect aborts the launch before the client ever starts (the live "retry exhausted" report, on a file both writability gates called writable — `test -w` cannot see the `O_CREAT` denial). The ROOT launch now does its log redirect on the TARGET-USER side of the `runuser` (an in-child re-probe with a `/dev/null` fallback, so a log problem can never kill the client), both writability gates probe the REAL open, and the chown runs after the touch (fresh-boot logs are the right owner immediately). Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R86**: the transient "Running: ..." infobox shown while a menu action executes is now **per-action** — the old fixed "(the VM / Looking Glass may need a moment)" boilerplate claimed VM involvement for *every* action, so picking **Debug log** read as if a VM had to be started (it doesn't: the debug windows open the moment you enable debug, no VM involved). The VM/LG actions now show their own specific hint (start / shutdown / start-lg / lg — e.g. start-lg says "the VM + Windows boot waits can take a few minutes"), and the fast/local actions (All VMs, Force shutdown/reset, VM state, Debug log) show a plain "Running: ..." with no claim. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R85**: the GPU-hotplug journal window now opens **with backlog** — the follow command is `journalctl -n 200 -f -t <tag>...`, so the last 200 matching lines print before the live follow starts and a window opened right after a failure shows the failure itself instead of sitting empty until the next event. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R84**: **all-events logging** — the GPU-hotplug debug window now follows **EVERY journal tag the script's components log under** (bind/hook `vfio-dynamic` + the `vfio-live-attach` helper + the `vfio-reboot-flr` / `vfio-park-keepalive` monitors) in ONE window, built from a single `VFIO_JOURNAL_TAGS` source of truth (previously only `vfio-live-attach` was followed — a bind-script or monitor failure was invisible there), and the debug event log now captures **every remaining manager decision point**: the session resolution (refusal + resolved env), the agent-wait outcome, the pre-launch KVMFR state, the post-launch connection verdict (which matrix cell the run landed in), every liveness verdict (alive / died / retrying), and the MRU remember/prune. Three pre-ship bugs caught + fixed: the printer omitted the `journalctl` word itself (the window would have shown a usage error), the dedup pattern no longer matched the all-tags command line (windows would stack on repeated toggles), and the first draft appended a function name instead of calling it. The live-attach failure notifications now point at BOTH relevant journal tags. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R83**: the debug windows are now **per-source and operator-chosen** — option 9 asks which windows to open (1 = manager logs, 2 = **GPU hotplug journal** via `journalctl -t vfio-live-attach -f`, 3 = both, 0 = none; default both), each source in its own terminal side by side. The journal window runs journalctl as the spawned user (a restricted system-journal view shows journalctl's own honest permission notice). Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R82**: the **debug window works as originally intended** — it now tails BOTH logs (debug events + the LG client launch log) in one terminal, spawns as the desktop user when the manager runs as root (before: a root-spawned terminal never appeared — "debug log is not working"), opens IMMEDIATELY when you enable debug via option 9 (before: only at manager start with the env var), and never stacks duplicate windows. Also closed: the launch-log writability check now runs as the actual target user (a root-perspective check could pass while the re-launched user's redirect still killed the client), and the early-exit diagnosis no longer quotes days-old stale log lines from a disabled (unwritable) log — it says the log is disabled + the chown fix. Redeploy: `sudo ./vfio.sh --install-self`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R81**: the auto-start watcher now **explains a VM that never fires** — a VM running without Looking Glass configured gets a one-time notification after `VFIO_LG_AUTOSTART_NO_LG_WAIT` seconds (default 60; 0 = off): *"the auto-launch will not fire for it. Set it up: sudo vfio --install-looking-glass"* — instead of silently never firing. One-shot per VM boot; a late-starting host app still wins. Also clarified: the watcher's target VM is **detected** at install time (the guest-GPU VM enumerator), not hardcoded. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R80**: the Looking Glass auto-start is now **in the TUI** — main-menu option 13 (context-aware: install when absent, reinstall-vs-remove when present; Exit moved to 14), and the vm-tui manager's manual LG launch prints the tip pointing at the automatic sibling. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R79**: **Looking Glass auto-start** — `sudo vfio --install-lg-autostart` installs a per-user watcher that launches the Looking Glass client automatically the moment the VM is booted AND the Windows host app is up (the shared-memory readiness signal, so no black window), with the full Ctrl-lock input-capture preset, and pops the notification: *"mouse and keyboard are now HOOKED to the VM — Press Scroll Lock to release them and use the host Linux desktop."* It re-arms after every VM stop — no icon-clicking ever. No second window if a client is already open; knobs: `VM_TUI_LG_ARGS` / `VM_TUI_LG_BIN` / `VM_TUI_LG_SHM` / `VFIO_LG_AUTOSTART_POLL`. Removed by `--remove-lg-autostart`, `--uninstall-self`, `--reset`. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R78**: R77 parity for the vm-tui Looking Glass handoff — `start-lg`'s Windows-readiness wait (vmtui_wait_agent) is now event-driven: one quick probe ping (which alone preserves the instant "already up" and instant "no channel" fast paths — an event-first approach would have burned the full budget on a channel-less VM), then the agent-lifecycle event subscription for the exact connect moment, with the R70 poll kept verbatim as the fallback. Three more `$`-slips caught by shellcheck before shipping. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R77**: **event-driven live-attach readiness** — the hotplug helper now subscribes to libvirt's agent-lifecycle event and binds + hot-attaches the GPU at the EXACT instant the Windows guest agent connects (push, not poll: no 3s poll granularity, no repeated virsh calls; typically a few seconds earlier than the first successful poll), with the R23 guest-ping poll kept verbatim as the fallback (unsupported/timeout -> poll with the remaining budget -> fixed delay). Note: it replaces the *polling*, not the *agent* — virtio-win-guest-tools.exe must still be installed inside Windows, and attach-at-power-on remains deliberately unsupported on the RX 9070 (cold-attach = the reset-bug path). Redeploy the helper with `sudo vfio.sh --install-live-attach`. Also fixed 5 stale regression locks (proven pre-existing on HEAD) in lockstep with the R69/R68 intentional changes. See [Live-attach (hotplug GPU) workflow](#live-attach-hotplug-gpu-workflow--the-recommended-rdna4-path).
- **R76**: debug logging is now **toggleable live from the manager's own menu** — option 9 ("Debug log") asks Y/N in the dialog and starts/stops logging immediately (no restart, no env var; `VM_TUI_DEBUG=1` remains as auto-on-at-start). The debug log also got the R75 ownership hardening (chown-when-root, a one-time "events are being DROPPED" warning instead of silent drops, `VM_TUI_DEBUG_LOG` relocation). And a real hole found while building the toggle: the confirm dialogs (yesno + the typed-name inputbox) run inside the menu's output capture, where the fd dance painted them into the captured text — **invisible on a real whiptail since R74**; they now paint on a real-terminal fd kept open around the capture. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R75**: three live bugs root-caused + fixed — (1) the **false "does not list option key(s)" WARN**: the flag verification's 5s timeout cut the client's `--help` short on a host busy booting the VM (the option table prints after the startup logs); a timed-out/empty/table-less capture is now INCONCLUSIVE (an explicit skip, never a WARN; timeout = `VM_TUI_LG_HELP_TIMEOUT`, default 15); (2) **"it does not start Looking Glass"**: a root-owned `/tmp/vm-tui.log` (created by an earlier sudo run) made the user-launched client's `>>` redirect fail — and a failed redirect means the child never starts; the launch now repairs the ownership when root, the log is relocatable (`VM_TUI_LOG`), and an unwritable log degrades to launching without it (run `sudo chown $USER /tmp/vm-tui.log` once to fix the current file); (3) the **frozen "Running…" infobox**: the 1-2 minute bounded waits now paint LIVE progress infoboxes (via an fd kept open around the output capture). Plus the accepted suggestions: a **verdict header** on every action's dialog (✔ COMPLETE / ⚠ ATTENTION), a **`screen ✔` picker marker** (the guest's LG host app has initialized the IVSHMEM — that display is live), and the **debug window**: `VM_TUI_DEBUG=1` logs every event + detailed context to `/tmp/vm-tui-debug.log`, menu option 9 views it, and a best-effort secondary terminal tails it live. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R74**: fixed **every menu action's output being invisible in the whiptail TUI** (the live report: "the list vm settings does not show on whiptail" — it worked in plain mode, which pinpointed the TUI path): all output went to plain stdout, which the fullscreen whiptail dialog covers. Every action now routes through one path — in the TUI a transient "Running…" infobox plus the result in a dynamically-sized msgbox (the VM list, the state line, the Started/Force-stopped feedback, the Looking Glass notes, even the unknown-choice note); the plain path still streams directly with its ENTER pauses. Bonus: an action that dies no longer quits the whole manager — the menu survives and shows the error (the R49 pattern, both modes; the CLI subcommands keep die-to-exit). See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R73**: the **definitive Looking Glass readiness signal** — start-lg now waits for the Windows host app to write its **KVMFR magic into the VM's shared memory** (read directly from the IVSHMEM; strictly more precise than the guest-agent proxy — the agent being up doesn't mean the host app is up) and reports the **attach × host-state matrix** after the launch (connected+ready / connected+black-window-EXPECTED-will-resolve / not-attached+ready / not-attached+not-ready, each with its recovery), so a black window is never a mystery; plus **VM_TUI_WAIT_CONNECT** — a scriptable fully-connected wait that exits non-zero unless the client is attached AND the host app is ready (rc 0 = the display pipeline is actually up). Self-review fixes: newest-instance pid resolution (pgrep -n), a timeout-wrapped --help flag verification, the attached `-okey=value` form, stale local X11 DISPLAY validation, and **two pre-existing R48m bugs in `_link`** (the hyperlink branch printed the literal strings "_abs"/"_text" — masked because the plain-text/TUI branches took the correct path). See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R72**: vm-tui hardening round 2 (second six-point review, verdicts in the changelog) — the LG launch now verifies the client **connected** to the VM's shared memory (/proc fd/maps scan for the IVSHMEM; black-window guidance when unconfirmed), **pre-validates the capture-preset flags** against the client's own `--help` (version drift becomes a WARN, not silent behavior change), **retries once** on an early client exit (`VM_TUI_LG_RETRIES`), **validates the WAYLAND_DISPLAY socket** (stale env → live-socket fallback → precise refusal), **prunes deleted VMs from the recent list** + only offers a live ENTER default, states plainly when the agent wait was skipped/timed out ("expect a BLACK window … re-run lg"), and the root menu pre-warns when no desktop session is detectable. Fixed a pre-existing R61 bug (the tray session-env helper's wayland-socket fallback was dead code) + four more `$`-slips caught by the tooling. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R71**: vm-tui reliability round (six-point risk review, all fixed) — the Looking Glass client is never launched as root (target desktop user + display env resolved explicitly via `VM_TUI_LG_USER` > `SUDO_USER` > the first live graphical session; the tray's proven launch form; actionable refusal when no user/display is found, including SSH without a display); launch failures are diagnosed (the resolution reports why it failed, a dual client install says which one wins, and a post-launch liveness check prints the log tail + a diagnosis block on early exit); the capture preset state is reported honestly (ACTIVE with a self-verify hint, or "NOT forced — client defaults" — fixing the `VM_TUI_LG_ARGS=""` override that silently re-expanded to the full preset); destroy/reset require typing the VM name after a y/N that shows the VM's live state (`--yes` skips both); and the picker shows each running VM's guest-agent state (`agent ✔/✖`) so it is visible which VMs support the instant Looking Glass handoff. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R70**: two built-in VM manager (vm-tui) quality-of-life upgrades. (1) **Recent-first picker**: a most-recently-used list (capped at `VM_TUI_RECENT_MAX`, default 5) reorders the VM picker so the VMs you actually use take the lowest numbers — position 1 is the newest and the ENTER default, non-newest recents are marked `(recent)` in plain mode, and a pre-R70 last-vm seeds the list on upgrade. (2) **Guest-agent handoff for start-lg**: `vfio --vm-tui start-lg <dom>` now also waits for the virtio-win guest agent (guest-ping, the live-attach helper's proven handoff) after qemu reports `running`, so the Looking Glass client opens the moment Windows userspace is actually up; one shared `VM_TUI_WAIT_TIMEOUT` deadline covers both waits, a missing agent channel launches immediately with the `--install-virtio-win-guest-agent` hint, and `VM_TUI_WAIT_AGENT=0` opts out. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R69**: the **VM manager (vm-tui) is now BUILT IN** to `vfio.sh` — `vfio --vm-tui` (alias `--vm-manager`) or **main-menu option 12** — and the standalone `vm-tui.sh` is retired (single-file deploy). Same three modes (whiptail/dialog TUI, plain numbered menus, and CLI subcommands `list / state / start / shutdown / destroy / reset / start-lg / lg`) plus new `--tui <backend>` and `--yes` flags; it runs WITHOUT root (virsh via `qemu:///system`; from the root main menu the Looking Glass client is re-launched as the sudo-originating desktop user — R61 parity); the LG client resolves via the R68 dual-location resolver; destructive actions stay confirmed; `--uninstall-self` now sweeps the manager's `/tmp/vm-tui.log` + remembered-VM file. See [Built-in VM manager (--vm-tui)](#built-in-vm-manager---vm-tui).
- **R68**: the **distro/OBS-packaged `looking-glass-client` is now a first-class client** — the resolver checks BOTH locations (the self-compiled `/usr/local/bin/looking-glass-client`, which keeps precedence, AND the packaged `/usr/bin/looking-glass-client` — e.g. the openSUSE OBS rpm installed via `opi`), and every consumer uses it: the per-VM checklist `compiled ✔` marker, the smart disclaimer (silent once ANY client exists), the `--install-looking-glass-client` already-installed skip, and the desktop shortcut `Exec=` (points at the actual active binary). Context: the source-compile path on this host died at `GLES3/gl3.h` because the Packman-rebuilt Mesa devel packages (common on openSUSE multimedia setups) ship only GLES2 headers — the official OSS Mesa-libGLESv2-devel has them; the prebuilt OBS package sidesteps the whole toolchain question.
- **R67**: fixed the Looking Glass client compile failing on **egl** on openSUSE — the egl mapping pointed at `libglvnd-devel`, which zypper kept reporting as ALREADY INSTALLED ("nothing to do") three times while egl stayed unfound, because openSUSE's libglvnd-devel does not ship `egl.pc` (only glx/opengl/libglvnd — verified via rpm -ql). The real SUSE providers are the Mesa devel packages: `Mesa-libEGL-devel` (egl.pc), `Mesa-libGL-devel` (gl.pc), `Mesa-libGLESv2-devel` (glesv2.pc). The gl/egl/glesv2 zypper mappings now return candidate lists (libglvnd-devel + the Mesa package; an already-installed candidate is a harmless no-op), the two missing Mesa packages are added to the up-front build-dep list, and the self-heal now VERIFIES after each install round that pkg-config can actually see the module — when the mapped packages are already installed but the module is still invisible it says so precisely and bails early with the `zypper se --provides 'pkgconfig(<module>)'` hint instead of burning all 3 retries on identical failures.
- **R66**: fixed the Looking Glass client compile failing on openSUSE — the zypper build-dep list was missing `libXinerama-devel` + `libXcursor-devel` (added), and the R48j self-healing cmake NEVER actually worked: its missing-module parser could not read the real CMake error block (the blank line between the header and the ` - module` list killed the awk grab state, and CMake's three-space indent never matched the one-space anchor). The parser is rewritten (any indent, version constraints stripped, blanks before the first module tolerated) and verified END-TO-END with a mini cmake project + a fake package manager: attempt 1 fails -> module extracted -> mapped -> auto-install -> attempt 2 configures OK.
- **R65**: fixed the VFIO kernel health audit **false-positive CRITICAL** — the log scanner for vfio-pci probe/BAR errors matched the kernel *command-line echo* lines (they contain the literal strings `vfio-pci` (from this script's own `vfio-pci.disable_idle_d3=1` param) and `bar` (from its own `amdgpu.rebar=0`)), so a perfectly healthy boot graded as `HEALTH: FAIL`. The scan now excludes command-line echo lines entirely and requires real error signatures (`BAR [0-9]`, `probe … failed`). Verified live on the reporting host: the old pipeline matched exactly the 2 echo lines in the journal; the fixed pipeline matches nothing on the same journal, and `--health-check` now reports `Kernel regression: NO`.
- **R64**: dead-GPU resilience — a dead guest GPU can no longer block the VM (the live report: `ERROR: Guest GPU not present in sysfs` failed the VM start outright). Every dead-GPU path in the bind script now attempts recovery (including a bare PCI **rescan** when the card is entirely off the bus), then exits with the dedicated code 42 and ONE unified actionable message + desktop notification: what happened (the card dropped off the bus — the 'zombie' state), that it is **NOT a config problem**, the real fix (**save your work and reboot the host when convenient**), and that the VM still starts. The libvirt hook's **dead-GPU fallback** (`VFIO_DEAD_GPU_FALLBACK=1`, default) catches exit 42 and **auto-restarts the VM WITHOUT the GPU** (flips it to live-attach mode=on via a detached worker, GPU stripped from the XML): the VM boots on the virtual display, and the live-attach helper **binds + hot-attaches the GPU automatically the moment it is alive again** (`VFIO_LIVE_ATTACH_GPU_ALIVE_WAIT`, default 120s) — usually right after the reboot. Loop-guarded (one fallback per VM per 10 min; cleared on the next healthy bind); `VFIO_DEAD_GPU_FALLBACK=0` restores the old fail-the-start behavior. See [Rapid stop/start and the header-127 alive-check](#rapid-stopstart-and-the-header-127-alive-check).
- **R63**: native KDE dialogs for the tray (final tray-polish round) — on Plasma the tray applet now uses **kdialog** (native look; `--yesno`/`--msgbox` mirror zenity's `--question`/`--info` semantics exactly) and falls back to zenity everywhere else, chosen per call from the desktop identity env (XDG_CURRENT_DESKTOP / XDG_SESSION_DESKTOP / KDE_FULL_SESSION — now also forwarded by the install-time launch — with a "kdialog + plasmashell present" heuristic when the identity env is stripped). On KDE, kdialog is BEST-EFFORT auto-installed when missing ('kdialog' is the package name on every distro); zenity stays the guaranteed fallback, so nothing ever blocks. `--self-test` reports kdialog on KDE sessions. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R62**: universal icon-theme auto-install + themed tray-glyph fallback (any theme, any distro). When the desktop user's CONFIGURED icon theme is missing (observed live: the un-packaged third-party "Snowy" theme -> kf warning "Icon theme Snowy not found" -> generic tray glyph), the tray setup now reads the configured theme from the session config (KDE kdeglobals, then the GTK settings), probes the XDG icon path, and **auto-installs the distro package when the theme has one** (breeze -> `breeze-icon-theme` on openSUSE/Fedora/Debian + `breeze-icons` on Arch/Alpine/Void; adwaita / papirus / hicolor -> the same name everywhere; yaru -> `yaru-icon-theme` on Fedora/Arch + `yaru-theme-icon` on Debian/Ubuntu). Un-packaged store themes get clear guidance instead (System Settings -> Icons -> Get New Icon Themes, or switch to a packaged theme). The applet also retries the glyph with breeze -> adwaita -> hicolor before the standard pixmap, so the tray icon stays themed even with a missing theme. PURELY best-effort — never blocks the tray; `--self-test` reports the icon-theme state. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R61**: fixed the python3 tray applet **crashing with SIGABRT at tray-install time** (the "crash when it tries to enable tray icon" report) + notify-send auto-install. Root cause (live coredump + journal): the install-time launch inherited `WAYLAND_DISPLAY`/`DISPLAY` from the sudo env — which strips them — so the applet started **display-less**, Qt fell back to the xcb platform with an EMPTY display and aborted (`could not connect to display` -> SIGABRT; the journal's "xcb-cursor0 is needed" line is Qt's canned advisory — `libxcb-cursor0` was installed all along). Fixes: the launch now **discovers your real desktop session's display env** from the live session process (new `_tray_session_display_env`), and the applet itself **exits cleanly with an actionable message** if ever started display-less instead of crashing (the autostart still starts it on login). Plus: **notify-send is auto-installed** when missing (openSUSE: `libnotify-tools`; Fedora: `libnotify`; Debian/Ubuntu: `libnotify-bin`; Arch/Alpine/Void: `libnotify`) — best-effort, never blocks the tray. `--self-test` reports the notify-send state. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R60**: zenity (the tray's confirmation/status/ReBAR dialogs) is now AUTO-INSTALLED too — the tray install had one remaining manual prerequisite after R59: zenity. When it is not installed, the tray setup **auto-installs the distro package with NO prompts** (`zenity` is the package name on every distro — zypper/dnf/yum/apt-get/pacman/apk/xbps-install all ship a package literally named `zenity`), with the **`have_cmd zenity` re-check** as the success criterion (a package manager can exit 0 without the binary landing on PATH). On failure (offline / repo error / no PM / no sudo) the tray is skipped with the per-distro manual commands and the CLI toggle keeps working — never fatal. With R58 (TUI backend) + R59 (PySide6) + R60 (zenity) the tray install is **fully hands-off on a fresh distro**; the only remaining manual prerequisite is the self-installed `vfio` CLI itself (`--install-self`). `pkexec`/polkit is deliberately NOT auto-installed: it is a core systemd desktop component present wherever a system tray can exist, and a missing pkexec surfaces at toggle time as the tray's own critical notify. `--self-test` reports the zenity state; `--uninstall-self` documents the shared-package policy. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R59**: PySide6 tray-toolkit AUTO-INSTALL — the live-attach tray setup no longer requires you to install PySide6 manually: when it is not importable, the tray install **auto-installs the distro package with NO prompts** (`zypper install python3-pyside6` on openSUSE — with an automatic retry using the exact versioned name for your python, e.g. `python313-pyside6`, if the unversioned name resolves to a non-default build; `dnf install python3-pyside6` on Fedora/RHEL; `apt-get install python3-pyside6` then the `python3-pyside6.qtwidgets`/`.qtnetwork` module subpackages on Debian 13+/Ubuntu 24.10+; `pacman -S pyside6` on Arch; `apk add py3-pyside6` on Alpine; `xbps-install -Sy python3-PySide6` on Void). Success is decided by the **import re-check** (`python3 -c 'import PySide6.QtWidgets, PySide6.QtGui'`) — the same import the tray applet performs — not the package manager's exit code. On failure (offline / repo error / package unavailable / no package manager / no sudo) the tray is skipped with the exact per-distro manual commands, and the CLI `--live-attach-toggle` keeps working — never fatal. Read-only modes never install anything; `--self-test` reports the toolkit state; `--uninstall-self` documents that the auto-installed package is a shared system package and is deliberately left in place. See [System-tray hotplug on/off toggle (R41)](#system-tray-hotplug-onoff-toggle-r41).
- **R58**: cross-distro TUI backend — the wizard/menu dialogs now run on **whiptail OR dialog** (whiptail preferred; both write the dialog result to stderr, so the existing output capture works unchanged with either), and interactive modes **auto-install the distro's backend package with NO prompts** when none is present: `dnf install newt` (Fedora/RHEL — the newt package *provides* whiptail), `apt-get install whiptail`, `zypper install newt`, `pacman -S whiptail`, `apk add newt`, `xbps-install dialog`. If the install fails (offline / repo error / no package manager / no sudo), the script prints the exact manual commands and **continues in plain-text mode** — nothing breaks. Read-only modes (`--verify`, `--detect`, `--doctor`, `--self-test`) never install anything, and `--no-tui` opts out of both the TUI and the auto-install. See [TUI (whiptail) support vs plain-text mode](#tui-whiptail-support-vs-plain-text-mode).
- **R57**: PATH hardening — after `--install-self`, a bare non-root `vfio` died with `ERROR: Missing required command: modprobe` because modprobe lives in `/usr/sbin`, which is missing from regular user shells' PATH (fish / linuxbrew / minimal DE sessions; root's PATH has it, so the sudo install itself worked). The script now appends `/usr/local/sbin:/usr/sbin:/sbin` to PATH (only when missing and the dir exists) before any dependency check, so the gate and every by-name `modprobe`/`runuser`/`modinfo` call work for non-root users. No-op for root. See [Verification and troubleshooting](#verification-and-troubleshooting) for the dedicated note.
- **R36**: live-attach (hotplug GPU) opt-out now reverts an already-active setup. Previously, selecting "no" at the `--install-dynamic-binding` RX 9070 live-attach prompt only printed skip notes and left live-attach active (the VM XML still had the GPU hostdev stripped, the helper/VM-list/backups stayed on disk, `VFIO_DYNAMIC_LIVE_ATTACH` stayed `1`) — the user reported "select no for hotplug it still on the system does not switch." Now "no" calls `remove_live_attach` (restores the GPU hostdev to each VM's XML from the per-VM `live-attach-backup-<dom>.xml` backup, detaches the virtio-win ISO, flips the conf to `0`) so the VM switches back to normal dynamic binding — mirroring the vBIOS/stealth opt-out-revert pattern. Two new override flags `--live-attach` (force on) / `--no-live-attach` (force skip + revert) via a new `LIVE_ATTACH_OVERRIDE` var; the RX 9070 recommendation prompt now only runs when no override is given (so the revert works for every GPU family, not just RX 9070 / RDNA4). `remove_live_attach` is now best-effort (`return 0`) so the bare calls under `set -e` (the dynamic opt-out, `--install-early-binding`, `--reset`) no longer abort mid-cleanup when live-attach was never active.
- **R34**: added self-install + config pickup. `--install-self` copies this script to `/usr/local/bin/vfio` (on PATH as `vfio`) and drops the fish/bash/zsh completions into their vendor auto-load directories (`/usr/share/fish/vendor_completions.d`, `/usr/share/bash-completion/completions`, `/usr/share/zsh/site-functions`) so they load with no `source` step; idempotent (re-run to update), backs up any prior installed copy, has a same-file guard so running the installed copy refreshes completions only, dry-run aware. `--uninstall-self` removes the installed copy + the 3 completion files (our names only); idempotent; prompts before removing; does NOT touch the VFIO config (`--reset`) or the repo copy. `--reset` gained an additive hint pointing at `--uninstall-self`. New `maybe_pickup_leftover_conf()`: when the install wizard (or `--menu` Full configure) starts and `$CONF_FILE` is missing but a `$CONF_FILE.bak.<ts>` exists, it globs the newest backup, prints a summary (guest/host GPU BDFs + binding mode + ts), prompts (default Y) to restore, copies the backup to `$CONF_FILE`, and re-applies the binding via the existing dynamic/early switchers, then exits 0 so the wizard is skipped. Wired into `preflight_existing_config_gate`. Full CLI wiring (MODE comment, parse_args, usage one-liner + help, fish/bash/zsh completions, main dispatch) mirroring the R33 `--menu` pattern; two new `--menu` entries. Also hardened `prompt_yn` to fall back to stdin when `/dev/tty` is unusable (setsid / sudo without an allocated tty / CI). New `regression/self-install-smoke.sh` (temp-root install + idempotency + same-file guard + uninstall + pickup extraction; rc=0) and an R34 assertion block in `regression/live-attach-regression.sh`; updated the R23/R27/R33 contiguous-substring assertions for the new `--install-self --uninstall-self` / `| install-self | uninstall-self |` tokens.
- **R33**: added an interactive installer menu (`--menu`) — launches `vfio_menu()`, a whiptail TUI (plain-text numbered fallback under `--no-tui` / no whiptail) that loops back after each action so you can configure / switch binding / live-attach / virtio-win / stealth / verify / detect / reset without running the whole wizard or remembering individual flags. The `--menu` dispatch requires root + writable-root in `main()` (preserves `--menu` across the sudo re-exec that `require_root` performs); each menu option dispatches to the same installer function the corresponding `--install-*` flag uses, with the same root / systemd / writable-root / libvirt / conf guards, so a menu action is equivalent to running that flag. The status header (config present + binding mode) refreshes each loop. Full CLI wiring (MODE comment, parse_args, usage one-liner + help, fish/bash/zsh completions, main dispatch). Extended `regression/live-attach-regression.sh` with an R33 assertion block (vfio_menu function + dispatch targets + loop-back + exit + full CLI/completion wiring) and updated the R23/R27 contiguous-substring assertions for the new `--menu` / `| menu |` tokens; updated `regression/dynamic-binding-smoke.sh` likewise.
- Added a PCI device alive-check to the generated bind script (`--bind-now`) so a guest GPU that has fallen off the PCI bus (D3cold reset bug from rapid VM stop/start cycles, config space all 0xff) is no longer reported as a successful bind: the "already on vfio-pci" early-return and the post-bind verify now both read `vendor` sysfs and live `config` space, attempt a PCI function-level reset once if the card is dead, and on a still-dead card log + exit non-zero with an actionable "Unknown PCI header type 127, card needs a host reboot" message so libvirt aborts the VM start cleanly instead of qemu crashing. Success log now says `bound to vfio-pci (verified, alive)`.
- Documented rapid VM stop/start guidance: rapid cycles can still drop the RX 9070 / RDNA4 off the bus (hardware/firmware), so the alive-check fails clean; a cooldown between stop and start and optional `VFIO_DYNAMIC_PCI_RESET="1"` reduce the chance of the card dying between cycles.
- Added a rapid stop/start cooldown readiness probe to the generated bind script: on every VM stop (`--release`) the bind script records a timestamp to `/var/lib/vfio-dynamic/last-vm-stop.ts`, and on the next VM start (`--bind-now`) within `VFIO_DYNAMIC_COOLDOWN_SECONDS` (default 10s, `0` disables) of that stop, it ACTIVELY polls the card's liveness (vendor sysfs + live config space) until the card is alive OR the cooldown window expires — instead of a dumb fixed-time gate. A card that recovered early proceeds immediately; a card that is still dead after the window dies with an actionable "card needs a host reboot" message so libvirt aborts the VM start cleanly before any sysfs writes. This is the PROACTIVE complement to the reactive alive-check (Q3n) — it gives the card time to recover from a rapid stop/start D3cold exit and only fails if it does NOT recover. New conf key `VFIO_DYNAMIC_COOLDOWN_SECONDS` with a WHY note; keep it below `VFIO_HOOK_BIND_TIMEOUT` (default 20) so the probe cannot hit the hook deadline.
- USB mitigation hard-block prompt flow now explicitly warns that active `authorized=0` hard-blocking makes matched USB devices unavailable for VM USB passthrough, and explains this mode is a last-resort fallback for reset/timeout loops that persist after detach-only mitigation.
- USB mitigation hard-block disable flow now automatically restores `authorized=1` for previously hard-blocked, policy-matched USB targets so turning hard-block off immediately unblocks those devices without requiring manual sysfs commands.
- Colorized USB mitigation effective-target status tags and legend output (`[MITIGATE]`, `[HOST-BOUND]`, `[HARD-BLOCK]`, `[EEE-OFF]`) so summary-state rendering now matches the rest of the colored mitigation flow when `ENABLE_COLOR=1`, with plain-text fallback preserved when color is disabled.
- Colorized USB mitigation effective-target summary totals counters (`mitigate`, `hard-block`, `eee-off`) to match state-tag colors when `ENABLE_COLOR=1`, while keeping plain numeric totals in no-color mode.
- Clarified USB mitigation bluetooth-service guard UX so the flow now prints explicit current status (`enabled`/`disabled`) and explicit unchanged-state output (`remains <enabled|disabled>`) instead of ambiguous wording.
- Corrected USB mitigation effective-target summary semantics so `[HARD-BLOCK]` tags/counts are shown only for active `[MITIGATE]` targets under policy, preventing misleading host-bound hard-block labeling in include-only flows.
- Added USB mitigation support for optional USB Ethernet EEE-off targeting (per selected USB NIC VID:PID IDs) with USB-only safeguards.
- Expanded USB Bluetooth mitigation advanced policy controls with additive config keys:
  - `USB_BT_STOP_BLUETOOTH_SERVICE` to gate temporary `bluetooth.service` stop/start around mitigation actions.
  - `USB_BT_HARD_BLOCK` and `USB_BT_HARD_BLOCK_IDS` for optional aggressive USB `authorized` 0/1 toggling on selected IDs.
- Added interactive USB mitigation prompt flow for `USB_BT_STOP_BLUETOOTH_SERVICE` so users can explicitly enable/disable bluetooth.service stop/start integration during mitigation runs.
- Added an install-time “USB mitigation effective targets” summary that enumerates detected USB devices with `[MITIGATE]`, `[HOST-BOUND]`, `[HARD-BLOCK]`, and `[EEE-OFF]` tags to make active targeting policy easier to understand.
- Improved USB Bluetooth detection fallback so adapters with Bluetooth in product/manufacturer text still get Bluetooth hints and yellow index emphasis in the exclusions picker when class/driver metadata is unavailable.
- Added `--reset-usb-mitigation` mode to remove only USB mitigation artifacts/config (including USB Ethernet EEE-off settings) without touching core VFIO GPU passthrough setup.
- Updated CLI/help/completion coverage to include `--reset-usb-mitigation` consistently across fish/bash/zsh completion output paths.
- Added `--remove-bootlog` as an additive convenience alias of `--disable-bootlog` so install/remove bootlog flows read naturally (`--install-bootlog` vs `--remove-bootlog`).
- Added colorized numbered option output for the USB Ethernet EEE-off picker so EEE selection prompts match the existing USB mitigation visual style.
- Added focused regression coverage for:
  - multiline zsh `_arguments` completion structure,
  - USB-only reset behavior (`--reset-usb-mitigation`) preserving core VFIO artifacts,
  - USB Ethernet EEE-off colorized option output and persisted ID selection.
- Extended focused regression coverage for:
  - USB Ethernet EEE-off picker plain-text fallback output when color is disabled (`ENABLE_COLOR=0`),
  - top-level `main --reset-usb-mitigation` parser/dispatch path (including safety-gate wiring) in addition to direct helper-path behavior.
- Added optional **dynamic (libvirt-hook) GPU binding mode** as a more reliable alternative to early binding for RX 9070 / RDNA4 cards that hit the `Unknown PCI header type 127` reset bug when bound to vfio-pci too early:
  - new `VFIO_BINDING_MODE` config key (`early` default | `dynamic`) and `--binding-mode early|dynamic` install-mode override flag,
  - `dynamic` lets `amdgpu` load first and a generic libvirt `qemu` hook switches the guest GPU to vfio-pci only when a VM that has it attached is started (no hardcoded VM/domain names — the hook reads the VM XML from stdin and matches PCI `<hostdev>` addresses),
  - the hook's `--bind-now` path sets `d3cold_allowed=0` per-device and verifies the device actually landed on vfio-pci, aborting the VM start cleanly on failure,
  - `--release` leaves the GPU on vfio-pci by default (safer for RX 9070) or rebinds to the host driver when `VFIO_DYNAMIC_REBIND_HOST=1`,
  - dynamic mode skips/strips `vfio-pci.ids=` and `rd.driver.pre=vfio-pci` from the kernel cmdline while keeping IOMMU and AMD stability params.
- Added standalone binding-mode switchers so you can flip modes without re-running the full wizard:
  - `--install-dynamic-binding` — sets `VFIO_BINDING_MODE=dynamic`, installs the libvirt hook, strips early-binding cmdline tokens, syncs BLS.
  - `--install-early-binding` — sets `VFIO_BINDING_MODE=early`, removes the hook (restoring any pre-existing qemu hook), re-adds early-binding cmdline tokens, syncs BLS.
- Added `--detect` remediation offer (`maybe_offer_detect_dynamic_binding`) that suggests switching to dynamic binding when an AMD guest GPU is still on `amdgpu` with reset-bug markers in kernel logs and the current mode is `early`.
- Made `--verify` and `--detect` binding-mode aware: dynamic mode no longer fails the guest-GPU-not-on-vfio-pci check at boot (expected on `amdgpu` until VM start) and instead checks the hook script + qemu entry presence; `--detect` reports binding mode and libvirt hook status.
- R53: the dynamic-binding hook checks now print an actionable FIX hint when the hook script/qemu entry is missing (`sudo vfio --install-dynamic-binding`), and a non-root `--verify`/`--detect` no longer false-fails the qemu-entry check when `/etc/libvirt/hooks` is root-only (0700) — it probes via passwordless sudo when available and otherwise reports INFO/unknown instead of FAIL. A successful `--reset` also sweeps the `.bak.*` files it created this run.
- Confirmed `--reset` and rollback now remove/restore the libvirt qemu hook (restoring any pre-existing user-managed hook from `.bak` backup).
- Added AMD GPU stability kernel parameters `vfio-pci.disable_idle_d3=1` and `pcie_port_pm=off` to the AMD-gated stability blocks in all 3 bootloader paths, with new override flags `--amd-disable-idle-d3`/`--no-amd-disable-idle-d3` and `--amd-pcie-port-pm-off`/`--no-amd-pcie-port-pm-off` (extending the 4-flag AMD override pattern); both are removed by `--reset` and documented in manual instructions for unsupported bootloaders.
- Added `regression/dynamic-binding-regression.sh` with static wiring + functional assertions (VM-XML detection, dynamic cmdline stripping, unbind/bind flow, post-bind verification, failure propagation) ending with a FAIL SUMMARY block, and extended `regression/custom-kernel-params-regression.sh` with 28 assertions for the new AMD stability params.
- **R32**: fixed the virtio-win ISO CD-ROM attach target naming — the python now picks a free `sdX` target (sda, sdb, sdc…) for the SATA bus cdrom, not `vdX` (virtio-blk naming, which made libvirt reject the define with a colliding drive address). Also guarded the `virsh define` with `|| _define_rc=$?` so a define failure is REPORTED instead of silently aborting the script on `set -e`. LIVE-verified: the CD-ROM now attaches to win11 (`sdc`, SATA, no collision).
- **R31**: fixed the missing hotplug notification — the R26 "already active" idempotency path used to return 0 BEFORE regenerating the live-attach helper, so a re-run on an already-active setup shipped a stale helper on disk (pre-R27, no `_notify_desktop`) and the desktop notification never fired even though the attach succeeded. The already-active path now regenerates the helper + hook + bind-script before returning.
- **R30**: on Fedora/RHEL-family, `virtio-win` is NOT in the default repos — the script now adds the fedorapeople virtio-win repo first (`curl`/`wget` the `.repo`), then `dnf install virtio-win`. Removed the 270MB ISO auto-download; the script now only prints the links (stable ISO URL + archive URL + RPM URL) so the operator downloads the ISO themselves. New constants `VIRTIO_WIN_REPO_URL`, `VIRTIO_WIN_RPM_URL`.
- **R29**: wired the virtio-win ISO attach into the `--install-dynamic-binding` RDNA4 flow as an opt-in prompt (default N, gated on live-attach being active) with a DISCLAIMER (host-side ISO attach only; agent install is manual inside Windows; VM must be shut off; fixed-delay fallback still works).
- **R28b**: made `--install-virtio-win-guest-agent` distro-aware (`is_fedora_like` / `is_opensuse_like` / apt / pacman) instead of just probing for the binary, naming the distro in the message.
- **R28**: added `remove_virtio_win_guest_agent()` — detaches the script-attached virtio-win ISO CD-ROM from each shut-off VM (only removes a cdrom whose source is one of the two script-managed ISO paths — never a real optical drive or a different ISO) and removes the downloaded fallback ISO (never the distro ISO, which is package-manager-owned). Wired into `remove_live_attach` so `--reset` and `--install-early-binding` clean it. Added `VIRTIO_WIN_ARCHIVE_URL` (every released ISO, by date) printed in the agent output + the dynamic-setup recommendation.
- **R27**: added `--install-virtio-win-guest-agent` — resolves the virtio-win driver ISO and attaches it as a SATA CD-ROM to each shut-off guest-GPU VM (idempotent, free `vdX`→`sdX` target, `virt-xml-validate` + `virsh define`). Added a hotplug-ready desktop notification to the live-attach helper (`notify-send` via `runuser` to each `/run/user/<uid>`) on attach success (normal urgency) + on bind/attach/missing-XML failures (critical). Full CLI wiring (MODE comment, parse_args, usage, fish/bash/zsh completions, main dispatch).
- **R26**: `install_live_attach` idempotency — a re-run on an already-active setup detects the already-active state (conf=1 + helper + VM list + GPU device XML) and prints the green *"✔ Live-attach is already active"* banner + returns 0, instead of a confusing *"No shut-off VMs found"* error.
- **R25**: added an RDNA4 live-attach recommendation prompt (opt-in, default N) at the end of `--install-dynamic-binding` that calls `install_live_attach` set-e-safe via `||`.
- **R24**: SBR Phase-2 force-kill recovery — a force-killed VM (`virsh destroy` / BSOD) drops the RX 9070 off the PCI bus; the lighter Phase-1 `remove+rescan` recovery often fails on Navi 48. The bind script and the park-keepalive monitor now escalate to a Secondary Bus Reset (`_secondary_bus_reset` — RST# pulse on the upstream port via BridgeCtl `0x3E` bit 6) + rescan, so the force-killed card is re-enumerated and reusable without a host reboot. The `_secondary_bus_reset` helper is duplicated into both generated scripts (standalone, not sourced). LIVE-verified.

- **R23**: live-attach (hotplug GPU) support — an optional binding method where the VM starts WITHOUT the GPU and the GPU is hot-attached to the running VM after a delay via `virsh attach-device --live`. New constants (`LIVE_ATTACH_HELPER`, `LIVE_ATTACH_GPU_XML`, `LIVE_ATTACH_AUDIO_XML`, `LIVE_ATTACH_VM_LIST`), `install_live_attach` / `install_live_attach_helper` / `remove_live_attach`, the libvirt hook's live-attach branch (setsid-detached, anti-deadlock), `--install-live-attach` CLI mode + dispatch + completions + usage. The helper auto-injects a qemu guest-agent `<channel>` into the VM XML for the smart `guest-ping` handoff, with a fixed-delay fallback.

- **Q3w**: park-keepalive monitor — a systemd service (dynamic binding only, instant on) that periodically checks whether the guest GPU parked on `vfio-pci` between VM sessions is still alive and proactively recovers it if it died. Extensions: a state file (persists the failure streak across restarts), a systemd-sleep resume hook, a one-shot check unit + udev rule, and conf keys for max-fails/backoff-max/notify.
- **Q3y**: PCIe Gen1-downtrain + adaptive-restore wrapping on every RX 9070 family PCIe link-retrain/reset path (bind, release, park-keepalive, reboot-FLR), gated on `_is_guest_rx9070_family`. Helpers `_pre_reset_gen1_downtrain`, `_post_reset_restore_link`, `_gpu_upstream_port` (with a `pci_bus/<domain:bus>` fallback for a missing device entry), `_rx9070_gated_soft_flr`. `bind_one` calls the gated soft-FLR at all three reset sites. `VFIO_REBOOT_FLR_MAX_GEN` doc broadened to cover every RX 9070 recovery path.
- **Q3z**: vBIOS ROM auto-injection — `install_vbios_romfile` auto-detects a matching `*.rom` dump in a `VBIOS/` folder next to the script (matched by the ROM's own embedded PCI Vendor:Device ID), copies it to `VBIOS_RUNTIME_DIR`, pins it via `<rom file='...'/>`. Two-tier matcher (`_vbios_rom_matches_gpu`), techpowerup deep-link resolver + byte-swap auto-repair, `verify_vbios_candidates` in `--verify`. Removed by `--install-early-binding` and `--reset`.


---

## High‑level design

### Main goals

At a high level, `vfio.sh` aims to be a **single, auditable entry‑point** for GPU passthrough host configuration. Instead of copy‑pasting pieces from multiple guides (GRUB tweaks, modprobe snippets, systemd units, scripts, audio hacks), this tool assembles them under one orchestrated, interactive flow.

1. **Bind only the devices you explicitly chose** to `vfio-pci`:
   - The script discovers all GPUs and audio devices with `lspci`.
   - You pick a **guest GPU** (for passthrough) and a **host GPU** (for your desktop).
   - For audio, you pick which PCI audio device stays on the host and which (if any) gets passed through.
2. **Prefer PCI BDFs over raw IDs**:
   - Devices like AMD HDMI audio can share the same PCI ID (e.g. `1002:ab28`) on multiple GPUs.
   - Binding by `vendor:device` could accidentally bind **both** cards.
   - The script stores **full BDFs** (e.g. `0000:06:00.1`) in `/etc/vfio-gpu-passthrough.conf`.
3. **Minimize risk**:
   - Refuses to proceed if host GPU and guest GPU are the same.
   - Warns if guest GPU appears in use (DRM node open, etc.) and requires a manual confirmation phrase.
   - Hard‑gates suspicious IOMMU groups and mis‑matched audio slots with explicit confirmations.
4. **Be explicit about persistent changes**:
   - All file paths, systemd units, and kernel parameters are clearly shown before they are written.
   - Backups are created **once per run** and a standalone rollback script is generated.

### Files created / managed

This section describes the core artifacts the script manages. All paths are centralized near the top of `vfio.sh` as simple variables (`CONF_FILE`, `BIND_SCRIPT`, etc.), so you can easily adjust them if you want a different layout.

The script uses the following paths on the host:

- **Configuration**
  - `/etc/vfio-gpu-passthrough.conf` – main configuration file (host/guest BDFs, audio, vendor, PipeWire node name).

- **Core VFIO binding logic**
  - `/usr/local/sbin/vfio-bind-selected-gpu.sh` – run early at boot by systemd; binds only the configured devices to `vfio-pci`. In dynamic binding mode it is a no-op at boot and is instead invoked with `--bind-now`/`--release` by the libvirt hook at VM start/stop.
  - `/etc/systemd/system/vfio-bind-selected-gpu.service` – system service that runs the bind script before the display manager and libvirt/qemu.

- **Dynamic binding (libvirt hook, optional)**
  - `/usr/local/sbin/vfio-libvirt-hook.sh` – generic libvirt `qemu` hook that switches the guest GPU to `vfio-pci` only when a VM that has it attached is started (reads VM XML from stdin; no hardcoded VM names).
  - `/etc/libvirt/hooks/qemu` – libvirt hook entry point that execs the hook script above.

- **Modules / blacklists**
  - `/etc/modules-load.d/vfio.conf` – ensures `vfio`, `vfio_pci`, `vfio_iommu_type1`, `vfio_virqfd` are loaded at boot.
  - `/etc/modprobe.d/vfio-optional-blacklist.conf` – optional, only written if you explicitly choose to blacklist vendor drivers.

- **Audio helpers**
  - `/usr/local/bin/vfio-set-host-audio.sh` – optional helper that sets your **desktop default audio sink** (PipeWire/PulseAudio) after login.
  - `~/.config/systemd/user/vfio-set-host-audio.service` – optional user‑level systemd unit to run the audio helper on login.

- **USB Bluetooth passthrough stability (optional)**
  - `/usr/local/sbin/vfio-usb-bluetooth.sh` – helper to detach USB Bluetooth adapters from the host `btusb` driver (stops reset-spam while keeping the device available for VM USB passthrough).
  - `/etc/systemd/system/vfio-disable-usb-bluetooth.service` – optional system service that runs the helper at boot.
  - `/etc/udev/rules.d/99-vfio-disable-usb-bluetooth.rules` – optional udev rule that triggers the systemd service when a USB Bluetooth interface appears.
  - `/etc/vfio-usb-bluetooth-match.conf` – match policy file with `MATCH_MODE`, `INCLUDE_IDS`, and `EXCLUDE_IDS` (configured from the installer’s numbered USB exclusion picker).

- **Openbox monitor auto-activation (optional)**
  - `/usr/local/bin/vfio-openbox-activate-monitors.sh` – helper that detects currently connected displays and enables them with `xrandr`.
  - `/etc/xdg/openbox/autostart` – additively updated with a managed marker block that starts the helper in Openbox sessions.

- **Backups and rollback**
  - `*.bak.<timestamp>` – backups of files the script edits (e.g. `/etc/default/grub.bak.20250101-120000`).
  - **Dry runs never touch backups** (R52): `--dry-run` no longer deletes existing rotation `.bak.*` files, and `--reset --dry-run` previews the `.bak` sweep instead of performing it.
  - `/root/vfio-rollback-<timestamp>.sh` – rollback script that tries to restore backups, regenerate GRUB and rebuild initramfs.

All writes are done via an **atomic helper** (`write_file_atomic`) to avoid leaving partial or truncated files during failures.

---

## Requirements

The script tries to detect as much as possible at runtime, and will **refuse to continue** or fall back to read‑only/reporting modes when critical assumptions are not met.

### Hardware assumptions

- At least **two GPUs** detected by `lspci`:
  - One will be the **host GPU** (desktop display).
  - One will be the **guest GPU** (assigned to the VM).
- IOMMU support in CPU + chipset (VT‑d/AMD‑Vi) and **enabled in BIOS/UEFI**.

### Software assumptions

Mandatory commands:

- `bash`, `lspci`, `modprobe`, `sed`, `awk`, `grep`, `install`, `mktemp`
- `systemd` as PID 1 (`/run/systemd/system` exists, `systemctl` available)

Recommended:

- `wpctl` and PipeWire/WirePlumber (for better audio sink handling). The script will work without these, but some UX features will be skipped.
- `update-grub` or `grub-mkconfig` if you want automatic GRUB updates.
- One of `update-initramfs`, `mkinitcpio` or `dracut` to rebuild initramfs.

### Operating system / bootloader

- Script is designed for **Linux distributions using systemd**.
- Bootloader support:
  - **GRUB** – automatically edits `/etc/default/grub` in place and regenerates `grub.cfg`.
  - **systemd‑boot / rEFInd / others** – the script prints **manual kernel parameter instructions** instead of editing files.

---

## Installation

You can keep `vfio.sh` anywhere (e.g. inside this repository, `/root`, or a custom scripts directory). It is self‑contained and does not require installation beyond being executable.

Copy the script somewhere convenient, mark it executable and run it:

```bash path=null start=null
cd /path/to/passtrouhg
chmod +x vfio.sh
sudo ./vfio.sh
```

On first run it will:

1. Ensure required commands are available.
2. Ensure it is running as root and under systemd.
3. Run a **preflight check** for existing VFIO/passthrough configuration.
4. Launch the **interactive menu** — pick **Full configure** for the guided wizard (select GPUs + audio + binding mode), or any other action.

Use `sudo` so that the script can write to `/etc`, `/usr/local`, systemd directories, GRUB configs, and run kernel tools.

> **Tip:** run `sudo ./vfio.sh --install-self` once to install the `vfio` command on PATH (`/usr/local/bin/vfio`) with auto-loading shell completions. After that, bare `sudo vfio` (no args) launches the interactive menu — type `vfio --<TAB>` to see all flags.

---

## Command‑line modes

The script supports several modes controlled by flags. By default, with **no flag** it launches the **interactive menu** (`--menu`) — pick an action (full configure, switch binding, live-attach, verify, reset, install/uninstall `vfio`, …). The full guided wizard is menu option 0 (Full configure); or run any `--install-*` flag below to do one thing directly.

```text
./vfio.sh [--debug] [--dry-run] [--boot-vga-policy auto|strict] [--graphics-protocol auto|x11|wayland] [--graphics-daemon-interval seconds] [--no-graphics-daemon] [--binding-mode early|dynamic] [--amd-disable-idle-d3] [--no-amd-disable-idle-d3] [--amd-pcie-port-pm-off] [--no-amd-pcie-port-pm-off] [--verify] [--detect] [--sync-bls-only] [--debug-cmdline-tokens] [--entry pattern] [--verify-bls-sync] [--verify-bls-nosnapper] [--create-fallback-entry] [--print-effective-config] [--json] [--self-test] [--health-check] [--health-check-previous] [--health-check-all] [--usb-health-check] [--reset] [--reset-usb-mitigation] [--disable-bootlog] [--boot-remove] [--remove-bootlog] [--install-bootlog] [--install-graphics-daemon] [--install-dynamic-binding] [--install-early-binding] [--install-live-attach] [--live-attach-on] [--live-attach-off] [--live-attach-toggle] [--live-attach-status] [--install-virtio-win-guest-agent] [--menu] [--install-self] [--uninstall-self] [--install-usb-bt-mitigation] [--usb-mitigation-status] [--doctor] [--print-fish-completion] [--print-bash-completion] [--print-zsh-completion]
```

`--doctor` (R54) is a **one-shot read-only health report**: revision + the structural self-test + the full `--verify` report + live-attach status + USB mitigation status + the kernel/log VFIO health audit, with a final **OK / ATTENTION** verdict. No root required (root-only paths degrade to INFO). Exit code 1 means a key check needs attention — the same one-command sanity pass the maintenance rounds use. Also reachable as menu option 11 (R55) and machine-readable via `--doctor --json` (revision + per-check PASS/FAIL + result; validated JSON).

### Interactive installer menu

`--menu` launches an interactive TUI menu (whiptail or dialog when available — auto-installed cross-distro if missing, R58; plain-text numbered fallback under `--no-tui` or when neither is installed) so you can pick what to do without running the whole wizard or remembering individual flags. It **loops back after each action**, so you can do several things in one root session. Requires root (most actions write to `/etc`); the read-only actions (verify / detect) run inside the menu. Running `vfio` (or `./vfio.sh`) with **no arguments** also launches this menu — it is the default.

Menu options (0-indexed, as shown in the TUI):

0. **Full configure** — the guided wizard (pick GPUs, audio, binding mode). Applies VM customization (hypervisor hide, vBIOS, perf, Looking Glass) in BOTH binding modes (R48c).
1. **Full configure (recommended defaults)** — auto-answers every wizard prompt after the GPU pick (R39 `--recommended`).
2. **Modify VM** — opens a sub-menu hub (R48k) with three categories:
   - **Apply to VM** — every install action: hypervisor hide + stealth/perf, ultimate-perf, Looking Glass host setup, looking-glass-client compile, virtio-win guest-agent ISO, live-attach + toggle. Most work in BOTH binding modes; live-attach needs dynamic.
   - **Revert changes on VM** — every revert/remove action: revert stealth/perf, revert ultimate-perf, remove Looking Glass, remove looking-glass-client, remove live-attach.
   - **Show VFIO status** — the per-VM checklist + ReBAR (also reachable from the top-level menu).
   - When there is no `$CONF_FILE` yet, picking any Apply action offers to **detect your guest-GPU VM from libvirt** and write a minimal config from it, so you can tune in early binding without running the full wizard first (R48k).
3. **Switch to dynamic binding** — RX 9070 / RDNA4 recommended.
4. **Switch to early binding** — boot-time, classic.
5. **Verify setup** — read-only check.
6. **Detect / health check** — read-only report.
7. **Reset everything** — full cleanup (removes all VFIO config; confirmation phrase required). Runs the **exact code path of `sudo vfio --reset --full`** (R49): the `RESET VFIO` phrase is confirmed exactly once (like the command — the old double phrase prompt is gone), the reset runs in a guarded subshell so cancelling or failing returns to the menu instead of quitting the TUI, and an OK/WARN verdict popup shows the result. Also removes the self-installed `vfio` CLI + completions (repo copy untouched).
8. **Install vfio** to /usr/local/bin (+ shell completions).
9. **Uninstall the self-installed vfio** (+ completions).
10. **Show VFIO status** — re-opens the per-VM tuning checklist + ReBAR status panel on demand (R48e).
11. **Doctor** — one-shot read-only health report: self-test + verify + live-attach/USB status + kernel/log audit, with an OK/ATTENTION verdict popup (R55; same as `vfio --doctor`).
12. **Exit menu**.

The Modify VM hub header shows a **GPU hook checkmark**: `GPU hook: ✔ enabled (libvirt qemu hook installed)` / `✖ not installed (early binding, or hook missing)` so you see at a glance whether the dynamic-binding hook is in place (R48k).

#### Interactive menu status panel (R48b–R48h)

On menu entry (and after any action that changes VM state), a **VFIO status** panel shows a full per-VM checklist of every customization the script can apply, plus the ReBAR caveat — so you see what is applied (✔) vs not (✖) before picking an action:

```text path=null start=null
win11:  hypervisor-hide ✔  stealth-tune ✔  ultimate-perf ✖  looking-glass ✔ (shmem 64MB + ReBAR, video=none, compiled ✔)
       vBIOS ✔  live-attach ✔  hugepages ✖  virtio-win ✔  disks-virtio ✖  hooked-gpu ✔  net-virtio ✖

ReBAR: OK (amdgpu.rebar=0 active; AMD black-screen fix in place).
```

**Daily doctor timer (R56).** `sudo vfio --install-doctor-timer` installs a standalone monitor + systemd service + a daily `Persistent` timer that runs `vfio --doctor --json` once a day, appends one line to `/var/log/vfio-doctor.log` (bounded to the last 500 lines), and sends a **critical desktop notification** when the verdict is ATTENTION or the check itself fails — so drift like a missing libvirt hook entry is caught within a day instead of at VM-start time. Removed by `--remove-doctor-timer` or `--reset`. Optional fish shortcut: `abbr --add vfdoc 'sudo vfio --doctor'`.

The **11 features** detected from the live VM XML (`virsh dumpxml`, read-only, no root): **hypervisor-hide** (the core — `vendor_id=GENUINE00000` + `kvm=off,hypervisor=off`; removes the red/green stripes so the AMD Windows driver installs), **stealth-tune** (the cosmetic extension — SMBIOS type-1 spoofing + e1000e NIC + randomized disk serials + memballoon/clock/timer tweaks + QEMU `-cpu`/`-smbios` args; detected separately via `type=1,manufacturer=` so a hide-only VM shows tune ✖ — R48f), **ultimate-perf** (`cache=none` + `io=native` + `<cputune>`), **looking-glass** (a `<shmem name='looking-glass'>` ivshmem-plain + its real size/ReBAR/video=none detail + a host-level **`compiled ✔/✖`** marker showing whether `looking-glass-client` is built — R48g/R48h), **vBIOS** (`<rom file>`), **live-attach** (enrolled in `/var/lib/vfio-dynamic/live-attach-vms`), **hugepages** (`<memoryBacking><hugepages>`), **virtio-win** (cdrom sourcing the virtio-win ISO), **disks-virtio** (no unconverted SATA hard disks), **hooked-gpu** (host-level — ✔ = the libvirt qemu hook is installed; ✖ = not installed / early binding — R48k).

The **net-virtio** marker (R56 — the 11th checklist item on line 2): ✔ only when EVERY `<interface>` in the VM XML uses `model type='virtio'` (no emulated e1000/e1000e/rtl8139/pcnet left), so you see at a glance whether the ultimate-perf virtio-net conversion (R50) is applied; ✖ means an emulated NIC (the stealth e1000e default) is still present. The root-only `/etc/libvirt/hooks` existence check behind hooked-gpu also degrades gracefully for non-root callers (R56 — the `path_exists_maybe_root` fallback).

The Looking Glass detail is anchored to the `<shmem name='looking-glass'>` device **specifically** (R48g) — a VM with a *different* ivshmem device no longer false-positives as Looking Glass, and the reported size is the real LG size (was: any `ivshmem-plain` matched, size grabbed from any `<size>` element). The `compiled ✔/✖` marker (R48h) tells you at a glance whether the VM-side `<shmem>` is actually usable — without the `looking-glass-client` binary the framebuffer is exposed but nothing reads it (black window / "cannot find shared memory"). It uses the same ELF check (`_lg_binary_valid`) as the install and the smart disclaimer, so all three always agree.

The panel auto-shows once on menu entry and re-shows only when VM state changes (e.g. after **Apply hypervisor hide** the ✖ flips to ✔). To bring it back on demand at any time, pick **option 10 (Show VFIO status)**, or **Modify VM → Show VFIO status** (R48k). The ReBAR line is vendor-aware: AMD + `amdgpu.rebar=0` missing → AT RISK warning (amdgpu auto-resizes BAR0 → Windows black screen) + the `--amd-rebar` fix; NVIDIA/Intel → OK (handle a resized BAR cleanly). All whiptail dialogs are now dynamically sized to the content (R48e), so the long checklist line no longer truncates.

**Smart Looking-Glass disclaimer (R48g/R48h).** When you set up Looking Glass (`--install-looking-glass` / **Modify VM → Apply to VM → Set up Looking Glass**, or the wizard/install-flow prompt), the script checks whether `looking-glass-client` is compiled: if it is, it prints one brief green `✔ already compiled` line and moves on (no noise on re-runs); if it is NOT, it pops a prominent `PREREQUISITE` banner explaining the `<shmem>` only exposes the framebuffer — the *client* reads it — and names the exact command to compile it (`sudo vfio --install-looking-glass-client` / **Modify VM → Apply to VM → Install (compile) looking-glass-client binary**). A matching one-line heads-up also fires before the wizard/install-flow "Set up Looking Glass?" decision prompt (silent when the client is already built), so you can compile first instead of setting up a useless shmem.

**Looking Glass client — packaged OR compiled (R68).** The client is resolved across BOTH locations: a distro/OBS **package** (e.g. the openSUSE `looking-glass-client` rpm via `opi`, installed at `/usr/bin/looking-glass-client`) is a fully first-class client — the checklist shows `compiled ✔`, the disclaimers go silent, and `--install-looking-glass-client` skips the compile when ANY valid client exists (a self-compiled `/usr/local/bin` binary always takes precedence).
**Looking Glass client compile — self-healing, cross-distro, live progress (R48j).** `--install-looking-glass-client` first tries the distro package (dnf COPR / AUR); if that is unavailable, it falls back to compiling from source. The fallback now detects all six package managers (dnf / pacman / apt / zypper / xbps-install / emerge) and installs the official Looking Glass wiki build-dependency list for each **before** the clone + cmake + make, so the build no longer dies on a missing header. The compile shows **live progress** (git's clone %, cmake configure, make compiling each file — teed to the terminal AND `/tmp/looking-glass-client-build.log`) with `Step 1/4` … `Step 4/4` indicators, instead of going silent for minutes. It is also **self-healing**: if cmake configure fails on a missing pkg-config module (e.g. `fuse3>=3.10`), it parses the error, auto-installs the matching distro package, and retries (up to 3 attempts) — so a missing dependency no longer aborts the build. On any failure the real error tail + the log path are printed.

```fish path=null start=null
sudo ./vfio.sh --menu
```

Each option dispatches to the **same installer function** the corresponding `--install-*` flag uses, with the same root / systemd / writable-root / libvirt / `$CONF_FILE` guards — so a menu action is equivalent to running that flag. The status header (config present + binding mode) refreshes on every loop, so it reflects changes after a reset or a binding-mode switch. The VFIO status panel (above) also refreshes after each action. ESC / Cancel exits the menu (same as the Exit option). A declined or failed action no longer quits the TUI either (R49): the reset, verify and health-check actions run in guarded subshells, so cancelling the `RESET VFIO` phrase, a failed verify, or a WARN/BAD health status (informational) returns to the menu with a verdict popup instead of aborting the whole session. R51 extends this to **every action**: Full configure (both variants), Modify VM, and the binding-mode switches also run in guarded subshells, so a wizard/sub-menu Esc, a declined switch prompt, or a preflight abort returns to the menu with a verdict popup — only Esc at the TOP-level action menu exits. R51 also fixed: the "recommended defaults" wizard used to leave recommended auto-answering ON for the rest of the menu session (silently auto-answering later prompts), and `--reset --dry-run` now reports that nothing was removed instead of "Reset complete".

### Self-install

`--install-self` copies this script to `/usr/local/bin/vfio` (so it is on PATH as `vfio` for both root and users; the generated boot-time helpers stay in `/usr/local/sbin`) and drops the fish/bash/zsh completions into their vendor auto-load directories (`/usr/share/fish/vendor_completions.d`, `/usr/share/bash-completion/completions`, `/usr/share/zsh/site-functions`) so they load with **no `source` step**. Idempotent — re-run anytime to update the installed copy + completions to the latest version. Requires root. The repo copy is never touched.

`--uninstall-self` removes the installed `/usr/local/bin/vfio` + the 3 completion files (our names only). Idempotent. It does **not** remove the VFIO config (use `--reset` for that) or your repo copy. `--reset` prints a hint pointing at `--uninstall-self` but does not auto-remove the self-installed script (reset stays scoped to VFIO config).

```fish path=null start=null
sudo ./vfio.sh --install-self      # installs the `vfio` command + auto-load completions
sudo ./vfio.sh --uninstall-self    # remove the self-installed copy + completions
```

#### Config pickup (restore the same config from a leftover backup)

When you start the install wizard (or pick **Full configure** in `--menu`) and the live `$CONF_FILE` is **missing** but a prior run left a `/etc/vfio-gpu-passthrough.conf.bak.<ts>` backup on disk (e.g. after `--reset` removed the live conf, or you cloned this repo onto a host that already had VFIO configured), the wizard now detects the newest backup and offers to **pick up the same config** instead of re-running the whole GPU picker:

- it prints a one-line summary (guest GPU BDF, host GPU BDF, binding mode, backup timestamp);
- prompts (default **Y**) to restore it;
- on Yes, copies the backup to `$CONF_FILE` and re-applies the binding (`--install-dynamic-binding` if `VFIO_BINDING_MODE=dynamic`, else `--install-early-binding`) so the bind script / hook / cmdline match the restored config;
- then exits — the wizard is skipped because the config is already re-applied. Verify with `sudo vfio.sh --verify`.

This wires into the existing preflight gate, so it covers both the default wizard and `--menu` → Full configure. On No, it continues to the guided wizard as before.

### Common flags

- `--debug`
  - Enables verbose logging and `set -x` tracing.
  - Helpful if you want to see exactly what commands are executed.

- `--dry-run`
  - Prevents any persistent changes (no files written, no systemctl enable, etc.).
  - Most commands are only printed/logged.
  - Automatically implied by `--verify`, `--detect`, `--print-effective-config`, and `--self-test`.

- `--boot-vga-policy auto|strict`
  - Install-mode override for the generated Boot-VGA host-assisted policy in `/etc/vfio-gpu-passthrough.conf`.
  - `auto`: dynamic host-assisted topology checks (recommended/default).
  - `strict`: requires explicit `VFIO_ALLOW_BOOT_VGA_IF_HOST_GPU=1` to allow host-assisted Boot-VGA binding.

- `--amd-disable-idle-d3` / `--no-amd-disable-idle-d3`
  - Install-mode override for the `vfio-pci.disable_idle_d3=1` kernel parameter (AMD guest GPUs only). Force-add or skip without prompting.
  - Keeps the vfio-pci-bound GPU out of D3hot idle to avoid D3 entry/exit reset races.
- `--amd-pcie-port-pm-off` / `--no-amd-pcie-port-pm-off`
  - Install-mode override for the `pcie_port_pm=off` kernel parameter (AMD guest GPUs only). Force-add or skip without prompting.
  - Disables PCIe port power management to prevent link drops on the guest GPU path.

- `--json`
  - Valid with `--detect` to output machine-readable JSON only.
  - Also valid with `--debug-cmdline-tokens` to emit machine-readable trace output (`mode`, `entry_filter`, `exit_code`, `lines`).
  - Also valid with `--live-attach-status` to emit a JSON object (`installed` + `mode` + `vms[]`) instead of the `KEY=value` lines, for other tooling/scripts.
  - In detect JSON mode, remediation prompts are skipped to keep output non-interactive and parser-safe.

### Operational modes

- `--health-check`
  - Audits the **currently running kernel and boot** for VFIO-friendliness.
  - Checks:
    - Kernel version (flags 6.13+ as high-risk for known VFIO/simpledrm regressions).
    - IOMMU groups and `vfio-pci` module availability.
    - Optional framebuffer locks (simpledrm/sysfb/efifb/vesafb) via `/proc/iomem`.
    - Kernel logs (via `journalctl -k -b` or `dmesg`) for vfio-pci BAR/probe errors.
  - Produces a single summary line and exit code:
    - `HEALTH: PASS` (exit 0) – no obvious VFIO-hostile markers.
    - `HEALTH: WARN` (exit 1) – one or more risk markers but no hard vfio-pci errors.
    - `HEALTH: FAIL` (exit 2) – vfio-pci BAR/probe errors detected in logs.

- `--health-check-previous`
  - Same as `--health-check`, but inspects the **previous boot’s kernel logs** (`journalctl -k -b -1`) when available.
  - Useful when a bad kernel just failed or black-screened and you have since rebooted into a safe kernel.

- `--health-check-all`
  - Runs the VFIO kernel health audit against **all detected GPUs** instead of just the configured guest GPU.
  - For each GPU BDF it prints the same PASS/WARN/FAIL grading as `--health-check`.
  - Exit code reflects the worst result across all GPUs:
    - 0 – all GPUs reported PASS.
    - 1 – at least one GPU reported WARN, none reported FAIL.
    - 2 – at least one GPU reported FAIL (vfio-pci errors in logs for some device).

- `--usb-health-check`
  - Audits **current and previous boot** kernel logs for USB/xHCI instability signals, including host-controller death, timeout markers, repeated USB disconnect storms, and USB enumeration failures.
  - For best coverage, run with sudo: `sudo ./vfio.sh --usb-health-check`.
  - When journal access is restricted, it also falls back to readable log files (`/var/log/kern.log`, `/var/log/kern.log.1`, `/var/log/syslog`, `/var/log/syslog.1`) when present.
  - Prints key matching log lines and a summary grade:
    - `USB HEALTH: PASS` (exit 0)
    - `USB HEALTH: WARN` (exit 1)
    - `USB HEALTH: FAIL` (exit 2)
  - When WARN/FAIL markers are detected, it recommends testing these optional kernel parameters:
    - `usbcore.autosuspend=-1`
    - `pcie_aspm=off`
  - Tradeoff reminder is included: improved stability on affected systems vs higher idle power usage.

- `--verify`
  - Does **not** change anything.
  - Reads `CONF_FILE` (`/etc/vfio-gpu-passthrough.conf`) and checks:
    - Whether the configured guest GPU and guest audio devices are currently bound to `vfio-pci`.
    - Whether the host audio device is *not* bound to `vfio-pci`.
    - Presence and enablement of the systemd service and scripts.
    - Basic IOMMU presence and GRUB/BLS kernel parameters.
  - Prints a PASS/FAIL summary with **colorful status markers** when ANSI colors are enabled:
    - Green `✔ OK` for good checks, red `✖ FAIL` for hard failures, yellow `WARN` for soft issues.
    - A final `✔ RESULT: PASS` or `✖ RESULT: FAIL` line, so you can see at a glance whether the current boot is VFIO‑ready.

- `--detect`
  - Scans your system and prints a rich **VFIO / passthrough detection report** including:
    - Kernel version and current `/proc/cmdline`.
    - Health assessment from `vfio_config_health` (`OK`, `WARN`, or `BAD` plus reasons).
    - Whether the script’s own config/service files exist.
    - Modprobe configuration hints under `/etc/modprobe.d`.
    - Detected initramfs framework(s) and whether VFIO is referenced there.
    - Current GPU & audio bindings from `lspci -nnk`.
    - Libvirt hook directory presence.
  - The report is **color‑aware** when ANSI colors are available:
    - Section headers use cyan, good resources and paths use green, and problems or missing pieces show up as yellow/red.
    - GPU and audio BDFs are highlighted in green so you can quickly spot which device is which.
  - With `--json`, outputs machine-readable JSON with stable tri-state values:
    - `display_manager_health`: `WORKS` / `NOT_WORK` / `NOT_PRESENT`
    - `graphics_stack_xorg`: `WORKS` / `NOT_WORK` / `NOT_PRESENT`
    - `graphics_stack_wayland`: `WORKS` / `NOT_WORK` / `NOT_PRESENT`

- `--debug-cmdline-tokens`
  - Runs `sync_bls_entries_from_kernel_cmdline()` in read-only dry-run tracing mode.
  - Prints baseline candidate and selected source tokens for `root=` / `rootflags=`.
  - Prints per-entry selected `root` / `rootflags` token sources so openSUSE BLS metadata mismatches can be diagnosed without writing any boot-entry files.
  - Optional `--entry 'pattern'` filters tracing to matching Boot Loader Spec entry basenames (glob syntax); pattern must be non-empty and not whitespace-only.
  - Optional `--json` emits machine-readable output with mode metadata, applied entry filter, command exit code, and emitted trace lines.

- `--print-effective-config`
  - Prints a read-only effective Boot-VGA decision report based on persisted config plus current runtime topology.
  - Report fields include:
    - `VFIO_BOOT_VGA_POLICY` (normalized),
    - `VFIO_ALLOW_BOOT_VGA`,
    - `VFIO_ALLOW_BOOT_VGA_IF_HOST_GPU`,
    - guest/host `boot_vga` values,
    - computed host-assisted topology default,
    - effective bind decision (`ALLOW_BIND` / `SKIP_BIND`) and decision reason.
  - This mode does not write files or modify system state.

- `--self-test`
  - Runs a small self test suite:
    - Checks `bash -n` (syntax of the script itself).
    - Checks `awk` behavior used by the PipeWire parsing.
    - Verifies `/dev/tty` access (important for menus under `sudo`).
    - Optionally checks `wpctl` connectivity to PipeWire.
    - Counts discovered GPUs.
    - Includes an Openbox monitor parser smoke test.
  - Intended to catch environment regressions early.

- `--reset`
  - **Destructive clean-up** of everything this script manages.
  - Requires confirmation by typing a phrase (`RESET VFIO`).
  - Performs:
    - Disables and stops `vfio-bind-selected-gpu.service` and, if installed, the VFIO boot-log dumper service.
    - Disables and removes the optional **USB Bluetooth disable** service/rules if they were installed.
    - Removes its systemd unit, bind script, audio script, config, vfio modules‑load entry, optional blacklist, and optional boot-log helper.
    - Optionally removes user systemd audio units under `/home/*`.
    - Optionally removes VFIO/IOMMU and related debug kernel parameters from:
      - `/etc/default/grub` on classic GRUB systems, with:
        - Automatic `grub.cfg` regeneration.
        - A **GRUB syntax check** (`grub2-script-check`/`grub-script-check` when available) and automatic rollback to the backed‑up `/etc/default/grub` if the new config would cause lexer errors at boot.
      - `/etc/kernel/cmdline` on openSUSE/BLS systems, followed by a quiet `sdbootutil add-all-kernels` + `update-all-entries` to sync BLS entries.
    - Rebuilds initramfs to reflect the cleaned‑up configuration.
    - Current behavior note: reset now performs the user-unit and boot-parameter cleanup paths automatically (no extra yes/no confirmation prompt for those sub-steps).
  - On openSUSE/Btrfs systems, prints a reminder that each snapshot has its own `/etc/kernel/cmdline`; after rolling back to an older snapshot you should re-run `--reset` from within that snapshot if you want its VFIO parameters removed as well.

- `--reset-usb-mitigation`
  - USB-only reset path for mitigation artifacts/config.
  - Removes:
    - `/usr/local/sbin/vfio-usb-bluetooth.sh`
    - `/etc/systemd/system/vfio-disable-usb-bluetooth.service`
    - `/etc/udev/rules.d/99-vfio-disable-usb-bluetooth.rules`
    - `/etc/vfio-usb-bluetooth-match.conf`
  - Explicitly includes USB Ethernet EEE-off config reset (`USB_ETHERNET_EEE_OFF` / `USB_ETHERNET_EEE_IDS`) because those keys live in the same match-policy file.
  - Does **not** remove core VFIO GPU passthrough configuration.

- `--disable-bootlog`
  - Helper that disables and removes the optional `vfio-dump-boot-log.service` boot log dumper unit and its helper script.
  - Leaves all VFIO bindings, core config files, and kernel parameters intact.
  - Useful once your setup is stable and you no longer want the boot log dumper to run (existing logs under `~/Desktop/vfio-boot-logs/` are not deleted).

- `--boot-remove`
  - Alias of `--disable-bootlog`.
  - Same behavior, provided as an additive convenience flag name.
- `--remove-bootlog`
  - Alias of `--disable-bootlog`.
  - Same behavior, provided as an additive convenience flag name that mirrors `--install-bootlog`.
- `--install-bootlog`
  - Installs/reinstalls only the optional `vfio-dump-boot-log.service` helper + unit.
  - Useful after snapshot rollbacks where `/etc` systemd state may differ from user-home helper state.
- `--install-graphics-daemon`
  - Installs/reinstalls only the graphics protocol daemon (`vfio-graphics-protocold`) and its systemd unit.
  - Reads persisted daemon/watchdog settings from `/etc/vfio-gpu-passthrough.conf` and keeps activation deferred to next boot (unit is enabled, not started immediately).
  - Useful for rolling out protocol-policy/watchdog updates without rerunning the full installer wizard.

### GPU binding mode (early vs dynamic)

The script supports two strategies for handing the guest GPU to the VM:

- **early binding** (default): forces the guest GPU onto `vfio-pci` at boot via `vfio-pci.ids` + `rd.driver.pre=vfio-pci` + the `vfio-bind-selected-gpu.service` systemd unit. The GPU is **not** usable by the host between reboots. Works with raw qemu too.
- **dynamic binding**: lets `amdgpu` load first, and a generic **libvirt `qemu` hook** switches the guest GPU to `vfio-pci` only when a VM that has it attached is started. The GPU stays usable by the host until VM start (and after VM stop if `VFIO_DYNAMIC_REBIND_HOST=1`, otherwise it stays on `vfio-pci` — the safer default for RX 9070). Requires libvirt-managed VMs.

Dynamic binding is currently the **recommended default for RX 9070 / RDNA4** cards that hit the `Unknown PCI header type 127` reset bug when bound to `vfio-pci` too early. Both modes keep the `vfio-pci.disable_idle_d3=1` and `pcie_port_pm=off` kernel parameters.

The hook has **no hardcoded VM/domain names** — it reads the VM domain XML from stdin, extracts PCI `<hostdev>` addresses, and only binds when the configured guest GPU BDF is actually attached to that VM. The `--bind-now` path sets `d3cold_allowed=0` per-device and verifies the device landed on `vfio-pci`, aborting the VM start cleanly on failure.

Flags:

- `--binding-mode early|dynamic`
  - Install-mode override for the GPU binding strategy (see above). Skips the interactive binding-mode prompt.
- `--install-dynamic-binding`
  - Switches an existing early-binding setup to dynamic binding **without re-running the full wizard**.
  - Sets `VFIO_BINDING_MODE=dynamic` in `/etc/vfio-gpu-passthrough.conf`, installs the libvirt `qemu` hook (`/usr/local/sbin/vfio-libvirt-hook.sh` + `/etc/libvirt/hooks/qemu`), strips `vfio-pci.ids=` and `rd.driver.pre=vfio-pci` from the kernel cmdline (and syncs BLS entries), and warns if no libvirt daemon is detected.
  - Keeps IOMMU and AMD stability params unchanged; the `vfio-bind-selected-gpu.service` unit becomes a no-op at boot in dynamic mode.
  - Recommended for RX 9070 / RDNA4 cards that hit the `Unknown PCI header type 127` reset bug.
- `--install-early-binding`
  - Switches a dynamic-binding setup **back** to early binding.
  - Sets `VFIO_BINDING_MODE=early`, removes the libvirt `qemu` hook (restoring any pre-existing user-managed hook from `.bak` backup), re-adds `vfio-pci.ids=<guest IDs>` and `rd.driver.pre=vfio-pci` to the kernel cmdline (and syncs BLS entries).

`--detect` also offers to switch to dynamic binding when it detects an AMD guest GPU still on `amdgpu` with reset-bug markers in kernel logs and the current mode is `early`.

- `--install-usb-bt-mitigation`
  - Installs only the optional USB Bluetooth mitigation (`vfio-usb-bluetooth` helper + systemd + udev + match-policy config).
  - Also supports optional USB Ethernet EEE-off tuning for selected USB NIC IDs (`ethtool --set-eee <iface> eee off`), controlled by:
    - `USB_ETHERNET_EEE_OFF`
    - `USB_ETHERNET_EEE_IDS`
  - USB Ethernet EEE-off logic is USB-scoped only and does not target motherboard/PCI NIC devices.
  - Picker flow (VM-eligible-first):
    - Selected IDs are detach-eligible for VM usage.
    - Unselected IDs are written to `EXCLUDE_IDS` and kept host-bound.
  - View modes:
    - Bluetooth-only policy can start in a Bluetooth-focused view.
    - You can switch views live by typing `full` or `focus` in the picker.
  - Rerun behavior:
    - Selection is idempotent: unchanged effective `EXCLUDE_IDS` skips config writes.
    - Generated helper/unit/udev files are content-aware and are not rewritten when unchanged.
    - Immediate service re-run is skipped only when both selection and generated content are unchanged.
    - If a non-default policy already exists, reruns ask whether to reconfigure; declining keeps existing config and skips the picker.
  - Safety interlock:
    - If storage-marked entries are not excluded, the picker requires an explicit danger confirmation before continuing.

- `--usb-mitigation-status`
  - Prints a read-only status report for the USB Bluetooth mitigation system.
  - Reads the persistent state file at `/var/lib/vfio-usb-bt-mitigation.state` (written by the generated `vfio-usb-bluetooth.sh` helper on each disable/enable run).
  - Report contents:
    - Total mitigation runs (aggregated across all recorded entries).
    - Per-device run counts and last-run timestamp.
    - Kernel log scan for USB instability markers (resets, timeouts, enumeration errors, disconnect events) using `journalctl -k -b` with `dmesg` fallback.
  - Grading:
    - `OK` when no USB instability markers are detected.
    - `WARN` when markers are found but no hard errors are present.
    - Each section includes explicit `WARN`/`OK` labels so the report is scannable at a glance.
  - Exit code is always `0` for this reporting mode; it is purely informational.
  - This mode is treated as a dry-run: no files are written and no system state is modified.

- `--print-fish-completion`
  - Prints fish completions to stdout without installing files.
  - Example (current session): `source (./vfio.sh --print-fish-completion)`

- `--print-bash-completion`
  - Prints bash completions to stdout without installing files.
  - Example (current session): `source <(./vfio.sh --print-bash-completion)`

- `--print-zsh-completion`
  - Prints zsh completions to stdout without installing files.
  - Example (current session): `source <(./vfio.sh --print-zsh-completion)`

---

## Additional environment-specific behavior

### openSUSE, Btrfs snapshots and Boot Loader Spec (BLS)

On openSUSE systems that use **Btrfs snapshots** and **Boot Loader Spec (BLS)** entries, the script has extra logic to avoid the common pitfalls you ran into while experimenting with VFIO snapshots:

- Detects when the system is "openSUSE-like" via `ID` / `ID_LIKE` from `/etc/os-release`.
- Treats `/etc/kernel/cmdline` as the **single source of truth** for kernel parameters on BLS systems.
- Uses `sdbootutil` (when present) to regenerate BLS entries after changing `/etc/kernel/cmdline`, instead of trying to edit individual `*.conf` files itself.
- Automatically adds **framebuffer-disabling parameters** when needed to avoid boot-VGA framebuffer traps:
  - `video=efifb:off`
  - `video=vesafb:off`
  - `initcall_blacklist=sysfb_init`
- Offers to temporarily force the system to boot into `multi-user.target` (text mode) so that you can debug VFIO issues without the display manager immediately crashing and causing a reboot loop.

The net effect is that the script behaves like a **BLS-aware helper** on openSUSE:

- You keep using the normal distribution tools (`dracut`, `sdbootutil`),
- But the script ensures that VFIO-related parameters (`iommu=pt`, `rd.driver.pre=vfio-pci`, etc.) are consistently present in both `/etc/kernel/cmdline` and the generated entries.

### SELinux / AppArmor and snapshot rollbacks

On systems that support filesystem rollbacks (particularly openSUSE with Btrfs), enabling SELinux or AppArmor on an older root snapshot can cause subtle and confusing failures (services denied writes, desktop entering a spin-and-reboot loop, etc.).

The script does **not** attempt to manage LSM policy, but for safer VFIO testing it offers to:

- Remove `security=selinux` / `security=apparmor` and their `=1` forms from the kernel command line.
- Add `selinux=0 apparmor=0` so that the kernel boots with both disabled while you experiment with passthrough.

This is always presented as an **explicit prompt**; you can decline if you actively rely on SELinux/AppArmor and know how to manage their policies across snapshots.

On reset, the script can also remove these LSM-related parameters again from both classic GRUB cmdlines and `/etc/kernel/cmdline` (on openSUSE/BLS) so that rollbacks don’t permanently lock you into a “VFIO debug” LSM configuration.

### Dracut and early VFIO binding (`rd.driver.pre=vfio-pci`)

On **dracut-based** systems (including openSUSE Tumbleweed and many Fedora/RHEL style installs), the GPU driver may be pulled into the initramfs very early. If the host driver (`amdgpu`, `nvidia`, `i915`) loads before `vfio-pci`, passthrough can fail even if your GRUB/BLS parameters otherwise look correct.

To address this the script:

- Detects whether the `vfio-pci` module actually exists for the running kernel (via `modinfo`).
- When it does, offers to add **`rd.driver.pre=vfio-pci`** to:
  - `/etc/kernel/cmdline` on openSUSE BLS systems, and/or
  - The GRUB kernel command line.
- Treats this as **strongly recommended** on openSUSE + dracut, because it has a direct impact on whether the guest GPU is claimed by VFIO inside the initramfs.

If `vfio-pci` is missing for the current kernel, the script deliberately **does not** add `rd.driver.pre=vfio-pci` (to avoid early-boot modprobe failures).

On openSUSE BLS systems, after changing `/etc/kernel/cmdline` the script automatically runs:

- `sdbootutil add-all-kernels`
- `sdbootutil update-all-entries`

These are invoked quietly (errors are caught and turned into informational notes) so that Boot Loader Spec entries stay in sync with the updated kernel parameters without spamming low-level `sed` errors from `sdbootutil`.

### Boot log dumper for VFIO debugging

The script can install a small helper + systemd service that automatically dumps detailed **boot logs for VFIO-related debugging** to your desktop after each boot:

- A helper script is placed under the invoking user’s home (e.g. `~/.local/bin/vfio-dump-boot-log.sh`).
- A system service (`vfio-dump-boot-log.service`) runs once at boot and writes snapshot-aware logs into:
  - `~/Desktop/vfio-boot-logs/<year>/<month>/<day>/vfio-boot-<kernel>-{current,previous}.log`
- Ownership/perms are normalized to the desktop user after each dump run:
  - even though capture is performed by a root system service, files under `~/Desktop/vfio-boot-logs` are re-owned for the desktop user.
  - this keeps routine log inspection and cleanup (`rm`) user-manageable without requiring `sudo`.
- The log capture is **Btrfs snapshot aware**:
  - It parses the `rootflags=subvol=...` from `/proc/cmdline`.
  - It encodes the snapshot or subvolume name into the path so you can tell which snapshot a log came from.

This makes it much easier to see what happened on a failing VFIO snapshot **without** needing to dig around with `journalctl -b -1` or similar commands.

The boot log dumper is **off by default**:

- The installer explains that this helper is mainly useful while you are actively debugging VFIO failures.
- On a stable setup it can generate many log files over time.
- The prompt default is **No**; you must explicitly opt in if you want per-boot log files on your desktop.
### Graphics protocol watchdog log (Wayland/X11 action trace)

The graphics protocol daemon now writes a persistent action trace under `/home` so protocol decisions remain visible even when root snapshots are rolled back.

- Default path (when desktop user/home is resolved): `~/.local/state/vfio-graphics-protocol/watchdog.log`
- Fallback path (when no desktop user home is resolved): `/home/vfio-graphics-protocol/watchdog.log`

Each line records:

- timestamp (`date -Is`),
- selected mode (`AUTO`, `X11`, `WAYLAND`),
- detected session type,
- applied action (`x11`, `wayland`, `noop`, etc.),
- decision context (`reason`, display-manager `dm`, inferred prelogin protocol),
- host/guest GPU BDF context (`host`, `guest`),
- detected root subvolume (`rootflags=subvol=...`),
- effective retention metadata (`retention_days`, `max_lines`).

Watchdog growth controls:

- Defaults:
  - `VFIO_GRAPHICS_WATCHDOG_RETENTION_DAYS=10`
  - `VFIO_GRAPHICS_WATCHDOG_MAX_LINES=5000`
- The daemon performs best-effort timestamp pruning by retention window and then enforces the hard max-line cap.
- Both knobs can be adjusted in `/etc/vfio-gpu-passthrough.conf` and are surfaced in detect output.

Ownership/perms are normalized back to the desktop user so routine inspection and cleanup stay user-manageable.

### udev isolation rules for the guest GPU

To further reduce the chance that the host desktop environment (GDM, SDDM, etc.) grabs the guest GPU, the script can install **udev rules** that remove the guest GPU (and optionally its HDMI audio functions) from the systemd "master seat":

- Creates `/etc/udev/rules.d/99-vfio-isolation.rules` with rules like:
  - `TAG-="seat" TAG-="master-of-seat"` for the guest GPU BDF.
  - The same for any selected HDMI/DP audio PCI functions.
- Reloads udev rules and triggers them so that the change applies immediately.

The result is that the guest GPU is much less likely to be automatically associated with the host seat, making it easier to keep the card "headless" on the host and dedicated to the VM.

### TUI (whiptail) support vs plain-text mode

The script supports two presentation styles for its wizard:

- A **text-based UI (TUI)** using `whiptail` when available:
  - Yes/no dialogs for confirmations (`prompt_yn`).
  - Scrollable menus for GPU and audio device selection (`select_from_list`).
  - Clear titles on critical prompts like boot options, security modules, and initramfs behavior.
- A robust **plain-text fallback** when `whiptail` is not installed or when `--no-tui` is passed:
  - All prompts are printed to `/dev/tty` or `/dev/stderr` instead of stdout, so scripts that consume stdout remain stable.
  - Menus are rendered as numbered lists; you type the index.
- **Cross-distro backends + automatic install (R58)**:
  - The TUI runs on `whiptail` **or** `dialog` — whichever is installed (whiptail preferred). Both write the dialog result to stderr, so the script's output capture works identically with either backend (verified live against both binaries).
  - `whiptail` is not a package on every distro: on Fedora/RHEL it is provided by **`newt`** (`sudo dnf install newt`); openSUSE Leap and Void ship `dialog` instead.
  - When an **interactive mode** starts (the wizard, `--menu`, `--reset`, the interactive `--install-*`/switch/remove modes) and no backend is installed, the script **auto-installs the distro package with no prompts**, trying the right package names in order per package manager (apt: `whiptail` → `dialog`, with an `apt-get update` retry for empty package lists; dnf/yum: `newt` → `dialog`; zypper: `newt` → `dialog`; pacman: `whiptail` → `libnewt` → `dialog`; apk: `newt` → `dialog`; xbps: `dialog` → `newt`). The install runs as root only — a non-root run is first re-exec'd under `sudo` (the script's normal `require_root` flow), so there is never a double password prompt.
  - If the install **fails** (offline, repo error, package unavailable, no package manager, or no sudo), the script prints the exact manual command for your distro and **continues in plain-text mode** — every prompt still works. Read-only modes (`--verify`, `--detect`, `--doctor`, `--self-test`, completions, status reports) never install anything.
  - `--no-tui` forces plain-text AND skips the auto-install attempt. `--self-test` reports the active backend. `--uninstall-self` documents that the (shared, system-owned) TUI package is deliberately left in place, with the manual removal command per package manager.

You can force plain-text mode even when `whiptail` is present by using:

```bash path=null start=null
./vfio.sh --no-tui
```

This is useful when running over SSH or inside environments where TUI dialogs are undesirable.

In both TUI and plain-text modes the script clearly highlights **dangerous operations** (like uninstalling the default kernel on openSUSE) with bold/red warnings when ANSI colors are enabled, and with explicit "DANGER" text when colors are not available.

### Long-term kernel recommendation for some AMD setups

On some AMD Navi setups (for example, GPUs with PCI IDs similar to `1002:73bf`), very recent default kernels have been observed to let `amdgpu` claim the guest GPU even when:

- `vfio-pci.ids=vvvv:dddd` is present on the kernel command line, **and**
- `rd.driver.pre=vfio-pci` is used on dracut-based systems.

In contrast, the **distribution long-term kernel** (for example the `kernel-longterm` package on openSUSE) often has a more conservative driver stack and may reliably allow `vfio-pci` to own the card at boot.

The script encapsulates this as an **optional helper**, not a forced behavior:

- It checks whether:
  - The system is openSUSE-like.
  - The guest GPU vendor is AMD (`1002`).
  - The guest GPU is **not** currently bound to `vfio-pci`.
  - The `kernel-longterm` package is not yet installed.
- If all of those are true, it prints a detailed explanation and offers to run:
  - `zypper --non-interactive in kernel-longterm`
- If the guest GPU is currently on `amdgpu`, the default answer is **YES**, and the prompt explains why installing the long-term kernel is recommended.
- If the GPU is on some other driver (or unbound), the default is **NO**, and the script simply points out the command to use later if you run into binding problems.

Importantly:

- The script **does not remove** your existing kernel by default.
- After installation, you can choose either the default kernel or the long-term kernel from your boot menu.
- All other VFIO logic (IOMMU params, initramfs updates, binding service) works the same; the long-term kernel is just another, often more stable, option.

### Advanced (openSUSE only): removing the default kernel when kernel-longterm is installed

For power users on openSUSE who are confident they only want to run the distribution’s **long-term kernel**, the script offers an **advanced, opt-in** step:

- This prompt only appears if:
  - The system is detected as openSUSE-like, and
  - The `kernel-longterm` package is installed.
- You are shown a **red DANGER warning** (when ANSI colors are enabled) explaining that:
  - Removing the default kernel means you will **no longer have a fallback kernel** if `kernel-longterm` ever fails to boot.
- The prompt is:
  - "Uninstall the default kernel package (e.g. kernel-default) and keep only kernel-longterm?"
  - **Default answer:** `No` (strongly recommended for most users).
- If you explicitly answer **Yes**, the script will:
  - Attempt to remove the common default kernel packages via:
    - `zypper --non-interactive rm kernel-default kernel-default-base kernel-default-extra`
  - Then refresh Boot Loader Spec entries using `sdbootutil add-all-kernels` and `sdbootutil update-all-entries` so that boot entries match the new kernel set.

If any of the packages are not installed, `zypper` simply ignores them. If the removal fails, the script prints a note and leaves package management up to you.

---

## Interactive wizard (default mode)

The default mode (`./vfio.sh` with no arguments) walks you through a **stateful wizard**. It always:

1. Assesses existing VFIO‑related state.
2. Guides you through GPU + audio selection.
3. Writes configuration and helper scripts.
4. Optionally edits kernel parameters and initramfs.
5. Emits a rollback script.

Below is a step‑by‑step view corresponding closely to the internal functions.

When run without `--verify`, `--detect`, `--self-test` or `--reset`, the script enters an interactive **four‑step wizard** after the preflight checks.

### Step 0 – Preflight existing config gate

Before the main wizard, the script looks for any **existing VFIO / passthrough state**:

- `CONF_FILE`, `SYSTEMD_UNIT`, `MODULES_LOAD`, `BLACKLIST_FILE` exist.
- GRUB cmdline contains `amd_iommu=on`, `intel_iommu=on`, `iommu=pt`, or `pcie_acs_override=downstream,multifunction`.
- `lspci -nnk` shows any device **currently using `vfio-pci`**.

If anything is detected, it:

1. Prints a detection report.
2. Evaluates `vfio_config_health`:
   - `OK` – configuration looks consistent.
   - `WARN` – some oddities or left‑overs.
   - `BAD` – clearly broken or dangerous combinations (missing config, conflicting BDFs, host audio on VFIO, etc.).
3. Offers to run `--reset` **first**, especially if status is `BAD`.
4. If you choose not to reset, it requires an explicit phrase confirmation when status is `BAD`.

This prevents stacking multiple half‑working VFIO setups on top of each other.

### Step 1 – Select guest and host GPUs

The script discovers all VGA / 3D / Display controllers via `lspci -Dnn` and for each GPU collects:

- BDF (`0000:BB:DD.F`)
- Full textual description
- Vendor/device IDs (`vvvv:dddd`)
- PCI slot (e.g. `0000:06:00`)
- Associated **audio functions in the same slot**, if any

You are presented with a menu that shows for each GPU:

- GPU BDF and slot
- Shortened, readable model name
- Vendor (colorized per vendor if ANSI colors are enabled)
- Audio BDFs detected in the same slot

You then:

1. Pick the **guest GPU** – this is the card that will be bound to `vfio-pci`.
2. Pick the **host GPU** – the card that stays on a normal graphics driver.
   - If only two GPUs are found, the non‑guest card becomes the host GPU automatically.

The script enforces:

- Host GPU and guest GPU **must be different**.
- All chosen BDFs must exist in `/sys/bus/pci/devices`.

### Step 2 – Optional guest HDMI/DP audio passthrough

For the chosen guest GPU, any audio functions in the **same PCI slot** are treated as candidate **HDMI/DP audio devices**.

The wizard also checks whether **Resizable BAR (ReBAR)** appears enabled for the selected guest GPU (via `lspci -vv`):

- This is reported as **informational**, not as an error.
- For GPU passthrough, the critical BIOS setting is usually **Above 4G Decoding / 64-bit BAR support** being enabled so that large PCI BARs can be mapped into the guest.
- ReBAR on top of that is **optional/experimental**: some hardware/firmware combos require it **enabled**, others are only stable with it **disabled**.
- The script makes you acknowledge that ReBAR is a hardware/firmware-specific factor you may need to experiment with if you hit black screens or missing OVMF logos (while keeping Above 4G Decoding enabled).

You are shown which audio PCI functions are tied to the guest GPU and asked:

- Whether to also passthrough those audio functions.

If you say **yes**, their BDFs are added to `GUEST_AUDIO_BDFS_CSV`. If not, the guest will only get the GPU PCI function.

Before proceeding, there are two important safety checks:

1. **GPU in use preflight** – if the guest GPU is currently a DRM card (e.g. powering your desktop) and that device node appears to be opened by a process, the script warns that binding it can crash your desktop and requires you to type a confirmation phrase (`I UNDERSTAND`).
2. **IOMMU group gate** – the script inspects the IOMMU group of the guest GPU and lists all members. If there are devices in the same group **other than** the guest GPU and the selected guest audio devices, you are warned that passthrough may be unsafe unless you passthrough all of them or rely on ACS separation. Again, you must type a confirmation phrase to proceed.

### Step 3 – Select host audio device

This is crucial for keeping your host desktop audio working reliably.

The script discovers all PCI audio devices via `lspci` and displays for each:

- BDF and PCI slot
- Short audio type (HDMI/DP, HD Audio, generic Audio)
- Vendor & device IDs
- Shortened lspci description
- A **[RECOMMENDED for host GPU]** tag if the audio device shares the same slot as the host GPU

You pick the PCI audio device that should be your primary **host audio** device.

Safeguards:

- Host audio BDF must not equal the guest GPU BDF.
- If the host audio is not in the same slot as the host GPU, the script warns you; this is often a sign of misconfiguration and might indicate you chose the wrong audio device.

### Step 4 – Optional PipeWire default sink selection

If `wpctl` is available, the script can store a stable **PipeWire node name** for your host’s default audio sink.

- It tries to detect PipeWire sinks whose PCI tags match the selected host audio BDF.
- It shows these as **recommended** sinks.
- It then shows all other sinks.
- You pick which sink should be the **default audio output** after login.

The chosen sink’s `node.name` is stored in `HOST_AUDIO_NODE_NAME` inside `CONF_FILE`. The optional user‑systemd service uses this to force the default sink on each login.

---

## Applying changes

Internally, the installer is structured as a clear **"plan then apply"** sequence:

1. Discover devices and validate assumptions.
2. Let the user choose host vs guest roles.
3. Confirm the selections and explain consequences.
4. **Only then** touch `/etc`, systemd units, GRUB, or initramfs.

After your guest/host GPU and audio choices are made, the script prints a summary:

- Host GPU BDF
- Guest GPU BDF and vendor
- Host audio PCI BDF (first entry in CSV)
- Guest audio PCI BDFs
- Host default sink node name (if set)

You must explicitly confirm before anything is written.

When you confirm, the following actions are performed:

1. **Sanity checks**
   - Re‑validate that all BDFs still exist.
   - Ensure no guest audio BDF equals the host audio BDF.

3. **Write configuration**
   - `/etc/vfio-gpu-passthrough.conf` is written with:
     - `HOST_GPU_BDF` – PCI BDF of the GPU that will stay on the host.
     - `HOST_AUDIO_BDFS_CSV` – comma‑separated PCI BDFs for host‑side audio (usually one).
     - `HOST_AUDIO_NODE_NAME` – optional PipeWire `node.name` corresponding to the host output sink.
     - `GUEST_GPU_BDF` – PCI BDF of the GPU to passthrough.
     - `GUEST_AUDIO_BDFS_CSV` – comma‑separated PCI BDFs for HDMI/DP audio functions you chose for the guest.
     - `GUEST_GPU_VENDOR_ID` – raw vendor ID (e.g. `1002` for AMD, `10de` for NVIDIA, `8086` for Intel), used for vendor‑specific logic (blacklist suggestions, softdeps, AMD reset hints).

4. **Install VFIO modules‑load and (optionally) Dracut config**
   - `/etc/modules-load.d/vfio.conf` ensures core VFIO modules are requested at early boot:
     - `vfio`
     - `vfio_pci`
     - `vfio_iommu_type1`
     - `vfio_virqfd`
   - If `/etc/dracut.conf.d` exists, the script also writes `/etc/dracut.conf.d/10-vfio.conf`:
     - Adds `force_drivers+=" vfio vfio_pci vfio_iommu_type1 vfio_virqfd "` so Dracut **includes and loads** VFIO early inside the initramfs.
     - This is especially important on Fedora/RHEL/CentOS/SUSE/Arch‑style Dracut setups, where `/etc/modules-load.d` alone is often not enough.

5. **(Optional) Module soft‑dependency for vendor drivers**
   - The script can add an optional **softdep** in `/etc/modprobe.d/vfio-softdep.conf` for the guest GPU vendor:
     - For NVIDIA: `softdep nvidia pre: vfio-pci`
     - For AMD: `softdep amdgpu pre: vfio-pci`
     - For Intel: `softdep i915 pre: vfio-pci`
   - This nudges the kernel to load `vfio-pci` **before** the vendor GPU driver, reducing races where the vendor driver grabs the card before VFIO can.
   - You are prompted before this is done and can skip it if you have a non‑standard driver stack.

3. **Install VFIO modules‑load**
   - `/etc/modules-load.d/vfio.conf` ensures VFIO modules are present early.

6. **Install & enable bind script and systemd unit**
   - `/usr/local/sbin/vfio-bind-selected-gpu.sh` – a focused helper that:
     - Reads `/etc/vfio-gpu-passthrough.conf`.
     - For each configured guest BDF (GPU + optional audio):
       - Unbinds from the current driver (if any).
       - Writes `vfio-pci` into `driver_override`.
       - Binds the device to `vfio-pci`.
     - Ensures host audio devices have `driver_override` cleared so that they stay or return to their regular drivers.
   - `/etc/systemd/system/vfio-bind-selected-gpu.service` – a **oneshot** service that:
     - Runs after `systemd-modules-load.service`.
     - Runs **before** `display-manager.service`, `libvirtd.service`, `virtqemud.service`, and `multi-user.target`.
     - Is `WantedBy=multi-user.target` and left `RemainAfterExit=yes`.

7. **(Optional) GRUB / kernel parameter updates**
   - You are asked whether to enable IOMMU in GRUB.
   - If yes and GRUB is detected:
     - The script finds `GRUB_CMDLINE_LINUX_DEFAULT` or `GRUB_CMDLINE_LINUX` in `/etc/default/grub`.
     - It adds **once**:
       - `intel_iommu=on` or `amd_iommu=on` (based on CPU vendor).
       - `iommu=pt`.
     - It offers to add `pcie_acs_override=downstream,multifunction` (advanced, usually **not** recommended).
     - It regenerates `grub.cfg` using `update-grub` or `grub-mkconfig`.
   - If GRUB is not used, it prints manual instructions for adding the kernel parameters to your bootloader configuration.

8. **(Optional) Driver blacklisting**
   - You are given a vendor‑specific list of candidate modules to blacklist (e.g. `nouveau`, `nvidia*` for NVIDIA; `amdgpu`/`radeon` for AMD; `i915` for Intel).
   - You can pick none or multiple by number; recommended defaults are conservative (e.g. AMD defaults to blacklisting only `radeon`).
   - If you choose some, `/etc/modprobe.d/vfio-optional-blacklist.conf` is written accordingly and you are advised to rebuild the initramfs.

9. **(Optional) Initramfs update**
   - You are asked whether to rebuild initramfs (recommended).
   - If yes, the script tries `update-initramfs`, `mkinitcpio` or `dracut` in that order.

10. **Rollback script**
   - A rollback script `/root/vfio-rollback-<timestamp>.sh` is generated.
   - This script attempts to restore backups or remove managed files and rebuild boot config and initramfs.

11. **(Optional) User audio unit**
   - You are offered to install a per‑user systemd unit that calls `/usr/local/bin/vfio-set-host-audio.sh` after login.
   - This helper uses `HOST_AUDIO_NODE_NAME` (or, as fallback, BDF‑derived PCI tags) to set the default PipeWire sink, or uses PulseAudio `pactl` when available.

12. **Final instructions**
    - Reboot is required for the VFIO bindings and new kernel params to take full effect.
    - After reboot, you should verify with `lspci -nnk` that:
      - Guest GPU and guest audio functions are using `vfio-pci`.
      - Host audio is *not* using `vfio-pci`.
      - Your VM manager can see and passthrough the guest devices.

---

## Verification and troubleshooting

### Verifying configuration: `--verify`

After reboot, you can run:

```bash path=null start=null
sudo ./vfio.sh --verify
```

This will:

- Show which BDFs are configured for guest and host.
- Confirm guest GPU and audio BDFs are bound to `vfio-pci`.
- Confirm host audio BDF is **not** bound to `vfio-pci`.
- Check for presence and state of the bind script and systemd unit.
- Provide hints for IOMMU and GRUB cmdline.
- Run a host VM internet precheck for libvirt/virt-manager NAT (`virbr0`, `net.ipv4.ip_forward`) and print direct remediation steps if forwarding is disabled.

If it prints `RESULT: PASS`, your VFIO binding base is correct; remaining problems will usually live in VM configuration.

### Detecting issues: `--detect`

If something feels off, run:

```bash path=null start=null
sudo ./vfio.sh --detect
```

Use this when you want to audit:

- Whether there are leftover VFIO or blacklist configs from previous experiments.
- How current kernel cmdline and bootloader look.
- Where VFIO shows up in initramfs and modprobe configs.
- What drivers are currently bound to which GPU/audio devices.
- The **Resizable BAR status** of the configured guest GPU (shown as INFO, based on `lspci -vv` output; the script does not force ReBAR on or off and only reports what the kernel advertises). You should ensure **Above 4G Decoding / 64-bit BAR support** is enabled in BIOS for GPU passthrough; ReBAR itself is optional and may need to be toggled depending on your platform.
- A host VM internet precheck for libvirt/virt-manager NAT that explicitly detects `net.ipv4.ip_forward=0` and prints a known-good fix path.

### `ERROR: Missing required command: modprobe` (non-root `vfio` right after `--install-self`)

Fixed in R57. On Debian-family systems `modprobe` lives in `/usr/sbin`, which is not in the default PATH of regular user shells (fish, linuxbrew setups, minimal desktop sessions) — so a bare non-root `vfio` (menu/install modes) aborted at the dependency gate even though modprobe was installed, while `sudo ./vfio.sh --install-self` worked (root's PATH includes the sbin dirs). The script now appends `/usr/local/sbin:/usr/sbin:/sbin` to its own PATH when missing, before any dependency check, so this error no longer occurs. On an older deployed copy, the workarounds are: run `sudo vfio ...`, re-run `sudo ./vfio.sh --install-self` to update the installed CLI to R57+, or add the sbin dirs to your shell's PATH.

### Resetting everything: `--reset`

To undo the script’s changes:

```bash path=null start=null
sudo ./vfio.sh --reset
```

You will be asked to type `RESET VFIO` to confirm. After reset and reboot, your system should behave as though VFIO passthrough had never been configured by this script.

---

## Safety model

The script explicitly treats **safety and recoverability** as first‑class features. Several mechanisms work together to keep your host bootable and debuggable:

The script implements several layers of protection:

- **Atomic writes** via `mktemp` + `install` + rename for all managed files.
- **Backups** for every edited file (notably `/etc/default/grub`, modules‑load, modprobe snippets, systemd units).
- **No new GRUB cmdline key** is created; only the existing `GRUB_CMDLINE_LINUX(_DEFAULT)` is ever modified, and only after a successful backup.
- **Token‑wise addition/removal of kernel params**, avoiding accidental substring corruption.
- **IOMMU group inspection** with an explicit "I UNDERSTAND" gate when groups contain extra devices.
- **GPU‑in‑use detection** that checks both:
  - DRM card usage (via `/dev/dri/card*` and optional `lsof`).
  - Boot VGA framebuffer traps (efifb/simplefb/vesafb via `/proc/iomem`).
- **Optional automatic framebuffer fixes** by queuing `video=...:off` parameters for GRUB.
- **Audio‑in‑use inspection** for HDMI audio: maps the guest GPU’s HDMI audio PCI function to ALSA card(s), then uses `fuser` to detect if `/dev/snd/pcmC*D*` is in active use before binding.
- **Driver sanity** – host audio must not be on `vfio-pci`; guest devices must be.
- **Explicit confirmation phrases** for destructive or high‑risk actions (unsafe groups, in‑use devices, resets).
- **`--dry-run` everywhere** – any operational mode (verify/detect/self‑test/reset) can be run without writing.

Nevertheless, GPU passthrough **always carries risk**. Make sure you have:

- A way to get back into your system if graphical boot fails (SSH, text console, backup kernel entry).
- Backups of important data.

---

## Known limitations

Despite all these protections, **VFIO passthrough remains an advanced configuration**. Some limitations are intentional design choices to keep the script focused and safe.

- Requires **at least two GPUs**; single‑GPU passthrough scenarios are explicitly not supported by this helper.
- Assumes a `systemd` environment.
- Automatic bootloader editing is implemented only for GRUB; other bootloaders must be configured manually.
- `wpctl` and a running PipeWire session are needed at runtime for the best audio experience.
On openSUSE with Btrfs snapshots, remember that **each snapshot has its own `/etc/kernel/cmdline`**:

- When you run `./vfio.sh --reset`, only the **currently booted** snapshot’s kernel parameters are cleaned.
- If you later roll back to an older snapshot, that snapshot may still contain older VFIO/IOMMU parameters.
- After a rollback, you should run:

```bash path=null start=null
sudo ./vfio.sh --reset
```

inside the rolled-back snapshot if you also want its kernel parameters cleaned up.

---

## FAQ

### Can I use this with libvirt/virt‑manager?

Yes. This script only prepares the host bindings. In your VM definition, you still need to add PCI devices corresponding to `GUEST_GPU_BDF` and any `GUEST_AUDIO_BDFS_CSV` entries.

### What if I already have a custom VFIO setup?

Run the script with `--detect` first and read the health report. If it reports `BAD` or if you want to start clean, run `--reset` and reboot before using the wizard.

### Does this script install or manage QEMU/libvirt?

No. It only configures VFIO, GRUB/kernel parameters, systemd unit(s), and (optionally) audio defaults.

### How do I quickly check which driver my GPU is using?

```bash path=null start=null
lspci -nnk -s 0000:01:00.0
```

Check the `Kernel driver in use:` line. If it says `vfio-pci`, the device is owned by VFIO.

---

## Contributing / customizing

The script is written as a single Bash file with clear separation into sections:

- Helpers (logging, prompts, atomic writes, parsing)
- Discovery (GPU/audio / PipeWire sinks)
- Configuration file writers
- GRUB/kernel param helpers
- VFIO bind script & systemd installers
- Audio helpers
- Reset / health / detection logic
- The main interactive wizard

If you adapt it for your environment, consider keeping the same safety properties:

- Always bind by **BDF**, not by plain IDs.
- Always keep a clear separation between **host** and **guest** device sets.
- Always provide a **rollback path**.

---

## License

(Choose and state a license here if you publish this repository publicly.)

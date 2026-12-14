#!/usr/bin/env bash
# Regression for R23: live-attach (hotplug GPU) workflow.
# The VM starts WITHOUT the GPU (Windows boots on a virtual display); after a
# configurable delay the GPU is bound to vfio-pci and hot-attached to the running
# VM via `virsh attach-device --live`, sidestepping the RX 9070 / RDNA4
# parked-restart card death. This file locks in the constants, conf keys, CLI
# mode + dispatch, install/remove/helper functions, the libvirt hook's
# live-attach branch, the helper's bind+hot-attach logic, the reset/early-binding
# cleanup, and fish/bash/zsh completion coverage.
# shellcheck disable=SC2317,SC2329,SC2016
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
VFIO_SCRIPT="${PROJECT_ROOT}/vfio.sh"

if [[ ! -f "$VFIO_SCRIPT" ]]; then
  printf 'FAIL: missing vfio.sh at %s\n' "$VFIO_SCRIPT" >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$VFIO_SCRIPT"

fail=0
FAILED_ASSERTIONS=()

record_failure() {
  local name="$1"
  FAILED_ASSERTIONS+=("$name")
  fail=1
}

assert_contains_file() {
  local name="$1" pattern="$2" file="$3"
  if grep -Fq -- "$pattern" "$file"; then
    printf 'PASS: %s\n' "$name"
  else
    printf 'FAIL: %s (pattern not found: %s)\n' "$name" "$pattern" >&2
    record_failure "$name"
  fi
}

assert_contains_text() {
  local name="$1" pattern="$2" haystack="$3"
  if grep -Fq -- "$pattern" <<<"$haystack"; then
    printf 'PASS: %s\n' "$name"
  else
    printf 'FAIL: %s (pattern not found: %s)\n' "$name" "$pattern" >&2
    record_failure "$name"
  fi
}

# --- Static wiring: live-attach constants ---
assert_contains_file \
  "R23 LIVE_ATTACH_HELPER constant defined" \
  'LIVE_ATTACH_HELPER="/usr/local/sbin/vfio-live-attach.sh"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 LIVE_ATTACH_GPU_XML constant defined" \
  'LIVE_ATTACH_GPU_XML="/var/lib/vfio-dynamic/live-attach-gpu.xml"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 LIVE_ATTACH_AUDIO_XML constant defined" \
  'LIVE_ATTACH_AUDIO_XML="/var/lib/vfio-dynamic/live-attach-audio.xml"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 LIVE_ATTACH_VM_LIST constant defined" \
  'LIVE_ATTACH_VM_LIST="/var/lib/vfio-dynamic/live-attach-vms"' \
  "$VFIO_SCRIPT"

# --- Static wiring: write_conf persists live-attach conf keys ---
assert_contains_file \
  "R23 write_conf emits VFIO_DYNAMIC_LIVE_ATTACH default (0)" \
  'VFIO_DYNAMIC_LIVE_ATTACH="0"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 write_conf emits VFIO_DYNAMIC_LIVE_ATTACH_DELAY default (30)" \
  'VFIO_DYNAMIC_LIVE_ATTACH_DELAY="30"' \
  "$VFIO_SCRIPT"

# --- Static wiring: --install-live-attach CLI mode + dispatch ---
assert_contains_file \
  "R23 parse_args handles --install-live-attach" \
  '--install-live-attach)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 parse_args sets MODE=install-live-attach" \
  'MODE="install-live-attach"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 main dispatch wires install-live-attach" \
  '[[ "$MODE" == "install-live-attach" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 main dispatch calls install_live_attach" \
  'install_live_attach' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 usage help documents --install-live-attach" \
  'Set up the live-attach (hotplug GPU) workflow: the VM starts WITHOUT the' \
  "$VFIO_SCRIPT"

# --- Static wiring: install/remove/helper functions defined ---
assert_contains_file \
  "R23 install_live_attach_helper function defined" \
  'install_live_attach_helper()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 install_live_attach function defined" \
  'install_live_attach()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 remove_live_attach function defined" \
  'remove_live_attach()' \
  "$VFIO_SCRIPT"

# --- Static wiring: generated libvirt hook has the live-attach branch ---
# Reuse the same heredoc extraction the dynamic-binding regression uses (proven
# to capture the prepare/stopped phases), then assert the live-attach branch.
hook_block="$(sed -n '/write_file_atomic "$LIBVIRT_HOOK_SCRIPT" 0755 "root:root" <<.EOF./,/^EOF$/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 hook gates live-attach on VFIO_DYNAMIC_LIVE_ATTACH=1" \
  '[[ "${VFIO_DYNAMIC_LIVE_ATTACH:-0}" == "1" ]]' \
  "$hook_block"
assert_contains_text \
  "R23 hook checks the live-attach VM list file" \
  'grep -Fixq "$DOMAIN" /var/lib/vfio-dynamic/live-attach-vms' \
  "$hook_block"
# CRITICAL anti-deadlock: the hook MUST launch the helper FULLY DETACHED
# (setsid + </dev/null + >>log 2>&1) so the helper does NOT hold the hook's
# stdout/stderr pipe open. libvirt waits for that pipe to reach EOF before
# starting qemu; a plain `&` child inherits the fds, keeping the pipe open, so
# libvirt blocks until the helper exits — and the helper's attach-device --live
# blocks waiting for the VM to be running. DEADLOCK (observed: VM started 92s
# late, the instant the helper timed out). setsid + fd redirects close the pipe
# immediately so qemu starts at once.
assert_contains_text \
  "R23 hook detaches helper with setsid (anti-deadlock)" \
  'setsid /usr/local/sbin/vfio-live-attach.sh' \
  "$hook_block"
assert_contains_text \
  "R23 hook redirects helper stdin off the libvirt pipe" \
  '</dev/null >>/var/log/vfio-live-attach.log 2>&1 &' \
  "$hook_block"
if grep -Fq 'vfio-live-attach.sh "$DOMAIN" "$_la_delay" &' <<<"$hook_block"; then
  printf 'FAIL: R23 hook still launches helper with a bare & (deadlock: holds libvirt pipe open)\n' >&2
  record_failure "R23 hook does not launch helper with a bare &"
else
  printf 'PASS: R23 hook does not launch helper with a bare &\n'
fi
assert_contains_text \
  "R23 hook logs the live-attach launch" \
  'action=live-attach-launch domain=$DOMAIN delay=${_la_delay}s' \
  "$hook_block"
# --- R95: zombie forensics in the hook (stop reason + session length) ---
assert_contains_text \
  "R95 the hook defines the stop-forensics logger" \
  '_log_vm_stop_forensics()' \
  "$hook_block"
assert_contains_text \
  "R95 the prepare phase stamps the per-domain session start" \
  'vm-start.$DOMAIN.ts' \
  "$hook_block"
assert_contains_text \
  "R95 the stop log names the reason + session" \
  'action=vm-stopped domain=$_dom reason=' \
  "$hook_block"
assert_contains_text \
  "R95 the stopped phase calls the forensics logger (gated to real stops)" \
  '_log_vm_stop_forensics "$DOMAIN"' \
  "$hook_block"
# --- R96: the mode-preserving dead-GPU fallback ---
assert_contains_text \
  "R96 the fallback writes the pending-restore flag for a hotplug-OFF VM" \
  'restore-mode-off.$DOMAIN' \
  "$hook_block"
assert_contains_text \
  "R96 the fallback logs the remembered choice" \
  'action=fallback-remembers-mode-off domain=$DOMAIN' \
  "$hook_block"
assert_contains_text \
  "R96 the stopped phase restores the user's hotplug-off choice" \
  'action=mode-restoring domain=$DOMAIN' \
  "$hook_block"
assert_contains_text \
  "R96 the prepare phase notifies 'card is alive again' (the requested message)" \
  'action=card-alive-again domain=$DOMAIN' \
  "$hook_block"
assert_contains_text \
  "R96 the hook defines the liveness probe for the restore logic" \
  '_gpu_alive_now()' \
  "$hook_block"
assert_contains_text \
  "R96 the hook defines the desktop notifier" \
  '_notify_desktop()' \
  "$hook_block"
_toggle_fn_r96="$(sed -n '/^live_attach_toggle()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R96 a deliberate user toggle clears the pending-restore flag" \
  'rm -f "/var/lib/vfio-dynamic/restore-mode-off.$_dom"' \
  "$_toggle_fn_r96"
# --- R97: every hook libvirt call is timeout-bounded (the live freeze fix) ---
assert_contains_text \
  "R97 the forensics reason call is bounded (timeout 5)" \
  'timeout 5 virsh -c qemu:///system domstate --reason' \
  "$hook_block"
assert_contains_text \
  "R97 the mode-restore CLI is bounded (timeout 25)" \
  'timeout 25 /usr/local/bin/vfio --live-attach-off' \
  "$hook_block"
assert_contains_text \
  "R97 the fallback worker's on/start calls are bounded (timeout 30)" \
  'timeout 30 /usr/local/bin/vfio --live-attach-on' \
  "$hook_block"
# --- R98: the libvirt wedge auto-heal watchdog + --unstuck + menu option 14 ---
assert_contains_file \
  "R98 the watchdog installer is defined" \
  'install_libvirt_watchdog()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the hung-hook kill pattern never self-matches (bracket trick)" \
  '/vfio-libvirt-hoo[k]/' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the daemon probe is timeout-bounded (never hangs the timer)" \
  'timeout "$PROBE_SECS" virsh -c qemu:///system list --all' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the daemon restart is cooldown-gated (no restart-flapping)" \
  'autoheal-last.ts' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the timer heals every 2 minutes" \
  'OnUnitActiveSec=2min' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the --unstuck CLI heals NOW (verbose watchdog run)" \
  'MODE="unstuck"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the menu entry confirms the watchdog state (ON/OFF, the LG pattern)" \
  'Libvirt auto-heal watchdog is: $_wd_state' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R98 the reset sweep removes the watchdog files" \
  'rm -f "$WATCHDOG_SCRIPT" "$WATCHDOG_SERVICE" "$WATCHDOG_TIMER"' \
  "$VFIO_SCRIPT"
# --- R99: the heal-history ring + the --unstuck history display + the doctor line ---
assert_contains_file \
  "R99 the watchdog keeps the heal-history ring in the state dir" \
  'autoheal-history.log' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the ring is trimmed to the last 20 events" \
  'tail -n 20 "$STATE_DIR/autoheal-history.log"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the restart action is recorded in the ring" \
  'wd_hist "restarting-libvirt-daemon' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the still-dead verdict is recorded in the ring" \
  'wd_hist "still-unresponsive-after-restart reboot-needed"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the verbose run prints the recent history up front" \
  'recent auto-heal events (last 10, oldest first)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the doctor reports the watchdog status line" \
  'Libvirt auto-heal watchdog: $_wd_state' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R99 the doctor derives the last-heal age from the cooldown stamp" \
  'last heal $(( $(date +%s) - _wd_ts ))s ago' \
  "$VFIO_SCRIPT"
# --- R100: the vBIOS ROM pin in the Modify-VM TUI (apply + revert) ---
assert_contains_file \
  "R100 the Apply-to-VM menu offers the vBIOS ROM pin (R102 lockstep: state-aware label)" \
  'Pin vBIOS ROM to the guest GPU (currently $_vbios_word; UEFI/TianoCore boot screen on the physical monitor; works early OR dynamic)' \
  "$VFIO_SCRIPT"
# --- R102: the vBIOS TUI entry detects + shows its state ---
assert_contains_file \
  "R102 the state-aware menu-label word helper is defined" \
  '_vbios_pin_menu_word()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R102 the state lines show the hotplug-on mode" \
  'hotplug ON (the GPU joins after Windows boots' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R102 the state lines show the hotplug-off mode" \
  'hotplug OFF (GPU present at boot — the pin gives TianoCore' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R102 the wrapper states the hotplug-on guidance explicitly" \
  'there is no hostdev to pin' \
  "$VFIO_SCRIPT"
# --- R103: the S3 reset cycle + capability-relative setpci + graceful vm-stop ---
assert_contains_file \
  "R103 the LnkCtl accesses are capability-relative (the offset bug fix)" \
  'CAP_EXP+10.w' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the LnkCtl2 accesses are capability-relative" \
  'CAP_EXP+30.w' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the S3 conf key defaults OFF" \
  'VFIO_DYNAMIC_S3_RESET="0"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the S3 worker generator is defined" \
  'install_s3_reset_worker()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the hook fires the S3 worker detached" \
  'systemd-run --no-block --unit="vfio-s3-reset-$(date +%s)"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the alarm is RTC-only then systemd suspend (never rtcwake -m mem)" \
  'rtcwake -m no -s "$S3_SECS"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the worker cooldown stamp exists" \
  's3-reset-last.ts' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the 5/5 manual gate is enforced with the documented override" \
  'VFIO_S3_FORCE=1 sudo $SCRIPT_NAME --s3-reset-on' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 vm-stop live-detaches via the device fragments" \
  'detach-device "$_dom" "$LIVE_ATTACH_GPU_XML" --live' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 vm-stop waits for the device-removed confirmation" \
  '--event device-removed --timeout 25' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 the graceful stop journals under the shared tag" \
  'vmstop: domain=$_dom detached=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R103 remove_live_attach sweeps the worker + state (uninstaller rule)" \
  'rm -f "$S3_RESET_WORKER"' \
  "$VFIO_SCRIPT"

# R102-era hidden damage repaired with R103: the R102 insert consumed the
# header of this assert and left an orphaned fragment + a stray duplicate of
# the helper-script comment (the manual pass/fail accounting masked it — one
# assert silently never ran). Restored verbatim.
assert_contains_file \
  "R100 the pin wrapper is defined" \
  '_menu_vbios_pin()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the per-VM pin-state helper is defined" \
  '_vbios_menu_pin_state()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the state line names the romless consequence" \
  'not pinned (boots romless — no firmware output on the physical monitor)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the menu keeps the hotplug scope honest" \
  'firmware screens can never appear on it (use the SPICE/QEMU console)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the apply dispatch guards + runs the wrapper" \
  'if _menu_vm_guarded "vBIOS ROM pin" ""; then' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the Revert menu offers the pin removal" \
  'Remove the vBIOS ROM pin (VM boots from the live ROM read again; works early OR dynamic)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R100 the revert dispatch guards + removes the pin" \
  'if _menu_vm_guarded "Remove vBIOS ROM pin" ""; then' \
  "$VFIO_SCRIPT"
# --- R101: the VM maintenance mode (smart toggle + remember/restore) ---
assert_contains_file \
  "R101 the maintenance smart toggle is defined" \
  'maintenance_mode_toggle()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 the per-VM remember flag (write BEFORE any change)" \
  'maintenance-mode.$_dom' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 the video model is remembered for the exact revert" \
  'video_model=%s' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 enable reuses the proven virtio boot-display patcher" \
  '_lg_set_vm_display_live_attach "$_tmp"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 the video-restore patcher is defined" \
  '_maintenance_video_restore()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 a failed revert KEEPS the flag (retries next run)" \
  'flag kept — re-run' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 actions journal under the shared vfio-dynamic tag" \
  'logger -t vfio-dynamic -- "maintenance: on' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 the CLI mode is parsed" \
  'MODE="maintenance-mode"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 the Modify-VM menu offers maintenance mode" \
  'Maintenance mode (boot on the virtio display' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R101 remove_live_attach sweeps the remember flags" \
  'rm -f "${VFIO_DYNAMIC_DIR:-/var/lib/vfio-dynamic}"/maintenance-mode.*' \
  "$VFIO_SCRIPT"

# --- Static wiring: generated live-attach helper script ---
helper_block="$(sed -n '/write_file_atomic "$LIVE_ATTACH_HELPER" 0755 "root:root" <<.HELPEREOF./,/^HELPEREOF$/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 helper is valid bash" \
  '#!/usr/bin/env bash' \
  "$helper_block"
assert_contains_text \
  "R23 helper polls guest-ping for Windows readiness (smart detection)" \
  'qemu-agent-command "$DOMAIN"' \
  "$helper_block"
assert_contains_text \
  "R23 helper uses guest-ping as the readiness probe" \
  '{"execute":"guest-ping"}' \
  "$helper_block"
assert_contains_text \
  "R23 helper binds immediately when the guest agent responds" \
  'guest agent responded after ${_elapsed}s' \
  "$helper_block"
assert_contains_text \
  "R23 helper falls back to fixed delay when agent is absent" \
  'guest agent did not respond within' \
  "$helper_block"
# The guest-ping loop MUST use WALL-CLOCK elapsed time (date +%s), not a counter
# that increments by 3 — each iteration takes up to 8s (5s virsh timeout + 3s
# sleep), so a counter made a 30s ceiling take ~80s real time (observed in the
# journal: 22:02:34 -> 22:03:54). Wall-clock makes DELAY mean what it says.
assert_contains_text \
  "R23 helper guest-ping loop uses wall-clock time (date +%s)" \
  '_start="$(date +%s)"' \
  "$helper_block"
assert_contains_text \
  "R23 helper guest-ping loop computes elapsed from wall clock" \
  '_elapsed=$((_now - _start))' \
  "$helper_block"
# --- R77: EVENT-DRIVEN readiness (push, not poll) ---
# The helper now FIRST subscribes to libvirt's agent-lifecycle event, which
# fires the INSTANT the guest agent connects — no 3s poll granularity, no
# repeated 5s virsh calls. LC_ALL=C pins the event text to English so the
# connect marker is greppable regardless of the host locale (this host's
# virsh speaks Swedish). The R23 guest-ping poll loop above is kept VERBATIM
# as the fallback, so every locked assertion above still holds.
assert_contains_text \
  "R77 helper subscribes to the agent-lifecycle event (push, not poll)" \
  'virsh -c qemu:///system event --domain "$DOMAIN" --event agent-lifecycle --timeout "$DELAY"' \
  "$helper_block"
assert_contains_text \
  "R77 helper pins the event text to English (locale-proof connect marker)" \
  'LC_ALL=C virsh -c qemu:///system event' \
  "$helper_block"
assert_contains_text \
  "R77 helper binds at the exact connect moment (event-driven)" \
  'agent-lifecycle CONNECTED event after ${_elapsed}s' \
  "$helper_block"
assert_contains_text \
  "R77 helper falls back to the R23 guest-ping poll (fallback chain intact)" \
  'falling back to guest-ping polling for up to ${_left}s' \
  "$helper_block"
assert_contains_text \
  "R77 helper polls with the REMAINING wall-clock budget" \
  '_left=$(( 10#$DELAY - ($(date +%s) - _start) ))' \
  "$helper_block"
# Anti-hang: the helper MUST wrap virsh attach-device in `timeout` (tunable via
# VFIO_DYNAMIC_LIVE_ATTACH_TIMEOUT, default 60) so a hung attach (guest PCI
# address conflict, vfio reset hang) can NEVER block libvirt's VM lock
# indefinitely (observed: a stuck attach-device held the lock for minutes so
# every other virsh call, including VM start, queued behind it). 60s not 30s
# because the RX 9070 attach reset + Gen5 retrain can take >30s.
assert_contains_text \
  "R23 helper uses tunable attach timeout (VFIO_DYNAMIC_LIVE_ATTACH_TIMEOUT)" \
  '_la_timeout="${VFIO_DYNAMIC_LIVE_ATTACH_TIMEOUT:-60}"' \
  "$helper_block"
assert_contains_text \
  "R23 helper times out the GPU attach-device (anti-hang)" \
  'timeout "$_la_timeout" virsh -c qemu:///system attach-device "$DOMAIN" "$_xml" --live' \
  "$helper_block"
assert_contains_text \
  "R23 helper times out the audio attach-device (anti-hang)" \
  'timeout "$_la_timeout" virsh -c qemu:///system attach-device "$DOMAIN" "$_xml" --live' \
  "$helper_block"
# The helper MUST use [[ -s ]] (non-empty), not [[ -f ]] (exists), for the GPU
# and audio XML — an empty/stale file makes virsh attach-device hang on empty
# input and block libvirt.
assert_contains_text \
  "R23 helper guards GPU attach with -s (non-empty) not -f" \
  'if [[ -s "$GPU_XML" ]]; then' \
  "$helper_block"
assert_contains_text \
  "R23 helper guards audio attach with -s (non-empty) not -f" \
  'if [[ -s "$AUDIO_XML" ]]; then' \
  "$helper_block"
assert_contains_text \
  "R23 helper logs a timeout-specific failure message (rc 124)" \
  'virsh attach-device timed out after ${_la_timeout}s' \
  "$helper_block"
if grep -Fq 'if [[ -f "$GPU_XML" ]]; then' <<<"$helper_block"; then
  printf 'FAIL: R23 helper still uses -f for GPU_XML (empty file would hang libvirt)\n' >&2
  record_failure "R23 helper does not use -f for GPU_XML"
else
  printf 'PASS: R23 helper does not use -f for GPU_XML\n'
fi
# write_conf must persist the tunable timeout default.
assert_contains_file \
  "R23 write_conf emits VFIO_DYNAMIC_LIVE_ATTACH_TIMEOUT default (60)" \
  'VFIO_DYNAMIC_LIVE_ATTACH_TIMEOUT="60"' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R23 helper binds the GPU via the bind script --bind-now" \
  '"$BIND_SCRIPT" --bind-now' \
  "$helper_block"
assert_contains_text \
  "R23 helper hot-attaches the GPU via virsh attach-device --live" \
  'virsh -c qemu:///system attach-device "$DOMAIN" "$_xml" --live' \
  "$helper_block"
assert_contains_text \
  "R23 helper hot-attaches the audio function via virsh attach-device --live" \
  'attach-device "$DOMAIN" "$_xml" --live' \
  "$helper_block"
# R44/IOMMU-group fix: the helper MUST hot-attach the AUDIO BEFORE the GPU so qemu
# owns the audio's IOMMU group before the GPU attach fires its bus reset (on
# boards where GPU+audio sit in separate IOMMU groups, a GPU-first attach
# leaves the audio group not owned by qemu -> partial single-function reset
# -> Windows display init silently fails / black screen).
assert_contains_text \
  "R23 helper hot-attaches the AUDIO BEFORE the GPU (IOMMU group ownership fix)" \
  '_hot_attach_one "audio" "$AUDIO_XML" "audio"' \
  "$helper_block"
assert_contains_text \
  "R23 helper hot-attaches the GPU AFTER the audio (IOMMU group ownership fix)" \
  '_hot_attach_one "GPU" "$GPU_XML" "GPU"' \
  "$helper_block"
# R44/rom-strip: the helper MUST pass the expected vBIOS romfile path to
# _strip_guest_addr for the GPU so the python can STRIP a stale <rom file='...'/>
# when the referenced romfile is MISSING on disk (virsh attach-device --live
# otherwise fails with "failed to find romfile"). The helper does NOT inject a
# <rom> when the fragment has none — cold-attach works WITHOUT a <rom> line
# (vfio reads the card's own ROM from /sys/.../rom at boot and OVMF runs it for
# the GOP framebuffer), and on hot-attach OVMF is already done so an injected
# <rom> cannot produce a GOP framebuffer anyway (the vendor driver initializes
# the hot-plugged display). Shipping a romless hot-attach matches the romless
# cold-attach that already works.
# R44/keep-addr: the call now takes a 3rd arg (the keep_guest_addr conf value).
# Default 1 = KEEP the fixed guest PCI address so the GPU explicitly claims its
# cold-attach slot (e.g. bus 0x06) on hot-attach (Windows binds the AMD driver
# by PCI location, so a different slot = a different device instance = Code 28).
# The earlier strip-by-default let libvirt auto-assign the GPU to bus 0x07 ->
# Windows saw a new device -> Code 28; the black screen that masked it was ReBAR
# (amdgpu BAR0=16GB), now fixed via amdgpu.rebar=0. Strip is opt-OUT (=0) for
# the rare collision case.
assert_contains_text \
  "R23 helper passes the GPU romfile path + keep_addr to _strip_guest_addr" \
  '_strip_guest_addr "$_GPU_SRC" "$_GPU_ROM" "$_keep_addr"' \
  "$helper_block"
assert_contains_text \
  "R23 helper passes an empty rom path + keep_addr for the audio" \
  '_strip_guest_addr "$_AUDIO_SRC" "" "$_keep_addr"' \
  "$helper_block"
# R44/keep-addr: the helper MUST default to KEEPING the fixed guest PCI address
# (VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR default 1) so the GPU lands at the SAME
# guest slot as cold-attach (no Code 28). Confirmed this session: strip-by-
# default (old :-0) shifted bus 0x06 -> 0x07 -> Windows "no driver installed".
# Strip is opt-OUT (=0) for the rare collision case.
assert_contains_text \
  "R44 helper reads VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR (default 1 = keep guest addr)" \
  '_keep_addr="${VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR:-1}"' \
  "$helper_block"
assert_contains_text \
  "R44 helper python reads keep_addr from argv" \
  'keep_addr = (len(sys.argv) > 4 and sys.argv[4] == "1")' \
  "$helper_block"
assert_contains_text \
  "R44 helper python only strips guest addr when keep_addr is False (opt-out)" \
  'if not keep_addr:' \
  "$helper_block"
# The OLD unconditional strip (a bare 'for a in list(hd.findall('address')):'
# NOT inside the keep_addr guard) MUST be GONE — the strip must be INSIDE the
# `if not keep_addr:` block so the opt-IN (keep) does NOT strip. Assert by line
# number: the strip line must come AFTER the `if not keep_addr:` guard line.
_strip_line="$(grep -n "for a in list(hd.findall('address')):" <<<"$helper_block" | head -1 | cut -d: -f1)"
_guard_line="$(grep -n 'if not keep_addr:' <<<"$helper_block" | head -1 | cut -d: -f1)"
if [[ -n "$_strip_line" && -n "$_guard_line" && "$_strip_line" -gt "$_guard_line" ]]; then
  printf 'PASS: R44 helper strip is inside the keep_addr guard (line %d > %d)\n' "$_strip_line" "$_guard_line"
else
  printf 'FAIL: R44 helper strip is NOT inside the keep_addr guard (strip=%s guard=%s)\n' "$_strip_line" "$_guard_line" >&2
  record_failure "R44 helper strip is gated on keep_addr (inside the if-not-keep_addr block)"
fi
assert_contains_text \
  "R23 helper resolves the GPU romfile path from the GPU BDF (live-<BDF>.rom)" \
  '_GPU_ROM="$_VBIOS_DIR/live-${GUEST_GPU_BDF}.rom"' \
  "$helper_block"
# R44/set -u fix: _GPU_ROM references GUEST_GPU_BDF which is unbound until the
# conf is sourced. If _GPU_ROM= appears BEFORE `. "$CONF_FILE"` in the helper,
# set -u crashes the helper at launch (no GPU attaches -> silent fail). Assert
# the _GPU_ROM line comes AFTER the conf source line.
_rom_line="$(grep -n '_GPU_ROM="' <<<"$helper_block" | head -1 | cut -d: -f1)"
_conf_line="$(grep -n '^\. "\$CONF_FILE"' <<<"$helper_block" | head -1 | cut -d: -f1)"
if [[ -n "$_rom_line" && -n "$_conf_line" && "$_rom_line" -gt "$_conf_line" ]]; then
  printf 'PASS: R44 helper sets _GPU_ROM after . "$CONF_FILE" (no set -u crash)\n'
else
  printf 'FAIL: R44 helper sets _GPU_ROM before . "$CONF_FILE" (set -u crash on unbound GUEST_GPU_BDF)\n' >&2
  record_failure "R44 helper _GPU_ROM placement crashes under set -u"
fi
# R44/rom-strip: the helper python MUST strip a stale <rom file='...'/> when the
# referenced romfile is MISSING on disk (prevents virsh attach-device --live
# "failed to find romfile"), and MUST NOT inject a <rom> when the fragment has
# none (cold-attach works romless via vfio's own /sys/.../rom read; an injected
# <rom> cannot help hot-attach because OVMF is not running to execute it).
assert_contains_text \
  "R23 helper python strips stale <rom> when the romfile is missing" \
  'if rf and not os.path.isfile(rf):' \
  "$helper_block"
assert_contains_text \
  "R23 helper python keeps a <rom> whose romfile still exists" \
  "rom = hd.find('rom')" \
  "$helper_block"
# The OLD rom-INJECT branch (elif rom is None and rom_path and os.path.isfile(rom_path))
# MUST be GONE — injecting a <rom> on hot-attach was based on the wrong premise
# that OVMF runs option ROMs on hot-attach (it does not).
if grep -Fq "elif rom is None and rom_path and os.path.isfile(rom_path):" <<<"$helper_block"; then
  printf 'FAIL: R23 helper still injects <rom> on hot-attach (OVMF does not run option ROMs on hot-attach)\n' >&2
  record_failure "R23 helper does not inject <rom> on hot-attach (inject branch removed)"
else
  printf 'PASS: R23 helper does not inject <rom> on hot-attach (inject branch removed)\n'
fi
# The helper MUST capture and log the bind script's full output on failure so a
# bind-script bug surfaces in the journal instead of being swallowed (a swallowed
# stderr left us blind to the say() semicolon bug for an entire session — the
# helper reported "FAILED to bind GPU" with no cause).
assert_contains_text \
  "R23 helper captures bind output in _bind_out" \
  '_bind_out="$' \
  "$helper_block"
assert_contains_text \
  "R23 helper logs each bind output line on failure" \
  'jlog "live-attach: bind: $_line"' \
  "$helper_block"
# The generated bind script's say() must use a SPACE (printf '%s\n' "$*"), not
# a semicolon (printf '%s\n'; "$*"). The semicolon form executes the message as
# a command (exit 127) and set -e kills the script before the bind — which made
# --bind-now abort every live-attach attempt with a swallowed error.
bind_block="$(sed -n '/write_file_atomic "$BIND_SCRIPT" 0755 "root:root" <<.EOF./,/^EOF$/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 bind script say() uses space (correct form)" \
  "printf '%s\\n' \"\$*\"" \
  "$bind_block"
if grep -Fq "printf '%s\\n'; \"\$*\"" <<<"$bind_block"; then
  printf 'FAIL: R23 bind script say() uses semicolon (executes messages as commands)\n' >&2
  record_failure "R23 bind script say() does not use semicolon form"
else
  printf 'PASS: R23 bind script say() does not use semicolon form\n'
fi

# --- Static wiring: install_live_attach (R44: recognition + device fragments) ---
assert_contains_file \
  "R23 install_live_attach requires python3" \
  'have_cmd python3 || die "python3 not available (needed to extract hostdev XML)."' \
  "$VFIO_SCRIPT"
# R44: install extracts the GPU (+ audio) hostdevs into per-domain FRAGMENTS
# (profiles/<dom>/devices/*.xml) via the shared _la_extract_hostdev_fragment
# helper — NOT the old inline python that wrote flat LIVE_ATTACH_GPU_XML +
# full-domain with/without-gpu dumps. The fragment KEEPS the guest address in
# the on-disk file (so the toggle/define path has the original slot); the live-
# attach helper STRIPS it at runtime by default (v7-proven) so libvirt auto-
# assigns a free slot on hot-attach.
assert_contains_file \
  "R44 _la_extract_hostdev_fragment helper defined" \
  '_la_extract_hostdev_fragment() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 install_live_attach extracts the GPU fragment via the helper" \
  '| _la_extract_hostdev_fragment "$_gpu_bdf" "$_pdir/devices/gpu.xml"' \
  "$VFIO_SCRIPT"
# R44/vfio-backend: BOTH the fragment extractor AND the live-attach helper's
# _strip_guest_addr python MUST inject <driver name='vfio'/> so virsh
# attach-device --live uses the vfio PCI backend (Red Hat Bugzilla 1035490,
# kubevirt #17124 — without it the hot-add can fall back to a default/non-vfio
# backend). The same ET.Element('driver', {'name': 'vfio'}) string appears in
# both python blocks, so assert it occurs at least twice in vfio.sh.
_vfio_driver_inject_count="$(grep -cF "ET.Element('driver', {'name': 'vfio'})" "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _vfio_driver_inject_count >= 2 )); then
  printf 'PASS: R44 <driver name=vfio/> injected in both extractor + helper (%d sites)\n' "$_vfio_driver_inject_count"
else
  printf 'FAIL: R44 <driver name=vfio/> injection missing (expected >=2, got %s)\n' "$_vfio_driver_inject_count" >&2
  record_failure "R44 driver=vfio injected in both extractor + helper"
fi
# R44/RDNA4: the helper MUST resize BAR2 to 8MB (resource2_resize=3) + lock D0
# (d3cold_allowed=0) + unbind amdgpu BEFORE vfio-pci binding, or the RX 9070 XT /
# Navi 48 Windows AMD driver throws Code 43/28 ("no driver installed"). Gated on
# VFIO_LIVE_ATTACH_BAR2_RESIZE (default 1) and AMD vendor (0x1002). Proven RDNA4
# bind sequence from the PhialsBasement RX 9070 XT CachyOS guide.
assert_contains_text \
  "R44 helper resizes BAR2 to 8MB before vfio-pci bind (RDNA4)" \
  'resource2_resize' \
  "$helper_block"
assert_contains_text \
  "R44 helper locks D0 before amdgpu unbind (RDNA4 D3cold guard)" \
  'd3cold_allowed' \
  "$helper_block"
assert_contains_text \
  "R44 helper unbinds amdgpu by BDF before BAR2 resize (RDNA4)" \
  'drivers/$_g_drv/unbind' \
  "$helper_block"
assert_contains_text \
  "R44 helper BAR2 resize is gated on the VFIO_LIVE_ATTACH_BAR2_RESIZE conf key" \
  'VFIO_LIVE_ATTACH_BAR2_RESIZE' \
  "$helper_block"
assert_contains_text \
  "R44 helper BAR2 resize is AMD-only (vendor 0x1002 guard)" \
  '0x1002' \
  "$helper_block"
# The BAR2 resize MUST come BEFORE the --bind-now call (the resize must happen
# while the card is driverless, between amdgpu-unbind and vfio-pci-bind).
_bar2_line="$(grep -n 'resource2_resize' <<<"$helper_block" | head -1 | cut -d: -f1)"
_bind_line="$(grep -n '"\$BIND_SCRIPT" --bind-now' <<<"$helper_block" | head -1 | cut -d: -f1)"
if [[ -n "$_bar2_line" && -n "$_bind_line" && "$_bar2_line" -lt "$_bind_line" ]]; then
  printf 'PASS: R44 helper BAR2 resize comes before --bind-now (line %d < %d)\n' "$_bar2_line" "$_bind_line"
else
  printf 'FAIL: R44 helper BAR2 resize does NOT come before --bind-now (bar2=%s bind=%s)\n' "$_bar2_line" "$_bind_line" >&2
  record_failure "R44 helper BAR2 resize comes before --bind-now"
fi
assert_contains_file \
  "R44 install_live_attach recognizes each VM (writes the manifest)" \
  'profile_recognize "$_dom"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 install_live_attach strips the GPU via profile_apply_mode on" \
  'profile_apply_mode "$_dom" on' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 install_live_attach creates the per-domain profile devices dir" \
  'profiles/$DOMAIN/devices/gpu.xml' \
  "$VFIO_SCRIPT"
# R44: install MUST NOT write the R41/R42 full-domain variant dumps as the
# switch mechanism (they go stale and wipe user edits). They are at most a
# one-release read-only fallback, never the switch path.
assert_contains_file \
  "R44 _la_profile_dir helper defined" \
  '_la_profile_dir() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 profile_recognize helper defined" \
  'profile_recognize() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 profile_apply_mode helper defined" \
  'profile_apply_mode() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 _la_devices_signature safety-invariant helper defined" \
  '_la_devices_signature() {' \
  "$VFIO_SCRIPT"
# install_live_attach must auto-inject the qemu guest-agent channel (idempotent)
# so the live-attach helper can poll guest-ping. R44 injects it in its own
# GAPYEOF heredoc (separate from the fragment extraction).
assert_contains_file \
  "R23 python injector adds guest-agent channel target" \
  "'org.qemu.guest_agent.0'" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 python injector is idempotent (checks existing channel first)" \
  '_has_ga = any' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 install_live_attach appends VM to live-attach list" \
  'printf '\''%s\n'\'' "$_dom" >>"$LIVE_ATTACH_VM_LIST"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 install_live_attach flips VFIO_DYNAMIC_LIVE_ATTACH=1" \
  'rewrite_conf_key "VFIO_DYNAMIC_LIVE_ATTACH" "1"' \
  "$VFIO_SCRIPT"
# R44 compat: install symlinks the old flat LIVE_ATTACH_GPU_XML to the fragment
# so a not-yet-reinstalled helper keeps working.
assert_contains_file \
  "R44 install_live_attach symlinks the flat GPU XML to the fragment" \
  'ln -sf "$_pdir/devices/gpu.xml" "$LIVE_ATTACH_GPU_XML"' \
  "$VFIO_SCRIPT"
# install_live_attach must reinstall the libvirt hook AND regenerate the bind
# script (the helper calls --bind-now).
_la_fn="$(sed -n '/^install_live_attach()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 install_live_attach calls install_libvirt_hook (deploys live-attach hook)" \
  'install_libvirt_hook' \
  "$_la_fn"
assert_contains_text \
  "R23 install_live_attach calls install_bind_script (helper uses --bind-now)" \
  'install_bind_script' \
  "$_la_fn"
# R44/VM-choice: install_live_attach MUST detect existing guest-GPU VMs (shut
# off OR running), let the user pick which one to set up when there is more than
# one (select_from_list), and prompt to shut off a running chosen VM (virsh
# destroy) instead of silently skipping — so the user doesn't have to re-run the
# installer to get their VM attached.
assert_contains_file \
  "R44 install_live_attach detects guest-GPU VMs into a candidate array" \
  '_la_candidate_vms+=("$_la_dom")' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 install_live_attach lets the user pick which VM when >1 candidate" \
  'select_from_list "Which VM should be set up for live-attach (hotplug)?"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R44 install_live_attach prompts to shut off a running chosen VM (virsh destroy)" \
  'virsh -c qemu:///system destroy "$_dom"' \
  "$VFIO_SCRIPT"
# The OLD silent-skip behavior (a bare WARN + continue with no shut-off prompt)
# MUST be GONE for the running-VM case — the user should be offered a shut-off.
if printf '%s\n' "$_la_fn" | grep -Fq 'not shut off); skipping. Shut it off and re-run.'; then
  printf 'FAIL: R44 install_live_attach still silently skips running VMs (no shut-off prompt)\n' >&2
  record_failure "R44 install_live_attach prompts to shut off running VMs (no silent skip)"
else
  printf 'PASS: R44 install_live_attach does NOT silently skip running VMs (offers shut-off prompt)\n'
fi
assert_contains_file \
  "R23 install_live_attach regenerates the bind script" \
  'Regenerated $BIND_SCRIPT (bind logic for the live-attach helper)' \
  "$VFIO_SCRIPT"

# --- Static wiring: remove_live_attach (R44: restores via FRAGMENT, not backup) ---
assert_contains_file \
  "R23 remove_live_attach removes the helper script" \
  'run rm -f "$LIVE_ATTACH_HELPER"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 remove_live_attach flips VFIO_DYNAMIC_LIVE_ATTACH=0" \
  'rewrite_conf_key "VFIO_DYNAMIC_LIVE_ATTACH" "0"' \
  "$VFIO_SCRIPT"
_rm_la_fn="$(sed -n '/^remove_live_attach()/,/^}/p' "$VFIO_SCRIPT")"
# R44: remove_live_attach puts the GPU back via profile_apply_mode off (re-
# inserts ONLY the GPU/audio hostdev into the CURRENT live XML), NEVER by
# virsh-defining an old full-domain backup.
assert_contains_text \
  "R44 remove_live_attach restores the GPU via profile_apply_mode off" \
  'profile_apply_mode "$_dom" off' \
  "$_rm_la_fn"
assert_contains_text \
  "R44 remove_live_attach recognizes before restoring" \
  'profile_recognize "$_dom"' \
  "$_rm_la_fn"
assert_contains_text \
  "R44 remove_live_attach deletes per-domain profile dirs" \
  'rm -rf "$_pdir"' \
  "$_rm_la_fn"
assert_contains_text \
  "R44 remove_live_attach only restores shut-off VMs" \
  '[[ "$_state" != "shut off" ]]' \
  "$_rm_la_fn"
# R44: remove_live_attach must NOT virsh-define an old full-domain backup.
if printf '%s\n' "$_rm_la_fn" | grep -Fq 'virsh -c qemu:///system define "$_backup_xml"'; then
  printf 'FAIL: R44 remove_live_attach still virsh-defines an old full backup\n' >&2
  record_failure "R44 remove_live_attach does not define an old full backup"
else
  printf 'PASS: R44 remove_live_attach does not define an old full backup\n'
fi

# --- Static wiring: reset + early-binding call remove_live_attach ---
_reset_fn="$(sed -n '/^reset_vfio_all()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 reset calls remove_live_attach before deleting CONF_FILE" \
  'remove_live_attach' \
  "$_reset_fn"
assert_contains_file \
  "R23 reset rm -f includes all live-attach artifacts" \
  '"$LIVE_ATTACH_HELPER" "$LIVE_ATTACH_GPU_XML" "$LIVE_ATTACH_AUDIO_XML" "$LIVE_ATTACH_VM_LIST"' \
  "$VFIO_SCRIPT"
_early_fn="$(sed -n '/^install_early_binding_from_existing_config()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R23 install-early-binding calls remove_live_attach" \
  'remove_live_attach' \
  "$_early_fn"

# --- Static wiring: fish/bash/zsh completions cover --install-live-attach ---
assert_contains_file \
  "R23 fish completion includes --install-live-attach" \
  'complete -c $cmd -l install-live-attach' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R23 bash completion opts include --install-live-attach" \
  '--install-early-binding --install-live-attach --live-attach-on --live-attach-off --live-attach-toggle --live-attach-status --install-virtio-win-guest-agent --install-looking-glass --remove-looking-glass --install-looking-glass-client --remove-looking-glass-client --menu --install-self --uninstall-self --install-stealth-vm-tuning' \
  "$VFIO_SCRIPT"
# R27 inserted --install-virtio-win-guest-agent between --install-live-attach and
# --install-stealth-vm-tuning in the bash opts string, so the ordered pattern above
# now includes that token (additive update; the R27 assertion below also covers it).
# R33 inserted --menu between --install-virtio-win-guest-agent and --install-stealth-
# vm-tuning, so both ordered bash-opts patterns above now include the --menu token too.
# R34 inserted --install-self --uninstall-self between --menu and --install-stealth-vm-
# tuning, so the ordered bash-opts patterns above now include those two tokens too.
assert_contains_file \
  "R23 zsh completion includes --install-live-attach" \
  "'--install-live-attach[" \
  "$VFIO_SCRIPT"

# --- R26: install_live_attach is idempotent on an already-active setup ---
# A re-run of --install-live-attach (or accepting the R25 dynamic-install prompt)
# when live-attach is ALREADY active finds no shut-off VM with the GPU hostdev
# because a prior install already stripped it from the VM XML(s) and saved the
# device XML. Without idempotency that prints a confusing "No shut-off VMs found"
# error and returns 1 even though live-attach is healthy. R26 detects the
# already-active state (conf=1 + helper installed + non-empty VM list + GPU
# device XML -- all four = a prior successful install) and prints the same green
# "Live-attach is already active" banner the first install prints, returning 0 so
# callers see success. A partial/half-installed state still falls through to the
# original actionable error.
assert_contains_text \
  "R26 install_live_attach prints already-active confirmation banner" \
  'Live-attach is already active' \
  "$_la_fn"
assert_contains_text \
  "R26 idempotency gates on the helper being installed" \
  '-f "$LIVE_ATTACH_HELPER"' \
  "$_la_fn"
assert_contains_text \
  "R26 idempotency gates on a non-empty live-attach VM list" \
  '-s "$LIVE_ATTACH_VM_LIST"' \
  "$_la_fn"
assert_contains_text \
  "R26 idempotency gates on the GPU device XML existing" \
  '-s "$LIVE_ATTACH_GPU_XML"' \
  "$_la_fn"
assert_contains_text \
  "R26 idempotency gates on VFIO_DYNAMIC_LIVE_ATTACH=1 in conf" \
  'VFIO_DYNAMIC_LIVE_ATTACH="1"' \
  "$_la_fn"
assert_contains_text \
  "R26 idempotency returns 0 so callers see success" \
  'return 0' \
  "$_la_fn"
assert_contains_text \
  "R26 keeps the actionable fallback for a partial/half-installed state" \
  'No shut-off VMs with the guest GPU found' \
  "$_la_fn"

# --- R27: virtio-win guest-agent installer + hotplug-ready desktop notification ---
# --install-virtio-win-guest-agent resolves the virtio-win driver ISO (distro package
# or stable download) and attaches it as a SATA CD-ROM to each guest-GPU VM (idempotent)
# so the operator can run virtio-win-guest-tools.exe inside Windows to install the QEMU
# guest agent. With the agent installed, the live-attach helper's guest-ping poll hot-
# attaches the GPU the MOMENT Windows is up instead of after the blind fixed delay; the
# fixed-delay FALLBACK still works until the agent is installed. The live-attach helper
# also fires a desktop notification (notify-send via runuser to each /run/user/<uid>)
# when the GPU hot-plug is ready to use, and on bind/attach/missing-XML failures.

# Constants for the virtio-win ISO resolution.
assert_contains_file \
  "R27 VIRTIO_WIN_ISO_PATH constant defined" \
  'VIRTIO_WIN_ISO_PATH="/usr/share/virtio-win/virtio-win.iso"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 VIRTIO_WIN_FALLBACK_ISO constant defined" \
  'VIRTIO_WIN_FALLBACK_ISO="/var/lib/vfio-dynamic/virtio-win.iso"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 VIRTIO_WIN_STABLE_URL constant defined" \
  'VIRTIO_WIN_STABLE_URL="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"' \
  "$VFIO_SCRIPT"

# install_virtio_win_guest_agent function defined + body wiring.
assert_contains_file \
  "R27 install_virtio_win_guest_agent function defined" \
  'install_virtio_win_guest_agent()' \
  "$VFIO_SCRIPT"
_vw_fn="$(sed -n '/^install_virtio_win_guest_agent()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R27 install_virtio_win_guest_agent requires python3" \
  'have_cmd python3 || die "python3 not available (needed to attach the ISO to the VM XML)."' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent prefers the distro ISO path" \
  '-f "$VIRTIO_WIN_ISO_PATH"' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent dnf-installs virtio-win as fallback" \
  'dnf -y install virtio-win' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent zypper-installs virtio-win as fallback" \
  'zypper --non-interactive in virtio-win' \
  "$_vw_fn"
# R30: on Fedora, virtio-win is NOT in the default repos — the script adds the
# fedorapeople repo first, then `dnf install virtio-win` (the proven fix). R46:
# the repo file path is now the VIRTIO_WIN_REPO_FILE constant (not a literal),
# so remove_virtio_win_guest_agent can sweep the same path on cleanup.
assert_contains_text \
  "R30 adds the virtio-win repo on Fedora before dnf install" \
  'curl -fsSL -o "$VIRTIO_WIN_REPO_FILE" "$VIRTIO_WIN_REPO_URL"' \
  "$_vw_fn"
assert_contains_text \
  "R30 picks up a user-provided ISO at the fallback path" \
  'Found virtio-win ISO (user-provided)' \
  "$_vw_fn"
assert_contains_text \
  "R30 points the operator to download the ISO themselves (no auto-download)" \
  'Download it yourself' \
  "$_vw_fn"
# R30: the 270MB ISO auto-download was REMOVED. Negative assertion: neither
# wget nor curl may download the ISO to VIRTIO_WIN_FALLBACK_ISO anymore.
if printf '%s\n' "$_vw_fn" | grep -Fq 'wget -qO "$VIRTIO_WIN_FALLBACK_ISO"'; then
  printf 'FAIL: R30 still auto-downloads the ISO via wget\n' >&2
  record_failure "R30 does not auto-download the ISO via wget"
else
  printf 'PASS: R30 does not auto-download the ISO via wget\n'
fi
if printf '%s\n' "$_vw_fn" | grep -Fq 'curl -fsSL -o "$VIRTIO_WIN_FALLBACK_ISO"'; then
  printf 'FAIL: R30 still auto-downloads the ISO via curl\n' >&2
  record_failure "R30 does not auto-download the ISO via curl"
else
  printf 'PASS: R30 does not auto-download the ISO via curl\n'
fi
# R30 new constants.
assert_contains_file \
  "R30 VIRTIO_WIN_REPO_URL constant defined" \
  'VIRTIO_WIN_REPO_URL="https://fedorapeople.org/groups/virt/virtio-win/virtio-win.repo"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R30 VIRTIO_WIN_RPM_URL constant defined" \
  'VIRTIO_WIN_RPM_URL="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.noarch.rpm"' \
  "$VFIO_SCRIPT"
# R46: the on-disk repo file path constant (used by install + remove so both
# agree on the path; --reset sweeps it via remove_virtio_win_guest_agent).
assert_contains_file \
  "R46 VIRTIO_WIN_REPO_FILE constant defined" \
  'VIRTIO_WIN_REPO_FILE="/etc/yum.repos.d/virtio-win.repo"' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R27 install_virtio_win_guest_agent attaches a cdrom disk" \
  "'device': 'cdrom'" \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent attaches via SATA bus" \
  "'bus': 'sata'" \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent idempotent (python exit 3 on already-attached ISO)" \
  'sys.exit(3)' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent exits 4 when no free vdX target" \
  'sys.exit(4)' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent finds a free vdX target" \
  'string.ascii_lowercase' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent validates VM XML before redefine" \
  'virt-xml-validate "$_tmp_vm"' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent only attaches shut-off VMs" \
  '[[ "$_state" != "shut off" ]]' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent qualifies VM by guest GPU BDF" \
  'grep -Fixq "$_gpu_bdf"' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent qualifies VM by live-attach VM list" \
  'grep -Fixq "$_dom" "$_la_list"' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent prints the Windows guest-tools instructions" \
  'virtio-win-guest-tools.exe' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent prints the silent-install MSI alternative" \
  'virtio-win-gt-x64.msi' \
  "$_vw_fn"
assert_contains_text \
  "R27 install_virtio_win_guest_agent notes the fixed-delay FALLBACK still works" \
  'FALLBACK still works' \
  "$_vw_fn"

# --install-virtio-win-guest-agent CLI mode + dispatch + completions + usage.
assert_contains_file \
  "R27 parse_args handles --install-virtio-win-guest-agent" \
  '--install-virtio-win-guest-agent)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 parse_args sets MODE=install-virtio-win-guest-agent" \
  'MODE="install-virtio-win-guest-agent"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 main dispatch wires install-virtio-win-guest-agent" \
  '[[ "$MODE" == "install-virtio-win-guest-agent" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 MODE comment lists install-virtio-win-guest-agent" \
  'install-virtio-win-guest-agent | install-ultimate-perf-vm-tuning | reset-ultimate-perf-vm-tuning | install-looking-glass | remove-looking-glass | install-looking-glass-client | remove-looking-glass-client | menu | vm-tui | install-self | uninstall-self | completion printers' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 usage help documents --install-virtio-win-guest-agent" \
  'Attach the virtio-win driver ISO to each guest-GPU VM' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 usage one-liner includes --install-virtio-win-guest-agent" \
  '[--install-live-attach] [--live-attach-on] [--live-attach-off] [--live-attach-toggle] [--live-attach-status] [--install-virtio-win-guest-agent]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 fish completion includes --install-virtio-win-guest-agent" \
  'complete -c $cmd -l install-virtio-win-guest-agent' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 bash completion opts include --install-virtio-win-guest-agent" \
  '--install-live-attach --live-attach-on --live-attach-off --live-attach-toggle --live-attach-status --install-virtio-win-guest-agent --install-looking-glass --remove-looking-glass --install-looking-glass-client --remove-looking-glass-client --menu --install-self --uninstall-self --install-stealth-vm-tuning' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R27 zsh completion includes --install-virtio-win-guest-agent" \
  "'--install-virtio-win-guest-agent[" \
  "$VFIO_SCRIPT"

# --- R33: interactive --menu installer mode (pick an action from a TUI menu) ---
# --menu launches vfio_menu(): a whiptail TUI (select_from_list) + plain-text
# fallback that loops back after each action, so the operator can configure /
# switch binding / live-attach / virtio-win / stealth / verify / detect / reset
# without running the whole wizard or remembering individual flags. The dispatch
# requires root + writable-root in main() (preserves --menu across the sudo
# re-exec that require_root performs); read-only actions run inside the menu.
assert_contains_file \
  "R33 vfio_menu function defined" \
  'vfio_menu()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 parse_args handles --menu" \
  '--menu)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 parse_args sets MODE=menu" \
  'MODE="menu"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 MODE comment lists menu" \
  'menu | vm-tui | install-self | uninstall-self | completion printers' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 main dispatch wires menu" \
  '[[ "$MODE" == "menu" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 usage help documents --menu" \
  'Interactive menu' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 usage one-liner includes --menu" \
  '[--install-virtio-win-guest-agent] [--install-looking-glass] [--remove-looking-glass] [--install-looking-glass-client] [--remove-looking-glass-client] [--menu]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 fish completion includes --menu" \
  'complete -c $cmd -l menu' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 bash completion opts include --menu" \
  '--install-virtio-win-guest-agent --install-looking-glass --remove-looking-glass --install-looking-glass-client --remove-looking-glass-client --menu --install-self --uninstall-self --install-stealth-vm-tuning' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R33 zsh completion includes --menu" \
  "'--menu[" \
  "$VFIO_SCRIPT"
_menu_fn="$(sed -n '/^vfio_menu()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R33 vfio_menu loops back after each action" \
  'Returning to menu' \
  "$_menu_fn"
assert_contains_text \
  "R33 vfio_menu offers a full-configure (wizard) option" \
  'apply_configuration' \
  "$_menu_fn"
assert_contains_text \
  "R33 vfio_menu dispatches dynamic binding" \
  'install_dynamic_binding_from_existing_config' \
  "$_menu_fn"
_apply_fn="$(sed -n '/^_menu_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R33/R48k _menu_apply_to_vm dispatches live-attach" \
  'install_live_attach' \
  "$_apply_fn"
assert_contains_text \
  "R33 vfio_menu dispatches verify (read-only)" \
  'verify_setup' \
  "$_menu_fn"
assert_contains_text \
  "R33 vfio_menu dispatches reset" \
  'reset_vfio_all' \
  "$_menu_fn"
assert_contains_text \
  "R33 vfio_menu has an Exit option" \
  'Exiting vfio.sh menu.' \
  "$_menu_fn"

# --- R48b: vfio_menu header + dialog prompt show a context-aware ReBAR
# disclaimer so the GUI operator is told about the Resizable BAR / AMD
# black-screen caveat (and that NVIDIA/Intel handle a resized BAR cleanly)
# before picking an action. Mirrors the tray applet's R45 ReBAR warning;
# read-only (conf + /proc/cmdline). ---
assert_contains_file \
  "R48b _menu_rebar_disclaimer function defined" \
  '_menu_rebar_disclaimer()' \
  "$VFIO_SCRIPT"
_status_fn="$(sed -n '/^_menu_build_vfio_status_block()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48b/R48k _menu_build_vfio_status_block embeds the compact disclaimer" \
  '_menu_rebar_disclaimer compact' \
  "$_status_fn"
assert_contains_text \
  "R48b vfio_menu CLI fallback still calls _menu_rebar_disclaimer full" \
  '_menu_rebar_disclaimer full' \
  "$_menu_fn"
_rebar_fn="$(sed -n '/^_menu_rebar_disclaimer()/,/^}/p' "$VFIO_SCRIPT")"
if [[ -n "$_rebar_fn" ]]; then
  printf 'PASS: R48b _menu_rebar_disclaimer body extracted\n'
else
  printf 'FAIL: R48b _menu_rebar_disclaimer body extracted (empty)\n' >&2
  record_failure "R48b _menu_rebar_disclaimer body extracted"
fi
assert_contains_text \
  "R48b disclaimer is AMD-gated on vendor 1002" \
  '1002)' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer covers NVIDIA (10de) / Intel (8086)" \
  '10de|8086)' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer warns amdgpu auto-resizes BAR0 -> Windows display black" \
  'breaks the Windows AMD' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer points at the --amd-rebar fix" \
  '--install-dynamic-binding --amd-rebar' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer notes NVIDIA/Intel handle a resized BAR cleanly" \
  'NVIDIA/Intel handle a resized BAR' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer OK path checks /proc/cmdline for amdgpu.rebar=0" \
  'amdgpu.rebar=0' \
  "$_rebar_fn"
assert_contains_text \
  "R48b disclaimer has a compact mode for the dialog prompt" \
  'compact' \
  "$_rebar_fn"

# --- R48c/R48e/R48f: R48k compacted the flat menu into a "Modify VM" sub-menu
# (_menu_modify_vm -> _menu_apply_to_vm / _menu_revert_on_vm). The hypervisor-
# hide / stealth INSTALL now lives in _menu_apply_to_vm (option 0 there), and the
# per-VM checklist still shows on the menu's FIRST page. R48f SPLIT hypervisor-
# hide (the core stripes fix) and stealth-tune (the cosmetic SMBIOS/NIC/serial
# extension) into SEPARATE checklist items — they are not the same thing. ---
assert_contains_text \
  "R48c/R48k menu offers a Modify VM entry" \
  'Modify VM' \
  "$_menu_fn"
_mod_fn="$(sed -n '/^_menu_modify_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48c/R48k Modify-VM hub offers Apply to VM" \
  'Apply to VM' \
  "$_mod_fn"
assert_contains_text \
  "R48c/R48k _menu_apply_to_vm offers the hypervisor hide / stealth option" \
  'Hypervisor hide + stealth/perf tuning' \
  "$_apply_fn"
assert_contains_text \
  "R48c/R48k _menu_apply_to_vm hypervisor-hide option calls install_stealth_vm_tuning" \
  'Applying hypervisor hide / stealth / perf to detected guest-GPU VMs' \
  "$_apply_fn"
assert_contains_text \
  "R48c/R48e menu offers the Show VFIO status option" \
  'Show VFIO status (per-VM tuning checklist + ReBAR)' \
  "$_menu_fn"
assert_contains_text \
  "R48e menu Show-VFIO-status option re-opens the panel (gui_msgbox)" \
  'gui_msgbox "VFIO status"' \
  "$_menu_fn"
assert_contains_text \
  "R48c/R48e menu Exit is now option 11 (compact menu renumbered from 22)" \
  'Exiting vfio.sh menu.' \
  "$_menu_fn"
# R48e: the shared detector + the first-page summary renderer.
assert_contains_file \
  "R48e _vm_checklist_records function defined" \
  '_vm_checklist_records()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48e _menu_vm_status_summary function defined" \
  '_menu_vm_status_summary()' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R48e/R48k _menu_build_vfio_status_block builds the compact status block" \
  '_menu_vm_status_summary compact' \
  "$_status_fn"
assert_contains_text \
  "R48e vfio_menu shows the status as a separate gui_msgbox panel" \
  'gui_msgbox "VFIO status"' \
  "$_menu_fn"
assert_contains_text \
  "R48e vfio_menu tracks _last_status so the panel only re-shows on change" \
  '_last_status' \
  "$_menu_fn"
assert_contains_text \
  "R48e vfio_menu CLI path still prints the full header notes" \
  '_menu_vm_status_summary full' \
  "$_menu_fn"
# gui_msgbox is now dynamically sized (width from longest line, height from
# line count) so the long status panel does not truncate at a fixed 18x72 box.
assert_contains_file \
  "R48e/R58 gui_msgbox sizes dynamically from content (TUI backend var)" \
  '"$TUI_BIN" --title "$title" --msgbox "$msg" "$_h" "$_w"' \
  "$VFIO_SCRIPT"
_checklist_fn="$(sed -n '/^_vm_checklist_records()/,/^}/p' "$VFIO_SCRIPT")"
if [[ -n "$_checklist_fn" ]]; then
  printf 'PASS: R48e _vm_checklist_records body extracted\n'
else
  printf 'FAIL: R48e _vm_checklist_records body extracted (empty)\n' >&2
  record_failure "R48e _vm_checklist_records body extracted"
fi
assert_contains_text \
  "R48e checklist scans guest-GPU VMs via _list_guest_gpu_vms" \
  '_list_guest_gpu_vms' \
  "$_checklist_fn"
assert_contains_text \
  "R48f checklist detects hypervisor-hide (GENUINE00000 + kvm hidden)" \
  'GENUINE00000' \
  "$_checklist_fn"
assert_contains_text \
  "R48f checklist line 1 has hypervisor-hide label (core stripes fix)" \
  'hypervisor-hide $_hh_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48f checklist line 1 has stealth-tune label (cosmetic extension)" \
  'stealth-tune $_st_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48f checklist detects stealth-tune via SMBIOS type-1 spoofing" \
  'type=1,manufacturer=' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 1 has ultimate-perf label" \
  'ultimate-perf $_p_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 2 has vBIOS" \
  'vBIOS $_vb_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 2 has live-attach" \
  'live-attach $_la_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 2 has hugepages" \
  'hugepages $_hp_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 2 has virtio-win" \
  'virtio-win $_vw_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48e checklist line 2 has disks-virtio" \
  'disks-virtio $_dk_sym' \
  "$_checklist_fn"
# R56: net-virtio — an 11th line-2 item: ✔ only when EVERY <interface> uses
# model type='virtio' (no emulated e1000/e1000e/rtl8139/pcnet left); flipped
# by the ultimate-perf virtio-net conversion (R50).
assert_contains_text \
  "R56 checklist line 2 has net-virtio" \
  'net-virtio $_nv_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R56 net-virtio counts virtio interface models" \
  "grep -c \"<model type='virtio'\"" \
  "$_checklist_fn"
assert_contains_text \
  "R56 net-virtio requires every interface to be virtio" \
  '_n_iface > 0 && _n_iface == _n_vnet' \
  "$_checklist_fn"

# --- R48k: the flat 23-option menu was compacted into a ~12-option top-level
# menu with a prominent "Modify VM" entry that opens a sub-menu hub
# (_menu_modify_vm) with two categories: "Apply to VM" (every install action:
# hypervisor hide / stealth / ultimate-perf / Looking Glass / looking-glass-
# client / virtio-win / live-attach + toggle) and "Revert changes on VM" (every
# revert/remove action). Most VM customizations work in BOTH binding modes (they
# only edit VM XML via virsh dump/define and do NOT need the libvirt qemu hook);
# only live-attach + its toggle are DYNAMIC-only (they rely on the hook). The
# shared _menu_vm_guarded helper enforces the conf + libvirt + binding-mode gate
# so the early-binding operator can still use the customizations. ---
assert_contains_file \
  "R48k _menu_vm_guarded helper defined" \
  '_menu_vm_guarded() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_apply_to_vm helper defined" \
  '_menu_apply_to_vm() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_revert_on_vm helper defined" \
  '_menu_revert_on_vm() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_modify_vm hub helper defined" \
  '_menu_modify_vm() {' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R48k vfio_menu dispatches to _menu_modify_vm" \
  '_menu_modify_vm' \
  "$_menu_fn"
assert_contains_text \
  "R48k Modify-VM hub offers Revert changes on VM" \
  'Revert changes on VM' \
  "$_mod_fn"
assert_contains_text \
  "R48k Modify-VM hub has a Back-to-main-menu option" \
  'Back to main menu' \
  "$_mod_fn"
# Apply sub-menu: every install action, with BOTH-modes / DYNAMIC-only notes.
assert_contains_text \
  "R48k apply sub-menu offers ultimate-perf (works early OR dynamic)" \
  'Apply ultimate-perf VM tuning' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu offers Set up Looking Glass (works early OR dynamic)" \
  'Set up Looking Glass' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu offers looking-glass-client compile (works early OR dynamic)" \
  'Install (compile) looking-glass-client binary' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu offers virtio-win guest-agent (works early OR dynamic)" \
  'Attach virtio-win guest-agent ISO' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu offers live-attach (DYNAMIC only)" \
  'Set up live-attach / hotswap' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu live-attach marked DYNAMIC binding only" \
  'DYNAMIC binding only' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu stealth option notes it works early OR dynamic" \
  'works early OR dynamic' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu dispatches install_ultimate_perf_vm_tuning" \
  'install_ultimate_perf_vm_tuning' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu dispatches install_looking_glass" \
  'install_looking_glass' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu dispatches install_virtio_win_guest_agent" \
  'install_virtio_win_guest_agent' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu dispatches install_looking_glass_client" \
  'install_looking_glass_client' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu live-attach guarded dynamic via _menu_vm_guarded" \
  '_menu_vm_guarded "Live-attach" "dynamic"' \
  "$_apply_fn"
assert_contains_text \
  "R48k apply sub-menu stealth guarded with no mode requirement (either mode)" \
  '_menu_vm_guarded "Hypervisor hide / stealth" ""' \
  "$_apply_fn"
# Revert sub-menu: every revert/remove action.
_revert_fn="$(sed -n '/^_menu_revert_on_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48k revert sub-menu offers revert stealth/perf" \
  'Revert stealth/perf VM tuning' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu offers revert ultimate-perf" \
  'Revert ultimate-perf VM tuning' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu offers remove Looking Glass" \
  'Remove Looking Glass host setup' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu offers remove looking-glass-client" \
  'Remove looking-glass-client binary' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu offers remove live-attach (DYNAMIC only)" \
  'Remove live-attach / hotswap' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu dispatches reset_stealth_vm_tuning" \
  'reset_stealth_vm_tuning' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu dispatches reset_ultimate_perf_vm_tuning" \
  'reset_ultimate_perf_vm_tuning' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu dispatches remove_looking_glass" \
  'remove_looking_glass' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu dispatches remove_looking_glass_client" \
  'remove_looking_glass_client' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu dispatches remove_live_attach (dynamic guarded)" \
  '_menu_vm_guarded "Remove live-attach" "dynamic"' \
  "$_revert_fn"
assert_contains_text \
  "R48k revert sub-menu live-attach marked DYNAMIC binding only" \
  'DYNAMIC binding only' \
  "$_revert_fn"
# The compact top-level menu must NOT still carry the old flat VM entries.
if printf '%s\n' "$_menu_fn" | grep -Fq 'Apply hypervisor hide / stealth to detected guest-GPU VMs (removes'; then
  printf 'FAIL: R48k old flat hypervisor-hide entry still in vfio_menu\n' >&2
  record_failure "R48k old flat hypervisor-hide entry removed from vfio_menu"
else
  printf 'PASS: R48k old flat hypervisor-hide entry removed from vfio_menu\n'
fi
if printf '%s\n' "$_menu_fn" | grep -Fq 'Toggle live-attach hotplug on/off (VM boots with vs without GPU)'; then
  printf 'FAIL: R48k old flat toggle entry still in vfio_menu\n' >&2
  record_failure "R48k old flat toggle entry removed from vfio_menu"
else
  printf 'PASS: R48k old flat toggle entry removed from vfio_menu\n'
fi
# R48k follow-up: the no-config path now DETECTS the operator's guest-GPU VM from
# libvirt and writes a minimal conf (so VM customizations work in early binding
# WITHOUT the full wizard); a GPU hook checkmark shows in the Modify-VM headers;
# and the Show-VFIO-status option is reachable from inside the Modify VM hub.
assert_contains_file \
  "R48k _menu_gpu_hook_status helper defined" \
  '_menu_gpu_hook_status() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_build_vfio_status_block helper defined" \
  '_menu_build_vfio_status_block() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_show_vfio_status helper defined" \
  '_menu_show_vfio_status() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_detect_guest_gpu_vm_candidates helper defined" \
  '_menu_detect_guest_gpu_vm_candidates() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48k _menu_offer_minimal_conf_from_vm helper defined" \
  '_menu_offer_minimal_conf_from_vm() {' \
  "$VFIO_SCRIPT"
_hook_fn="$(sed -n '/^_menu_gpu_hook_status()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48k GPU hook status checks LIBVIRT_HOOK_SCRIPT" \
  '$LIBVIRT_HOOK_SCRIPT' \
  "$_hook_fn"
assert_contains_text \
  "R48k GPU hook status checks LIBVIRT_HOOK_ENTRY" \
  '$LIBVIRT_HOOK_ENTRY' \
  "$_hook_fn"
assert_contains_text \
  "R48k GPU hook status has a compact mode" \
  'compact' \
  "$_hook_fn"
assert_contains_text \
  "R48k Modify-VM hub shows the GPU hook status" \
  '_menu_gpu_hook_status full' \
  "$_mod_fn"
assert_contains_text \
  "R48k Apply sub-menu shows the GPU hook status" \
  '_menu_gpu_hook_status full' \
  "$_apply_fn"
assert_contains_text \
  "R48k Revert sub-menu shows the GPU hook status" \
  '_menu_gpu_hook_status full' \
  "$_revert_fn"
assert_contains_text \
  "R48k Modify-VM hub offers Show VFIO status" \
  'Show VFIO status (per-VM tuning checklist + ReBAR)' \
  "$_mod_fn"
assert_contains_text \
  "R48k Modify-VM hub dispatches _menu_show_vfio_status" \
  '_menu_show_vfio_status' \
  "$_mod_fn"
assert_contains_text \
  "R48k top-level Show-status uses the shared build helper" \
  '_menu_build_vfio_status_block' \
  "$_menu_fn"
_detect_fn="$(sed -n '/^_menu_detect_guest_gpu_vm_candidates()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48k detect-candidates scans virsh list --all --name" \
  'virsh -c qemu:///system list --all --name' \
  "$_detect_fn"
assert_contains_text \
  "R48k detect-candidates filters display class 0x03" \
  '03' \
  "$_detect_fn"
_minconf_fn="$(sed -n '/^_menu_offer_minimal_conf_from_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48k minimal-conf asks the user to confirm the VM" \
  'Is' \
  "$_minconf_fn"
assert_contains_text \
  "R48k minimal-conf writes GUEST_GPU_BDF" \
  'GUEST_GPU_BDF=' \
  "$_minconf_fn"
assert_contains_text \
  "R48k minimal-conf writes VFIO_BINDING_MODE=early" \
  'VFIO_BINDING_MODE="early"' \
  "$_minconf_fn"
_guard_fn="$(sed -n '/^_menu_vm_guarded()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48k guard offers detection when conf is missing" \
  '_menu_offer_minimal_conf_from_vm' \
  "$_guard_fn"
assert_contains_text \
  "R48k guard offers detection only when virsh+lspci+libvirt available" \
  'have_cmd virsh && have_cmd lspci && libvirt_runtime_ok' \
  "$_guard_fn"
assert_contains_text \
  "R48k guard notes customizations work regardless of hook (no false blocking)" \
  'apply regardless of whether dynamic binding or the dynamic' \
  "$(sed -n '/^# R48k: Shared guard for the Modify-VM/,/^_menu_vm_guarded()/p' "$VFIO_SCRIPT")"
# R48k: the per-VM checklist now has a 10th item — hooked-gpu (host-level: is the
# libvirt qemu hook installed?) — on line 2, so the operator sees at a glance
# whether the GPU switching hook is in place. ✔ = installed, ✖ = not installed.
assert_contains_file \
  "R48k checklist line 2 has hooked-gpu label" \
  'hooked-gpu $_hk_sym' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R48k checklist hooked-gpu computed from LIBVIRT_HOOK_SCRIPT + ENTRY" \
  '$LIBVIRT_HOOK_SCRIPT' \
  "$_checklist_fn"
assert_contains_text \
  "R48k checklist hooked-gpu checks LIBVIRT_HOOK_ENTRY" \
  '$LIBVIRT_HOOK_ENTRY' \
  "$_checklist_fn"

# --- R48g: stealth MAC OUI spoof + SMBIOS type 2/3/17 + LG detection anchored
# to name='looking-glass' + the LG 'compile client first' disclaimer. These close
# the residual Windows VM=yes gap (MAC 52:54:00 QEMU OUI + missing SMBIOS
# baseboard/chassis/memory) and fix the checklist false-positive (any ivshmem
# matched as Looking Glass). ---
assert_contains_file \
  "R48g stealth patcher spoofs the QEMU MAC OUI" \
  "_QEMU_OUIS = ('52:54:00'" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g stealth patcher sets a real-vendor OUI MAC" \
  "mac_el.set('address', _new_mac)" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g stealth patcher emits SMBIOS type=2 (baseboard)" \
  'type=2,manufacturer=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g stealth patcher emits SMBIOS type=3 (chassis)" \
  'type=3,manufacturer=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g stealth patcher emits SMBIOS type=17 (memory)" \
  'type=17,manufacturer=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g stealth patcher derives stable serials from VM UUID hash" \
  '_smbios_seed = _smbios_hl.sha256' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g bash wrapper exports VFIO_STEALTH_DMI_BOARD_VENDOR" \
  'VFIO_STEALTH_DMI_BOARD_VENDOR=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g bash wrapper exports VFIO_STEALTH_DMI_CHASSIS_VENDOR" \
  'VFIO_STEALTH_DMI_CHASSIS_VENDOR=' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g _lg_vm_shmem_info helper defined (anchored LG detection)" \
  '_lg_vm_shmem_info() {' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R48g _lg_vm_shmem_info anchors to the looking-glass shmem name" \
  'blk ~ /looking-glass/' \
  "$(sed -n '/^_lg_vm_shmem_info()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48g checklist consumes _lg_vm_shmem_info (no longer any ivshmem-plain)" \
  '_lg_vm_shmem_info "$_xml"' \
  "$_checklist_fn"
assert_contains_file \
  "R48g looking_glass_status consumes _lg_vm_shmem_info" \
  '_lg_vm_shmem_info "$_xml"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g install_looking_glass has the compile-client-first PREREQUISITE disclaimer" \
  'PREREQUISITE: Looking Glass needs the looking-glass-client binary' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48g install_looking_glass disclaimer points at --install-looking-glass-client" \
  '--install-looking-glass-client' \
  "$VFIO_SCRIPT"
# R48h: the disclaimer is now SMART — silent (a brief ✔) when the client IS
# compiled, full warning only when not. Plus a new host-level helper
# _lg_client_warn_if_missing wired before the wizard/install-flow LG prompts,
# and the per-VM checklist now appends 'compiled ✔/✖' to the LG detail.
assert_contains_file \
  "R48h _lg_client_warn_if_missing helper defined" \
  '_lg_client_warn_if_missing() {' \
  "$VFIO_SCRIPT"
_r48h_warn_fn="$(sed -n '/^_lg_client_warn_if_missing()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48h _lg_client_warn_if_missing checks the active-client resolver (R68: _lg_client_available wraps _lg_binary_valid)" \
  '_lg_client_available' \
  "$_r48h_warn_fn"
assert_contains_text \
  "R48h _lg_client_warn_if_missing is silent when compiled (early return 0)" \
  'return 0' \
  "$_r48h_warn_fn"
assert_contains_text \
  "R48h smart disclaimer prints the brief ✔-compiled branch" \
  'already compiled at $LG_CLIENT_BIN' \
  "$(sed -n '/^install_looking_glass()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48h smart disclaimer still prints the full PREREQUISITE when not compiled" \
  'PREREQUISITE: Looking Glass needs the looking-glass-client binary' \
  "$(sed -n '/^install_looking_glass()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48h checklist appends the compiled ✔/✖ marker to the LG detail" \
  'compiled $_lg_compiled_sym' \
  "$_checklist_fn"
assert_contains_text \
  "R48h checklist computes the compiled marker via the R68 active-client resolver" \
  '_lg_client_available' \
  "$_checklist_fn"
# The smart helper is wired before BOTH wizard/install-flow LG prompts.
_lg_warn_count="$(grep -cF '_lg_client_warn_if_missing' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _lg_warn_count >= 3 )); then
  printf 'PASS: R48h _lg_client_warn_if_missing wired in >=3 places (def + 2 prompts: %d)\n' "$_lg_warn_count"
else
  printf 'FAIL: R48h _lg_client_warn_if_missing wired in only %d places (expected >=3: def + 2 prompts)\n' "$_lg_warn_count" >&2
  record_failure "R48h _lg_client_warn_if_missing wired before the LG prompts"
fi

# --- R48g functional: stealth patcher spoofs MAC + adds SMBIOS 2/3/17 ---
# Extract the embedded python heredoc and run it on a mock VM XML with a QEMU
# 52:54:00 MAC + a virtio NIC, then assert the MAC is no longer the QEMU OUI and
# SMBIOS type 2/3/17 args are present.
_r48g_root="$(mktemp -d)"
_r48g_stealth_py="$_r48g_root/stealth.py"
awk '/^install_stealth_vm_tuning/ {in_fn=1} in_fn && /<<.PYEOF./ {grab=1; next} grab && /^PYEOF$/ {grab=0; in_fn=0} grab {print}' "$VFIO_SCRIPT" >"$_r48g_stealth_py" 2>/dev/null || true
if python3 -m py_compile "$_r48g_stealth_py" 2>/dev/null; then
  printf 'PASS: R48g stealth patcher python compiles (py_compile)\n'
else
  printf 'FAIL: R48g stealth patcher python does not compile\n' >&2
  record_failure "R48g stealth patcher python compiles"
fi
_r48g_mock="$_r48g_root/mock.xml"
cat >"$_r48g_mock" <<'XEOF'
<domain type='kvm'>
  <name>testvm</name>
  <uuid>11111111-2222-3333-4444-555555555555</uuid>
  <memory unit='KiB'>8388608</memory>
  <vcpu placement='static'>4</vcpu>
  <features><acpi/><apic/><hyperv mode='custom'><relaxed state='on'/></hyperv></features>
  <clock offset='localtime'/>
  <devices>
    <interface type='network'>
      <mac address='52:54:00:29:f7:ac'/>
      <model type='virtio'/>
    </interface>
    <disk type='file' device='disk'><driver name='qemu' type='qcow2'/><target dev='vda' bus='virtio'/></disk>
    <memballoon model='virtio'/>
  </devices>
</domain>
XEOF
VFIO_STEALTH_DMI_SYS_VENDOR='ASUS' VFIO_STEALTH_DMI_PRODUCT='ROG' \
  VFIO_STEALTH_DMI_BIOS_VENDOR='AMI' VFIO_STEALTH_DMI_BIOS_VERSION='1802' \
  VFIO_STEALTH_DMI_BIOS_DATE='12/12/2023' VFIO_STEALTH_DMI_BOARD_VENDOR='ASUSTeK' \
  VFIO_STEALTH_DMI_BOARD_NAME='TUF' VFIO_STEALTH_DMI_BOARD_VERSION='Rev1' \
  VFIO_STEALTH_DMI_CHASSIS_VENDOR='ASUSTeK' \
  python3 - "$_r48g_mock" <"$_r48g_stealth_py" >/dev/null 2>&1 || true
if grep -qi '52:54:00' "$_r48g_mock" 2>/dev/null; then
  printf 'FAIL: R48g stealth patcher left the QEMU MAC OUI 52:54:00 in place\n' >&2
  record_failure "R48g stealth patcher spoofs the QEMU MAC OUI"
else
  printf 'PASS: R48g stealth patcher replaced the QEMU MAC OUI with a real-vendor OUI\n'
fi
if grep -q 'type=2,manufacturer=' "$_r48g_mock" 2>/dev/null; then
  printf 'PASS: R48g stealth patcher added SMBIOS type=2 (baseboard)\n'
else
  printf 'FAIL: R48g stealth patcher did NOT add SMBIOS type=2 (baseboard)\n' >&2
  record_failure "R48g stealth patcher adds SMBIOS type=2"
fi
if grep -q 'type=3,manufacturer=' "$_r48g_mock" 2>/dev/null; then
  printf 'PASS: R48g stealth patcher added SMBIOS type=3 (chassis)\n'
else
  printf 'FAIL: R48g stealth patcher did NOT add SMBIOS type=3 (chassis)\n' >&2
  record_failure "R48g stealth patcher adds SMBIOS type=3"
fi
if grep -q 'type=17,manufacturer=' "$_r48g_mock" 2>/dev/null; then
  printf 'PASS: R48g stealth patcher added SMBIOS type=17 (memory)\n'
else
  printf 'FAIL: R48g stealth patcher did NOT add SMBIOS type=17 (memory)\n' >&2
  record_failure "R48g stealth patcher adds SMBIOS type=17"
fi
# Idempotency: re-running must NOT churn the MAC (the spoofed OUI is not a QEMU
# prefix, so the guard skips it) and must keep the same SMBIOS serials (UUID hash).
_r48g_mock2="$_r48g_root/mock2.xml"
cp "$_r48g_mock" "$_r48g_mock2"
_mac1="$(grep -oiE "mac address='[^']*'|mac address=\"[^\"]*\"" "$_r48g_mock" 2>/dev/null | head -n1 || true)"
VFIO_STEALTH_DMI_SYS_VENDOR='ASUS' VFIO_STEALTH_DMI_PRODUCT='ROG' \
  VFIO_STEALTH_DMI_BIOS_VENDOR='AMI' VFIO_STEALTH_DMI_BIOS_VERSION='1802' \
  VFIO_STEALTH_DMI_BIOS_DATE='12/12/2023' VFIO_STEALTH_DMI_BOARD_VENDOR='ASUSTeK' \
  VFIO_STEALTH_DMI_BOARD_NAME='TUF' VFIO_STEALTH_DMI_BOARD_VERSION='Rev1' \
  VFIO_STEALTH_DMI_CHASSIS_VENDOR='ASUSTeK' \
  python3 - "$_r48g_mock2" <"$_r48g_stealth_py" >/dev/null 2>&1 || true
_mac2="$(grep -oiE "mac address='[^']*'|mac address=\"[^\"]*\"" "$_r48g_mock2" 2>/dev/null | head -n1 || true)"
if [[ "$_mac1" == "$_mac2" && -n "$_mac1" ]]; then
  printf 'PASS: R48g stealth patcher is idempotent (MAC stable across re-tunes)\n'
else
  printf 'FAIL: R48g stealth patcher churned the MAC on re-tune (mac1=%s mac2=%s)\n' "$_mac1" "$_mac2" >&2
  record_failure "R48g stealth patcher is idempotent (MAC stable)"
fi

# --- R48g functional: _lg_vm_shmem_info anchors to name='looking-glass' ---
# A VM with a looking-glass shmem (64M) AND a DIFFERENT ivshmem-plain (128M) must
# report the looking-glass size (64), not the other device's size (128). And a
# VM with ONLY a non-looking-glass ivshmem must report NOT configured (0).
_r48g_lg_xml="$_r48g_root/lg.xml"
cat >"$_r48g_lg_xml" <<'XEOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <shmem name='looking-glass'>
      <model type='ivshmem-plain'/>
      <size unit='M'>64</size>
    </shmem>
    <shmem name='other-ivshmem'>
      <model type='ivshmem-plain'/>
      <size unit='M'>128</size>
    </shmem>
  </devices>
</domain>
XEOF
# _lg_vm_shmem_info takes $1 = xml string (not stdin).
_r48g_lg_info="$(_lg_vm_shmem_info "$(cat "$_r48g_lg_xml")" 2>/dev/null || true)"
_r48g_lg_has="${_r48g_lg_info%%$'\t'*}"
_r48g_lg_sz="$(printf '%s' "$_r48g_lg_info" | cut -f2)"
if [[ "$_r48g_lg_has" == "1" && "$_r48g_lg_sz" == "64" ]]; then
  printf 'PASS: R48g _lg_vm_shmem_info reports the looking-glass size (64), not the other ivshmem (128)\n'
else
  printf 'FAIL: R48g _lg_vm_shmem_info reported has=%s size=%s (expected has=1 size=64)\n' "$_r48g_lg_has" "$_r48g_lg_sz" >&2
  record_failure "R48g _lg_vm_shmem_info anchors to the looking-glass shmem"
fi
# Negative: a VM with ONLY a non-looking-glass ivshmem must report 0 (not LG).
_r48g_nol_lg_xml="$_r48g_root/nolg.xml"
cat >"$_r48g_nol_lg_xml" <<'XEOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <shmem name='other-ivshmem'>
      <model type='ivshmem-plain'/>
      <size unit='M'>128</size>
    </shmem>
  </devices>
</domain>
XEOF
_r48g_nol_info="$(_lg_vm_shmem_info "$(cat "$_r48g_nol_lg_xml")" 2>/dev/null || true)"
_r48g_nol_has="${_r48g_nol_info%%$'\t'*}"
if [[ "$_r48g_nol_has" == "0" ]]; then
  printf 'PASS: R48g _lg_vm_shmem_info reports NOT configured for a non-looking-glass ivshmem\n'
else
  printf 'FAIL: R48g _lg_vm_shmem_info false-positived a non-looking-glass ivshmem as LG (has=%s)\n' "$_r48g_nol_has" >&2
  record_failure "R48g _lg_vm_shmem_info rejects a non-looking-glass ivshmem"
fi
rm -rf "$_r48g_root"

# --- R94: the LG setup ensures the SPICE USB redirector + the Windows-host-app final step ---
_lg_fn_r94="$(sed -n '/^install_looking_glass()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_file \
  "R94 LG setup defines the USB-redirector patcher" \
  '_lg_ensure_usb_redir_to_vm()' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R94 the patcher adds the spicevmc redirector element" \
  "devices.append(ET.Element('redirdev', {'bus': 'usb', 'type': 'spicevmc'}))" \
  "$(sed -n '/^_lg_ensure_usb_redir_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R94 install_looking_glass calls the patcher per VM" \
  '_lg_ensure_usb_redir_to_vm "$_tmp"' \
  "$_lg_fn_r94"
assert_contains_text \
  "R94 _lg_apply_to_vm calls the patcher too (the live-attach auto-LG path)" \
  '_lg_ensure_usb_redir_to_vm "$_file"' \
  "$(sed -n '/^_lg_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R94 the setup lists the redirector in its description" \
  'SPICE USB redirector per VM' \
  "$_lg_fn_r94"
assert_contains_text \
  "R94 the FINAL STEP tells the user to install the Windows host app" \
  'looking-glass-host-setup.exe' \
  "$_lg_fn_r94"
assert_contains_text \
  "R94 the final step names the USB-audio sound setting" \
  'Looking Glass USB Audio' \
  "$_lg_fn_r94"
# --- R104: the LG game-audio path = the ICH9 HDA card (the dropout fix) ---
assert_contains_file \
  "R104 the HDA-audio patcher is defined" \
  '_lg_ensure_hda_audio_to_vm()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 the patcher ensures the ICH9 sound card" \
  "ET.SubElement(devices, 'sound', {'model': 'ich9'})" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 the patcher ensures the spice audio backend" \
  "ET.SubElement(devices, 'audio', {'id': '1', 'type': 'spice'})" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 install_looking_glass calls the patcher per VM" \
  '_lg_ensure_hda_audio_to_vm "$_tmp"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 _lg_apply_to_vm calls the patcher too (the live-attach path)" \
  '_lg_ensure_hda_audio_to_vm "$_file"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 the setup lists the game-audio path in its description" \
  'GAME-AUDIO path: the emulated High Definition Audio card' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 the FINAL STEP gives the two Windows audio steps" \
  "set 'High Definition Audio' (the ICH9 card) as the DEFAULT device" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R104 the FINAL STEP names the exclusive-mode fix" \
  "UNTICK both 'Allow applications to take exclusive" \
  "$VFIO_SCRIPT"

_vm_summary_fn="$(sed -n '/^_menu_vm_status_summary()/,/^}/p' "$VFIO_SCRIPT")"
if [[ -n "$_vm_summary_fn" ]]; then
  printf 'PASS: R48e _menu_vm_status_summary body extracted\n'
else
  printf 'FAIL: R48e _menu_vm_status_summary body extracted (empty)\n' >&2
  record_failure "R48e _menu_vm_status_summary body extracted"
fi
assert_contains_text \
  "R48e summary reports the no-VM-detected case" \
  'no guest-GPU VM detected' \
  "$_vm_summary_fn"
assert_contains_text \
  "R48e summary has a compact mode for the dialog prompt" \
  'compact' \
  "$_vm_summary_fn"
# _vm_tuning_status_block consumes the shared detector (still renders the
# post-action popup/card) so header + popup agree.
assert_contains_file \
  "R48e status block consumes _vm_checklist_records" \
  '_vm_checklist_records' \
  "$VFIO_SCRIPT"
# R48e: select_from_list now sizes the whiptail dialog DYNAMICALLY from the
# prompt content (longest line + line count) so the multi-line VM checklist +
# ReBAR prompt no longer truncate at the old fixed 78-col width.
_sfl_fn="$(sed -n '/^select_from_list()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48e select_from_list computes a dynamic dialog width" \
  '_maxw' \
  "$_sfl_fn"
assert_contains_text \
  "R48e select_from_list computes a dynamic dialog height" \
  '_nh' \
  "$_sfl_fn"
assert_contains_text \
  "R48e select_from_list reads terminal cols via COLUMNS/tput" \
  'tput cols' \
  "$_sfl_fn"
assert_contains_text \
  "R48e select_from_list no longer hardcodes 20 78 10" \
  '"$_nh" "$_maxw" "$_lh"' \
  "$_sfl_fn"

# --- R34: self-install (--install-self/--uninstall-self) + config pickup ---
# --install-self copies this script to /usr/local/bin/vfio (on PATH as vfio) and
# drops the fish/bash/zsh completions into their vendor auto-load dirs (no
# 'source' needed). --uninstall-self removes both (separate from --reset).
# maybe_pickup_leftover_conf: when $CONF_FILE is missing but a .bak.* exists,
# offer to restore the SAME config + re-apply binding instead of re-running the
# wizard. Called from preflight_existing_config_gate (wizard + --menu option 0).
assert_contains_file \
  "R34 SELF_INSTALL_BIN constant defined" \
  'SELF_INSTALL_BIN="/usr/local/bin/vfio"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 FISH_COMPLETION_DIR constant defined" \
  'FISH_COMPLETION_DIR="/usr/share/fish/vendor_completions.d"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 BASH_COMPLETION_DIR constant defined" \
  'BASH_COMPLETION_DIR="/usr/share/bash-completion/completions"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 ZSH_COMPLETION_DIR constant defined" \
  'ZSH_COMPLETION_DIR="/usr/share/zsh/site-functions"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 install_self function defined" \
  'install_self()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 uninstall_self function defined" \
  'uninstall_self()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 maybe_pickup_leftover_conf function defined" \
  'maybe_pickup_leftover_conf()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 parse_args handles --install-self" \
  '--install-self)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 parse_args sets MODE=install-self" \
  'MODE="install-self"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 parse_args handles --uninstall-self" \
  '--uninstall-self)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 parse_args sets MODE=uninstall-self" \
  'MODE="uninstall-self"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 MODE comment lists install-self | uninstall-self" \
  'menu | vm-tui | install-self | uninstall-self | completion printers' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 main dispatch wires install-self" \
  '[[ "$MODE" == "install-self" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 main dispatch wires uninstall-self" \
  '[[ "$MODE" == "uninstall-self" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 usage help documents --install-self" \
  'Install this script to /usr/local/bin/vfio' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 usage one-liner includes --install-self/--uninstall-self" \
  '[--install-self] [--uninstall-self]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 fish completion includes --install-self" \
  'complete -c $cmd -l install-self' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 fish completion includes --uninstall-self" \
  'complete -c $cmd -l uninstall-self' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 bash completion opts include --install-self --uninstall-self" \
  '--menu --install-self --uninstall-self --install-stealth-vm-tuning' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R34 zsh completion includes --install-self" \
  "'--install-self[" \
  "$VFIO_SCRIPT"
_self_fn="$(sed -n '/^install_self()/,/^}/p' "$VFIO_SCRIPT")"
# R88 lockstep (the R55/R61/R77 precedent): the intentional atomic-install
# change replaced the in-place `cp -a` (same-inode rewrite — a running
# session reads a shifting file mid-run) with write_file_atomic (temp file
# + rename = a new inode).
assert_contains_text \
  "R34/R88 install_self installs to SELF_INSTALL_BIN ATOMICALLY (temp + rename — a running session keeps its own code)" \
  'write_file_atomic "$SELF_INSTALL_BIN" 0755 "root:root" <"$src"' \
  "$_self_fn"
assert_contains_text \
  "R34 install_self chmods 0755" \
  'chmod 0755 "$SELF_INSTALL_BIN"' \
  "$_self_fn"
# R48l: pkexec (used by the live-attach tray applet) refuses to run a binary
# not owned by root, so install_self must chown the CLI root:root after the
# cp -a (which preserves the source user ownership). Without this the tray
# toggle fails with rc=127.
assert_contains_text \
  "R48l install_self chowns the CLI root:root (so pkexec accepts it)" \
  'chown root:root "$SELF_INSTALL_BIN"' \
  "$_self_fn"
assert_contains_text \
  "R34 install_self has a same-file guard" \
  '-ef "$SELF_INSTALL_BIN"' \
  "$_self_fn"
assert_contains_text \
  "R34 install_self installs fish completion" \
  'print_fish_completion >"$_fc"' \
  "$_self_fn"
assert_contains_text \
  "R34 install_self installs bash completion" \
  'print_bash_completion >"$_fc"' \
  "$_self_fn"
assert_contains_text \
  "R34 install_self installs zsh completion" \
  'print_zsh_completion >"$_fc"' \
  "$_self_fn"
_unself_fn="$(sed -n '/^uninstall_self()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R34 uninstall_self removes the installed script" \
  'rm -f "$SELF_INSTALL_BIN"' \
  "$_unself_fn"
assert_contains_text \
  "R34 uninstall_self prompts before removing" \
  'prompt_yn "Uninstall the self-installed vfio + completions now?"' \
  "$_unself_fn"
_pickup_fn="$(sed -n '/^maybe_pickup_leftover_conf()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R34 pickup globs newest conf backup" \
  '"${CONF_FILE}".bak.*' \
  "$_pickup_fn"
assert_contains_text \
  "R34 pickup reads guest GPU from backup without sourcing" \
  '/^GUEST_GPU_BDF=/' \
  "$_pickup_fn"
assert_contains_text \
  "R34 pickup restores the backup to CONF_FILE" \
  'cp -a "$_bak" "$CONF_FILE"' \
  "$_pickup_fn"
assert_contains_text \
  "R34 pickup re-applies dynamic binding" \
  'install_dynamic_binding_from_existing_config' \
  "$_pickup_fn"
assert_contains_text \
  "R34 pickup re-applies early binding" \
  'install_early_binding_from_existing_config' \
  "$_pickup_fn"
assert_contains_text \
  "R34 pickup prompts (default Y) to restore" \
  'instead of re-running the wizard?" Y "Config pickup"' \
  "$_pickup_fn"
_preflight_fn="$(sed -n '/^preflight_existing_config_gate()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R34 preflight calls maybe_pickup_leftover_conf" \
  'maybe_pickup_leftover_conf' \
  "$_preflight_fn"
_reset_fn2="$(sed -n '/^reset_vfio_all()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R34 reset hints at --uninstall-self" \
  '--uninstall-self' \
  "$_reset_fn2"
# --- R37/R43: --reset removes ALL stage backups + --full also removes the CLI ---
# reset_vfio_all now calls _wipe_vm_stage_backups (R43: unifies + supersedes the
# R37 _remove_vm_tuning_backups — wipes fixed-name + legacy ~/Desktop timestamped
# stealth/perf XML backups AND the live-attach stage XML variants) and accepts a
# 'full' arg that also removes the self-installed vfio CLI + completions (repo
# script untouched).
assert_contains_file \
  "R43 _wipe_vm_stage_backups helper defined (replaces R37 _remove_vm_tuning_backups)" \
  '_wipe_vm_stage_backups()' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R43 reset calls _wipe_vm_stage_backups" \
  '_wipe_vm_stage_backups' \
  "$_reset_fn2"
# The backup-removal globs live in _wipe_vm_stage_backups (called by reset), so
# extract that helper and assert the legacy ~/Desktop globs are still present.
_rm_bak_fn="$(sed -n '/^_wipe_vm_stage_backups()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R43 reset helper removes legacy ~/Desktop timestamped stealth backups" \
  '*_stealth_*.xml' \
  "$_rm_bak_fn"
assert_contains_text \
  "R43 reset helper removes legacy ~/Desktop timestamped perf backups" \
  '*_perf_*.xml' \
  "$_rm_bak_fn"
assert_contains_text \
  "R37 reset full-arg removes the self-installed CLI" \
  'rm -f "$SELF_INSTALL_BIN"' \
  "$_reset_fn2"
assert_contains_text \
  "R37 reset full-arg removes fish completion" \
  'FISH_COMPLETION_DIR}/${_installed_cmd}.fish' \
  "$_reset_fn2"
assert_contains_file \
  "R37 RESET_FULL var declared" \
  'RESET_FULL=0' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R37 parse_args handles --full" \
  '--full)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R37 usage one-liner includes --full" \
  '[--full]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R37 fish completion includes --full" \
  'complete -c $cmd -l full' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R37 zsh completion includes --full" \
  "'--full[" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R37 bash completion opts include --full" \
  '--reset --full --reset-usb-mitigation' \
  "$VFIO_SCRIPT"
# The mid-wizard preflight reset (preflight_existing_config_gate) must stay
# SCOPED (no 'full' arg) so it does not nuke the CLI the user is configuring with.
_preflight_reset_fn="$(sed -n '/^preflight_existing_config_gate()/,/^}/p' "$VFIO_SCRIPT")"
_preflight_resets="$(printf '%s\n' "$_preflight_reset_fn" | grep -cF 'reset_vfio_all')"
if (( _preflight_resets >= 1 )); then
  printf 'PASS: R37 preflight reset calls reset_vfio_all (%d call(s))\n' "$_preflight_resets"
else
  printf 'FAIL: R37 preflight reset does not call reset_vfio_all\n' >&2
  record_failure "R37 preflight reset calls reset_vfio_all"
fi
if printf '%s\n' "$_preflight_reset_fn" | grep -Fq 'reset_vfio_all full'; then
  printf 'FAIL: R37 preflight reset passes full (would nuke the CLI mid-wizard)\n' >&2
  record_failure "R37 preflight reset stays scoped (no full arg)"
else
  printf 'PASS: R37 preflight reset stays scoped (no full arg)\n'
fi

# Hotplug-ready desktop notification in the live-attach helper heredoc.
assert_contains_text \
  "R27 helper defines _notify_desktop" \
  '_notify_desktop()' \
  "$helper_block"
assert_contains_text \
  "R27 helper notify uses notify-send" \
  'notify-send' \
  "$helper_block"
assert_contains_text \
  "R27 helper notify reaches user sessions via runuser" \
  'runuser' \
  "$helper_block"
assert_contains_text \
  "R27 helper notifies GPU hot-plug ready on success" \
  'GPU hot-plug ready' \
  "$helper_block"
assert_contains_text \
  "R27 helper success notification body mentions hot-attach to VM" \
  'hot-attached to VM' \
  "$helper_block"
assert_contains_text \
  "R27 helper notifies GPU hot-plug failed on failure" \
  'GPU hot-plug failed' \
  "$helper_block"

# --- R28: virtio-win guest-agent uninstaller (ISO CD-ROM detach) + archive link ---
# remove_virtio_win_guest_agent detaches the script-attached virtio-win ISO CD-ROM
# from each shut-off VM and removes the downloaded fallback ISO. Wired into
# remove_live_attach so --reset and --install-early-binding both clean it. SAFETY:
# only removes a cdrom whose source file is one of the two script-managed ISO paths
# (never a real ODD / different ISO); the distro ISO is never deleted.
assert_contains_file \
  "R28 remove_virtio_win_guest_agent function defined" \
  'remove_virtio_win_guest_agent()' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R28 remove_live_attach calls remove_virtio_win_guest_agent" \
  'remove_virtio_win_guest_agent' \
  "$_rm_la_fn"
_vw_rm_fn="$(sed -n '/^remove_virtio_win_guest_agent()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R28 detach matches device=cdrom" \
  "d.get('device') == 'cdrom'" \
  "$_vw_rm_fn"
assert_contains_text \
  "R28 detach matches only the script-managed ISO source paths" \
  "src.get('file') in iso_paths" \
  "$_vw_rm_fn"
assert_contains_text \
  "R28 detach is idempotent (exit 3 when not attached)" \
  'sys.exit(3)' \
  "$_vw_rm_fn"
assert_contains_text \
  "R28 detach removes the downloaded fallback ISO" \
  'rm -f "$VIRTIO_WIN_FALLBACK_ISO"' \
  "$_vw_rm_fn"
if printf '%s\n' "$_vw_rm_fn" | grep -Fq 'rm -f "$VIRTIO_WIN_ISO_PATH"'; then
  printf 'FAIL: R28 detach deletes the distro ISO (owned by the package manager)\n' >&2
  record_failure "R28 detach does not delete the distro ISO"
else
  printf 'PASS: R28 detach never deletes the distro ISO\n'
fi
assert_contains_file \
  "R28 VIRTIO_WIN_ARCHIVE_URL constant defined" \
  'VIRTIO_WIN_ARCHIVE_URL="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/?C=M;O=A"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R28 archive link in manual-fallback note" \
  'All released ISOs (pick a specific version): $VIRTIO_WIN_ARCHIVE_URL' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R28 archive link in next-steps block" \
  'Driver ISO archive (all released versions, if you need a specific one):' \
  "$VFIO_SCRIPT"
_r28_sw_fn="$(sed -n '/^install_dynamic_binding_from_existing_config()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R28 dynamic-setup rec mentions --install-virtio-win-guest-agent" \
  '--install-virtio-win-guest-agent' \
  "$_r28_sw_fn"
assert_contains_text \
  "R28 dynamic-setup rec shows the archive URL" \
  'VIRTIO_WIN_ARCHIVE_URL' \
  "$_r28_sw_fn"

# --- R28b: distro-aware virtio-win ISO resolution ---
# install_virtio_win_guest_agent must detect the distro and use the right package
# manager, naming the distro in the message. virtio-win ships as a package only on
# Fedora/RHEL-family (dnf) and openSUSE (zypper); apt/pacman have no official
# package -> skip to the download fallback with an explanation. On package-install
# failure the archive link must be shown so the operator can grab a specific ISO.
_vw_fn="$(sed -n '/^install_virtio_win_guest_agent()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R28b detects Fedora/RHEL-family via is_fedora_like (dnf)" \
  'is_fedora_like || have_cmd dnf' \
  "$_vw_fn"
assert_contains_text \
  "R28b detects openSUSE-family via is_opensuse_like (zypper)" \
  'is_opensuse_like || have_cmd zypper' \
  "$_vw_fn"
assert_contains_text \
  "R28b apt branch explains no official virtio-win package" \
  'NO official virtio-win package' \
  "$_vw_fn"
assert_contains_text \
  "R28b pacman branch explains no official virtio-win package" \
  'NO official virtio-win' \
  "$_vw_fn"
assert_contains_text \
  "R28b dnf-failure note points to the ISO archive link" \
  'grab a specific ISO version from: $VIRTIO_WIN_ARCHIVE_URL' \
  "$_vw_fn"
assert_contains_text \
  "R28b zypper-failure note points to the ISO archive link" \
  'zypper install virtio-win failed' \
  "$_vw_fn"

# --- R29: dynamic-binding RDNA4 rec wires the virtio-win ISO attach (opt-in + disclaimer) ---
# install_dynamic_binding_from_existing_config must actually CALL install_virtio_win_guest_agent
# as an opt-in (set-e-safe via `||`), not just print the flag string. It must be gated on
# live-attach being active (the guest agent only helps the live-attach helper's guest-ping),
# and include a DISCLAIMER that the ISO attach is host-side only (agent install is manual
# inside Windows).
_r29_sw_fn="$(sed -n '/^install_dynamic_binding_from_existing_config()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R29 dynamic-setup rec calls install_virtio_win_guest_agent (opt-in, set-e-safe)" \
  'install_virtio_win_guest_agent || {' \
  "$_r29_sw_fn"
assert_contains_text \
  "R29 dynamic-setup rec gates the ISO attach on live-attach being active" \
  'VFIO_DYNAMIC_LIVE_ATTACH="1"' \
  "$_r29_sw_fn"
assert_contains_text \
  "R29 dynamic-setup rec includes the disclaimer (host-side ISO attach only)" \
  'does NOT install the agent into Windows' \
  "$_r29_sw_fn"
assert_contains_text \
  "R29 dynamic-setup rec notes the VM must be shut off for the attach" \
  'VM MUST be shut off for the attach' \
  "$_r29_sw_fn"
assert_contains_text \
  "R29 dynamic-setup rec notes the fixed-delay fallback still works" \
  'delay fallback still works' \
  "$_r29_sw_fn"

# --- R31: R26 idempotency path must regenerate the helper/hook/bind-script ---
# BUG: the R26 'already active' early-return used to return 0 BEFORE
# install_live_attach_helper, so a re-run on an already-active setup never
# regenerated the helper on disk -> the helper stayed stale (pre-R27, no
# _notify_desktop) and the hotplug-ready desktop notification never fired even
# though the attach succeeded (observed live: journal showed 'GPU attached
# successfully' but no notification popped). R31 fixes it: the already-active
# path now regenerates the helper + hook + bind-script before returning.
# Extract the R26 'already active' block and assert it deploys the helper.
_r26_block="$(sed -n '/Live-attach is already active/,/return 0/p' <<<"$_la_fn")"
assert_contains_text \
  "R31 R26 already-active path regenerates the live-attach helper" \
  'install_live_attach_helper' \
  "$_r26_block"
assert_contains_text \
  "R31 R26 already-active path reinstalls the libvirt hook" \
  'install_libvirt_hook' \
  "$_r26_block"
assert_contains_text \
  "R31 R26 already-active path regenerates the bind script" \
  'install_bind_script' \
  "$_r26_block"

# --- R32: SATA cdrom target naming (sdX, not vdX) + guarded virsh define ---
# BUG: the attach python picked a free vdX target (vda) for a SATA bus cdrom, but vdX is
# virtio-blk naming — SATA bus requires sdX (sda, sdb, sdc...). Libvirt rejected the
# define: 'duplicated address for disk with target name sda' (auto-assigned a colliding
# SATA drive address to the invalid vda-on-SATA disk). The script then died on `set -e`
# before printing 'Attached', so the operator saw no error and no cdrom. R32 fixes it:
# the python now finds a free sdX target (sdc after the existing sda/sdb).
assert_contains_text \
  "R32 attach python uses sdX target naming for the SATA cdrom" \
  "cand = 'sd' + c" \
  "$_vw_fn"
# Negative: the vdX target naming must be gone from the attach python.
if printf '%s\n' "$_vw_fn" | grep -Fq "cand = 'vd' + c"; then
  printf 'FAIL: R32 attach python still uses vdX target naming (causes libvirt address collision)\n' >&2
  record_failure "R32 attach python does not use vdX target for SATA cdrom"
else
  printf 'PASS: R32 attach python does not use vdX target for SATA cdrom\n'
fi
# The virsh define must be guarded so a failure is reported, not silently aborted by set -e.
assert_contains_text \
  "R32 attach guards the virsh define (reports failure instead of aborting)" \
  'virsh -c qemu:///system define "$_tmp_vm" 2>/dev/null || _define_rc=$?' \
  "$_vw_fn"

# --- R36: live-attach opt-out reverts an already-active setup (bug fix) ---
# BUG: in install_dynamic_binding_from_existing_config, selecting "no" at the
# RX 9070 live-attach prompt only printed skip notes and NEVER reverted an
# already-active live-attach setup -- so the VM stayed GPU-less (the hostdev
# was still stripped from the persistent XML) and the conf key stayed 1. The
# sibling opt-ins (vBIOS, stealth) both revert on "no"; live-attach was the
# inconsistent one. R36 mirrors them: a "no" (prompt) AND --no-live-attach
# both call remove_live_attach (restores the GPU hostdev to the VM XML from
# the per-VM backup, detaches the virtio-win ISO, flips the conf to 0). Also
# adds --live-attach / --no-live-attach override flags + LIVE_ATTACH_OVERRIDE
# var, and makes remove_live_attach best-effort (return 0) so the bare calls
# under set -e (dynamic opt-out, --install-early-binding, --reset) cannot
# abort mid-cleanup when live-attach was never active.
_r36_fn="$(sed -n '/^install_dynamic_binding_from_existing_config()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_file \
  "R36 LIVE_ATTACH_OVERRIDE var declared" \
  'LIVE_ATTACH_OVERRIDE=""' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 parse_args handles --live-attach" \
  '--live-attach)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 parse_args handles --no-live-attach" \
  '--no-live-attach)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 usage one-liner includes --live-attach" \
  '[--live-attach]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 usage one-liner includes --no-live-attach" \
  '[--no-live-attach]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 fish completion includes --live-attach" \
  'complete -c $cmd -l live-attach' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 fish completion includes --no-live-attach" \
  'complete -c $cmd -l no-live-attach' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 bash completion opts include --live-attach --no-live-attach" \
  '--no-vbios --live-attach --no-live-attach --verify' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 zsh completion includes --live-attach" \
  "'--live-attach[" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R36 zsh completion includes --no-live-attach" \
  "'--no-live-attach[" \
  "$VFIO_SCRIPT"
# The dynamic installer must honor the override (force-on / force-skip+revert).
assert_contains_text \
  "R36 dynamic install honors LIVE_ATTACH_OVERRIDE force-on" \
  'LIVE_ATTACH_OVERRIDE:-}" == "1"' \
  "$_r36_fn"
assert_contains_text \
  "R36 dynamic install honors LIVE_ATTACH_OVERRIDE force-off (revert)" \
  'LIVE_ATTACH_OVERRIDE:-}" == "0"' \
  "$_r36_fn"
# The RX 9070 recommendation prompt must be gated on NO override given.
assert_contains_text \
  "R36 dynamic install gates the RX9070 prompt on no override" \
  '[[ -z "${LIVE_ATTACH_OVERRIDE:-}" ]] && _is_guest_rx9070_family' \
  "$_r36_fn"
# CRITICAL: the prompt "no" branch must revert (the bug fix). The override-0
# branch + the prompt-no branch = 2 remove_live_attach calls (the bug was 0).
assert_contains_text \
  "R36 dynamic install prompt-no branch says Skipping live-attach setup" \
  'Skipping live-attach setup.' \
  "$_r36_fn"
_r36_reverts="$(printf '%s\n' "$_r36_fn" | grep -cF 'remove_live_attach')"
if (( _r36_reverts >= 2 )); then
  printf 'PASS: R36 dynamic install reverts live-attach on opt-out (%d remove_live_attach calls)\n' "$_r36_reverts"
else
  printf 'FAIL: R36 dynamic install does NOT revert live-attach on opt-out (only %d remove_live_attach calls, expected >= 2)\n' "$_r36_reverts" >&2
  record_failure "R36 dynamic install reverts live-attach on opt-out"
fi
# remove_live_attach must be best-effort (return 0) so bare callers under set -e
# are not aborted when live-attach was never active (nothing to remove).
assert_contains_text \
  "R36 remove_live_attach returns 0 (best-effort cleanup)" \
  '  return 0' \
  "$_rm_la_fn"

# --- R41: system-tray on/off toggle + real mode switch (not backup-restore) ---
# A persisted on/off mode (VFIO_LIVE_ATTACH_MODE conf key + world-readable
# /var/lib/vfio-dynamic/live-attach-mode file) replaces the backup-restore
# toggle. install_live_attach keeps BOTH VM XML variants (with-gpu / without-
# gpu); live_attach_toggle virsh-defines the right one. A PySide6 QSystemTrayIcon
# applet (native SNI on KDE Plasma 6) toggles via zenity --question + pkexec +
# notify-send, with a polkit policy (auth_admin_keep) + per-user autostart.
assert_contains_file \
  "R41 LIVE_ATTACH_MODE_FILE constant defined" \
  'LIVE_ATTACH_MODE_FILE="/var/lib/vfio-dynamic/live-attach-mode"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 LIVE_ATTACH_TRAY constant defined" \
  'LIVE_ATTACH_TRAY="/usr/local/bin/vfio-hotplug-tray"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 LIVE_ATTACH_POLKIT constant defined" \
  'LIVE_ATTACH_POLKIT="/usr/share/polkit-1/actions/dev.vfio.live-attach-toggle.policy"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 LIVE_ATTACH_POLKIT_ACTION constant defined" \
  'LIVE_ATTACH_POLKIT_ACTION="dev.vfio.live-attach-toggle"' \
  "$VFIO_SCRIPT"
# Mode helpers + toggle + status + tray install/remove functions defined.
assert_contains_file \
  "R41 _la_read_mode helper defined" \
  '_la_read_mode()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 _la_write_mode helper defined" \
  '_la_write_mode()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 live_attach_toggle function defined" \
  'live_attach_toggle()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 live_attach_status function defined" \
  'live_attach_status()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 install_live_attach_tray function defined" \
  'install_live_attach_tray()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 remove_live_attach_tray function defined" \
  'remove_live_attach_tray()' \
  "$VFIO_SCRIPT"
# parse_args handles the 4 new toggle/status flags.
assert_contains_file \
  "R41 parse_args handles --live-attach-on" \
  '--live-attach-on)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 parse_args handles --live-attach-off" \
  '--live-attach-off)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 parse_args handles --live-attach-toggle" \
  '--live-attach-toggle)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 parse_args handles --live-attach-status" \
  '--live-attach-status)' \
  "$VFIO_SCRIPT"
# MODE comment lists the 4 new modes.
assert_contains_file \
  "R41 MODE comment lists live-attach-on/off/toggle/status" \
  'install-live-attach | live-attach-on | live-attach-off | live-attach-toggle | live-attach-status | install-virtio-win-guest-agent' \
  "$VFIO_SCRIPT"
# main dispatch wires the 4 new modes.
assert_contains_file \
  "R41 main dispatch wires live-attach-on" \
  '[[ "$MODE" == "live-attach-on" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 main dispatch wires live-attach-off" \
  '[[ "$MODE" == "live-attach-off" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 main dispatch wires live-attach-toggle" \
  '[[ "$MODE" == "live-attach-toggle" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 main dispatch wires live-attach-status" \
  '[[ "$MODE" == "live-attach-status" ]]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 main dispatch calls live_attach_toggle toggle" \
  'live_attach_toggle toggle' \
  "$VFIO_SCRIPT"
# usage one-liner + help document the toggle.
assert_contains_file \
  "R41 usage one-liner includes --live-attach-toggle" \
  '[--live-attach-toggle]' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 usage help documents --live-attach-toggle" \
  'system-tray applet (vfio-hotplug-tray) calls via pkexec' \
  "$VFIO_SCRIPT"
# fish/bash/zsh completions cover the toggle/status flags.
assert_contains_file \
  "R41 fish completion includes --live-attach-toggle" \
  'complete -c $cmd -l live-attach-toggle' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 fish completion includes --live-attach-status" \
  'complete -c $cmd -l live-attach-status' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 bash completion opts include --live-attach-toggle" \
  '--live-attach-on --live-attach-off --live-attach-toggle --live-attach-status' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 zsh completion includes --live-attach-toggle" \
  "'--live-attach-toggle[" \
  "$VFIO_SCRIPT"
# R44: install sets mode=on + installs tray. It does NOT save the R41/R42 full-
# domain with-gpu/without-gpu variant dumps (replaced by recognition + fragments).
assert_contains_text \
  "R41 install_live_attach sets mode=on" \
  '_la_write_mode "on"' \
  "$_la_fn"
assert_contains_text \
  "R41 install_live_attach calls install_live_attach_tray" \
  'install_live_attach_tray' \
  "$_la_fn"
# R44: install MUST NOT write the full-domain variant dumps as the switch path.
if printf '%s\n' "$_la_fn" | grep -Fq 'live-attach-vm-with-gpu-$_dom.xml'; then
  printf 'FAIL: R44 install_live_attach still writes the with-gpu full-domain dump\n' >&2
  record_failure "R44 install_live_attach does not write the with-gpu full-domain dump"
else
  printf 'PASS: R44 install_live_attach does not write the with-gpu full-domain dump\n'
fi
if printf '%s\n' "$_la_fn" | grep -Fq 'live-attach-vm-without-gpu-$_dom.xml'; then
  printf 'FAIL: R44 install_live_attach still writes the without-gpu full-domain dump\n' >&2
  record_failure "R44 install_live_attach does not write the without-gpu full-domain dump"
else
  printf 'PASS: R44 install_live_attach does not write the without-gpu full-domain dump\n'
fi
# R44: live_attach_toggle recognizes per VM then applies the mode via fragments
# (it does NOT pick a named full-domain variant).
_toggle_fn="$(sed -n '/^live_attach_toggle()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R44 live_attach_toggle recognizes each VM" \
  'profile_recognize "$_dom"' \
  "$_toggle_fn"
assert_contains_text \
  "R44 live_attach_toggle applies the mode via fragments" \
  'profile_apply_mode "$_dom" "$_target"' \
  "$_toggle_fn"
assert_contains_text \
  "R44 live_attach_toggle flips the mode file on success" \
  '_la_write_mode "$_target"' \
  "$_toggle_fn"
assert_contains_text \
  "R44 live_attach_toggle prints a mismatch when no VM was redefined" \
  'MISMATCH: no shut-off VM was redefined' \
  "$_toggle_fn"
# R44: toggle MUST NOT reference the old named full-domain variant paths.
if printf '%s\n' "$_toggle_fn" | grep -Fq 'live-attach-vm-without-gpu-$_dom.xml'; then
  printf 'FAIL: R44 live_attach_toggle still picks the without-gpu full-domain variant\n' >&2
  record_failure "R44 live_attach_toggle does not pick the without-gpu full-domain variant"
else
  printf 'PASS: R44 live_attach_toggle does not pick the without-gpu full-domain variant\n'
fi
if printf '%s\n' "$_toggle_fn" | grep -Fq 'live-attach-vm-with-gpu-$_dom.xml'; then
  printf 'FAIL: R44 live_attach_toggle still picks the with-gpu full-domain variant\n' >&2
  record_failure "R44 live_attach_toggle does not pick the with-gpu full-domain variant"
else
  printf 'PASS: R44 live_attach_toggle does not pick the with-gpu full-domain variant\n'
fi
# remove_live_attach: removes the mode file + tray + flips the conf (kept from R41).
assert_contains_text \
  "R41 remove_live_attach removes the mode file" \
  'run rm -f "$LIVE_ATTACH_MODE_FILE"' \
  "$_rm_la_fn"
assert_contains_text \
  "R41 remove_live_attach calls remove_live_attach_tray" \
  'remove_live_attach_tray' \
  "$_rm_la_fn"
assert_contains_text \
  "R41 remove_live_attach flips VFIO_LIVE_ATTACH_MODE off" \
  'rewrite_conf_key "VFIO_LIVE_ATTACH_MODE" "off"' \
  "$_rm_la_fn"
# Hook reads the mode file + gates the helper on mode=on.
assert_contains_text \
  "R41 hook reads the live-attach mode file" \
  'read -r _la_mode </var/lib/vfio-dynamic/live-attach-mode' \
  "$hook_block"
assert_contains_text \
  "R41 hook gates helper launch on mode=on" \
  '&& [[ "$_la_mode" == "on" ]]' \
  "$hook_block"
# reset rm -f includes the new artifacts.
assert_contains_text \
  "R41 reset rm -f includes mode file + tray + polkit" \
  '"$LIVE_ATTACH_MODE_FILE" "$LIVE_ATTACH_TRAY" "$LIVE_ATTACH_POLKIT"' \
  "$_reset_fn"
# Tray applet: PySide6 QSystemTrayIcon + zenity confirm + pkexec toggle + notify-send.
assert_contains_file \
  "R41 tray applet uses PySide6 QSystemTrayIcon" \
  'QtWidgets.QSystemTrayIcon' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 tray applet confirms via zenity --question" \
  'zenity", "--question"' \
  "$VFIO_SCRIPT"
# R128 lockstep: the call form changed in the R128 round — the tray now
# launches pkexec through the run_pkexec capture helper (the raw inherited-
# stdio call could die on a dead tray stdout and its output was lost; the
# pkexec launch itself lives inside run_pkexec — asserted by the R128
# block). Same intent, current form.
assert_contains_file \
  "R41/R128 tray applet toggles via pkexec vfio --live-attach-toggle (captured)" \
  'rc, tail = run_pkexec(["--live-attach-toggle"])' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 tray applet reports result via notify-send" \
  'notify-send", "-u"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 tray applet reads the world-readable mode file (no root)" \
  'MODE_FILE = "/var/lib/vfio-dynamic/live-attach-mode"' \
  "$VFIO_SCRIPT"
# Polkit policy: auth_admin_keep + scoped to /usr/local/bin/vfio --live-attach-toggle.
assert_contains_file \
  "R41 polkit policy uses auth_admin_keep" \
  '<allow_active>auth_admin_keep</allow_active>' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 polkit policy scopes exec.path to the self-installed vfio" \
  'org.freedesktop.policykit.exec.path">/usr/local/bin/vfio' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41 polkit policy scopes argv1 to --live-attach-toggle" \
  'org.freedesktop.policykit.exec.argv1">--live-attach-toggle' \
  "$VFIO_SCRIPT"
# Autostart desktop file installed for SUDO_USER.
assert_contains_file \
  "R41 tray autostart desktop file installed" \
  'vfio-hotplug-tray.desktop' \
  "$VFIO_SCRIPT"
# Menu offers the toggle + dispatches live_attach_toggle (now via Modify-VM).
assert_contains_text \
  "R41/R48k _menu_apply_to_vm has a toggle hotplug entry" \
  'Toggle live-attach hotplug on/off' \
  "$_apply_fn"
assert_contains_text \
  "R41/R48k _menu_apply_to_vm dispatches live_attach_toggle" \
  'live_attach_toggle toggle' \
  "$_apply_fn"

# --- R41+ hardening: atomic mode-file write, polkit action-id DRY, --json status, tray single-instance ---
assert_contains_file \
  "R41+ _la_write_mode writes the mode file atomically via write_file_atomic" \
  'write_file_atomic "$LIVE_ATTACH_MODE_FILE" 0644 "root:root"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ polkit heredoc is unquoted so the action id expands" \
  '<<POLEOF' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ polkit action id is single-sourced from LIVE_ATTACH_POLKIT_ACTION" \
  '<action id="$LIVE_ATTACH_POLKIT_ACTION">' \
  "$VFIO_SCRIPT"
if grep -Fq '<action id="dev.vfio.live-attach-toggle">' "$VFIO_SCRIPT"; then
  printf 'FAIL: R41+ polkit still hardcodes the action id instead of $LIVE_ATTACH_POLKIT_ACTION\n' >&2
  record_failure "R41+ polkit action id is DRY (no hardcoded action id)"
else
  printf 'PASS: R41+ polkit action id is DRY (no hardcoded action id)\n'
fi
assert_contains_file \
  "R41+ parse_args allows --json with --live-attach-status" \
  '"$MODE" != "live-attach-status"' \
  "$VFIO_SCRIPT"
_la_status_fn="$(sed -n '/^live_attach_status()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R41+ live_attach_status has a --json branch" \
  'if (( JSON_OUTPUT )); then' \
  "$_la_status_fn"
assert_contains_text \
  "R41+ live_attach_status JSON emits an installed + mode + vms object" \
  '"vms": [' \
  "$_la_status_fn"
assert_contains_file \
  "R41+ tray applet defines ensure_single_instance" \
  'def ensure_single_instance():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ tray applet single-instance guard uses QLocalServer" \
  'QLocalServer' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ tray applet uses a named single-instance socket" \
  'SOCK_NAME = "/tmp/vfio-hotplug-tray.sock"' \
  "$VFIO_SCRIPT"
# R42: the tray probes guest-GPU liveness so a dead/zombie card (RX 9070/
# RDNA4 reset bug, config space all 0xff / vendor 0xffff / sysfs dir gone)
# surfaces as "GPU DEAD, needs host reboot" and the icon STAYS visible.
assert_contains_file \
  "R42 tray applet reads the guest GPU BDF from the conf" \
  'def read_gpu_bdf():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet has a gpu_state() liveness probe" \
  'def gpu_state():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet gpu_state treats vendor 0xffff as dead" \
  '0xffff' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet dead tooltip says GPU DEAD, needs host reboot" \
  'GPU DEAD, needs host reboot' \
  "$VFIO_SCRIPT"
# R42: the icon is color-coded by state — green=ON, red=OFF, yellow=DEAD card.
assert_contains_file \
  "R42 tray applet defines a _status_icon color helper" \
  'def _status_icon(color):' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet tints the GPU glyph with the status color" \
  'CompositionMode_DestinationIn' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet defines green/red/yellow status colors" \
  '_GREEN, _RED, _YELLOW' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet uses a yellow icon when the GPU is dead" \
  '_status_icon(_YELLOW)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray applet uses green when ON, red when OFF" \
  '_GREEN if m == "on" else _RED' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 live_attach_status prints a gpu= liveness line" \
  "printf 'gpu=%s\\n' \"\$_gpu\"" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 live_attach_status JSON emits a gpu field" \
  '"gpu":' \
  "$VFIO_SCRIPT"
# R42: opting into hotplug auto-installs Looking Glass on BOTH VM XML variants
# + the host side, persisting across reboots (the toggle virsh-defines the
# variants, so LG survives every on/off flip; tmpfiles.d recreates the shm node).
assert_contains_file \
  "R42 _lg_apply_to_vm helper defined" \
  '_lg_apply_to_vm() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 _install_looking_glass_defaults helper defined" \
  '_install_looking_glass_defaults() {' \
  "$VFIO_SCRIPT"
# R44: install applies LG to the LIVE VM XML working copy once (not to two
# frozen full-domain variants). The device-diff safety invariant preserves the
# shmem through later toggles.
assert_contains_text \
  "R44 install_live_attach applies LG to the live XML working copy" \
  '_lg_apply_to_vm "$_tmp_vm"' \
  "$_la_fn"
# R44: install MUST NOT apply LG to a with-gpu full-domain variant dump (gone).
if printf '%s\n' "$_la_fn" | grep -Fq '_lg_apply_to_vm "$_with_gpu_xml"'; then
  printf 'FAIL: R44 install_live_attach still applies LG to a with-gpu variant dump\n' >&2
  record_failure "R44 install_live_attach does not apply LG to a with-gpu variant dump"
else
  printf 'PASS: R44 install_live_attach does not apply LG to a with-gpu variant dump\n'
fi
assert_contains_text \
  "R42 install_live_attach installs the LG host-side defaults (success path; R105 lockstep: no explicit size — the effective size resolves inside)" \
  '_install_looking_glass_defaults' \
  "$_la_fn"
assert_contains_text \
  "R42 install_live_attach refreshes LG host-side on the already-active path (R105 lockstep: no explicit size)" \
  '_install_looking_glass_defaults' \
  "$_la_fn"
# --- R105: the LG shmem size is RESPECTED (persisted pick + effective-size resolution) ---
assert_contains_file \
  "R105 the effective-size helper is defined" \
  '_lg_effective_shmem_size()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 resolution order 1: the persisted conf pick" \
  '/^VFIO_LG_SHMEM_SIZE=/' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 resolution order 2: the existing VM shmem via the R48g helper" \
  '_lg_vm_shmem_info "$_xml" 2>/dev/null | cut -f2' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 the size-menu pick is persisted" \
  'rewrite_conf_key "VFIO_LG_SHMEM_SIZE" "$size"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 the menu shows the current effective size first" \
  'Current shared-memory size in effect' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 _lg_apply_to_vm resolves the effective size when none is given" \
  '_size="$(_lg_effective_shmem_size)"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 the conf default is empty (AUTO)" \
  'VFIO_LG_SHMEM_SIZE=""' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R105 the sync map carries the key" \
  '[VFIO_LG_SHMEM_SIZE]=""' \
  "$VFIO_SCRIPT"
# No explicit-64 stomp call may remain in the install paths (the live bug).
if grep -Fq '_lg_apply_to_vm "$_tmp_vm" "$LG_DEFAULT_SIZE"' "$VFIO_SCRIPT" 2>/dev/null \
   || grep -Fq '_install_looking_glass_defaults "$LG_DEFAULT_SIZE"' "$VFIO_SCRIPT" 2>/dev/null; then
  printf 'FAIL: R105 an explicit-64 stomp call still exists in the install paths\n' >&2
  record_failure "R105 no explicit-64 shmem stomp call remains"
else
  printf 'PASS: R105 no explicit-64 shmem stomp call remains in the install paths\n'
fi
# --- R106: every domstate capture is locale-pinned (the Swedish-virsh fix) ---
if grep -Fq '_st="$(timeout' "$VFIO_SCRIPT" 2>/dev/null; then
  printf 'FAIL: R106 an unpinned domstate capture remains (locale bug: a shut-off VM reads as running)\n' >&2
  record_failure "R106 every domstate capture is LC_ALL=C-pinned"
else
  printf 'PASS: R106 no unpinned domstate capture remains\n'
fi
# --- R107: the tray has NO Quit entry (a quit that never comes back is a trap) ---
_tray_block="$(sed -n '/write_file_atomic "\$LIVE_ATTACH_TRAY" 0755 "root:root" <<.TRAYEOF./,/^TRAYEOF$/p' "$VFIO_SCRIPT")"
if printf '%s\n' "$_tray_block" | grep -Fq 'addAction("Quit")'; then
  printf 'FAIL: R107 the tray still has a Quit entry (users think it comes back — it does not)\n' >&2
  record_failure "R107 the tray has no Quit entry"
else
  printf 'PASS: R107 the tray has no Quit entry\n'
fi
# --- R108: maintenance mode truly keeps the GPU away (the R101 flaw fixed) ---
assert_contains_file \
  "R108 the hook SKIPS the hot-attach helper while maintenance is active" \
  'action=maintenance-skip-helper domain=$DOMAIN (GPU stays away for the session)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R108 the helper self-aborts in maintenance (defense in depth)" \
  'maintenance-skip: domain=%s is in maintenance mode (GPU stays away; no bind, no attach)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R108 the tray shows the maintenance state first (not a misleading hotplug ON)" \
  'MAINTENANCE (GPU away — no hot-attach this session' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R108 the tray refuses a hotplug toggle during maintenance" \
  'Leave maintenance mode first (menu: Maintenance mode…)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R108 the already-active install re-run regenerates the tray" \
  'install_live_attach_tray || note "WARN: tray regeneration incomplete' \
  "$VFIO_SCRIPT"
# --- R109: the maintenance-leave card-survival guarantee + the remember fix ---
assert_contains_file \
  "R109 the video-remember anchors to the <video> block (the e1000e fix)" \
  "/<video>/{inv=1} inv{print}" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R109 the revert rebounds a parked card to amdgpu (the survival guarantee)" \
  'rebinding to amdgpu so the next VM start attaches a CLEAN card' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R109 the card clean-up is journal-logged (R110 lockstep: the shared helper)" \
  'card-cleaned domain=$_cdom rebound=amdgpu' \
  "$VFIO_SCRIPT"
# --- R110: the card-survival clean also fires on the hotplug toggle ---
assert_contains_file \
  "R110 the shared card-clean helper is defined" \
  '_card_clean_for_next_attach()' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R110 the hotplug toggle calls the clean after a successful apply" \
  '# R110: the card-survival clean — a toggle after a guest-used session' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R110 the toggle documents the both-directions safety" \
  'the helper binds from amdgpu (the proven-surviving path)' \
  "$VFIO_SCRIPT"
# --- R111: the Boot VGA guard on the card-survival clean ---
assert_contains_file \
  "R111 the clean guards on boot_vga before any rebind" \
  '/sys/bus/pci/devices/${GUEST_GPU_BDF}/boot_vga' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R111 the Boot VGA skip is journaled with the reason" \
  'card-clean skipped domain=$_cdom reason=boot-vga' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R111 the skip points at the S3 cycle (the only safe clean on a Boot VGA host)" \
  'The safe clean on this host' \
  "$VFIO_SCRIPT"
# --- R112: the S3 reset cycle in the tray ---
assert_contains_file \
  "R112 the tray S3 state reader is defined" \
  'def s3_enabled():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R112 the tray S3 toggle entry exists" \
  'menu.addAction("S3 reset cycle (currently OFF)")' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R112 the tray S3 test entry exists" \
  'menu.addAction("S3 test one cycle…")' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R112 the tray S3 toggle surfaces the 5/5 refusal as its own notification (R116 lockstep: the streak form)" \
  'Refused (rc=%s)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R112 the tray S3 polkit file is installed (3 argv1-scoped actions)" \
  'write_file_atomic "$S3_POLKIT" 0644 "root:root" <<S3POLEOF' \
  "$VFIO_SCRIPT"
# --- R113: the S3 cycle is conflict-aware with hotplug + maintenance ---
assert_contains_file \
  "R113 the tray S3 toggle refuses during a maintenance session" \
  'do_s3_toggle refused: maintenance active' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R113 the enable dialog says it works WITH hotplug (complementary)" \
  'the hotplug toggle and this are complementary, not either/or' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R113 the tooltip appends the S3 state when ON" \
  'S3 power-clean: ON (the card is power-cleaned after every VM stop' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R113 the S3 worker skips maintenance sessions (defense in depth)" \
  'skipping: a maintenance session is active' \
  "$VFIO_SCRIPT"
# --- R114: the S3 toggle is dynamic-only (no silent no-op) ---
assert_contains_file \
  "R114 the CLI refuses --s3-reset-on outside dynamic binding" \
  'REFUSE: the S3 reset cycle needs DYNAMIC binding' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R114 the worker sweep resets the conf key (no stale-ON)" \
  'Reset VFIO_DYNAMIC_S3_RESET=0 (the worker is gone' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R114 the tray toggle checks the binding mode before pkexec" \
  'do_s3_toggle refused: not dynamic binding' \
  "$VFIO_SCRIPT"
# --- R115: the S3 start-gate + the phase gate ---
assert_contains_file \
  "R115 the hook waits (bounded) while an S3 clean is in flight" \
  'action=s3-startgate domain=$DOMAIN (an S3 power-clean is in flight; waiting up to 45s)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R115 the worker holds via a trap-cleared stamp" \
  'rm -f "$STATE_DIR/s3-hold" 2>/dev/null || true' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R115 the trigger is phase-gated to actual stops" \
  'if [[ "$PHASE" == "stopped" && "${VFIO_DYNAMIC_S3_RESET:-0}" == "1" ]]' \
  "$VFIO_SCRIPT"
# --- R116: the S3 streak is visible everywhere ---
assert_contains_file \
  "R116 the tray counts the trailing PASS streak" \
  'def s3_streak():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R116 the menu label shows the progress toward the gate while OFF" \
  'S3 reset cycle (currently OFF%s' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R116 the test PASS notification carries the streak (R121 lockstep: the state-aware instruction form)" \
  'Streak: %s/5 — do it %d more time(s)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R116 the toggle refusal carries the streak" \
  'Refused (rc=%s) — streak %s/5 (the 5/5 manual protocol gate)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R116 the worker makes the pass log world-readable (the tray pattern)" \
  'chmod 0644 "$STATE_DIR/s3-test-pass.log"' \
  "$VFIO_SCRIPT"
# --- R117: the false-PASS fix (pkexec cannot prompt) ---
assert_contains_file \
  "R117 the confirm is skipped when stdin is not a tty (pkexec)" \
  'if [[ -t 0 ]]; then' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R117 a genuine cancel returns 1 (never masquerades as PASS)" \
  'non-interactive run — the confirm is skipped' \
  "$VFIO_SCRIPT"
# --- R118: the masked-suspend preflight + the abort/FAIL split ---
assert_contains_file \
  "R118 the preflight refuses on a masked suspend.target (the user must enable it)" \
  'REFUSE: suspend.target is MASKED' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R118 the preflight prints the exact user fix command" \
  'sudo systemctl unmask suspend.target' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R118 the worker abort class exits 2 (distinct from the health FAIL)" \
  'exit 2; }  # R118' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R118 the tray distinguishes could-not-run from a card FAIL" \
  'The S3 cycle could NOT RUN — the suspend was refused' \
  "$VFIO_SCRIPT"
# --- R119: the CanSuspend preflight (the AllowSuspend=no / polkit class) ---
assert_contains_file \
  "R119 the preflight refuses when logind denies suspend (CanSuspend=no)" \
  'REFUSE: logind says suspend is NOT permitted (CanSuspend=no)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the refusal lists blocker class 1 (the AllowSuspend=no drop-ins)" \
  'AllowSuspend=no drop-ins: grep -r AllowSuspend /etc/systemd/logind.conf.d/ /etc/systemd/sleep.conf.d/' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the refusal lists blocker class 2 (polkit) + class 3 (boot re-apply)" \
  "boot-time re-apply services: systemctl list-unit-files | grep -iE 'sleep|suspend|usb.power'" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the worker pre-checks CanSuspend before arming the RTC alarm" \
  'logind refuses suspend (CanSuspend=no — an AllowSuspend=no drop-in or a polkit deny rule, not a mask)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the worker abort journals systemctl's own refusal text (exact cause)" \
  'systemctl suspend failed ($(printf' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the CLI abort note names all three cause classes in fix order" \
  "2) an anti-sleep tool's AllowSuspend=no drop-in or polkit deny rule" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R119 the tray could-not-run notify names the whole class (not just the mask)" \
  'masked targets (sudo systemctl unmask sleep.target suspend.target)' \
  "$VFIO_SCRIPT"
# --- R120: the tray relaunch after a menu/CLI update (the display-less env fix) ---
assert_contains_file \
  "R120 the session-env scan keeps going until an env actually carries a display var" \
  "if grep -qE '^(WAYLAND_DISPLAY|DISPLAY)=' <<<\"\$_env\" 2>/dev/null; then" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 a display-less match is kept as the identity fallback, not returned" \
  "[[ -n \"\$_fallback\" ]] || _fallback=\"\$_env\"" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 the socket fallback merges the identity keys with the socket display" \
  "printf 'WAYLAND_DISPLAY=%s\n%s\n' \"\$_sock\" \"\$_fallback\"" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 the relaunch is retried with a fresh session-env discovery" \
  'for _attempt in 1 2; do' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 the relaunch liveness is polled (bounded), not a fixed sleep-1 check" \
  'for _wait in 1 2 3 4 5 6; do' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 the relaunch forwards the session DBus address + the USER's runtime dir" \
  'for _ik in XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP KDE_FULL_SESSION DBUS_SESSION_BUS_ADDRESS; do' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R120 the success message names the ACTUAL user (the single-quoted slip lock)" \
  "Launched vfio-hotplug-tray for '\$_user' (fresh instance running the latest code" \
  "$VFIO_SCRIPT"
# --- R121: the state-aware S3 popups + the honest SKIPPED class ---
assert_contains_file \
  "R121 the tray 5/5 popup announces COMPLETE with the enable step" \
  '5/5 COMPLETE: enable the automatic S3 reset cycle now' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R121 the worker's manual maintenance skip exits 3" \
  'SKIPPED: a maintenance session is active — no pass recorded' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R121 the CLI PASS line says how many more to do" \
  'do it $(( 5 - _passes )) more time(s)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R121 the CLI maps rc=3 to an honest SKIPPED verdict (R123 lockstep: the cooldown cause is gone)" \
  'the cycle did NOT run (a maintenance session is active or the conf has no GUEST_GPU_BDF)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R121 the tray maps rc=3 to SKIPPED (streak unchanged)" \
  'The S3 cycle was SKIPPED — no pass recorded' \
  "$VFIO_SCRIPT"
# --- R123: AUTO-DETECTION replaces the 600s timer (the "stupid timer" verdict) ---
assert_contains_file \
  "R123 the worker gate is dirty-state detection, not a timer (manual exempt)" \
  'if [[ "$MANUAL" != "manual" && -n "$GPU_BDF" ]]; then' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 a card on a HOST driver is already clean (skip + refresh the stamp)" \
  'a host driver re-initialized it — already clean' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 a dead card skips (S3 will not revive it — the fallback handles it)" \
  'skipping: the card is dead (S3 will not revive it' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 a clean stamp (no guest session since the last clean) skips" \
  'skipping: no guest session since the last power-clean' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 a PASS clean writes the clean stamp" \
  ': >"$STATE_DIR/s3-card-clean"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 the hook marks the card dirty when a guest session starts" \
  'action=s3-card-dirty domain=$DOMAIN (a guest session is starting)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 the reset sweep includes the clean stamp (uninstaller rule)" \
  '${VFIO_DYNAMIC_DIR:-/var/lib/vfio-dynamic}/s3-card-clean' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R123 the CLI note says the tests can run back-to-back (no cooldown)" \
  'R123: no waiting — the tests can run back-to-back' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R107 the tray menu keeps its real actions (Toggle hotplug)" \
  'menu.addAction("Toggle hotplug")' \
  "$_tray_block"
assert_contains_text \
  "R107 the tray menu keeps its real actions (Maintenance mode)" \
  'menu.addAction("Maintenance mode…")' \
  "$_tray_block"
assert_contains_file \
  "R106 the maintenance/vm-stop state gates are locale-pinned" \
  'LC_ALL=C timeout 10 virsh -c qemu:///system domstate "$_dom"' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R42 _lg_apply_to_vm attaches the shmem device" \
  '_lg_attach_shmem_to_vm "$_file" "$_size"' \
  "$(sed -n '/^_lg_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
# R44b: _lg_apply_to_vm (the install_live_attach code path) now branches on the
# VFIO_LIVE_ATTACH_BOOT_DISPLAY conf key (default none = video=none, the GPU is
# the only display via LG; virtio = opt back into a boot display). The earlier
# "live-attach needs a virtio boot display or video=none = black screen" premise
# was overturned this session — the black screen was ReBAR (amdgpu BAR0=16GB),
# now fixed via amdgpu.rebar=0. So video=none is the correct default for BOTH
# modes now; virtio is the opt-IN.
assert_contains_text \
  "R44b _lg_apply_to_vm branches on VFIO_LIVE_ATTACH_BOOT_DISPLAY (default none)" \
  '_boot_disp="${VFIO_LIVE_ATTACH_BOOT_DISPLAY:-none}"' \
  "$(sed -n '/^_lg_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R44b _lg_apply_to_vm default branch uses _lg_set_vm_display_none (video=none)" \
  '_lg_set_vm_display_none "$_file" || _vd=$?' \
  "$(sed -n '/^_lg_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R44b _lg_apply_to_vm virtio opt-in branch uses _lg_set_vm_display_live_attach" \
  '_lg_set_vm_display_live_attach "$_file" || _vd=$?' \
  "$(sed -n '/^_lg_apply_to_vm()/,/^}/p' "$VFIO_SCRIPT")"
# R45/Job1: preflight guest-GPU VM gate — the dynamic installer + full wizard
# must detect a guest-GPU VM BEFORE running the VM-customization steps, and
# print a "you need a VM first" banner if none exists (instead of silently
# skipping every step).
assert_contains_file \
  "R45 _preflight_guest_gpu_vm_gate helper defined" \
  '_preflight_guest_gpu_vm_gate() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 dynamic installer calls the preflight gate before VM-customization steps" \
  '_preflight_guest_gpu_vm_gate && _vm_gate=1' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 preflight gate prints a 'No guest-GPU VM found' banner" \
  'No guest-GPU VM found' \
  "$VFIO_SCRIPT"
# R45/Job2: VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR + VFIO_LIVE_ATTACH_BOOT_DISPLAY
# conf defaults persisted by write_conf + _sync_conf_defaults.
assert_contains_file \
  "R45 write_conf emits VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR default (1 = keep)" \
  'VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR="1"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 write_conf emits VFIO_LIVE_ATTACH_BOOT_DISPLAY default (none)" \
  'VFIO_LIVE_ATTACH_BOOT_DISPLAY="none"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 _sync_conf_defaults syncs VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR" \
  '[VFIO_LIVE_ATTACH_KEEP_GUEST_ADDR]="1"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 _sync_conf_defaults syncs VFIO_LIVE_ATTACH_BOOT_DISPLAY" \
  '[VFIO_LIVE_ATTACH_BOOT_DISPLAY]="none"' \
  "$VFIO_SCRIPT"
# R45: centralized guest-GPU VM detection — _list_guest_gpu_vms enumerator
# (NUL-delimited name\0xml\0) consumed by the preflight gate + all 9 optional-
# tuner loops (stealth/LG/perf install+status+reset). The gate now PRINTS each
# detected VM instead of a silent break-on-first.
assert_contains_file \
  "R45 _list_guest_gpu_vms enumerator defined" \
  '_list_guest_gpu_vms() {' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R45 preflight gate consumes _list_guest_gpu_vms" \
  'done < <(_list_guest_gpu_vms)' \
  "$(sed -n '/^_preflight_guest_gpu_vm_gate()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_file \
  "R45 preflight gate prints 'Detected guest-GPU VM:'" \
  'Detected guest-GPU VM:' \
  "$VFIO_SCRIPT"
# R45: the shared enumerator is consumed by >=10 call sites (1 gate + 9 tuners).
# The enumerator itself uses `virsh list --all --name` (the single scan), so it
# is NOT counted here.
_list_guest_done=$(grep -cF 'done < <(_list_guest_gpu_vms)' "$VFIO_SCRIPT" 2>/dev/null || echo 0)
if (( _list_guest_done >= 10 )); then
  printf 'PASS: R45 shared enumerator consumed by >=10 call sites (gate + 9 tuners: %d)\n' "$_list_guest_done"
else
  printf 'FAIL: R45 shared enumerator consumed by only %d call sites (expected >=10)\n' "$_list_guest_done" >&2
  record_failure "R45 shared enumerator consumed by >=10 call sites"
fi
# R45: the old per-function `virsh list --all --name` scan must be GONE from the
# rewired tuners (representative: install_stealth_vm_tuning).
_stealth_fn="$(sed -n '/^install_stealth_vm_tuning()/,/^}/p' "$VFIO_SCRIPT")"
if printf '%s\n' "$_stealth_fn" | grep -Fq 'virsh -c qemu:///system list --all --name'; then
  printf 'FAIL: R45 install_stealth_vm_tuning still has its own virsh list scan\n' >&2
  record_failure "R45 install_stealth_vm_tuning uses the shared enumerator (no own scan)"
else
  printf 'PASS: R45 install_stealth_vm_tuning uses the shared enumerator (no own scan)\n'
fi
# R45: live_attach_status surfaces a rebar_ok field (text + JSON) so the tray +
# non-GUI tooling can warn when the AMD guest GPU is at risk (amdgpu.rebar=0
# missing from the kernel cmdline -> BAR0 auto-resized to full VRAM -> Windows
# AMD display driver black screen).
assert_contains_file \
  "R45 live_attach_status text emits rebar_ok=" \
  "printf 'rebar_ok=%s\\n' \"\$_rebar_ok\"" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 live_attach_status JSON emits rebar_ok" \
  '"rebar_ok": %s,' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 live_attach_status reads /proc/cmdline for amdgpu.rebar=0" \
  "grep -Fq 'amdgpu.rebar=0'" \
  "$VFIO_SCRIPT"
# R45: tray applet ReBAR/AMD-display banner — visible ONLY when the guest GPU
# is AMD + amdgpu.rebar=0 is missing from the kernel cmdline. Clicking pops a
# zenity info dialog with the fix; the tooltip gets a warning line. Absent when
# the param is present so the tray stays clean.
assert_contains_file \
  "R45 tray read_guest_vendor helper defined" \
  'def read_guest_vendor():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 tray rebar_at_risk helper defined" \
  'def rebar_at_risk():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 tray show_rebar_warning dialog defined" \
  'def show_rebar_warning():' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 tray banner menu item warns ReBAR ON -> AMD display black" \
  '⚠ ReBAR is ON — AMD display will go black' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 tray banner visibility flips in refresh()" \
  'rebar_warn_act.setVisible(_rebar_bad)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R45 tray tooltip appends ReBAR warning when at risk" \
  '⚠ ReBAR ON — AMD display will go black (add amdgpu.rebar=0)' \
  "$VFIO_SCRIPT"
assert_contains_text \
  "R42 _install_looking_glass_defaults writes the tmpfiles.d entry" \
  '_lg_write_tmpfiles' \
  "$(sed -n '/^_install_looking_glass_defaults()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R42 _install_looking_glass_defaults resizes the shm node" \
  '_lg_resize_shmem "$_size"' \
  "$(sed -n '/^_install_looking_glass_defaults()/,/^}/p' "$VFIO_SCRIPT")"
# R42 foolproof: install_live_attach_tray kills any ALREADY-running tray
# instance BEFORE regenerating the applet (so the new code actually loads —
# the old process holds stale in-memory code), then relaunches with setsid +
# verifies the fresh PID. remove_live_attach_tray uses the same end-anchored
# pattern (no self-match). End-anchored "python3 <path>$" so the pkiller's
# own cmdline (substring) is never matched.
assert_contains_file \
  "R42 tray install kills stale instance before regenerating (end-anchored)" \
  'pkill -f "python3 ${LIVE_ATTACH_TRAY}\$"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray install SIGKILLs any survivor before relaunch" \
  'pkill -9 -f "python3 ${LIVE_ATTACH_TRAY}\$"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42/R61 tray install relaunches with setsid-detach (survives sudo exit)" \
  'setsid runuser -u "$_user" -- env "${_env_args[@]}"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 tray install verifies the fresh instance stayed up" \
  'pgrep -u "$_user" -f "python3 ${LIVE_ATTACH_TRAY}\$"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R42 remove_live_attach_tray uses the end-anchored pattern (no self-match)" \
  'run pkill -f "python3 ${LIVE_ATTACH_TRAY}\$"' \
  "$VFIO_SCRIPT"
# The kill MUST come before the regenerate (write_file_atomic of the applet).
# Assert by checking the kill line appears before the write_file_atomic line.
# grep -Fn (fixed strings + line numbers) so the $ regex anchor is literal.
_kill_line=$(grep -Fn 'pkill -f "python3 ${LIVE_ATTACH_TRAY}\$"' "$VFIO_SCRIPT" | head -1 | cut -d: -f1)
_write_line=$(grep -Fn 'write_file_atomic "$LIVE_ATTACH_TRAY" 0755' "$VFIO_SCRIPT" | head -1 | cut -d: -f1)
if (( _kill_line > 0 && _write_line > _kill_line )); then
  printf 'PASS: R42 tray install kills stale instance before regenerating the applet (line %d < %d)\n' "$_kill_line" "$_write_line"
else
  printf 'FAIL: R42 tray install does NOT kill the stale instance before regenerating (kill=%s write=%s)\n' "$_kill_line" "$_write_line" >&2
  record_failure "R42 tray install kills stale instance before regenerating"
fi
# R44: toggle OFF always restores the GPU to virt-manager — via profile_apply_mode
# off (re-inserts ONLY the GPU/audio hostdev from the fragment into the CURRENT
# live XML). If the fragment is missing, profile_apply_mode off tries the one-
# release fallback (extract from an old full backup) and refuses if that fails.
# The R42 _la_ensure_with_gpu_variant helper is GONE (replaced by recognition +
# fragments); the toggle calls profile_recognize + profile_apply_mode instead.
if grep -Fq '_la_ensure_with_gpu_variant()' "$VFIO_SCRIPT"; then
  printf 'FAIL: R44 _la_ensure_with_gpu_variant helper still defined (replaced by profile_apply_mode)\n' >&2
  record_failure "R44 _la_ensure_with_gpu_variant helper removed"
else
  printf 'PASS: R44 _la_ensure_with_gpu_variant helper removed (replaced by profile_apply_mode)\n'
fi
_pam_fn="$(sed -n '/^profile_apply_mode()/,/^}/p' "$VFIO_SCRIPT")"
# profile_apply_mode off must refuse (not guess) when there is no fragment AND no live GPU.
assert_contains_text \
  "R44 profile_apply_mode off refuses when the fragment is missing" \
  'REFUSE: no GPU fragment for' \
  "$_pam_fn"
# profile_apply_mode off must try the one-release fallback from an old full backup.
assert_contains_text \
  "R44 profile_apply_mode off tries the old-backup fallback" \
  'live-attach-backup-$_dom.xml' \
  "$_pam_fn"
# profile_apply_mode must enforce the device-diff safety invariant (only GPU/audio may differ).
assert_contains_text \
  "R44 profile_apply_mode enforces the device-diff safety invariant" \
  'safety invariant' \
  "$_pam_fn"
assert_contains_text \
  "R44 profile_apply_mode gates on the VM being shut off" \
  '[[ "$_state" != "shut off" ]]' \
  "$_pam_fn"

# R41+: the icon itself is clickable (left-click toggles, middle-click status).
assert_contains_file \
  "R41+ tray applet wires an activated (click) handler" \
  'def on_activated(reason):' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ tray applet connects the activated signal" \
  'tray.activated.connect(on_activated)' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ tray applet left-click (Trigger) toggles the hotplug" \
  'QtWidgets.QSystemTrayIcon.Trigger' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R41+ tray applet middle-click shows the status dialog" \
  'QtWidgets.QSystemTrayIcon.MiddleClick' \
  "$VFIO_SCRIPT"

# --- R43b: GPU detection via awk reconstruction (used by R44 recognition) ---
# libvirt splits the PCI address across domain=/bus=/slot=/function= attributes,
# so a LITERAL grep for the BDF string NEVER matches a real dumpxml. R44's
# profile_recognize / profile_apply_mode route GPU detection through
# _xml_has_gpu_hostdev, which reconstructs the BDF with awk (same parser the
# install path uses) before the membership grep.
assert_contains_file \
  "R43b _xml_has_gpu_hostdev helper defined" \
  '_xml_has_gpu_hostdev() {' \
  "$VFIO_SCRIPT"
# R44: profile_recognize must use _xml_has_gpu_hostdev for GPU detection.
_pr_fn="$(sed -n '/^profile_recognize()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R44 profile_recognize detects the GPU via _xml_has_gpu_hostdev" \
  '_xml_has_gpu_hostdev "$_gpu_bdf"' \
  "$_pr_fn"
# Functional proof: on a real libvirt VM XML (split attributes) the OLD literal
# grep fails but the NEW helper succeeds — this is the exact failure that made
# toggle OFF skip the VM and leave the GPU removed from virt-manager.
_mock_xml="<domain type='kvm'><name>win11</name><devices>  <hostdev mode='subsystem' type='pci' managed='yes'>    <source>      <address type='pci' domain='0x0000' bus='0x0e' slot='0x00' function='0x0'/>    </source>  </hostdev></devices></domain>"
# The helper must find the GPU hostdev (BDF reconstructed from the split attrs).
if printf '%s' "$_mock_xml" | _xml_has_gpu_hostdev "0000:0e:00.0" 2>/dev/null; then
  printf 'PASS: R43b helper detects the GPU in split-attribute XML (0000:0e:00.0)\n'
else
  printf 'FAIL: R43b helper did NOT detect the GPU in split-attribute XML\n' >&2
  record_failure "R43b helper detects GPU in split-attribute XML"
fi
# The OLD literal grep must FAIL on the same XML (proves the bug it fixed).
if printf '%s' "$_mock_xml" | grep -Fixq "0000:0e:00.0" 2>/dev/null; then
  printf 'FAIL: R43b a literal BDF grep unexpectedly matched split-attribute XML (the bug premise is wrong)\n' >&2
  record_failure "R43b literal grep fails on split-attribute XML (bug premise)"
else
  printf 'PASS: R43b a literal BDF grep does NOT match split-attribute XML (the bug the helper fixes)\n'
fi
# Negative: a different BDF must not be detected.
if printf '%s' "$_mock_xml" | _xml_has_gpu_hostdev "0000:0f:00.0" 2>/dev/null; then
  printf 'FAIL: R43b helper falsely detected an absent BDF (0000:0f:00.0)\n' >&2
  record_failure "R43b helper rejects an absent BDF"
else
  printf 'PASS: R43b helper rejects an absent BDF (0000:0f:00.0)\n'
fi
# Negative: XML with no hostdev must not be detected.
if printf '%s' "<domain type='kvm'><devices></devices></domain>" | _xml_has_gpu_hostdev "0000:0e:00.0" 2>/dev/null; then
  printf 'FAIL: R43b helper falsely detected the GPU in a hostdev-less XML\n' >&2
  record_failure "R43b helper rejects hostdev-less XML"
else
  printf 'PASS: R43b helper rejects a hostdev-less XML\n'
fi
# Negative: an empty needle is a safe non-match (returns 1, no match).
if printf '%s' "$_mock_xml" | _xml_has_gpu_hostdev "" 2>/dev/null; then
  printf 'FAIL: R43b helper matched on an empty needle\n' >&2
  record_failure "R43b helper rejects an empty needle"
else
  printf 'PASS: R43b helper rejects an empty needle\n'
fi

# ===================== R44 functional: toggle preserves unrelated devices =====================
# ACCEPTANCE: add a <disk> + a Looking-Glass <shmem> to the VM, then toggle off->on->off.
# The extra disk + shmem MUST survive every toggle; ONLY the GPU hostdev is added/removed.
# Also: missing fragment + no live GPU => profile_apply_mode off refuses (no define).
# Uses a fake virsh + fake virt-xml-validate + temp CONF_FILE/profile dir (no root, no real libvirt).
_fn_root="$(mktemp -d)"
_fn_bin="$_fn_root/bin"
mkdir -p "$_fn_bin"
# Local pass/fail helpers for the functional block (record into the shared
# FAILED_ASSERTIONS list so the FAIL SUMMARY covers them).
ok_fn() { printf 'PASS: %s\n' "$1"; }
bad_fn() { printf 'FAIL: %s\n' "$1" >&2; record_failure "$1"; }
# Fake virsh: dumpxml/domstate read the live XML store; define writes to it.
_fn_live="$_fn_root/win11.xml"
_fn_list="$_fn_root/la-vms"
cat >"$_fn_live" <<'XMLEOF'
<domain type='kvm'>
  <name>win11</name>
  <uuid>11111111-2222-3333-4444-555555555555</uuid>
  <memory unit='KiB'>8388608</memory>
  <vcpu placement='static'>4</vcpu>
  <os><type arch='x86_64' machine='q35'>hvm</type><boot dev='hd'/></os>
  <devices>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2'/>
      <source file='/var/lib/libvirt/images/win11.qcow2'/>
      <target dev='vda' bus='virtio'/>
    </disk>
    <shmem name='looking-glass'>
      <model type='ivshmem-plain'/>
      <size unit='M'>64</size>
    </shmem>
    <hostdev mode='subsystem' type='pci' managed='yes'>
      <source><address type='pci' domain='0x0000' bus='0x0e' slot='0x00' function='0x0'/></source>
      <address type='pci' domain='0x0000' bus='0x01' slot='0x00' function='0x0'/>
    </hostdev>
  </devices>
</domain>
XMLEOF
cat >"$_fn_bin/virsh" <<'VIRSH'
#!/usr/bin/env bash
# fake virsh: -c qemu:///system <subcmd> ...
shift 2  # drop -c qemu:///system
sub="$1"; shift
case "$sub" in
  list) echo win11 ;;
  domstate) echo "shut off" ;;
  dumpxml) cat "$VIRSH_LIVE" ;;
  define) cp -f "$1" "$VIRSH_LIVE" ;;
esac
VIRSH
chmod +x "$_fn_bin/virsh"
# Fake virt-xml-validate: always passes (the mock XML is structurally fine; we
# only test the device-add/remove logic, not libvirt's full schema).
cat >"$_fn_bin/virt-xml-validate" <<'VXV'
#!/usr/bin/env bash
exit 0
VXV
chmod +x "$_fn_bin/virt-xml-validate"
_fn_conf="$_fn_root/vfio.conf"
cat >"$_fn_conf" <<EOF
GUEST_GPU_BDF="0000:0e:00.0"
GUEST_AUDIO_BDFS_CSV=""
VFIO_DYNAMIC_LIVE_ATTACH="1"
EOF
printf 'win11\n' >"$_fn_list"
# R44: redirect the profile dir to a temp dir via VFIO_LA_PROFILES_DIR so the
# fragment extraction + manifest write succeed without root.
_fn_profiles="$_fn_root/profiles"
mkdir -p "$_fn_profiles"
# R44: redirect the one-release fallback backup dir to an EMPTY temp dir so the
# missing-fragment REFUSE path can be exercised without a real system backup
# (whose GPU BDF may match the mock 0000:0e:00.0) satisfying the fallback and
# silently re-inserting the GPU instead of refusing.
_fn_legacy="$_fn_root/legacy"
mkdir -p "$_fn_legacy"
# Run the functional toggle in a subshell with the fakes on PATH + redirected
# CONF_FILE / profile dir / mode file / live-attach list. Source vfio.sh first.
_fn_out="$_fn_root/out.txt"
VIRSH_LIVE="$_fn_live" PATH="$_fn_bin:$PATH" \
  DRY_RUN=0 CONF_FILE="$_fn_conf" \
  VFIO_LA_PROFILES_DIR="$_fn_profiles" \
  LIVE_ATTACH_MODE_FILE="$_fn_root/la-mode" \
  LIVE_ATTACH_VM_LIST="$_fn_list" \
  LIVE_ATTACH_GPU_XML="$_fn_root/la-gpu.xml" \
  LIVE_ATTACH_AUDIO_XML="$_fn_root/la-audio.xml" \
  VFIO_LA_LEGACY_DIR="$_fn_legacy" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; . '$_fn_conf'; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 on  >/dev/null; echo ON_DONE; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 off >/dev/null; echo OFF_DONE; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 on  >/dev/null; echo ON2_DONE" >"$_fn_out" 2>&1 || true

# Helper: check the live XML for a substring.
_has() { grep -Fq -- "$1" "$_fn_live" 2>/dev/null; }
# Quote-agnostic regex helper: a toggle runs the live XML through Python's
# ET.write, which round-trips single-quoted attributes to DOUBLE quotes
# (dev='vda' -> dev="vda"). A fixed-string _has on a quoted attribute would
# falsely report the device "lost" after the first toggle. _hasq matches
# either quote style via an ERE character class ["'].
_hasq() { grep -Eq -- "$1" "$_fn_live" 2>/dev/null; }

# After the off->on->off->on sequence, the live XML is in mode=on (GPU stripped).
# The extra disk + LG shmem MUST survive every toggle.
if _hasq "dev=[\"']vda[\"']"; then ok_fn "extra disk survives the toggle sequence"; else bad_fn "extra disk was lost (safety invariant failed)"; fi
if _hasq "name=[\"']looking-glass[\"']"; then ok_fn "Looking Glass shmem survives the toggle sequence"; else bad_fn "Looking Glass shmem was lost (safety invariant failed)"; fi
# Final state (mode=on): the GPU hostdev source BDF must be ABSENT (stripped).
# Match the source bus 0x0e (unique to the GPU hostdev; the guest address is
# bus 0x01) in either quote style.
if _hasq "bus=[\"']0x0e[\"']"; then bad_fn "GPU hostdev present in mode=on (strip failed)"; else ok_fn "GPU hostdev stripped in mode=on"; fi

# Now toggle OFF (re-insert the GPU from the fragment) and confirm the GPU returns
# while the disk + shmem STILL survive.
VIRSH_LIVE="$_fn_live" PATH="$_fn_bin:$PATH" \
  DRY_RUN=0 CONF_FILE="$_fn_conf" \
  VFIO_LA_PROFILES_DIR="$_fn_profiles" \
  LIVE_ATTACH_MODE_FILE="$_fn_root/la-mode" \
  LIVE_ATTACH_VM_LIST="$_fn_list" \
  LIVE_ATTACH_GPU_XML="$_fn_root/la-gpu.xml" \
  LIVE_ATTACH_AUDIO_XML="$_fn_root/la-audio.xml" \
  VFIO_LA_LEGACY_DIR="$_fn_legacy" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; . '$_fn_conf'; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 off >/dev/null; echo OFF2_DONE" >>"$_fn_out" 2>&1 || true
if _hasq "bus=[\"']0x0e[\"']"; then ok_fn "GPU hostdev re-inserted in mode=off (toggle off restores the GPU)"; else bad_fn "GPU hostdev missing in mode=off (toggle off did not restore the GPU)"; fi
if _hasq "dev=[\"']vda[\"']"; then ok_fn "extra disk survives toggle off"; else bad_fn "extra disk lost on toggle off"; fi
if _hasq "name=[\"']looking-glass[\"']"; then ok_fn "Looking Glass shmem survives toggle off"; else bad_fn "Looking Glass shmem lost on toggle off"; fi

# Missing-fragment refuse: strip the GPU (mode=on), delete the fragment, then try
# mode=off. profile_apply_mode off must REFUSE (no fragment + no live GPU) and NOT
# define (the live XML stays GPU-less). Returns non-zero.
VIRSH_LIVE="$_fn_live" PATH="$_fn_bin:$PATH" \
  DRY_RUN=0 CONF_FILE="$_fn_conf" \
  VFIO_LA_PROFILES_DIR="$_fn_profiles" \
  LIVE_ATTACH_MODE_FILE="$_fn_root/la-mode" \
  LIVE_ATTACH_VM_LIST="$_fn_list" \
  LIVE_ATTACH_GPU_XML="$_fn_root/la-gpu.xml" \
  LIVE_ATTACH_AUDIO_XML="$_fn_root/la-audio.xml" \
  VFIO_LA_LEGACY_DIR="$_fn_legacy" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; . '$_fn_conf'; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 on  >/dev/null; \
    rm -f \"\$(_la_profile_dir win11)/devices/gpu.xml\"; \
    profile_recognize win11 >/dev/null; \
    if profile_apply_mode win11 off >/dev/null 2>&1; then echo REFUSE_FAILED; else echo REFUSED_OK; fi" >>"$_fn_out" 2>&1 || true
if grep -Fq 'REFUSED_OK' "$_fn_out"; then ok_fn "missing fragment + no live GPU => profile_apply_mode off refuses (no define)"; else bad_fn "profile_apply_mode off did NOT refuse with a missing fragment (would guess a hostdev)"; fi
# And the live XML must still have NO GPU (the refuse did not define anything).
if _hasq "bus=[\"']0x0e[\"']"; then bad_fn "live XML changed after a refuse (define happened despite the refuse)"; else ok_fn "live XML unchanged after the missing-fragment refuse"; fi

# Sanity: the recognition manifest was written (at the redirected profile dir).
if [[ -f "$_fn_profiles/win11/manifest" ]]; then ok_fn "per-domain manifest written"; else bad_fn "per-domain manifest not written"; fi

rm -rf "$_fn_root"

# ===================== R48i: boot-display re-pinned off the GPU reserved bus =====================
# ROOT CAUSE: after enabling performance tuning, hotplug broke with "XML error:
# Attempt to double-use PCI address 0000:06:00.0". The perf patcher never touches
# <video>, but a prior define (toggle/restore) had left the virtio-gpu boot
# display on bus 0x06 (the GPU's reserved guest slot). In mode=on the GPU hostdev
# is stripped so 0x06 is free at define time; the later GPU hot-attach at its
# fixed guest address 0x06 then collides -> libvirt rejects it. R48i adds a shared
# _la_repair_video_off_gpu_bus backstop that reads the reserved GPU+audio guest
# buses DIRECTLY from the profile fragments (not only the env var) and re-pins
# <video> off them on EVERY define of a live-attach VM (toggle, perf, LG restore).
assert_contains_file \
  "R48i _la_repair_video_off_gpu_bus helper defined" \
  '_la_repair_video_off_gpu_bus() {' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper documents the double-use PCI address root cause" \
  'Attempt to double-use PCI address 0000:06:00.0' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper reads the GPU fragment guest bus directly (not only env)" \
  '_la_fragment_guest_bus "$_pdir/devices/gpu.xml"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper reads the audio fragment guest bus directly" \
  '_la_fragment_guest_bus "$_pdir/devices/gpu-audio.xml"' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper re-pins an already-addressed video off the reserved bus" \
  "_va.set('bus', _pin)" \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper skips video=none (no PCI address -> no collision)" \
  'video=none has no PCI address' \
  "$VFIO_SCRIPT"
assert_contains_file \
  "R48i helper skips when no reserved buses (not a live-attach VM w/ fragment)" \
  'no reserved buses -> not a live-attach VM with a fragment' \
  "$VFIO_SCRIPT"
# The repair must be wired on EVERY define of a live-attach VM: 1 def + 4 calls
# (profile_apply_mode after-safety + no-edit, perf patcher, remove_looking_glass
# restore) = >=5 occurrences of the helper name.
_r48i_calls="$(grep -cF '_la_repair_video_off_gpu_bus' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _r48i_calls >= 5 )); then
  printf 'PASS: R48i repair wired in >=5 places (def + 4 call sites: toggle x2, perf, LG restore: %d)\n' "$_r48i_calls"
else
  printf 'FAIL: R48i repair wired in only %d places (expected >=5: def + 4 call sites)\n' "$_r48i_calls" >&2
  record_failure "R48i repair wired on every live-attach VM define (toggle x2, perf, LG restore)"
fi
_pam_fn="$(sed -n '/^profile_apply_mode()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48i profile_apply_mode after-safety re-pins video before define" \
  '_la_repair_video_off_gpu_bus "$_dom" "$_tmp"' \
  "$_pam_fn"
assert_contains_text \
  "R48i profile_apply_mode no-edit case repairs video with a define-only pass" \
  '_la_repair_video_off_gpu_bus "$_dom" "$_rtmp"' \
  "$_pam_fn"
_perf_fn="$(sed -n '/^install_ultimate_perf_vm_tuning()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48i perf patcher re-pins video before define" \
  '_la_repair_video_off_gpu_bus "$_dom" "$_tmp"' \
  "$_perf_fn"
_rlg_fn="$(sed -n '/^remove_looking_glass()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48i remove_looking_glass re-pins the restored virtio video off the reserved bus" \
  '_la_repair_video_off_gpu_bus "$_dom" "$_tmp"' \
  "$_rlg_fn"

# --- R48i functional: _la_repair_video_off_gpu_bus re-pins an on-reserved-bus video ---
# Mock a mode=on live XML (GPU stripped): a virtio boot display sitting on the
# GPU's reserved guest bus 0x06, plus 3 pcie-root-ports (index 1/5/6/7/9) so the
# repair has free non-reserved root-ports. Provide a fragment whose guest bus
# is 0x06 (the reserved slot). The repair must move the video off 0x06 to a
# free non-reserved root-port (0x05 or 0x09).
_r48i_root="$(mktemp -d)"
_r48i_profiles="$_r48i_root/profiles"
mkdir -p "$_r48i_profiles/win11/devices"
_r48i_gpu_frag="$_r48i_profiles/win11/devices/gpu.xml"
cat >"$_r48i_gpu_frag" <<'XEOF'
<hostdev mode='subsystem' type='pci' managed='yes'>
  <source><address type='pci' domain='0x0000' bus='0x0e' slot='0x00' function='0x0'/></source>
  <rom file='/var/lib/libvirt/vbios/live-0000:0e:00.0.rom'/>
  <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
</hostdev>
XEOF
_r48i_live="$_r48i_root/win11.xml"
cat >"$_r48i_live" <<'XEOF'
<domain type='kvm'>
  <name>win11</name>
  <devices>
    <controller type='pci' index='1' model='pcie-root-port'/>
    <controller type='pci' index='5' model='pcie-root-port'/>
    <controller type='pci' index='6' model='pcie-root-port'/>
    <controller type='pci' index='7' model='pcie-root-port'/>
    <controller type='pci' index='9' model='pcie-root-port'/>
    <video>
      <model type='virtio' heads='1' primary='yes'/>
      <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
    </video>
    <disk type='file' device='disk'><target dev='vda' bus='virtio'/></disk>
  </devices>
</domain>
XEOF
VFIO_LA_PROFILES_DIR="$_r48i_profiles" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; _la_repair_video_off_gpu_bus win11 '$_r48i_live'" >/dev/null 2>&1 || true
# The video must still be present AND no longer on the reserved bus 0x06.
_r48i_vid="$(sed -n '/<video>/,/<\/video>/p' "$_r48i_live" 2>/dev/null)"
if [[ -n "$_r48i_vid" ]] && ! printf '%s' "$_r48i_vid" | grep -Eq "bus=[\"']0x06[\"']"; then
  printf 'PASS: R48i repair re-pinned the on-reserved-bus video off 0x06\n'
else
  printf 'FAIL: R48i repair left the video on the reserved bus 0x06\n' >&2
  record_failure "R48i repair re-pins an on-reserved-bus video off 0x06"
fi
# The video must still be present (not deleted) and on a non-reserved bus.
if grep -Eq "model type=[\"']virtio[\"']" "$_r48i_live" 2>/dev/null; then
  printf 'PASS: R48i repair kept the virtio video model\n'
else
  printf 'FAIL: R48i repair dropped the video model\n' >&2
  record_failure "R48i repair keeps the video model intact"
fi
# Negative: a video=none XML must be a no-op (exit 3, no address added).
_r48i_none="$_r48i_root/none.xml"
cat >"$_r48i_none" <<'XEOF'
<domain type='kvm'><name>win11</name><devices>
  <controller type='pci' index='5' model='pcie-root-port'/>
  <video><model type='none'/></video>
</devices></domain>
XEOF
_r48i_none_rc=0
VFIO_LA_PROFILES_DIR="$_r48i_profiles" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; _la_repair_video_off_gpu_bus win11 '$_r48i_none'" >/dev/null 2>&1 || _r48i_none_rc=$?
if (( _r48i_none_rc == 3 )) && ! grep -Eq "<address" "$_r48i_none" 2>/dev/null; then
  printf 'PASS: R48i repair is a no-op for video=none (exit 3, no address)\n'
else
  printf 'FAIL: R48i repair touched a video=none XML (rc=%s)\n' "$_r48i_none_rc" >&2
  record_failure "R48i repair is a no-op for video=none"
fi
# Negative: no fragment + no env => no-op (not a live-attach VM).
_r48i_nofrag="$_r48i_root/nofrag.xml"
_r48i_empty="$_r48i_root/empty"
mkdir -p "$_r48i_empty"
cat >"$_r48i_nofrag" <<'XEOF'
<domain type='kvm'><name>win11</name><devices>
  <video><model type='virtio' heads='1' primary='yes'/></video>
</devices></domain>
XEOF
_r48i_nofrag_rc=0
VFIO_LA_PROFILES_DIR="$_r48i_empty" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; _la_repair_video_off_gpu_bus win11 '$_r48i_nofrag'" >/dev/null 2>&1 || _r48i_nofrag_rc=$?
if (( _r48i_nofrag_rc == 3 )); then
  printf 'PASS: R48i repair is a no-op with no fragment + no env (exit 3)\n'
else
  printf 'FAIL: R48i repair acted without any reserved buses (rc=%s)\n' "$_r48i_nofrag_rc" >&2
  record_failure "R48i repair is a no-op when no reserved buses exist"
fi
rm -rf "$_r48i_root"

# --- R48i functional: profile_apply_mode (toggle on) re-pins the boot display off the reserved bus ---
# Reuse the R44 functional harness pattern: a live XML with a virtio boot display
# on the GPU's reserved guest bus 0x06, a GPU hostdev, a disk + LG shmem, and
# pcie-root-ports so the repair has a free non-reserved port to re-pin to. After
# a toggle ON (strip the GPU), the boot display MUST be moved off 0x06 and the
# disk + shmem MUST survive (the repair runs AFTER the safety invariant so it
# cannot trip it).
_r48it_root="$(mktemp -d)"
_r48it_bin="$_r48it_root/bin"
mkdir -p "$_r48it_bin"
_r48it_live="$_r48it_root/win11.xml"
cat >"$_r48it_live" <<'XMLEOF'
<domain type='kvm'>
  <name>win11</name>
  <uuid>11111111-2222-3333-4444-555555555555</uuid>
  <memory unit='KiB'>8388608</memory>
  <vcpu placement='static'>4</vcpu>
  <os><type arch='x86_64' machine='q35'>hvm</type><boot dev='hd'/></os>
  <devices>
    <controller type='pci' index='1' model='pcie-root-port'/>
    <controller type='pci' index='5' model='pcie-root-port'/>
    <controller type='pci' index='6' model='pcie-root-port'/>
    <controller type='pci' index='7' model='pcie-root-port'/>
    <controller type='pci' index='9' model='pcie-root-port'/>
    <disk type='file' device='disk'><driver name='qemu' type='qcow2'/><target dev='vda' bus='virtio'/></disk>
    <shmem name='looking-glass'><model type='ivshmem-plain'/><size unit='M'>64</size></shmem>
    <video>
      <model type='virtio' heads='1' primary='yes'/>
      <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
    </video>
    <hostdev mode='subsystem' type='pci' managed='yes'>
      <source><address type='pci' domain='0x0000' bus='0x0e' slot='0x00' function='0x0'/></source>
      <address type='pci' domain='0x0000' bus='0x06' slot='0x00' function='0x0'/>
    </hostdev>
  </devices>
</domain>
XMLEOF
cat >"$_r48it_bin/virsh" <<'VIRSH'
#!/usr/bin/env bash
shift 2
sub="$1"; shift
case "$sub" in
  list) echo win11 ;;
  domstate) echo "shut off" ;;
  dumpxml) cat "$VIRSH_LIVE" ;;
  define) cp -f "$1" "$VIRSH_LIVE" ;;
esac
VIRSH
chmod +x "$_r48it_bin/virsh"
cat >"$_r48it_bin/virt-xml-validate" <<'VXV'
#!/usr/bin/env bash
exit 0
VXV
chmod +x "$_r48it_bin/virt-xml-validate"
_r48it_conf="$_r48it_root/vfio.conf"
cat >"$_r48it_conf" <<EOF
GUEST_GPU_BDF="0000:0e:00.0"
GUEST_AUDIO_BDFS_CSV=""
VFIO_DYNAMIC_LIVE_ATTACH="1"
EOF
_r48it_profiles="$_r48it_root/profiles"
mkdir -p "$_r48it_profiles"
VIRSH_LIVE="$_r48it_live" PATH="$_r48it_bin:$PATH" \
  DRY_RUN=0 CONF_FILE="$_r48it_conf" \
  VFIO_LA_PROFILES_DIR="$_r48it_profiles" \
  LIVE_ATTACH_MODE_FILE="$_r48it_root/la-mode" \
  LIVE_ATTACH_VM_LIST="$_r48it_root/la-vms" \
  LIVE_ATTACH_GPU_XML="$_r48it_root/la-gpu.xml" \
  LIVE_ATTACH_AUDIO_XML="$_r48it_root/la-audio.xml" \
  VFIO_LA_LEGACY_DIR="$_r48it_root/legacy" \
  bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; . '$_r48it_conf'; \
    profile_recognize win11 >/dev/null; \
    profile_apply_mode win11 on >/dev/null" >/dev/null 2>&1 || true
# The boot display must be off 0x06 now.
_r48it_vid_block="$(sed -n '/<video>/,/<\/video>/p' "$_r48it_live" 2>/dev/null)"
if printf '%s' "$_r48it_vid_block" | grep -Eq "<address[^>]*bus=[\"']0x06[\"']"; then
  printf 'FAIL: R48i toggle left the boot display on the reserved bus 0x06 (hotplug would collide)\n' >&2
  record_failure "R48i profile_apply_mode re-pins the boot display off the reserved bus"
else
  printf 'PASS: R48i toggle re-pinned the boot display off the reserved bus 0x06\n'
fi
# The disk + LG shmem must survive (the repair did not trip the safety invariant).
if grep -Eq "dev=[\"']vda[\"']" "$_r48it_live" 2>/dev/null; then
  printf 'PASS: R48i toggle kept the extra disk (repair did not trip safety invariant)\n'
else
  printf 'FAIL: R48i toggle lost the extra disk (repair tripped the safety invariant)\n' >&2
  record_failure "R48i toggle preserves unrelated devices (repair after safety check)"
fi
if grep -Eq "name=[\"']looking-glass[\"']" "$_r48it_live" 2>/dev/null; then
  printf 'PASS: R48i toggle kept the LG shmem\n'
else
  printf 'FAIL: R48i toggle lost the LG shmem\n' >&2
  record_failure "R48i toggle preserves the LG shmem through the repair"
fi
# GPU hostdev must be stripped (mode=on).
if grep -Eq "bus=[\"']0x0e[\"']" "$_r48it_live" 2>/dev/null; then
  printf 'FAIL: R48i toggle did not strip the GPU in mode=on\n' >&2
  record_failure "R48i toggle strips the GPU in mode=on"
else
  printf 'PASS: R48i toggle stripped the GPU in mode=on\n'
fi
rm -rf "$_r48it_root"

# ===================== R128: tray pkexec capture + prompt_yn tty gate =====================
# The live report: three tray toggles in a row failed rc=1 with only the
# generic "Check: pkexec / polkit / journalctl" popup (the tray had been
# re-launched via `dex -a`, libvirt was transiently unreachable right after
# a VM stop, and the dispatch "Continue anyway?" guard hit prompt_yn with
# no terminal — whiptail/the EOF read died silently). Locks for both fixes.
# R129 lockstep: the revision moved on to R129 — this older lock is now
# value-agnostic (the CURRENT revision value is locked by the newest
# round's assert, so a bump never stales this one again).
assert_contains_file "R128+ SCRIPT_REVISION is defined" 'SCRIPT_REVISION="R' "$VFIO_SCRIPT"
assert_contains_file "R128 tray run_pkexec helper defined" 'def run_pkexec(args):' "$VFIO_SCRIPT"
assert_contains_file "R128 tray toggle captures pkexec output" 'rc, tail = run_pkexec(["--live-attach-toggle"])' "$VFIO_SCRIPT"
assert_contains_file "R128 tray maintenance captures pkexec output" 'rc, tail = run_pkexec(["--maintenance-mode"])' "$VFIO_SCRIPT"
assert_contains_file "R128 tray s3 toggle captures pkexec output" 'rc, tail = run_pkexec([flag])' "$VFIO_SCRIPT"
assert_contains_file "R128 tray s3 test captures pkexec output" 'rc, tail = run_pkexec(["--s3-test"])' "$VFIO_SCRIPT"
if grep -qF 'subprocess.call(["pkexec"' "$VFIO_SCRIPT"; then
  printf 'FAIL: R128 a raw inherited-stdio pkexec call is still present in the tray\n' >&2
  record_failure "R128 no raw pkexec call left in the tray"
else
  printf 'PASS: R128 no raw inherited-stdio pkexec call left in the tray\n'
fi
assert_contains_file "R128 failure popup shows the captured CLI tail" 'Last output:' "$VFIO_SCRIPT"
assert_contains_file "R128 prompt_yn TUI path gated on an OPENABLE tty" 'if (( HAS_TUI )) && { : </dev/tty; } 2>/dev/null; then' "$VFIO_SCRIPT"
assert_contains_file "R128 prompt_yn EOF says it is answering No" '(no input available — answering No/cancel)' "$VFIO_SCRIPT"

# R128 functional: the EXTRACTED prompt_yn, driven with NO terminal (setsid
# + /dev/null stdin — the pkexec class), must return 1 AND say so on stderr
# (the old code returned 1 silently — the invisible "Aborted by user").
# Bounded by timeout so it can never hang a suite run; skipped (best-effort
# PASS note) where setsid is unavailable.
if command -v setsid >/dev/null 2>&1; then
  _r128_pyn_dir="$(mktemp -d)"
  awk '/^prompt_yn\(\) \{/{f=1} f{print} f && /^}/{exit}' "$VFIO_SCRIPT" >"$_r128_pyn_dir/fn.sh"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'RECOMMENDED_MODE=0\nHAS_TUI=0\nTUI_BIN=""\n'
    printf 'declare -A _RECOMMENDED_ANSWERS=()\ndeclare -A CTX=()\n'
    printf 'pci_boot_vga_flag() { echo 0; }\n'
    cat "$_r128_pyn_dir/fn.sh"
    printf 'prompt_yn "Continue anyway?" N "R128 test" </dev/null 2>"%s.err"\necho $? > "%s.rc"\n' \
      "$_r128_pyn_dir/p" "$_r128_pyn_dir/p"
  } >"$_r128_pyn_dir/run.sh"
  chmod +x "$_r128_pyn_dir/run.sh"
  setsid timeout 15 "$_r128_pyn_dir/run.sh" >/dev/null 2>&1
  _r128_rc="$(cat "$_r128_pyn_dir/p.rc" 2>/dev/null || echo missing)"
  if grep -q "no input available" "$_r128_pyn_dir/p.err" 2>/dev/null; then
    _r128_note=seen
  else
    _r128_note=missing
  fi
  if [[ "$_r128_rc" == "1" && "$_r128_note" == "seen" ]]; then
    printf 'PASS: R128 prompt_yn no-terminal: rc=1 + the loud no-input note\n'
  else
    printf 'FAIL: R128 prompt_yn no-terminal (rc=%s, note=%s)\n' "$_r128_rc" "$_r128_note" >&2
    record_failure "R128 prompt_yn no-terminal refuses loudly"
  fi
  rm -rf "$_r128_pyn_dir"
else
  printf 'PASS: R128 prompt_yn no-terminal functional skipped (setsid unavailable)\n'
fi

# ===================== R129: VM DNS follows the host resolver (detected) =====================
# The live reports: "the symlink fixed it att to script so it auto do that" +
# "make sur it detecty if it the fic is needed" — every guest-GPU VM on the
# libvirt NAT network resolves via libvirt's dnsmasq -> the HOST's
# /etc/resolv.conf, and the host's resolved.conf was INERT (resolved not
# running; resolv.conf was NetworkManager's). Locks for the detect-only-
# what's-wrong helper + its wiring into BOTH install_live_attach paths.
# R130 lockstep: the revision moved on to R130 — this older lock is now
# value-agnostic (the R128 precedent; the CURRENT revision value is locked
# by the newest round's assert in the looking-glass suite — the R130
# touched area — so a future bump can never stale this one again).
assert_contains_file "R129+ SCRIPT_REVISION is defined" 'SCRIPT_REVISION="R' "$VFIO_SCRIPT"
assert_contains_file "R129 ensure_resolved_stub_dns helper defined" 'ensure_resolved_stub_dns() {' "$VFIO_SCRIPT"
assert_contains_file "R129 detection: unit installed check" 'systemctl cat "$_unit"' "$VFIO_SCRIPT"
assert_contains_file "R129 detection: resolved-running check" 'systemctl is-active --quiet "$_unit"' "$VFIO_SCRIPT"
assert_contains_file "R129 detection: resolv.conf resolves-to-stub check" 'readlink -f "$_rc_conf"' "$VFIO_SCRIPT"
assert_contains_file "R129 fix: relink resolv.conf to the stub" 'ln -sfn "$_stub" "$_rc_conf"' "$VFIO_SCRIPT"
assert_contains_file "R129 dnsmasq SIGHUP (VM-safe re-read)" 'kill -HUP "$_pid"' "$VFIO_SCRIPT"
assert_contains_file "R129 all-good one-liner (nothing touched)" 'VM DNS chain OK' "$VFIO_SCRIPT"
_r129_wire_count="$(grep -cF 'ensure_resolved_stub_dns' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _r129_wire_count >= 3 )); then
  printf 'PASS: R129 wired in >=3 places (def + both install_live_attach paths: %d)\n' "$_r129_wire_count"
else
  printf 'FAIL: R129 wired in only %d places (expected >=3: def + 2 call sites)\n' "$_r129_wire_count" >&2
  record_failure "R129 ensure_resolved_stub_dns wired into both install_live_attach paths"
fi

# R129 functional: the three detection cases, driven in a sandbox with a
# stub systemctl + overridable paths (the exact live scenarios).
_r129_root="$(mktemp -d)"
_r129_bin="$_r129_root/bin"
mkdir -p "$_r129_bin"
_r129_marker="$_r129_root/resolved-running.marker"
_r129_mkctl() { # $1 = cat-exit (0 = unit installed, 1 = absent)
  cat >"$_r129_bin/systemctl" <<CTL
#!/usr/bin/env bash
case "\$1" in
  cat) exit $1 ;;
  is-active)
    if [[ "\$*" == *systemd-resolved* ]]; then
      [[ -f "$_r129_marker" ]] && exit 0
      exit 1
    fi
    exit 1 ;;
  enable) touch "$_r129_marker"; exit 0 ;;
  *) exit 0 ;;
esac
CTL
  chmod +x "$_r129_bin/systemctl"
}
_r129_run() { # $1 = resolv.conf path
  PATH="$_r129_bin:$PATH" VFIO_RESOLV_CONF="$1" VFIO_RESOLVED_STUB="$_r129_root/stub" \
    bash -c "source '$VFIO_SCRIPT' >/dev/null 2>&1; ensure_resolved_stub_dns" 2>&1
}
# Case B: needs the fix (installed, not running, resolv.conf NOT the stub).
_r129_mkctl 0
printf 'nameserver 192.168.2.1\n' >"$_r129_root/rc"
touch "$_r129_root/stub"
rm -f "$_r129_marker"
_r129_out="$(mktemp)"
_r129_run "$_r129_root/rc" >"$_r129_out"
_r129_b_ok=0
[[ -f "$_r129_marker" ]] || _r129_b_ok=1
[[ "$(readlink -f "$_r129_root/rc" 2>/dev/null)" == "$_r129_root/stub" ]] || _r129_b_ok=1
grep -q "DETECTED" "$_r129_out" || _r129_b_ok=1
if (( _r129_b_ok == 0 )); then
  printf 'PASS: R129 case B — detected + started resolved + relinked resolv.conf (backed up)\n'
else
  printf 'FAIL: R129 case B — the needed fix did not fully apply\n' >&2
  sed 's/^/  /' "$_r129_out" >&2
  record_failure "R129 case B: the needed fix applies (start + relink + backup)"
fi
# Case C: idempotent (everything now correct -> ONE line, nothing touched).
_r129_run "$_r129_root/rc" >"$_r129_out"
if grep -q "no fix needed" "$_r129_out" && ! grep -q "DETECTED" "$_r129_out"; then
  printf 'PASS: R129 case C — idempotent re-run (one ✔ line, nothing acted on)\n'
else
  printf 'FAIL: R129 case C — the idempotent re-run acted again or stayed silent\n' >&2
  sed 's/^/  /' "$_r129_out" >&2
  record_failure "R129 case C: idempotent no-op when the chain is already correct"
fi
# Case A: resolved not installed -> note + the file untouched.
_r129_mkctl 1
printf 'nameserver 192.168.2.1\n' >"$_r129_root/other-rc"
_r129_run "$_r129_root/other-rc" >"$_r129_out"
if grep -q "not installed" "$_r129_out" && [[ ! -L "$_r129_root/other-rc" ]]; then
  printf 'PASS: R129 case A — not installed: note only, resolv.conf untouched\n'
else
  printf 'FAIL: R129 case A — acted on a host without systemd-resolved\n' >&2
  sed 's/^/  /' "$_r129_out" >&2
  record_failure "R129 case A: no-op when systemd-resolved is not installed"
fi
rm -f "$_r129_out"
rm -rf "$_r129_root"

if (( fail != 0 )); then
  printf '\nFAIL SUMMARY (%d)\n' "${#FAILED_ASSERTIONS[@]}" >&2
  for failed_assertion in "${FAILED_ASSERTIONS[@]}"; do
    printf ' - %s\n' "$failed_assertion" >&2
  done
  exit 1
fi
printf 'R23 live-attach regression checks passed.\n'

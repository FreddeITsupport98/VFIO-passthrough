#!/usr/bin/env bash
# R40 regression: Looking Glass host-side VM setup (absorbed from
# looking-glass-setup/look-setup.sh). Static wiring + functional python-patcher
# assertions for _lg_attach_shmem_to_vm (idempotent exit 3, dedup, validates),
# _lg_enable_vm_rebar / _lg_disable_vm_rebar. Does NOT need root or a real
# libvirt VM — it extracts the embedded python heredocs and runs them on a mock
# VM XML.
# shellcheck disable=SC2317,SC2329,SC2016
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
VFIO_SCRIPT="$PROJECT_ROOT/vfio.sh"

if [[ ! -f "$VFIO_SCRIPT" ]]; then
  printf 'FAIL: missing vfio.sh at %s\n' "$VFIO_SCRIPT" >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$VFIO_SCRIPT"

fail=0
FAILED_ASSERTIONS=()
record_failure() { FAILED_ASSERTIONS+=("$1"); fail=1; }
assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    printf 'PASS: %s\n' "$name"
  else
    printf 'FAIL: %s (expected="%s", got="%s")\n' "$name" "$expected" "$actual" >&2
    record_failure "$name"
  fi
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
assert_not_contains_file() {
  local name="$1" pattern="$2" file="$3"
  if grep -Fq -- "$pattern" "$file"; then
    printf 'FAIL: %s (unexpected pattern found: %s)\n' "$name" "$pattern" >&2
    record_failure "$name"
  else
    printf 'PASS: %s\n' "$name"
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

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

# ===================== Static wiring =====================
assert_contains_file "LG_SHMEM_TMPFILES constant present" 'LG_SHMEM_TMPFILES="/etc/tmpfiles.d/10-looking-glass.conf"' "$VFIO_SCRIPT"
assert_contains_file "LG_SHMEM_NODE constant present" 'LG_SHMEM_NODE="/dev/shm/looking-glass"' "$VFIO_SCRIPT"
assert_contains_file "LG_SHMEM_NAME constant present" 'LG_SHMEM_NAME="looking-glass"' "$VFIO_SCRIPT"
assert_contains_file "LG_CLIENT_BIN constant present" 'LG_CLIENT_BIN="/usr/local/bin/looking-glass-client"' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass function exists" 'install_looking_glass() {' "$VFIO_SCRIPT"
assert_contains_file "remove_looking_glass function exists" 'remove_looking_glass() {' "$VFIO_SCRIPT"
assert_contains_file "looking_glass_status function exists" 'looking_glass_status() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_attach_shmem_to_vm helper exists" '_lg_attach_shmem_to_vm() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_enable_vm_rebar helper exists" '_lg_enable_vm_rebar() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_disable_vm_rebar helper exists" '_lg_disable_vm_rebar() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_remove_shmem_from_vm helper exists" '_lg_remove_shmem_from_vm() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_generate_user_config helper exists" '_lg_generate_user_config() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_write_tmpfiles helper exists" '_lg_write_tmpfiles() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_resize_shmem helper exists" '_lg_resize_shmem() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_setup_security helper exists" '_lg_setup_security() {' "$VFIO_SCRIPT"
assert_contains_file "parse_args handles --install-looking-glass" '--install-looking-glass)' "$VFIO_SCRIPT"
assert_contains_file "parse_args handles --remove-looking-glass" '--remove-looking-glass)' "$VFIO_SCRIPT"
assert_contains_file "MODE comment lists install-looking-glass" 'install-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "MODE comment lists remove-looking-glass" 'remove-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "main dispatch install-looking-glass" '"install-looking-glass"' "$VFIO_SCRIPT"
assert_contains_file "main dispatch remove-looking-glass" '"remove-looking-glass"' "$VFIO_SCRIPT"
assert_contains_file "menu has Set up Looking Glass option" 'Set up Looking Glass' "$VFIO_SCRIPT"
assert_contains_file "menu has Remove Looking Glass option" 'Remove Looking Glass' "$VFIO_SCRIPT"
assert_contains_file "fish completion includes --install-looking-glass" 'complete -c $cmd -l install-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "fish completion includes --remove-looking-glass" 'complete -c $cmd -l remove-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "bash completion opts include install-looking-glass" '--install-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "zsh completion includes --install-looking-glass" "'--install-looking-glass[" "$VFIO_SCRIPT"
assert_contains_file "usage one-liner includes --install-looking-glass" '[--install-looking-glass]' "$VFIO_SCRIPT"
assert_contains_file "usage one-liner includes --remove-looking-glass" '[--remove-looking-glass]' "$VFIO_SCRIPT"
assert_contains_file "usage help has --install-looking-glass block" '  --install-looking-glass' "$VFIO_SCRIPT"
assert_contains_file "usage help has --remove-looking-glass block" '  --remove-looking-glass' "$VFIO_SCRIPT"
# R40b: compile/remove client functions + flags + menu + completions.
assert_contains_file "install_looking_glass_client function exists" 'install_looking_glass_client() {' "$VFIO_SCRIPT"
assert_contains_file "remove_looking_glass_client function exists" 'remove_looking_glass_client() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_binary_valid helper exists" '_lg_binary_valid() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_compile_from_source helper exists" '_lg_compile_from_source() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_set_vm_display_none helper exists" '_lg_set_vm_display_none() {' "$VFIO_SCRIPT"
assert_contains_file "_lg_restore_vm_display helper exists" '_lg_restore_vm_display() {' "$VFIO_SCRIPT"
assert_contains_file "_vm_tuning_status_block function exists" '_vm_tuning_status_block() {' "$VFIO_SCRIPT"
assert_contains_file "parse_args handles --install-looking-glass-client" '--install-looking-glass-client)' "$VFIO_SCRIPT"
assert_contains_file "parse_args handles --remove-looking-glass-client" '--remove-looking-glass-client)' "$VFIO_SCRIPT"
assert_contains_file "main dispatch install-looking-glass-client" '"install-looking-glass-client"' "$VFIO_SCRIPT"
assert_contains_file "main dispatch remove-looking-glass-client" '"remove-looking-glass-client"' "$VFIO_SCRIPT"
assert_contains_file "menu has Install (compile) looking-glass-client option" 'Install (compile) looking-glass-client' "$VFIO_SCRIPT"
assert_contains_file "menu has Remove looking-glass-client option" 'Remove looking-glass-client binary' "$VFIO_SCRIPT"
assert_contains_file "fish completion includes --install-looking-glass-client" 'complete -c $cmd -l install-looking-glass-client' "$VFIO_SCRIPT"
assert_contains_file "fish completion includes --remove-looking-glass-client" 'complete -c $cmd -l remove-looking-glass-client' "$VFIO_SCRIPT"
assert_contains_file "usage one-liner includes --install-looking-glass-client" '[--install-looking-glass-client]' "$VFIO_SCRIPT"
assert_contains_file "usage one-liner includes --remove-looking-glass-client" '[--remove-looking-glass-client]' "$VFIO_SCRIPT"
assert_contains_file "remove_looking_glass_client checks rpm -qf" 'rpm -qf' "$VFIO_SCRIPT"
assert_contains_file "remove_looking_glass_client checks dpkg -S" 'dpkg -S' "$VFIO_SCRIPT"
assert_contains_file "_vm_tuning_status_block called below menu" '_vm_tuning_status_block' "$VFIO_SCRIPT"
# R48d/R48f: the status block now shows a FULL 9-feature per-VM checklist (not just
# stealth/perf/LG). R48f split hypervisor-hide (core) and stealth-tune (cosmetic
# extension) into separate items. Assert the detection markers for the new features.
assert_contains_file "R48f status block line 1 has hypervisor-hide label" 'hypervisor-hide $_hh_sym' "$VFIO_SCRIPT"
assert_contains_file "R48f status block line 1 has stealth-tune label" 'stealth-tune $_st_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects vBIOS ROM injection" '<rom file=' "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects live-attach enrollment" '_la_list' "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects hugepages" "<hugepages" "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects virtio-win ISO path 1" 'VIRTIO_WIN_ISO_PATH' "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects virtio-win ISO path 2" 'VIRTIO_WIN_FALLBACK_ISO' "$VFIO_SCRIPT"
assert_contains_file "R48d status block detects SATA disks via bus count" "bus='sata'" "$VFIO_SCRIPT"
assert_contains_file "R48d status block builds 2 lines per VM" '_line1' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 2 has vBIOS" 'vBIOS $_vb_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 2 has live-attach" 'live-attach $_la_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 2 has hugepages" 'hugepages $_hp_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 2 has virtio-win" 'virtio-win $_vw_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 2 has disks-virtio" 'disks-virtio $_dk_sym' "$VFIO_SCRIPT"
assert_contains_file "R48d status block line 1 uses ultimate-perf label" 'ultimate-perf $_p_sym' "$VFIO_SCRIPT"
# R48g: LG detection is now anchored to the shmem named 'looking-glass'
# specifically (a shared _lg_vm_shmem_info helper) instead of matching ANY
# ivshmem-plain + grabbing the size from any <size> element. Also the
# install_looking_glass header now warns the user to compile the client FIRST.
assert_contains_file "R48g _lg_vm_shmem_info helper defined" '_lg_vm_shmem_info() {' "$VFIO_SCRIPT"
assert_contains_file "R48g _lg_vm_shmem_info anchors to looking-glass name" 'blk ~ /looking-glass/' "$VFIO_SCRIPT"
assert_contains_file "R48g checklist uses _lg_vm_shmem_info (not any ivshmem-plain)" '_lg_vm_shmem_info "$_xml"' "$VFIO_SCRIPT"
assert_contains_file "R48g install_looking_glass has compile-client-first disclaimer" 'PREREQUISITE: Looking Glass needs the looking-glass-client binary' "$VFIO_SCRIPT"
assert_contains_file "R48g install_looking_glass disclaimer names the client install flag" '--install-looking-glass-client' "$VFIO_SCRIPT"
# R48h: the disclaimer is SMART (silent ✔ when compiled, full warning only when
# not) + a new _lg_client_warn_if_missing helper wired before the LG prompts +
# the per-VM checklist appends 'compiled ✔/✖' to the LG detail.
assert_contains_file "R48h _lg_client_warn_if_missing helper defined" '_lg_client_warn_if_missing() {' "$VFIO_SCRIPT"
assert_contains_file "R48h smart disclaimer prints the brief ✔-compiled branch" 'already compiled at $LG_CLIENT_BIN' "$VFIO_SCRIPT"
assert_contains_file "R48h checklist appends compiled marker to LG detail" 'compiled $_lg_compiled_sym' "$VFIO_SCRIPT"
# R127 lockstep: the R48h call form changed in the R68 round (the distro/OBS-
# packaged /usr/bin/looking-glass-client is now a first-class client) — the
# checklist now ELF-validates BOTH client paths instead of the single
# $LG_CLIENT_BIN variable. Same intent, current form.
assert_contains_file "R48h/R68 checklist computes compiled marker via _lg_binary_valid (multi-path)" '_lg_binary_valid /usr/local/bin/looking-glass-client' "$VFIO_SCRIPT"
_lg_warn_count="$(grep -cF '_lg_client_warn_if_missing' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _lg_warn_count >= 3 )); then
  printf 'PASS: R48h _lg_client_warn_if_missing wired in >=3 places (def + 2 prompts: %d)\n' "$_lg_warn_count"
else
  printf 'FAIL: R48h _lg_client_warn_if_missing wired in only %d places (expected >=3)\n' "$_lg_warn_count" >&2
  record_failure "R48h _lg_client_warn_if_missing wired before the LG prompts"
fi
# R44/live-attach: _lg_set_vm_display_live_attach helper (the live-attach boot-
# display path, never video=none) MUST be defined, and install_looking_glass
# MUST branch on the live-attach mode (video=none for cold-attach / boot display
# for live-attach mode=on). In live-attach mode=on the GPU is ABSENT at boot, so
# video=none leaves Windows headless and the hot-attached GPU's display silently
# fails (black screen).
assert_contains_file "_lg_set_vm_display_live_attach helper exists" '_lg_set_vm_display_live_attach() {' "$VFIO_SCRIPT"
assert_contains_file "_vm_live_attach_mode_on helper exists" '_vm_live_attach_mode_on() {' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass branches on live-attach mode for video" '_vm_live_attach_mode_on' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass calls the live-attach display path" '_lg_set_vm_display_live_attach' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass sets video=none (cold-attach path)" 'video=none' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass sets the LG spice input block" 'Looking Glass input block' "$VFIO_SCRIPT"
# vBIOS is NOT duplicated in the LG path (vfio.sh already does vBIOS injection).
assert_contains_file "install_looking_glass notes vBIOS NOT touched" 'vBIOS is NOT touched here' "$VFIO_SCRIPT"
assert_contains_file "install_looking_glass notes client NOT auto-installed" 'client binary is NOT auto-installed' "$VFIO_SCRIPT"
# Recommended mode auto-answers Looking Glass = No (advanced opt-in).
assert_contains_file "recommended table: Looking Glass = No" '_RECOMMENDED_ANSWERS["Looking Glass"]=1' "$VFIO_SCRIPT"
# --reset removes Looking Glass.
assert_contains_file "reset calls remove_looking_glass" 'remove_looking_glass' "$VFIO_SCRIPT"
# R44/ReBAR vendor gate: the ReBAR sub-prompt is offered ONLY for NVIDIA (10de)
# / Intel (8086) guest GPUs. AMD (1002) skips it (a resized BAR0 breaks the
# Windows driver on RX 6900/9070 -> display engine fails -> black screen).
assert_contains_file "ReBAR sub-prompt gated by vendor case" '_rebar_vendor' "$VFIO_SCRIPT"
assert_contains_file "ReBAR offered for NVIDIA/Intel (10de|8086)" '10de|8086)' "$VFIO_SCRIPT"
assert_contains_file "ReBAR skipped for AMD (1002) with note" 'ReBAR 64-bit MMIO NOT offered for AMD' "$VFIO_SCRIPT"
# R44/LG video default: cold-attach defaults to video=none (the GPU is the
# only display via LG); live-attach mode=on keeps a virtio-gpu boot display.
assert_contains_file "LG video default none documented for cold-attach" "DEFAULT 'none' for cold-attach" "$VFIO_SCRIPT"
# Dynamic flow offers Looking Glass (both switcher + wizard).
_lg_dyn_count="$(grep -cF 'Set up Looking Glass (shared-memory display mirror) for the guest-GPU VM now?' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _lg_dyn_count >= 2 )); then
  printf 'PASS: dynamic flow offers Looking Glass in both switcher + wizard (%d)\n' "$_lg_dyn_count"
else
  printf 'FAIL: dynamic flow does NOT offer Looking Glass in both paths (only %d)\n' "$_lg_dyn_count" >&2
  record_failure "dynamic flow offers Looking Glass in both switcher + wizard"
fi

# ===================== Functional: extract + run shmem patcher =====================
# Extract the python heredoc inside _lg_attach_shmem_to_vm (the first <<'PYEOF'
# ... PYEOF block after the function definition).
lg_shmem_py="$tmp_dir/lg_shmem.py"
awk '
  /_lg_attach_shmem_to_vm\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_shmem_py"

if python3 -m py_compile "$lg_shmem_py" 2>/dev/null; then
  printf 'PASS: LG shmem patcher python compiles (py_compile)\n'
else
  printf 'FAIL: LG shmem patcher python does not compile\n' >&2
  record_failure "LG shmem patcher python compiles"
fi

# Mock VM XML (minimal, with a guest-GPU hostdev so it is a guest-GPU VM).
mock="$tmp_dir/mock.xml"
cat >"$mock" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
    </hostdev>
  </devices>
</domain>
XEOF

# --- Run 1: attach a 64MB shmem device (no existing shmem) ---
tuned="$tmp_dir/tuned.xml"
cp "$mock" "$tuned"
set +e
python3 - "$tuned" "64" "looking-glass" <"$lg_shmem_py" >/dev/null 2>&1
rc1=$?
set -e
assert_eq "shmem patcher exit 0 on first attach (no existing shmem)" "0" "$rc1"
# ElementTree.write serializes attributes with double quotes, so the temp
# XML (pre-virsh-define) uses double-quoted attributes (libvirt re-serializes
# to single quotes after define; _lg_vm_has_shmem greps the post-define XML).
assert_contains_file "shmem device added with name=looking-glass" 'name="looking-glass"' "$tuned"
assert_contains_file "shmem model ivshmem-plain" 'model type="ivshmem-plain"' "$tuned"
assert_contains_file "shmem size 64MB" '<size unit="M">64</size>' "$tuned"

# --- Run 2: re-run with same size -> idempotent (exit 3) ---
set +e
python3 - "$tuned" "64" "looking-glass" <"$lg_shmem_py" >/dev/null 2>&1
rc2=$?
set -e
assert_eq "shmem patcher idempotent (exit 3 on same-size re-run)" "3" "$rc2"

# --- Run 3: change size 64 -> 128 -> patches (exit 0), no duplicate ---
set +e
python3 - "$tuned" "128" "looking-glass" <"$lg_shmem_py" >/dev/null 2>&1
rc3=$?
set -e
assert_eq "shmem patcher exit 0 on size change" "0" "$rc3"
assert_contains_file "shmem size updated to 128MB" '<size unit="M">128</size>' "$tuned"
# Must NOT have two looking-glass shmem devices (dedup).
_dups="$(grep -c 'name="looking-glass"' "$tuned" 2>/dev/null || echo 0)"
assert_eq "shmem dedup (exactly one looking-glass device after size change)" "1" "$_dups"

# --- Run 4: validate the patched XML with virt-xml-validate (if available) ---
if command -v virt-xml-validate >/dev/null 2>&1; then
  if virt-xml-validate "$tuned" >/dev/null 2>&1; then
    printf 'PASS: shmem-tuned XML validates (virt-xml-validate)\n'
  else
    printf 'FAIL: shmem-tuned XML fails virt-xml-validate\n' >&2
    record_failure "shmem-tuned XML validates"
  fi
fi

# ===================== Functional: ReBAR patcher =====================
lg_rebar_en="$tmp_dir/lg_rebar_en.py"
awk '
  /_lg_enable_vm_rebar\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_rebar_en.py"

lg_rebar_dis="$tmp_dir/lg_rebar_dis.py"
awk '
  /_lg_disable_vm_rebar\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_rebar_dis.py"

if python3 -m py_compile "$lg_rebar_en.py" 2>/dev/null; then
  printf 'PASS: LG rebar-enable patcher python compiles\n'
else
  printf 'FAIL: LG rebar-enable patcher python does not compile\n' >&2
  record_failure "LG rebar-enable patcher python compiles"
fi
if python3 -m py_compile "$lg_rebar_dis.py" 2>/dev/null; then
  printf 'PASS: LG rebar-disable patcher python compiles\n'
else
  printf 'FAIL: LG rebar-disable patcher python does not compile\n' >&2
  record_failure "LG rebar-disable patcher python compiles"
fi

# Enable ReBAR on the tuned XML (already has shmem from above).
set +e
python3 - "$tuned" <"$lg_rebar_en.py" >/dev/null 2>&1
rc_reb1=$?
set -e
assert_eq "rebar-enable exit 0 on first enable" "0" "$rc_reb1"
assert_contains_file "rebar fw_cfg arg added" 'opt/ovmf/X-PciMmio64Mb' "$tuned"
# Idempotent: re-run -> exit 3.
set +e
python3 - "$tuned" <"$lg_rebar_en.py" >/dev/null 2>&1
rc_reb2=$?
set -e
assert_eq "rebar-enable idempotent (exit 3 on re-run)" "3" "$rc_reb2"
# Disable ReBAR -> exit 0, arg removed.
set +e
python3 - "$tuned" <"$lg_rebar_dis.py" >/dev/null 2>&1
rc_reb3=$?
set -e
assert_eq "rebar-disable exit 0 after enable" "0" "$rc_reb3"
assert_not_contains_file "rebar fw_cfg arg removed after disable" 'opt/ovmf/X-PciMmio64Mb' "$tuned"
# Disable again (not present) -> exit 3.
set +e
python3 - "$tuned" <"$lg_rebar_dis.py" >/dev/null 2>&1
rc_reb4=$?
set -e
assert_eq "rebar-disable idempotent (exit 3 when not present)" "3" "$rc_reb4"
# shmem device survives rebar toggle (rebar patcher must not drop shmem).
assert_contains_file "shmem device survives rebar toggle" 'name="looking-glass"' "$tuned"

# ===================== R40b/R42: Functional display patcher =====================
# _lg_set_vm_display_none: set <video><model type='none'/> + normalize spice to
# the Looking Glass input block (port=-1, autoport=no, <listen type='address'/>,
# <image compression='off'/> — a local 127.0.0.1 port for LG's PureSpice input).
# _lg_restore_vm_display: restore <video><model type='virtio' heads='1' primary='yes'/>.
lg_display_none_py="$tmp_dir/lg_display_none.py"
awk '
  /_lg_set_vm_display_none\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_display_none_py"

lg_display_restore_py="$tmp_dir/lg_display_restore.py"
awk '
  /_lg_restore_vm_display\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_display_restore_py"

if python3 -m py_compile "$lg_display_none_py" 2>/dev/null; then
  printf 'PASS: LG display-none patcher python compiles\n'
else
  printf 'FAIL: LG display-none patcher python does not compile\n' >&2
  record_failure "LG display-none patcher python compiles"
fi
if python3 -m py_compile "$lg_display_restore_py" 2>/dev/null; then
  printf 'PASS: LG display-restore patcher python compiles\n'
else
  printf 'FAIL: LG display-restore patcher python does not compile\n' >&2
  record_failure "LG display-restore patcher python compiles"
fi

# Mock XML with <video><model type='virtio'> and <graphics type='spice'><listen type='none'>.
mock_display="$tmp_dir/mock_display.xml"
cat >"$mock_display" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
    </hostdev>
    <graphics type="spice">
      <listen type="address" address="127.0.0.1"/>
    </graphics>
    <video>
      <model type="virtio" heads="1" primary="yes"/>
    </video>
  </devices>
</domain>
XEOF

# --- Run 1: set video=none + spice local-only ---
disp="$tmp_dir/disp.xml"
cp "$mock_display" "$disp"
set +e
python3 - "$disp" <"$lg_display_none_py" >/dev/null 2>&1
rc_dn1=$?
set -e
assert_eq "display-none exit 0 on first run" "0" "$rc_dn1"
assert_contains_file "video model set to none" 'type="none"' "$disp"
# R42: spice normalized to the Looking Glass input block (local 127.0.0.1 port).
assert_contains_file "spice graphics type spice" 'type="spice"' "$disp"
assert_contains_file "spice port=-1 (auto-alloc one insecure port)" 'port="-1"' "$disp"
assert_contains_file "spice autoport=no" 'autoport="no"' "$disp"
assert_contains_file "spice listen type=address (local 127.0.0.1)" 'listen type="address"' "$disp"
assert_contains_file "spice image compression=off (LG does its own compression)" 'compression="off"' "$disp"

# --- Run 2: idempotent (already none+local) -> exit 3 ---
set +e
python3 - "$disp" <"$lg_display_none_py" >/dev/null 2>&1
rc_dn2=$?
set -e
assert_eq "display-none idempotent (exit 3 on re-run)" "3" "$rc_dn2"

# --- Run 3: restore video to virtio ---
set +e
python3 - "$disp" <"$lg_display_restore_py" >/dev/null 2>&1
rc_dr1=$?
set -e
assert_eq "display-restore exit 0 after none" "0" "$rc_dr1"
assert_contains_file "video model restored to virtio" 'type="virtio"' "$disp"
assert_contains_file "video heads=1 preserved" 'heads="1"' "$disp"
assert_contains_file "video primary=yes preserved" 'primary="yes"' "$disp"
# spice input block stays after restore (restore only touches video, not spice).
assert_contains_file "spice listen stays address after restore" 'listen type="address"' "$disp"

# --- Run 4: restore idempotent (not currently 'none') -> exit 3 ---
set +e
python3 - "$disp" <"$lg_display_restore_py" >/dev/null 2>&1
rc_dr2=$?
set -e
assert_eq "display-restore idempotent (exit 3 when not none)" "3" "$rc_dr2"

# --- Run 5: validate the display-patched XML (if virt-xml-validate available) ---
if command -v virt-xml-validate >/dev/null 2>&1; then
  disp_val="$tmp_dir/disp_val.xml"
  cp "$mock_display" "$disp_val"
  python3 - "$disp_val" <"$lg_display_none_py" >/dev/null 2>&1 || true
  if virt-xml-validate "$disp_val" >/dev/null 2>&1; then
    printf 'PASS: display-none XML validates (virt-xml-validate)\n'
  else
    printf 'FAIL: display-none XML fails virt-xml-validate\n' >&2
    record_failure "display-none XML validates"
  fi
fi

# ===================== R127: maintenance-mode guard + define-safe none =====================
# Static wiring: the maintenance helper, the guard/notice text, the virtio
# flip, the honest define failure, the maintenance-aware _lg_apply_to_vm
# signature, and the define-safe none-conversion internals.
assert_contains_file "R127 _vm_maintenance_on helper defined" '_vm_maintenance_on() {' "$VFIO_SCRIPT"
# R130 lockstep: the revision lock is now VALUE-AGNOSTIC (the R128 precedent
# in live-attach-regression.sh) — it was left asserting the literal R127 by
# the R127 round and went stale the moment R128/R129 bumped the revision
# (this suite was skipped those rounds, so it never fired — and CI runs it
# on every push). Same intent, future-proof form; the CURRENT value is
# hard-locked by the newest round's assert (the R130 block below).
_r_rev_val="$(sed -n 's/^SCRIPT_REVISION="\(R[0-9][0-9]*\)"$/\1/p' "$VFIO_SCRIPT")"
if [[ -n "$_r_rev_val" ]]; then
  printf 'PASS: revision constant defined and well-formed (%s)\n' "$_r_rev_val"
else
  printf 'FAIL: SCRIPT_REVISION missing or malformed\n' >&2
  record_failure "revision constant defined and well-formed"
fi
assert_contains_file "R127 maintenance preflight banner in install_looking_glass" 'MAINTENANCE MODE IS ON (VMs below)' "$VFIO_SCRIPT"
assert_contains_file "R127 per-VM maintenance notice" 'MAINTENANCE MODE IS ON — the GPU is away' "$VFIO_SCRIPT"
assert_contains_file "R127 maintenance flips the display to the virtio boot display" 'flipping the display to the VIRTIO boot display' "$VFIO_SCRIPT"
assert_contains_file "R127 _lg_apply_to_vm maintenance guard note" 'maintenance mode ON — keeping the VIRTIO boot display' "$VFIO_SCRIPT"
assert_contains_file "R127 define failure no longer fakes success" 'the VM XML was NOT changed' "$VFIO_SCRIPT"
assert_contains_file "R127 define failure prints the real libvirt error" 'libvirt said:' "$VFIO_SCRIPT"
assert_contains_file "R127 install_live_attach passes the domain to _lg_apply_to_vm" '_lg_apply_to_vm "$_tmp_vm" "" "$_dom"' "$VFIO_SCRIPT"
assert_contains_file "R127 none-conversion strips the boot-display address pin" 'addr = video.find' "$VFIO_SCRIPT"
assert_contains_file "R127 none-conversion removes extra video devices" "devices.findall('video')[1:]" "$VFIO_SCRIPT"

# Functional A: _vm_maintenance_on — the flag file IS the maintenance state
# (it exists until a successful revert); honors the VFIO_DYNAMIC_DIR override
# the way every dynamic-state reader does. vfio.sh is sourced above, so the
# helper is live here.
_r127_dyn="$tmp_dir/dyn"
mkdir -p "$_r127_dyn"
VFIO_DYNAMIC_DIR="$_r127_dyn"
printf 'mode=on\nvideo_model=bochs\n' >"$_r127_dyn/maintenance-mode.win11"
if _vm_maintenance_on win11; then
  printf 'PASS: R127 _vm_maintenance_on detects the flag (maintenance ON)\n'
else
  printf 'FAIL: R127 _vm_maintenance_on missed the maintenance flag\n' >&2
  record_failure "R127 _vm_maintenance_on detects the maintenance flag"
fi
rm -f "$_r127_dyn/maintenance-mode.win11"
if _vm_maintenance_on win11; then
  printf 'FAIL: R127 _vm_maintenance_on true without the flag\n' >&2
  record_failure "R127 _vm_maintenance_on false without the flag"
else
  printf 'PASS: R127 _vm_maintenance_on false without the flag (maintenance OFF)\n'
fi
# shellcheck disable=SC2034 # restore the default for any later sourced-function use
VFIO_DYNAMIC_DIR="/var/lib/vfio-dynamic"

# Functional B: the none-conversion is DEFINE-SAFE. The live bug: maintenance
# / live-attach pin the boot display to a root-port (<video>...<address .../>),
# the old none-conversion stripped only the model attrs, the stale pin
# survived on a type='none' video, and virsh define failed SILENTLY (the ✔
# line still printed) — the VM never flipped to none.
mock_pinned="$tmp_dir/mock_pinned.xml"
cat >"$mock_pinned" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
    </hostdev>
    <graphics type="spice">
      <listen type="address" address="127.0.0.1"/>
    </graphics>
    <video>
      <model type="virtio" heads="1" primary="yes"/>
      <address type="pci" domain="0x0000" bus="0x09" slot="0x00" function="0x0"/>
    </video>
  </devices>
</domain>
XEOF
pinned="$tmp_dir/pinned.xml"
cp "$mock_pinned" "$pinned"
set +e
python3 - "$pinned" <"$lg_display_none_py" >/dev/null 2>&1
rc_pin1=$?
set -e
assert_eq "R127 display-none exit 0 on a pinned (maintenance-style) video" "0" "$rc_pin1"
assert_contains_file "R127 pinned video flipped to none" 'type="none"' "$pinned"
assert_not_contains_file "R127 stale boot-display address pin stripped (bus 0x09 gone)" 'bus="0x09"' "$pinned"
set +e
python3 - "$pinned" <"$lg_display_none_py" >/dev/null 2>&1
rc_pin2=$?
set -e
assert_eq "R127 display-none idempotent after the pin strip (exit 3)" "3" "$rc_pin2"

# Functional C: a SECOND <video> device is removed — libvirt hard-requires a
# 'none' video to be the only video device (RHBZ 1607825), so a stray second
# video would make the define fail too.
twovid="$tmp_dir/twovid.xml"
cp "$mock_pinned" "$twovid"
python3 - "$twovid" <<'PYXEOF' >/dev/null 2>&1 || true
import sys, xml.etree.ElementTree as ET
p = sys.argv[1]
t = ET.parse(p); d = t.getroot().find('devices')
v2 = ET.SubElement(d, 'video'); ET.SubElement(v2, 'model', {'type': 'virtio', 'heads': '1'})
t.write(p)
PYXEOF
_nvid_before="$(grep -c '<video>' "$twovid" 2>/dev/null || echo 0)"
set +e
python3 - "$twovid" <"$lg_display_none_py" >/dev/null 2>&1
rc_2v=$?
set -e
assert_eq "R127 two videos before the patch" "2" "$_nvid_before"
assert_eq "R127 display-none exit 0 with two videos" "0" "$rc_2v"
_nvid_after="$(grep -c '<video>' "$twovid" 2>/dev/null || echo 0)"
assert_eq "R127 extra <video> removed (none must be the only video)" "1" "$_nvid_after"
assert_contains_file "R127 two-video flip lands on none" 'type="none"' "$twovid"

# ===================== R44/live-attach: Functional live-attach display patcher =====================
# _lg_set_vm_display_live_attach: normalize spice to the LG input block BUT ensure
# the VM KEEPS a boot display (virtio-gpu), NEVER video=none. In live-attach
# mode=on the GPU is absent at boot; video=none leaves Windows headless and the
# hot-attached GPU's display silently fails (black screen). The patcher flips an
# existing video=none -> virtio and normalizes the spice graphics block.
lg_display_la_py="$tmp_dir/lg_display_la.py"
awk '
  /_lg_set_vm_display_live_attach\(\)/ { in_fn=1 }
  in_fn && /<<.PYEOF./ { grab=1; next }
  grab && /^PYEOF$/ { grab=0; in_fn=0 }
  grab { print }
' "$VFIO_SCRIPT" > "$lg_display_la_py"

if python3 -m py_compile "$lg_display_la_py" 2>/dev/null; then
  printf 'PASS: LG display-live-attach patcher python compiles\n'
else
  printf 'FAIL: LG display-live-attach patcher python does not compile\n' >&2
  record_failure "LG display-live-attach patcher python compiles"
fi

# Mock XML #1: video=none (the broken state _lg_apply_to_vm used to leave) -> must flip to virtio.
mock_la_none="$tmp_dir/mock_la_none.xml"
cat >"$mock_la_none" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
    </hostdev>
    <graphics type="spice">
      <listen type="address" address="127.0.0.1"/>
    </graphics>
    <video>
      <model type="none"/>
    </video>
  </devices>
</domain>
XEOF
# Mock XML #2: no video at all -> must add a virtio boot display.
mock_la_novideo="$tmp_dir/mock_la_novideo.xml"
cat >"$mock_la_novideo" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
    </hostdev>
    <graphics type="spice">
      <listen type="address" address="127.0.0.1"/>
    </graphics>
  </devices>
</domain>
XEOF

# --- Run 1: video=none -> flip to virtio (the live-attach boot display) ---
la1="$tmp_dir/la1.xml"
cp "$mock_la_none" "$la1"
set +e
python3 - "$la1" <"$lg_display_la_py" >/dev/null 2>&1
rc_la1=$?
set -e
assert_eq "live-attach display patcher exit 0 on video=none -> virtio" "0" "$rc_la1"
assert_contains_file "live-attach video flipped none -> virtio (boot display)" 'type="virtio"' "$la1"
assert_not_contains_file "live-attach video is NOT none (boot display kept)" 'type="none"' "$la1"
assert_contains_file "live-attach video heads=1" 'heads="1"' "$la1"
assert_contains_file "live-attach video primary=yes" 'primary="yes"' "$la1"
assert_contains_file "live-attach spice normalized (port=-1)" 'port="-1"' "$la1"
assert_contains_file "live-attach spice normalized (autoport=no)" 'autoport="no"' "$la1"
assert_contains_file "live-attach spice listen type=address" 'listen type="address"' "$la1"
assert_contains_file "live-attach spice image compression=off" 'compression="off"' "$la1"

# --- Run 2: idempotent (already virtio + LG spice block) -> exit 3 ---
set +e
python3 - "$la1" <"$lg_display_la_py" >/dev/null 2>&1
rc_la2=$?
set -e
assert_eq "live-attach display patcher idempotent (exit 3 on re-run)" "3" "$rc_la2"

# --- Run 3: no video element -> add a virtio boot display ---
la3="$tmp_dir/la3.xml"
cp "$mock_la_novideo" "$la3"
set +e
python3 - "$la3" <"$lg_display_la_py" >/dev/null 2>&1
rc_la3=$?
set -e
assert_eq "live-attach display patcher exit 0 on missing video (adds boot display)" "0" "$rc_la3"
assert_contains_file "live-attach adds virtio boot display on missing video" 'type="virtio"' "$la3"
assert_contains_file "live-attach added video heads=1" 'heads="1"' "$la3"
assert_contains_file "live-attach added video primary=yes" 'primary="yes"' "$la3"

# --- Run 4: validate the live-attach-patched XML (if virt-xml-validate available) ---
if command -v virt-xml-validate >/dev/null 2>&1; then
  if virt-xml-validate "$la1" >/dev/null 2>&1; then
    printf 'PASS: live-attach display XML validates (virt-xml-validate)\n'
  else
    printf 'FAIL: live-attach display XML fails virt-xml-validate\n' >&2
    record_failure "live-attach display XML validates"
  fi
fi

# --- Run 5: boot-display pin OFF the GPU/audio reserved guest buses ---
# _lg_set_vm_display_live_attach MUST pin the virtio-gpu boot display to a free
# pcie-root-port whose bus is NOT the GPU's (0x06) or audio's (0x07) reserved
# guest bus (VFIO_LA_RESERVED_GUEST_BUSES). Otherwise libvirt auto-places the
# boot display on the GPU's freed root-port at boot (mode=on strips the GPU)
# and the later GPU hot-attach (keep-guest-address 0x06) collides -> libvirt
# reassigns the GPU to another bus -> Windows sees a new device -> Code 28
# "no driver installed". Root-cause fix for the hotplug "no driver installed"
# symptom on a primed VM.
mock_la_pin="$tmp_dir/mock_la_pin.xml"
cat >"$mock_la_pin" <<'XEOF'
<domain type="kvm">
  <name>win11</name>
  <memory unit="KiB">8388608</memory>
  <vcpu placement="static">4</vcpu>
  <devices>
    <controller type="pci" index="5" model="pcie-root-port"/>
    <controller type="pci" index="6" model="pcie-root-port"/>
    <controller type="pci" index="7" model="pcie-root-port"/>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x0"/></source>
      <address type="pci" domain="0x0000" bus="0x06" slot="0x00" function="0x0"/>
    </hostdev>
    <hostdev mode="subsystem" type="pci" managed="yes">
      <source><address domain="0x0000" bus="0x0e" slot="0x00" function="0x1"/></source>
      <address type="pci" domain="0x0000" bus="0x07" slot="0x00" function="0x0"/>
    </hostdev>
    <graphics type="spice">
      <listen type="address" address="127.0.0.1"/>
    </graphics>
    <video>
      <model type="none"/>
    </video>
  </devices>
</domain>
XEOF
la5="$tmp_dir/la5.xml"
cp "$mock_la_pin" "$la5"
set +e
VFIO_LA_RESERVED_GUEST_BUSES="0x06,0x07" python3 - "$la5" <"$lg_display_la_py" >/dev/null 2>&1
rc_la5=$?
set -e
assert_eq "live-attach display patcher exit 0 on pin run (video=none -> virtio + pin)" "0" "$rc_la5"
assert_contains_file "live-attach boot display pinned off GPU/audio bus (to 0x05)" 'bus="0x05"' "$la5"

# ===================== R48j: Fedora build-deps before source compile + LIVE build output + progress =====================
# Bug 1: on the Fedora/dnf path, when the COPR package failed and the code fell
# back to _lg_compile_from_source, it NEVER installed the Fedora build deps
# (the apt branch installs deps first; the dnf branch did not), so the clone +
# cmake + make died on missing headers and the binary was never produced.
# Bug 2: _lg_compile_from_source returned 0/1 via `printf '0'`/`printf '1'` on
# STDOUT, and the caller did `_ok=$(_lg_compile_from_source)` which captures ALL
# of stdout — so every note() + the build output + the log tail were SWALLOWED
# into $_ok and never reached the terminal (the user saw nothing for minutes,
# then just the final error). R48j-fix: the function now returns via EXIT CODE,
# tees the clone/cmake/make output to BOTH the terminal (live progress — git's
# clone %, cmake config, make compiling each file) AND $LG_BUILD_LOG (failure
# tail preserved), adds --progress to git clone, and prints step indicators
# (1/4 ... 4/4). The deps install also shows dnf/apt's own download progress.
assert_contains_file "R48j dnf fallback installs Fedora build deps" 'Installing Looking Glass client build dependencies (Fedora' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback deps note mentions dnf download progress" 'dnf shows download progress' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback installs spice-protocol" 'spice-protocol' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback installs libglvnd-devel" 'libglvnd-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback installs wayland-protocols-devel" 'wayland-protocols-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback installs pipewire-devel" 'pipewire-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j dnf fallback installs libdecor-devel" 'libdecor-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j apt fallback deps note mentions apt download progress" 'apt shows download progress' "$VFIO_SCRIPT"
assert_contains_file "R48j LG_BUILD_LOG constant defined" 'LG_BUILD_LOG="/tmp/looking-glass-client-build.log"' "$VFIO_SCRIPT"
# R132 lockstep: the clone line gained the --branch pin (VFIO_LG_CLIENT_REF)
# and a cached-clone reuse path — the tee-to-terminal+log contract (the R48j
# intent) is unchanged.
assert_contains_file "R48j/R132 clone tees to terminal + log (now with the ref pin)" 'git clone --progress --recurse-submodules --branch "$_ref" https://github.com/gnif/LookingGlass.git "$_src" 2>&1 | tee -a "$LG_BUILD_LOG"' "$VFIO_SCRIPT"
_cmretry_fn="$(sed -n '/^_lg_cmake_with_retry()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48j/R48j-cross _lg_cmake_with_retry tees cmake to terminal + log" \
  'cmake -G "$_gen" "$@" ../) 2>&1 | tee -a "$LG_BUILD_LOG"' \
  "$_cmretry_fn"
assert_contains_file "R48j compile helper tees make to terminal + log" '"$_builder" -j"$_nproc") 2>&1 | tee -a "$LG_BUILD_LOG"' "$VFIO_SCRIPT"
assert_contains_file "R48j compile helper prints log tail on clone failure" '_lg_dump_log_tail "$LG_BUILD_LOG"' "$VFIO_SCRIPT"
assert_contains_file "R48j _lg_dump_log_tail helper defined" '_lg_dump_log_tail() {' "$VFIO_SCRIPT"
assert_contains_file "R48j _lg_dump_log_tail prints log path note" 'Full build log kept at' "$VFIO_SCRIPT"
assert_contains_file "R48j compile helper prints Step 1/4 clone indicator" 'Step 1/4: Cloning Looking Glass source' "$VFIO_SCRIPT"
assert_contains_file "R48j compile helper prints Step 3/4 build indicator" 'Step 3/4: Building with' "$VFIO_SCRIPT"
assert_contains_file "R48j compile helper prints Step 4/4 install indicator" 'Step 4/4: Installing binary to' "$VFIO_SCRIPT"
# R48j-fix: the function must return via EXIT CODE, not stdout printf. The old
# `printf '0'`/`printf '1'` on stdout got captured by `_ok=$(...)` and hid all
# the diagnostics. Assert the stdout-printf return is GONE from the function body.
_lg_compile_fn_body="$(sed -n '/^_lg_compile_from_source()/,/^}/p' "$VFIO_SCRIPT")"
if printf '%s\n' "$_lg_compile_fn_body" | grep -Fq "printf '0'"; then
  printf 'FAIL: R48j-fix _lg_compile_from_source still returns via stdout printf (swallowed diagnostics)\n' >&2
  record_failure "R48j-fix compile helper returns via exit code (no stdout printf)"
else
  printf 'PASS: R48j-fix compile helper returns via exit code (no stdout printf)\n'
fi
# The caller must NOT capture stdout (the old `_ok=$(_lg_compile_from_source)`);
# it should use the exit code so diagnostics reach the terminal.
assert_contains_file "R48j-fix dnf caller uses exit code (no stdout capture)" '_lg_compile_from_source && _ok=1 || _ok=0' "$VFIO_SCRIPT"
# The old full-silence redirect on every step must be gone (no bare >/dev/null 2>&1
# after the git clone/cmake/make lines in the compile helper).
_lg_old_silence_count="$(awk '/_lg_compile_from_source\(\)/{in_fn=1} in_fn&&/git clone --recurse-submodules.*>\/dev\/null 2>&1/{c++} in_fn&&/cmake -G.*>\/dev\/null 2>&1/{c++} in_fn&&/"\$_builder" -j.*>\/dev\/null 2>&1/{c++} /^}/{if(in_fn){in_fn=0}} END{print c+0}' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _lg_old_silence_count == 0 )); then
  printf 'PASS: R48j compile helper no longer fully silences clone/cmake/make (%d old-redirects)\n' "$_lg_old_silence_count"
else
  printf 'FAIL: R48j compile helper still fully silences clone/cmake/make (%d old-redirects remain)\n' "$_lg_old_silence_count" >&2
  record_failure "R48j compile helper no longer fully silences clone/cmake/make"
fi
# Sanity: the build log is actually USED (output tee'd via $LG_BUILD_LOG, not
# dropped). Count lines referencing LG_BUILD_LOG inside the compile helper (the
# : >"$LG_BUILD_LOG" init + clone/cmake/make/cp tee redirects + the tail call).
_lg_log_refs="$(awk '/_lg_compile_from_source\(\)/{in_fn=1} in_fn&&/LG_BUILD_LOG/{c++} in_fn&&/^}/{in_fn=0} END{print c+0}' "$VFIO_SCRIPT" 2>/dev/null || echo 0)"
if (( _lg_log_refs >= 5 )); then
  printf 'PASS: R48j build log referenced on %d line(s) inside compile helper (init + clone + cmake + make + cp + tail)\n' "$_lg_log_refs"
else
  printf 'FAIL: R48j build log referenced on only %d line(s) (expected >=5: init + clone + cmake + make + cp/tail)\n' "$_lg_log_refs" >&2
  record_failure "R48j build log referenced on enough lines inside compile helper"
fi

# ===================== R48j-cross: openSUSE / Void / Gentoo build-dep branches =====================
# The compile fallback previously only handled dnf / pacman / apt. R48j-cross
# adds the official Looking Glass wiki build-dependency lists for openSUSE
# (zypper), Void (xbps-install), and Gentoo (emerge), and aligns the Arch list
# with the wiki (libgl/libegl, ttf-dejavu, libsamplerate). Each branch shows the
# package manager's own download progress live and then calls the shared
# _lg_compile_from_source (exit-code return) so diagnostics reach the terminal.
assert_contains_file "R48j-cross detects openSUSE (zypper)" 'Detected openSUSE-family (zypper).' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs spice-protocol-devel" 'spice-protocol-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs libglvnd-devel" 'libglvnd-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs wayland-protocols-devel" 'wayland-protocols-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs libdecor-devel" 'libdecor-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs pipewire-devel" 'pipewire-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper installs libsamplerate-devel" 'libsamplerate-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross zypper notes download progress" 'zypper shows download progress' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross detects Void (xbps-install)" 'Detected Void Linux (xbps).' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs spice-protocol" 'spice-protocol' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs libglvnd-devel" 'libglvnd-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs wayland-devel" 'wayland-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs libdecor-devel" 'libdecor-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs pipewire-devel" 'pipewire-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps installs dejavu-fonts-ttf" 'dejavu-fonts-ttf' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross xbps notes download progress" 'xbps shows download progress' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross detects Gentoo (emerge)" 'Detected Gentoo (emerge).' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge installs spice-protocol" 'app-emulation/spice-protocol' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge installs libglvnd" 'media-libs/libglvnd' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge installs wayland-protocols" 'dev-libs/wayland-protocols' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge installs libdecor" 'gui-libs/libdecor' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge installs libsamplerate" 'media-libs/libsamplerate' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross emerge notes build progress" 'emerge shows build progress' "$VFIO_SCRIPT"
# Arch list aligned with the official wiki (libgl/libegl, ttf-dejavu, libsamplerate).
assert_contains_file "R48j-cross Arch aligned: installs libgl" 'libgl libegl' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross Arch aligned: installs ttf-dejavu" 'ttf-dejavu' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross Arch aligned: installs libsamplerate" 'libsamplerate' "$VFIO_SCRIPT"
assert_contains_file "R48j-cross Arch notes download progress" 'pacman shows download progress' "$VFIO_SCRIPT"
# Each new branch must call _lg_compile_from_source (exit-code return) so the
# live build output + diagnostics are NOT swallowed by stdout capture.
assert_contains_file "R48j-cross zypper calls compile via exit code" '_lg_compile_from_source && _ok=1 || _ok=0' "$VFIO_SCRIPT"
# The fallback error message must name all six package managers now.
assert_contains_file "R48j-cross fallback error names all six package managers" 'dnf/pacman/apt/zypper/xbps-install/emerge' "$VFIO_SCRIPT"
# Sanity: the install function body must reference all six package-manager checks.
_lg_install_fn_body="$(sed -n '/^install_looking_glass_client()/,/^}/p' "$VFIO_SCRIPT")"
_lg_pm_count="$(printf '%s\n' "$_lg_install_fn_body" | grep -cE 'have_cmd (dnf|pacman|apt-get|zypper|xbps-install|emerge)')"
if (( _lg_pm_count >= 6 )); then
  printf 'PASS: R48j-cross install body checks all 6 package managers (%d)\n' "$_lg_pm_count"
else
  printf 'FAIL: R48j-cross install body only checks %d package manager(s) (expected >=6)\n' "$_lg_pm_count" >&2
  record_failure "R48j-cross install body checks all 6 package managers"
fi

# ===================== R48j-selfheal: auto-install missing deps + cmake retry =====================
# Bug: the bleeding-edge Looking Glass master CMakeLists requires fuse3>=3.10
# (via pkg_check_modules), which was NOT in any of the up-front dep lists, so
# cmake configure died with "The following required packages were not found: -
# fuse3>=3.10" and the build aborted. R48j-selfheal adds fuse3 to every distro's
# up-front dep list AND makes cmake self-healing: on a missing pkg-config module
# failure, parse the error, map the module(s) to distro packages, auto-install
# them, and retry (caps at 3 attempts so a non-missing-module failure does not
# loop forever).
assert_contains_file "R48j-selfheal _lg_pkg_to_distro_pkg helper defined" '_lg_pkg_to_distro_pkg() {' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal _lg_install_pkgs helper defined" '_lg_install_pkgs() {' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal _lg_extract_missing_modules helper defined" '_lg_extract_missing_modules() {' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal _lg_cmake_with_retry helper defined" '_lg_cmake_with_retry() {' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal _lg_compile_from_source uses _lg_cmake_with_retry" '_lg_cmake_with_retry "$_build" "$_gen" -DENABLE_BACKTRACE=no' "$VFIO_SCRIPT"
# fuse3 is now in EVERY distro's up-front dep list (so the known gap is closed).
assert_contains_file "R48j-selfheal dnf installs fuse3-devel" 'fuse3-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal pacman installs fuse3" 'fuse3' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal apt installs libfuse3-dev" 'libfuse3-dev' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal zypper installs fuse3-devel" 'fuse3-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal xbps installs fuse3-devel" 'fuse3-devel' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal emerge installs sys-fs/fuse:3" 'sys-fs/fuse:3' "$VFIO_SCRIPT"
# The extractor parses the cmake "required packages were not found" block.
_extract_fn="$(sed -n '/^_lg_extract_missing_modules()/,/^}/p' "$VFIO_SCRIPT")"
assert_contains_text \
  "R48j-selfheal extractor parses the missing-packages block" \
  'The following required packages were not found:' \
  "$_extract_fn"
assert_contains_text \
  "R48j-selfheal retry caps attempts at 3" \
  '_max=3' \
  "$_cmretry_fn"
assert_contains_text \
  "R48j-selfheal retry calls _lg_install_pkgs to auto-install" \
  '_lg_install_pkgs "${_lg_pm:-}" $_pkgs' \
  "$_cmretry_fn"
assert_contains_text \
  "R48j-selfheal retry prints the missing-modules display" \
  'missing pkg-config module(s): $_miss_disp' \
  "$_cmretry_fn"
assert_contains_text \
  "R48j-selfheal retry maps fuse3 module to dnf fuse3-devel" \
  'fuse3-devel' \
  "$(sed -n '/^_lg_pkg_to_distro_pkg()/,/^}/p' "$VFIO_SCRIPT")"
# _lg_pm is set per-branch so the retry helper knows which package manager to use.
assert_contains_file "R48j-selfheal dnf branch sets _lg_pm=dnf" '_lg_pm="dnf"' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal pacman branch sets _lg_pm=pacman" '_lg_pm="pacman"' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal apt branch sets _lg_pm=apt-get" '_lg_pm="apt-get"' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal zypper branch sets _lg_pm=zypper" '_lg_pm="zypper"' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal xbps branch sets _lg_pm=xbps-install" '_lg_pm="xbps-install"' "$VFIO_SCRIPT"
assert_contains_file "R48j-selfheal emerge branch sets _lg_pm=emerge" '_lg_pm="emerge"' "$VFIO_SCRIPT"

# ===================== R130: git/cmake auto-install for the source build =====================
# The live case: `vfio --install-looking-glass-client --no-tui` on a fresh
# SparkyLinux/Debian host installed every apt build dep green and then died
# at the compile's hard "ERROR: git is not installed" abort — the apt list
# simply never contained git (dpkg: git was only installed manually an hour
# later). R130: git is in EVERY distro's up-front dep list, and the new
# _lg_ensure_build_cmds auto-installs git + cmake via the detected $_lg_pm at
# compile time (the R59/R60/R61 ensure_* pattern: no prompts, have_cmd
# re-check as the success criterion, the exact manual command on failure).
# R133 lockstep: the revision moved on to R133 — the CURRENT value is
# hard-locked here (the newest round owns the hard lock; the older rounds'
# locks above are value-agnostic so a future bump can never stale them).
# R133 also restored the header-comment lock (the top-of-file "Revision:"
# line had drifted from the constant through R131/R132 — the R49 rule).
assert_contains_file "R133 revision constant bumped to R133" 'SCRIPT_REVISION="R133"' "$VFIO_SCRIPT"
assert_contains_file "R133 header revision line matches the constant" '# Revision: R133 — bumped on every change' "$VFIO_SCRIPT"
assert_contains_file "R130 _lg_ensure_build_cmds helper defined" '_lg_ensure_build_cmds() {' "$VFIO_SCRIPT"
assert_contains_file "R130 compile calls the ensure helper before any hard abort" 'if ! _lg_ensure_build_cmds; then' "$VFIO_SCRIPT"
assert_not_contains_file "R130 old bare git abort is gone" 'ERROR: git is not installed. Cannot clone the Looking Glass source.' "$VFIO_SCRIPT"
assert_not_contains_file "R130 old bare cmake abort is gone" 'ERROR: cmake is not installed. Cannot configure the build.' "$VFIO_SCRIPT"
assert_contains_file "R130 apt build-dep list includes git" 'binutils-dev cmake git' "$VFIO_SCRIPT"
assert_contains_file "R130 pacman build-dep list includes git (base-devel has no git)" 'base-devel cmake gcc pkgconf git' "$VFIO_SCRIPT"
assert_contains_file "R130 zypper build-dep list includes git" 'binutils-devel make cmake git' "$VFIO_SCRIPT"
assert_contains_file "R130 xbps build-dep list includes git" 'cmake git libglvnd-devel' "$VFIO_SCRIPT"
assert_contains_file "R130 emerge build-dep list includes dev-vcs/git (category-qualified)" 'dev-util/cmake dev-vcs/git' "$VFIO_SCRIPT"
assert_contains_file "R130 helper re-checks availability after the install (the R60 lesson)" 'the auto-install did not make $_still available' "$VFIO_SCRIPT"
assert_contains_file "R130 helper gives the exact manual command on failure" 'Install it manually and re-run' "$VFIO_SCRIPT"

# Functional: drive the LIVE helper with stubs (a subshell — no real package
# installs, and the stubs never leak into this shell). Case 1: git+cmake
# missing -> ONE stub install round makes them available -> rc 0; case 2:
# both present -> instant no-op (zero further install rounds); case 3: the
# install fails -> the helper must REFUSE (rc 1); case 4: DRY_RUN -> the
# helper must refuse without installing. Exit codes: 1/2 = case-1/case-2
# path failed, 3 = case-3 INCORRECTLY succeeded, 4/5 = install-round count
# wrong, 6 = case-4 INCORRECTLY succeeded.
_r130_func_rc=0
(
  _r130_bin="$tmp_dir/r130bin"; mkdir -p "$_r130_bin"
  have_cmd() { [[ -f "$_r130_bin/$1" ]]; }
  note() { :; }
  say() { :; }
  # shellcheck disable=SC2034 # read by the sourced _lg_ensure_build_cmds
  DRY_RUN=0
  _lg_pm="apt-get"
  _r130_installs=0
  _lg_install_pkgs() { _r130_installs=$((_r130_installs + 1)); local _p; shift; for _p in "$@"; do : >"$_r130_bin/$_p"; done; return 0; }
  _lg_ensure_build_cmds || exit 1
  [[ "$_r130_installs" -eq 1 ]] || exit 4
  _lg_ensure_build_cmds || exit 2
  [[ "$_r130_installs" -eq 1 ]] || exit 5
  rm -f "$_r130_bin/git" "$_r130_bin/cmake"
  _lg_install_pkgs() { return 1; }
  _lg_ensure_build_cmds && exit 3
  # shellcheck disable=SC2034 # read by the sourced _lg_ensure_build_cmds
  DRY_RUN=1
  _lg_ensure_build_cmds && exit 6
  exit 0
) || _r130_func_rc=$?
case "$_r130_func_rc" in
  0) printf 'PASS: R130 _lg_ensure_build_cmds functional (install / no-op / refusal / dry-run)\n' ;;
  *) printf 'FAIL: R130 _lg_ensure_build_cmds functional rc=%d (1=install-path, 2=no-op-path, 3=failed-install-refusal-missing, 4/5=install-round count, 6=dry-run-refusal-missing)\n' "$_r130_func_rc" >&2
     record_failure "R130 _lg_ensure_build_cmds functional (install / no-op / refusal / dry-run)" ;;
esac

# ---- R130 part 2: the audio-dep parity + the unknown-module candidate rescue ----
# The live follow-up: the same install's cmake died on 'libpipewire-0.3'
# (the table KNEW it; the apt list never installed it — R48j-cross gave the
# audio deps to dnf/zypper/xbps and missed apt/pacman/emerge; the self-heal
# rescued the live run). Locks: the three lists carry the audio deps now,
# the candidate generator + per-candidate verified installer exist, the
# retry rescues unmapped modules instead of dead-ending, the provider hint,
# and the step-2/4 EXPECTED-error note (the operator pasted the first
# attempt's raw cmake error as a failure while the run healed to green).
assert_contains_file "R130 apt build-dep list includes the PipeWire audio deps" 'libpipewire-0.3-dev libpulse-dev libsamplerate0-dev' "$VFIO_SCRIPT"
assert_contains_file "R130 pacman build-dep list includes pipewire + libpulse" 'wayland-protocols pipewire libpulse ttf-dejavu' "$VFIO_SCRIPT"
assert_contains_file "R130 emerge build-dep list includes pipewire + libpulse" 'media-libs/libsamplerate media-video/pipewire media-libs/libpulse' "$VFIO_SCRIPT"
assert_contains_file "R130 candidate-name generator defined" '_lg_module_candidate_names() {' "$VFIO_SCRIPT"
assert_contains_file "R130 per-candidate verified installer defined" '_lg_install_candidates_for_module() {' "$VFIO_SCRIPT"
assert_contains_file "R130 retry rescues unmapped modules with candidates" 'No curated package mapping for' "$VFIO_SCRIPT"
assert_contains_file "R130 retry names the provider-search hint on candidate failure" "dnf provides 'pkgconfig(<module>)'" "$VFIO_SCRIPT"
assert_contains_file "R130 step 2/4 pre-warns that the first-attempt cmake error is expected" 'that is EXPECTED on the' "$VFIO_SCRIPT"

# Functional: the candidate rescue for an UNKNOWN module. The stub PM
# accepts ONLY 'libbrandnewmodule-dev'; the stub pkg-config sees the module
# ONLY once that package "installed" it — the generator must offer the name
# and the installer must verify before accepting. Second drive: a module no
# candidate can provide must REFUSE (so the provider hint path is reachable).
_r130c_rc=0
(
  _r130c_installed=""
  note() { :; }
  say() { :; }
  pkg-config() { [[ "${2:-}" == "brandnewmodule" && -n "$_r130c_installed" ]]; }
  _lg_install_pkgs() { local _p="$2"; if [[ "$_p" == "libbrandnewmodule-dev" ]]; then _r130c_installed="$_p"; return 0; fi; return 1; }
  _r130c_cands="$(_lg_module_candidate_names apt-get brandnewmodule)"
  # shellcheck disable=SC2086 # intentional word-split: the candidates are a space-joined list
  if ! _lg_install_candidates_for_module apt-get brandnewmodule $_r130c_cands; then
    exit 1
  fi
  [[ "$_r130c_installed" == "libbrandnewmodule-dev" ]] || exit 2
  _r130c_installed=""
  _r130c_cands="$(_lg_module_candidate_names apt-get unresolvablemodule)"
  # shellcheck disable=SC2086 # intentional word-split: the candidates are a space-joined list
  _lg_install_candidates_for_module apt-get unresolvablemodule $_r130c_cands && exit 3
  exit 0
) || _r130c_rc=$?
case "$_r130c_rc" in
  0) printf 'PASS: R130 unknown-module candidate rescue functional (resolve + refuse)\n' ;;
  *) printf 'FAIL: R130 unknown-module candidate rescue functional rc=%d (1=not resolved, 2=wrong candidate accepted, 3=should have refused)\n' "$_r130c_rc" >&2
     record_failure "R130 unknown-module candidate rescue functional (resolve + refuse)" ;;
esac
# Unit: the candidate generator follows the distro naming conventions (a
# lib-prefixed, version-suffixed module derives the bare stem name).
_r130c_gen="$(_lg_module_candidate_names dnf libpipewire-0.3 | tr '\n' ' ')"
if grep -Fq ' pipewire-devel ' <<<" $_r130c_gen "; then
  printf 'PASS: R130 candidate generator derives pipewire-devel from libpipewire-0.3 (dnf)\n'
else
  printf 'FAIL: R130 candidate generator did not derive pipewire-devel (got: %s)\n' "$_r130c_gen" >&2
  record_failure "R130 candidate generator derives the dnf name from a lib-prefixed module"
fi

# ---- R130 part 3: the heal-chain robustness holes (run-2 forensics) ----
# The live run-2: the heal FIRED but the operator still installed
# libpipewire-0.3-dev by hand. Locks: the sudo-aware PM installer (the
# R58/R59/R60/R61 ensure_* contract), the honest failed-install report (a
# failed PM round never masquerades as "did not provide their .pc file"),
# and the WRITABLE-LOG gate (a foreign-owned /tmp log made every tee fail
# and the parser read the STALE previous attempt — sandbox-reproduced).
assert_contains_file "R130 PM installer is sudo-aware" 'run $_sudo apt-get install -y "$@"' "$VFIO_SCRIPT"
assert_contains_file "R130 PM installer gates sudo on non-root + sudo present" 'if [[ "${EUID:-$(id -u)}" -ne 0 ]] && have_cmd sudo; then' "$VFIO_SCRIPT"
assert_contains_file "R130 failed PM round is reported as itself" 'the auto-install itself FAILED' "$VFIO_SCRIPT"
assert_contains_file "R130 writable-log gate helper defined" '_ensure_lg_writable_build_log() {' "$VFIO_SCRIPT"
assert_contains_file "R130 compile gates on the writable log before teeing" 'if ! _ensure_lg_writable_build_log; then' "$VFIO_SCRIPT"
assert_contains_file "R130 writable-log fallback reassigns LG_BUILD_LOG" 'LG_BUILD_LOG="$_fb_log"' "$VFIO_SCRIPT"
assert_contains_file "R130 writable-log probe uses the REAL open (the R87 discipline)" ': >>"$LG_BUILD_LOG"; } 2>/dev/null' "$VFIO_SCRIPT"

# Functional: the writable-log fallback. A 0444 log (owner-locked against
# even appends) must flip LG_BUILD_LOG to the per-uid fallback AND stay
# usable; when NOTHING is writable the gate must refuse (an honest failure
# beats a blind heal parsing a stale log).
_r130d_rc=0
(
  note() { :; }
  say() { :; }
  _r130d_dir="$tmp_dir/r130d"; mkdir -p "$_r130d_dir"
  printf 'stale-previous-attempt\n' >"$_r130d_dir/owner.log"
  chmod 444 "$_r130d_dir/owner.log"
  LG_BUILD_LOG="$_r130d_dir/owner.log"
  _ensure_lg_writable_build_log || exit 1
  [[ "$LG_BUILD_LOG" == "$_r130d_dir/owner.log.$(id -u)" ]] || exit 2
  printf 'attempt-content\n' >"$LG_BUILD_LOG" || exit 3
  LG_BUILD_LOG="/no/such/dir/lg/y.log"
  _ensure_lg_writable_build_log && exit 4
  exit 0
) || _r130d_rc=$?
case "$_r130d_rc" in
  0) printf 'PASS: R130 writable-log fallback functional (per-uid fallback + refusal)\n' ;;
  *) printf 'FAIL: R130 writable-log fallback functional rc=%d (1=gate refused the locked log, 2=LG_BUILD_LOG not reassigned, 3=fallback log not writable, 4=should have refused when nothing writable)\n' "$_r130d_rc" >&2
     record_failure "R130 writable-log fallback functional (per-uid fallback + refusal)" ;;
esac

# ===================== R131: official upstream build-docs dependency fetch =====================
# The user request: "make this vfio look into looking glass build sources
# and fetch all packages to auto install universally" + the accepted
# caveats (keep the curated fallback; honor the docs' PipeWire/PulseAudio
# warning). Statics: the two source constants (URLs verified live), the four
# helpers, the compile-funnel wiring, the disable knob, the batch-then-
# per-package install fallback, the audio-stack filter note, and the junk
# drop rules for the non-client blocks the pages carry.
assert_contains_file "R131 docs source constant (B7 RST, pinned)" 'LG_DOCS_BUILD_URL="https://looking-glass.io/docs/B7/_sources/build.rst.txt"' "$VFIO_SCRIPT"
assert_contains_file "R131 wiki source constant (other distros, raw wikitext)" 'LG_WIKI_OTHER_DISTROS_URL="https://looking-glass.io/wiki/Installation_on_other_distributions?action=raw"' "$VFIO_SCRIPT"
assert_contains_file "R131 _lg_parse_docs_deps helper defined" '_lg_parse_docs_deps() {' "$VFIO_SCRIPT"
assert_contains_file "R131 _lg_active_audio_server helper defined" '_lg_active_audio_server() {' "$VFIO_SCRIPT"
assert_contains_file "R131 _lg_audio_drop_pattern helper defined" '_lg_audio_drop_pattern() {' "$VFIO_SCRIPT"
assert_contains_file "R131 _lg_fetch_install_docs_deps helper defined" '_lg_fetch_install_docs_deps() {' "$VFIO_SCRIPT"
assert_contains_file "R131 compile funnel calls the docs fetch" '_lg_fetch_install_docs_deps "${_lg_pm:-}"' "$VFIO_SCRIPT"
assert_contains_file "R131 online fetch disable knob" 'VFIO_LG_DOCS_FETCH:-1' "$VFIO_SCRIPT"
assert_contains_file "R131 curl fetch is time-bounded" 'curl -fsSL --max-time 20' "$VFIO_SCRIPT"
assert_contains_file "R131 wget fallback fetch" 'wget -qO- -T 20' "$VFIO_SCRIPT"
assert_contains_file "R131 batch failure falls back to per-package installs" 'retrying one package at a time' "$VFIO_SCRIPT"
assert_contains_file "R131 wrong audio stack dropped per the official warning" 'other audio stack dev package(s) are skipped' "$VFIO_SCRIPT"
assert_contains_file "R131 non-client junk dropped (nsis/kernel-module/mingw/sets)" '^(nsis|dkms|kernel-devel|kernel-headers|linux-headers)$' "$VFIO_SCRIPT"
assert_contains_file "R131 unknown-server case keeps both audio stacks with a note" 'could not detect the active sound server' "$VFIO_SCRIPT"

# Functional A: the parser against a LOCAL fixture that mirrors the EXACT
# wire formats verified live (2026-12): the docs' multi-line backslash RST
# blocks, the wiki's single-line "zypper in" block, the per-feature dnf
# blocks (incl. the separate PipeWire-users / PulseAudio-users blocks), the
# msys2 pacman mingw block, the nsis Windows-installer block, and Gentoo's
# "emerge @setfile" line — all the traps a naive scraper falls into.
_r131fx="$tmp_dir/r131-fixture.txt"
cat >"$_r131fx" <<'R131EOF'
Introduction prose that must not match.
apt-get install binutils-dev cmake fonts-dejavu-core libfontconfig-dev \
   gcc g++ pkg-config libegl-dev libgl-dev libgles-dev libspice-protocol-dev \
   nettle-dev libx11-dev libpipewire-0.3-dev libpulse-dev libsamplerate0-dev
apt-get install nsis
dnf install cmake gcc gcc-c++ libglvnd-devel fontconfig-devel spice-protocol make nettle-devel \
            pkgconf-pkg-config binutils-devel libXi-devel libXpresent-devel
dnf install libdecor-devel
dnf install pipewire-devel libsamplerate-devel
dnf install pulseaudio-libs-devel libsamplerate-devel
dnf install dkms kernel-devel kernel-headers
zypper install binutils-devel make cmake fontconfig-devel libnettle-devel wayland-protocols-devel \
               libconfig-devel nettle
zypper in binutils-devel clang cmake pipewire-devel libpulse-devel fuse3-devel
pacman -Syu cmake gcc libgl libegl fontconfig spice-protocol make nettle
pacman -Syu git make mingw-w64-x86_64-gcc mingw-w64-x86_64-cmake
xbps-install -Syu cmake libglvnd-devel fontconfig-devel gmp-devel
emerge sys-devel/binutils dev-util/cmake media-libs/fontconfig
emerge @setfile
git clone --recursive https://github.com/gnif/LookingGlass.git
R131EOF
_lg_docs_parse_ok() { # $1=pm, $2=must-contain list, $3=must-NOT-contain list, $4=name
  local _pm="$1" _out _w _bad=0
  _out="$(_lg_parse_docs_deps "$_r131fx" "$_pm")"
  for _w in $2; do
    if ! grep -Fxq "$_w" <<<"$_out"; then printf 'FAIL: %s — missing package %s (got: %s)\n' "$4" "$_w" "${_out//$'\n'/ }" >&2; record_failure "$4"; return 1; fi
  done
  for _w in $3; do
    if grep -Fxq "$_w" <<<"$_out"; then printf 'FAIL: %s — junk package %s leaked through (got: %s)\n' "$4" "$_w" "${_out//$'\n'/ }" >&2; record_failure "$4"; return 1; fi
  done
  printf 'PASS: %s\n' "$4"
}
_lg_docs_parse_ok dnf "cmake gcc libglvnd-devel fontconfig-devel libdecor-devel pipewire-devel pulseaudio-libs-devel libsamplerate-devel" "dkms kernel-devel kernel-headers" "R131 parser: dnf blocks incl. both audio stacks, junk dropped"
_lg_docs_parse_ok apt-get "binutils-dev cmake libpipewire-0.3-dev libpulse-dev libsamplerate0-dev fonts-dejavu-core" "nsis" "R131 parser: apt docs block, nsis dropped"
_lg_docs_parse_ok pacman "cmake libgl libegl git make" "mingw-w64-x86_64-gcc mingw-w64-x86_64-cmake" "R131 parser: pacman blocks, msys2 mingw dropped"
_lg_docs_parse_ok zypper "pipewire-devel libpulse-devel fuse3-devel" "" "R131 parser: zypper install + single-line zypper in blocks"
_lg_docs_parse_ok xbps-install "cmake libglvnd-devel fontconfig-devel" "" "R131 parser: xbps blocks"
_lg_docs_parse_ok emerge "sys-devel/binutils dev-util/cmake media-libs/fontconfig" "@setfile" "R131 parser: emerge block, @set dropped"

# Functional B: the sound-server detector against stub pactl/pgrep binaries
# (no real audio dependency; the pgrep stub matters — this host RUNS real
# pipewire, so the unknown case needs both stubs).
_r131srv="$tmp_dir/r131srv"
mkdir -p "$_r131srv"
_r131_mk_pactl() { # $1 = the Server Name string, $2 = exit code
  cat >"$_r131srv/pactl" <<R131P
#!/usr/bin/env bash
printf 'Server Name: $1\n'
exit $2
R131P
  chmod +x "$_r131srv/pactl"
}
cat >"$_r131srv/pgrep" <<'R131PG'
#!/usr/bin/env bash
exit 1
R131PG
chmod +x "$_r131srv/pgrep"
_r131srv_rc=0
_r131_mk_pactl "PulseAudio (on PipeWire 1.6.1)" 0
(
  PATH="$_r131srv:$PATH" _srv="$(_lg_active_audio_server)"
  [[ "$_srv" == pipewire ]] || exit 1
  exit 0
) 2>/dev/null || _r131srv_rc=$?
_r131_mk_pactl "pulseaudio" 0
(
  PATH="$_r131srv:$PATH" _srv="$(_lg_active_audio_server)"
  [[ "$_srv" == pulseaudio ]] || exit 2
  exit 0
) 2>/dev/null || _r131srv_rc=$(( _r131srv_rc + 2 ))
_r131_mk_pactl "no-server" 1
(
  PATH="$_r131srv:$PATH" _srv="$(_lg_active_audio_server)"
  [[ "$_srv" == unknown ]] || exit 4
  exit 0
) 2>/dev/null || _r131srv_rc=$(( _r131srv_rc + 4 ))
case "$_r131srv_rc" in
  0) printf 'PASS: R131 sound-server detector (pipewire / pulseaudio / unknown)\n' ;;
  *) printf 'FAIL: R131 sound-server detector rc=%d (1=pipewire case, 2=pulse case, 4=unknown case)\n' "$_r131srv_rc" >&2
     record_failure "R131 sound-server detector (pactl + pgrep stubs)" ;;
esac

# Functional C: the audio drop-pattern units (the docs' own warning — the
# OTHER audio stack's dev packages are dropped, matched per-PM).
assert_contains_text "R131 drop pattern: apt on PipeWire drops libpulse-dev" '^(libpulse-dev)$' "$(_lg_audio_drop_pattern apt-get pipewire)"
assert_contains_text "R131 drop pattern: apt on Pulse drops libpipewire-0.3-dev" '^(libpipewire-0.3-dev)$' "$(_lg_audio_drop_pattern apt-get pulseaudio)"
assert_contains_text "R131 drop pattern: dnf on Pulse drops pipewire-devel" '^(pipewire-devel)$' "$(_lg_audio_drop_pattern dnf pulseaudio)"
if [[ -z "$(_lg_audio_drop_pattern apt-get unknown)" ]]; then
  printf 'PASS: R131 drop pattern: unknown server keeps BOTH audio stacks (empty pattern)\n'
else
  printf 'FAIL: R131 drop pattern: unknown server must not drop anything\n' >&2
  record_failure "R131 drop pattern: unknown server keeps both audio stacks"
fi

# ===================== R132: version-adaptive docs source + cached clone + pin =====================
# The user question: "when they change like B7 to B8 will the script handle
# it?" — yes, now BY CONSTRUCTION: _lg_discover_docs_url reads the docs
# landing page <title> (verified live: it carries the CURRENT version
# label; B8 404s today but flips the title the day it ships) and the
# fetch prefers the discovered URL over the pinned B7 constant. Plus the
# accepted review points: the cached-clone reuse + VFIO_LG_CLIENT_REF pin,
# and the security-boundary comment.
assert_contains_file "R132 docs landing-page constant (version discovery source)" 'LG_DOCS_ROOT_URL="https://looking-glass.io/docs/"' "$VFIO_SCRIPT"
assert_contains_file "R132 version-discovery helper defined" '_lg_discover_docs_url() {' "$VFIO_SCRIPT"
assert_contains_file "R132 discovery note announces a version bump" 'Docs version bump detected' "$VFIO_SCRIPT"
assert_contains_file "R132 layered docs source resolution (discovered > pinned)" '_srcs=("$_disc" "$LG_DOCS_BUILD_URL")' "$VFIO_SCRIPT"
assert_contains_file "R132 client ref pin knob (default master)" 'VFIO_LG_CLIENT_REF:-master' "$VFIO_SCRIPT"
assert_contains_file "R132 cached-clone reuse pulls instead of re-cloning" 'git -C "$_src" pull --ff-only' "$VFIO_SCRIPT"
assert_contains_file "R132 cached-clone reuse updates submodules" 'git -C "$_src" submodule update --init --recursive' "$VFIO_SCRIPT"
assert_contains_file "R132 pinned reuse fetches + checks out the ref" 'git -C "$_src" checkout --force --quiet "$_ref"' "$VFIO_SCRIPT"
assert_contains_file "R132 fresh clone honors the ref pin" 'git clone --progress --recurse-submodules --branch "$_ref"' "$VFIO_SCRIPT"
assert_contains_file "R132 cached-clone failure falls back to a fresh clone" 'the cached clone could not be updated' "$VFIO_SCRIPT"
assert_contains_file "R132 security boundary comment present" 'SECURITY BOUNDARY' "$VFIO_SCRIPT"
assert_contains_file "R132 security boundary: no shell, no arbitrary code" 'cannot execute commands, add repositories' "$VFIO_SCRIPT"

# ---- R133: the follow-up review nits (verified, then fixed) ----
assert_contains_file "R133 discovery regex is stable-labels-only (RC/beta/alpha rejected)" 'Looking Glass B[0-9]+([.][0-9]+)* documentation' "$VFIO_SCRIPT"
assert_contains_file "R133 pinned cached clone resets branch refs to the fetched tip" 'reset --hard --quiet "refs/remotes/origin/$_ref"' "$VFIO_SCRIPT"
assert_contains_file "R133 pinned-reuse note says REF expects a tag" 'VFIO_LG_CLIENT_REF expects a TAG' "$VFIO_SCRIPT"

# Functional: the version discovery against a stub curl serving a fake docs
# landing page — the B8-title case proves the B7->B8 follow works BEFORE
# upstream ships it; the B7 case pins the current behavior; the failing
# fetch case proves the empty-output fallback to the pinned constant.
_r132disc="$tmp_dir/r132disc"
mkdir -p "$_r132disc"
cat >"$_r132disc/curl" <<'R132C'
#!/usr/bin/env bash
# Serves a fake landing page for the docs root; R132_FAKE_VER=FAIL simulates
# a dead fetch (curl -f behavior on HTTP errors) so the offline fallback
# path is exercised deterministically.
if [[ "${R132_FAKE_VER:-FAIL}" == "FAIL" ]]; then
  exit 1
fi
for a in "$@"; do
  case "$a" in
    https://looking-glass.io/docs/)
      printf '<title>Looking Glass %s documentation &mdash; Looking Glass %s documentation</title>\n' "$R132_FAKE_VER" "$R132_FAKE_VER"
      exit 0
      ;;
  esac
done
exit 1
R132C
chmod +x "$_r132disc/curl"
_r132disc_rc=0
(
  export R132_FAKE_VER=B8
  export PATH="$_r132disc:$PATH"
  _u="$(_lg_discover_docs_url)"
  [[ "$_u" == 'https://looking-glass.io/docs/B8/_sources/build.rst.txt' ]] || exit 1
  export R132_FAKE_VER=B7
  _u="$(_lg_discover_docs_url)"
  [[ "$_u" == 'https://looking-glass.io/docs/B7/_sources/build.rst.txt' ]] || exit 2
  export R132_FAKE_VER=FAIL
  _u="$(_lg_discover_docs_url)"
  [[ -z "$_u" ]] || exit 3
  # R133: an RC-labelled title must NOT be followed (stable labels only) —
  # discovery returns empty and the pinned constant carries the build.
  export R132_FAKE_VER=B8-rc1
  _u="$(_lg_discover_docs_url)"
  [[ -z "$_u" ]] || exit 4
  exit 0
) 2>/dev/null || _r132disc_rc=$?
case "$_r132disc_rc" in
  0) printf 'PASS: R132/R133 docs-version discovery (B8 follow / B7 current / fetch-fail / RC-rejected)\n' ;;
  *) printf 'FAIL: R132/R133 docs-version discovery rc=%d (1=B8 case, 2=B7 case,3=fetch-fail case,4=RC-label leaked through)\n' "$_r132disc_rc" >&2
     record_failure "R132/R133 docs-version discovery (B8 follow / B7 current / offline / RC-rejected)" ;;
esac

# ===================== R48m: Looking Glass desktop shortcut + localized desktop detection =====================
# After a successful compile/install, the script now installs a .desktop
# application-menu shortcut AND copies it to the operator's ACTUAL desktop folder
# — which is LOCALIZED per the user's language (Swedish "Skrivbord", German
# "Schreibtisch", French "Bureau", etc.), detected via the XDG user-dirs spec
# (~/.config/user-dirs.dirs -> XDG_DESKTOP_DIR), NOT a hardcoded ~/Desktop.
# Reports the detected locale. Idempotent (overwrites = shortcut recovery on
# re-run). Removed by remove_looking_glass_client (both the system menu entry
# AND the desktop copy).
assert_contains_file "R48m LG_CLIENT_DESKTOP constant defined" 'LG_CLIENT_DESKTOP="/usr/share/applications/looking-glass-client.desktop"' "$VFIO_SCRIPT"
assert_contains_file "R48m _lg_install_desktop_entry helper defined" '_lg_install_desktop_entry() {' "$VFIO_SCRIPT"
assert_contains_file "R48m _lg_remove_desktop_entry helper defined" '_lg_remove_desktop_entry() {' "$VFIO_SCRIPT"
assert_contains_file "R48m install_looking_glass_client calls _lg_install_desktop_entry" '_lg_install_desktop_entry' "$VFIO_SCRIPT"
assert_contains_file "R48m remove_looking_glass_client calls _lg_remove_desktop_entry" '_lg_remove_desktop_entry' "$VFIO_SCRIPT"
# The desktop entry has the right Exec + Name + Icon.
# R127 lockstep: the R48m Exec form changed in the R68 round — the desktop
# entry now points at the RESOLVED client binary ($_lg_bin, which covers the
# distro/OBS-packaged /usr/bin/looking-glass-client too), not the single
# $LG_CLIENT_BIN constant.
assert_contains_file "R48m/R68 desktop entry Exec points at the resolved client binary" 'Exec=$_lg_bin' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop entry Name is Looking Glass" 'Name=Looking Glass' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop entry Icon is video-display" 'Icon=video-display' "$VFIO_SCRIPT"
# The helper detects the localized desktop folder via XDG user-dirs (NOT hardcoded).
assert_contains_file "R48m desktop helper reads XDG_DESKTOP_DIR from user-dirs.dirs" 'XDG_DESKTOP_DIR=' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper parses user-dirs.dirs with awk (not source)" 'awk -F= '"'"'/^XDG_DESKTOP_DIR=/' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper detects locale from user-dirs.locale" 'user-dirs.locale' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper falls back to LANG for locale" 'LANG' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper resolves SUDO_USER home" 'SUDO_USER' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper reports the detected locale" 'Desktop language:' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper copies shortcut to the desktop folder" 'Copied shortcut to desktop:' "$VFIO_SCRIPT"
assert_contains_file "R48m desktop helper chowns the desktop copy to the user" 'chown' "$VFIO_SCRIPT"
# The remove helper also cleans up the desktop copy (same localized detection).
assert_contains_file "R48m remove helper removes the desktop copy" 'Removed desktop shortcut:' "$VFIO_SCRIPT"
# The install output shows a shortcut-present checkmark (✔/✖) next to the
# compiled line so the operator sees at a glance whether the shortcut exists.
assert_contains_file "R48m install shows shortcut checkmark (✔/✖)" 'shortcut:' "$VFIO_SCRIPT"
assert_contains_file "R48m install computes shortcut symbol from LG_CLIENT_DESKTOP" 'if [[ -f "$LG_CLIENT_DESKTOP" ]]; then _sc_sym' "$VFIO_SCRIPT"
# R48m: auto-recovery helper — if the binary is valid but the .desktop is
# missing (user deleted it), recreate it. Root-gated; best-effort.
assert_contains_file "R48m _lg_recover_desktop_entry_if_missing helper defined" '_lg_recover_desktop_entry_if_missing() {' "$VFIO_SCRIPT"
assert_contains_file "R48m recovery helper checks _lg_binary_valid" '_lg_binary_valid' "$VFIO_SCRIPT"
assert_contains_file "R48m recovery helper checks LG_CLIENT_DESKTOP missing" 'if [[ -f "$LG_CLIENT_DESKTOP" ]]; then' "$VFIO_SCRIPT"
assert_contains_file "R48m recovery helper root-gated (non-root just reports)" 'EUID' "$VFIO_SCRIPT"
assert_contains_file "R48m recovery helper calls _lg_install_desktop_entry" '_lg_install_desktop_entry' "$VFIO_SCRIPT"
# Wired into the read-only status path + the shared menu status-block builder.
assert_contains_file "R48m looking_glass_status calls recovery helper" '_lg_recover_desktop_entry_if_missing' "$VFIO_SCRIPT"
assert_contains_file "R48m _menu_build_vfio_status_block calls recovery helper" '_lg_recover_desktop_entry_if_missing' "$VFIO_SCRIPT"
# --reset sweeps the binary + the system .desktop file.
assert_contains_file "R48m reset _rm_paths includes LG_CLIENT_BIN" '"$LG_CLIENT_BIN"' "$VFIO_SCRIPT"
assert_contains_file "R48m reset _rm_paths includes LG_CLIENT_DESKTOP" '"$LG_CLIENT_DESKTOP"' "$VFIO_SCRIPT"
assert_contains_file "R48m reset calls remove_looking_glass_client" 'remove_looking_glass_client' "$VFIO_SCRIPT"
# R48m: _link must NOT emit the OSC 8 hyperlink escape when whiptail (TUI) is
# active — whiptail passes the raw escapes through as literal ^[]8;;... text and
# corrupts the dialog. Emit plain text in the TUI path.
assert_contains_file "R48m _link gates OSC 8 on HAS_TUI (no corruption in whiptail)" '(( HAS_TUI ))' "$VFIO_SCRIPT"

if (( fail != 0 )); then
  printf '\nFAIL SUMMARY (%d)\n' "${#FAILED_ASSERTIONS[@]}" >&2
  for _a in "${FAILED_ASSERTIONS[@]}"; do printf ' - %s\n' "$_a" >&2; done
  exit 1
fi
printf '\nLooking Glass host-side VM setup regression checks passed.\n'

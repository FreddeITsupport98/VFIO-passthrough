#!/usr/bin/env bash
# vm-tui-harness.sh — the consolidated R82-R111 validation suite for the
# built-in VM manager, the Looking Glass integration, and the debug
# windows (relocated into the repo at R95 after /tmp wiped the scratch
# harness TWICE in one arc; the scratch dir is now a per-run mktemp).
# Blocks:
#   1-6. (R82) the debug window: dual-log tail, dedup, no-emulator note,
#      option-9 wiring, the stale-diagnosis latch, target-user writability.
#   7-9. (R83) per-source windows: the hotplug journal window, both sources
#      side by side, and the option-9 sub-choice wiring.
#   7u-7w, 10. (R84) the hotplug window follows ALL VFIO_JOURNAL_TAGS — the
#      printer emits the FULL journalctl command, the dedup pattern matches
#      it, the failure notifies name both relevant tags — plus the all-events
#      dbg sweep (session / agent-wait / host-app / connection / liveness /
#      mru) and the all-component-tags option-9 label.
#   11. (R86) the transient action infobox is per-action: a hinted VM/LG
#      action shows ITS hint; a hint-less action makes no VM/LG claim.
#   12. (R87) the launch-log redirect can never kill the client: the ROOT
#      redirect moved to the target-user side of the launch (child bash -c)
#      with an in-child /dev/null fallback; both gates probe the REAL open
#      (fs.protected_regular denies O_CREAT appends on foreign-owned /tmp
#      files even for root — test -w cannot see it); chown after touch.
#   13. (R88) --install-self is drift-proof + session-safe: the revision
#      from->to printout, the ATOMIC install (temp + rename — a running
#      session keeps its own code), and the anchored running-instance guard.
#   14. (R89) the agent-wait timeout WARN self-diagnoses: one final
#      locale-stable guest-ping distinguishes "just answered" / "channel
#      exists, not connected" / "no channel" / "no answer".
#   15. (R90) the MANAGER window opens with the same 200-line backlog as
#      the journal window (all 3 branches + both fallback notes + the
#      dedup pattern updated in lockstep).
#   16. (R91) the windows SAY what they carry: backlog-aware titles +
#      option-9 sub-menu labels + the plain-mode prompt.
#   17. (R92) the option-9 debug-log viewer shows the last 200 lines (was
#      40) + the live-follow hint carries the same backlog.
#   18. (R93) every host-app readiness check accepts BOTH magics — legacy
#      KVMFR and the B7 LGMP session header (the watcher + hoststate) —
#      including an end-to-end watcher-fires-on-LGMP run.
#   19. (R94) the LG setup ensures the SPICE USB redirector (idempotent,
#      both apply paths) + ends with the Windows-host-app final step.
#   20. (R95) zombie forensics in the libvirt hook: the per-domain session
#      start stamp + the stop-reason/session log at every actual VM stop.
#   21. (R96) the mode-preserving dead-GPU fallback (pending-restore flag +
#      the liveness probe + the alive-again notification).
#   22. (R97) every libvirt call the hook makes is timeout-bounded (the
#      hook must never deepen a libvirt wedge).
#   23. (R98) the libvirt auto-heal watchdog + --unstuck + menu option 14
#      (statics + a functional sandbox drive: the heal fires, the
#      notification lands, the cooldown suppresses a second heal).
#   24. (R99) the heal-history ring + the --unstuck history display + the
#      doctor watchdog status line (statics + the block-23 sandbox re-drive).
#   25. (R100) the vBIOS ROM pin in the Modify-VM TUI (apply + revert + the
#      per-VM state helper, incl. a functional stub-enumerator unit).
#   26. (R101) the VM maintenance mode (smart toggle + remember/restore +
#      tray/menu/CLI wiring, incl. a functional video-restore patcher unit).
#   27. (R102) the vBIOS TUI entry DETECTS + SHOWS its state (state-aware
#      menu label + per-VM hotplug mode; functional word-helper unit).
#   28. (R103) the S3 reset cycle + capability-relative setpci + graceful
#      vm-stop (statics + a functional sandbox drive of the S3 worker).
#   29. (R104) the LG game-audio path = the ICH9 HDA card (patcher statics
#      + a functional add/idempotent/flip unit).
#   30. (R105) the LG shmem size is RESPECTED (persisted pick + effective-
#      size resolution; the functional three-mode unit).
#   31. (R106) every domstate capture is locale-pinned (the Swedish-virsh
#      fix; the no-unpinned-capture guard).
#   32. (R107) the tray applet has no Quit entry + the whole generated
#      applet passes a python parse check.
#   33. (R108) maintenance mode truly keeps the GPU away (hook guard +
#      helper self-abort + the tray maintenance state).
#   34. (R109) the maintenance-leave card-survival guarantee (amdgpu
#      re-clean) + the video-remember <video>-block anchor fix.
#   35. (R110) the shared card-survival clean also fires on the hotplug
#      toggle (the off-session dirty-card hot-attach death).
#   36. (R111) the Boot VGA guard — the amdgpu-rebind clean skips and
#      points at S3 on a Boot VGA guest GPU (the live amdgpu crash).
# Scratch: a per-run mktemp dir (cleaned on exit); zero host side effects.
set -uo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
H="$(mktemp -d /tmp/vm-tui-harness.XXXXXX)"
trap 'rm -rf "$H"' EXIT
PASS=0; FAIL=0; FAILED=()
ck_grep() {
  if grep -Fq -- "$2" "$3" 2>/dev/null; then printf 'PASS: %s\n' "$1"; PASS=$((PASS+1))
  else printf 'FAIL: %s (pattern: %s, file: %s)\n' "$1" "$2" "$3" >&2; FAIL=$((FAIL+1)); FAILED+=("$1"); fi
}
ck_not_grep() {
  if grep -Fq -- "$2" "$3" 2>/dev/null; then printf 'FAIL: %s (unexpected: %s)\n' "$1" "$2" >&2; FAIL=$((FAIL+1)); FAILED+=("$1")
  else printf 'PASS: %s\n' "$1"; PASS=$((PASS+1)); fi
}

mkdir -p "$H/bin" "$H/out" "$H/state"
echo "scratch: $H (repo: $REPO)"

# --- farm: a fake konsole that logs its argv (and stays alive so the pgrep
# dedup path can be exercised via the alive-marker file the fake pgrep reads).
cat > "$H/bin/konsole" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'konsole-args: %s\n' "$*" >> "$H/out/konsole-calls"
sleep 30
EOF
# fake pgrep: "window already tailing" iff the marker file is non-empty.
cat > "$H/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
[[ "$*" == *vm-tui-debug.log* ]] || exit 1
[[ -s "$H/out/window-alive" ]] && exit 0 || exit 1
EOF
chmod +x "$H/bin/konsole" "$H/bin/pgrep"
export R82_H="$H"

# --- extract vmtui_debug_window VERBATIM -----------------------------------
sed -n '/^vmtui_debug_window()/,/^}/p' "$REPO/vfio.sh" > "$H/fn.sh"
if ! grep -q "runuser" "$H/fn.sh"; then
  echo "FAIL: extraction missing the R82 root-safe spawn" >&2
  exit 1
fi
printf 'PASS: vmtui_debug_window extracted (%s lines, contains the root-safe spawn)\n' "$(wc -l < "$H/fn.sh" | tr -d ' ')"
PASS=$((PASS+1))

# --- a fake journalctl so the hotplug source can be exercised --------------
cat > "$H/bin/journalctl" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'journalctl-args: %s\n' "$*" >> "$H/out/journalctl-calls"
if [[ "${R82_JOURNALCTL_RC:-0}" != "0" ]]; then exit "${R82_JOURNALCTL_RC}"; fi
sleep 30
EOF
chmod +x "$H/bin/journalctl"

DBG="$H/out/vm-tui-debug.log"
LGLOG="$H/out/vm-tui.log"

# 1: non-root, debug on -> ONE window tailing BOTH logs
rm -f "$H/out/konsole-calls" "$H/out/window-alive" "$H/out/notes"
cat > "$H/out/run1.sh" <<RUNEOF
#!/usr/bin/env bash
set -uo pipefail
export R82_H="$H"
export VM_TUI_DEBUG=1
export VM_TUI_DEBUG_LOG="$DBG"
export VM_TUI_LOG_FILE="$LGLOG"
note() { printf '%s\n' "\$*" >> "$H/out/notes"; }
source "$H/fn.sh"
vmtui_debug_window
RUNEOF
PATH="$H/bin:/usr/bin:/bin" bash "$H/out/run1.sh" >/dev/null 2>&1 || true
sleep 1   # settle: the spawned konsole is setsid-detached + async
ck_grep "1 the window tails BOTH logs with backlog (debug + launch)" "tail -n 200 -F $DBG $LGLOG" "$H/out/konsole-calls"
ck_grep "1b the note announces the dual-log window" "tailing $DBG + $LGLOG" "$H/out/notes"
pkill -f "$H/bin/konsol[e]" 2>/dev/null || true

# 2: dedup — with a window already alive, a second call spawns NOTHING new
printf '%s\n' alive > "$H/out/window-alive"
n_before="$(grep -c "konsole-args" "$H/out/konsole-calls" 2>/dev/null || echo 0)"
PATH="$H/bin:/usr/bin:/bin" bash "$H/out/run1.sh" >/dev/null 2>&1 || true
n_after="$(grep -c "konsole-args" "$H/out/konsole-calls" 2>/dev/null || echo 0)"
if [[ "$n_before" == "$n_after" ]]; then printf 'PASS: 2 dedup: no second window spawned\n'; PASS=$((PASS+1))
else printf 'FAIL: 2 dedup: spawned another window (%s -> %s)\n' "$n_before" "$n_after" >&2; FAIL=$((FAIL+1)); FAILED+=("2 dedup"); fi
ck_grep "2b the dedup note says the window is already open" "already open" "$H/out/notes"
rm -f "$H/out/window-alive"

# 3: no terminal emulator anywhere -> the honest fallback note.
mkdir -p "$H/emptybin"
ln -sf /usr/bin/bash "$H/emptybin/bash"   # env must find bash; konsole must NOT be findable
rm -f "$H/out/konsole-calls" "$H/out/notes"
cat > "$H/out/run3.sh" <<RUNEOF
#!/usr/bin/env bash
set -uo pipefail
export R82_H="$H"
export VM_TUI_DEBUG=1
export VM_TUI_DEBUG_LOG="$DBG"
export VM_TUI_LOG_FILE="$LGLOG"
note() { printf '%s\n' "\$*" >> "$H/out/notes"; }
source "$H/fn.sh"
vmtui_debug_window
RUNEOF
env -i HOME="$H" PATH="$H/emptybin" bash "$H/out/run3.sh" >/dev/null 2>&1 || true
ck_grep "3 no emulator: the honest tail-command note (both files, with backlog)" "tail -n 200 -F $DBG $LGLOG" "$H/out/notes"

# 4: static wiring — option 9's ENABLE branch calls vmtui_debug_window
ck_grep "4 option 9 opens the window immediately on enable (static)" "vmtui_ok \"Debug logging ENABLED (live — no restart needed).\"" "$REPO/vfio.sh"
n_calls="$(grep -c "vmtui_debug_window" "$REPO/vfio.sh")"
if [[ "$n_calls" =~ ^[0-9]+$ ]] && (( n_calls >= 3 )); then
  printf 'PASS: 4b vmtui_debug_window wired in >=3 places (def + start + toggle: %s)\n' "$n_calls"; PASS=$((PASS+1))
else
  printf 'FAIL: 4b expected >=3 call sites, saw %s\n' "${n_calls:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("4b window call sites")
fi

# 5: the stale-log diagnosis fix — VMTUI_LG_LOG_FALLBACK=1 must SKIP the
# tail and print the disabled-log explanation instead (static + unit).
ck_grep "5a the fallback branch explains the disabled log (static)" "The launch log is DISABLED for this session" "$REPO/vfio.sh"
ck_grep "5b the writable-log branch still tails (static)" "Last log lines (\$VM_TUI_LOG_FILE):" "$REPO/vfio.sh"
sed -n '/note "WARN: the Looking Glass client exited within/,/fi$/p' "$REPO/vfio.sh" > "$H/diag.snip" 2>/dev/null || true
if grep -q "VMTUI_LG_LOG_FALLBACK" "$H/diag.snip" 2>/dev/null; then
  printf 'PASS: 5c the diagnosis branch is conditional on the latch\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 5c the extracted diagnosis has no latch condition\n' >&2; FAIL=$((FAIL+1)); FAILED+=("5c diagnosis latch")
fi

# 6: the target-user writability check (static): runuser test -w when root
ck_grep "6 the writability check runs AS the target user (runuser test -w)" 'runuser -u "$_vmtui_lg_user" -- test -w "$VM_TUI_LOG_FILE"' "$REPO/vfio.sh"

# 7 (R83/R84/R85): the HOTPLUG source — ONE window following ALL the script's
# journal tags. The follow command is built from VFIO_JOURNAL_TAGS via the
# _vmtui_journal_follow_cmd printer, so: extract the constant + the printer,
# source both in the run script, and assert the FULL journalctl command
# (journalctl -n 200 -f + every -t pair) arrives in the spawned konsole argv.
rm -f "$H/out/konsole-calls" "$H/out/journalctl-calls" "$H/out/notes" "$H/out/window-alive"
sed -n '/^VFIO_JOURNAL_TAGS=/p' "$REPO/vfio.sh" > "$H/tags.env"
sed -n '/^_vmtui_journal_follow_cmd()/,/^}/p' "$REPO/vfio.sh" > "$H/jfn.sh"
cat > "$H/out/run7.sh" <<RUNEOF
#!/usr/bin/env bash
set -uo pipefail
export R82_H="$H"
export VM_TUI_DEBUG=1
export VM_TUI_DEBUG_LOG="$DBG"
export VM_TUI_LOG_FILE="$LGLOG"
note() { printf '%s\n' "\$*" >> "$H/out/notes"; }
source "$H/tags.env"
source "$H/jfn.sh"
source "$H/fn.sh"
vmtui_debug_window hotplug
RUNEOF
PATH="$H/bin:/usr/bin:/bin" bash "$H/out/run7.sh" >/dev/null 2>&1 || true
sleep 1   # settle: the spawned konsole is setsid-detached + async
ck_grep "7 hotplug window follows ALL journal tags with backlog (full journalctl command)" "journalctl -n 200 -f -t vfio-dynamic -t vfio-live-attach -t vfio-reboot-flr -t vfio-park-keepalive" "$H/out/konsole-calls"
ck_grep "7b the hotplug window note announces all tags" "following ALL the script's journal tags live" "$H/out/notes"
ck_grep "7c the note lists the exact tag set" "(vfio-dynamic vfio-live-attach vfio-reboot-flr vfio-park-keepalive)" "$H/out/notes"
# 7u (R84/R85 unit): the printer's output IS the exact follow command — the
# journalctl word included (the first draft printed only the flags, which
# would have made konsole run "-f" as the command), and since R85 with the
# -n 200 BACKLOG before the live follow.
{
  cat "$H/tags.env"
  cat "$H/jfn.sh"
  echo '_vmtui_journal_follow_cmd'
} > "$H/out/junit7.sh"
_jout="$(bash "$H/out/junit7.sh" 2>/dev/null || true)"
if [[ "$_jout" == "journalctl -n 200 -f -t vfio-dynamic -t vfio-live-attach -t vfio-reboot-flr -t vfio-park-keepalive" ]]; then
  printf 'PASS: 7u the journal printer emits the FULL all-tags command (with backlog)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 7u printer output wrong: %s\n' "${_jout:-<empty>}" >&2; FAIL=$((FAIL+1)); FAILED+=("7u printer output")
fi
# 7v (R84 static): all THREE terminal variants append the printer via $()
# (10-space-indented code form only — the helper's comment quotes the same
# literal, which must NOT count as a call site.)
_njf="$(grep -cF '          _cmd+=($(_vmtui_journal_follow_cmd))' "$REPO/vfio.sh" || true)"
if [[ "$_njf" == "3" ]]; then
  printf 'PASS: 7v all 3 terminal variants use the printer via command substitution\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 7v expected 3 printer appends, saw %s\n' "${_njf:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("7v printer append count")
fi
# 7w (R84 static): the hotplug dedup pattern IS the printer output (the old
# single-tag literal would never match the all-tags command line -> the
# guard would never fire and repeated toggles would stack windows).
ck_grep "7w hotplug dedup pattern = the printer output" '_tail_pat="$(_vmtui_journal_follow_cmd)"' "$REPO/vfio.sh"
pkill -f "$H/bin/konsol[e]" 2>/dev/null || true

# 8 (R83): BOTH sources — two windows, one per source
rm -f "$H/out/konsole-calls" "$H/out/journalctl-calls" "$H/out/notes" "$H/out/window-alive"
cat > "$H/out/run8.sh" <<RUNEOF
#!/usr/bin/env bash
set -uo pipefail
export R82_H="$H"
export VM_TUI_DEBUG=1
export VM_TUI_DEBUG_LOG="$DBG"
export VM_TUI_LOG_FILE="$LGLOG"
note() { printf '%s\n' "\$*" >> "$H/out/notes"; }
source "$H/tags.env"
source "$H/jfn.sh"
source "$H/fn.sh"
vmtui_debug_window manager
vmtui_debug_window hotplug
RUNEOF
PATH="$H/bin:/usr/bin:/bin" bash "$H/out/run8.sh" >/dev/null 2>&1 || true
sleep 1
ck_grep "8 both sources: the manager window (tail -n 200 -F) opens" "tail -n 200 -F $DBG $LGLOG" "$H/out/konsole-calls"
ck_grep "8b both sources: the hotplug window (all-tags journalctl + backlog) opens too" "journalctl -n 200 -f -t vfio-dynamic -t vfio-live-attach -t vfio-reboot-flr -t vfio-park-keepalive" "$H/out/konsole-calls"
pkill -f "$H/bin/konsol[e]" 2>/dev/null || true

# 9 (R83): option 9's enable flow asks WHICH windows (static wiring)
ck_grep "9 option 9 asks which windows to open (static)" "Which log windows to open?" "$REPO/vfio.sh"
ck_grep "9b the sub-choice dispatches both sources (static)" '3) vmtui_debug_window manager; vmtui_debug_window hotplug ;;' "$REPO/vfio.sh"

# 10 (R84): the all-events debug sweep — every remaining decision point in
# the manager flow is now a vmtui_dbg event (static coverage greps).
ck_grep "10a session refusal is a dbg event" 'vmtui_dbg "session: REFUSED' "$REPO/vfio.sh"
ck_grep "10b resolved session env is a dbg event" 'vmtui_dbg "session: user=' "$REPO/vfio.sh"
ck_grep "10c agent-wait outcome is a dbg event" 'vmtui_dbg "agent-wait: rc=' "$REPO/vfio.sh"
ck_grep "10d pre-launch KVMFR host-app state is a dbg event" 'vmtui_dbg "host-app: state=' "$REPO/vfio.sh"
ck_grep "10e post-launch connection verdict is a dbg event" 'vmtui_dbg "connection: pid=' "$REPO/vfio.sh"
ck_grep "10f post-launch host-app state is a dbg event" 'vmtui_dbg "post-launch host-app: state=' "$REPO/vfio.sh"
ck_grep "10g liveness verdicts are dbg events" 'vmtui_dbg "liveness: pid ' "$REPO/vfio.sh"
ck_grep "10h the MRU remember is a dbg event" 'vmtui_dbg "mru: remembered ' "$REPO/vfio.sh"
ck_grep "10i the MRU prune is a dbg event" 'vmtui_dbg "mru: pruned' "$REPO/vfio.sh"
# 10j: the generated live-attach helper's failure notifications point at
# BOTH relevant journal tags (the helper's own + the bind script's).
_nh="$(grep -cF 'Check: journalctl -t vfio-live-attach -t vfio-dynamic' "$REPO/vfio.sh" || true)"
if [[ "$_nh" == "2" ]]; then
  printf 'PASS: 10j both failure notifies point at live-attach + dynamic tags\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 10j expected 2 all-tags failure hints, saw %s\n' "${_nh:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("10j failure-notify hints")
fi
# 10k: the option-9 sub-menu label no longer claims a single tag
ck_grep "10k option-9 label says all component tags + the backlog" 'GPU hotplug journal (all component tags — last 200 lines + live)' "$REPO/vfio.sh"

# 11 (R86): the transient action infobox is PER-ACTION — the old fixed
# "(the VM / Looking Glass may need a moment)" boilerplate claimed VM
# involvement for every action (the live report read Debug log's box as
# "does a VM need to start?"). Extract vmtui_menu_action, drive it with a
# fake TUI backend + stubs, and assert: a hint-less action's infobox makes
# NO VM/LG claim, a hinted action carries ITS own hint, and every call
# site passes the new hint argument.
sed -n '/^vmtui_menu_action()/,/^}/p' "$REPO/vfio.sh" > "$H/mfn.sh"
cat > "$H/bin/fake-tui" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'tui-call: %s\n' "$*" >> "$H/out/tui-calls"
exit 0
EOF
chmod +x "$H/bin/fake-tui"
cat > "$H/out/run11.sh" <<RUNEOF
#!/usr/bin/env bash
set -uo pipefail
export R82_H="$H"
export TUI_BIN="$H/bin/fake-tui"
export VM_TUI_DEBUG=1
export VM_TUI_DEBUG_LOG="$DBG"
vmtui_dbg() { :; }
vmtui_tui_active() { return 0; }
_ansi_strip() { cat; }
vmtui_msgbox() { printf 'msgbox: %s\n' "\$*" >> "\$R82_H/out/tui-calls"; }
myact() { echo "did-the-thing"; }
source "$H/mfn.sh"
vmtui_menu_action "Debug log" pause "" myact
vmtui_menu_action "Start VM + Looking Glass" nopause "the VM + Windows boot waits can take a few minutes" myact
RUNEOF
rm -f "$H/out/tui-calls"
bash "$H/out/run11.sh" >/dev/null 2>&1 || true
ck_grep "11a a hint-less action's infobox is a plain Running line" "Running: Debug log ..." "$H/out/tui-calls"
if grep -q "Looking Glass may need a moment" "$H/out/tui-calls" 2>/dev/null; then
  printf 'FAIL: 11b the old fixed boilerplate clause is still emitted\n' >&2; FAIL=$((FAIL+1)); FAILED+=("11b old boilerplate gone")
else
  printf 'PASS: 11b the old fixed boilerplate clause is gone\n'; PASS=$((PASS+1))
fi
ck_grep "11c a VM/LG action's infobox carries ITS own hint" "Running: Start VM + Looking Glass ... (the VM + Windows boot waits can take a few minutes)" "$H/out/tui-calls"
# 11d (static): every menu call site passes the hint argument (a quoted
# 3rd arg right after the pause flag — the old 2-arg form would not match)
_nma="$(grep -cE 'vmtui_menu_action "[^"]*" (pause|nopause) "' "$REPO/vfio.sh" || true)"
if [[ "$_nma" == "9" ]]; then
  printf 'PASS: 11d all 9 menu call sites pass the per-action hint arg\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 11d expected 9 hinted call sites, saw %s\n' "${_nma:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("11d hinted call sites")
fi

# 12 (R87): the launch-log redirect can never kill the client. Root cause
# (live on this host): fs.protected_regular=2 denies >> opens (O_CREAT) on
# foreign-owned files in sticky /tmp EVEN FOR ROOT — after the R75 chown the
# log is fb-owned, so the ROOT manager's own parent-side redirect was
# EACCES-denied and the failed redirect aborted the launch ("retry
# exhausted" on a healthy file both gates called writable). Statics: the
# child-side redirect form, the in-child guarded fallback, both real-open
# probes, the chown-after-touch order. Functional: the EXTRACTED child
# payload — a writable log gets the header + client output; an unwritable
# log still runs the client (output to /dev/null, never killed).
sed -n "/bash -c 'if ( exec/,/^fi' &/p" "$REPO/vfio.sh" | sed -e "1s/^.*bash -c '//" -e "\$s/' &\$//" > "$H/child87.sh"
ck_grep "12a the ROOT launch redirects on the TARGET-USER side (child bash -c)" "bash -c 'if ( exec >>\"\$VMTUI_LAUNCH_LOG\" ) 2>/dev/null; then" "$REPO/vfio.sh"
ck_grep "12b the child re-probes + falls back to /dev/null internally" "exec setsid \"\$VMTUI_LAUNCH_BIN\" \$VMTUI_LAUNCH_ARGS </dev/null >/dev/null 2>&1" "$REPO/vfio.sh"
ck_grep "12c the non-root gate probes the REAL open (not test -w)" "if ( exec >>\"\$_lg_out\" ) 2>/dev/null; then" "$REPO/vfio.sh"
ck_grep "12d the root gate adds the runuser'd real-open probe" "runuser -u \"\$_vmtui_lg_user\" -- bash -c 'exec >>\"\$1\"' _ \"\$_lg_out\"" "$REPO/vfio.sh"
# 12e: the chown now runs AFTER the touch (a missing log was created
# root-owned by the old order — no logging on fresh boots)
_lgf="$(sed -n '/^vmtui_lg_launch()/,/^}/p' "$REPO/vfio.sh")"
_tl="$(printf '%s\n' "$_lgf" | grep -nF 'touch "$VM_TUI_LOG_FILE"' | head -n 1 | cut -d: -f1)"
_cl="$(printf '%s\n' "$_lgf" | grep -nF 'chown "$_vmtui_lg_user" "$VM_TUI_LOG_FILE"' | head -n 1 | cut -d: -f1)"
if [[ -n "${_tl:-}" && -n "${_cl:-}" && "$_cl" -gt "$_tl" ]]; then
  printf 'PASS: 12e the chown runs after the touch (fresh-boot logs are fb-owned immediately)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 12e chown-after-touch order wrong (touch=%s chown=%s)\n' "${_tl:-?}" "${_cl:-?}" >&2; FAIL=$((FAIL+1)); FAILED+=("12e chown order")
fi
# functional: drive the EXTRACTED child payload (as the harness user, with
# a fake client — the child's own logic is what must never kill the client).
cat > "$H/bin/fake-client87" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'CLIENT-RAN %s\n' "$*"
touch "$H/out/client87-ran"
EOF
chmod +x "$H/bin/fake-client87"
rm -f "$H/out/client87-ran" "$H/out/lg87.log"
R82_H="$H" VMTUI_LAUNCH_DOM=TESTDOM VMTUI_LAUNCH_BIN="$H/bin/fake-client87" \
  VMTUI_LAUNCH_ARGS="-o x=y" VMTUI_LAUNCH_ENVS="XDG_RUNTIME_DIR=/run/user/1000" \
  VMTUI_LAUNCH_LOG="$H/out/lg87.log" bash "$H/child87.sh" >/dev/null 2>&1 || true
sleep 1
ck_grep "12f writable log: the child wrote the launch header" "launch: domain=TESTDOM" "$H/out/lg87.log"
ck_grep "12g writable log: the client ran with its output in the log" "CLIENT-RAN -o x=y" "$H/out/lg87.log"
# 12h/12i: an UNWRITABLE log must never kill the client (the R87 guarantee)
rm -f "$H/out/client87-ran" "$H/out/lg87b.log"
printf 'stale\n' > "$H/out/lg87b.log"
chmod 444 "$H/out/lg87b.log"
R82_H="$H" VMTUI_LAUNCH_DOM=TESTDOM VMTUI_LAUNCH_BIN="$H/bin/fake-client87" \
  VMTUI_LAUNCH_ARGS="" VMTUI_LAUNCH_ENVS="x" \
  VMTUI_LAUNCH_LOG="$H/out/lg87b.log" bash "$H/child87.sh" >/dev/null 2>&1 || true
sleep 1
if [[ -e "$H/out/client87-ran" ]]; then
  printf 'PASS: 12h unwritable log: the client still ran (a log problem can never kill it)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 12h the unwritable log killed the client\n' >&2; FAIL=$((FAIL+1)); FAILED+=("12h unwritable log client survived")
fi
if grep -q CLIENT-RAN "$H/out/lg87b.log" 2>/dev/null; then
  printf 'FAIL: 12i the unwritable log was written anyway\n' >&2; FAIL=$((FAIL+1)); FAILED+=("12i unwritable log untouched")
else
  printf 'PASS: 12i the unwritable log stayed untouched (output went to /dev/null)\n'; PASS=$((PASS+1))
fi

# 13 (R88): --install-self is drift-proof + session-safe: the revision
# from->to printout, the ATOMIC install (write_file_atomic = temp + rename
# = a NEW inode — a running session keeps its own code), and the anchored
# running-instance guard (the watcher/tray paths merely CONTAIN the prefix
# and must never match).
ck_grep "13a the install is ATOMIC (write_file_atomic, new inode)" 'write_file_atomic "$SELF_INSTALL_BIN" 0755 "root:root" <"$src"' "$REPO/vfio.sh"
ck_not_grep "13b no in-place cp of the script onto the deployed path" 'cp -a "$src" "$SELF_INSTALL_BIN"' "$REPO/vfio.sh"
ck_grep "13c the deployed revision is read BEFORE the update (drift printout)" "grep -m1 'SCRIPT_REVISION=' \"\$SELF_INSTALL_BIN\"" "$REPO/vfio.sh"
ck_grep "13d the from->to drift line" "Deployed revision updated:" "$REPO/vfio.sh"
ck_grep "13e the running-instance warning says restart" "code until restarted. Exit and re-open it to pick up" "$REPO/vfio.sh"
ck_grep "13f the guard pattern is anchored (space-or-EOL; the watcher prefix never matches)" 'pgrep -f "$SELF_INSTALL_BIN( |\$)"' "$REPO/vfio.sh"
# 13u unit: the anchored pattern matches a deployed-binary-shaped process
# but NOT the watcher-shaped prefix name (vfio-lg-autostart merely
# CONTAINS the path as a prefix).
cat > "$H/bin/fake-deployed88" <<'EOF'
#!/usr/bin/env bash
sleep 5
EOF
cat > "$H/bin/fake-deployed88-watcher" <<'EOF'
#!/usr/bin/env bash
sleep 5
EOF
chmod +x "$H/bin/fake-deployed88" "$H/bin/fake-deployed88-watcher"
"$H/bin/fake-deployed88" --vm-tui & _p88a=$!
"$H/bin/fake-deployed88-watcher" GAMING & _p88b=$!
sleep 1
_hits88="$(pgrep -f "$H/bin/fake-deployed88( |\$)" 2>/dev/null | grep -vx "$$" || true)"
kill "$_p88a" "$_p88b" 2>/dev/null || true
if [[ "$_hits88" == "$_p88a" ]]; then
  printf 'PASS: 13u the anchored guard matches the deployed-shaped process ONLY (not the watcher prefix)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 13u anchored guard hits wrong (wanted %s, got %s)\n' "$_p88a" "${_hits88:-<none>}" >&2; FAIL=$((FAIL+1)); FAILED+=("13u anchored pgrep pattern")
fi
# 13v unit: the drift extraction pipeline (the exact grep|cut the code uses)
printf 'x\nSCRIPT_REVISION="R86"\ny\n' > "$H/out/fake-deployed88-old"
_dr88="$(grep -m1 'SCRIPT_REVISION=' "$H/out/fake-deployed88-old" 2>/dev/null | cut -d'"' -f2 || true)"
if [[ "$_dr88" == "R86" ]]; then
  printf 'PASS: 13v the drift extraction pipeline reads the deployed revision\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 13v drift extraction got %s (wanted R86)\n' "${_dr88:-<empty>}" >&2; FAIL=$((FAIL+1)); FAILED+=("13v drift extraction")
fi

# 14 (R89): the agent-wait timeout WARN self-diagnoses — one final
# guest-ping (LC_ALL=C, locale-stable) whose verdict distinguishes "Windows
# still booting" from "the agent dropped". Statics + a functional unit of
# the extracted diagnose helper against a fake virsh with canned outcomes.
ck_grep "14a the diagnose helper is defined" 'vmtui_agent_wait_diagnose()' "$REPO/vfio.sh"
ck_grep "14b the final ping is locale-stable (LC_ALL=C — the R77 lesson)" 'LC_ALL=C timeout 8 virsh -c qemu:///system qemu-agent-command' "$REPO/vfio.sh"
ck_grep "14c the just-answered case reports Windows UP, not a WARN" "Windows is up (the guest agent answered right after the wait)" "$REPO/vfio.sh"
ck_grep "14d the verdict is appended to the WARN" 'note "      Final check: $_awd."' "$REPO/vfio.sh"
ck_grep "14e the verdict is mirrored into the dbg event" 'vmtui_dbg "agent-wait: timeout self-diagnosis: $_awd"' "$REPO/vfio.sh"
# 14f-14i functional: the extracted helper vs a fake virsh returning each
# canned outcome (up / not-configured / not-connected / silent; plus a
# 'running' mode for block 18 and a 'reason' mode for block 20).
sed -n '/^vmtui_agent_wait_diagnose()/,/^}/p' "$REPO/vfio.sh" > "$H/awdfn.sh"
cat > "$H/bin/virsh" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'virsh-call: %s\n' "$*" >> "$H/out/virsh-calls"
case "${R82_VIRSH_MODE:-}" in
  up) printf '{"return":{}}\n' ;;
  nochan) printf 'error: guest agent is not configured\n' >&2; exit 1 ;;
  notconn) printf 'error: guest agent is not responding: QEMU guest agent is not connected\n' >&2; exit 1 ;;
  silent) exit 1 ;;
  running) printf 'running\n' ;;
  reason) printf 'shut off (destroyed)\n' ;;
esac
EOF
chmod +x "$H/bin/virsh"
rm -f "$H/out/virsh-calls"
_awd_test() {
  local _mode="$1" _want_rc="$2" _want_pat="$3" _name="$4" _rc=0 _v
  _v="$(R82_H="$H" R82_VIRSH_MODE="$_mode" PATH="$H/bin:/usr/bin:/bin" bash -c "source '$H/awdfn.sh'; vmtui_agent_wait_diagnose GAMING" 2>/dev/null)" || _rc=$?
  if [[ "$_rc" == "$_want_rc" ]] && grep -Fq "$_want_pat" <<<"$_v"; then
    printf 'PASS: %s\n' "$_name"; PASS=$((PASS+1))
  else
    printf 'FAIL: %s (rc=%s wanted=%s out=%s)\n' "$_name" "$_rc" "$_want_rc" "${_v:-<empty>}" >&2; FAIL=$((FAIL+1)); FAILED+=("$_name")
  fi
}
_awd_test up       0 "JUST answered" "14f diagnose: agent JUST answered -> rc 0 + the Windows-is-up verdict"
_awd_test nochan   1 "NO agent channel" "14g diagnose: not-configured -> rc 1 + the no-channel verdict"
_awd_test notconn  1 "has NOT connected" "14h diagnose: not-connected -> rc 1 + the still-booting-or-dropped verdict"
_awd_test silent   1 "no answer within 8s" "14i diagnose: silent virsh -> rc 1 + the no-answer verdict"
ck_grep "14j the diagnose ping actually ran through the fake virsh" "qemu-agent-command GAMING" "$H/out/virsh-calls"

# 15 (R90): the MANAGER debug window opens with the same 200-line BACKLOG
# as the journal window — all three terminal variants + both manual
# fallback notes print "tail -n 200 -F <logs>", and the manager dedup
# pattern matches the new command line (the R84 lesson).
ck_grep "15a the manager dedup pattern matches the new backlog command" '_tail_pat="tail -n 200 -F $VM_TUI_DEBUG_LOG"' "$REPO/vfio.sh"
_n200="$(grep -cF 'tail -n 200 -F "$VM_TUI_DEBUG_LOG" "$VM_TUI_LOG_FILE"' "$REPO/vfio.sh" || true)"
if [[ "$_n200" == "2" ]]; then
  printf 'PASS: 15b both direct branches (konsole + xterm) use tail -n 200 -F\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 15b expected 2 direct backlog tails, saw %s\n' "${_n200:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("15b direct branch count")
fi
ck_grep "15c the gnome-terminal branch uses the backlog form" 'bash -c "tail -n 200 -F $VM_TUI_DEBUG_LOG $VM_TUI_LOG_FILE"' "$REPO/vfio.sh"
ck_grep "15d the root-fallback note prints the backlog command" 'note "  tail -n 200 -F $VM_TUI_DEBUG_LOG $VM_TUI_LOG_FILE"' "$REPO/vfio.sh"
ck_grep "15e the no-emulator note prints the backlog command" 'note "Debug log (no terminal emulator found): tail -n 200 -F $VM_TUI_DEBUG_LOG $VM_TUI_LOG_FILE in another terminal"' "$REPO/vfio.sh"
ck_not_grep "15f no old 10-line-default tail form remains (quoted)" 'tail -F "$VM_TUI_DEBUG_LOG"' "$REPO/vfio.sh"
ck_not_grep "15g no old 10-line-default tail form remains (unquoted)" 'tail -F $VM_TUI_DEBUG_LOG' "$REPO/vfio.sh"

# 16 (R91): the debug windows SAY what they carry — backlog-aware titles,
# option-9 sub-menu labels, and the plain-mode prompt all name the
# last-200-lines + live behavior.
ck_grep "16a the manager window title names the backlog" '_win_title="VFIO manager logs (last 200 + live)"' "$REPO/vfio.sh"
ck_grep "16b the journal window title names the backlog" '_win_title="VFIO journal (all tags — last 200 + live)"' "$REPO/vfio.sh"
ck_grep "16c the manager sub-menu label names the backlog" '"1" "Manager logs (debug events + Looking Glass client — last 200 lines + live)"' "$REPO/vfio.sh"
ck_grep "16d the plain-mode prompt names the backlog" 'Open log windows (each shows the last 200 lines, then live)' "$REPO/vfio.sh"

# 17 (R92): the option-9 debug-log viewer (shown when debug is ON and the
# disable prompt is declined) is aligned with the windows' 200-line
# standard — the header, the tail, and the live-follow hint.
ck_grep "17a the viewer header says last 200" 'say "Debug log: $VM_TUI_DEBUG_LOG (${_n:-0} lines) — last 200:"' "$REPO/vfio.sh"
ck_grep "17b the viewer tails 200 lines" 'tail -n 200 "$VM_TUI_DEBUG_LOG" 2>/dev/null || true' "$REPO/vfio.sh"
ck_grep "17c the live-follow hint carries the backlog" 'say "Live-follow in another terminal: tail -n 200 -f $VM_TUI_DEBUG_LOG"' "$REPO/vfio.sh"
ck_not_grep "17d no 40-line viewer header remains" '— last 40:' "$REPO/vfio.sh"
ck_not_grep "17e no 40-line debug-log tail remains" 'tail -n 40 "$VM_TUI_DEBUG_LOG"' "$REPO/vfio.sh"

# 18 (R93): every host-app readiness check accepts BOTH IVSHMEM magics —
# the legacy KVMFR header (4b564d4652) and the B7 host app's LGMP session
# header (4c474d50 + version; verified LIVE on this host after the user
# installed the Windows host app). Statics + functional units of the
# extracted hoststate chain AND the watcher's standalone twin, plus an
# end-to-end watcher-fires-on-LGMP drive.
ck_grep "18a the dual-magic helper is defined (vm-tui block)" 'vmtui_lg_magic_ok()' "$REPO/vfio.sh"
_nlgmp="$(grep -cF '"${1:0:8}" == "4c474d50"' "$REPO/vfio.sh" || true)"
if [[ "$_nlgmp" == "2" ]]; then
  printf 'PASS: 18b BOTH the vm-tui helper AND the watcher twin accept the LGMP magic\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 18b expected 2 LGMP acceptors (helper + watcher twin), saw %s\n' "${_nlgmp:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("18b LGMP acceptor count")
fi
ck_grep "18c the vm-tui hoststate delegates to the dual-magic helper" 'if vmtui_lg_magic_ok "$_hex"; then' "$REPO/vfio.sh"
ck_grep "18d the watcher's standalone twin is defined" 'magic_ok()' "$REPO/vfio.sh"
# 18e-18g functional: the extracted hoststate chain (magic_ok + shm_file +
# hoststate) against KVMFR / LGMP / zeroed fake shms via the VM_TUI_LG_SHM pin.
sed -n '/^vmtui_lg_magic_ok()/,/^}/p; /^vmtui_lg_shm_file()/,/^}/p; /^vmtui_lg_hoststate()/,/^}/p' "$REPO/vfio.sh" > "$H/magfn.sh"
printf 'KVMFR' > "$H/out/shm-kvmfr"
printf 'LGMP\x06' > "$H/out/shm-lgmp"
printf '\x00\x00\x00\x00\x00' > "$H/out/shm-zero"
_hs_test() {
  local _shm="$1" _want="$2" _name="$3" _rc=0
  VM_TUI_LG_SHM="$_shm" bash -c "source '$H/magfn.sh'; vmtui_lg_hoststate" >/dev/null 2>&1 || _rc=$?
  if [[ "$_rc" == "$_want" ]]; then
    printf 'PASS: %s\n' "$_name"; PASS=$((PASS+1))
  else
    printf 'FAIL: %s (rc=%s wanted=%s)\n' "$_name" "$_rc" "$_want" >&2; FAIL=$((FAIL+1)); FAILED+=("$_name")
  fi
}
_hs_test "$H/out/shm-kvmfr" 0 "18e hoststate: the legacy KVMFR magic -> ready"
_hs_test "$H/out/shm-lgmp"  0 "18f hoststate: the B7 LGMP session magic -> ready (the live R93 case)"
_hs_test "$H/out/shm-zero"  1 "18g hoststate: a zeroed shm -> not initialized"
# 18h-18i functional: the WATCHER's standalone twin against LGMP / zeros.
sed -n '/write_file_atomic "$LG_AUTOSTART_WATCHER" 0755 "root:root" <<.WATCHEREOF./,/^WATCHEREOF$/p' "$REPO/vfio.sh" | sed '1d;$d' > "$H/watcher93.sh"
sed -n '/^magic_ok()/,/^}/p; /^shm_file()/,/^}/p; /^host_app_ready()/,/^}/p' "$H/watcher93.sh" > "$H/wfn93.sh"
if VM_TUI_LG_SHM="$H/out/shm-lgmp" bash -c "source '$H/wfn93.sh'; host_app_ready" >/dev/null 2>&1; then
  printf 'PASS: 18h the watcher twin: LGMP shm -> host app ready\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 18h the watcher twin did not accept the LGMP magic\n' >&2; FAIL=$((FAIL+1)); FAILED+=("18h watcher LGMP ready")
fi
if VM_TUI_LG_SHM="$H/out/shm-zero" bash -c "source '$H/wfn93.sh'; host_app_ready" >/dev/null 2>&1; then
  printf 'FAIL: 18i the watcher twin accepted a zeroed shm as ready\n' >&2; FAIL=$((FAIL+1)); FAILED+=("18i watcher zero not-ready")
else
  printf 'PASS: 18i the watcher twin: zeroed shm -> not ready\n'; PASS=$((PASS+1))
fi
# 18j: the extracted watcher is valid bash
if bash -n "$H/watcher93.sh"; then
  printf 'PASS: 18j the extracted watcher is valid bash\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 18j the extracted watcher failed bash -n\n' >&2; FAIL=$((FAIL+1)); FAILED+=("18j watcher syntax")
fi
# 18k-18l end-to-end: the watcher FIRES on an LGMP shm (fake virsh=running,
# fake client via VM_TUI_LG_BIN, fake notify-send, isolated log, poll=1s).
cat > "$H/bin/looking-glass-client" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'client93-argv: %s\n' "$*" >> "$H/out/e2e93"
touch "$H/out/client93-ran"
sleep 2
EOF
cat > "$H/bin/notify-send" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'notify93: %s\n' "$*" >> "$H/out/e2e93"
exit 0
EOF
chmod +x "$H/bin/looking-glass-client" "$H/bin/notify-send"
rm -f "$H/out/e2e93" "$H/out/client93-ran" "$H/out/lg93e2e.log"
env R82_H="$H" R82_VIRSH_MODE=running \
  VM_TUI_LG_SHM="$H/out/shm-lgmp" VM_TUI_LG_BIN="$H/bin/looking-glass-client" \
  VM_TUI_LOG="$H/out/lg93e2e.log" VFIO_LG_AUTOSTART_POLL=1 \
  PATH="$H/bin:/usr/bin:/bin" bash "$H/watcher93.sh" GAMING >/dev/null 2>&1 &
_w93=$!
sleep 3
kill "$_w93" 2>/dev/null || true
if [[ -e "$H/out/client93-ran" ]]; then
  printf 'PASS: 18k end-to-end: the watcher LAUNCHED the client on the LGMP magic (the R93 fix)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 18k end-to-end: the watcher did not fire on the LGMP shm\n' >&2; FAIL=$((FAIL+1)); FAILED+=("18k watcher fires on LGMP")
fi
ck_grep "18l end-to-end: the launch + the readiness line are logged" "client launched detached" "$H/out/lg93e2e.log"

# 19 (R94): the Modify-VM "Set up Looking Glass" path makes the whole chain
# seamless — the SPICE USB redirector is ensured in every VM (idempotent,
# both apply paths), and the setup ENDS with the install-the-Windows-host-
# app final step.
ck_grep "19a the USB-redirector patcher is defined" '_lg_ensure_usb_redir_to_vm()' "$REPO/vfio.sh"
_nur="$(grep -cF '_lg_ensure_usb_redir_to_vm "$_' "$REPO/vfio.sh" || true)"
if [[ "$_nur" == "2" ]]; then
  printf 'PASS: 19b both LG apply paths call the patcher (install_looking_glass + _lg_apply_to_vm)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 19b expected 2 patcher call sites, saw %s\n' "${_nur:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("19b patcher call sites")
fi
ck_grep "19c the final step tells the user to install the Windows host app" 'looking-glass-host-setup.exe' "$REPO/vfio.sh"
ck_grep "19d the USB-audio sound setting is named" 'Looking Glass USB Audio' "$REPO/vfio.sh"
ck_grep "19e the hotplug defaults path got the host-app one-liner too" 'without it the display stays black' "$REPO/vfio.sh"
# 19f-19g functional: the extracted patcher against a fake VM XML —
# without a redirdev it ADDS one; on the patched XML it exits 3 (idempotent).
sed -n '/^_lg_ensure_usb_redir_to_vm()/,/^}/p' "$REPO/vfio.sh" > "$H/urfn.sh"
cat > "$H/out/vm94.xml" <<'EOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <graphics type='spice'/>
  </devices>
</domain>
EOF
_ur94=0
bash -c "source '$H/urfn.sh'; _lg_ensure_usb_redir_to_vm '$H/out/vm94.xml'" >/dev/null 2>&1 || _ur94=$?
if [[ "$_ur94" == "0" ]] && grep -q "redirdev" "$H/out/vm94.xml" && grep -q "spicevmc" "$H/out/vm94.xml"; then
  printf 'PASS: 19f the patcher added a spicevmc USB redirector to a VM without one\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 19f patcher run rc=%s, redirdev lines: %s\n' "$_ur94" "$(grep -c redirdev "$H/out/vm94.xml" 2>/dev/null || echo 0)" >&2; FAIL=$((FAIL+1)); FAILED+=("19f patcher adds redirector")
fi
_ur94b=0
bash -c "source '$H/urfn.sh'; _lg_ensure_usb_redir_to_vm '$H/out/vm94.xml'" >/dev/null 2>&1 || _ur94b=$?
if [[ "$_ur94b" == "3" ]]; then
  printf 'PASS: 19g the patcher is idempotent (exit 3 when a redirector exists)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 19g idempotent re-run got rc=%s (wanted 3)\n' "$_ur94b" >&2; FAIL=$((FAIL+1)); FAILED+=("19g patcher idempotent")
fi

# 20 (R95): zombie forensics in the generated libvirt hook — the per-domain
# session-start stamp at prepare + the stop reason/session log at every
# actual stop. Statics + a functional unit of the extracted forensics
# function (fake virsh reason + a planted start-stamp; NO real release path).
ck_grep "20a the forensics logger is defined in the hook" '_log_vm_stop_forensics()' "$REPO/vfio.sh"
ck_grep "20b the prepare phase stamps the per-domain session start" 'vm-start.$DOMAIN.ts' "$REPO/vfio.sh"
ck_grep "20c the stop log names the reason + session" "action=vm-stopped domain=\$_dom reason=" "$REPO/vfio.sh"
ck_grep "20d the stopped phase calls the logger (gated to real stops)" '_log_vm_stop_forensics "$DOMAIN"' "$REPO/vfio.sh"
sed -n '/write_file_atomic "$LIBVIRT_HOOK_SCRIPT" 0755 "root:root" <<.EOF./,/^EOF$/p' "$REPO/vfio.sh" | sed '1d;$d' > "$H/hook95.sh"
sed -n '/^_log_vm_stop_forensics()/,/^}/p' "$H/hook95.sh" > "$H/forensics95.sh"
# 20e: the extracted hook is valid bash
if bash -n "$H/hook95.sh"; then
  printf 'PASS: 20e the extracted hook is valid bash\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 20e the extracted hook failed bash -n\n' >&2; FAIL=$((FAIL+1)); FAILED+=("20e hook syntax")
fi
# 20f-20h functional: the forensics logger with a fake reason + a planted
# start-stamp (100s ago) -> reason + session logged; without the stamp ->
# session=unknown. VFIO_DYNAMIC_DIR pins the stamp dir to the scratch.
mkdir -p "$H/out/vfdyn95"
printf '%s\n' "$(( $(date +%s) - 100 ))" > "$H/out/vfdyn95/vm-start.GAMING.ts"
rm -f "$H/out/hooklog95"
R82_H="$H" R82_VIRSH_MODE=reason VFIO_DYNAMIC_DIR="$H/out/vfdyn95" \
  PATH="$H/bin:/usr/bin:/bin" \
  bash -c "hook_log() { printf 'hooklog: %s\n' \"\$*\" >>'$H/out/hooklog95'; }; source '$H/forensics95.sh'; _log_vm_stop_forensics GAMING" >/dev/null 2>&1 || true
ck_grep "20f the stop reason is logged from libvirt's classification" "reason='shut off (destroyed)'" "$H/out/hooklog95"
if grep -Eq "session=[0-9]+s" "$H/out/hooklog95" 2>/dev/null; then
  printf 'PASS: 20g the session length is computed from the start stamp\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 20g no session=<n>s in the stop log (%s)\n' "$(cat "$H/out/hooklog95" 2>/dev/null || echo '<empty>')" >&2; FAIL=$((FAIL+1)); FAILED+=("20g session length logged")
fi
rm -f "$H/out/vfdyn95/vm-start.GAMING.ts" "$H/out/hooklog95"
R82_H="$H" R82_VIRSH_MODE=reason VFIO_DYNAMIC_DIR="$H/out/vfdyn95" \
  PATH="$H/bin:/usr/bin:/bin" \
  bash -c "hook_log() { printf 'hooklog: %s\n' \"\$*\" >>'$H/out/hooklog95'; }; source '$H/forensics95.sh'; _log_vm_stop_forensics GAMING" >/dev/null 2>&1 || true
ck_grep "20h a missing start stamp logs session=unknown (never fatal)" "session=unknown" "$H/out/hooklog95"

# 21 (R96): the mode-preserving dead-GPU fallback — the user's hotplug-OFF
# choice SURVIVES the rescue flip (pending-restore flag), the stopped phase
# restores it once the card is healthy (post-reboot), the prepare phase
# notifies "you can use hot-attach now", and a deliberate user toggle
# always clears the flag.
ck_grep "21a the fallback writes the pending-restore flag" 'restore-mode-off.$DOMAIN' "$REPO/vfio.sh"
ck_grep "21b the fallback logs the remembered choice" 'action=fallback-remembers-mode-off domain=$DOMAIN' "$REPO/vfio.sh"
ck_grep "21c the stopped phase restores the user's hotplug-off choice" 'action=mode-restoring domain=$DOMAIN' "$REPO/vfio.sh"
ck_grep "21d the prepare phase notifies 'card is alive again'" 'action=card-alive-again domain=$DOMAIN' "$REPO/vfio.sh"
ck_grep "21e the hook defines the liveness probe for the restore logic" '_gpu_alive_now()' "$REPO/vfio.sh"
_nnd="$(grep -cF '_notify_desktop()' "$REPO/vfio.sh" || true)"
if [[ "$_nnd" == "3" ]]; then
  printf 'PASS: 21f the desktop notifier exists in all 3 generated scripts (hook + live-attach helper + bind script)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 21f expected 3 _notify_desktop definitions (hook + helper + bind), saw %s\n' "${_nnd:-0}" >&2; FAIL=$((FAIL+1)); FAILED+=("21f notifier definitions")
fi
ck_grep "21g a deliberate user toggle clears the pending-restore flag" 'rm -f "/var/lib/vfio-dynamic/restore-mode-off.$_dom"' "$REPO/vfio.sh"
ck_grep "21h the alive-again message names hot-attach (the requested wording)" 'you can use hot-attach now' "$REPO/vfio.sh"

# 22 (R97): every libvirt call the hook makes is TIMEOUT-BOUNDED — the live
# freeze (qemu died mid-reset on the zombie card, virtqemud in an I/O-error
# loop) hung the R95/R96 hook's unbounded calls, and the two hung "stopped
# end" hook processes blocked libvirt's stop job (virsh destroy + virt-manager
# queued forever). A hook must never deepen a libvirt wedge.
ck_grep "22a the forensics reason call is bounded (timeout 5)" 'timeout 5 virsh -c qemu:///system domstate --reason' "$REPO/vfio.sh"
ck_grep "22b the mode-restore CLI is bounded (timeout 25)" 'timeout 25 /usr/local/bin/vfio --live-attach-off' "$REPO/vfio.sh"
ck_grep "22c the fallback worker's on call is bounded (timeout 30)" 'timeout 30 /usr/local/bin/vfio --live-attach-on' "$REPO/vfio.sh"
ck_grep "22d the fallback worker's start call is bounded (timeout 30)" 'timeout 30 virsh -c qemu:///system start' "$REPO/vfio.sh"
# 22e functional: the bounded forensics still logs the reason (the fake virsh
# returns instantly; the timeout passes through) — re-run the 20f scenario.
rm -f "$H/out/hooklog95"
printf '%s\n' "$(( $(date +%s) - 100 ))" > "$H/out/vfdyn95/vm-start.GAMING.ts"
R82_H="$H" R82_VIRSH_MODE=reason VFIO_DYNAMIC_DIR="$H/out/vfdyn95" \
  PATH="$H/bin:/usr/bin:/bin" \
  bash -c "hook_log() { printf 'hooklog: %s\n' \"\$*\" >>'$H/out/hooklog95'; }; source '$H/forensics95.sh'; _log_vm_stop_forensics GAMING" >/dev/null 2>&1 || true
ck_grep "22e the bounded forensics still logs the reason + session" "reason='shut off (destroyed)'" "$H/out/hooklog95"

# 23 (R98): the libvirt wedge AUTO-HEAL watchdog — the R97 incident taught
# the recovery recipe (kill the hung hooks -> restart the wedged daemon);
# this round the system runs it ITSELF every 2 minutes with a desktop
# notification, plus --unstuck (run the heal NOW) and main-menu option 14
# (context-aware install/refresh/remove + the ON/OFF state confirmation).
ck_grep "23a the watchdog installer is defined" 'install_libvirt_watchdog()' "$REPO/vfio.sh"
ck_grep "23b the hung-hook kill pattern uses the bracket trick (never self-matches)" '/vfio-libvirt-hoo[k]/' "$REPO/vfio.sh"
ck_grep "23c the daemon probe is timeout-bounded" 'timeout "$PROBE_SECS" virsh -c qemu:///system list --all' "$REPO/vfio.sh"
ck_grep "23d the daemon restart is cooldown-gated (no restart-flapping)" 'autoheal-last.ts' "$REPO/vfio.sh"
ck_grep "23e the timer runs every 2 minutes" 'OnUnitActiveSec=2min' "$REPO/vfio.sh"
ck_grep "23f the --unstuck CLI maps to the heal-now mode" 'MODE="unstuck"' "$REPO/vfio.sh"
ck_grep "23g the menu option confirms the watchdog state (ON/OFF, like the LG entry)" 'Libvirt auto-heal watchdog is: $_wd_state' "$REPO/vfio.sh"
ck_grep "23h the reset sweep removes the watchdog files" 'rm -f "$WATCHDOG_SCRIPT" "$WATCHDOG_SERVICE" "$WATCHDOG_TIMER"' "$REPO/vfio.sh"
# 23i-23l functional: extract the generated watchdog VERBATIM and drive it
# in a sandbox — a FAILING fake virsh (the probe must fail) + an ACTIVE fake
# systemctl (the daemon claims active) + fake logger/notify-send/runuser so
# nothing touches the real journal or the real desktop. VFIO_DYNAMIC_DIR
# pins the cooldown stamp to the scratch.
sed -n '/write_file_atomic "\$WATCHDOG_SCRIPT" 0755 "root:root" <<.WDEOF./,/^WDEOF$/p' "$REPO/vfio.sh" | sed '1d;$d' > "$H/wd98.sh"
if bash -n "$H/wd98.sh"; then
  printf 'PASS: 23i the extracted watchdog is valid bash\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 23i the extracted watchdog failed bash -n\n' >&2; FAIL=$((FAIL+1)); FAILED+=("23i watchdog syntax")
fi
mkdir -p "$H/wdbin" "$H/out/wdstate"
cat > "$H/wdbin/virsh" <<'EOF'
#!/usr/bin/env bash
exit 1   # the probe must FAIL: the wedged-daemon scenario
EOF
cat > "$H/wdbin/systemctl" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'systemctl-cmd: %s\n' "$*" >> "$H/out/wd-systemctl-calls"
exit 0   # is-active -> active; restart -> done
EOF
cat > "$H/wdbin/logger" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'logger-line: %s\n' "$*" >> "$H/out/wd-logger-calls"
exit 0
EOF
cat > "$H/wdbin/notify-send" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'notify-args: %s\n' "$*" >> "$H/out/wd-notify-calls"
exit 0
EOF
cat > "$H/wdbin/runuser" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'runuser-args: %s\n' "$*" >> "$H/out/wd-runuser-calls"
while (( $# > 0 )); do
  [[ "$1" == "--" ]] && { shift; break; }
  shift
done
exec "$@"
EOF
chmod +x "$H/wdbin/"*
rm -f "$H/out/wd-systemctl-calls" "$H/out/wd-logger-calls" "$H/out/wd-notify-calls" "$H/out/wdstate/autoheal-last.ts"
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/wdstate" PATH="$H/wdbin:/usr/bin:/bin" \
  bash "$H/wd98.sh" >/dev/null 2>&1 || true
ck_grep "23j the heal FIRES: the wedged daemon is restarted" "systemctl-cmd: restart virtqemud" "$H/out/wd-systemctl-calls"
if [[ -s "$H/out/wdstate/autoheal-last.ts" ]]; then
  printf 'PASS: 23j2 the cooldown stamp is written before the restart\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 23j2 no autoheal-last.ts in the pinned state dir\n' >&2; FAIL=$((FAIL+1)); FAILED+=("23j2 cooldown stamp")
fi
ck_grep "23k the still-dead verdict reaches the desktop (reboot-needed notify)" "GPU freeze: reboot needed" "$H/out/wd-notify-calls"
ck_grep "23k2 the action reaches the journal tag line" "logger-line: -t vfio-dynamic -- autoheal: libvirt probe failed" "$H/out/wd-logger-calls"
_n_restarts_before="$(grep -c 'systemctl-cmd: restart virtqemud' "$H/out/wd-systemctl-calls" 2>/dev/null || echo 0)"
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/wdstate" PATH="$H/wdbin:/usr/bin:/bin" \
  bash "$H/wd98.sh" >/dev/null 2>&1 || true
_n_restarts_after="$(grep -c 'systemctl-cmd: restart virtqemud' "$H/out/wd-systemctl-calls" 2>/dev/null || echo 0)"
if [[ "$_n_restarts_before" == "$_n_restarts_after" ]]; then
  printf 'PASS: 23l the cooldown suppresses a second heal (no restart-flapping)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 23l the second run restarted again (%s -> %s)\n' "$_n_restarts_before" "$_n_restarts_after" >&2; FAIL=$((FAIL+1)); FAILED+=("23l cooldown")
fi

# 24 (R99): the heal-history ring + the --unstuck history display + the
# doctor watchdog status line. Statics + a functional re-drive of the
# block-23 sandbox (the heal already ran there — its events must be in
# the ring, the ring must stay bounded, and a --verbose run must print
# the recent history before its live pass).
ck_grep "24a the watchdog keeps the heal-history ring (state dir)" 'autoheal-history.log' "$REPO/vfio.sh"
ck_grep "24b the ring is trimmed to the last 20 events" 'tail -n 20 "$STATE_DIR/autoheal-history.log"' "$REPO/vfio.sh"
ck_grep "24c the verbose run shows the recent history up front" 'recent auto-heal events (last 10, oldest first)' "$REPO/vfio.sh"
ck_grep "24d the doctor reports the watchdog status line" 'Libvirt auto-heal watchdog: $_wd_state' "$REPO/vfio.sh"
ck_grep "24e the doctor derives the last-heal age from the cooldown stamp" 'last heal $(( $(date +%s) - _wd_ts ))s ago' "$REPO/vfio.sh"
_wd_ring="$H/out/wdstate/autoheal-history.log"
ck_grep "24f the heal action lands in the ring" "restarting-libvirt-daemon" "$_wd_ring"
ck_grep "24g the still-dead verdict lands in the ring" "still-unresponsive-after-restart" "$_wd_ring"
_wd_ring_n="$(wc -l < "$_wd_ring" 2>/dev/null || echo 0)"
if [[ "$_wd_ring_n" =~ ^[0-9]+$ ]] && (( _wd_ring_n <= 20 )); then
  printf 'PASS: 24h the ring is bounded (n=%s <= 20)\n' "$_wd_ring_n"; PASS=$((PASS+1))
else
  printf 'FAIL: 24h the ring exceeded the bound (n=%s)\n' "${_wd_ring_n:-?}" >&2; FAIL=$((FAIL+1)); FAILED+=("24h ring bound")
fi
rm -f "$H/out/wd-verbose.err"
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/wdstate" PATH="$H/wdbin:/usr/bin:/bin" \
  bash "$H/wd98.sh" --verbose >/dev/null 2>"$H/out/wd-verbose.err" || true
ck_grep "24i the --unstuck/verbose run prints the recent-history header" "recent auto-heal events" "$H/out/wd-verbose.err"
ck_grep "24j the verbose run shows the heal event line itself" "restarting-libvirt-daemon" "$H/out/wd-verbose.err"

# 25 (R100): the vBIOS ROM pin in the TUI — Modify VM -> Apply to VM gained
# "Pin vBIOS ROM to the guest GPU" (the context-aware wrapper: the WHY + the
# current per-VM state + the VBIOS/ candidate count + the TechPowerUp
# guidance, then the proven install_vbios_romfile), and Revert gained
# "Remove the vBIOS ROM pin" (remove_vbios_romfile under the shared guard).
ck_grep "25a the apply entry exists (R102 lockstep: state-aware label)" 'Pin vBIOS ROM to the guest GPU (currently $_vbios_word; UEFI/TianoCore boot screen on the physical monitor; works early OR dynamic)' "$REPO/vfio.sh"
ck_grep "25b the pin wrapper is defined" '_menu_vbios_pin()' "$REPO/vfio.sh"
ck_grep "25c the per-VM state helper is defined" '_vbios_menu_pin_state()' "$REPO/vfio.sh"
ck_grep "25d the state line names the romless consequence" 'not pinned (boots romless — no firmware output on the physical monitor)' "$REPO/vfio.sh"
ck_grep "25e the scope note is honest (hotplug ON can never show firmware)" 'firmware screens can never appear on it (use the SPICE/QEMU console)' "$REPO/vfio.sh"
ck_grep "25f the apply dispatch guards + runs the wrapper" 'if _menu_vm_guarded "vBIOS ROM pin" ""; then' "$REPO/vfio.sh"
ck_grep "25g the revert entry exists" 'Remove the vBIOS ROM pin (VM boots from the live ROM read again; works early OR dynamic)' "$REPO/vfio.sh"
ck_grep "25h the revert dispatch guards + removes the pin" 'if _menu_vm_guarded "Remove vBIOS ROM pin" ""; then' "$REPO/vfio.sh"
# 25i-25j functional: the state helper VERBATIM, driven with a STUBBED
# shared enumerator (one pinned VM, one romless VM) — the output must name
# the pinned rom file and the romless consequence per VM.
sed -n '/^_vbios_menu_pin_state()/,/^}/p' "$REPO/vfio.sh" > "$H/vbiosfn.sh"
cat > "$H/out/vbios-run.sh" <<VEOF
#!/usr/bin/env bash
say() { printf 'say: %s\n' "\$1"; }
profile_recognize() { _LA_REC_MODE=on; return 0; }
_list_guest_gpu_vms() {
  printf '%s\0%s\0' 'GAMING' "<domain><devices><hostdev><rom file='/VBIOS/fake.rom'/></hostdev></devices></domain>"
  printf '%s\0%s\0' 'LABVM' '<domain><devices><hostdev/></devices></domain>'
}
source "\$1"
_vbios_menu_pin_state
VEOF
bash "$H/out/vbios-run.sh" "$H/vbiosfn.sh" > "$H/out/vbios-state.out" 2>&1 || true
ck_grep "25i the state helper reports a pinned VM with its rom file" "GAMING: pinned (/VBIOS/fake.rom)" "$H/out/vbios-state.out"
ck_grep "25j the state helper reports a romless VM honestly" "LABVM: not pinned" "$H/out/vbios-state.out"

# 27 (R102): the vBIOS TUI entry DETECTS + SHOWS its state — the Apply-to-VM
# menu label is state-aware (currently pinned / not pinned, recomputed every
# redraw) and the per-VM state lines carry the recognized hotplug mode so
# "not pinned + hotplug ON" reads as the correct state it is.
ck_grep "27a the menu label is state-aware (R98 pattern)" 'Pin vBIOS ROM to the guest GPU (currently $_vbios_word' "$REPO/vfio.sh"
ck_grep "27b the word helper is defined" '_vbios_pin_menu_word()' "$REPO/vfio.sh"
ck_grep "27c pinned only when EVERY guest-GPU VM is pinned" '_pinned == _total' "$REPO/vfio.sh"
ck_grep "27d the state lines show the hotplug-on mode" 'hotplug ON (the GPU joins after Windows boots' "$REPO/vfio.sh"
ck_grep "27e the state lines show the hotplug-off mode" 'hotplug OFF (GPU present at boot — the pin gives TianoCore' "$REPO/vfio.sh"
ck_grep "27f the wrapper states the hotplug-on guidance explicitly" 'there is no hostdev to pin' "$REPO/vfio.sh"
ck_grep "27g the state line carries the detected hotplug mode (stub unit)" "hotplug ON (the GPU joins after Windows boots" "$H/out/vbios-state.out"
sed -n '/^_vbios_pin_menu_word()/,/^}/p' "$REPO/vfio.sh" > "$H/vbiosword.sh"
cat > "$H/out/vbiosword-run.sh" <<VWEOF
#!/usr/bin/env bash
# NOTE: the XMLs are captured into NAMED vars first — a function called with
# no arguments has its OWN (empty) positional parameters, so \$2/\$3 inside
# the stub would NOT see the runner script's args (the first draft of this
# stub made exactly that mistake and 27i failed).
_X1="\$2"; _X2="\$3"
_list_guest_gpu_vms() {
  printf '%s\0%s\0' 'GAMING' "\$_X1"
  printf '%s\0%s\0' 'LABVM' "\$_X2"
}
source "\$1"
_vbios_pin_menu_word
VWEOF
bash "$H/out/vbiosword-run.sh" "$H/vbiosword.sh" "<domain><devices><hostdev><rom file='/x.rom'/></hostdev></devices></domain>" '<domain><devices><hostdev/></devices></domain>' > "$H/out/vbiosword-mixed.out" 2>&1 || true
if [[ "$(cat "$H/out/vbiosword-mixed.out" 2>/dev/null || true)" == "not pinned" ]]; then
  printf 'PASS: 27h the word is not pinned when any VM is unpinned\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 27h mixed state gave %s\n' "$(cat "$H/out/vbiosword-mixed.out" 2>/dev/null || true)" >&2; FAIL=$((FAIL+1)); FAILED+=("27h word mixed state")
fi
bash "$H/out/vbiosword-run.sh" "$H/vbiosword.sh" "<domain><devices><hostdev><rom file='/x.rom'/></hostdev></devices></domain>" "<domain><devices><hostdev><rom file='/y.rom'/></hostdev></devices></domain>" > "$H/out/vbiosword-all.out" 2>&1 || true
if [[ "$(cat "$H/out/vbiosword-all.out" 2>/dev/null || true)" == "pinned" ]]; then
  printf 'PASS: 27i the word is pinned when every VM is pinned\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 27i all-pinned state gave %s\n' "$(cat "$H/out/vbiosword-all.out" 2>/dev/null || true)" >&2; FAIL=$((FAIL+1)); FAILED+=("27i word all pinned")
fi

# 26 (R101): the VM MAINTENANCE MODE — the safe-service mode wired everywhere
# the hotplug toggle lives. ON: GPU away (hotplug fragments) + <video> ->
# virtio boot display; the current mode + video are REMEMBERED FIRST (R96
# pattern) and the next run restores them exactly. Statics + a functional
# unit of the video-restore patcher (none-restore strips attrs per the RNG
# rule; virtio-restore re-applies stored attrs; idempotent rc 3).
ck_grep "26a the smart toggle is defined" 'maintenance_mode_toggle()' "$REPO/vfio.sh"
ck_grep "26b the per-VM remember flag (R96 pattern)" 'maintenance-mode.$_dom' "$REPO/vfio.sh"
ck_grep "26c the video model is remembered" 'video_model=%s' "$REPO/vfio.sh"
ck_grep "26d enable reuses the proven virtio boot-display patcher" '_lg_set_vm_display_live_attach "$_tmp"' "$REPO/vfio.sh"
ck_grep "26e the video-restore patcher is defined" '_maintenance_video_restore()' "$REPO/vfio.sh"
ck_grep "26f a failed revert KEEPS the flag (retries)" 'flag kept — re-run' "$REPO/vfio.sh"
ck_grep "26g actions journal under the shared tag" 'logger -t vfio-dynamic -- "maintenance: on' "$REPO/vfio.sh"
ck_grep "26h the tray menu entry exists" 'maint_act = menu.addAction("Maintenance mode…")' "$REPO/vfio.sh"
ck_grep "26i the tray label shows the current state" 'Maintenance mode (currently %s)' "$REPO/vfio.sh"
ck_grep "26j the tray pkexec call" 'subprocess.call(["pkexec", VFIO_BIN, "--maintenance-mode"])' "$REPO/vfio.sh"
ck_grep "26k the CLI mode is parsed" 'MODE="maintenance-mode"' "$REPO/vfio.sh"
ck_grep "26l the Modify-VM menu entry exists" 'Maintenance mode (boot on the virtio display' "$REPO/vfio.sh"
ck_grep "26m the maintenance polkit action exists" 'LIVE_ATTACH_MAINT_POLKIT_ACTION="dev.vfio.maintenance-mode"' "$REPO/vfio.sh"
ck_grep "26n remove_live_attach sweeps the flags" 'rm -f "${VFIO_DYNAMIC_DIR:-/var/lib/vfio-dynamic}"/maintenance-mode.*' "$REPO/vfio.sh"
# 26o-26q functional: the video-restore patcher VERBATIM against a fake VM
# XML — restore-to-none strips every attr (the libvirt RNG rule), a second
# identical call exits 3 (idempotent — nothing to define), and a
# restore-to-virtio re-applies the stored attrs.
sed -n '/^_maintenance_video_restore()/,/^}/p' "$REPO/vfio.sh" > "$H/maintfn.sh"
cat > "$H/out/maint-video.xml" <<'MXEOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <video>
      <model type='virtio' heads='1' primary='yes'/>
    </video>
  </devices>
</domain>
MXEOF
_rc=0; bash -c "source '$H/maintfn.sh'; _maintenance_video_restore '$H/out/maint-video.xml' none ''" || _rc=$?
if [[ "$_rc" == "0" ]] && grep -qF '<model type="none" />' "$H/out/maint-video.xml"; then
  printf 'PASS: 26o restore-to-none strips every attr (RNG rule)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 26o restore-to-none rc=%s, xml: %s\n' "$_rc" "$(grep -o "<model[^>]*" "$H/out/maint-video.xml" 2>/dev/null || echo none)" >&2; FAIL=$((FAIL+1)); FAILED+=("26o restore to none")
fi
_rc=0; bash -c "source '$H/maintfn.sh'; _maintenance_video_restore '$H/out/maint-video.xml' none ''" || _rc=$?
if [[ "$_rc" == "3" ]]; then
  printf 'PASS: 26p the restore is idempotent (rc 3 when already exact)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 26p idempotent re-run rc=%s (wanted 3)\n' "$_rc" >&2; FAIL=$((FAIL+1)); FAILED+=("26p restore idempotent")
fi
_rc=0; bash -c "source '$H/maintfn.sh'; _maintenance_video_restore '$H/out/maint-video.xml' virtio \"heads='1';primary='yes'\"" || _rc=$?
if [[ "$_rc" == "0" ]] && grep -qF '<model type="virtio" heads="1" primary="yes" />' "$H/out/maint-video.xml"; then
  printf 'PASS: 26q restore-to-virtio re-applies the stored attrs\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 26q restore-to-virtio rc=%s, xml: %s\n' "$_rc" "$(grep -o "<model[^>]*" "$H/out/maint-video.xml" 2>/dev/null || echo none)" >&2; FAIL=$((FAIL+1)); FAILED+=("26q restore to virtio")
fi

# 28 (R103): the S3 reset cycle + the capability-relative setpci fix + the
# graceful vm-stop. Statics + a FUNCTIONAL sandbox drive of the extracted S3
# worker (fake virsh/rtcwake/systemctl/logger; the deep-sleep gate reads the
# REAL /sys/power/mem_sleep — this host has [deep] — and the health check
# probes the REAL live card, so a genuine PASS is recorded; the cooldown
# then blocks a second cycle within 600s).
ck_grep "28a the LnkCtl reads are capability-relative" 'CAP_EXP+10.w' "$REPO/vfio.sh"
ck_grep "28b the LnkCtl2 accesses are capability-relative" 'CAP_EXP+30.w' "$REPO/vfio.sh"
ck_grep "28c the LnkSta polls are capability-relative" 'CAP_EXP+12.w' "$REPO/vfio.sh"
ck_not_grep "28d no old fixed-offset LnkCtl reads remain" '"$_upstream" 68.w' "$REPO/vfio.sh"
ck_not_grep "28e no old fixed-offset LnkCtl2 remains" '"$_upstream" 88.w' "$REPO/vfio.sh"
ck_not_grep "28f no old fixed-offset LnkSta remains" '"$_upstream" 6A.w' "$REPO/vfio.sh"
ck_grep "28g the S3 conf key defaults OFF" 'VFIO_DYNAMIC_S3_RESET="0"' "$REPO/vfio.sh"
ck_grep "28h the worker generator is defined" 'install_s3_reset_worker()' "$REPO/vfio.sh"
ck_grep "28i the hook fires the worker detached" 'systemd-run --no-block --unit="vfio-s3-reset-$(date +%s)"' "$REPO/vfio.sh"
ck_grep "28j the alarm is RTC-only then systemd suspend (never rtcwake -m mem)" 'rtcwake -m no -s "$S3_SECS"' "$REPO/vfio.sh"
ck_grep "28k the cooldown stamp exists" 's3-reset-last.ts' "$REPO/vfio.sh"
ck_grep "28l the 5/5 gate is enforced with the documented override" 'VFIO_S3_FORCE=1 sudo $SCRIPT_NAME --s3-reset-on' "$REPO/vfio.sh"
ck_grep "28m vm-stop live-detaches via the device fragments" 'detach-device "$_dom" "$LIVE_ATTACH_GPU_XML" --live' "$REPO/vfio.sh"
ck_grep "28n vm-stop waits for the device-removed confirmation" '--event device-removed --timeout 25' "$REPO/vfio.sh"
ck_grep "28o remove_live_attach sweeps the worker" 'rm -f "$S3_RESET_WORKER"' "$REPO/vfio.sh"
# 28p-28t functional: the extracted S3 worker VERBATIM in a sandbox.
sed -n "/write_file_atomic \"\$S3_RESET_WORKER\" 0755 \"root:root\" <<.S3EOF./,/^S3EOF\$/p" "$REPO/vfio.sh" | sed "1d;\$d" > "$H/s3worker.sh"
if bash -n "$H/s3worker.sh"; then
  printf 'PASS: 28p the extracted S3 worker is valid bash\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 28p the extracted S3 worker failed bash -n\n' >&2; FAIL=$((FAIL+1)); FAILED+=("28p worker syntax")
fi
mkdir -p "$H/s3bin" "$H/out/s3state"
cat > "$H/s3bin/virsh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$H/s3bin/rtcwake" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'rtcwake-args: %s\n' "$*" >> "$H/out/s3-calls"
exit 0
EOF
cat > "$H/s3bin/systemctl" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'systemctl-args: %s\n' "$*" >> "$H/out/s3-calls"
exit 0
EOF
cat > "$H/s3bin/logger" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
printf 'logger-line: %s\n' "$*" >> "$H/out/s3-logger"
exit 0
EOF
# R119: the CanSuspend stub — the worker now ASKS logind before sleeping
# (the AllowSuspend=no / polkit blocker class). Controlled by
# $H/out/busctl-answer ("yes"/"no"; missing = yes) so the drives stay
# host-independent (the REAL busctl would answer for the live host).
cat > "$H/s3bin/busctl" <<'EOF'
#!/usr/bin/env bash
H="${R82_H:?}"
if [[ "$(cat "$H/out/busctl-answer" 2>/dev/null || echo yes)" == "no" ]]; then
  printf 's "no"\n'
else
  printf 's "yes"\n'
fi
exit 0
EOF
chmod +x "$H/s3bin/"*
rm -f "$H/out/s3-calls" "$H/out/s3state/s3-reset-last.ts" "$H/out/s3state/s3-card-clean" "$H/out/s3state/s3-test-pass.log"
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/s3state" PATH="$H/s3bin:/usr/bin:/bin" \
  bash "$H/s3worker.sh" manual >/dev/null 2>&1 || true
ck_grep "28q the sequence fires: RTC alarm then systemd suspend" "systemctl-args: suspend" "$H/out/s3-calls"
ck_grep "28r the alarm is RTC-only (mode no)" "rtcwake-args: -m no -s 10" "$H/out/s3-calls"
ck_grep "28s the live card PASSES the post-resume health check (recorded)" "PASS vendor=" "$H/out/s3state/s3-test-pass.log"
_n_s3="$(grep -c "rtcwake-args" "$H/out/s3-calls" 2>/dev/null || echo 0)"
_rc2=0
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/s3state" PATH="$H/s3bin:/usr/bin:/bin" \
  bash "$H/s3worker.sh" manual >/dev/null 2>&1 || _rc2=$?
_n_s3b="$(grep -c "rtcwake-args" "$H/out/s3-calls" 2>/dev/null || echo 0)"
# 28t (R123): the MANUAL re-run is NOT timer-blocked any more (the explicit
# confirm is the guard) — it cycles again and records a second PASS.
if [[ "$_n_s3b" == "$((_n_s3 + 1))" && "$_rc2" == "0" ]]; then
  printf 'PASS: 28t the manual re-run cycles again (R123: no cooldown — back-to-back is fine)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 28t the manual re-run did not cycle again (%s -> %s, rc=%s)\n' "$_n_s3" "$_n_s3b" "$_rc2" >&2; FAIL=$((FAIL+1)); FAILED+=("28t s3 manual rerun")
fi
# 28v (R123): the DETACHED re-run skips — the auto-detection sees a clean
# card (the passes wrote the s3-card-clean stamp; no guest session since).
_rc3=0
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/s3state" PATH="$H/s3bin:/usr/bin:/bin" \
  bash "$H/s3worker.sh" >/dev/null 2>&1 || _rc3=$?
_n_s3c="$(grep -c "rtcwake-args" "$H/out/s3-calls" 2>/dev/null || echo 0)"
if [[ "$_n_s3c" == "$_n_s3b" && "$_rc3" == "0" ]]; then
  printf 'PASS: 28v the detached re-run skips (auto-detection: the card is not dirty)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 28v the detached re-run cycled anyway (%s -> %s, rc=%s)\n' "$_n_s3b" "$_n_s3c" "$_rc3" >&2; FAIL=$((FAIL+1)); FAILED+=("28v s3 autodetect skip")
fi

# 28u (R119): with logind answering CanSuspend=no the worker must ABORT
# (exit 2, the abort class) BEFORE any rtcwake/systemctl call — the
# AllowSuspend=no / polkit blocker class (healthy targets, refused verb).
printf 'no\n' > "$H/out/busctl-answer"
rm -f "$H/out/s3state/s3-card-clean" "$H/out/s3-calls"
R82_H="$H" VFIO_DYNAMIC_DIR="$H/out/s3state" PATH="$H/s3bin:/usr/bin:/bin" \
  bash "$H/s3worker.sh" manual >/dev/null 2>&1 || true
if [[ ! -s "$H/out/s3-calls" ]] && grep -q 'ABORT: logind refuses suspend' "$H/out/s3-logger" 2>/dev/null; then
  printf 'PASS: 28u CanSuspend=no aborts before any rtcwake/systemctl call\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 28u CanSuspend=no run: calls=%s logger=%s\n' "$(cat "$H/out/s3-calls" 2>/dev/null | tr '\n' ';' || echo none)" "$(grep 'ABORT:' "$H/out/s3-logger" 2>/dev/null | tail -1)" >&2; FAIL=$((FAIL+1)); FAILED+=("28u cansuspend abort")
fi
printf 'yes\n' > "$H/out/busctl-answer"

# 29 (R104): the LG game-audio path is now the emulated ICH9 HDA card — the
# live fix (default-device switch + both exclusive-mode boxes off in Windows)
# ended the in-game SPICE audio dropouts the client-USB-audio device had.
ck_grep "29a the HDA patcher is defined" '_lg_ensure_hda_audio_to_vm()' "$REPO/vfio.sh"
ck_grep "29b the patcher ensures the ICH9 sound card" "ET.SubElement(devices, 'sound', {'model': 'ich9'})" "$REPO/vfio.sh"
ck_grep "29c the patcher ensures the spice audio backend" "ET.SubElement(devices, 'audio', {'id': '1', 'type': 'spice'})" "$REPO/vfio.sh"
ck_grep "29d install_looking_glass calls the patcher per VM" '_lg_ensure_hda_audio_to_vm "$_tmp"' "$REPO/vfio.sh"
ck_grep "29e _lg_apply_to_vm calls the patcher too (the live-attach path)" '_lg_ensure_hda_audio_to_vm "$_file"' "$REPO/vfio.sh"
ck_grep "29f the setup lists the game-audio path in its description" 'GAME-AUDIO path: the emulated High Definition Audio card' "$REPO/vfio.sh"
ck_grep "29g the FINAL STEP gives the two Windows steps" "set 'High Definition Audio' (the ICH9 card) as the DEFAULT device" "$REPO/vfio.sh"
ck_grep "29h the FINAL STEP names the exclusive-mode fix" "UNTICK both 'Allow applications to take exclusive" "$REPO/vfio.sh"
# 29i-29k functional: the patcher VERBATIM against fake VM XML — a VM
# without sound gains the ICH9 card + spice audio backend; the identical
# re-run exits 3; a foreign sound model (the old usb) flips to ich9.
sed -n '/^_lg_ensure_hda_audio_to_vm()/,/^}/p' "$REPO/vfio.sh" > "$H/hdafn.sh"
cat > "$H/out/vm-audio1.xml" <<'XAEOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <graphics type='spice'/>
  </devices>
</domain>
XAEOF
_rc=0; bash -c "source '$H/hdafn.sh'; _lg_ensure_hda_audio_to_vm '$H/out/vm-audio1.xml'" || _rc=$?
if [[ "$_rc" == "0" ]] && grep -qF '<sound model="ich9" />' "$H/out/vm-audio1.xml" && grep -qF '<audio id="1" type="spice" />' "$H/out/vm-audio1.xml"; then
  printf 'PASS: 29i the patcher adds the ICH9 card + spice audio backend\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 29i add rc=%s, xml: %s\n' "$_rc" "$(grep -oE '<(sound|audio)[^>]*>' "$H/out/vm-audio1.xml" 2>/dev/null | tr '\n' ' ')" >&2; FAIL=$((FAIL+1)); FAILED+=("29i hda add")
fi
_rc=0; bash -c "source '$H/hdafn.sh'; _lg_ensure_hda_audio_to_vm '$H/out/vm-audio1.xml'" || _rc=$?
if [[ "$_rc" == "3" ]]; then
  printf 'PASS: 29j the patcher is idempotent (rc 3 when already exact)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 29j idempotent re-run rc=%s (wanted 3)\n' "$_rc" >&2; FAIL=$((FAIL+1)); FAILED+=("29j hda idempotent")
fi
cat > "$H/out/vm-audio2.xml" <<'XAEOF'
<domain type='kvm'>
  <name>testvm</name>
  <devices>
    <sound model='usb'/>
  </devices>
</domain>
XAEOF
_rc=0; bash -c "source '$H/hdafn.sh'; _lg_ensure_hda_audio_to_vm '$H/out/vm-audio2.xml'" || _rc=$?
if [[ "$_rc" == "0" ]] && grep -qF '<sound model="ich9"' "$H/out/vm-audio2.xml" && ! grep -qF "model='usb'" "$H/out/vm-audio2.xml" && ! grep -qF 'model="usb"' "$H/out/vm-audio2.xml"; then
  printf 'PASS: 29k a foreign sound model flips to ich9 (the old usb path)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 29k flip rc=%s, xml: %s\n' "$_rc" "$(grep -oE '<sound[^>]*>' "$H/out/vm-audio2.xml" 2>/dev/null || echo none)" >&2; FAIL=$((FAIL+1)); FAILED+=("29k hda flip")
fi

# 30 (R105): the LG shmem size is RESPECTED — the user's explicit size-menu
# pick is PERSISTED (VFIO_LG_SHMEM_SIZE) and every auto path resolves the
# EFFECTIVE size (persisted pick > the VM's existing shmem > 64) instead of
# stomping back to the default (the live report: a 512MB 4K pick was reset
# to 64 by a --install-dynamic-binding re-run).
ck_grep "30a the effective-size helper is defined" '_lg_effective_shmem_size()' "$REPO/vfio.sh"
ck_grep "30b resolution order 1: the persisted conf pick" '/^VFIO_LG_SHMEM_SIZE=/' "$REPO/vfio.sh"
ck_grep "30c resolution order 2: the existing VM shmem (the R48g helper)" '_lg_vm_shmem_info "$_xml" 2>/dev/null | cut -f2' "$REPO/vfio.sh"
ck_grep "30d the size-menu pick is persisted" 'rewrite_conf_key "VFIO_LG_SHMEM_SIZE" "$size"' "$REPO/vfio.sh"
ck_grep "30e the menu shows the current effective size first" 'Current shared-memory size in effect' "$REPO/vfio.sh"
ck_grep "30f _lg_apply_to_vm resolves the effective size when none is given" '_size="$(_lg_effective_shmem_size)"' "$REPO/vfio.sh"
ck_grep "30g the conf default is empty (AUTO)" 'VFIO_LG_SHMEM_SIZE=""' "$REPO/vfio.sh"
ck_grep "30h the sync map carries the key" '[VFIO_LG_SHMEM_SIZE]=""' "$REPO/vfio.sh"
# 30i-30k functional: the helper VERBATIM (with the REAL _lg_vm_shmem_info),
# driven through all three resolution modes. NOTE the R102 lesson: the XML
# goes into a NAMED var — a function called via < <(...) with no args has
# its own empty positional params.
sed -n '/^_lg_effective_shmem_size()/,/^}/p' "$REPO/vfio.sh" > "$H/lgszfn.sh"
sed -n '/^_lg_vm_shmem_info()/,/^}/p' "$REPO/vfio.sh" > "$H/lginfofn.sh"
cat > "$H/out/lgsz-run.sh" <<'LGSZEOF'
#!/usr/bin/env bash
CONF_FILE="$1"; LG_DEFAULT_SIZE=64; _X="$2"
_list_guest_gpu_vms() { printf '%s\0%s\0' 'GAMING' "$_X"; }
source "$3"; source "$4"
_lg_effective_shmem_size
LGSZEOF
printf 'VFIO_LG_SHMEM_SIZE="512"\n' > "$H/out/lgsz-conf-a"
_r="$(bash "$H/out/lgsz-run.sh" "$H/out/lgsz-conf-a" '<domain></domain>' "$H/lgszfn.sh" "$H/lginfofn.sh" 2>/dev/null || true)"
if [[ "$_r" == "512" ]]; then
  printf 'PASS: 30i the persisted pick (512) wins over everything\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 30i persisted-pick mode gave %s (wanted 512)\n' "$_r" >&2; FAIL=$((FAIL+1)); FAILED+=("30i persisted pick wins")
fi
printf 'OTHER=1\n' > "$H/out/lgsz-conf-b"
_r="$(bash "$H/out/lgsz-run.sh" "$H/out/lgsz-conf-b" "<domain><devices><shmem name='looking-glass'><model type='ivshmem-plain'/><size unit='M'>256</size></shmem></devices></domain>" "$H/lgszfn.sh" "$H/lginfofn.sh" 2>/dev/null || true)"
if [[ "$_r" == "256" ]]; then
  printf 'PASS: 30j the existing VM shmem (256) is detected + respected\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 30j VM-detect mode gave %s (wanted 256)\n' "$_r" >&2; FAIL=$((FAIL+1)); FAILED+=("30j VM size respected")
fi
_r="$(bash "$H/out/lgsz-run.sh" "$H/out/lgsz-conf-b" '<domain><devices></devices></domain>' "$H/lgszfn.sh" "$H/lginfofn.sh" 2>/dev/null || true)"
if [[ "$_r" == "64" ]]; then
  printf 'PASS: 30k a fresh setup falls back to the 64 default\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 30k fresh mode gave %s (wanted 64)\n' "$_r" >&2; FAIL=$((FAIL+1)); FAILED+=("30k fresh default")
fi

# 31 (R106): the Swedish-virsh locale fix — a shut-off VM reports "avstängd"
# on this host, so an UNPINNED domstate comparison against the English
# "shut off" read every shut-off VM as running (maintenance + vm-stop
# refused with "No VM was changed (running/unknown)"). Verified live:
# raw domstate = avstängd; LC_ALL=C domstate = "shut off".
ck_not_grep "31a no unpinned domstate capture remains (the locale bug)" '_st="$(timeout' "$REPO/vfio.sh"
ck_grep "31b the maintenance/vm-stop state gates are locale-pinned" 'LC_ALL=C timeout 10 virsh -c qemu:///system domstate "$_dom"' "$REPO/vfio.sh"
_n_pinned="$(grep -c 'LC_ALL=C timeout 10 virsh -c qemu:///system domstate' "$REPO/vfio.sh" 2>/dev/null || echo 0)"
if [[ "$_n_pinned" == "3" ]]; then
  printf 'PASS: 31c all three former stomp gates are pinned (enable + revert + vm-stop)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 31c expected 3 pinned domstate gates, saw %s\n' "$_n_pinned" >&2; FAIL=$((FAIL+1)); FAILED+=("31c three pinned gates")
fi

# 32 (R107): the tray applet has NO Quit entry — a Quit that only comes back
# at the next Plasma login is a trap (the live report: "user thinks it will
# be back but wont"). Also: the whole generated applet now passes a python
# PARSE check (py_compile) — the first time the full applet is syntax-
# validated in the suite.
_tray_h="$(sed -n '/write_file_atomic "\$LIVE_ATTACH_TRAY" 0755 "root:root" <<.TRAYEOF./,/^TRAYEOF$/p' "$REPO/vfio.sh" | sed '1d;$d')"
if printf '%s\n' "$_tray_h" | grep -Fq 'addAction("Quit")'; then
  printf 'FAIL: 32a the tray still has a Quit entry\n' >&2; FAIL=$((FAIL+1)); FAILED+=("32a no tray Quit entry")
else
  printf 'PASS: 32a the tray has no Quit entry\n'; PASS=$((PASS+1))
fi
printf '%s\n' "$_tray_h" >"$H/tray.py"
if python3 -m py_compile "$H/tray.py" 2>/dev/null; then
  printf 'PASS: 32b the generated tray applet is valid python (py_compile)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 32b the generated tray applet failed py_compile\n' >&2; FAIL=$((FAIL+1)); FAILED+=("32b tray py_compile")
fi
rm -f "${H}/tray.pyc" "$H/__pycache__" -r 2>/dev/null || true
ck_grep "32c the tray menu keeps its real actions (Toggle hotplug)" 'menu.addAction("Toggle hotplug")' "$H/tray.py"
ck_grep "32d the tray menu keeps its real actions (Maintenance mode)" 'menu.addAction("Maintenance mode…")' "$H/tray.py"

# 33 (R108): the R101 maintenance flaw fixed — the hot-attach machinery was
# never disarmed, so the helper still hot-attached the card during a
# maintenance session (the live report). The hook now skips the helper, the
# helper self-aborts (defense in depth), and the tray shows the maintenance
# state instead of a misleading "hotplug ON".
ck_grep "33a the hook SKIPS the helper while maintenance is active" 'action=maintenance-skip-helper domain=$DOMAIN' "$REPO/vfio.sh"
ck_grep "33b the helper self-aborts in maintenance (defense in depth)" 'maintenance-skip: domain=%s is in maintenance mode' "$REPO/vfio.sh"
ck_grep "33c the tray shows the maintenance state first" 'MAINTENANCE (GPU away — no hot-attach this session' "$REPO/vfio.sh"
ck_grep "33d the tray refuses a hotplug toggle during maintenance" 'Leave maintenance mode first (menu: Maintenance mode…)' "$REPO/vfio.sh"
ck_grep "33e the already-active install re-run regenerates the tray" 'install_live_attach_tray || note "WARN: tray regeneration incomplete' "$REPO/vfio.sh"
ck_grep "33f the tray has a maintenance color" '_BLUE = "#0074d9"' "$REPO/vfio.sh"

# 34 (R109): the maintenance-leave CARD-SURVIVAL guarantee — the log dive
# (boots -3..0) found the death: the pre-R108 session left the card parked
# on vfio-pci with guest-used state, and the start after leaving maintenance
# was a cold attach on that dirty card. The revert now rebounds a parked
# card to amdgpu (the driver re-initializes it = a clean next attach), and
# the video-remember extraction is anchored to the <video> BLOCK (the old
# first-<model> grep grabbed the NIC's model — remembered_video=e1000e).
ck_grep "34a the video-remember anchors to the <video> block (the e1000e fix)" "/<video>/{inv=1} inv{print}" "$REPO/vfio.sh"
ck_grep "34b the revert rebounds a parked card to amdgpu (survival guarantee)" 'rebinding to amdgpu so the next VM start attaches a CLEAN card' "$REPO/vfio.sh"
ck_grep "34c the card clean-up is journal-logged (R110 lockstep: the shared helper)" 'card-cleaned domain=$_cdom rebound=amdgpu' "$REPO/vfio.sh"

# 35 (R110): the SAME death through a different door — a cold (hotplug-off)
# session leaves the card parked on vfio-pci with guest-used state, and
# toggling hotplug ON after the shutdown points the next hot-attach at that
# dirty card. The survival-clean is now the SHARED helper and the TOGGLE
# calls it after every successful per-VM apply.
ck_grep "35a the shared card-clean helper is defined" '_card_clean_for_next_attach()' "$REPO/vfio.sh"
_n_cclean="$(grep -cF '_card_clean_for_next_attach "$_dom"' "$REPO/vfio.sh" 2>/dev/null || echo 0)"
if [[ "$_n_cclean" == "2" ]]; then
  printf 'PASS: 35b both call sites wired (maintenance revert + hotplug toggle)\n'; PASS=$((PASS+1))
else
  printf 'FAIL: 35b expected 2 call sites (revert + toggle), saw %s\n' "$_n_cclean" >&2; FAIL=$((FAIL+1)); FAILED+=("35b two clean call sites")
fi
ck_grep "35c the toggle documents the dirty-card rationale" 'a toggle after a guest-used session' "$REPO/vfio.sh"
ck_grep "35d the clean is a no-op when the card is already on amdgpu" 'a no-op when the card is already on amdgpu' "$REPO/vfio.sh"

# 36 (R111): the Boot VGA SAFETY GUARD — the live report: the user tried
# REBIND_HOST=1 and amdgpu CRASHED. On a Boot VGA guest GPU (this host:
# 0e:00.0 boot_vga=1, the desktop on the other card), re-driving the card
# with amdgpu mid-session re-arms the vgaarb/compositor crash class. The
# shared clean now skips the rebind on Boot VGA and points at the S3 cycle.
ck_grep "36a the clean guards on boot_vga" '/sys/bus/pci/devices/${GUEST_GPU_BDF}/boot_vga' "$REPO/vfio.sh"
ck_grep "36b the Boot VGA skip is journaled with the reason" 'card-clean skipped domain=$_cdom reason=boot-vga' "$REPO/vfio.sh"
ck_grep "36c the skip points at the S3 cycle (the only safe clean here)" 'The safe clean on this host' "$REPO/vfio.sh"

echo
echo "PASS=$PASS FAIL=$FAIL"
if (( FAIL > 0 )); then
  echo "FAIL SUMMARY ($FAIL):"
  for f in "${FAILED[@]}"; do echo " - $f"; done
  exit 1
fi
echo "ALL CHECKS PASSED"

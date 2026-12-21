---
name: wuji-cli-doctor
description: "Run health checks on WUJI devices with wuji device check (permanent alias: wuji doctor): EMF disconnect detection, tactile sensor dead pixel / bad row / bad column detection, and a firmware version report for every device. Use wuji system check for host-only checks and wuji device selftest for the WUJI Hand 2 self-tests (comm_reliability, joint_signal) and the WUJI Glove IMU self-test (imu). Use when a glove is not working, sensor data is abnormal, a firmware update may be available, communication drops are suspected, or a device checkup is needed."
compatibility: Requires WUJI CLI installed with the wuji executable available on PATH. Run `wuji update --skills` first so these skills match the installed CLI version.
metadata:
  author: wuji-technology
  version: "2026.12.21"
  requires:
    bins:
      - wuji
  cliHelp: "wuji device check --help"
---

`wuji device check` (permanent alias `wuji doctor`) connects to each device, samples real-time data (about 100 frames, done within seconds), and prints a tree-style checkup report.

Currently supported devices and fault types:

- all devices
  - Firmware version: compares the device's firmware with the latest catalog version. An available update or an unavailable version check is a warning and does not change the exit code. The lookup has a 5-second wait budget and runs alongside sensor sampling. Update guidance uses `wuji firmware update --sn <SN>`.
- wuji_glove
  - EMF disconnect detection: pinpoints the affected finger and tells RX (receive) faults from TX (transmit) faults
  - Tactile sensor dead pixel / bad row / bad column detection (keep the glove static — don't wear or press it, or false positives may occur)
- wuji_hand_2 (`wuji device selftest`)
  - `joint_signal`: per-joint position sensor signal self-test. Moves the fingers — clear the area and confirm the preconditions before starting. Joints that reach the warning level are marked `WARN` unless they exceed the repair limit; the run reports `WARN` only when every joint was measured and none failed
  - `comm_reliability`: read-only communication self-test (requires a direct network cable connection). Checks the computer-to-device link, real-time state stream continuity, and finger communication without moving the joints or altering device parameters
- wuji_glove (`wuji device selftest`)
  - `imu`: read-only IMU self-test. Lists each IMU as `PASS`, `WARN`, `FAIL`, or `NOT_RUN`, with a message and a suggested action. `NOT_RUN` means there is no result for that IMU yet, for example in the first 15 seconds after power-on. If the WUJI Glove firmware does not support diagnostics, the run is `unsupported` even when some IMUs show `FAIL`; update it with `wuji firmware update --sn <SN>`. Otherwise any `FAIL` makes the run `fail`; with no `FAIL`, any `NOT_RUN`, or no IMU state at all, makes the run `indeterminate`: wait about 15 seconds and run it again

## Usage

```bash
wuji device check                    # Read-only checkup on every applicable device (alias: wuji doctor)
wuji device check --sn <SN>          # Read-only checkup on one device
wuji device check -v                 # Show all check items (passing items hidden by default)
wuji device check --json             # The same information as the tree report, as structured JSON
wuji system check                    # Host-only checks: CLI/SDK versions, OS, network interfaces
wuji device selftest --list          # List selftest items (local query)
wuji device selftest comm_reliability --sn <SN>  # Run the read-only WUJI Hand 2 communication self-test
wuji device selftest imu --sn <SN>   # Run the read-only WUJI Glove IMU self-test
```

With no target, `wuji device check` checks host facts first, then every scanned device,
with no selection prompt and no `--sn` required. `--sn` / `--address` narrows the device
check to that one device.
`wuji doctor` is a permanent alias for `wuji device check` — same arguments, same report,
same exit codes, no deprecation warning. The capability splits into three entries:
`wuji system check` never touches a device, `wuji device check` runs the per-device recipes, and
`wuji device selftest` runs one named item on a single target device (`comm_reliability` or
`joint_signal` for `wuji_hand_2`, `imu` for `wuji_glove`; every selftest item needs the
device to itself, so close other programs using it first; `comm_reliability` requires an exclusive direct network cable
connection, and `joint_signal` moves the fingers and asks for operator confirmation; omitting
`--sn` and `--address` opens a selector in an interactive terminal or exits `2` `missing_argument`
in `--json` / `--jsonl` mode).
Connection and collection failures use standard exit codes: `4` for an unreachable device,
a held session, a timeout, or a disconnection, `2` for an invalid threshold configuration,
and `1` for an unclassified error. The read-only `device check` includes these failures in its
report, separately from real check failures, which return `3`.
When several results coexist, the exit-code priority is `3 > 1 > 2 > 4 > 0`, not numeric order.
Firmware warnings do not raise the exit code.

## Report envelope

A report carries its result in JSON and JSONL through the envelope fields. `verdict` is
snake_case — `pass`, `fail`, `warn`, `skip`, `indeterminate`, or `unsupported` — and `summary`
carries `label`, `message`, and `next_action`. `checks` is always present; it is an empty array
when the item produced no check tree. Human mode shows a verdict label; when an item emits a check
tree it is rendered underneath.

Verdict meanings:

- `pass`: every check passed.
- `fail`: the run completed and at least one check failed, unless the run is `unsupported`.
- `indeterminate`: the run stopped before a safe verdict (failed precondition, execution error,
  Ctrl+C, or a check that could not run).
- `unsupported`: after passing the exclusive connection gate, the connected device, transport, or
  firmware does not support the item. It takes precedence over failed checks: for `imu`, `checks`
  can still list IMUs as `FAIL`.
- `warn` / `skip`: the run finished, but a check raised an informational anomaly, or a check
  didn't apply.

Exit codes: 0 = pass / warn / skip, 1 = indeterminate, an execution error that stopped the run
before a verdict, or device state that could not be restored after the run (this overrides the
verdict), 2 = parameter error (unknown item, missing `--sn`/`--address` in non-interactive
mode) or the device, transport, or firmware cannot run the item (`unsupported`),
3 = at least one check failed and the run is not `unsupported`, 4 = no applicable device was found, the device is unreachable, its
session is held by another program (`session_held`), or the run timed out or lost its connection
(for `comm_reliability`, a connection loss after testing starts counts as a link failure and exits
`3`), 70 = an internal CLI error, 130 = the operator stopped the run (Ctrl+C or selector
cancellation). An `indeterminate` report can exit `1`, `4`, `70`, or `130`, depending on the cause.
If the command says another program uses the device, close that program and retry with the same
serial number.

## Reading the Report

- Status: ✔ pass / ! warn (informational anomaly) / ✘ fail (confirmed fault) / ~ skip (the check didn't apply or couldn't run)
- `Tip:` lines are fix suggestions
- Exit code: 0 = pass (warns and skips allowed). 3 = at least one check failed (`check_failed`). 4 = the device is unreachable or no device was found (`no_device` / `no_response`); the host-environment and discovery checks still produce their report. 1 = the diagnosis could not run to a conclusion. All codes are script-friendly.
- `Studio` (WUJI Studio) is end of life. The Software group omits the Studio node when Studio isn't installed, and reports `! <version> (end-of-life, switch to Wuji CLI)` with a migration tip when it is. That warn does not make the exit code 3.
- Tactile check results are for reference only (capped at warn). Verify via the tactile matrix in wuji viz
- Duplicate device IP and host-subnet checks run only when discovery finds a UDP device. If every device uses USB or Zenoh, both checks show `~ not attempted: no UDP devices`. These skipped checks don't make the exit code 3.
- Every device reports a `Firmware version` node: ✔ up to date, or ! when an update is available or the latest version could not be checked. Devices without a device-specific recipe still report the universal checks. Connection or data-collection failures may show ✘, but are not confirmed check failures: they return `4` for an unreachable device, a timeout, or a disconnection, `2` for an invalid threshold configuration, or `1` for an unclassified error. Real check failures return `3`. Combined results use priority `3 > 1 > 2 > 4 > 0`.

## Examples

```bash
$ wuji device check

 ══════ Environment ══════
~ Software: version info incomplete
├─ ✔ CLI: 2026.8.3 (up to date)
└─ ~ SDK: not installed or version undetectable (skipped)

✔ System: supported
└─ ✔ OS: Ubuntu 26.04 (supported)

! Network interfaces: 2 interfaces, see interface count
├─ ✔ eth0 (192.168.1.50/24, fe80::abcd:.../64)
└─ ! Interface count: 2 interfaces — multiple interfaces may cause routing issues

══════ Generic ══════
✔ Device discovery: 2 device(s) found, no issues
├─ ✔ Devices found: 2 device(s) found
├─ ✔ Duplicate device IP
└─ ✔ Host subnet

══════ wuji_glove: WG1KXXXXXXXXXX01 ══════
├─ ✔ Firmware version: 0.12.0 (up to date)
├─ ✔ EMF disconnect check: all 5 fingers normal
└─ ! tactile dead-pixel check: 0 dead pixels, 0 bad rows, 0 bad cols

══════ wuji_glove: WG1KXXXXXXXXXX02 ══════
├─ ✔ Firmware version: 0.12.0 (up to date)
├─ ✔ EMF disconnect check: all 5 fingers normal
└─ ! tactile dead-pixel check: 0 dead pixels, 2 bad rows, 2 bad cols
   ├─ ! Bad rows: 2 bad row(s)
   └─ ! Bad cols: 2 bad col(s)
   Tip: Tactile check result is for reference only. Verify via the tactile matrix in wuji viz
```

`wuji device check -v` lists every check item. Passing items are hidden by default, so add `-v` to show them all. Device sections only — the Environment / Generic sections shown above are omitted here for brevity (they are printed before the devices in real output):

```bash
$ wuji device check

══════ wuji_glove: WG1KXXXXXXXXXXX ══════
├─ ✔ Firmware version: 0.12.0 (up to date)
├─ ✔ EMF disconnect check: all 5 fingers normal
└─ ! tactile dead-pixel check: 0 dead pixels, 0 bad rows, 1 bad col
   └─ ! Bad cols: 1 bad col(s)
   Tip: Tactile check result is for reference only. Verify via the tactile matrix in wuji viz

$ wuji device check -v

══════ wuji_glove: WG1KXXXXXXXXXXX ══════
├─ ✔ Firmware version: 0.12.0 (up to date)
├─ ✔ EMF disconnect check: all 5 fingers normal
│  ├─ ✔ Thumb
│  ├─ ✔ Index
│  ├─ ✔ Middle
│  ├─ ✔ Ring
│  └─ ✔ Pinky
└─ ! tactile dead-pixel check: 0 dead pixels, 0 bad rows, 1 bad col
   ├─ ✔ Thumb
   ├─ ✔ Index
   ├─ ✔ Middle
   ├─ ✔ Ring
   ├─ ✔ Pinky
   ├─ ✔ Palm
   └─ ! Bad cols: 1 bad col(s)
   Tip: Tactile check result is for reference only. Verify via the tactile matrix in wuji viz
```

Every diagnostic item reports in the same envelope:

|Field|Meaning|
|---|---|
|`item`|Diagnostic item that produced the report: `default` for `wuji device check` (alias `wuji doctor`), `host` for `wuji system check`, and the explicitly selected selftest item name (such as `comm_reliability`) otherwise|
|`device`|Applies-to device, or `all` for items that span devices|
|`sn`|Targeted serial number; omitted when the item spans devices|
|`verdict`|`pass \| fail \| warn \| skip \| indeterminate \| unsupported`, derived from `checks`; active items report `pass` only when every check passed|
|`summary`|`{label, message, next_action}` — the one-line conclusion and what to do next|
|`checks`|Check tree (`id` / `label` / `status` / `summary` / `fix` / `children`, plus optional `error` on failed device parent nodes); always present, an empty array when the item produced no tree|
|`device_changes`|Present only when the run left device state unrestored: `unrestored[]`, each with `param`, `targets`, `reason`, and `expected`; the run then exits `1` regardless of the verdict (an interrupted run still exits `130`)|

For `default`, `checks` holds the host-environment checks first, then one node per device result — the device-discovery node (`Generic`, added whenever a scan ran, even when no device is found) and one node per device titled `wuji_glove: <SN>`. Example:

Connection or collection failures attach a standard `ErrorObject` to the device parent node's
`error`: `code`, `kind`, `reason`, `message`, and `hint`, with optional `docs`. If several
collections fail, this is one representative error: the lowest nonzero exit code wins,
with ties resolved by fixed collection order, not completion order. Successful checks and
all collection-failure nodes remain in the tree. `error.code` describes that execution
failure and can differ from the process exit code, which also accounts for check findings.
Device nodes without execution errors omit `error`. Connection failures retain the
`connect & diagnose` child, whose `fix` comes from a nonempty `error.hint`. The seven
defined envelope fields are unchanged; `sn` and `device_changes` are omitted when they do
not apply.

Address nodes by `id`, not by `label`: `id` is stable and never changes once released, while
`label` is human-facing text that may be reworded. Nodes inside a device result can have no
`id`; address them by their position under the nearest parent that has one.

The example assumes discovery found a UDP device. With only USB or Zenoh devices, the discovery node and both IP checks use `"status": "skip"`, and the summary states that no UDP device was found.

```bash
$ wuji device check --json

{
  "item": "default",
  "device": "all",
  "verdict": "warn",
  "summary": {
    "label": "Needs attention",
    "message": "The checkup completed with warnings.",
    "next_action": "Review the warnings above for details."
  },
  "checks": [
    {
      "id": "env_software",
      "label": "Software",
      "status": "warn",
      "summary": "updates available or unable to verify latest",
      "children": [
        {
          "id": "sw_cli",
          "label": "CLI",
          "status": "warn",
          "summary": "2026.8.3 (unable to check latest version)"
        },
        {
          "id": "sw_sdk",
          "label": "SDK",
          "status": "skip",
          "summary": "not installed or version undetectable (skipped)"
        }
      ]
    },
    {
      "id": "env_system",
      "label": "System",
      "status": "pass",
      "summary": "supported",
      "children": [
        {
          "id": "env_system_os",
          "label": "OS",
          "status": "pass",
          "summary": "Ubuntu 26.04 (supported)"
        }
      ]
    },
    {
      "id": "device_generic",
      "label": "Generic",
      "status": "pass",
      "children": [
        {
          "id": "device_discovery",
          "label": "Device discovery",
          "status": "pass",
          "summary": "1 device(s) found, no issues",
          "children": [
            {
              "label": "Devices found",
              "status": "pass",
              "summary": "1 device(s) found"
            },
            {
              "label": "Duplicate device IP",
              "status": "pass"
            },
            {
              "label": "Host subnet",
              "status": "pass"
            }
          ]
        }
      ]
    },
    {
      "id": "device_wg1kxxxxxxxxxxx",
      "label": "wuji_glove: WG1KXXXXXXXXXXX",
      "status": "pass",
      "children": [
        {
          "id": "emf_disconnect",
          "label": "EMF disconnect check",
          "status": "pass",
          "summary": "all 5 fingers normal",
          "children": [
            {
              "label": "Thumb",
              "status": "pass",
              "summary": "normal"
            },
            {
              "label": "Index",
              "status": "pass",
              "summary": "normal"
            },
            {
              "label": "Middle",
              "status": "pass",
              "summary": "normal"
            },
            {
              "label": "Ring",
              "status": "pass",
              "summary": "normal"
            },
            {
              "label": "Pinky",
              "status": "pass",
              "summary": "normal"
            }
          ]
        }
      ]
    }
  ]
}
```

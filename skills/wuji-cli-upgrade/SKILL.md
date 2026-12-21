---
name: wuji-cli-upgrade
description: "Use wuji firmware to check device firmware, preview an update (--dry-run), install a catalog version, roll back to the device's backup partition, or inspect local update history. The version list and --to selection remain available but are deprecated. Use for upgrades, downgrades, rollback, and recovery after a failed firmware change."
compatibility: Requires WUJI CLI installed with the wuji executable available on PATH. Run `wuji update --skills` first so these skills match the installed CLI version.
metadata:
  author: wuji-technology
  version: "2026.12.21"
  requires:
    bins:
      - wuji
  cliHelp: "wuji firmware --help"
---

Use `wuji firmware` to manage firmware on WUJI Hand 2 and WUJI Glove.

## Check and Update

```bash
wuji firmware check
wuji firmware check --sn <SN>
wuji firmware check --type wuji_glove
wuji firmware update --sn <SN> --dry-run
wuji firmware update --all --dry-run
wuji firmware update --sn <SN>
wuji firmware update --sn <SN> --force --yes
wuji firmware update --type wuji_hand_2
wuji firmware update --type wuji_glove
wuji firmware update --all
wuji firmware history
wuji firmware history --sn <SN> --limit 10
```

1. Confirm the target SN. Keep the device powered and connected. Support the hand before its joints lose torque.
2. Run `wuji firmware check --sn <SN>` to inspect the running firmware and update status. You can also select by address, filter by type or handedness, or omit the selector when exactly one supported device is connected.
3. Run `wuji firmware update --sn <SN>`. The version list (`wuji firmware list`) and specific-version selection (`wuji firmware update --to <VERSION>`) remain available for now, including downgrades, but are deprecated; using either prints a removal warning to stderr. An invalid version format returns `2 / invalid_value`.
4. Read the result. If the update fails or the outcome is unknown, check the running firmware and follow the reported hint to decide whether to retry.

`check` without a selector reads all reachable supported devices. `update` selects one device through `--sn`, `--address <IP:PORT>`, or `--handedness left|right`. `--address` also accepts `udp://<IP:PORT>` from `wuji device list`.

The command downloads and validates firmware before confirmation. Firmware source requests use a fixed 5-second timeout. Firmware interaction has a separate limit.

`-f` or `--force` submits the package even when versions match. If you omit `--to` and the device is newer than the latest catalog version, `--force` downgrades it to that version. The device can still skip parts that already match the firmware package. The usual validation and safety checks apply.

Use `--dry-run` with `firmware update` to download and validate the firmware package and run all device preflight checks without prompting for confirmation, flashing the device, or recording a history entry. `--dry-run` doesn't require `--yes` in non-terminal or JSON output modes. Devices that pass preflight report `would update` (`"would_update"` in JSON and JSONL, with `"dry_run": true` and `"firmware_after": null`) or `unchanged` and return `0`.

Use `firmware update --all` for all applicable devices or `firmware update --type <TYPE>` for every device of that type. These options are mutually exclusive. The CLI shows the devices that need an update, asks for confirmation once, and processes them in SN order. With the deprecated `--to` option, devices whose catalog lacks the version are skipped. A failed device is reported and the remaining devices continue.

## Confirmation and Completion

With terminal stdin and stderr, Human output prompts before changes. Pass `-y` or `--yes` in scripts and with `--json` or `--jsonl`. Without it, machine output and non-terminal input return `2 / missing_yes` before connecting to a device, unless `--dry-run` is set. Redirecting stdout alone doesn't disable Human confirmation. The read-only commands `firmware check`, `firmware list`, and `firmware history` reject `--yes`.

`firmware update` (including `--dry-run`) and `firmware rollback` check during preflight that the local firmware history directory (`~/.wuji/cli/firmware/`) is writable, and return `3 / not_writable` before modifying the device if it isn't. After confirmation, the CLI records each real update or rollback locally for `wuji firmware history` and `wuji firmware check`. When `history.jsonl` reaches 2 MiB, the next run rotates it to `history.1.jsonl`, normally retaining two generations (~4 MiB) and aging out older records from `firmware history` and `firmware check`. If rotation fails (for example, when another process holds the backup file open), the CLI prints a warning and keeps appending to `history.jsonl` so the ~4 MiB cap isn't a hard limit.

When all required components already match and `--force` isn't set, the command returns `unchanged` without confirmation or transmission.

Before transfer, WUJI Hand 2 must either report all 20 joints disabled or successfully complete the disable command. A failed or unconfirmed disable command, or a joint still reported as enabled, stops the update. An `ok` result confirms the target version on the controller, all 20 joints, and any tactile components the package updates. Missing version evidence produces `unknown`.

The report indicates whether the CLI confirmed that the joints remain disabled. Failure or timeout in this check doesn't change the firmware result. The command doesn't re-enable joints. WUJI Glove requires its controller version to match the target.

Ctrl+C interrupts the update. If a transfer is in progress, the CLI lets it finish before exiting. After safety cleanup, the command returns `130` and reports the firmware result and any confirmed joint state.

## Roll Back to Backup Firmware

Run `wuji firmware rollback --sn <SN>` to switch one device to the firmware in its backup partition. You can run it without internet access.

Rollback supports WUJI Hand 2 with no active tactile modules. If no matching bootable backup is available across all parts, rollback returns `3 / backup_unavailable` and summarizes parts that share the controller's backup version by count while naming only differing joints. For WUJI Glove or a hand with active tactile modules, the deprecated `wuji firmware update --sn <SN> --to <VERSION>` still installs a specific catalog version and prints a removal warning to stderr.

Keep the device powered and connected. Support WUJI Hand 2 before confirming because its joints lose torque. Review the current and backup versions in the prompt. Pass `--yes` for scripts or JSON output. Rollback uses a fixed 5-second connection timeout. It rejects `--timeout`. After firmware switching starts, Ctrl+C lets rollback finish switching, rebooting, and checking the result before it exits with `130`.

If rollback reports an unknown outcome, power-cycle the device and run `wuji firmware check --sn <SN>` before retrying. A second rollback after a successful switch restores the firmware that was running before the first switch.

## Local Update History

```bash
wuji firmware history
wuji firmware history --sn <SN>
wuji firmware history --limit 20
wuji firmware history --sn <SN> --json
```

`firmware history` is an offline read-only command that lists recent `firmware update` and `firmware rollback` runs recorded on this host, newest first (default `--limit 20`). It accepts at most one `--sn <SN>` filter and rejects `--timeout`, `--address`, `--type`, `--handedness`, `--yes`, and duplicate `--sn` flags. An invalid `--limit` (not a positive integer) or an unaccepted option returns `2`.

When there are no matching records, Human output prints `no firmware updates on this host` (or `no firmware updates for <SN> on this host` with `--sn`) and returns `0`. Otherwise, the table shows `Started`, `SN`, `Versions` (with `(rollback)` for rollbacks), `Result` (`ok`, `failed`, `unknown`, `incomplete`, or `in progress`), and `Duration` (whole seconds, or `-` for `incomplete` and `in progress`). A corrupted record is shown as `incomplete` without blocking the remaining records. When any displayed record isn't `ok`, the table adds a `Detail` column on the right: `<stage>: <cause>` for `failed` and `unknown` (folding more than three failed joints to the first two plus `and <N> more`, and prefixing `now on <version>; ` when a multi-step transition fails after an intermediate step), `the record ends during <stage>` for `incomplete`, or the active `<stage>` for `in progress`.

In `--json` and `--jsonl` modes, `firmware history` outputs an array (`[]` when empty) of objects containing `sn`, `action`, `started_at`, `ended_at`, `version_before`, `version_target`, `version_after`, `result`, `duration_s` (`null` when unfinished), and optional `failed_stage` and `cause`. If the history directory or file isn't readable, the command returns `3 / not_readable`.

## Results

In Human mode, query results, successful single-device updates and rollbacks, and batch reports go to stdout. For a failed, interrupted, or unconfirmed single-device update or rollback, the CLI sends any available device result and its diagnostic to stderr. The result includes the SN, status, before and after versions, and elapsed time when known. Progress, confirmation, warnings, and hints also go to stderr. `check`, `list`, and `update` return an object with `devices` in `--json` mode. With `--jsonl`, a batch update writes one row per device and a final summary. Other results use one line. With `--yes` and machine output, pre-update safety warnings are JSON lines on stderr.

Update entries include the version before the update, the requested version, and the actual version when confirmed. The terminal reports elapsed time in whole seconds. JSON and JSONL use `duration_s`, with `null` when unavailable. With `--force`, the report lists parts confirmed as written or skipped for the requested version. JSON and JSONL use `force_results` for this summary when available. Errors use the `code`, `kind`, `reason`, `message`, and `hint` fields. Early failures return `{"error": ...}`. Execution failures keep the device result and embed its error. When present, `error.stage` is one of `prepare`, `transfer`, `reconnect`, or `verify`. Device errors can include the device error code and name. When a failed `firmware update` has no more specific recovery command, `hint` defaults to `wuji device check --sn <SN>`. CLI exit codes and device error codes are separate.

For a single-device update, JSON and JSONL use `detail` for the text in the terminal's Detail column. The value is `null` when there is no Detail column.

Update and rollback results report `joints_disabled`. The value is `true` when the CLI confirms all 20 WUJI Hand 2 joints remain disabled, `false` when it confirms at least one joint is still enabled, and `null` when the state is unknown or doesn't apply.

The batch update summary includes `total` and `failed` counts. An interrupted batch returns `130` with `status: "interrupted"` and keeps the device results already collected. Declining confirmation reports `status: "cancelled"` when no device failed.

| Exit | Meaning |
| --- | --- |
| `0` | Success, no update needed, or declined confirmation. |
| `1` | A device in the batch failed, the update is incomplete, or the outcome is unknown. |
| `2` | Invalid arguments, an invalid or incompatible firmware package, or a missing device resource detected before transfer. |
| `3` | Failed precondition, or verified failure with all firmware still at the original versions. |
| `4` | Device or source unavailable, download checksum mismatch, or timeout before transfer. |
| `70` | Internal CLI error. |
| `130` | Interruption after required cleanup. For Ctrl+C during firmware transfer or switching, the report retains the actual result. |

`firmware check` reports the running firmware version, the latest compatible version, and the update status. For WUJI Hand 2, the report groups parts by confirmed running version when versions differ. A device can be marked `unavailable` if the CLI can't verify its running firmware versions.

`firmware check` can return `4` while listing other reachable devices. Its machine-readable device rows use `device_type`, `current_version`, and `latest_version`. The `error` field is `null` on success. States include `busy`, `unreachable`, `no_firmware`, `unavailable`, `last_update_failed`, `ahead`, `update_available`, and `up_to_date`. When the latest local record for a reachable device is an unsuccessful update (`failed`, `unknown`, or `incomplete`) and the device hasn't reached or passed that target version, `firmware check` reports `last_update_failed` (`last update failed` in Human output), counts the device toward available updates with a `wuji firmware update` next-step hint, prints a warning on stderr with the target version, result, failed stage, and cause (plus `hint: wuji device check --sn <SN>` when joints were offline), and includes `last_update_target`, `last_update_result`, and optional `last_failed_stage` and `last_failure_cause` in JSON. If the CLI runs out of time before it can try to connect to a device, it reports `not_checked` for that device with a timeout message.

`firmware list` reports compatible firmware versions. JSON and JSONL catalog entries include `device_type` for the device type, `released` for the release date, and `notes` for the release note summary. `file_size` is in bytes. The Boolean fields `latest` and `current` mark the latest compatible version and the device's running version, respectively.

If an update reports an unknown outcome, keep the device powered. Run `wuji firmware check --sn <SN>` to read its current firmware version, then follow the reported hint to decide whether to retry. Use `wuji device check --sn <SN>` for device diagnostics.

## Compatibility Commands

| Existing form | Behavior |
| --- | --- |
| `upgrade --check` | Uses `firmware check`. A supplied `--type` retains its filter. |
| `upgrade --list` or `-l` | Uses `firmware list` with the same device selectors. Use only options accepted by `firmware list`. |
| Single-device `upgrade`, with `--to`, `--force`, or `--yes` | Uses the same checks, execution, results, and exit codes as `firmware update`, with a migration warning. |
| `upgrade` without arguments | Shows firmware help and returns `2`. |
| `upgrade rollback --sn <SN>` | Runs `firmware rollback --sn <SN>` and prints the replacement command on stderr. |
| `upgrade --all` or `upgrade --type <TYPE>` | Forwards the selected scope to `firmware update` and uses its confirmation and report. |

Pass `--yes` with `wuji firmware update` or `wuji firmware rollback` when stdin or stderr is not a terminal. Piping `y` into stdin cannot supply confirmation.

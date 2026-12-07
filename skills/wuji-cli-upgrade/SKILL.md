---
name: wuji-cli-upgrade
description: "Use wuji firmware to check device firmware, list compatible versions, install a catalog version, or roll back to the device's backup partition. Use for upgrades, downgrades, rollback, and recovery after a failed firmware change."
compatibility: Requires Wuji CLI installed with the wuji executable available on PATH. Run `wuji update --skills` first so these skills match the installed CLI version.
metadata:
  author: wuji-technology
  version: "2026.12.7"
  requires:
    bins:
      - wuji
  cliHelp: "wuji firmware --help"
---

Use `wuji firmware` to manage firmware on Wuji Hand 2 and Wuji Glove.

## Check and Update

```bash
wuji firmware check
wuji firmware check --sn <SN>
wuji firmware check --type wuji_glove
wuji firmware list --sn <SN>
wuji firmware list --type wuji_glove
wuji firmware update --sn <SN>
wuji firmware update --sn <SN> --to <VERSION> --yes
wuji firmware update --sn <SN> --force --yes
wuji firmware update --type wuji_hand_2
wuji firmware update --type wuji_glove --to <VERSION>
wuji firmware update --all
```

1. Confirm the target SN. Keep the device powered and connected. Support the hand before its joints lose torque.
2. Run `wuji firmware check --sn <SN>` to inspect the running firmware and update status. Use `wuji firmware list --sn <SN>` for the hardware revision and compatible firmware catalog. You can also select by address, filter by type or handedness, or omit the selector when exactly one supported device is connected.
3. Run `wuji firmware update --sn <SN>`. Use `--to` for a specific available version, including a downgrade. An invalid version format returns `2 / invalid_value`.
4. Read the result. If the update fails or the outcome is unknown, check the running firmware and follow the reported hint to decide whether to retry.

`check` without a selector reads all reachable supported devices. `update` selects one device through `--sn`, `--address <IP:PORT>`, or `--handedness left|right`. `--address` also accepts `udp://<IP:PORT>` from `wuji device list`.

The command downloads and validates firmware before confirmation. Firmware source requests use a fixed 5-second timeout. Firmware interaction has a separate limit.

`-f` or `--force` submits the package even when versions match. If you omit `--to` and the device is newer than the latest catalog version, `--force` downgrades it to that version. The device can still skip parts that already match the firmware package. The usual validation and safety checks apply. Use `--to` to select a specific version.

Use `firmware update --all` for all applicable devices or `firmware update --type <TYPE>` for every device of that type. These options are mutually exclusive. The CLI shows the devices that need an update, asks for confirmation once, and processes them in SN order. With `--to`, devices whose catalog lacks the version are skipped. A failed device is reported and the remaining devices continue.

## Confirmation and Completion

With terminal stdin and stderr, Human output prompts before changes. Pass `-y` or `--yes` in scripts and with `--json` or `--jsonl`. Without it, machine output and non-terminal input return `2 / missing_yes` before connecting to a device. Redirecting stdout alone doesn't disable Human confirmation. The read-only commands `firmware check` and `firmware list` reject `--yes`.

When all required components already match and `--force` isn't set, the command returns `unchanged` without confirmation or transmission.

Before transfer, Wuji Hand 2 must either report all 20 joints disabled or successfully complete the disable command. A failed or unconfirmed disable command, or a joint still reported as enabled, stops the update. An `ok` result confirms the target version on the controller, all 20 joints, and any tactile components the package updates. Missing version evidence produces `unknown`.

The report indicates whether the CLI confirmed that the joints remain disabled. Failure or timeout in this check doesn't change the firmware result. The command doesn't re-enable joints. Wuji Glove requires its controller version to match the target.

Ctrl+C interrupts the update. If a transfer is in progress, the CLI lets it finish before exiting. After safety cleanup, the command returns `130` and reports the firmware result and any confirmed joint state.

## Roll Back to Backup Firmware

Run `wuji firmware rollback --sn <SN>` to switch one device to the firmware in its backup partition. You can run it without internet access.

Rollback supports Wuji Hand 2 with no active tactile modules. If no matching bootable backup is available, rollback returns `3 / backup_unavailable`. For Wuji Glove or a hand with active tactile modules, use `wuji firmware update --sn <SN> --to <VERSION>` to install a catalog version.

Keep the device powered and connected. Support Wuji Hand 2 before confirming because its joints lose torque. Review the current and backup versions in the prompt. Pass `--yes` for scripts or JSON output. Rollback uses a fixed 5-second connection timeout. It rejects `--timeout`. After firmware switching starts, Ctrl+C lets rollback finish switching, rebooting, and checking the result before it exits with `130`.

If rollback reports an unknown outcome, power-cycle the device and run `wuji firmware check --sn <SN>` before retrying. A second rollback after a successful switch restores the firmware that was running before the first switch.

## Results

In Human mode, query results, successful single-device updates and rollbacks, and batch reports go to stdout. For a failed, interrupted, or unconfirmed single-device update or rollback, the CLI sends any available device result and its diagnostic to stderr. The result includes the SN, status, before and after versions, and elapsed time when known. Progress, confirmation, warnings, and hints also go to stderr. `check`, `list`, and `update` return an object with `devices` in `--json` mode. With `--jsonl`, a batch update writes one row per device and a final summary. Other results use one line. With `--yes` and machine output, pre-update safety warnings are JSON lines on stderr.

Update entries include the version before the update, the requested version, and the actual version when confirmed. The terminal reports elapsed time in whole seconds. JSON and JSONL use `duration_s`, with `null` when unavailable. With `--force`, the report lists parts confirmed as written or skipped for the requested version. JSON and JSONL use `force_results` for this summary when available. Errors use the `code`, `kind`, `reason`, `message`, and `hint` fields. Early failures return `{"error": ...}`. Execution failures keep the device result and embed its error. When present, `error.stage` is one of `prepare`, `transfer`, `reconnect`, or `verify`. Device errors can include the device error code and name. CLI exit codes and device error codes are separate.

For a single-device update, JSON and JSONL use `detail` for the text in the terminal's Detail column. The value is `null` when there is no Detail column.

Update and rollback results report `joints_disabled`. The value is `true` when the CLI confirms all 20 Wuji Hand 2 joints remain disabled, `false` when it confirms at least one joint is still enabled, and `null` when the state is unknown or doesn't apply.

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

`firmware check` reports the running firmware version, the latest compatible version, and the update status. For Wuji Hand 2, the report groups parts by confirmed running version when versions differ. A device can be marked `unavailable` if the CLI can't verify its running firmware versions.

`firmware check` can return `4` while listing other reachable devices. Its machine-readable device rows use `device_type`, `current_version`, and `latest_version`. The `error` field is `null` on success. States include `busy`, `unreachable`, `no_firmware`, `ahead`, `update_available`, and `up_to_date`. If the CLI runs out of time before it can try to connect to a device, it reports `not_checked` for that device with a timeout message.

`firmware list` reports compatible firmware versions. JSON and JSONL catalog entries include `device_type` for the device type, `released` for the release date, and `notes` for the release note summary. `file_size` is in bytes. The Boolean fields `latest` and `current` mark the latest compatible version and the device's running version, respectively.

If an update reports an unknown outcome, keep the device powered. Run `wuji firmware check --sn <SN>` to read its current firmware version, then follow the reported hint to decide whether to retry. Use `wuji device check --sn <SN>` for device diagnostics.

## Compatibility Commands

| Existing form | Behavior |
| --- | --- |
| `upgrade --check` | Uses `firmware check`. A supplied `--type` retains its filter. |
| `upgrade --list` or `-l` | Uses `firmware list` with the same device selectors. The compatibility entry ignores `-f` or `--force` on this read-only operation. |
| Single-device `upgrade`, with `--to`, `--force`, or `--yes` | Uses the same checks, execution, results, and exit codes as `firmware update`, with a migration warning. |
| `upgrade` without arguments | Shows firmware help and returns `2`. |
| `upgrade rollback --sn <SN>` | Runs `firmware rollback --sn <SN>` and prints the replacement command on stderr. |
| `upgrade --all` or `upgrade --type <TYPE>` | Forwards the selected scope to `firmware update` and uses its confirmation and report. |

If stdin or stderr is not a terminal, pass `--yes` when using `wuji upgrade` to install or roll back firmware. Piping `y` into stdin cannot supply confirmation.

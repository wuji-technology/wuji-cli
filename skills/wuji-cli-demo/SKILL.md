---
name: wuji-cli-demo
description: "List and run built-in WUJI Hand 2 demos (`opposition` thumb-to-finger replay and `teleop` single-hand or dual-hand glove teleoperation) using `wuji demo`. Use when a user wants to demonstrate Hand 2 motion offline, replay the opposition sequence, or teleoperate one or two Hand 2 devices with WUJI Gloves."
compatibility: Requires WUJI CLI installed with the wuji executable available on PATH. Run `wuji update --skills` first so these skills match the installed CLI version.
metadata:
  author: wuji-technology
  version: "2026.12.21"
  requires:
    bins:
      - wuji
  cliHelp: "wuji demo --help"
---

# WUJI CLI Demo

## Subcommands

### List Built-In Demos

```bash
wuji demo list
wuji demo list --json
```

Lists the built-in demos (`opposition` and `teleop`) offline and prints the link to the `wuji-sdk` Python examples repository. Passing device target flags or `--timeout` returns exit code `2` (`option_not_accepted`).

Example output:

```text
$ wuji demo list
┌────────────┬──────────────────────────┬──────────────────────────────────────────────────────────────────────────────┐
│ Name       ┆ Devices                  ┆ Description                                                                  │
╞════════════╪══════════════════════════╪══════════════════════════════════════════════════════════════════════════════╡
│ opposition ┆ wuji_hand_2              ┆ Replay the built-in thumb-to-finger opposition motion   ※ moves the device   │
├╌╌╌╌╌╌╌╌╌╌╌╌┼╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┼╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┤
│ teleop     ┆ wuji_glove + wuji_hand_2 ┆ Teleoperate WUJI Hand 2 in real time with WUJI Glove (1 or 2 pairs)   ※      │
│            ┆                          ┆ moves the device                                                             │
└────────────┴──────────────────────────┴──────────────────────────────────────────────────────────────────────────────┘

For more examples, see the wuji-sdk Python examples:
https://github.com/wuji-technology/wuji-sdk/tree/main/examples/python
hint: wuji demo run
```

### Run a Built-In Demo

```bash
# Interactive Human terminal: pick a demo from the menu
wuji demo run

# Replay the built-in thumb-to-finger opposition motion on WUJI Hand 2
wuji demo run opposition
wuji demo run opposition --sn <HAND2_SN>

# Teleoperate 1 or 2 WUJI Hand 2 devices using WUJI Glove(s)
wuji demo run teleop
wuji demo run teleop --handedness right
wuji demo run teleop --sn <GLOVE_SN> --sn <HAND2_SN>
```

Target options by demo:

- `NAME` can be omitted only in an interactive Human terminal. Specify `opposition` or `teleop` in non-interactive runs or with `--json` / `--jsonl`.
- `opposition` targets one WUJI Hand 2 (`--sn` once, `--handedness`, or `--address`). `--type` and `--timeout` are not accepted.
- `teleop` pairs one or two WUJI Glove and WUJI Hand 2 sets (`--sn` two or four times, `--handedness`, or automatic scan) and runs until Ctrl+C. `--address`, `--type`, and `--timeout` are not accepted.

## Safety Gate (`--yes`) and Agent Workflow

Both `opposition` and `teleop` enable WUJI Hand 2 motors and move the fingers:

- In an interactive Human terminal, the CLI displays target devices and safety preconditions, notes when `teleop` will switch the active SDK user globally, and asks for confirmation with `No` selected by default:

  ```text
  ◆  Start 'opposition' demo? Motors will enable and move the hand.
  │  ○ Yes / ● No
  └
  ```

- In non-interactive mode or with `--json` / `--jsonl`, `--yes` (`-y`) is required before scanning or connecting. Without `--yes`, the command exits with code `2` (`missing_yes`) and prints the safety preconditions.
- **Recommended AI agent workflow**:
  1. Run `wuji device list --json` to identify online device serial numbers (and `wuji demo list --json` if checking available demos).
  2. For `teleop`, check `wuji user list --json` to verify that the active user has hand model calibration for the paired glove side(s). If calibration is missing, switch to a calibrated user (`wuji-cli-user`) or guide hand model calibration (`wuji-cli-calib`).
  3. **STOP and confirm each safety precondition with the user** (mount security, clear finger workspace, and readiness to press Ctrl+C or cut power) before passing `-y` / `--yes`.
  4. Only after explicit user confirmation, run `wuji demo run opposition --sn <HAND2_SN> --yes --json` or `wuji demo run teleop --sn <GLOVE_SN> --sn <HAND2_SN> --yes --json`.
  5. Check `fully_disabled` in the JSON output. Treat only `true` as confirmed motor disable, and still check `cleanup_error`. If `fully_disabled` is `false`, immediately instruct the user to cut power and inspect every affected hand. If it is `null`, the command exited before configuring motion and left the disable state unverified, so stop further motion commands, inspect `error`, and check the hand before continuing.

Once the hardware precheck begins, Ctrl+C requests motor disable on every confirmed target hand, including hands that were already enabled when connected. After confirming the stop, the CLI tries to restore each hand’s original control mode and position filter cutoff. Check `cleanup_error` even when `fully_disabled` is `true`.

## Pairing, Mirroring, and User Calibration (`teleop`)

- **Interactive terminal without target flags** — When both sides have a glove and a Hand 2, press Enter for **Dual hand** or choose **Single hand**. Dual hand pairs devices on the same side and prompts only when a group has multiple candidates. If only one pair is possible, the CLI skips the mode menu. In single-hand mode, select a glove and a Hand 2. The CLI selects unique candidates automatically, lists same-side matches first and marks opposite-side choices with `[mirrored]`.
- **Non-interactive runs, `--json` and `--jsonl` without target flags** — The CLI automatically pairs both sides when possible, then prefers one same-side pair over one mirrored pair. If a required group has multiple candidates, specify the devices with `--sn`.
- **Explicit `--sn`**: accepts two serial numbers for one pair or four for two same-side pairs. Each serial number must identify the device as left- or right-handed. For one pair, the CLI mirrors the motion when the two devices are on opposite sides. For two pairs, provide one left pair and one right pair.
- **Handedness filter (`--handedness`)**: selects a single same-side pair only.
- **Calibration**: in an interactive Human terminal, `teleop` prompts to select a local user profile (users calibrated for the paired glove side(s), or the `Default` built-in hand model) with the active calibrated user pre-selected. Selecting a different user switches the active SDK user globally after confirmation. In non-interactive or `--json` / `--jsonl` mode, `teleop` uses the active user directly and exits with code `3` (`calibration_missing`) when hand model calibration for the paired glove side(s) is missing.

Press Ctrl+C to stop teleoperation. The CLI verifies that all hands are disabled and reports `stopped` (exit code `130`) after a successful stop.

Before enabling motion, `teleop` waits for a valid `hand_skeleton` frame from every paired glove, and after enabling it requires a fresh post-enable frame before sending motion commands. If a glove stops supplying valid skeletons for 5 seconds, `teleop` stops all paired hands.

## Structured Output (`--json` / `--jsonl`)

Both formats serialize the same summary object to `stdout`:

- **`demo list`**: `demos` (`name`, `devices`, `moves_device`, `description`), `sdk_examples_url`.
- **`opposition`**: `demo`, `status`, `device` (`sn`, `device_type`, `handedness`), `duration_s`, `fully_disabled`, optional `cleanup_error`, `warnings`, `error`, and `execution_error`. If playback fails and the CLI also fails to confirm the stop or restore the original parameters, `error` describes the cleanup failure and `execution_error` preserves the playback error.
- **`teleop`**: `demo`, `status` (`stopped|failed`), `user`, `duration_s`, `pairs` (`glove_sn`, `glove_handedness`, `hand_sn`, `hand_handedness`, `mirrored`, `fully_disabled`, optional `cleanup_error`, optional `error`), `fully_disabled`, optional `cleanup_error`, optional `warnings`, and optional `error`.

Example `opposition` completion summary (`--json`):

```json
{
  "demo": "opposition",
  "status": "completed",
  "device": {
    "sn": "WH2KA00000000001",
    "device_type": "wuji_hand_2",
    "handedness": "right"
  },
  "duration_s": 13.3,
  "fully_disabled": true
}
```

If a `teleop` connection fails, the summary includes the selected user and target pairs. Their `fully_disabled` fields are `null` because motion setup has yet to begin.

If you interrupt `opposition` immediately after connection, the summary includes the device serial number. If the CLI has yet to verify the hand, both `device.handedness` and `fully_disabled` are `null`. Once it verifies the hand, it requests and checks disable on interruption.

For both demos, `fully_disabled` is `true` when the CLI confirms all joints are disabled. The value is `false` when a stop fails verification. In this case, the CLI prints an alert to `stderr` with the serial numbers of the affected hands before releasing the device connections. The value is `null` when the demo exits before configuring motion on a hand and leaves its disable state unchecked.

## Exit Codes

During motion, if WUJI Hand 2 joint diagnostics stop advancing for 1 second, the CLI stops and records `no_data` as the execution error. A stop that fails verification takes precedence and returns exit code `1`.

On Linux and macOS, sending `SIGTERM` or `SIGHUP` during a demo requests the same stop and parameter restoration as Ctrl+C. If the output stream is still open, wait for the summary (`interrupted` for opposition, `stopped` for teleop). After a confirmed stop, the CLI exits by the original signal. A demo launched with `nohup` continues to ignore `SIGHUP`.

If the CLI confirms that all joints are disabled after an interrupt, a failure to restore the original parameters preserves the interrupt status. Check `cleanup_error` and, for `teleop`, each pair’s `cleanup_error`. If restoration fails after normal completion or an execution error, the CLI returns `1` with `restore_incomplete`.

The opposition replay sends frames in order. After a delay, it resumes without sending a burst of frames to catch up, so playback may take longer.

| Code | Meaning | Typical action |
|---|---|---|
| `0` | Opposition playback completed, or the user cancelled at the confirmation prompt or menu | — |
| `1` | Execution error, unconfirmed disable, or incomplete parameter restoration outside a user interrupt | If `fully_disabled` is `false`, cut power immediately. Otherwise, check `error` and `cleanup_error` |
| `2` | Invalid arguments, unknown demo, missing `--yes`, unsupported option, or ambiguous devices | Run `wuji demo list` or specify `--sn` |
| `3` | Missing hand model calibration (non-interactive `teleop`), offline joint, or blocking hardware fault | Run `wuji calib hand-model` or `wuji device check --sn <SN>` |
| `4` | No matching device/pair, device busy (`session_held`), connection timeout, disconnect, a timeout waiting for the hand to be ready (`wait_expired`), stale Hand 2 joint diagnostics, or a stalled glove `hand_skeleton` stream | Run `wuji device list` or close conflicting apps |
| `129` | SIGHUP on Linux or macOS (Python `subprocess` reports `-1`) | Check `fully_disabled` and `cleanup_error` |
| `130` | Interrupted by Ctrl+C or Esc | Check `fully_disabled` and `cleanup_error` when a summary is available |
| `143` | SIGTERM on Linux or macOS (Python `subprocess` reports `-15`) | Check `fully_disabled` and `cleanup_error` |

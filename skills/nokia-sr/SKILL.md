---
name: nokia-sr
description: "Nokia network operating systems (NOS): SR OS (SROS, TiMOS, MD-CLI, classic CLI, pySROS; 7750 SR, 7250 IXR, 7950 XRS) and SR Linux (SRL, sr_cli; 7220 IXR, 7250 IXR, 7730 SXR). Use for any task on them, even a task you think you know: answer a config or show question, write or review config, NETCONF or gNMI payloads and templates, read state, find the software release, fetch the YANG models, tell the two apart. Also the srpls language server."
---

# Nokia SR (SR OS & SR Linux) router skill

Work through the steps in order, and load only the reference you need.

## Step 1: Which NOS is it?

If you don't already know, identify SR OS vs SR Linux first - it decides every later step (models, CLI, syntax). See `references/global/detecting-nos.md`.

**When the signals are missing or conflict, ask the user which NOS it is, and wait for the answer** - the wrong NOS sends you to the wrong models, CLI, and syntax.

## Step 2: Get the release, then the YANG models

**Answer every config / "how do I X" question (e.g. "how do I configure X on SR OS?"), and write every filter or template, from the YANG models of the device's release.** First ask the user for the software version (or confirm it from the device/config), then verify the exact paths, keywords, and syntax against the YANG models for *that* version before giving an answer. Paths are case-sensitive and change between releases, so only the pinned models give a reliable answer.

The check is done when every path, keyword and enum value in your answer is found in the pinned models: the path in `paths.csv` (or the `.yang` files), the enum value in the `.yang` file. End the answer with one line that names the release and what you checked, for example `Checked against SR OS 25.10.R4 YANG: /configure/system/management-interface/configuration-mode`. Name in that line any part that the models do not hold, such as a `show` command, so the user knows it is not checked.

If the user does not know the version, show them how to read it (references below) and wait. Use `latest` only when the user agrees to it, and state in the answer which release you checked.

How to read the version:

- SR OS version - `references/sros/version-detection.md`
- SR Linux version - `references/srlinux/version-detection.md`

Then fetch the matching models on demand with `scripts/ensure-yang.sh`. In every command of this skill and its references, replace `<skill-dir>` with the absolute path of the directory that holds this `SKILL.md`. First arg is the NOS, second is the version:

```bash
"<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4
"<skill-dir>/scripts/ensure-yang.sh" srlinux 25.10.3
"<skill-dir>/scripts/ensure-yang.sh" sros latest   # newest release
```

SR OS needs an explicit revision (`25.10.R4`, not bare `25.10`); SR Linux needs the three-part version (`25.10.3`); `latest` resolves the newest release from GitHub. It prints the local YANG release directory (downloading from Nokia's GitHub only if not already cached). When `pyang` is installed, that directory also holds `paths.csv`, one line per leaf with its full path: grep it to find a path. How it works and how to search the models: `references/global/yang-models.md`.

## Where to look

### Global (both NOSes)

| You need to... | Read |
|----------------|------|
| Tell SR OS and SR Linux apart (file, config, live device) | `references/global/detecting-nos.md` |
| Obtain / search YANG models for a release | `references/global/yang-models.md` |
| Render a YANG path tree or validate device data offline (pyang / yanglint) | `references/global/yang-tooling.md` |
| Set up the srpls language server / VS Code extension | `references/global/language-server.md` |

### SR OS (SROS)

| You need to... | Read |
|----------------|------|
| Get the SR OS release from a device or config file | `references/sros/version-detection.md` |
| Understand `info` vs `info flat` vs `info full-context` vs `info json` output | `references/sros/config-format.md` |
| Push/diff config over NETCONF or navigate MD-CLI | `references/sros/operate.md` |
| Read state (`/state ...`) or find a `show` command keyword in MD-CLI | `references/sros/operate.md` |

### SR Linux (SRL)

| You need to... | Read |
|----------------|------|
| Get the SR Linux release from a device or config file | `references/srlinux/version-detection.md` |
| Understand SR Linux config (braced vs `set` flat, platform) | `references/srlinux/config-format.md` |
| Operate over gNMI / JSON-RPC / CLI | `references/srlinux/operate.md` |

## Before you act

- Before a commit: "Compare before you commit" in `references/sros/operate.md` or `references/srlinux/operate.md`.
- Before an SR OS NETCONF edit: "Configuration mode" and "NETCONF quirks" in `references/sros/operate.md`.
- Before you give config as commands to paste: "Full context" in `references/sros/config-format.md`, or "Flat" in `references/srlinux/config-format.md`.

# Detecting the NOS: SR OS vs SR Linux

Nokia ships two unrelated network operating systems. Identify which one you are dealing with before fetching models, parsing config, or driving the device - they share almost no CLI commands, model names, or config syntax.

| | SR OS (SROS) | SR Linux (SRL) |
|---|---|---|
| Platforms | 7750 SR, 7250 IXR, 7950 XRS | 7220 IXR, 7250 IXR, 7730 SXR |
| Base | TiMOS (proprietary) | Linux |
| YANG root modules | `nokia-conf`, `nokia-state` | `srl_nokia-*` |
| Config namespace | `urn:nokia.com:sros:ns:yang:sr:conf` | `urn:nokia.com:srlinux:*` |
| YANG repo | `nokia/7x50_YangModels` | `nokia/srlinux-yang-models` |
| Default CLI | MD-CLI or classic CLI | `sr_cli` |
| Native APIs | NETCONF, gRPC/gNMI, classic CLI | gNMI, JSON-RPC, NETCONF, CLI |

> Some 7250 IXR variants ship with either NOS, so don't decide on platform family alone - confirm with one of the stronger signals below (banner, model names, version shape).

## What srpls reads

The Nokia `srpls` language server / `vscode-sr` extension (see `references/global/language-server.md`) takes the NOS from the file suffix only; it reads the content only for the version. A file with the wrong suffix gets the wrong NOS.

### 1. File-name suffix (vscode-sr convention)

- `*.sros.cfg` -> SR OS
- `*.srl.cfg` -> SR Linux

### 2. Header directives

Both NOSes let you pin the release in a header comment. srpls reads `# version=` on line 1 only; SR Linux also has `# platform=`, read in the first 5 lines. srpls reads no platform directive for SR OS.

```
# version=25.10.R4         # SR OS  (R-style release)
# version=25.10.3          # SR Linux (three-part numeric)
# platform=7220-ixr-d3l    # SR Linux only
```

The version *shape* alone is a strong hint: SR OS uses `MAJOR.MINOR.Rn` (e.g. `25.10.R4`); SR Linux uses `MAJOR.MINOR.PATCH` (e.g. `25.10.3`).

### 3. Banner / version token in the config

- SR OS configs carry a TiMOS token: `TiMOS-[A-Z]-<maj>.<min>.<rev>`, e.g. `TiMOS-B-25.10.R4`. When line 1 has no `version=`, srpls looks for it in the first 10 lines (regex: `TiMOS-[A-Z]-(\d+\.\d+\.\S+)`).
- SR Linux has no TiMOS banner; srpls reads only the `# version=` directive.

### 4. Comment prefixes

- SR OS comments start with `#`.
- SR Linux comments start with `#`, `//`, or `!`.

`#` is used by both NOSes; only `//` and `!` point to SR Linux.

### 5. Top-level config keywords (braced format)

- SR OS: `configure { ... }`. String list keys are quoted (`router "Base"`, `user "admin"`), numeric keys are not (`card 1`). `info full-context` lines begin with `/configure router "Base" ...`; `info flat` lines are relative to the current context (from `/configure`: `router "Base" ...`).
- SR Linux: top-level apps like `network-instance default { ... }`, `interface ethernet-1/1 { subinterface 0 { ... } }`, `system { ... }`. List keys are unquoted; flat lines begin with `set / ...`.

## On a live device

| Signal | SR OS | SR Linux |
|--------|-------|----------|
| `show version` banner | `TiMOS-B-25.10.R4 ... Nokia 7750 SR` | `Hostname / Software Version: vX.Y.Z` |
| Prompt | `*A:node#` (classic) or `[/]\nA:admin@node#` (MD-CLI) | `--{ running }--[  ]--\nA:node#` |
| NETCONF hello modules | `nokia-conf`, `nokia-state` | `srl_nokia-*` |
| gNMI capabilities models | `nokia-conf` namespaces | `srl_nokia-*` namespaces |
| Shell | no general shell | drops to `bash` (`bash` command) |

## Quick decision

Use the highest level that has a signal:

| Level | SR OS | SR Linux |
|-------|-------|----------|
| 1. Proof (device) | NETCONF hello or gNMI capabilities with `nokia-conf`; `show version` starts with `TiMOS-` | NETCONF hello or gNMI capabilities with `srl_nokia-*`; `show version` has `Software Version : v...` |
| 2. Strong (config text) | `# TiMOS-...` header; version `MAJOR.MINOR.Rn`; `/configure ...` lines; quoted string keys | version `MAJOR.MINOR.PATCH`; `set / ...` lines; unquoted keys; `network-instance`, `ethernet-1/N` |
| 3. Hint (names) | suffix `.sros.cfg` | suffix `.srl.cfg`; `//` or `!` comments |

## When unsure, ask

If there is no signal or only hints, or two signals of the highest level present disagree (e.g. `set / ...` lines next to `/configure ...` lines), **ask the user to confirm whether it is SR OS or SR Linux, and wait for the answer**. The wrong choice sends every later step (models, CLI, syntax) down the wrong path, so a one-line confirmation is cheaper than redoing the work.

Once identified, continue with that NOS's version-detection reference, then fetch its YANG models (`references/global/yang-models.md`).

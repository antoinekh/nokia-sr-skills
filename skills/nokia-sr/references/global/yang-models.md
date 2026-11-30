# YANG models (SR OS & SR Linux)

Both Nokia NOSes are YANG-modelled: the models define every configuration and state path. Always verify paths against the models for the *target software release* rather than guessing - paths are case-sensitive and version-dependent.

## Getting the models

Use the bundled `scripts/ensure-yang.sh` (replace `<skill-dir>` with the skill's directory, as `SKILL.md` says). First arg is the NOS, second is the version. It checks a local cache and downloads the matching release only if missing:

```bash
"<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4
"<skill-dir>/scripts/ensure-yang.sh" srlinux 25.10.3
```

It prints the local YANG release directory on stdout. Cache location:

1. `$NOKIA_SR_YANG_DIR` if set (explicit override)
2. otherwise `${XDG_CACHE_HOME:-~/.cache}/nokia-sr/yang/<nos>/<version>`

`ensure-yang.sh --list <sros|srlinux>` prints the version of each cached release, oldest first, and downloads nothing. When you choose the releases yourself, use a cached revision of each MAJOR.MINOR: it is ready at once.

To find the release where a path changed, give several versions in one call. The script fetches up to 4 releases at the same time and prints one directory per line, in argument order. It exits 1 if one release fails, and still prints the others. Add `--no-index` to skip `paths.csv` when you only grep the `.yang` files: an SR OS release then takes about 4 s instead of up to 20 s. Check the newest and the oldest release first, and add releases between them only when the result differs:

```bash
"<skill-dir>/scripts/ensure-yang.sh" --no-index sros 22.10.R1 latest | while read -r dir; do
  printf '%s: %s\n' "${dir##*/}" "$(grep -c 'status obsolete' "$dir/YANG/nokia-submodule/nokia-conf-system-bluetooth.yang")"
done
```

## Path index (`paths.csv`)

With gnmic 0.45.0 or newer (or Docker) and python3, the script also writes `paths.csv` in the release directory, once per release. It has one line per leaf of the native models (SR OS `nokia-conf` and `nokia-state`; SR Linux `srl_nokia`; not OpenConfig), and one line per container with no leaf below it, type `container`: a setting of its own, such as `/interface[name=*]/subinterface[index=*]/vlan/encap/untagged`. Look up a full path here first: a grep on the `.yang` files finds a leaf, but not its parents.

| Column | Content |
| ------ | ------- |
| `path` | No module prefixes. Replace each `*` with the key value: `/configure/router[router-name=*]/interface[interface-name=*]/admin-state` is `/configure/router[router-name=Base]/interface[interface-name=system]/admin-state` in gNMI, `/configure router "Base" interface "system" admin-state` in MD-CLI. |
| `flag` | `rw` config, `ro` state, `tools` SR Linux tools leaf: its path reuses a config root such as `/system`, but it is a `tools` command in the CLI and the `tools` datastore in JSON-RPC. |
| `type` | The leaf type, or the typedef name (such as `admin-state`). |
| `default` | The leaf's default. |
| `enum` | The values of an inline `enumeration`, separated by `\|`. A typedef shows none: grep it in the `.yang` files. |
| `if-feature` | The `if-feature` expressions of the node and its parents, joined by `and`. On an SR Linux device, `info from state system features` lists the features it has: the node exists when each expression holds (`srl-feat:sflow and not srl-feat:platform-imgmt`). |
| `status` | SR OS only: `deprecated` (still works, but a later release can remove it) or `obsolete` (no longer supported), from the node or a parent; empty when current. SR Linux native models have no status statements: the build prints a note if a release adds one. |

```bash
YANG=$("<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4)
grep 'management-interface/configuration-mode,' "$YANG/paths.csv" | grep -v '^/configure/groups/'
# /configure/system/management-interface/configuration-mode,rw,enumeration,,classic|mixed|model-driven,,

YANG=$("<skill-dir>/scripts/ensure-yang.sh" srlinux 25.10.3)
grep '^/system/information/version,' "$YANG/paths.csv"
# /system/information/version,ro,string,,,,
```

- To list what a release no longer supports or can remove soon: `grep -E ',(deprecated|obsolete)$' "$YANG/paths.csv"`.
- SR OS lines under `/configure/groups/group[name=*]/` repeat the tree for configuration groups. Add `| grep -v '^/configure/groups/'` unless you write groups.
- For choices and mandatory nodes, see `pyang -f tree` in `yang-tooling.md`; for descriptions and ranges, grep the `.yang` files.
- Without `paths.csv` (no gnmic 0.45.0 or newer and no Docker, no python3, or the build failed), use the grep recipes below.

## How it downloads (same source as the language server)

The script fetches a GitHub release **tarball** - the exact mechanism the `srpls` / `vscode-sr` tooling uses - and extracts it with `--strip-components=1`:

```
https://api.github.com/repos/<repo>/tarball/<ref>
```

| NOS | Repo | Ref it fetches |
|-----|------|----------------|
| SR OS | `nokia/7x50_YangModels` | tag `sros_<maj>.<min>.r<rev>` (e.g. `sros_25.10.r4`) |
| SR Linux | `nokia/srlinux-yang-models` | tag `v<maj>.<min>.<patch>` (e.g. `v25.10.3`) |

Notes:
- SR OS tags are lowercase (`sros_25.10.r4`); the cache dir keeps the canonical `25.10.R4`.
- Nokia did not publish a tag for every SR OS revision (for example, `22.10.R10` has none). The script then fails: it never uses the `sros_<maj>.<min>` branch, because the branch holds the newest revision, not the requested one. Ask the user which release to use instead.
- SR Linux's `main` branch holds only docs - the YANG files live **only on the version tags**, so a valid three-part version (and thus tag) is required.

Manual equivalent:

```bash
# SR OS
mkdir -p ./sros-25.10.R4
curl -fsSL https://api.github.com/repos/nokia/7x50_YangModels/tarball/sros_25.10.r4 \
  | tar -xz --strip-components=1 -C ./sros-25.10.R4
# SR Linux
mkdir -p ./srlinux-25.10.3
curl -fsSL https://api.github.com/repos/nokia/srlinux-yang-models/tarball/v25.10.3 \
  | tar -xz --strip-components=1 -C ./srlinux-25.10.3
```

(`git clone -b <tag> --depth 1 <repo>` also works and produces identical files.)

## Layout

### SR OS (`nokia/7x50_YangModels`)

Everything lives under the release's `YANG/` directory:

- top-level `*.yang` - individual modules: type definitions (`nokia-types-*`), operational (`nokia-oper-*`), notifications, per-feature config. The master config/state trees are *not* here - they are the combined modules below.
- `nokia-combined/` - two modules, `nokia-conf.yang` (config) and `nokia-state.yang` (state), each with all of its own submodules inlined. They still *import* the sibling `nokia-types-*` and `nokia-sros-yang-extensions` modules (plus IETF/OpenConfig), so a YANG parser needs the whole `YANG/` dir on its search path - but for a plain `grep` these single files are the best target.
- `nokia-submodule/` - the same content split into hundreds of submodule files.
- `ietf/`, `openconfig/` - standard IETF and OpenConfig modules. `revisions.txt` - per-module revision dates.

### SR Linux (`nokia/srlinux-yang-models`)

Models live under `srlinux-yang-models/`:

- `srl_nokia/models/` - the native SR Linux modules, grouped by feature area (e.g. `system/`, `interfaces/`, `network-instance/`). These are the config and state trees.
- `ietf/`, `iana/`, `openconfig/` - standard / OpenConfig modules.
- `mappings/` - OpenConfig-to-native mappings.

## Search recipes

`ensure-yang.sh` prints the release root; grep recursively so it works for either layout. For a full path, prefer `paths.csv` (above).

```bash
YANG=$("<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4)

# Find where a node is defined
grep -rn "leaf interface-name" "$YANG"

# SR OS: namespace of the master config tree (the combined module)
grep -n "^\s*namespace" "$YANG/YANG/nokia-combined/nokia-conf.yang"

# Available RPCs / actions
grep -rn "rpc \|action " "$YANG"
```

```bash
YANG=$("<skill-dir>/scripts/ensure-yang.sh" srlinux 25.10.3)

# SR Linux: list the native model areas
ls "$YANG/srlinux-yang-models/srl_nokia/models"

# Find a node
grep -rn "leaf admin-state" "$YANG/srlinux-yang-models/srl_nokia"
```

Online model browsers (no download needed):

- SR Linux: <https://yang.srlinux.dev>
- SR OS: Nokia's "SR OS YANG navigation" portal (<https://network.developer.nokia.com/sr/learn/yang/sr-os-yang-navigation-101/>) and the community path finder <https://yang.labctl.net>.

To turn the downloaded models into a readable path tree, or to validate config/state data you pulled from a device, see `references/global/yang-tooling.md`.

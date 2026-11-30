# Offline YANG tooling: structure and data checks (pyang, yanglint)

`ensure-yang.sh` gives the models of a pinned release, and its `paths.csv` gives each path with its type, default, enum values, features and status (see `yang-models.md`). Two tools cover what the index does not:

- **pyang** `-f tree` - the structure of a subtree: choices and their cases (settings that exclude each other), mandatory nodes, presence containers.
- **yanglint** (CESNET libyang) - validate real config or state data against the models: it checks that a *value* is legal for its leaf.

They complement the device's own checks (SR OS `validate`, see `../sros/mdcli.md`; SR Linux `commit validate`, see `../srlinux/operate.md`) and srpls (see `language-server.md`).

## Running the tools (no sudo)

| Tool | How to run |
| ---- | ---------- |
| pyang | `uv tool install pyang` (or `uvx pyang ...`); avoid a bare `pip install` (modern distros reject it). No uv: `docker run --rm -v "$YANG":/yang:ro ghcr.io/hellt/pyang:latest pyang ...`. |
| yanglint | `docker run --rm -v "$YANG":/yang:ro -v "$PWD":/data ghcr.io/antoinekh/yanglint:latest ...` (a C tool, so Docker avoids building libyang). |

`ghcr.io/antoinekh/yanglint` is rebuilt by CI on each new libyang release, so `:latest` tracks a current libyang that parses Nokia's models; pin `:<libyang-version>` (e.g. `:3.13.6`) for reproducibility. Source / Dockerfile: <https://github.com/antoinekh/dockerfiles>.

In a Docker command the mounted model dir is `/yang` (or `/srl`) inside the container, so its paths start there.

## Structure of a subtree (pyang -f tree)

`--tree-path` takes the schema path: no keys, and with the choice and case names (`.../action/action/accept`); `--tree-depth` counts these levels too. In the tree, `(name)` is a choice, `:(name)` a case, `?` an optional node (a choice without `?` is mandatory), `!` a presence container, `{feature}?` an if-feature. pyang's `-p` does not recurse, so every import dir goes on it.

```bash
YANG=$("<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4)
pyang -p "$YANG/YANG" -p "$YANG/YANG/ietf" -p "$YANG/YANG/openconfig" -f tree \
  --tree-path /configure/policy-options/global-variables/name --tree-depth 7 \
  "$YANG/YANG/nokia-combined/nokia-conf.yang"   # nokia-state.yang for the state tree

SRL="$("<skill-dir>/scripts/ensure-yang.sh" srlinux 25.10.3)/srlinux-yang-models"
pyang -p "$(find "$SRL" -type d | paste -sd:)" -f tree \
  --tree-path /acl/acl-filter/entry/action/action/accept --tree-depth 9 \
  "$SRL/srl_nokia/models/acl/srl_nokia-acl.yang"
```

## Validate data against the model (yanglint)

Save the data first - e.g. a NETCONF `<get-config>` reply, `pysros` output, or `gnmic get ... --encoding json_ietf` - then validate it for the pinned release. Mount the model dir and your data dir:

```bash
YANG=$("<skill-dir>/scripts/ensure-yang.sh" sros 25.10.R4)
yl() { docker run --rm -v "$YANG":/yang:ro -v "$PWD":/data ghcr.io/antoinekh/yanglint:latest "$@"; }

yl -p /yang/YANG -t edit /yang/YANG/nokia-combined/nokia-conf.yang /data/myconfig.xml
```

A clean file exits 0 (`libyang warn:` lines are advisory). A bad value is rejected with its exact path and input line - e.g. an XML with `configuration-mode` set to `bogus-mode`:

```text
libyang err : Invalid enumeration value "bogus-mode". (/nokia-conf:configure/system/management-interface/configuration-mode) (line 4)
YANGLINT[E]: Failed to parse input data file "/data/myconfig.xml".
```

SR Linux JSON works the same way. Load `srl_nokia-features.yang` too: yanglint enables the features of loaded modules only, and without them the interface models fail to load (`Node "port-speed" without any (or all disabled) valid values`).

```bash
docker run --rm -v "$SRL":/srl:ro -v "$PWD":/data ghcr.io/antoinekh/yanglint:latest \
  -p /srl -t config /srl/srl_nokia/models/common/srl_nokia-features.yang \
  /srl/srl_nokia/models/network-instance/srl_nokia-network-instance.yang /data/netinst.json
```

**Pick the right `-t`:** `edit` = a partial / edit-config snippet, `config` = a whole config datastore, `data` = a `<get>` / `info from state` dump (config + state). A partial snippet may be rejected under `-t config` with "missing mandatory node" depending on the model - if that happens, use `-t edit`. To validate a full datastore cleanly, load every module the data spans.

## When to use which

| Goal | Tool |
| ---- | ---- |
| Find a node's full path, type, default, enum values, features, status | `paths.csv` (see `yang-models.md`) |
| See which settings exclude each other, or are mandatory | `pyang -f tree --tree-path` |
| Read a description, a range or a typedef's values | `grep -rn` in the model dir |
| Validate config/state *values* against the model, offline | `yanglint` |
| Validate a change before applying it on the box | SR OS `validate`, SR Linux `commit validate`; or srpls in-editor |

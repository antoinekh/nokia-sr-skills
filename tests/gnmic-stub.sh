#!/bin/bash
# Fake gnmic for offline tests. Prints a small `generate path --json` array whose nodes cover
# each rule of the index: module prefixes, state and tools leaves, containers with and without
# a leaf below, lists, enum values, a default with a comma, an OpenConfig node, and SR OS
# nodes that are current, deprecated or obsolete in the fake models.
# Logs each invocation to $GNMIC_STUB_LOG.
# $GNMIC_STUB_MODE=fail exits 1 like a parse error; =empty prints an empty array.
# `gnmic version` prints $GNMIC_STUB_VERSION (default 0.45.0).
if [[ ${1:-} == version ]]; then
  printf 'version : %s\n' "${GNMIC_STUB_VERSION:-0.45.0}"
  exit 0
fi
printf '%s\n' "$*" >> "${GNMIC_STUB_LOG:-/dev/null}"

case "${GNMIC_STUB_MODE:-}" in
  fail)
    echo "Error: module not found" >&2
    exit 1
    ;;
  empty)
    echo '[]'
    exit 0
    ;;
esac
cat << 'EOF'
[
  {"path": "/configure/router[router-name=*]/interface[interface-name=*]/admin-state",
   "path-with-prefix": "/nokia-conf:configure/router[router-name=*]/interface[interface-name=*]/admin-state",
   "type": "admin-state", "default": "enable"},
  {"path": "/configure/system/management-interface/configuration-mode",
   "path-with-prefix": "/nokia-conf:configure/system/management-interface/configuration-mode",
   "type": "enumeration", "enum-values": ["classic", "mixed", "model-driven"]},
  {"path": "/configure/system/bluetooth/passkey",
   "path-with-prefix": "/nokia-conf:configure/system/bluetooth/passkey", "type": "string", "default": "123456"},
  {"path": "/configure/system/bluetooth/module[cpm-slot=*]/provisioned-identifier",
   "path-with-prefix": "/nokia-conf:configure/system/bluetooth/module[cpm-slot=*]/provisioned-identifier",
   "type": "string"},
  {"path": "/configure/system/motd", "path-with-prefix": "/nokia-conf:configure/system/motd", "type": "string"},
  {"path": "/state/system/up-time", "path-with-prefix": "/nokia-state:state/system/up-time",
   "type": "uint64", "is-state": true},
  {"path": "/system/information", "path-with-prefix": "/srl_nokia-system:system/srl_nokia-system-info:information",
   "type": "[container]", "is-state": true},
  {"path": "/system/information/version",
   "path-with-prefix": "/srl_nokia-system:system/srl_nokia-system-info:information/version",
   "type": "string", "is-state": true},
  {"path": "/system/information/description",
   "path-with-prefix": "/srl_nokia-system:system/srl_nokia-system-info:information/description",
   "type": "string", "default": "a, b"},
  {"path": "/system/maintenance/mode", "path-with-prefix": "/srl_nokia-system:system/maintenance/mode",
   "type": "string"},
  {"path": "/system/maintenance", "path-with-prefix": "/srl_nokia-tools-system:system/maintenance",
   "type": "[container]"},
  {"path": "/system/configuration/confirmed-accept",
   "path-with-prefix": "/srl_nokia-tools-system:system/srl_nokia-tools-configuration:configuration/confirmed-accept",
   "type": "[container]"},
  {"path": "/system/configuration/confirmed-accept/persist-id",
   "path-with-prefix": "/srl_nokia-tools-system:system/srl_nokia-tools-configuration:configuration/confirmed-accept/persist-id",
   "type": "string"},
  {"path": "/interface[name=*]", "path-with-prefix": "/srl_nokia-interfaces:interface[name=*]",
   "type": "[list]"},
  {"path": "/interface[name=*]/subinterface[index=*]/vlan/encap/untagged",
   "path-with-prefix": "/srl_nokia-interfaces:interface[name=*]/subinterface[index=*]/srl_nokia-interfaces-vlans:vlan/encap/untagged",
   "type": "[container]", "if-features": ["srl_nokia-feat:bridged"]},
  {"path": "/_annotation_/protobuf-metadata",
   "path-with-prefix": "/openconfig-metadata:_annotation_/protobuf-metadata", "type": "binary"}
]
EOF

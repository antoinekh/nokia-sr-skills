#!/bin/bash
# Fake pyang for offline tests. Prints a small flatten CSV whose paths carry module
# prefixes, like the real pyang -f flatten --flatten-keys-in-xpath --flatten-keyword output.
# Logs each invocation to $PYANG_STUB_LOG, and each module file that still holds an if-feature.
# Lines end in \r\n, like the CSV of the real pyang.
# $PYANG_STUB_MODE=fail exits 1 like a parse error; =empty prints the header only.
printf '%s\n' "$*" >> "${PYANG_STUB_LOG:-/dev/null}"
for arg in "$@"; do
  if [[ -f $arg ]] && grep -q 'if-feature' "$arg"; then
    printf 'if-feature in %s\n' "$arg" >> "${PYANG_STUB_LOG:-/dev/null}"
  fi
done

case "${PYANG_STUB_MODE:-}" in
  fail)
    echo "error: module not found" >&2
    exit 1
    ;;
  empty)
    printf '%s\r\n' "xpath,keyword,flag,type,default"
    exit 0
    ;;
esac
printf '%s\r\n' "xpath,keyword,flag,type,default"
printf '%s\r\n' "/nokia-conf:configure/router[router-name]/interface[interface-name]/admin-state,leaf,rw,nokia-types-sros:admin-state,enable"
printf '%s\r\n' "/srl_nokia-system:system/srl_nokia-system-info:information/version,leaf,ro,string,"
printf '%s\r\n' "/srl_nokia-tools-system:system/srl_nokia-tools-configuration:configuration/confirmed-accept/persist-id,leaf,rw,string,"
printf '%s\r\n' "/srl_nokia-interfaces:interface[name]/srl_nokia-interfaces-vlans:vlan/encap/untagged,container,rw,nil,"
printf '%s\r\n' "/srl_nokia-system:system/srl_nokia-system-info:information,container,rw,nil,"
printf '%s\r\n' "/srl_nokia-system:system/srl_nokia-system-info:information/description,leaf,ro,string,\"a, b\""
exit 0

#!/bin/bash
# Fake pyang for offline tests. Prints a small flatten CSV whose paths carry module
# prefixes, like the real pyang -f flatten --flatten-keys-in-xpath output.
# Logs each invocation to $PYANG_STUB_LOG.
# $PYANG_STUB_MODE=fail exits 1 like a parse error; =empty prints the header only.
printf '%s\n' "$*" >> "${PYANG_STUB_LOG:-/dev/null}"

case "${PYANG_STUB_MODE:-}" in
  fail)
    echo "error: module not found" >&2
    exit 1
    ;;
  empty)
    echo "xpath,flag,type,default"
    exit 0
    ;;
esac
echo "xpath,flag,type,default"
echo "/nokia-conf:configure/router[router-name]/interface[interface-name]/admin-state,rw,nokia-types-sros:admin-state,enable"
echo "/srl_nokia-system:system/srl_nokia-system-info:information/version,ro,string,"
exit 0

#!/bin/bash
# Fake docker for offline tests. Logs each invocation to $DOCKER_STUB_LOG, then runs the
# arguments after the image name with the gnmic stub at $GNMIC_STUB, like the gnmic image.
printf '%s\n' "$*" >> "${DOCKER_STUB_LOG:-/dev/null}"
while (( $# )) && [[ $1 != ghcr.io/openconfig/gnmic:* ]]; do
  shift
done
shift
exec "$GNMIC_STUB" "$@"

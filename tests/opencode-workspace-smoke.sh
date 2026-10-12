#!/bin/sh
# Copyright (c) 2026 Red Hat, Inc.
# SPDX-License-Identifier: EPL-2.0
set -eu
injector=${1:?injector image is required}
arch=${2:?target architecture is required}
platform=linux/$arch
minimal=opencode-workspace-minimal:$arch
udi=quay.io/devspaces/udi-rhel9@sha256:54d0409c80ce6fc2026612b900af89f5bfe354f4d96e71b2caf531e95d5fe895
scratch=$(mktemp -d)
container=
cleanup() {
    if [ -n "$container" ]; then docker rm -fv "$container" >/dev/null; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
container=$(docker create --platform "$platform" -v /injected-tools -v /validation "$injector")
# The normal smoke run overrides --user, so check the injector default here.
if [ "$(docker inspect --format '{{.Config.User}}' "$container")" != 10001 ]; then
    echo "Expected the headless injector to default to UID 10001" >&2
    exit 1
fi
docker cp "$container:/opt/opencode" "$scratch/opencode"
docker cp "$scratch/opencode" "$container:/injected-tools/opencode"
docker cp tests/. "$container:/validation"
docker buildx build --platform "$platform" --load \
    -f tests/Dockerfile.opencode-workspace -t "$minimal" .
# Only the portable payload crosses into the workspace, without injector system libraries.
for workspace in "$minimal" "$udi"; do
    echo "Testing $injector on $platform in $workspace"
    docker run --rm --platform "$platform" --user 10001 \
        --network none --read-only --tmpfs /tmp:rw,exec,mode=1777 \
        --volumes-from "$container:ro" \
        -e TOOL_ROOT=/injected-tools/opencode \
        --entrypoint /injected-tools/opencode/runtime/node "$workspace" \
        /validation/opencode-node-acceptance.mjs
done

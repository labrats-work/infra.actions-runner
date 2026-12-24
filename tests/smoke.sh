#!/usr/bin/env bash
# Checks a built image before it is pushed: tests/smoke.sh <image>
#
# The runner is the version named in the Dockerfile, both patched action
# handlers are in the compiled worker, and the image still starts as `runner`.
set -euo pipefail

image=${1:?usage: tests/smoke.sh <image>}
dockerfile="$(dirname "$0")/../Dockerfile"

fail() { echo "FAIL: $*" >&2; exit 1; }
in_image() { docker run --rm --entrypoint "$1" "$image" "${@:2}"; }

want=$(sed -nE 's|^FROM ghcr\.io/actions/actions-runner:([0-9.]+).*|\1|p' "$dockerfile")
# The runner also prints its trace log; the version is on a line of its own.
got=$(in_image /home/runner/bin/Runner.Listener --version | grep -xE '[0-9]+\.[0-9]+\.[0-9]+' || true)
[ -n "$want" ] && [ "$got" = "$want" ] || fail "runner is '$got', the Dockerfile pins '$want'"
echo "ok: runner $got"

worker=$(mktemp)
trap 'rm -f "$worker"' EXIT
in_image /bin/cat /home/runner/bin/Runner.Worker.dll > "$worker"
# .NET stores string literals as UTF-16LE. Each handler logs its own message.
literals=$(strings -el "$worker")
for kind in node container; do
  grep -qF "ACTIONS_RESULTS_URL override applied to $kind action" <<<"$literals" ||
    fail "Runner.Worker.dll lacks the results URL override for $kind actions"
  echo "ok: results URL override for $kind actions"
done

user=$(in_image /usr/bin/id -un)
[ "$user" = runner ] || fail "image runs as '$user', not 'runner'"
in_image /usr/bin/test -x /home/runner/run.sh || fail "/home/runner/run.sh is missing or not executable"
echo "ok: runs as runner, run.sh is executable"

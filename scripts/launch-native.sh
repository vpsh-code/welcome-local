#!/bin/sh
# Private native desktop preview. Place this launcher alongside bin/ in the package.
set -eu
umask 077
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$ROOT/bin/netatmo-local" gui --native "$@"

#!/bin/sh
set -eu
cd -- "$(dirname "$0")/.."

exec parallel --jobs 2 --line-buffer --tagstring '[{/}]' ::: ./ci/fmt.sh ./ci/lint.sh

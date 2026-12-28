#!/usr/bin/env bash
set -euo pipefail
# No provider credentials and no apply. The fixture is scanned only.
mkdir -p reports
docker run --rm -v "$PWD/infra:/tf:ro" bridgecrew/checkov@sha256:b491df0a7df0000662db0480057b868d50c12318874a800043d8f3e80c80f0ac -d /tf --framework terraform --check CKV_AWS_53,CKV_AWS_54,CKV_AWS_55,CKV_AWS_56 --compact

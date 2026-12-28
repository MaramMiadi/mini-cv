#!/usr/bin/env bash
set -euo pipefail
# No provider credentials and no apply. The fixture is scanned only.
mkdir -p reports
docker run --rm -v "$PWD/infra:/tf:ro" bridgecrew/checkov:latest -d /tf --framework terraform --check CKV_AWS_53,CKV_AWS_54,CKV_AWS_55,CKV_AWS_56 --compact --quiet

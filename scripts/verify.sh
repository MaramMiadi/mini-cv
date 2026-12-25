#!/usr/bin/env bash
set -euo pipefail
ref=${1:?expected Harbor image by digest}
[[ "$ref" =~ @sha256:[0-9a-f]{64}$ ]] || exit 2
identity="https://github.com/MaramMiadi/mini-cv/.github/workflows/release.yml@refs/heads/main"
options=(--certificate-identity "$identity" --certificate-oidc-issuer https://token.actions.githubusercontent.com)
cosign verify "${options[@]}" "$ref"
cosign verify-attestation "${options[@]}" --type slsaprovenance "$ref"

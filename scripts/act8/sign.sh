#!/usr/bin/env bash
set -euo pipefail
registry=192.168.199.166:8443
umask 077
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -f "$DOCKER_CONFIG/config.json"; rmdir "$DOCKER_CONFIG" || true' EXIT
printf '%s' "$TOKEN" | docker login "$registry" -u "$ROBOT" --password-stdin
for app in api frontend; do
  repo="$registry/portfolio/$app"
  ref="$repo:candidate-$(git rev-parse HEAD)-$BUILD_NUMBER"
  docker tag "portfolio/$app:$BUILD_NUMBER" "$ref"
  docker push "$ref"
  digest=$(crane digest "$ref")
  [[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
  cosign sign --yes --new-bundle-format=false --key "$SIGN_KEY" "$repo@$digest"
  cosign verify --key "$PUB" "$repo@$digest" > "reports/$app.signature.json"
  crane tag "$repo@$digest" "release-$BUILD_NUMBER"
  [[ $(crane digest "$repo:release-$BUILD_NUMBER") == "$digest" ]]
  echo "$digest" > "reports/$app.digest"
done

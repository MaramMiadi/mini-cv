#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
git rev-parse --verify c20a857^{commit} >/dev/null
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive c20a857 nextjs-cv | tar -x -C "$tmp"
echo 'service,version,bytes,seconds,high_critical' > reports/images.csv
for service in frontend api; do
  dir=nextjs-cv
  if [[ $service == api ]]; then dir+=/api; fi
  for version in before after; do
    context=$dir
    if [[ $version == before ]]; then context=$tmp/$dir; fi
    tag=mini-cv-$service:$version
    start=$SECONDS
    docker buildx build --no-cache --load --platform linux/amd64 -t "$tag" "$context"
    duration=$((SECONDS-start))
    size=$(docker image inspect --format '{{.Size}}' "$tag")
    trivy image --scanners vuln --severity HIGH,CRITICAL --format json "$tag" > "reports/$service-$version.json"
    count=$(jq '[.Results[]?.Vulnerabilities[]?]|length' "reports/$service-$version.json")
    echo "$service,$version,$size,$duration,$count" | tee -a reports/images.csv
  done
done

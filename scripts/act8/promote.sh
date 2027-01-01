#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  dev) git clone -b main "${GITOPS_URL:-git@github.com:MaramMiadi/devsecops-portfolio-gitops.git}" desired ;;
  staging) test -s reports/dev.synced ;;
  production) cmp reports/staging.synced reports/k6.passed ;;
  *) exit 2 ;;
esac
env=$1
file="overlays/$env/kustomization.yaml"
for app in api frontend; do
  digest=$(cat "reports/$app.digest")
  [[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
  APP=$app DIGEST=$digest yq -i '(.images[] | select(.name == ("docker.io/portfolio/" + strenv(APP)))) |= (del(.newTag) | .digest = strenv(DIGEST))' "desired/$file"
done
kubectl kustomize "desired/overlays/$env" > "reports/$env.yaml"
for app in api frontend; do
  grep -F "image: 192.168.199.166:8443/portfolio/$app@$(cat reports/$app.digest)" "reports/$env.yaml"
done
git -C desired add "$file"
if ! git -C desired diff --cached --quiet; then
  git -C desired -c user.name=Jenkins -c user.email=jenkins@portfolio.local commit -m "Deploy $env from $(git rev-parse HEAD)"
  git -C desired push origin HEAD:main
fi
revision=$(git -C desired rev-parse HEAD)
for i in {1..100}; do
  state=$(kubectl -n argocd get application "portfolio-$env" -o json)
  if jq -e --arg rev "$revision" '.status.sync.revision==$rev and .status.sync.status=="Synced" and .status.health.status=="Healthy"' <<< "$state"; then
    for app in api frontend; do
      kubectl -n "gitops-$env" rollout status deployment/"$app" --timeout=3m
      image=$(kubectl -n "gitops-$env" get deploy "$app" -o jsonpath='{.spec.template.spec.containers[0].image}')
      [[ $image == "192.168.199.166:8443/portfolio/$app@$(cat reports/$app.digest)" ]]
      echo "$image"
    done
    echo "$revision" > "reports/$env.synced"
    exit 0
  fi
  sleep 6
done
exit 1

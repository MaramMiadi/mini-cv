#!/usr/bin/env bash
# Test-only substitutions for the disposable GitHub-hosted K3s node.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
source scripts/act8/prepare.sh
for e in dev staging production; do prepare "gitops-$e"; done
helm repo add argo https://argoproj.github.io/argo-helm
helm install argocd argo/argo-cd -n argocd --create-namespace --wait --timeout 8m \
  --set dex.enabled=false --set notifications.enabled=false
cat delivery/applications.yaml > "$RUNNER_TEMP/apps.yaml"
cat >> "$RUNNER_TEMP/apps.yaml" <<'EOF'
      # Overlay for local CI images, independent of the private Harbor network.
EOF
python3 - <<'PY'
import os,yaml
p=os.environ["RUNNER_TEMP"]+"/apps.yaml"
a=yaml.safe_load(open(p))
patches=[]
for kind,name in [('Deployment','frontend'),('Deployment','api'),('Job','migrate'),('Deployment','db')]:
    prefix='/spec/template/spec/'
    if name=='db':
        patch=[dict(op='remove',path=prefix+'containers/0/securityContext/appArmorProfile')]
    else:
        patch=[dict(op='remove',path=prefix+'imagePullSecrets'),dict(op='replace',path=prefix+'containers/0/imagePullPolicy',value='Never')]
    patches.append(dict(target=dict(kind=kind,name=name),patch=yaml.safe_dump(patch)))
a['spec']['template']['spec']['source']['kustomize']=dict(images=['docker.io/portfolio/'+app+'=docker.io/portfolio/'+app+':act8' for app in ['api','frontend']],patches=patches)
yaml.safe_dump(a,open(p,'w'))
PY
kubectl apply -f "$RUNNER_TEMP/apps.yaml"
for i in {1..80}; do
  kubectl -n argocd get applications
  if kubectl -n argocd get applications -o json | jq -e '(.items|length)==3 and all(.items[]; .status.sync.status=="Synced" and .status.health.status=="Healthy")'; then
    kubectl -n argocd get applications | tee reports/argo.log
    for e in dev staging production; do kubectl -n "gitops-$e" get deploy | tee -a reports/argo.log; done
    kubectl -n argocd get applications -o custom-columns='NAME:.metadata.name,REVISION:.status.sync.revision' | tee -a reports/argo.log
    bash scripts/act8/self-heal.sh | tee reports/healing.log
    exit 0
  fi
  sleep 6
done
kubectl -n argocd get applications -o json | jq '.items[].status|.conditions,.operationState.message,.operationState.syncResult.resources[]?.message'
exit 1

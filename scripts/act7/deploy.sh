#!/usr/bin/env bash
set -euo pipefail
mkdir -p reports
kubectl apply -f k8s/base/namespace-portfolio.yaml
k(){ kubectl -n portfolio "$@"; }
if [[ ${1:-} == --resume ]]; then
  k get secret db-credentials -o name
  k get pvc db
else
if ! k get secret db-credentials >/dev/null 2>&1; then
  openssl rand -hex 24 | tr -d '\n' | k create secret generic db-credentials --from-file=password=/dev/stdin
fi
# Prisma runs migrations on API startup. Start the protected database first.
k apply -f k8s/base/serviceaccount-portfolio.yaml -f k8s/base/networkpolicy-deny-all.yaml -f k8s/base/networkpolicy-db.yaml
k apply -f k8s/base/persistentvolumeclaim-db.yaml -f k8s/base/service-db.yaml -f k8s/base/deployment-db.yaml
helm repo add jetstack https://charts.jetstack.io
helm upgrade --install cert-manager jetstack/cert-manager -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 5m
for app in api frontend; do
  dir=nextjs-cv
  if [[ "$app" == api ]]; then dir+=/api; fi
  docker build -t "portfolio/$app:act7" "$dir"
done
fi
k rollout status deployment/db --timeout=180s
# Import just before scheduling. On resume, restore only missing local images.
for app in api frontend; do
  image="docker.io/portfolio/$app:act7"
  if [[ ${1:-} != --resume ]] || ! sudo k3s crictl inspecti "$image" >/dev/null 2>&1; then
    docker save "portfolio/$app:act7" | sudo k3s ctr -n k8s.io images import --local -
    for attempt in {1..10}; do
      if sudo k3s crictl inspecti "$image" >/dev/null 2>&1; then break; fi
      sleep 1
    done
    sudo k3s crictl inspecti "$image" >/dev/null
  fi
done
kubectl apply -k k8s/base
for app in db api frontend; do k rollout status "deployment/$app" --timeout=240s; done
k wait certificate/portfolio --for=condition=Ready --timeout=120s
kubectl -n kube-system rollout status deploy/traefik --timeout=120s
{ kubectl get nodes; kubectl get pods -A; } | tee reports/nodes.log
k get pods,svc,cm,pvc,ingress,certificate,hpa | tee reports/portfolio.log
k describe pod -l app=api | grep -E 'Name:|State:|Ready:|Liveness:|Readiness:|Startup:|Limits:|Requests:|cpu:|memory:' | tee reports/probes.log
k get secret portfolio-tls -o jsonpath='{.data.tls\.crt}' | base64 -d > reports/portfolio.crt
ip=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
curl -fsS --retry 15 --retry-all-errors --retry-delay 2 --cacert reports/portfolio.crt --resolve "portfolio.local:443:$ip" https://portfolio.local/api/health | tee reports/health.log
echo
k exec deploy/frontend -- node -e 'fetch(process.env.API_URL+"/api/projects").then(r=>r.json()).then(a=>console.log(a.map(p=>p.name)))' | tee reports/projects.log
k get hpa

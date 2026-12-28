#!/usr/bin/env bash
set -euo pipefail
helm repo add cilium https://helm.cilium.io/
helm install cilium cilium/cilium --version 1.20.6 -n kube-system --set operator.replicas=1 --set ipam.mode=kubernetes --set hubble.enabled=true --set hubble.relay.enabled=true --wait --timeout 6m
kubectl wait node --all --for=condition=Ready --timeout=120s
kubectl create ns flows
f(){ kubectl -n flows "$@"; }
f run server --image=nginx:stable-alpine --labels=app=server
f run client --image=curlimages/curl:8.15.0 --labels=app=client --command -- sleep 600
f wait pod --all --for=condition=Ready --timeout=120s
f exec server -- sh -c 'echo healthy > /usr/share/nginx/html/health'
kubectl apply -f k8s/cilium.yaml
sleep 12
ip=$(f get pod server -o jsonpath='{.status.podIP}')
f exec client -- curl -fsS "http://$ip/health"
status=$(f exec client -- curl -sS -w '%{http_code}' -o /dev/null "http://$ip/private")
echo "GET /private: $status"
test "$status" = 403
sleep 3
kubectl -n kube-system exec ds/cilium -c cilium-agent -- hubble observe --namespace flows --last 30 | tee reports/flows.log
grep -E 'DROPPED|DENIED|403' reports/flows.log

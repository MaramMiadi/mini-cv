#!/usr/bin/env bash
set -euo pipefail
helm repo add falco https://falcosecurity.github.io/charts
helm install falco falco/falco -n falco --create-namespace -f k8s/falco.yaml --wait --timeout 6m
kubectl run demo --image=alpine:3.22 --command -- sleep 600
kubectl wait pod/demo --for=condition=Ready --timeout=120s
for i in {1..10}; do
  kubectl exec demo -- sh -c 'echo portfolio-lab-marker'
  sleep 4
  if kubectl logs -n falco ds/falco -c falco --since=2m | jq -Rc 'fromjson? | select(.rule=="Portfolio Lab Shell") | {time,priority,rule,output}' | grep 'Portfolio Lab Shell' >reports/alert.log;then
    cat reports/alert.log
    exit 0
  fi
done
exit 1

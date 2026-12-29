#!/usr/bin/env bash
set -euo pipefail
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update grafana prometheus-community
install_chart(){
  helm upgrade --install "$1" "$2" -n monitoring --create-namespace --wait --timeout 12m -f "monitoring/$3.yaml"
}
install_chart tempo grafana/tempo tempo
install_chart loki grafana/loki loki
install_chart alloy grafana/alloy alloy
install_chart lab prometheus-community/kube-prometheus-stack stack
kubectl apply -f monitoring/rules.yaml
kubectl create configmap portfolio-dashboard -n monitoring --from-file=monitoring/dashboard.json --dry-run=client -o yaml |
  kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -
kubectl -n monitoring get pods,svc,servicemonitor,prometheusrule

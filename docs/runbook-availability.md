# Alerte de disponibilité du portfolio

Relever l’heure, le namespace et le dernier commit dans Argo CD. Remplacer gitops-dev par le namespace indiqué dans l’alerte.

```bash
ns=gitops-dev
kubectl -n "$ns" get deploy,pod,svc,endpointslice
kubectl -n "$ns" describe deployment api
kubectl -n "$ns" get events --sort-by=.lastTimestamp | tail -20
kubectl -n "$ns" logs -l app=api --since=10m --prefix --tail=80
kubectl -n argocd get applications
```

1. Si la cible manque, contrôler les endpoints prêts, le port http, le ServiceMonitor et la règle réseau depuis monitoring. Vérifier la disponibilité de Prometheus avant d’attribuer la panne à Express.
2. Pour une hausse des 5xx, ouvrir le panneau Grafana du namespace. Suivre les journaux Loki de la période, filtrer le correlationId et ouvrir traceId dans Tempo. Repérer la durée de l’insertion SQL et l’état de PostgreSQL. Éviter de copier des données personnelles dans le ticket.
3. En cas de régression, suspendre la promotion et proposer dans GitOps le retour aux deux digests signés précédents après contrôle de compatibilité du schéma Prisma. Conserver le PVC et les migrations existantes. Si la migration est incompatible, demander une correction compatible au responsable API.
4. Vérifier Synced et Healthy, tester /api/health puis /api/projects. Confirmer que les cibles répondent et que le ratio dépasse 99 % pendant cinq minutes avec trafic. Documenter la durée, la cause et la révision rétablie.

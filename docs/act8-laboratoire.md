# Activité 8 sur Ubuntu Server

## 1. Vérifier la capacité du serveur

Exécuter dans la session SSH de la VM Ubuntu qui héberge K3s. Garder le namespace `portfolio` de l’activité 7 intact.

```bash
export KUBECONFIG="$HOME/.kube/portfolio-lab"
kubectl config current-context
kubectl get nodes -o wide
kubectl top nodes
kubectl get pods -A
helm list -A
df -h /
free -h
docker system df
systemctl is-active jenkins
curl -fsS https://192.168.199.166:8443/api/v2.0/health
```

Le serveur attendu est ubuntu-server. Si le disque approche de sa limite ou si le nœud signale DiskPressure, augmenter la capacité avant de lancer la supervision. Ne pas supprimer les volumes de PostgreSQL ou de Harbor. La CI hébergée teste déjà Helm et Kustomize. Il est inutile de cumuler leurs environnements de démonstration et les trois environnements Argo CD sur la petite VM.

## 2. Préparer les accès privés

Depuis le répertoire personnel, cloner une seule fois la branche de travail.

```bash
cd ~
git clone --branch act8 --single-branch https://github.com/MaramMiadi/mini-cv.git mini-cv-act8
cd ~/mini-cv-act8
helm lint chart --strict
kubectl get storageclass
kubectl get crd certificates.cert-manager.io
```

Dans Harbor, vérifier que le robot de déploiement ne possède que Pull sur le projet portfolio. Le robot Jenkins est distinct. Le certificat du registre doit être reconnu par K3s sur chaque nœud. Le fichier cosign.pub doit provenir de la paire de clés utilisée par Jenkins. L’activité 5 utilisait une identité de CI qui ne remplace pas cette paire. Ne jamais envoyer de mot de passe, de kubeconfig ou de clé privée dans le chat ou dans le dépôt.

```bash
bash scripts/act8/bootstrap.sh "$HOME/cosign.pub" "$HOME/harbor-certs/ca.crt"
kubectl get clusterpolicy portfolio-signatures
kubectl -n argocd get applications
```

Le tag bootstrap est provisoire. Sans première livraison, les applications peuvent rester en échec. Contrôler Q204 avec le tag réel d’une copie non signée du projet unsigned-test. Un échec de connexion ou un tag introuvable ne valide pas Q204.

## 3. Suivre la livraison dans Jenkins

Le job lit le dépôt GitOps public par HTTPS. Le poste Windows publie les commits dans `MaramMiadi/devsecops-portfolio-gitops`. Laisser les droits GitHub hors de Jenkins et réserver le contrôleur aux utilisateurs autorisés.

1. Attendre la ligne `Publication attendue` dans le build courant. Télécharger depuis ses artefacts les fichiers `dev.base`, `dev.patch`, `api.digest` et `frontend.digest` dans un dossier réservé à ce build.
2. Dans Git Bash, ouvrir une copie propre du dépôt GitOps sur `main`. Vérifier que `git remote get-url origin` désigne le dépôt GitOps. Adapter le dossier et l’environnement dans le bloc ci-dessous.

```bash
env=dev
proof="$HOME/Downloads/livraison-3"
git pull --ff-only origin main &&
test -z "$(git status --porcelain)" &&
test "$(git rev-parse HEAD)" = "$(cat "$proof/$env.base")" &&
git apply --check "$proof/$env.patch" &&
git apply --index "$proof/$env.patch" &&
git diff --cached
```

3. Contrôler que seul `overlays/<environnement>/kustomization.yaml` change. Comparer les deux digests au build et vérifier le rendu avec `kubectl kustomize "overlays/$env"`. Si le patch est vide, vérifier que le rendu correspond déjà aux images du build et laisser Jenkins poursuivre. En cas d’écart, arrêter la promotion.
4. Après revue, exécuter `git commit -m "Promotion $env depuis Jenkins"` puis `git push origin HEAD:main`. Ne pas forcer le push. Jenkins attend le contenu exact de la proposition, puis la synchronisation Argo CD et les deux déploiements.
5. Reprendre avec les artefacts `staging.base` et `staging.patch` du même build quand Jenkins les publie. Attendre la réussite de k6 avant de procéder de même pour `production`. En cas d’expiration du kubeconfig, renouveler `lab-read` selon le README.

Configurer le job et les identifiants décrits dans le [README](../README.md). L’agent doit pouvoir joindre Harbor, GitHub et le serveur de l’API Kubernetes. Pour chaque environnement, attendre la migration et les deux Deployments avant de comparer les références.

```bash
kubectl -n argocd get applications -o custom-columns='APP:.metadata.name,REV:.status.sync.revision,SYNC:.status.sync.status,HEALTH:.status.health.status'
for env in dev staging production; do
  echo "$env"
  kubectl -n "gitops-$env" get deploy api frontend -o custom-columns='APP:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image'
done
```

Comparer les trois lignes API entre elles puis les trois lignes frontend entre elles. Pour Q210, lancer une seconde livraison après un changement de code de l’API. Vérifier que le digest API a changé et que le nouveau digest est identique dans les trois environnements. En cas d’échec du test k6 en staging, vérifier que le commit de production n’a pas changé.

## 4. Captures à conserver

| Question | Preuve attendue |
|---|---|
| 204 | Refus signé par la policy portfolio-signatures avec motif explicite de signature manquante |
| 210, 214, 217 | Révision et références Harbor complètes avant et après livraison |
| 216 | Vue Jenkins des étapes jusqu’à la promotion, sans panneau d’identifiants |
| 218 | Historique de synchronisation Argo CD avec le Job migrate réussi |

Pour diagnostiquer une synchronisation, ouvrir les événements du namespace concerné. Un Job réussi disparaît après le hook. L’historique de la dernière opération Argo CD garde son résultat jusqu’à la synchronisation suivante.

```bash
kubectl -n gitops-dev get events --sort-by=.lastTimestamp | tail -20
kubectl -n argocd get application portfolio-dev -o json |
  jq '.status.operationState.syncResult.resources[] | select(.kind=="Job") | {name,hookPhase,message}'
```

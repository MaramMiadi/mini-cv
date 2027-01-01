# Mini-CV · Activité 8 — Livraison GitOps et observabilité

**Maram Miadi · Q190 à Q242** · [Code act8](https://github.com/MaramMiadi/mini-cv/tree/act8) · [État désiré](https://github.com/MaramMiadi/devsecops-portfolio-gitops) · [Workflow](.github/workflows/act8.yml)

Le [workflow du 29 décembre](https://github.com/MaramMiadi/mini-cv/actions/runs/52507500803) a réussi sur le commit 7b76f88. Le [guide Ubuntu](docs/act8-laboratoire.md) détaille les validations restantes sur Harbor et Jenkins.

Le [premier essai sur K3s](https://github.com/MaramMiadi/mini-cv/actions/runs/52503513414) a validé le cycle Helm, DEV, le remplacement d’un Pod et les seuils k6 sur STAGING. Les [cinq contrôles CI](https://github.com/MaramMiadi/mini-cv/actions/runs/52503513454) ont réussi. Les captures ci-dessous reproduisent les sorties du runner Ubuntu 24.04, conservées dans [evidence/act8](evidence/act8). Les tests locaux de cette CI utilisent des images importées dans containerd. La livraison signée dépend du réseau privé du laboratoire.

## 36 · Helm, Q190 à Q195

La VM Ubuntu de l’activité 7 possède déjà Helm 4.3.3 installé avec `sudo snap install helm --classic`. Vérifier avec `helm version`. Le [chart](chart) contient Chart.yaml, [values.yaml](chart/values.yaml), lab.yaml et templates/. Le fichier [apps.yaml](chart/templates/apps.yaml) génère les deux Deployments et les Services. Les autres modèles gèrent PostgreSQL, le PVC, les accès réseau, le compte de service, Traefik et le certificat. Le Secret db-credentials est créé au préalable hors du chart.

| Paramètre | Valeur par défaut |
|---|---|
| frontend.image et api.image | 192.168.199.166:8443/portfolio/frontend et /api |
| frontend.tag et api.tag | v1 |
| replicas.frontend et replicas.api | 1 chacun |
| ingress | Traefik sur helm.portfolio.local |
| resources | 100m et 192 Mi demandés, 1 CPU et 512 Mi maximum par application |

```bash
helm lint chart --strict
source scripts/act8/prepare.sh
prepare portfolio-helm
helm install portfolio chart -n portfolio-helm -f chart/lab.yaml --wait --timeout 5m
```

Avec cert-manager et les images locales act8 déjà importées, le [script exécuté](scripts/act8/lab.sh) lance ces commandes dans un namespace neuf. Helm signale uniquement une recommandation d’icône. L’API a redémarré deux fois avant de devenir prête.

![Q191 · Un chart vérifié sans échec](evidence/act8/lint.png)
![Q193 · Installation et trois Pods prêts](evidence/act8/install.png)

Q194 modifie une copie de values.yaml pour passer les deux applications à deux réplicas. PostgreSQL reste à un seul exemplaire. Q195 rétablit la configuration initiale en créant la révision 3.

```bash
mkdir -p reports
sed -e 's/^  frontend: 1$/  frontend: 2/' -e 's/^  api: 1$/  api: 2/' chart/values.yaml > reports/values.yaml
helm upgrade portfolio chart -n portfolio-helm -f reports/values.yaml -f chart/lab.yaml --wait
kubectl -n portfolio-helm get pods
helm rollback portfolio 1 -n portfolio-helm --wait
helm history portfolio -n portfolio-helm
```

![Q194 · Cinq Pods après la mise à jour](evidence/act8/upgrade.png)
![Q195 · Historique et retour à la révision 1](evidence/act8/history.png)

## 37 · Kustomize, Q196 à Q200

La [base commune](k8s/base) définit les ressources. Chaque répertoire sous [overlays](k8s/overlays) possède son kustomization.yaml. Les nombres ci-dessous sont les valeurs initiales et le minimum de l’HPA pour l’API.

| Répertoire | Frontend / API | API_URL |
|---|---|---|
| dev/ | 1 / 1 | http://api.portfolio-dev.svc.cluster.local:4000 |
| staging/ | 2 / 2 | http://api.portfolio-staging.svc.cluster.local:4000 |
| prod/ | 3 / 3 | http://api.portfolio-prod.svc.cluster.local:4000 |

```bash
source scripts/act8/prepare.sh
prepare portfolio-dev
(cd k8s && kubectl apply -k overlays/dev)
kubectl -n portfolio-dev get pods,svc
```

![Q199 · Déploiement DEV sur K3s](evidence/act8/dev.png)

Helm rend des modèles à partir de valeurs et garde un historique des releases. Kustomize applique des différences à du YAML Kubernetes existant. Le chart sert ici aux essais de rollback et les overlays permettent de relire précisément les écarts entre environnements dans Git.

## 38 à 40 · Harbor, admission et Argo CD, Q201 à Q215

Le [second dépôt](https://github.com/MaramMiadi/devsecops-portfolio-gitops/tree/main) sépare la configuration du code. Sa [base](gitops/base) et les [trois overlays](gitops/overlays) sont également conservés ici comme point de départ. Argo CD suit uniquement le second dépôt. Les images de l’API, du frontend et du Job proviennent de Harbor après transformation Kustomize. Le tag temporaire bootstrap attend la première livraison signée. Le nombre de réplicas reste sous le contrôle de Git dans ces namespaces.

```mermaid
flowchart TD
  J[Jenkins] --> H[Harbor et signatures]
  J --> G[Dépôt GitOps]
  G --> A[Argo CD ApplicationSet]
  A --> D[gitops-dev]
  A --> S[gitops-staging]
  A --> P[gitops-production]
  H --> K[Kyverno vérifie les images]
  K --> D
  K --> S
  K --> P
```

### Q202 — Accès au registre privé

Les comptes deploy et deploy1 sont actifs. La capture montre une permission chacun. Ouvrir le détail du compte choisi et vérifier que sa seule permission est **Pull Repository**. Le robot github-actions reste réservé à la publication.

![Robots du projet privé portfolio](evidence/act8/q202-harbor.webp)

Le [script de connexion](scripts/act8/harbor-read.sh) utilise un dossier Docker temporaire et demande le secret au terminal. Depuis la racine du dépôt sur Ubuntu, garder la variable exportée pour la suite du bootstrap. Sans cette variable, le compte par défaut reste deploy.

```bash
export KUBECONFIG="$HOME/.kube/portfolio-lab"
export HARBOR_ROBOT=deploy1
bash scripts/act8/harbor-read.sh
kubectl -n gitops-dev get secret harbor-read
```

**Q201–202 — Téléchargement vérifié sur ubuntu-server.** Avant l’activation de Kyverno, le Pod de test a demandé à K3s de récupérer l’image privée de l’API de la release v1.0.0 avec le Secret `harbor-read` dans DEV.

```bash
kubectl -n gitops-dev run harbor-test \
  --image=192.168.199.166:8443/portfolio/api@sha256:32bb76d46a2880a7afe509610f08d21a9d00b5cd6dd8bd3845abece5b3b24d44 \
  --image-pull-policy=Always --restart=Never \
  --overrides='{"spec":{"imagePullSecrets":[{"name":"harbor-read"}]}}' \
  --command -- node --version
kubectl -n gitops-dev wait --for=jsonpath='{.status.phase}'=Succeeded pod/harbor-test --timeout=120s
kubectl -n gitops-dev get pod harbor-test
kubectl -n gitops-dev describe pod harbor-test | tail -15
kubectl -n gitops-dev logs harbor-test
```

Le kubelet a confirmé le téléchargement de 149 561 959 octets en 2,317 s. Le Pod a terminé en état `Completed` avec zéro redémarrage et a affiché `v22.24.0`. La commande lance uniquement Node.js pour vérifier l’image. Le contrôle de signature à l’admission fait l’objet des Q203–204.

**Q203–204 — Contrôle d’admission seul.** Le chart 3.9.2 installe Kyverno 1.19.2. [Kyverno 1.20](https://kyverno.io/docs/installation/upgrading/) ne fait plus respecter les ClusterPolicy. Le mode ci-dessous installe Kyverno sans Argo CD et prépare les accès au registre dans kyverno et gitops-dev. La règle couvre aussi staging et production. Le passage de toutes les autorités via global.caCertificates.data a dépassé la limite de 1 Mio du Secret Helm. Sur cette VM mono-nœud, le script monte le fichier public Ubuntu + Harbor depuis `/etc/rancher/k3s/portfolio-kyverno-ca.crt` via hostPath et utilise ghcr.io. Pour plusieurs nœuds, prévoir le même fichier sur chacun. Pour réutiliser le chart déjà téléchargé, exporter `KYVERNO_CHART=$HOME/helm-charts/kyverno-3.9.2.tgz` avant le lancement. La clé publique du laboratoire doit correspondre à la clé utilisée pour signer les nouvelles images. La signature OIDC de la release v1.0.0 ne suffit pas pour cette règle.

```bash
export KUBECONFIG="$HOME/.kube/portfolio-lab"
export HARBOR_ROBOT=deploy1
bash scripts/act8/bootstrap.sh "$HOME/cosign-act8/cosign.pub" "$HOME/harbor-certs/ca.crt" --kyverno-only
kubectl -n kyverno get pods
# Choisir un tag existant dans portfolio/unsigned-test
bash scripts/act8/rejection.sh 52154714410-3-frontend
```

**Q203 — État sur Ubuntu Server le 30 décembre 2026.** Helm a déployé la révision 2 du chart 3.9.2. Les quatre contrôleurs étaient Running et la ClusterPolicy `portfolio-signatures` indiquait `ADMISSION=true` et `READY=True`.

**Q204 — Refus observé dans gitops-dev.** Le [test](scripts/act8/rejection.sh) utilise `--dry-run=server`. Le serveur a soumis la demande au webhook sans créer de Pod. Extrait du journal `reports/rejection.log` du laboratoire, affiché une seule fois.

```text
Error from server: admission webhook "mutate.kyverno.svc-fail" denied the request:

resource Pod/gitops-dev/unsigned-check was blocked due to the following policies

portfolio-signatures:
  require-cosign: 'failed to verify image 192.168.199.166:8443/portfolio/unsigned-test:52154714410-3-frontend: .attestors[0].entries[0].keys: no signatures found'
```

![Kyverno refuse le Pod unsigned-check dans gitops-dev pour absence de signature](evidence/act8/q204-kyverno.webp)

La règle `require-cosign` a refusé l’image faute de signature. Il reste à vérifier l’admission d’une image signée avec la clé du laboratoire.

**Q205–207 — Déploiement sur la VM Ubuntu.** Les sept Pods Argo CD étaient Running. La [configuration DEV du dépôt GitOps](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/d2bc13a) référence les images Harbor de la release v1.0.0 par digest. Après vérification des signatures GitHub Actions avec `--new-bundle-format=true`, chaque digest a reçu une signature locale avec `--new-bundle-format=false`. Kyverno a accepté les deux images en simulation côté serveur. Le [script de synchronisation](https://github.com/MaramMiadi/devsecops-portfolio-gitops/blob/9e8caf5/lab/sync.sh) a créé le Secret PostgreSQL et l’ApplicationSet limité à DEV.

```bash
cd ~/portfolio-gitops
export KUBECONFIG="$HOME/.kube/portfolio-lab"
bash lab/sync.sh check && bash lab/sync.sh dev
```

**Q208 — Avant et après sur le même cluster.** À la révision `9e8caf5`, le frontend avait deux réplicas prêts. L’API et PostgreSQL en avaient un chacun.

![Q207 et Q208 avant le changement, DEV Synced et Healthy avec deux réplicas frontend](evidence/act8/q207-ubuntu.webp)

Le [commit 8d1f5a3](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/8d1f5a3) ramène le frontend DEV à un réplica sans changer les images. Après le push, `git pull --ff-only origin main` puis `bash lab/observe-dev.sh` ont permis de suivre Argo CD sans forcer la synchronisation.

| Heure UTC | Révision | Synchronisation | Santé | Frontend prêt/désiré |
|---|---|---|---|---|
| 14:06:05 | 9e8caf5 | Synced | Healthy | 2/2 |
| 14:06:11 | 8d1f5a3 | OutOfSync | Healthy | 2/2 |
| 14:06:24 | 8d1f5a3 | Synced | Healthy | 1/1 |

Les 13 secondes séparent les premières observations des états OutOfSync et Synced pour la nouvelle révision. Le délai total depuis le push n’a pas été mesuré.

![Q208 après le changement, Argo CD réconcilie automatiquement DEV](evidence/act8/q208-ubuntu.webp)

**Q209 — Correction automatique sur la VM.** Depuis `~/mini-cv-act8`, le [test](scripts/act8/self-heal.sh) lancé avec `bash scripts/act8/self-heal.sh` a porté manuellement la consigne du frontend de un à deux réplicas. À 14:13:58 UTC, Argo CD indiquait `OutOfSync / Progressing`. Au relevé suivant, à 14:14:04 UTC, la consigne était revenue à un, avec un réplica disponible et l’état `Synced / Healthy`. La révision GitOps est restée `8d1f5a3` avant et après le test. Cette fois, Argo CD a corrigé une modification du cluster sans nouveau commit.

![Q209 sur Ubuntu, correction du frontend à révision Git inchangée](evidence/act8/q209-ubuntu.webp)

**Q210 — Nouvelle version de l’API en DEV.** Sur Ubuntu, `bash scripts/act8/api-candidate.sh` a construit l’API du commit [ae288a3](https://github.com/MaramMiadi/mini-cv/commit/ae288a3) et publié l’image dans Harbor. Le [script](scripts/act8/api-candidate.sh) a vérifié la signature Cosign (entrée Rekor 4654711087) et Kyverno a accepté le Pod en simulation.

Le [commit GitOps dff88f8](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/dff88f813a8e5548604c9ababc88ac51ccbdaaeb) a remplacé uniquement le digest de l’API DEV, de `32bb76d4…` à `0010f7b2…`. Après `bash lab/sync.sh dev` dans le dépôt GitOps, Argo CD est passé par `OutOfSync` puis a affiché `Synced / Healthy` à cette révision. Le nouveau Pod API était prêt (1/1, zéro redémarrage). Le frontend et la base ont conservé leurs Pods.

```bash
kubectl -n gitops-dev get pods
kubectl -n gitops-dev get deployment api -o jsonpath='{.spec.template.spec.containers[0].image}'
# 192.168.199.166:8443/portfolio/api@sha256:0010f7b2e7062871647341a755cf7aba924da2416939ed553b243b76d5c2e6b6
```

![Q210 sur Ubuntu, révision Argo CD, nouveau Pod et digest de l’API DEV](evidence/act8/q210-ubuntu.webp)

**Q211–213 — Promotion de DEV vers STAGING sur Ubuntu.** Le [commit d81d5a6](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/d81d5a6) reprend les deux digests de DEV sans reconstruction. L’overlay STAGING demande deux réplicas pour chaque service applicatif. Harbor a d’abord refusé à Kyverno la lecture de la signature du frontend. Après actualisation de `harbor-read` dans les namespaces `kyverno` et `gitops-staging`, la simulation d’admission a réussi. Une nouvelle synchronisation sans suppression a rétabli l’application.

```bash
kubectl -n argocd get applications
kubectl -n gitops-staging get pods,deployments
```

Les deux applications sont `Synced / Healthy`. En STAGING, les deux Pods API, les deux Pods frontend et le Pod PostgreSQL sont prêts, sans redémarrage.

![Q212 sur Ubuntu, DEV et STAGING synchronisés après la reprise](evidence/act8/q212-staging.webp)

**Contrôle avant PRODUCTION (Q214, Q240–242).** Depuis le dépôt mini-cv, lancer `bash scripts/act8/gate.sh --lab` avec le clone GitOps à jour dans `~/portfolio-gitops`. Le script compare les digests DEV et STAGING et vérifie la révision Argo CD avant et après le [test k6](monitoring/staging.js). Trois utilisateurs interrogent `/api/projects` pendant 30 secondes via un transfert de port vers un Pod API. Le test exige moins de 1 % d’erreurs HTTP, plus de 99 % de contrôles réussis et un p95 inférieur à 500 ms. Seule une réussite produit `reports/k6.passed`. La vérification des trois environnements nécessite ensuite le déploiement de PRODUCTION.


### Q213 à Q215 · Les trois applications sur la VM Ubuntu

Après le test k6, la [promotion en production](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/08daa51) a repris les images de STAGING sans les reconstruire. Les Deployments des trois namespaces utilisaient les mêmes références Harbor pour chaque composant.

| Composant | Digest commun à DEV, STAGING et PRODUCTION |
|---|---|
| API | `sha256:0010f7b2e7062871647341a755cf7aba924da2416939ed553b243b76d5c2e6b6` |
| Frontend | `sha256:e21f16a136169b6e4b46b5872b73dba7359bb2734d8a377c3a11db1cc852b8a5` |

Sur les deux cœurs de la VM, quatre Pods de production attendaient du CPU. Le [correctif d2ac766](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/d2ac766) a ramené la réservation par Pod applicatif de 100 à 25 mCPU. Les sept Pods de production sont passés en Running. Les réservations du nœud atteignaient alors 75 %.

**Avant la reprise de DEV.** L’[ApplicationSet portfolio](https://github.com/MaramMiadi/devsecops-portfolio-gitops/blob/d2ac766/lab/applications.yaml) a généré les trois applications. DEV restait disponible avec son ancien frontend, mais Argo CD signalait un écart avec Git.

![Q215 — Applications Argo CD, STAGING et PRODUCTION synchronisés, DEV en écart](evidence/act8/q215-applications.webp)

**Après la reprise de DEV.** Le Job de migration a terminé après actualisation de l’accès Harbor. Kyverno recevait encore une erreur 401 à la lecture de la signature du frontend. Après actualisation de `harbor-read` dans `kyverno` et `gitops-dev`, le test d’admission a réussi. La synchronisation manuelle de DEV a abouti avec la vérification Cosign active.

![DEV à la révision d2ac766, 18 ressources synchronisées et aucun écart](evidence/act8/q215-dev-synced.webp)

Résultat final de `kubectl get applications -n argocd` sur la VM

```text
NAME                   SYNC STATUS   HEALTH STATUS
portfolio-dev          Synced        Healthy
portfolio-production   Synced        Healthy
portfolio-staging      Synced        Healthy
```

**Préparation sur la VM uniquement.** Vérifier la mémoire et le disque disponibles avant de cumuler les trois bases, Argo CD et la supervision. Prérequis du laboratoire Ubuntu 26 avec K3s, cert-manager, le profil portfolio-db de l’activité 7, le certificat CA de Harbor reconnu par Docker et containerd, et la clé publique correspondant à la clé de signature Jenkins. Conserver la clé privée dans Jenkins. Le [script](scripts/act8/bootstrap.sh) demande le mot de passe du robot de lecture sélectionné au terminal. Chaque namespace reçoit harbor-read et un mot de passe PostgreSQL distinct. La [policy Kyverno](delivery/verify.yaml) reçoit uniquement la clé publique et utilise la copie du Secret de lecture dans kyverno.

```bash
export KUBECONFIG="$HOME/.kube/portfolio-lab"
free -h
df -h /
kubectl get nodes
export HARBOR_ROBOT=deploy1
bash scripts/act8/bootstrap.sh "$HOME/cosign-act8/cosign.pub" "$HOME/harbor-certs/ca.crt"
kubectl -n argocd get applications
# Utiliser ce tag seulement s’il existe encore dans le dépôt unsigned-test.
bash scripts/act8/rejection.sh 52154714410-3-frontend
```

Le [test K3s sur GitHub](https://github.com/MaramMiadi/mini-cv/actions/runs/52505735527/job/162438757795) a synchronisé les trois applications et ramené le frontend DEV de deux réplicas à un en cinq secondes après une modification manuelle. La [révision GitOps suivante](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/e83741d) passe la consigne DEV à deux. La CI substitue les images locales aux références Harbor et utilise le profil du runner.

**Q207 et Q215 en CI.** Les trois applications générées par l’ApplicationSet sont Synced et Healthy.

![Applications Argo CD](evidence/act8/applications.png)

**Q208.** Ces relevés proviennent de deux clusters CI successifs. Ils montrent les états avant et après le commit, sans mesurer le délai de propagation sur un cluster permanent. Les blocs du premier relevé correspondent à DEV, STAGING puis PRODUCTION. La supervision a ensuite échoué sur ce premier essai. Le second confirme le passage de 1/1 à 2/2 en DEV à la révision e83741d.

![Avant, un frontend DEV](evidence/act8/argo-before.png)
![Après, deux frontends DEV](evidence/act8/revision.png)

**Q209 en CI.** Argo CD corrige la modification manuelle entre les relevés à 14 et 19 secondes.

![Retour à la consigne Git](evidence/act8/healing.png)

Le [test](scripts/act8/rejection.sh) échoue si le refus vient de TLS ou du registre. Q205–207 et Q211–215 utilisent un [ApplicationSet](delivery/applications.yaml) avec synchronisation automatique, self-healing et conservation des ressources retirées de Git. Chaque environnement possède ses propres Services, base et hôte. Pour reproduire le passage historique de un à deux en Q208, adapter la cible si DEV compte déjà deux réplicas. Depuis un clone propre du **second dépôt** après la première livraison, relever le nombre initial, enregistrer la modification puis attendre Synced et Healthy à la nouvelle révision avant Q209.

```bash
kubectl -n gitops-dev get deploy frontend
yq -i '(.replicas[] | select(.name == "frontend")).count = 2' overlays/dev/kustomization.yaml
git add overlays/dev/kustomization.yaml
git commit -m "Q208: scale DEV frontend to two replicas"
git push origin main
kubectl -n argocd get applications -w
# Après synchronisation, arrêter la surveillance avec Ctrl+C.
kubectl -n gitops-dev get deploy frontend
# De retour dans mini-cv
bash scripts/act8/self-heal.sh
```

Q210 et Q213–214 se contrôlent avec les révisions et les images des Deployments. Le pipeline exige pour chaque service le même digest signé de DEV à PRODUCTION. Les noms de tags seuls ne prouvent pas cette égalité.

```bash
for env in dev staging production; do
  kubectl -n "gitops-$env" get deploy api frontend -o custom-columns='NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image'
done
```

## 41 · Jenkins, Q216 à Q218

Le premier build a publié les deux images signées dans Harbor. GitHub a ensuite refusé la connexion SSH lors du clonage du dépôt GitOps (`Permission denied (publickey)`). Aucune promotion de ce build n’a atteint DEV.

![Build 1 de livraison-act8, de la récupération des sources au blocage GitOps](evidence/act8/q216-jenkins.webp)

### Résultats du job livraison-act8

Le build nº 1 (`85a228d`) a archivé pour chaque image un digest, la sortie JSON de la vérification Cosign et un inventaire SPDX 2.3. Les digests des fichiers et ceux des rapports Cosign concordent.

| Image | Digest abrégé | Paquets recensés par Syft | Index Rekor |
|---|---|---:|---:|
| API | `14099e06f1ab…` | 229 | 4693204919 |
| Frontend | `2427da8f6f31…` | 92 | 4693208923 |

Le build nº 2 (`20414fc`) a chargé la clé ED25519 de l’agent. GitHub a refusé la lecture de `main` dès le contrôle SSH. Le job s’est arrêté en 18,4 secondes avant de construire de nouvelles images. Le dépôt GitOps ne contenait aucune clé de déploiement lors du contrôle.

Sur une copie de la révision GitOps `d2ac766`, j’ai remplacé les deux digests par ceux du build nº 1 et exécuté `kubectl kustomize` pour chaque environnement. Les [résultats détaillés](evidence/act8/q216-218.txt) confirment que le Job de migration utilise la même image que l’API et que les neuf ressources référencent `harbor-read`. Les deux Deployments prévoient chacun une réplique en DEV, deux en STAGING et trois en PRODUCTION. Ce rendu local ne valide ni l’admission Kyverno ni la synchronisation par Argo CD. Le test k6 de Q242 porte sur une livraison antérieure.

### Configuration et reprise

Le build nº 5 a vérifié les signatures et publié son patch DEV dans les artefacts. Le poste Windows a transmis [036d080](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/036d080167f6d81b60b358d402bb8a85e597814b) à GitHub. Jenkins a reconnu le contenu attendu. Argo CD indiquait encore `Synced / Healthy` pour `d2ac766`, avec un dernier contrôle à 12 h 49 UTC et un contrôleur en attente. La nouvelle révision DEV restait à valider.

Pour ce laboratoire, le contrôle préalable refuse les états Argo CD dont la dernière réconciliation remonte à 15 minutes ou plus. Vérifier `kubectl -n argocd get pods` et les événements du contrôleur avant une nouvelle livraison. L'étape de promotion exige en plus la révision Git exacte et les deux images attendues.

Depuis le commit `8260644`, **Accès GitOps** vérifie la lecture HTTPS de la branche `main` et les trois applications Argo CD. Jenkins publie les modifications proposées dans les artefacts du build. L’opérateur les vérifie et les publie depuis Windows avec son propre accès Git. Aucune clé GitHub en écriture n’est transmise au job. Voir la [procédure de promotion](docs/act8-laboratoire.md#3-suivre-la-livraison-dans-jenkins).

**Agent sur la VM du laboratoire.** Créer un agent permanent entrant nommé et étiqueté `portfolio-lab`, avec un seul exécuteur, en mode exclusif. Utiliser `/var/lib/jenkins-agent/portfolio-lab` comme racine. Après la préparation des outils sous le compte `jenkins`, lancer `bash scripts/act8/jenkins-agent.sh` depuis le dépôt sur Ubuntu en tant qu’opérateur. Copier uniquement la valeur qui suit `-secret` depuis la fiche du nœud et la coller à l’invite masquée. Ne jamais inclure la commande de connexion dans les captures.

Le [service de l’agent](scripts/act8/jenkins-agent.sh) utilise WebSocket sur la boucle locale, un compte distinct `portfolio-ci` et un fichier secret accessible à root, transmis par systemd. Le service utilise [la clé publique SSH de GitHub](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints). L’accès au démon Docker partagé donne des [privilèges équivalents à root](https://docs.docker.com/engine/install/linux-postinstall/). Limiter ce laboratoire aux jobs de confiance. Pour isoler le contrôleur, utiliser une machine séparée. Contrôler `systemctl is-active portfolio-lab-agent` et l’état en ligne dans Jenkins avant le premier build.

Configurer le job Pipeline depuis SCM sur act8, chemin [delivery/Jenkinsfile](delivery/Jenkinsfile). Le Jenkinsfile historique demeure à la racine. Réserver le job à une branche de confiance relue et à un agent Linux isolé portant le label portfolio-lab. Installer Git, Node 22, Docker, Gitleaks, Semgrep, Trivy, Syft, Cosign, crane, kubectl, jq, yq v4 et vérifier l’accès HTTPS à GitHub.

Sur la VM Ubuntu x86_64, le [script de préparation](scripts/act8/jenkins-tools.sh) installe Gitleaks, Trivy, Syft, crane et yq dans le compte de service après vérification SHA-256. Il réutilise l’image locale Semgrep par identifiant et monte uniquement le répertoire applicatif en lecture seule. Exécuter depuis la racine du dépôt sur l’agent Jenkins de laboratoire.

```bash
sudo -H -u jenkins bash -s < scripts/act8/jenkins-tools.sh
df -h /
```

Les versions affichées contrôlent les outils de l’agent. Avant d’autoriser l’écriture GitOps, rétablir l’authentification Jenkins et restreindre les droits de configuration et d’exécution du job. Vérifier ensuite l’accès au dépôt et la validité du kubeconfig.

| Identifiant Jenkins | Usage |
|---|---|
| harbor-write | Robot Pull et Push pour les seuls dépôts du projet |
| cosign-key, cosign-pub, cosign-password | Fichiers de signature, de vérification et phrase secrète |
| lab-read | Kubeconfig limité à la lecture des Applications et des workloads et à la création de pods/portforward en staging |

**Préparer le fichier secret `lab-read` sur Ubuntu.** Exécuter `bash scripts/act8/lab-read.sh` depuis la racine du dépôt avec le compte opérateur. Le [script](scripts/act8/lab-read.sh) applique les [rôles du laboratoire](delivery/lab-read.yaml) puis crée `~/.kube/jenkins-act8.conf` hors du dépôt. Il demande un jeton de huit heures et affiche son échéance UTC. Après expiration, relancer le script et remplacer le fichier dans Jenkins. Ne jamais importer le fichier administrateur `portfolio-lab` dans Jenkins.

Le compte lit les trois Applications et suit les Deployments api et frontend. En STAGING, il peut aussi consulter le Service api, lire les Pods et ouvrir un transfert de port vers les Pods du namespace pour k6. Le script teste les accès et vérifie le refus de lecture des Secrets et de modification du Deployment api dans les quatre namespaces. Ces tests concernent le kubeconfig. Le compte système Jenkins ayant accès à Docker, réserver cet agent aux jobs de confiance.

Les tests frontend et API utilisent une base éphémère pour l’API. Les scans précèdent la publication. Syft génère les SBOM SPDX. Le [script de signature](scripts/act8/sign.sh) pousse un candidat pour obtenir le digest du registre, signe et vérifie ce digest, puis publie le tag de release. La [promotion](scripts/act8/promote.sh) attend la bonne révision, Synced, Healthy et les deux digests déployés. Le [Job Prisma](gitops/base/migrate.yaml) est un hook Sync en vague 1, après PostgreSQL et avant les applications en vague 2. Un échec interrompt la livraison. La publication Git est manuelle. Jenkins vérifie automatiquement que le commit a le parent prévu et reproduit exactement le contenu préparé avant de contrôler Argo CD. Le [test local](scripts/act8/test-promotion.sh) couvre la publication conforme, le contenu déjà présent, le refus d’un changement inattendu et le blocage de la production si le résultat k6 vise une autre révision.

## 42 à 44 · Métriques, traces et journaux, Q219 à Q233

```bash
bash scripts/act8/monitor.sh
kubectl -n monitoring port-forward svc/lab-grafana 3001:80
```

Le rendu Helm local a réussi avec kube-prometheus-stack 96.11.2, Loki 7.8.0, Alloy 1.17.0 et Tempo 1.24.4. Ce dernier chart est déprécié. Loki utilise un PVC de 1 Gi pour /var/loki. Le cluster CI est temporaire. Ouvrir Grafana sur http://localhost:3001 avec le compte local du laboratoire. Le [dashboard](monitoring/dashboard.json) regroupe CPU, mémoire, Pods actifs, redémarrages, débit, erreurs, latence p95, disponibilité et journaux. Le [ServiceMonitor](monitoring/rules.yaml) interroge le port http des Services API toutes les 15 secondes. Le [middleware](nextjs-cv/api/src/metrics.js) exclut les probes et /metrics. Extrait de [STAGING](evidence/act8/metrics.log) après k6.

```text
portfolio_requests_total 90
portfolio_errors_total 0
portfolio_duration_seconds_count 90
```

**Q221, Q223 et Q224.** [Prometheus](evidence/act8/prometheus.log) a relevé 29 requêtes sur le Pod API de DEV au moment de la collecte. La capture montre les premiers points sur une fenêtre de dix minutes. Ce test bref ne permet pas de conclure sur la disponibilité à long terme.

![Grafana, ressources K3s et métriques HTTP](evidence/act8/dashboard.png)

Q225 · Le [test de remplacement](scripts/act8/replace.sh) a supprimé le Pod API DEV terminé par 58j8l. Son remplaçant gl9qf était prêt avec zéro redémarrage. Un Pod recréé change de nom, son compteur de redémarrages repart de zéro. Une baisse très brève peut échapper à la collecte.

![Q225 · Remplacement sur K3s](evidence/act8/replacement.png)

Pour Q226–233, l’Ingress GitOps envoie exactement /api/contact à [Next.js](nextjs-cv/app/api/contact/route.ts). Next.js génère un correlationId et propage le contexte W3C vers [Express](nextjs-cv/api/src/telemetry.js). Le span INSERT contact_messages encadre l’appel Prisma vers PostgreSQL. Tempo reçoit les traces OTLP HTTP et [Alloy](monitoring/alloy.yaml) transfère les journaux à Loki. Les identifiants individuels restent hors des labels Prometheus.

Dans Grafana, sélectionner un point du graphe HTTP puis les logs du namespace. Filtrer le champ correlationId de la réponse et ouvrir le lien traceId vers Tempo. Pour produire une requête sur le cluster de test, utiliser un port-forward vers le frontend DEV puis, depuis un deuxième terminal Ubuntu, envoyer le message fictif suivant.

```bash
kubectl -n gitops-dev port-forward svc/frontend 13000:3000
# Deuxième terminal
curl -i http://localhost:13000/api/contact -H 'Content-Type: application/json' \
  -d '{"name":"Test Portfolio","email":"test@example.org","message":"Exercice de corrélation locale"}'
```

### Q230 et Q233 — Suivre un envoi du formulaire

Dans la fenêtre du graphique HTTP, le filtre Loki retrouve deux [entrées](evidence/act8/loki.log) portant le même correlationId, 12bec258-3475-4f07-b8a0-40911d29032d. Express a répondu HTTP 201 en 55 ms. La métrique agrège les requêtes, le journal identifie celle du formulaire.

![Grafana et Loki, deux lignes pour la requête](evidence/act8/correlation.png)

Le traceId b6e70acc92cc565e4f5536d69e420287 relie ces lignes à [la trace Tempo](evidence/act8/tempo.log). Le span INSERT contact_messages mesure l’appel Prisma depuis Express. La durée totale côté Next.js inclut aussi l’appel HTTP vers l’API. La CI a ouvert la trace avec son identifiant.

![Trace Next.js, Express et PostgreSQL](evidence/act8/trace.png)

## 45 · Disponibilité et alertes, Q234 à Q237

Le **SLI** mesure la fraction de réponses sans erreur serveur sur cinq minutes, soit 1 − débit des 5xx / débit des requêtes. Le **SLO** fixe l’objectif interne à 99 % ou plus sur cette fenêtre. Un **SLA** formaliserait un engagement contractuel avec des conséquences en cas de manquement. Ce laboratoire ne définit aucun SLA.

Sans trafic, le ratio est indéfini. Une [règle distincte](monitoring/rules.yaml) détecte la perte de toutes les cibles pendant trois minutes. PortfolioAvailabilityLow se déclenche après deux minutes sous l’objectif. L’annotation runbook_url pointe vers le [guide de diagnostic](docs/runbook-availability.md).

## 46 · Contrôles HTTP et performance, Q238 à Q242

Q238–239 · [Next.js](nextjs-cv/next.config.ts) désactive X-Powered-By et fixe nosniff, DENY et une politique CSP. Le [contrôle statique](scripts/act8/headers.mjs) compare les deux révisions de configuration et confirme [les changements](evidence/act8/headers.log). Le [comparateur hors ligne](scripts/act8/compare-reports.py) accepte deux exports JSON du même site. Aucun constat ZAP avant/après n’est attesté. L’intégration DAST reste ouverte.

Q240–242 · Le [test k6](monitoring/staging.js) utilise l’image grafana/k6:1.4.2. Trois utilisateurs virtuels interrogent /api/projects durant 30 secondes. Le [contrôle Jenkins](scripts/act8/gate.sh) bloque la production si le p95 atteint 500 ms, si le taux d’échecs atteint 1 % ou si les vérifications réussies ne dépassent pas 99 %.

### Test sur la VM Ubuntu du laboratoire

La commande `bash scripts/act8/gate.sh --lab` a validé la [révision STAGING d81d5a6](https://github.com/MaramMiadi/devsecops-portfolio-gitops/commit/d81d5a63a197e4751f6cdc434426eb05f55aa290). Les digests de l’API et du frontend étaient identiques en DEV et STAGING avant et après le test.

| Mesure sur 30 secondes | Résultat | Seuil |
|---|---:|---:|
| Contrôles réussis | 90/90 (100 %) | > 99 % |
| Échecs HTTP | 0/90 (0 %) | < 1 % |
| Latence p95 | 36,76 ms | < 500 ms |

Avec trois utilisateurs virtuels, la latence moyenne atteint 11,73 ms et le débit 2,95 requêtes/s. Ce lancement manuel vérifie les seuils. L’exécution automatique dans Jenkins reste à confirmer pour Q241.

![Q240 à Q242 — Seuils k6 et contrôle des images sur STAGING](evidence/act8/q242-staging.webp)

### Test en CI

| STAGING sur K3s temporaire | Mesure |
|---|---:|
| Vérifications réussies | 90/90 |
| Échecs HTTP | 0 % |
| Latence p95 | 2,81 ms |
| Débit | 2,99 req/s |

![Q242 · Résultat k6](evidence/act8/k6.png)

[Sortie complète](evidence/act8/k6.log). La mesure passe par un port-forward vers un Pod de staging et ne mesure ni le temps TLS de Traefik ni la capacité maximale du système.

---

# Mini-CV · Activité 7 — Déployer et sécuriser le portfolio sur K3s

**Maram Miadi · Q136 à Q189 · [branche act7](https://github.com/MaramMiadi/mini-cv/tree/act7)**

Le [workflow](.github/workflows/act7.yml) sépare sept expériences sur Ubuntu 24.04. Chaque job dispose de son propre serveur temporaire. On peut ainsi remplacer Flannel par Cilium sans interrompre le portfolio et tester indépendamment les refus de Kyverno et de Pod Security. Les captures de terminal affichent les journaux réels des jobs. Les [premiers résultats](https://github.com/MaramMiadi/mini-cv/actions/runs/52243054856) couvrent Vagrant, Hubble, Trivy et Falco.

| Expérience | Ressources à consulter |
|---|---|
| Déployer et tester le portfolio | [Manifests](k8s/base) · [Déploiement](scripts/act7/deploy.sh) · [Tests](scripts/act7/tests.sh) |
| Recréer une VM | [Installation de Vagrant sous Ubuntu](scripts/act7/setup-vagrant.sh) · [Cycle complet](scripts/act7/vm.sh) |
| Examiner les refus | [Admission Kubernetes](https://github.com/MaramMiadi/mini-cv/actions/runs/52282685111/job/161686572301) · [Cilium](scripts/act7/hubble.sh) |
| Vérifier les secrets et les alertes | [Rotation](scripts/act7/secrets.sh) · [Trivy](scripts/act7/audit.sh) · [Falco](scripts/act7/falco.sh) |

Les scripts supposent un nœud de laboratoire distinct pour chaque expérience. Les jobs Ubuntu fournissent Bash, jq, Docker et Helm. Pour les scripts qui téléchargent des outils dans un répertoire temporaire, définir `export RUNNER_TEMP=$(mktemp -d)` hors GitHub Actions. La VM Vagrant sert à vérifier la reconstruction du serveur. Les tests applicatifs ont leur propre cluster.

Le [déploiement vérifié](https://github.com/MaramMiadi/mini-cv/actions/runs/52283879678/job/161690464948) présente trois Pods prêts (1/1), sans redémarrage. La base démarre avant les migrations Prisma.

## 26 · Du serveur Ubuntu au portfolio

**Q136 et Q137 — Installation et vérification.** Sur un serveur Ubuntu dédié et vierge, depuis la racine du dépôt, avec sudo, Ansible, Helm, kubectl, OpenSSL et curl disponibles, exécuter les commandes suivantes dans la même session Bash. Le [script](scripts/act7/cluster.sh) initialise K3s avec le rôle Ansible et copie la configuration du cluster dans un fichier privé. Ne pas versionner ce fichier.

~~~bash
mkdir -p "$HOME/.kube"
export KUBECONFIG="$HOME/.kube/portfolio-lab"
bash scripts/act7/cluster.sh
kubectl get nodes
kubectl get pods -A
~~~

**Q137 — Vérification sur la VM Ubuntu 26.04.1 LTS.** Le nœud `ubuntu-server` est `Ready` sous K3s `v1.36.5+k3s1`. Traefik expose les ports 80 et 443 sur `192.168.199.166`. Cette capture précède la création du namespace `portfolio`.

~~~bash
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl get pods -A
sudo k3s kubectl get svc -A
sudo k3s kubectl get namespaces
~~~

![Q137 — Cluster K3s local avant déploiement du portfolio](evidence/act7/q137-ubuntu26.webp)

![Nœud et Pods système après déploiement sur Ubuntu 24.04 dans GitHub Actions](evidence/act7/nodes.png)

**Q138 à Q142 — Déploiement.** Le [namespace portfolio](k8s/base/namespace-portfolio.yaml) regroupe les composants ci-dessous. Le [script de déploiement](scripts/act7/deploy.sh) construit les images Docker locales, les importe dans containerd sur le nœud unique puis applique [Kustomize](k8s/base/kustomization.yaml). Les deux images locales utilisent `imagePullPolicy: Never`. Sur plusieurs nœuds, il faudrait les distribuer à chacun ou passer par un registre.

| Application | Manifest | Service interne |
|---|---|---|
| Next.js | [Deployment frontend](k8s/base/deployment-frontend.yaml) | [frontend:3000](k8s/base/service-frontend.yaml) |
| Express | [Deployment api](k8s/base/deployment-api.yaml) | [api:4000](k8s/base/service-api.yaml) |
| PostgreSQL 16 | [Deployment db](k8s/base/deployment-db.yaml) | [db:5432](k8s/base/service-db.yaml) |

~~~bash
bash scripts/act7/deploy.sh
kubectl -n portfolio get pods
kubectl -n portfolio get svc
kubectl -n portfolio get configmap,pvc,ingress,certificate,hpa
~~~

![Inventaire du namespace, services et ports](evidence/act7/portfolio.png)

**Q143 — Next.js interroge Express.** Le nom `api` est résolu par le DNS du cluster depuis le Pod frontend. Le navigateur n’a pas besoin de connaître cette adresse interne. Pour isoler la communication entre services, on exécute aussi une requête depuis le conteneur Next.js.

~~~bash
kubectl -n portfolio exec deploy/frontend -- node -e \
  'fetch(process.env.API_URL+"/api/projects").then(r=>r.json()).then(a=>console.log(a.map(p=>p.name)))'
~~~

![Projets reçus dans le Pod frontend](evidence/act7/projects.png)
La [page de détail](nextjs-cv/app/projects/[slug]/page.tsx) demande les projets à chaque consultation avec `cache: "no-store"`. La réponse contient Mini CV, Portfolio Next.js et Pipeline Jenkins. La fiche ci-dessous correspond au premier projet.

![Fiche Mini CV dans Chrome en CI](evidence/act7/project.png)

## 27 · Recréer le cluster avec Ansible

**Q144 à Q146.** Le [Vagrantfile](lab/Vagrantfile) réserve 2 vCPU et 3 Gio. Le [playbook](ansible/k3s.yml) appelle le [rôle K3s](ansible/roles/k3s/tasks/main.yml). Le rôle démarre Docker, installe K3s `v1.35.12+k3s1` si son unité est absente et attend que le nœud soit prêt.

~~~mermaid
flowchart TD
  V[Vagrant sur libvirt] --> U[VM Ubuntu 24.04]
  U --> S[SSH et copie du playbook]
  S --> A[Ansible local]
  A --> D[Docker]
  A --> K[K3s et containerd]
  K --> T[Contrôle du nœud Ready]
~~~

Sur un hôte KVM équipé de Vagrant et du plugin libvirt, `bash scripts/act7/vm.sh` effectue ce cycle depuis une copie neuve. Il refuse un répertoire `lab/.vagrant` préexistant. La destruction concerne uniquement la VM jetable du TP.

~~~bash
cd lab
vagrant up --provider=libvirt
vagrant ssh -c 'docker --version; sudo k3s kubectl get nodes'
vagrant destroy -f
vagrant up --provider=libvirt
vagrant ssh -c 'docker --version; sudo k3s kubectl get nodes'
~~~

Les deux passages ont produit `ok=7 changed=3 failed=0`. Docker 29.1.3 et le nœud `portfolio-k3s Ready` sont présents après reconstruction. Le [job Vagrant](https://github.com/MaramMiadi/mini-cv/actions/runs/52243054856) détruit aussi la seconde VM en fin de test.

![Deux installations du nœud K3s](evidence/act7/vm.png)

## 28 et 29 · Configuration, données et HTTPS

**Q147 à Q149.** Le [ConfigMap](k8s/base/configmap-portfolio.yaml) fournit `API_URL=http://api:4000` et `NODE_ENV=production` aux deux Deployments. Seuls Express et PostgreSQL reçoivent le mot de passe par `secretKeyRef`. Express construit `DATABASE_URL` avec cette variable. Le script crée le Secret une seule fois pour préserver l’accès à la base.

~~~bash
kubectl -n portfolio get configmap
if ! kubectl -n portfolio get secret db-credentials >/dev/null 2>&1; then
  openssl rand -hex 24 | tr -d '\n' | kubectl -n portfolio create secret generic db-credentials --from-file=password=/dev/stdin
fi
~~~

**Q150 — Persistance.** Le [PVC db](k8s/base/persistentvolumeclaim-db.yaml) est monté dans `/var/lib/postgresql/data`. Le [test](scripts/act7/tests.sh) insère un identifiant aléatoire, supprime seulement le Pod PostgreSQL, vérifie le changement de nom du Pod et relit la ligne par SQL avant de la nettoyer. Le PVC de 2 Gio est resté Bound et la même ligne a été retrouvée après le passage de `db-57594498c5-nsvsj` à `db-57594498c5-cwhbp`. Cette vérification couvre le remplacement du Pod sur le même nœud.

~~~bash
kubectl -n portfolio get pvc
bash scripts/act7/tests.sh
~~~

![Persistance SQL et contrôles d’accès](evidence/act7/tests.png)

**Q151 à Q155 — Accès local.** L’[Ingress Traefik](k8s/base/ingress-portfolio.yaml) dirige `/api` vers Express et `/` vers Next.js. Le préfixe le plus précis gagne. Le [certificat](k8s/base/certificate-portfolio.yaml) émis par l’[Issuer autosigné](k8s/base/issuer-local.yaml) couvre `portfolio.local` et alimente le Secret TLS `portfolio-tls`.

~~~bash
helm repo add jetstack https://charts.jetstack.io
helm upgrade --install cert-manager jetstack/cert-manager -n cert-manager --create-namespace --set crds.enabled=true --wait
kubectl -n portfolio get certificate
kubectl -n portfolio wait certificate/portfolio --for=condition=Ready --timeout=120s
IP_DU_NOEUD=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
curl --cacert reports/portfolio.crt --resolve "portfolio.local:443:$IP_DU_NOEUD" https://portfolio.local/api/health
~~~

Pour la commande curl, définir `IP_DU_NOEUD` avec l’adresse interne du serveur. Le [test Chrome](scripts/act7/browser.py) associe le nom à l’IP du nœud et limite l’exception de confiance à la clé publique du certificat du labo. Curl vérifie le certificat avec `--cacert`.

#### Q152 et Q155 — Accès depuis le PC Windows

Sur le PC physique, le nom `portfolio.local` pointe vers le nœud K3s grâce à cette entrée dans `C:\Windows\System32\drivers\etc\hosts`.

~~~text
192.168.199.166 portfolio.local
~~~

Chrome affiche le portfolio à l’adresse `https://portfolio.local`. L’avertissement « Not secure » reste visible. Le certificat autosigné est prêt dans Kubernetes, mais cette capture ne démontre pas que Chrome lui fait confiance. Sur la VM, le test HTTPS ci-dessus a réussi en fournissant explicitement le certificat à curl.

![Portfolio accessible en HTTPS depuis Windows avec avertissement de Chrome](evidence/act7/q152-155-windows.webp)

Sur le même hôte, Traefik dirige `/api/health` vers le Service `api` sur le port 4000. Depuis Windows, Express a répondu avec `"status":"ok"` et `"service":"devsecops-api"` le 28 décembre 2026 à 19 h 04 UTC. Cette route sert aussi aux sondes de l’API (Q156 à Q158).

![Q152 et Q156 — Réponse JSON de l’API sur https://portfolio.local/api/health depuis Windows](evidence/act7/q152-api-windows.webp)

Le certificat `portfolio` affiche `Ready=True` et cible `portfolio-tls`. Le contrôle HTTPS renvoie `status=ok` et `service=devsecops-api`. L’inventaire de Q142 montre le certificat et les ports 80 et 443.

#### Validation sur la VM Ubuntu 26.04.1 le 28 décembre 2026

La reprise avec `bash scripts/act7/deploy.sh --resume` au commit `2737db2` a validé les trois Deployments. Deux Pods API, un Pod frontend et un Pod PostgreSQL étaient prêts, avec zéro redémarrage. Le PVC de 2 Gi est resté lié. Le HPA indiquait 1 % de CPU pour une cible de 70 % et des bornes de 1 à 5 réplicas.

Extraits de la sortie sur le serveur (Q142, Q143, Q152 et Q155)

~~~text
service/api        ClusterIP   10.43.123.19    <none>        4000/TCP   10m
service/db         ClusterIP   10.43.120.180   <none>        5432/TCP   26m
service/frontend   ClusterIP   10.43.106.24    <none>        3000/TCP   10m

ingress.networking.k8s.io/portfolio   traefik   portfolio.local   192.168.199.166   80, 443   10m
certificate.cert-manager.io/portfolio   True    portfolio-tls   10m

{"status":"ok","service":"devsecops-api","timestamp":"2026-12-28T18:55:42.756Z"}
[ 'Mini CV', 'Portfolio Next.js', 'Pipeline Jenkins' ]
~~~

La réponse JSON provient de la requête HTTPS vers `/api/health` via Traefik. La liste des projets provient d’une seconde requête lancée dans le Pod frontend vers `http://api:4000/api/projects` via le Service Kubernetes.

#### Captures du navigateur en CI

![Accueil via Traefik en CI](evidence/act7/home.png)
![Réponse HTTPS de l’API en CI](evidence/act7/https.png)

## 30 · Santé et disponibilité

**Q156 à Q160.** Le [Deployment API](k8s/base/deployment-api.yaml) utilise `GET /api/health` sur le port 4000. La sonde de démarrage laisse jusqu’à 36 essais espacés de 5 s. La readiness retire du Service une instance indisponible. La liveness provoque son redémarrage après trois échecs consécutifs à 20 s d’intervalle. La route vérifie le processus et la lecture du fichier projeté quand il existe. La persistance SQL est testée séparément.

Chaque conteneur applicatif demande 100 mCPU et 192 Mio et accepte au maximum 1 CPU et 512 Mio. Le [HPA](k8s/base/horizontalpodautoscaler-api.yaml) vise 70 % de la demande CPU moyenne avec 1 à 5 réplicas. La première lecture peut afficher `<unknown>` pendant la collecte des métriques. Après 32 secondes, la charge relevée était de 5 % pour une cible de 70 %, avec un seul réplica.

~~~bash
kubectl -n portfolio describe pod -l app=api
kubectl -n portfolio get hpa
~~~

![Sondes et ressources de l’API](evidence/act7/probes.png)
![Mesure CPU après initialisation](evidence/act7/hpa.png)

## 31 · Identité et sécurité des Pods

**Q161 à Q164.** Le [RoleBinding](k8s/base/rolebinding-portfolio.yaml) associe le [ServiceAccount](k8s/base/serviceaccount-portfolio.yaml) au [Role](k8s/base/role-portfolio.yaml). Le seul droit ajouté permet de lire le ConfigMap nommé `portfolio`. Les conteneurs consomment les valeurs injectées par Kubernetes et ne montent pas automatiquement le jeton du compte.

~~~bash
sa=system:serviceaccount:portfolio:portfolio
kubectl -n portfolio auth can-i get configmap/portfolio --as="$sa"  # yes
kubectl -n portfolio auth can-i list secrets --as="$sa"            # no
kubectl -n portfolio auth can-i delete pods --as="$sa"             # no
~~~

**Q165 et Q166.** Les trois Deployments fixent `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]` et `seccompProfile.type: RuntimeDefault`. Les UID sont 1001 pour Next.js, 1000 pour Express et 70 pour PostgreSQL. Les [labels du namespace](k8s/base/namespace-portfolio.yaml) combinent `pod-security.kubernetes.io/warn: baseline` et `pod-security.kubernetes.io/enforce: restricted`.

~~~bash
kubectl -n portfolio run rejected --image=busybox:1.37 --dry-run=server
~~~

Le serveur a renvoyé `pods "rejected" is forbidden: violates PodSecurity "restricted:latest"`. Ce Pod ne définit notamment ni le profil seccomp ni la suppression des capacités. [Résultats RBAC et refus complet](evidence/act7/tests.log).

## 32 · Flux réseau

**Q167 à Q169.** La politique [deny-all](k8s/base/networkpolicy-deny-all.yaml) isole les Pods dans les deux sens. Les exceptions [frontend](k8s/base/networkpolicy-frontend.yaml), [API](k8s/base/networkpolicy-api.yaml) et [PostgreSQL](k8s/base/networkpolicy-db.yaml) limitent les échanges applicatifs à Next.js vers Express sur TCP 4000 et Express vers PostgreSQL sur TCP 5432. Les règles laissent entrer Traefik pour les deux routes publiques et permettent la résolution DNS vers CoreDNS pour les deux clients.

Le [test réseau](scripts/act7/tests.sh) cible la même IP de Service depuis le frontend et un [Pod visiteur](k8s/tests/visitor.yaml). Le frontend reçoit HTTP 200 et le visiteur reçoit `ECONNREFUSED`. Le test échoue si le visiteur ouvre une connexion TCP. Voir la [sortie complète](evidence/act7/tests.log).

**Q170 — Cilium et Hubble.** Sur un autre serveur vierge, configurer `KUBECONFIG` comme en Q136 puis exécuter les commandes suivantes. Le premier script désactive Flannel et le contrôleur réseau K3s. Le second installe Cilium et Hubble puis applique la [politique HTTP](k8s/cilium.yaml).

~~~bash
bash scripts/act7/cluster.sh hubble
bash scripts/act7/hubble.sh
kubectl -n kube-system exec ds/cilium -c cilium-agent -- hubble observe --namespace flows --last 30
~~~

Le même client reçoit 200 pour `GET /health` et 403 pour `GET /private`. Hubble enregistre la seconde requête en `DROPPED`. [Flux complets avec les chemins HTTP](evidence/act7/flows.log).

![Observation Hubble](evidence/act7/flows.png)

## 33 · Policy as Code

**Q171 à Q176.** Sur un cluster de test neuf avec Helm et jq, `bash scripts/act7/admission.sh` installe Kyverno et vérifie le [Deployment conforme](k8s/base/deployment-api.yaml) avant les contre-exemples. La [ClusterPolicy](k8s/policies/guardrails.yaml) impose quatre conditions à chaque conteneur. Le [script](scripts/act7/admission.sh) modifie un critère à la fois et soumet le résultat avec `--dry-run=server`. Aucun conteneur non conforme n’est lancé.

| Test | Modification refusée |
|---|---|
| Q172 | Image `nginx:latest` |
| [Q173](evidence/act7/privileged.log) | `privileged: true` |
| [Q174](evidence/act7/root.log) | `runAsNonRoot: false` |
| [Q175](evidence/act7/resources.log) | Suppression des demandes et limites CPU et mémoire |

Extrait du refus pour l’image : `resource Deployment/portfolio/api was blocked due to the following policies`, puis `portfolio-guardrails` et `rule autogen-require-hardened-pods failed at path /image/`.

![Refus du Deployment par Kyverno](evidence/act7/latest.png)

**Q177.** Kyverno décrit la forme attendue directement en YAML et génère la règle pour le Deployment. Gatekeeper sépare le [modèle Rego](k8s/policies/template.yaml), qui inspecte le suffixe de l’image, de la [contrainte](k8s/policies/constraint.yaml), qui choisit les ressources ciblées. Le test Gatekeeper utilise `portfolio-opa` pour identifier sans ambiguïté le contrôleur à l’origine du refus.

Gatekeeper a renvoyé `[version-required] Forbidden latest tag: nginx`.

![Refus par Gatekeeper](evidence/act7/gatekeeper.png)

## 34 · Gestion et rotation des secrets

**Q178 à Q182.** Dans un laboratoire neuf, après le déploiement de Q142, définir `export RUNNER_TEMP=$(mktemp -d)` et lancer `bash scripts/act7/secrets.sh` avec Helm, AWS CLI et OpenSSL. Le [script](scripts/act7/secrets.sh) utilise Vault en mode développement, en mémoire et en HTTP, uniquement dans le cluster éphémère. Un jeton de lecture limité au chemin `secret/data/portfolio/api` expire après 30 minutes. Les [SecretStore et ExternalSecret](k8s/secrets/external.yaml) alimentent deux Secrets distincts.

| Source | Secret cible | Contrôle |
|---|---|---|
| Vault KV v2 | `api-vault` | [Montage en lecture seule](k8s/secrets/patch.yaml) dans Express et rafraîchissement ESO toutes les 10 s |
| [Floci](k8s/secrets/eso.yaml) sur le port 4566 | `floci-demo` | Comparaison avec la valeur fictive attendue, sans compte AWS |

Les [deux sources](https://github.com/MaramMiadi/mini-cv/actions/runs/52283879678/job/161690464721) affichent `SecretSynced=True`. Floci tourne dans Docker sur l’adresse du pont `cni0` du nœud K3s. Le script substitue cette adresse dans les valeurs Helm d’ESO. Il faut conserver le réseau Flannel pour cette expérience. Les identifiants AWS sont fictifs.

~~~bash
bash scripts/act7/secrets.sh
kubectl -n portfolio get secretstore,externalsecret
kubectl -n portfolio get sealedsecret
kubectl -n portfolio get secret api-vault floci-demo sealed-demo
~~~

**Q183 et Q184.** Le [SealedSecret chiffré](k8s/secrets/sealed-demo.yaml) est lié au contrôleur du laboratoire, au nom et au namespace. Sur un nouveau cluster il faut le régénérer avec `kubeseal`. Gitleaks a signalé le texte chiffré dans spec.encryptedData.token. La [dérogation](.gitleaksignore) cible seulement la ligne 9 du commit ccec3be. Les modifications futures restent analysées. Le script remplace aussi la valeur Vault, puis lit `secretGeneration` sur [la route de santé Express](nextjs-cv/api/src/server.js). Le passage de 1 à 2 montre que le processus a relu le fichier mis à jour sans afficher sa valeur.

![Synchronisation et changement de génération](evidence/act7/rotation.png)

| Solution | Ce que l’on conserve | Compromis |
|---|---|---|
| Secret Kubernetes | Valeur encodée en base64 dans l’objet | Simple, mais il faut contrôler les accès et le chiffrement au repos. |
| Vault et ESO | Source centrale et référence Git | Rotation automatique, avec un opérateur et une authentification à maintenir. |
| Sealed Secrets | Document chiffré dans Git | Adapté à GitOps, mais la restauration dépend de la clé privée du contrôleur. |

## 35 · Sécurité continue

**Q185 à Q187.** Le [scénario Trivy](scripts/act7/audit.sh) installe Trivy Operator sur un cluster dédié et cible le namespace `portfolio` avec un témoin Nginx. Ces chiffres concernent cette image de test. L’analyse statique porte sur les vrais manifests du portfolio.

~~~bash
export RUNNER_TEMP=$(mktemp -d)
bash scripts/act7/audit.sh
kubectl get vulnerabilityreports -A
~~~

Le [rapport](evidence/act7/vulnerabilities.log) pour `library/nginx:stable-alpine` compte 19 entrées de gravité inconnue, dont `CVE-2026-124747` pour BusyBox. Une gravité inconnue mérite une vérification avant de conclure sur le risque. Trivy a également signalé 16 occurrences sur les [manifests](evidence/act7/config.log) et 16 sur la [configuration du cluster de test](evidence/act7/cluster.log).

![Rapport de vulnérabilités Trivy](evidence/act7/vulnerabilities.png)

**Q188 et Q189.** Le [scénario Falco](scripts/act7/falco.sh) installe le moteur eBPF moderne et une [règle de démonstration](k8s/falco.yaml). Elle repère un shell qui exécute le marqueur dans un conteneur jetable.

~~~bash
bash scripts/act7/falco.sh
kubectl exec demo -- sh -c 'echo portfolio-lab-marker'
kubectl logs -n falco ds/falco -c falco --since=2m | grep 'Portfolio Lab Shell'
~~~

[Alerte enregistrée](evidence/act7/alert.log) le 28 décembre 2026 à 06:54 UTC : `Notice Portfolio demo shell (process=sh container=01570fe65024)` dans le Pod `demo`.

![Détection Falco](evidence/act7/alert.png)

---

# Mini-CV · Activité 6 — Cloud local et infrastructure automatisée

**Maram Miadi · Q106 à Q135 · branche [act6](https://github.com/MaramMiadi/mini-cv/tree/act6)**

Le formulaire du portfolio enregistre un contact dans PostgreSQL puis publie une notification dans SQS. Floci émule les services AWS sur le port 4566. Terraform et Ansible permettent de reconstruire un serveur de démonstration et de vérifier son contenu par HTTP.

[Cloud local](https://github.com/MaramMiadi/mini-cv/blob/act6/README.md#cloud-local) · [Terraform](https://github.com/MaramMiadi/mini-cv/blob/act6/README.md#terraform) · [État et sécurité](https://github.com/MaramMiadi/mini-cv/blob/act6/README.md#état-et-sécurité) · [Reconstruction](https://github.com/MaramMiadi/mini-cv/blob/act6/README.md#reconstruction) · [Activité 5](https://github.com/MaramMiadi/mini-cv/blob/act6/README.md#devsecops-portfolio---maram-miadi)

Les essais ont tourné dans des machines Ubuntu 24.04 éphémères de GitHub Actions, avec Docker et des identifiants fictifs. Les captures montrent les journaux des jobs ouverts dans un terminal Xterm par le [script de capture](scripts/act6/capture.sh). Les artefacts contiennent aussi les journaux complets. [Premier essai avec erreur volontaire](https://github.com/MaramMiadi/mini-cv/actions/runs/52239284975) · [Validation après correction](https://github.com/MaramMiadi/mini-cv/actions/runs/52240219605).

## Cloud local

### Q106 — Démarrer Floci

Depuis la racine du dépôt, sous Bash Linux x86_64, installer Docker, AWS CLI v2, jq, curl, zip et unzip. Utiliser une machine de test isolée. Pour la Lambda de Q112, Floci crée un conteneur à partir du socket Docker. Ce montage donne accès au démon Docker de la machine. L'omettre ainsi que les options réseau pour les exercices sans Lambda.

```bash
docker network create floci-lab
docker run -d --name floci -p 127.0.0.1:4566:4566 \
  --network floci-lab -e FLOCI_SERVICES_DOCKER_NETWORK=floci-lab \
  -v /var/run/docker.sock:/var/run/docker.sock floci/floci:2.7.0
docker ps --filter name=floci
```

Le conteneur `floci` est passé à `Up Less than a second (health: starting)` avec `127.0.0.1:4566->4566/tcp`. Le test STS suivant confirme que le service répond.

![Q106 — Image, état et port Docker](evidence/act6/docker.png)

### Q107 — Profil local

Le [script du profil](scripts/act6/env.sh) exécute l'équivalent de `aws configure --profile floci` avec les valeurs `test`, `test` et `us-east-1`. Il isole les fichiers AWS dans `.act6/`. Les parenthèses limitent ces variables au sous-shell.

```bash
(
  source scripts/act6/env.sh
  aws --profile floci --endpoint-url http://localhost:4566 sts get-caller-identity
)
```

STS renvoie le compte fictif `000000000000` et l'ARN `arn:aws:iam::000000000000:root`.

### Q108 à Q113 — Manipuler les services

Exécuter les deux scripts dans l'ordre. [cloud.sh](scripts/act6/cloud.sh) contrôle les réponses de chaque service. [lambda.sh](scripts/act6/lambda.sh) prépare l'archive et valide le JSON d'invocation.

```bash
bash scripts/act6/cloud.sh
bash scripts/act6/lambda.sh
```

**Q108 et Q109.** Voici les commandes S3 pour refaire le transfert séparément. `localaws` ajoute le profil et l'endpoint de Q107 à chaque commande.

```bash
(
  source scripts/act6/env.sh
  name="portfolio-demo-$(date +%s)-$$"
  localaws s3 mb "s3://$name"
  echo "Portfolio Activity 6" > .act6/source.txt
  localaws s3 cp .act6/source.txt "s3://$name/contact.txt"
  localaws s3 cp "s3://$name/contact.txt" .act6/copy.txt
  cmp .act6/{source,copy}.txt && sha256sum .act6/{source,copy}.txt
)
```

Résultat du premier essai — `make_bucket: portfolio-demo-1798439163-2251`. Les deux fichiers de 21 octets ont la même empreinte SHA-256. Le suffixe change à chaque exécution.

| Question | Opération | Résultat contrôlé |
|---|---|---|
| Q110 | SQS, création de file, envoi et lecture longue | Message reçu exactement égal à `Bonjour Floci` |
| Q111 | DynamoDB, clé texte `id`, trois écritures puis lecture cohérente | `Ansible`, `Docker` et `Terraform` |
| Q112 | [Lambda Node.js 22](scripts/act6/index.js), gestionnaire `index.handler` | `statusCode=200` et `body="Bonjour Floci"` |
| Q113 | Secrets Manager, création puis relecture d'une valeur fictive | Égalité contrôlée sans imprimer la valeur dans le journal |

![Q107 à Q111 et Q113 — Résultats AWS CLI](evidence/act6/cloud.png)
![Q112 — Invocation Lambda](evidence/act6/lambda.png)

### Q114 — De la requête Express à SQS

```mermaid
sequenceDiagram
    participant C as Client
    participant E as Express
    participant P as PostgreSQL
    participant S as Floci SQS
    C->>E: POST /api/contact
    E->>P: Enregistrer via Prisma
    P-->>E: Identifiant
    E->>S: contact.saved et identifiant
    E-->>C: HTTP 201
```

Le [module de notification](nextjs-cv/api/src/notify.js) envoie uniquement le type d'événement et l'identifiant. Le nom, l'adresse électronique et le message restent dans PostgreSQL. Sans `FLOCI_ENDPOINT`, l'envoi est désactivé. Une panne SQS après l'insertion ne doit pas conduire à créer le contact en double. Cette version ne garantit pas la retransmission des notifications perdues.

Le [test d'intégration](nextjs-cv/api/tests/floci.test.js) vérifie le statut 201, compare le contenu de la file à `{"event":"contact.saved","id":1}` pour le premier contact, puis acquitte le message.

![Q114 — Création du contact et lecture SQS](evidence/act6/contact.png)

### Q115 et Q116 — Compose et GitHub Actions

Le [complément Compose](nextjs-cv/floci.yml) ajoute Floci au réseau du portfolio. Le service `queue-init` crée la file `contact` avant le démarrage de l'API. Libérer le port 4566 avant de changer de méthode. La suppression du conteneur de démonstration sans volume efface ses données. Terminer les essais Terraform avant de le supprimer.

```bash
# Seulement pour le conteneur jetable de Q106
docker rm -f floci
docker network rm floci-lab
# Pour une base neuve. Réutiliser le mot de passe existant si la base existe.
export POSTGRES_PASSWORD="$(openssl rand -hex 24)"
docker compose -f nextjs-cv/docker-compose.yml -f nextjs-cv/floci.yml up -d --build
docker compose -f nextjs-cv/docker-compose.yml -f nextjs-cv/floci.yml ps -a
```

Dans le [workflow Activity 6](.github/workflows/act6.yml), le job `integration` utilise Floci et PostgreSQL comme services. Il installe les dépendances, génère le client Prisma, applique les migrations et lance Vitest sous Node.js 22. Aucun compte AWS n'est requis.

### Q117 — Quel environnement choisir ?

| Critère | Floci | LocalStack | AWS réel |
|---|---|---|---|
| Licence | MIT | Conditions de l'édition et de l'abonnement, dont une offre Hobby non commerciale | Contrat de services AWS |
| Services | S3, SQS, DynamoDB, Lambda, STS, Secrets Manager et KMS utilisés ici | Catalogue AWS émulé selon l'offre | Services disponibles dans la région choisie |
| Fidélité | Pratique pour tester les appels locaux | Comportement à vérifier par API et version | Référence pour IAM, quotas, réseau et performances |
| Coût | Calcul et stockage de la machine | Machine et éventuelle licence | Facturation selon les ressources et l'usage |
| CI | Docker sans compte AWS | Vérifier les droits CI et le jeton de l'offre | Compte isolé, rôle temporaire, budget et nettoyage |

Sources — [Licence Floci](https://github.com/floci-io/floci/blob/main/LICENSE), [Docker et Floci](https://floci.io/floci/configuration/docker/), [licences LocalStack](https://docs.localstack.cloud/aws/licensing/), [tarification AWS](https://aws.amazon.com/pricing/).

## Terraform

### Q118 et Q119 — Installation et fichiers

```bash
export PATH="$HOME/.local/bin:$PATH"
bash scripts/act6/install.sh terraform
terraform version
```

Le [script d'installation](scripts/act6/install.sh) vérifie la somme SHA-256 de l'archive avant extraction. La version utilisée est Terraform 1.14.5.

![Q118 — Version Linux amd64](evidence/act6/version.png)

| Fichier | Rôle |
|---|---|
| [providers.tf](infra/providers.tf) | Provider AWS 5.x, endpoints locaux S3, SQS, STS, DynamoDB et KMS, backend S3 |
| [main.tf](infra/main.tf) | Appel du module portfolio |
| [variables.tf](infra/variables.tf) | Restriction aux trois environnements et à l'endpoint local |
| [outputs.tf](infra/outputs.tf) | Nom du bucket créé |
| [Module portfolio](infra/modules/portfolio/main.tf) | Bucket, protection des accès publics, file SQS, clé KMS et table DynamoDB |

### Q120 à Q123 — Planifier, créer, contrôler et détruire

Avec une instance Floci neuve et le port 4566 disponible pour elle, exécuter `bash scripts/act6/iac.sh terraform dev`. Ce [script](scripts/act6/iac.sh) inclut le test concurrent de Q128. Il refuse un bucket applicatif déjà présent. Pour étudier les étapes manuellement, utiliser cette variante sur une autre instance vierge, sans le test de verrou.

```bash
(
  set -euo pipefail
  source scripts/act6/env.sh
  localaws s3 mb s3://portfolio-tf-state
  localaws s3api put-bucket-versioning --bucket portfolio-tf-state \
    --versioning-configuration Status=Enabled
  cd infra
  terraform init -reconfigure -backend-config=key=terraform/dev/terraform.tfstate
  terraform fmt -recursive
  terraform validate
  terraform plan -var-file=dev.tfvars -out=run.tfplan
  terraform apply run.tfplan
  localaws s3api list-buckets --query 'Buckets[].Name'
  localaws sqs get-queue-url --queue-name portfolio-dev
  localaws dynamodb describe-table --table-name portfolio-dev --query 'Table.TableStatus'
  terraform destroy -var-file=dev.tfvars
  terraform state list
)
```

**Résultats en CI.** Q120 — `validate` réussit et le plan annonce 5 créations. Q121 — `Apply complete! Resources: 5 added, 0 changed, 0 destroyed.` Q122 — S3 contient `portfolio-dev`, SQS renvoie `http://localhost:4566/000000000000/portfolio-dev` et DynamoDB répond `ACTIVE`. Q123 — `Destroy complete! Resources: 6 destroyed.` La sixième ressource est la sonde temporaire ajoutée en Q128. Le state ne référence plus aucune ressource. Le bucket du backend reste disponible jusqu’à l’arrêt du laboratoire.

![Q120 à Q123 — Terraform et contrôles AWS CLI](evidence/act6/summary.png)

## État et sécurité

### Q124 et Q125 — Un module, trois environnements

Le même module reçoit `environment` depuis [dev.tfvars](infra/dev.tfvars), [staging.tfvars](infra/staging.tfvars) ou [prod.tfvars](infra/prod.tfvars). La commande `bash scripts/act6/iac.sh terraform staging` utilise les noms `portfolio-staging` et la clé `terraform/staging/terraform.tfstate`. Même `prod` reste une simulation locale. Les trois plans ont été vérifiés avec Terragrunt en Q132.

### Q126 à Q128 — State distant et verrouillage

Le state relie une adresse Terraform comme `module.portfolio.aws_s3_bucket.app` à l'identifiant réel de la ressource. Terraform s'en sert pour calculer ce qui doit changer. Il peut contenir des données sensibles et reste hors Git, tout comme les plans.

Le script crée d'abord le bucket versionné `portfolio-tf-state` hors du module afin qu'il survive au `destroy` applicatif. Le [backend S3](https://developer.hashicorp.com/terraform/language/backend/s3) utilise `use_lockfile = true`. Le state est distant par rapport au processus Terraform, mais cette instance Floci reste éphémère. Supprimer le conteneur sans persistance supprime aussi son historique.

1. Un premier `apply` lance une [sonde](infra/lock.tf) de 35 secondes avec `hold_lock=true`.
2. AWS CLI confirme l'existence de `terraform/dev/terraform.tfstate.tflock` dans S3.
3. Un second `terraform plan -lock-timeout=0s` échoue avec `Error acquiring the state lock` et `412 PreconditionFailed`. La CI exige cette erreur précise, attend la fin du premier processus puis détruit les ressources.

![Q128 — Refus du plan concurrent et identité du verrou](evidence/act6/lock.png)

### Q129 et Q130 — Détecter une configuration dangereuse

Le [job Checkov](scripts/act6/scan.sh) analyse le code Terraform en lecture seule. Son périmètre est limité aux quatre contrôles S3 relatifs aux accès publics. Rejouer avec `bash scripts/act6/scan.sh`.

Au [premier passage en échec](https://github.com/MaramMiadi/mini-cv/actions/runs/52239284975/job/161544804309), le [cas volontairement incorrect](scripts/act6/unsafe.tf.example) désactivait les quatre protections. Checkov a signalé `CKV_AWS_53`, `54`, `55` et `56`. Le fichier n'a jamais été appliqué. Il est désormais conservé hors du répertoire analysé avec le suffixe `.example`. Les quatre protections sont activées dans le module et le [nouveau contrôle](https://github.com/MaramMiadi/mini-cv/actions/runs/52240219605/job/161547738209) passe.

![Q130 — Journal du job Checkov en échec, quatre contrôles refusés](evidence/act6/checkov.png)

### Q131 à Q133 — Comparer les approches

Chaque outil utilise sa propre instance Floci jetable, comme la matrice CI. Les outils ne doivent pas gérer les mêmes ressources simultanément.

```bash
# Q131
bash scripts/act6/install.sh tofu
bash scripts/act6/iac.sh tofu dev

# Q132
bash scripts/act6/install.sh terragrunt
bash scripts/act6/other.sh terragrunt

# Q133, avec la CLI Pulumi et Python 3 installés
python3 -m venv .act6/venv
source .act6/venv/bin/activate
pip install 'pulumi>=3,<4' 'pulumi-aws>=7,<8'
bash scripts/act6/other.sh pulumi
```

| Outil | Manière de décrire l'infrastructure | Résultat du laboratoire |
|---|---|---|
| Terraform | HCL déclaratif, module et variables | Plan, application, test du verrou S3 et destruction |
| OpenTofu 1.11.5 | Même HCL pour cet exemple, CLI `tofu` | Cycle complet avec un state distinct sous `tofu/dev/` |
| Pulumi | [Programme Python](pulumi/__main__.py), provider et stack | Création de `pulumi-demo`, lecture de l'URL SQS avec AWS CLI, puis destruction des ressources de la stack |

[Terragrunt](infra/terragrunt.hcl) orchestre Terraform. La boucle de [other.sh](scripts/act6/other.sh) change `LAB_ENV` et en déduit à la fois les paramètres et la clé du backend. Elle calcule trois plans sans créer de ressources applicatives.

![Q131 — Fin du cycle OpenTofu](evidence/act6/tofu.png)
![Q132 — Plans dev, staging et prod](evidence/act6/environments.png)
![Q133 — File Pulumi et destruction](evidence/act6/pulumi.png)

## Reconstruction

### Q134 — Configurer un serveur Docker avec Ansible

```mermaid
flowchart LR
    T[Terraform] -->|crée| D[Conteneur Nginx]
    T -->|server_name| A[Ansible]
    A -->|copie si nécessaire| D
    A -->|GET sur le port 18086| H{HTTP 200 et contenu attendu}
    H -->|oui| V[Déploiement validé]
    H -->|non| F[Échec du job]
```

La [configuration serveur](infra/server/main.tf) utilise le moteur Docker existant et publie Nginx sur `127.0.0.1:18086`. Le [playbook](ansible/act6.yml) contrôle le nom du conteneur, compare la page à [index.html](ansible/index.html), la copie si nécessaire et vérifie la présence de `Portfolio Act6` par HTTP. Le serveur de démonstration est indépendant de Harbor et du portfolio en cours d'exploitation.

### Q135 — Détruire et reconstruire

Prévoir Terraform, Docker et `ansible-playbook`. Le [script](scripts/act6/rebuild.sh) gère uniquement le serveur de Q134. Les ressources Floci de Q121 sont nettoyées par leur propre cycle Q123.

```bash
bash scripts/act6/rebuild.sh cycle
# Pour laisser le serveur actif et l'inspecter séparément
bash scripts/act6/rebuild.sh up
curl -fsS http://127.0.0.1:18086/
bash scripts/act6/rebuild.sh down
```

Le cycle déploie, détruit, contrôle que le state est vide et que le conteneur a disparu, puis reconstruit et nettoie à nouveau. **Durée mesurée — 1 949 ms** pour le second `apply`, la configuration Ansible et le contrôle HTTP. L'initialisation et le premier téléchargement de l'image sont exclus. L'image reste en cache sur le runner. Le temps dépend de la machine.

![Q134 et Q135 — Deux déploiements, récapitulatif Ansible et durée](evidence/act6/server.png)

---

# DevSecOps Portfolio — Maram Miadi

**Activité 5 · Questions 70 à 105**
Le portfolio associe une interface Next.js à une API Express avec Prisma et PostgreSQL. La branche de travail est [act5](https://github.com/MaramMiadi/mini-cv/tree/act5).

## Démarrer le portfolio

Depuis la racine, sous Linux avec Docker Compose et Node.js, utiliser le fichier de `nextjs-cv`. Le Compose à la racine lance l'ancienne version HTML. Pour une base neuve, exécuter les commandes suivantes.

```bash
bash scripts/check.sh
export POSTGRES_PASSWORD="$(openssl rand -hex 24)"
docker compose -f nextjs-cv/docker-compose.yml up -d --build --wait
docker compose -f nextjs-cv/docker-compose.yml ps
curl -fsS http://localhost:3000/
```

Conserver le mot de passe hors Git. Avec un volume existant, utiliser son mot de passe actuel. Modifier la variable ne change pas le mot de passe déjà enregistré par PostgreSQL.

## Q70 à Q78 — Intégration continue

**Q70 · Tests.** Le [workflow CI](.github/workflows/ci.yml) s'exécute sur les push et les pull requests. Les deux jobs installent les versions verrouillées avec `npm ci`. Vitest teste le frontend avant la compilation Next.js. Pour l'API, le runner démarre PostgreSQL 16, génère le client Prisma et applique les migrations avant Vitest.

**Q71 · Sécurité du code et des dépendances.** Gitleaks inspecte l'historique en masquant les valeurs détectées. Semgrep analyse le code source avec `--error`. Les deux audits npm bloquent dès le niveau HIGH. L'ancien jsdom dépendait d'une version vulnérable de parse5. Après mise à jour, [les deux audits](https://github.com/MaramMiadi/mini-cv/actions/runs/51844342389/job/160282178932) ont signalé zéro vulnérabilité sur les fichiers verrouillés du commit `e822bdc`. Cette mesure concerne les paquets npm de cette révision.

![Q71 — Les deux audits npm et le commit des fichiers vérifiés](evidence/npm-audit.png)

**Q72 · Construction.** Après les quatre jobs précédents, Buildx charge les images locales `mini-cv-frontend:ci` et `mini-cv-api:ci` sur le runner. Ce job ne publie aucune image.

**Q73 · Trivy.** Chaque image est analysée avec `--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`. Une vulnérabilité de cette gravité avec correctif disponible bloque le job. Le bilan comparatif de Q87 compte aussi les failles sans correctif.

[Les cinq jobs ont réussi sur 2247369](https://github.com/MaramMiadi/mini-cv/actions/runs/51844802018).

![Q70 à Q73 — Résultats de la CI](evidence/ci.png)

**Q74 · Semgrep et CodeQL.** Semgrep applique des règles dans le job SAST. L'exception CSRF dans [server.js](nextjs-cv/api/src/server.js) est à réexaminer si l'API adopte une authentification par cookie. CodeQL interroge une base représentant le programme et ses flux de données. La configuration par défaut JavaScript/TypeScript est active dans GitHub.

| Outil | Périmètre observé | Résultat |
|---|---|---|
| [Semgrep](https://github.com/MaramMiadi/mini-cv/actions/runs/51844802018/job/160283655283) | act5, 2247369 | Job réussi, aucun résultat bloquant |
| [CodeQL](https://github.com/MaramMiadi/mini-cv/security/code-scanning) | Branche principale | 0 alerte ouverte et 0 fermée lors du relevé |

Les révisions diffèrent. Ces résultats ne permettent pas de classer les deux outils par efficacité.

**Q75 · Dependabot.** La [configuration](.github/dependabot.yml) vérifie chaque semaine le frontend, l'API et les actions GitHub. La [PR nº 10](https://github.com/MaramMiadi/mini-cv/pull/10) propose une mise à jour conjointe de minimatch et typescript-eslint pour une alerte modérée.

![Q75 — Proposition automatique de Dependabot](evidence/dependabot-pr-10.png)

**Q76 · Permissions.** La CI lit le dépôt et ne conserve pas le jeton de checkout. Le job de publication Harbor peut demander une identité OIDC. Seul le job de création de la release reçoit le droit d'écrire dans le dépôt.

**Q77 · Dépendances de CI.** Une action compromise peut modifier les fichiers de travail ou lire un jeton exposé au job. Les actions sont référencées par SHA complet. Les images de scanners utilisent encore des tags modifiables, un risque résiduel à traiter par verrouillage des digests.

**Q78 · Comparaison.** Jenkins exécute le Jenkinsfile sur un agent dont il faut gérer les outils et les mises à jour. Actions fournit ici les runners de test et affiche les contrôles directement dans la PR. Le registre privé demande un accès réseau au laboratoire dans les deux cas.

## Q79 à Q84 — Revue et versionnement

**Q79 · Pull request.** La [PR nº 8](https://github.com/MaramMiadi/mini-cv/pull/8) illustre la fusion de `feature/git-workflow-demo` vers `act5`. Pour une modification, créer une branche courte, décrire les tests dans la PR, demander une revue puis intégrer les corrections avant fusion.

**Q80 · Protection.** La règle [protect-main](https://github.com/MaramMiadi/mini-cv/settings/rules/27327286) impose une PR et une approbation. Elle interdit les suppressions et les push forcés. La liste de contournement est vide.

![Q80 — Branche main et approbation obligatoire](evidence/protect-main.png)

**Q81 · Contrôles obligatoires.** GitHub a enregistré les cinq contrôles obligatoires sur `main`. La source autorisée pour chacun est GitHub Actions. Les cinq jobs ont réussi sur [la révision 8c73cdc de act5](https://github.com/MaramMiadi/mini-cv/actions/runs/51845965132).

![Q81 — Gitleaks, Semgrep, tests et audits du frontend et de l’API, construction et scan Docker](evidence/required-checks.png)

Sur la [PR nº 10](https://github.com/MaramMiadi/mini-cv/pull/10), GitHub affiche les cinq contrôles comme obligatoires et en attente. La revue requise manque également. Le bouton de fusion est désactivé. Dans cette capture, aucun des cinq jobs n'a encore publié de résultat pour cette PR. Le résultat neutre de CodeQL indique que la configuration était introuvable pour cette exécution.

![Q81 — Fusion bloquée sur la PR nº 10 en attente des contrôles et de la revue](evidence/blocked-pr-10.png)

**Q82 · Conventional Commits.** Un exemple du dépôt est `fix: upgrade jsdom to resolve the parse5 audit finding`. Le préfixe donne la nature de la modification et le reste du message décrit son but.

**Q83 · SemVer.** À partir de 1.2.3, une correction `fix` donne 1.2.4, une fonctionnalité compatible `feat` donne 1.3.0 et une rupture signalée par `BREAKING CHANGE` donne 2.0.0. Un changement documentaire seul ne déclenche normalement aucune version.

**Q84 · Publication automatisée.** Le [workflow de livraison](.github/workflows/release.yml) attend les contrôles de main et la validation des images Harbor. [semantic-release](release.config.cjs) analyse les commits, génère le journal et joint CHANGELOG.md, les SBOM et les références vérifiées à la release. Le 27 décembre 2026, les sept jobs de [la livraison](https://github.com/MaramMiadi/mini-cv/actions/runs/52162979927) ont réussi sur `main`. Le tag [v1.0.0](https://github.com/MaramMiadi/mini-cv/releases/tag/v1.0.0) pointe vers [3490b1a](https://github.com/MaramMiadi/mini-cv/commit/3490b1a3e0042c828fbc7d998dbc5599609db076). La version contient le [journal des changements](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/CHANGELOG.md), quatre inventaires SPDX et deux références Harbor (Q98).

La [PR nº 22](https://github.com/MaramMiadi/mini-cv/pull/22) a corrigé la lecture du digest. Les douze contrôles étaient au vert mais la revue bloquait encore la fusion. Pour ce projet individuel, le nombre d’approbations exigées a été abaissé à zéro le temps de la fusion, puis rétabli à un. Les contrôles automatiques sont restés obligatoires.

![PR nº 22 — Douze contrôles réussis avant la fusion, revue encore requise](evidence/pr22-checks.webp)

## Q85 à Q89 — Construction et mesures

**Q85 · Multi-stage.** Le [frontend](nextjs-cv/Dockerfile) séparait déjà dépendances, compilation et exécution. La dernière étape reçoit la sortie standalone, les fichiers statiques et public. L'[API](nextjs-cv/api/Dockerfile) installe les dépendances de production et génère Prisma avant de copier le résultat dans une image sans npm. Le conteneur démarre avec l'utilisateur node et exécute les migrations avant le serveur.

**Q86 · Taille et durée.** [L'exécution du benchmark](https://github.com/MaramMiadi/mini-cv/actions/runs/51844802038) compare `c20a857` et `2247369` sur le même runner amd64 avec Buildx sans cache de couches. Les mesures incluent les mises à jour des dépendances. L'ordre avant puis après et le réseau peuvent influencer la durée de cet essai unique.

| Image | Octets avant | Octets après | Réduction | Durée avant | Durée après |
|---|---:|---:|---:|---:|---:|
| Next.js | 86 773 419 | 85 898 608 | 1,0 % | 86 s | 38 s |
| Express | 260 986 476 | 149 556 146 | 42,7 % | 32 s | 25 s |

**Q87 · Vulnérabilités.** Avec la même base Trivy, le frontend passe de 2 à 0 vulnérabilité détectée et l'API de 1 à 0. Le seul résultat HIGH ou CRITICAL se trouvait dans l'ancienne API. Ces chiffres sont liés aux versions de la base et des images utilisées pour cet essai.

![Q86 et Q87 — Résultats générés par GitHub Actions](evidence/docker.png)

**Q88 · Buildx.** Les [révisions](evidence/revisions.txt) indiquent Buildx v0.39.1. Pour reproduire le tableau depuis les [données enregistrées](evidence/images.csv), lancer `node scripts/image-table.cjs evidence/images.csv`. Avec l'historique Git complet, Docker, Buildx et jq, `bash scripts/measure.sh` refait les mesures sur la révision courante.

**Q89 · Multiarchitecture.** Le [laboratoire](.github/workflows/lab.yml) utilise QEMU et Buildx avec `--platform linux/amd64,linux/arm64`. Le script vérifie la présence des deux plateformes dans chaque index OCI. Les sorties de `docker buildx imagetools inspect` sont conservées pour [Next.js](evidence/frontend/inspect.txt) et [Express](evidence/api/inspect.txt). Les entrées supplémentaires de type attestation décrivent la construction. Le registre localhost disparaît avec le runner.

### Vérification sur le runner Ubuntu

Sur la VM du runner, le constructeur `harbor-builder` a produit une archive OCI de 7,6 Mio à partir d’une image de test Alpine 3.22. Le fichier `index.json` pointe vers un second index qui décrit les plateformes. Cet essai vérifie la construction locale avant publication dans Harbor.

![Q89 — Export des manifestes et de l’archive multiarch.tar](evidence/q89-multiarch-build.webp)

```bash
DIGEST=$(tar -xOf multiarch.tar index.json | jq -r '.manifests[0].digest' | cut -d: -f2)
tar -xOf multiarch.tar "blobs/sha256/$DIGEST" |
  jq -r '.manifests[] | select(.platform.os=="linux") | "\(.platform.os)/\(.platform.architecture)"'
```

![Q89 — Deux plateformes dans l’archive locale, linux/amd64 et linux/arm64](evidence/q89-architectures.webp)

**Publication dans Harbor (Q89 et Q92).** Depuis le runner, la commande `docker buildx imagetools inspect 192.168.199.166:8443/portfolio/multiarch-test:v1` a confirmé deux manifestes Linux et deux attestations. L’index publié porte le digest `sha256:adf20bb24a936fd6c40d75cc77bc0e20ec346bdfa846bc2e64eeabcfcaa2cc1d`. Cette inspection confirme la publication. Le premier essai de téléchargement par Docker a échoué lors de la vérification TLS du service de jetons, avant le démarrage des conteneurs.

![Q89 et Q92 — Inspection de l’index publié dans Harbor depuis la VM](evidence/q89-harbor-multiarch.webp)

**Exécution depuis Harbor.** Après actualisation des certificats et redémarrage de Docker sur la VM du runner, les deux téléchargements ont réussi. Docker a indiqué le même digest d’index pour les deux plateformes.

```bash
IMAGE=192.168.199.166:8443/portfolio/multiarch-test:v1
docker run --rm --platform linux/amd64 "$IMAGE"
docker run --rm --platform linux/arm64 "$IMAGE"
```

| Plateforme demandée | Valeur affichée par le conteneur |
| --- | --- |
| `linux/amd64` | `x86_64` |
| `linux/arm64` | `aarch64` |

![Q89 — Téléchargement depuis Harbor et exécution des variantes AMD64 et ARM64](evidence/q89-runtime-validation.webp)

Chaque conteneur a exécuté `cat /architecture.txt`. Ce fichier contient le résultat de `uname -m` enregistré pendant la construction. Le runner x86_64 utilise l’émulation pour la variante ARM64.

### Préparation de la livraison depuis le runner

Le 27 décembre, le runner éphémère `harbor-runner` a été enregistré avec le label `harbor`. Les essais manuels ci-dessus ont utilisé la VM Ubuntu 24.04 imbriquée, avec Trivy 0.77.0, Syft 1.58.0 et Cosign 3.1.7. Le [job de publication](https://github.com/MaramMiadi/mini-cv/actions/runs/52162979927/job/161301035273) a publié les deux services. Le runner éphémère a ensuite supprimé son inscription.

Le job de livraison réutilise `harbor-builder` via `BUILDX_CONFIG` et réserve un répertoire Docker temporaire aux identifiants du robot. Il vérifie le constructeur et l’état de Harbor avant la connexion. Dans cette VM, les commandes de construction utilisent le réseau de la VM pour atteindre le proxy SSH local sur le port 3128. Réserver cette configuration aux sources approuvées sur `main`. Garder les tunnels actifs et vérifier l’accès à Alpine, npm, Prisma et Google Fonts avant le lancement. Le test Alpine de Q89 ne télécharge aucune dépendance applicative.

## Q90 à Q95 — Registre Harbor

Sur Ubuntu-Server-26, les dix conteneurs Harbor sont opérationnels et l’API HTTPS confirme le bon fonctionnement des huit composants contrôlés, dont Trivy.

**Q90 · Installation de Harbor 2.16.0.** Sur Ubuntu-Server-26 (x86_64), Cosign a vérifié l’archive amd64 de la [version officielle](https://github.com/goharbor/harbor/releases/tag/v2.16.0). Le résultat `Verified OK` confirme la signature de l’archive.

![Q90 — Cosign confirme la signature de l’installeur Harbor 2.16.0](evidence/q90-signature.webp)

Pour reproduire la vérification depuis le dossier contenant l’archive et son fichier Sigstore, puis extraire uniquement si elle réussit, exécuter les commandes suivantes.

```bash
FILE=harbor-online-installer-v2.16.0-amd64.tgz
cosign verify-blob \
  --bundle "$FILE.sigstore.json" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity 'https://github.com/goharbor/harbor/.github/workflows/publish_release.yml@refs/tags/v2.16.0' \
  "$FILE" && tar -xzf "$FILE" && cd harbor && cp --update=none harbor.yml.tmpl harbor.yml
```

Traefik utilise déjà les ports 80 et 443 de cette VM. Dans `harbor.yml`, le port HTTP est donc fixé à `8082` et le port HTTPS à `8443` pour l’hôte `192.168.199.166`.

**Q90 — Certificat TLS.** L’autorité de certification locale a signé le certificat de Harbor pour l’adresse IP `192.168.199.166` (SAN). Dans `~/harbor-certs`, la commande `openssl verify -CAfile ca.crt harbor.crt` a renvoyé `harbor.crt: OK`. Ce contrôle valide la chaîne de confiance.

![Q90 - Création du certificat serveur et vérification de sa chaîne avec OpenSSL](evidence/q90-tls.webp)

Le certificat et la clé privée appartiennent à root sur la VM. Seul root peut lire la clé. Les fichiers de clés restent hors du dépôt.

```bash
sudo mkdir -p /data/cert
sudo install -m 644 harbor.crt /data/cert/
sudo install -m 600 harbor.key /data/cert/
sudo ls -lh /data/cert/
```

**Q90 — Démarrage avec Trivy.** Le fichier `harbor.yml` utilise les chemins ci-dessus pour le certificat et la clé. Les mots de passe de l’administrateur et de la base de données restent hors Git. Depuis `~/harbor-install/harbor`, la commande `sudo ./install.sh --with-trivy` a démarré les dix conteneurs, dont `trivy-adapter`.

![Q90 — L’installeur de Harbor confirme le démarrage des dix conteneurs avec Trivy](evidence/q90-install.webp)

**Q90 — Correction de la connexion PostgreSQL.** Au premier démarrage, `harbor-core` et `harbor-jobservice` redémarraient en boucle et l’API renvoyait HTTP 502. Core signalait `relation "properties" does not exist` alors que la table existait dans `registry.public`. Le réglage explicite de `PGDATABASE` pour Core a rétabli le service sans réinitialiser la base.

Depuis `~/harbor-install/harbor`, le premier test a utilisé un fichier Compose supplémentaire pour recréer uniquement Core.

```bash
cat > harbor-db-test.yml <<'EOF'
services:
  core:
    environment:
      PGDATABASE: registry
EOF
sudo docker compose -f docker-compose.yml -f harbor-db-test.yml up -d --no-deps core
```

**Vérification.** Après le redémarrage, les dix conteneurs affichaient `healthy`. L’appel HTTPS avec le certificat de l’autorité locale a renvoyé le même état pour les huit composants.

```bash
sudo docker compose ps -a --format 'table {{.Name}}\t{{.Status}}'
curl -fsS --cacert "$HOME/harbor-certs/ca.crt" https://192.168.199.166:8443/api/v2.0/health
```

![Q90 — État des dix conteneurs et réponse de l’API HTTPS de Harbor](evidence/q90-health.webp)

**Configuration persistante.** La surcharge a été copiée dans `docker-compose.override.yml`. Sans option `-f`, Compose inclut désormais `PGDATABASE: registry` dans la configuration effective.

```bash
cp --update=none harbor-db-test.yml docker-compose.override.yml
sudo docker compose config | grep PGDATABASE
```

![Q90 — Docker Compose charge automatiquement PGDATABASE pour la base registry](evidence/q90-override.webp)

**Q91 · Projet privé Harbor.** Dans **Projects → New Project**, le projet `portfolio` a été créé en laissant la case **Public** décochée. La colonne **Access Level** indique **Private**. Au moment de la capture, le projet ne contient encore aucun dépôt d’images.

![Q91 — Harbor confirme la création du projet portfolio avec le niveau d’accès Private](evidence/q91-portfolio.webp)

**Publication depuis GitHub Actions.** Le 26 décembre 2026, la page **Settings → Actions → Runners** du dépôt indiquait qu’aucun runner n’était configuré. Les tests Q92 et Q93 ont été effectués depuis la VM. Le job de publication attend un runner portant les labels `self-hosted`, `linux` et `harbor`, capable de joindre le registre privé. Le workflow de livraison est limité à `main`.

Pour cette livraison, prévoir un runner éphémère isolé des contributions externes, avec la CA reconnue par Docker et BuildKit, Buildx multiarchitecture, jq, Trivy, Syft et Cosign. Le [script de publication](scripts/publish.sh) utilise les tags `sha-<commit>` puis les digests pour les contrôles. Les essais locaux de signature décrits plus bas ne valident pas la publication OIDC depuis GitHub.

**Q92 · Accès à Harbor depuis GitHub Actions.** Seule la branche `main` peut déployer dans l’environnement GitHub `harbor`. Aucun tag n’est autorisé. Le [workflow de publication](.github/workflows/release.yml) utilise la variable `HARBOR_HOST` (`192.168.199.166:8443`) et les secrets `HARBOR_USER` et `HARBOR_TOKEN` pour se connecter au registre avec le robot du projet `portfolio`.

![Q92 — GitHub limite les déploiements à main et affiche les noms des deux secrets et la variable HARBOR_HOST](evidence/q92-github-harbor.webp)

**Test manuel depuis Ubuntu Server.** Après installation de la CA dans `/etc/docker/certs.d/192.168.199.166:8443/ca.crt`, Docker a confirmé la connexion du robot avec `Login Succeeded`. Le push de l'image locale a renvoyé le digest `sha256:693f3febb634685196f5c918e83b6256dccf4eb98ec2dc91f1f3a5dfffa6c78b`.

```bash
REGISTRY=192.168.199.166:8443
docker login "$REGISTRY" -u 'robot$portfolio+github-actions'
docker tag mini-cv-api:latest "$REGISTRY/portfolio/api:v1"
docker push "$REGISTRY/portfolio/api:v1"
```

![Q92 - Publication de portfolio/api:v1 et digest renvoyé par Harbor](evidence/q92-api-push.webp)

**Publication du frontend.** Depuis la même VM, le robot a publié la seconde image dans le projet privé `portfolio`.

```bash
docker tag mini-cv-frontend:latest "$REGISTRY/portfolio/frontend:v1"
docker push "$REGISTRY/portfolio/frontend:v1"
```

Docker a renvoyé le digest `sha256:a100743f00dfb4a67b55edaa8a4a043a5ee8ab2b0bfb2daa9c6547caa5abaa6d`. Harbor affiche un artefact par dépôt. Au moment de la capture, les deux compteurs de téléchargement sont encore à zéro.

![Q92 - Projet privé portfolio dans Harbor avec un artefact dans chacun des dépôts frontend et api](evidence/q92-repositories.webp)

**Droits du robot CI.** Dans le projet privé `portfolio`, le robot `robot$portfolio+github-actions` dispose uniquement des droits **Pull** et **Push** sur les dépôts. Harbor ne lui attribue aucun droit de suppression.

![Q92 - Droits Repository du robot CI dans Harbor, Pull et Push uniquement](evidence/q92-robot-permissions.webp)

**Contrôle de lecture.** Avec la session du robot, Docker a retrouvé les deux images `v1` et les mêmes digests que lors de la publication. Les images locales étaient déjà à jour. Pour tester l'accès anonyme sans fermer cette session, nous avons relancé la lecture de l'API avec une configuration Docker vide.

```bash
docker pull "$REGISTRY/portfolio/api:v1"
docker pull "$REGISTRY/portfolio/frontend:v1"
docker --config "$(mktemp -d)" pull "$REGISTRY/portfolio/api:v1"
```

Harbor a refusé cette dernière requête (`pull access denied`, `no basic auth credentials`).

**Robot de déploiement en lecture seule.** Harbor accorde uniquement le droit **Pull** au robot `robot$portfolio+deploy`. La lecture de `portfolio/api:v1` a réussi. La publication du même tag a renvoyé le digest existant sans erreur. Ce résultat ne suffisait pas pour conclure que le robot pouvait créer un tag.

![Q92 - Droit Pull uniquement](evidence/q92-deploy-permissions.webp)

![Q92 - Lecture et tentative de publication de v1 avec le même digest](evidence/q92-deploy-v1.webp)

Pour tester une modification du registre, nous avons tenté de publier la même image sous un nouveau tag.

```bash
docker login "$REGISTRY" -u 'robot$portfolio+deploy'
docker pull "$REGISTRY/portfolio/api:v1"
docker tag "$REGISTRY/portfolio/api:v1" "$REGISTRY/portfolio/api:deploy-test"
docker push "$REGISTRY/portfolio/api:deploy-test"
```

Harbor a refusé la publication de `deploy-test` avec le message `unauthorized to access repository: portfolio/api, action: push`. Le robot peut lire l'image, mais il ne peut pas publier ce nouveau tag.

**Résultat.** Le robot de publication a pu se connecter depuis GitHub Actions sur `main` et publier les deux index OCI dans le projet privé `portfolio` (Q98).

**Q93 · Scan automatique.** Dans le projet `portfolio`, nous avons activé **Automatically scan images on push** dans **Configuration**. Les images `v1` ont été publiées avant cette activation.

![Q93 - Option de scan automatique cochée dans Harbor](evidence/q93-scan-on-push.webp)

**Déclenchement et diagnostic.** Après la publication de `portfolio/api:scan-test`, Harbor a affiché `Scanning`. Le journal de `jobservice` a ensuite signalé `relation "scan_report" does not exist (SQLSTATE 42P01)`. La table existait dans la base `registry`. Nous avons étendu la correction de Q90 à `jobservice` dans `docker-compose.override.yml`.

```yaml
services:
  core:
    environment:
      PGDATABASE: registry
  jobservice:
    environment:
      PGDATABASE: registry
```

```bash
cd ~/harbor-install/harbor
sudo docker compose config -q && sudo docker compose up -d --no-deps jobservice
sudo docker compose ps jobservice
```

**Résultat de la relance manuelle.** Une fois `jobservice` revenu à l’état `healthy`, nous avons sélectionné `scan-test` puis **Scan Vulnerability**. Trivy a signalé **157 vulnérabilités**, dont **156 avec un correctif disponible**. Le tag `v1` reste marqué `Not Scanned`.

![Q93 — Harbor affiche 157 vulnérabilités dont 156 corrigibles pour portfolio/api:scan-test](evidence/q93-scan-result.webp)

**Validation du scan automatique.** Nous avons construit une seconde image à partir de la même API en modifiant uniquement une étiquette. Après le push, nous avons actualisé la page des artefacts sans lancer de scan manuel.

```bash
REGISTRY=192.168.199.166:8443
docker build -t "$REGISTRY/portfolio/api:scan-auto" - <<'EOF'
FROM mini-cv-api:latest
LABEL activity="q93-auto"
EOF
docker push "$REGISTRY/portfolio/api:scan-auto"
```

| Tag | Préfixe du digest affiché | Déclenchement | Vulnérabilités | Avec correctif |
| --- | --- | --- | ---: | ---: |
| `scan-auto` | `sha256:d22c2705` | Automatique au push | 157 | 156 |
| `scan-test` | `sha256:0b269a6d` | Relance manuelle | 157 | 156 |
| `v1` | `sha256:693f3feb` | Aucun scan | — | — |

Le scan automatique a produit un rapport sans intervention. Les deux rapports Harbor affichent les mêmes totaux pour des digests distincts. Une vulnérabilité reste sans correctif disponible au moment du scan.

![Q93 — Résultats des scans automatique et manuel dans Harbor](evidence/q93-auto.jpg)

**Comparaison avec la CI.** Le [relevé des 157 lignes de l’onglet Vulnerabilities](evidence/q93-harbor.json) correspond à `portfolio/api:scan-auto`. Le [workflow CI](.github/workflows/ci.yml) utilise Trivy `0.58.2` sur `mini-cv-api:ci` avec `--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`.

| Sévérité | Total dans Harbor | Avec correctif | Retenues par le filtre CI |
| --- | ---: | ---: | ---: |
| Critical | 2 | 2 | 2 |
| High | 59 | 58 | 58 |
| Medium | 48 | 48 | 0 |
| Low | 48 | 48 | 0 |
| **Total** | **157** | **156** | **60** |

Sur ce rapport, le filtre de la CI retiendrait 60 alertes et bloquerait la publication. Par exemple, le rapport indique un correctif pour `cross-spawn` en version `7.0.3` (CVE-2026-137199). Il ne propose aucune version corrigée pour `promzard` en version `1.0.2` (CVE-2026-127109). Cette dernière alerte reste visible dans Harbor.

La [mesure CI de Q87](evidence/images.csv) indique zéro alerte pour l’API reconstruite. Le test Harbor part de l’image locale `mini-cv-api:latest`. Les deux mesures ne portent pas sur un digest de plateforme commun vérifié. Pour isoler l’effet du scanner, il faudrait analyser le même manifeste avec les mêmes filtres et relever la date des bases. La commande `node scripts/check-evidence.cjs` vérifie les totaux du tableau à partir du relevé.

**Q94 · Rétention.** Dans **Policy → Tag Retention** du projet `portfolio`, nous avons configuré une [règle de rétention Harbor](https://goharbor.io/docs/2.6.0/working-with-projects/working-with-images/create-tag-retention-rules/) qui conserve les dix artefacts les plus récemment publiés **par dépôt**. Les motifs `**` couvrent tous les dépôts et tags. Les artefacts sans tag sont inclus.

La simulation manuelle nº 8 du 26 décembre 2026 a réussi pour les deux dépôts. Harbor indique **Dry Run = Yes** et **Schedule = None**. Aucun nettoyage réel n’a été exécuté ni planifié.

| Dépôt | Tags observés | Conservés / total | Suppressions prévues |
| --- | --- | ---: | ---: |
| `portfolio/api` | `scan-auto`, `scan-test`, `v1` | 3/3 | 0 |
| `portfolio/frontend` | `v1` | 1/1 | 0 |

![Q94 — Simulation nº 8 réussie, 3/3 pour api et 1/1 pour frontend](evidence/q94-dry-run.jpg)

Chaque dépôt contient moins de dix artefacts. Cette simulation ne teste donc pas le dépassement du seuil. Avant toute exécution réelle, vérifier les digests des versions déployées et des versions de secours, ainsi que leurs signatures et attestations. Plusieurs tags peuvent désigner le même artefact.

**Q95 · Choix du registre.** Pour ce laboratoire, nous retenons Harbor. Le projet privé permet de séparer les droits de publication et de déploiement (Q92) et de consulter les résultats Trivy après chaque push (Q93). La VM doit rester accessible au runner de publication.

| Critère | Harbor sur la VM | [GitHub Container Registry](https://docs.github.com/fr/packages/managing-github-packages-using-github-actions-workflows/publishing-and-installing-a-package-with-github-actions) |
| --- | --- | --- |
| Publication | Robot du projet avec Pull et Push | `GITHUB_TOKEN` avec `packages: write` dans le workflow autorisé |
| Accès réseau | Adresse privée et autorité de certification du laboratoire | `ghcr.io` accessible depuis un runner hébergé par GitHub |
| Entretien | Gestion locale du stockage, des sauvegardes, de TLS et des mises à jour | Infrastructure du registre gérée par GitHub |

Pour un projet utilisant exclusivement des runners hébergés par GitHub, GHCR éviterait de relier ces runners au réseau privé de la VM.

## Q96 à Q105 - Inventaire, provenance et intégrité

### Rejouer les contrôles sur les quatre images

Le [laboratoire GitHub Actions](.github/workflows/lab.yml) travaille dans un registre temporaire. Pour chaque service, il résout les deux digests de plateforme, produit les inventaires SPDX et conserve la provenance BuildKit dans des déclarations in-toto signées avec Cosign. Le test modifie ensuite le digest du sujet et exige un refus. Le job `preview` télécharge les deux archives, vérifie les signatures et les digests, puis prépare un aperçu du journal et des pièces jointes. Cette répétition ne crée ni tag Git ni release publique.

Après extraction de l’archive `preview-<commit>`, vérifier par exemple la déclaration de l’API amd64 depuis le répertoire extrait.

```bash
cd api
sha256sum -c SHA256SUMS
base64 -d api-amd64.intoto.json.sig > signature.bin
openssl dgst -sha256 -verify cosign.pub -signature signature.bin api-amd64.intoto.json
jq '.subject, .predicateType' api-amd64.intoto.json
```

La clé publique incluse permet de vérifier la cohérence des fichiers. L’identité du producteur doit être vérifiée séparément. La livraison sur `main` utilise pour cela l’identité OIDC du workflow.

**Q96 · SBOM.** Syft a inventorié les images amd64 du benchmark au format SPDX JSON. Les fichiers contiennent [91 entrées pour Next.js](evidence/frontend.spdx.json) et [132 pour Express](evidence/api.spdx.json). Le nombre de composants ne mesure pas le nombre de failles.

**Essai sur Alpine 3.22.** Sur le runner, Syft a recensé 16 paquets et le fichier SPDX contient 17 entrées. Le proxy a bloqué la recherche de mise à jour de Syft. La seconde exécution avec `SYFT_CHECK_FOR_APP_UPDATE=false` a confirmé les 17 entrées. Les alertes Trivy de cette capture concernent Alpine.

![Q96 — Scan Trivy et inventaire Syft de l’image de test Alpine](evidence/q96-alpine.webp)

**Q97 · Archivage.** Le [workflow de mesure](.github/workflows/evidence.yml) vérifie que les inventaires sont non vides avant leur archivage avec les rapports Trivy. Les copies du dépôt restent disponibles après expiration de l'artefact GitHub.

**Q98 · Release.** Chaque cellule d’architecture indique le nombre d’entrées du tableau `packages` dans le fichier SPDX de la version v1.0.0. Les fichiers `.ref` désignent les index signés dans Harbor.

| Service | Linux AMD64 | Linux ARM64 | Référence |
|---|---:|---:|---|
| Next.js | [91](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/frontend-amd64.spdx.json) | [91](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/frontend-arm64.spdx.json) | [frontend.ref](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/frontend.ref) |
| Express | [132](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/api-amd64.spdx.json) | [132](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/api-arm64.spdx.json) | [api.ref](https://github.com/MaramMiadi/mini-cv/releases/download/v1.0.0/api.ref) |

Les rapports Trivy, les inspections et les résultats de vérification sont regroupés dans l’[artefact supply-chain](https://github.com/MaramMiadi/mini-cv/actions/runs/52162979927/artifacts/17997397599).

**Q99 · Signature.** Le [test isolé](scripts/lab.sh) génère une paire de clés temporaire par service. Seule la clé publique est archivée. La signature porte sur le digest de l'index. Ce test local n'utilise pas de journal public. Pour v1.0.0, Cosign a signé les deux index Harbor sans clé persistante avec l’identité OIDC du workflow GitHub.

**Q100 · Vérification.** Les deux vérifications réussissent après signature. Le script compare le digest retourné par Cosign à celui construit par Buildx. Pour Harbor, le [vérificateur](scripts/verify.sh) exige le workflow release.yml de main et l'émetteur GitHub, puis vérifie aussi l'attestation.

**Q101 · Provenance.** Buildx a généré la provenance en mode max. Les fichiers [frontend](evidence/frontend/provenance.json) et [API](evidence/api/provenance.json) contiennent la révision et les informations de construction pour chaque plateforme.

**Q102 · SLSA.** Le niveau Build L1 demande une provenance disponible. L2 ajoute une provenance authentifiée produite par une plateforme hébergée et L3 exige notamment un environnement renforcé. La présence de ces fichiers ne démontre pas à elle seule L2 ou L3.

**Q103 · in-toto.** Le sujet d'une attestation désigne l'artefact par digest. Le prédicat SLSA décrit sa construction. Le job de publication a signé et vérifié une attestation SLSA pour chaque index avant la création de v1.0.0.

**Q104 · Refus.** Le vérificateur Harbor refuse une référence sans digest et interrompt la livraison si la signature ou l'attestation échoue. Après téléchargement de l'artefact de publication dans reports, les deux contrôles se rejouent ainsi.

```bash
bash scripts/verify.sh "$(cat reports/api.ref)"
bash scripts/verify.sh "$(cat reports/frontend.ref)"
```

**Q105 · Test négatif.** Dans le [registre temporaire](https://github.com/MaramMiadi/mini-cv/actions/runs/51844802103), les deux images ont été refusées avec `no signatures found`, puis acceptées après signature du même digest. Une panne réseau aurait fait échouer l'essai. Ce test couvre la signature locale. Sur Harbor, le test utilise un index témoin distinct pour chaque service.

| Service | Avant signature | Après signature | Index OCI |
|---|---|---|---|
| Next.js | [Refus](evidence/frontend/unsigned.txt) | [Digest vérifié](evidence/frontend/verified.json) | [Index](evidence/frontend/index.json) |
| Express | [Refus](evidence/api/unsigned.txt) | [Digest vérifié](evidence/api/verified.json) | [Index](evidence/api/index.json) |

![Q105 — Rejet avant signature et validation après signature pour les deux images](evidence/cosign.png)

Lors du [troisième essai sur Harbor](https://github.com/MaramMiadi/mini-cv/actions/runs/52154714410/job/161291872987), Buildx a renvoyé le rapport complet au lieu du digest. Cosign a donc rejeté une référence mal formée avant de vérifier la signature. Le [script de publication](scripts/publish.sh) extrait désormais le champ `Digest:` de l’index et exige une seule valeur `sha256:` suivie de 64 caractères hexadécimaux. Le [job corrigé](https://github.com/MaramMiadi/mini-cv/actions/runs/52162979927/job/161301035273) a confirmé le refus des témoins non signés, puis validé les signatures et attestations des deux images de livraison.

### Q150 et Q165 — PostgreSQL sur Ubuntu 26.04.1

Sur la VM mono-nœud K3s v1.36.5+k3s1, le PVC de 2 Gi était lié mais le Pod restait à 0/1. PostgreSQL signalait `could not signal for checkpoint: Permission denied`. Le journal du noyau montrait `comm="postgres"`, `operation="signal"` et `peer="cri-containerd.apparmor.d//&unconfined"`. Allonger la sonde de démarrage ne corrigeait pas le refus.

Pour ce cas précis, le [profil local](k8s/apparmor/portfolio-db) autorise les signaux entre processus du même profil, y compris son identité empilée ([incident containerd](https://github.com/containerd/containerd/issues/14485)). Le [script](scripts/act7/ubuntu-db.sh) charge ce profil sur le nœud, le sélectionne uniquement pour le conteneur PostgreSQL et recrée le Pod avec son PVC. Le namespace reste en mode restricted. Le profil persiste sous `/etc/apparmor.d/portfolio-db`. En cas de recréation du Deployment depuis la base portable, réappliquer le script si le problème persiste.

Après construction des deux images et installation de cert-manager, exécuter depuis la racine du dépôt sur la VM concernée. Si PostgreSQL est déjà prêt avec ce profil, passer directement à la reprise.

```bash
export KUBECONFIG="$HOME/.kube/portfolio-lab"
bash scripts/act7/ubuntu-db.sh && bash scripts/act7/deploy.sh --resume
```

Sur la VM, le profil `portfolio-db//&unconfined (enforce)` est actif. PostgreSQL a terminé la récupération (`pg_is_in_recovery() = f`) et exécuté `CHECKPOINT`. Le PVC de 2 Gi est resté lié au même volume. Les tests CI Ubuntu 24.04 utilisent le profil par défaut.

### Q139–140 — Import local des images sur Ubuntu 26

Les deux images existaient dans Docker mais manquaient dans la liste de K3s. Avec `imagePullPolicy: Never`, les Pods restaient en `ErrImageNeverPull`. La commande suivante a rendu les images visibles dans le namespace containerd `k8s.io`. Le namespace Kubernetes de l’application reste `portfolio`.

```bash
for app in api frontend; do
  docker save "portfolio/$app:act7" | sudo k3s ctr -n k8s.io images import --local -
done
sudo k3s crictl images | grep portfolio
sudo k3s kubectl -n portfolio get pods
```

Résultat observé sur la VM après import

```text
NAME                        READY   STATUS    RESTARTS   AGE
api-7665467bcf-ghbkr        1/1     Running   0          6m19s
db-74b5f9cd9b-kdrrm         1/1     Running   0          6m17s
frontend-7d888766c6-qqzdw   1/1     Running   0          6m19s
```

Le [script de déploiement](scripts/act7/deploy.sh) importe désormais les images juste avant la création des Pods et vérifie leur disponibilité avec `crictl inspecti`. En reprise, il réimporte uniquement les images absentes. Pour vérifier ensuite le certificat, la route HTTPS et la lecture des projets depuis le frontend, lancer `bash scripts/act7/deploy.sh --resume` avec le même KUBECONFIG.

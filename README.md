# DevSecOps Portfolio · Maram Miadi

L'application active est dans `nextjs-cv/`. Le Compose à la racine sert la première version HTML. Pour démarrer la version Next.js avec une **nouvelle** base locale, exécuter depuis la racine sous Linux :

```bash
bash scripts/check.sh
export POSTGRES_PASSWORD="$(openssl rand -hex 24)"
docker compose -f nextjs-cv/docker-compose.yml up -d --build --wait
curl -fsS http://localhost:3000/
docker compose -f nextjs-cv/docker-compose.yml ps
```

Conserver la valeur hors Git. Pour un volume existant, reprendre son mot de passe actuel, compatible URL. Le changement d'une variable Compose ne réinitialise pas PostgreSQL.

### Q75 · Dependabot

[La PR automatique nº 10](https://github.com/MaramMiadi/mini-cv/pull/10) propose une mise à jour conjointe de minimatch et typescript-eslint. GitHub associe cette PR à une alerte de gravité modérée. Une revue est requise avant fusion.

![PR de sécurité de Dependabot](evidence/dependabot-pr-10.png)

### Q85–87 · Résultats observés

[Exécution de référence](https://github.com/MaramMiadi/mini-cv/actions/runs/51758128833/job/160006681634) sur linux/amd64, de c20a857 à 840108e. Les quatre mesures ont abouti. Le nettoyage du cache Trivy a ensuite échoué. Les temps sont ceux d’un essai unique, dans l’ordre avant puis après.

| Image | Taille en octets | Durée | Vulnérabilités | HIGH ou CRITICAL |
|---|---:|---:|---:|---:|
| Next.js | 86 773 046 → 86 772 967 | 80 → 38 s | 2 → 2 | 0 → 0 |
| Express | 260 985 825 → 149 499 548 | 31 → 24 s | 1 → 1 | 1 → 1 |

La réduction de taille atteint 42,7 % pour l’API. L’image Next.js utilisait déjà plusieurs étapes. Le nombre de vulnérabilités reste inchangé dans ce relevé.

## Activité 5 · 70 à 84

Le workflow CI lance Vitest, PostgreSQL, Prisma, npm audit, Gitleaks, Semgrep, Buildx et Trivy. Les jobs de publication sont séparés. Une action compromise peut lire les jetons du job et modifier une image. Les références des actions sont figées par SHA et les droits d'écriture limités aux jobs concernés. Les images des outils de scan restent à verrouiller par digest.

Sur GitHub, vérifier la configuration par défaut CodeQL JavaScript/TypeScript et les alertes Dependabot. Les mises à jour hebdomadaires sont déclarées dans .github/dependabot.yml. Comparer les deux scans sur le même commit, en tenant compte de l'exception CSRF documentée dans server.js.

| Outil | Source des résultats | Alertes sur le même SHA |
|---|---|---|
| Semgrep | journal du job SAST | à mesurer |
| CodeQL | Security → Code scanning | à mesurer |

Jenkins utilise le Jenkinsfile et un agent administré localement. Actions associe les contrôles aux PR et fournit des runners hébergés. Le registre privé nécessite ici un runner isolé ayant accès au réseau du laboratoire.

Conserver act5 à act10 comme jalons. Créer une branche feat/sujet ou fix/sujet, ouvrir une PR, demander une revue puis fusionner. Dans les règles de main, exiger une PR, une approbation, aucun contournement et les quatre contrôles de tests/audits et scans ainsi que « Build and scan Docker images ». Vérifier également CodeQL. Conserver les captures de la PR Dependabot, d'une PR refusée et d'une publication. Ne pas désactiver les contrôles pour publier.

Sur main, fix: incrémente PATCH, feat: MINOR et BREAKING CHANGE: MAJOR. semantic-release joint le journal généré et les SBOM à la release. Pour un historique cumulatif, consulter Releases. Un commit docs: seul ne déclenche normalement aucune version.

## 85 à 95 · Mesures et registre

Lancer `bash scripts/measure.sh` sur le même hôte avec Git complet, Docker Buildx, Trivy et jq. Le script compare c20a857 au code courant, sans cache de couches, sur amd64. Le frontend initial était déjà multi-stage. Les valeurs réelles sont dans reports/images.csv après succès.

| Image | Octets avant → après | Secondes | HIGH + CRITICAL |
|---|---|---|---|
| frontend | à mesurer | à mesurer | à mesurer |
| api | à mesurer | à mesurer | à mesurer |

Sur une VM dédiée, récupérer et authentifier l'[installeur Harbor](https://goharbor.io/docs/2.14.0/install-config/run-installer-script/), copier harbor.yml.tmpl vers harbor.yml, définir le nom DNS, TLS et les mots de passe hors Git puis lancer `sudo ./install.sh --with-trivy`. Vérifier les ports 80/443 avant installation. Créer le projet privé portfolio, lecture seule pour le cluster, robot CI pull/push, administrateur distinct. Activer le scan à chaque push. Simuler la rétention des dix dernières versions avant activation, préserver les digests déployés et leurs signatures. Comparer les CVE Harbor et Trivy par digest, architecture, date de base et filtre des correctifs. GHCR délègue l'exploitation à GitHub. Harbor apporte contrôle local, RBAC, analyse et rétention avec maintenance locale.

Dans l'environnement GitHub harbor limité à main, définir HARBOR_HOST (DNS sans protocole), HARBOR_USER et HARBOR_TOKEN (secrets robot). Utiliser un runner Linux **éphémère réservé aux publications de confiance**, label harbor, avec CA de confiance, Buildx amd64/arm64, jq, Trivy, Syft et Cosign. Ne pas exposer ce runner aux PR. Les noms sont `$HARBOR_HOST/portfolio/{api,frontend}:sha-$GITHUB_SHA`. Un push en registre est une mise en attente. Seules les références vérifiées deviennent des artefacts de livraison.

## 96 à 105 · Origine et intégrité

Télécharger l'artefact supply-chain dans reports/. Consulter *.inspect.txt et *.spdx.json pour les manifestes et inventaires par architecture. Vérifier de nouveau chaque digest avec les identités OIDC du [workflow signé](https://docs.sigstore.dev/cosign/verifying/verify/).

```bash
bash scripts/verify.sh "$(cat reports/api.ref)"
bash scripts/verify.sh "$(cat reports/frontend.ref)"
```

Le contrôle négatif crée un index distinct non signé dans unsigned-test. Une erreur réseau ne suffit pas. Le journal de refus doit expliquer l'absence de signature. Aucune release si le contrôle échoue. La provenance relie source, commit et exécution au digest. in-toto définit le format d'attestation. SLSA distingue provenance disponible (Build L1), génération signée par une plateforme hébergée (L2) et environnement renforcé (L3). Cible L1 après vérification effective, sans revendication L2 pour cette attestation produite par le job lui-même.

**État des preuves** — Les commandes et critères ci-dessus ne constituent pas des captures d'exécution. Conserver les sorties vérifiées, sans identifiants, avant remise.

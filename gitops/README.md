# Portfolio · état désiré

Argo CD suit main. Les overlays dev, staging et production ciblent trois namespaces distincts. Le tag bootstrap réserve la place du premier digest signé. Jenkins remplace ces deux références par environnement après validation. Le Job Prisma de vague 1 précède les applications de vague 2.

Prérequis et procédure dans [mini-cv](https://github.com/MaramMiadi/mini-cv/tree/act8). Chaque namespace possède ses propres Secrets db-credentials et harbor-read, créés hors Git. Le profil AppArmor portfolio-db est installé sur le nœud Ubuntu du laboratoire.

Pour vérifier le rendu avant une modification, exécuter `kubectl kustomize overlays/dev`.

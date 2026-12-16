# Atelier XXX sur un compte AWS partagé

<!-- GABARIT : copié par `tools/nouvel-atelier.sh`. Remplace chaque TODO-ATELIER, puis supprime ce commentaire. -->

TODO-ATELIER une ou deux phrases : ce que les étudiants apprennent et construisent.

Ce guide s'adresse à l'**enseignant**. L'énoncé distribué aux étudiants est dans [`enonce/`](enonce/enonce.md).

| | |
|---|---|
| **Services AWS** | TODO-ATELIER (par ex. S3, CloudShell) |
| **Durée de l'énoncé** | TODO-ATELIER |
| **SCP** | pas de SCP propre : [`SandboxServices`](../../organization/scp/SandboxServices.json), commune à tous les ateliers |
| **Politique étudiante** | [`iam_policies/Atelier-XXX-Etudiant.json`](iam_policies/Atelier-XXX-Etudiant.json) : droits du groupe ; elle entre aussi dans le plafond commun `Atelier-Plafond` |
| **Paramètres et scripts** | [`lab.sh`](lab.sh) (nom, Région, fonctions propres à l'atelier) ; la logique est commune : [`atelier.sh`](../../atelier.sh) et [`labs/_lib/`](../_lib/preparer.sh) |
| **Énoncé** | [`enonce/enonce.md`](enonce/enonce.md) (source de vérité) |

## Comment c'est protégé

| Garde-fou | Effet |
|---|---|
| Politique `Atelier-XXX-Etudiant` attachée au groupe `Atelier-XXX-Etudiants` | Donne les droits de l'atelier, uniquement sur `etuNN-*` |
| Le **plafond commun** `Atelier-Plafond` (fusion des politiques de tous les ateliers) posé comme **limite des autorisations** | Plafonne les étudiants et tout ce qu'ils créent ; les ateliers se cumulent |
| Création d'utilisateur ou de rôle seulement avec la limite + la balise `atelier-ns=etuNN` | Pas d'identité « libre » |
| `Deny` explicite sur l'utilisateur du prof, `OrganizationAccountAccessRole` et `Atelier-*` | Le prof et l'atelier sont intouchables |
| TODO-ATELIER garde-fous propres à l'atelier (types, tailles, Régions) | TODO-ATELIER |

## Préparer l'atelier

Prérequis : le compte sandbox existe ([`docs/sandbox-setup.md`](../../docs/sandbox-setup.md)).

1. **Vérifie la SCP** : les services de l'atelier doivent être dans `SandboxServices` (sinon, ajoute-les et mets à jour la politique dans Organizations).
2. **Prépare** depuis CloudShell, avec `prof-<prénom>` (ou en local avec l'AWS CLI et `--profil <nom>` : [`docs/execution-locale.md`](../../docs/execution-locale.md)) :
   ```bash
   PROF_USER=prof-<prénom> ./atelier.sh preparer xxx ~/etudiants.csv --plan   # contrôle la liste et affiche les espaces
   PROF_USER=prof-<prénom> ./atelier.sh preparer xxx ~/etudiants.csv
   ```
   Première préparation du compte ? Ajoute `REGLAGES_GLOBAUX=1` (politique de mots de passe, analyseur d'accès).
   La liste est un CSV d'Excel à deux colonnes `nom` et `prenom` (modèle : [`etudiants.exemple.csv`](../_lib/etudiants.exemple.csv) ;
   règles complètes en tête de [`etudiants.sh`](../_lib/etudiants.sh)) : gardez la même liste et le même `identifiants.csv` pour tous les ateliers.
3. **Teste** avec un faux étudiant et fais l'atelier en entier avant la séance.
4. **Distribue** à chaque étudiant **sa** ligne de `identifiants.csv` (créé à côté de la liste, jamais versionné).
5. **Après la séance** : `./atelier.sh nettoyer xxx` (simulation), puis `--go` (et `--tout` pour supprimer aussi les comptes étudiants).

## Côté étudiant

TODO-ATELIER résumé des particularités du compte partagé pour cet atelier (noms imposés, balises à poser, groupe de sécurité partagé, étapes à sauter).

## Modifier cet atelier

- Lance `make check` après chaque modification de politique (taille, JSON, scripts).
- Procédure complète : [`docs/ajouter-un-atelier.md`](../../docs/ajouter-un-atelier.md).

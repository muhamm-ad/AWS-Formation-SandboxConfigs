# Ajouter un atelier (S3, EC2, RDS…)

Un **atelier** = un ensemble de services AWS + un énoncé + une politique étudiante + des scripts.
Tout part du gabarit [`labs/_template/`](../labs/_template/README.md), qui reprend le mécanisme d'isolation de l'atelier IAM (espace `etuNN`, balise `atelier-ns`, limite des autorisations). Avant de commencer, lis [`architecture.md`](architecture.md) : les règles ci-dessous en découlent.

## Cycle de vie d'un atelier

```mermaid
flowchart TD
    A["make new-lab DIR=s3 NAME=S3<br/>copie le gabarit dans labs/s3/"] --> B["Concevoir<br/>services, garde-fous, énoncé"]
    B --> C["Service nouveau ?<br/>l'ajouter à SandboxServices"]
    B --> D["Écrire la politique étudiante<br/>iam_policies/Atelier-S3-Etudiant.json"]
    B --> E["Compléter les scripts<br/>et la tag policy partagée"]
    B --> F["Rédiger l'énoncé<br/>enonce/enonce.md"]
    C & D & E & F --> G["make check"]
    G -- erreur --> B
    G -- ok --> H["Tester sur le sandbox<br/>faux étudiant + énoncé complet"]
    H -- écart --> B
    H -- ok --> I["Séance :<br/>préparer, distribuer"]
    I --> J["Nettoyer"]
```

## 1. Conventions de nommage

`<Nom>` est un nom alphanumérique (`S3`, `EC2`, `RDS`, `Lambda`) ; `<dossier>` est le même en minuscules.

| Élément | Convention | Exemple (S3) |
|---|---|---|
| Dossier | `labs/<dossier>/` | `labs/s3/` |
| Politique étudiante = limite | `Atelier-<Nom>-Etudiant` | `Atelier-S3-Etudiant` |
| Groupe des étudiants | `Atelier-<Nom>-Etudiants` | `Atelier-S3-Etudiants` |
| Espace d'un étudiant | balise `atelier-ns=etuNN`, ressources nommées `etuNN-*` | `etu07-donnees` |
| Ressource partagée créée par le prof | `atelier-…` (minuscules) pour les ressources EC2/VPC, `Atelier-…` pour les politiques et groupes IAM | `atelier-ssh` |

> [!IMPORTANT]
> Les politiques et groupes IAM nommés `Atelier-*` sont **protégés par un** `Deny` **explicite** dans les politiques étudiantes :
> un étudiant ne peut ni les modifier, ni les supprimer. Garde ce préfixe pour tout ce qui doit rester intouchable.
> (L'atelier IAM, plus ancien, garde les noms `Atelier-Etudiant` / `Atelier-Etudiants`.)

## 2. Créer le squelette

```bash
make new-lab DIR=s3 NAME=S3     # ou : tools/nouvel-atelier.sh s3 S3
```

Le script copie `labs/_template/` vers `labs/s3/`, **renomme** les fichiers (`Atelier-XXX-Etudiant.json` →
`Atelier-S3-Etudiant.json`) et **remplace** les jetons :
`XXX` par `S3` (noms AWS, `Sid`) et `xxx` par `s3` (chemins). Il refuse d'écraser un atelier existant.

Les endroits à compléter sont marqués `TODO-ATELIER` :

```bash
grep -rn 'TODO-ATELIER' labs/s3
```

`make check` les signale en avertissement tant qu'il en reste.

## 3. Ce qu'il faut écrire

### 3.1 La SCP des services : `organization/scp/SandboxServices.json`

Il n'y a **pas de SCP par atelier** : une seule SCP, attachée au compte sandbox, ouvre les services de tous les ateliers.
Tu n'y touches que si l'atelier utilise un **service nouveau** (par exemple RDS), puis tu mets à jour la politique dans
Organizations.

- **Allow** : ajoute le service (`"rds:*"`, ou une liste d'actions) à `AllowWorkshopServices`. Le socle
[`AllowGlobalServicesAndConsole`](../organization/scp/AllowGlobalServicesAndConsole.json) autorise déjà IAM, STS,
CloudShell, Access Analyzer, la facturation, le support… : ne les répète pas.
- **Deny de garde-fous de coût** : types et tailles autorisés, services annexes coûteux… Un `Deny` gagne toujours ; il vaut
pour tous les ateliers et pour le prof. Un `Sid` alphanumérique en anglais par instruction.
- Les Régions sont déjà limitées par `LimitRegions` sur l'OU : inutile de les répéter.
- Contrainte : < 5 120 caractères (`make check` calcule la taille).
- La console appelle souvent des API de lecture inattendues : lis le message d'erreur lors des tests, il dit si c'est une SCP qui refuse.
- Conditions sur un ARN : `ArnLike` / `ArnNotLike` (contrôlé par `make check`).

### 3.2 La politique étudiante : `iam_policies/Atelier-<Nom>-Etudiant.json`

Elle joue **deux rôles** : politique du groupe `Atelier-<Nom>-Etudiants` **et** limite des autorisations des étudiants
(et de tout ce qu'ils créent). Le gabarit contient :

| Bloc (`Sid`) | À faire |
|---|---|
| `LectureGenerale` | Adapter : lectures utiles à l'atelier (`SERVICE:Describe*`, `List*`, `Get*`). |
| `ServiceXXXDansMonEspace` | **Écrire** : actions du service sur `…/${aws:PrincipalTag/atelier-ns}-`* (ou, pour les ressources sans nom, condition sur `aws:ResourceTag/atelier-ns`). |
| `IamDansMonEspace`, `CreerAvecLimiteEtEtiquette`, `ReposerLaMemeLimite`, `EtiquetteObligatoire` | **Garder** si les étudiants créent des utilisateurs, groupes ou rôles ; **retirer les quatre** sinon. Ne jamais en garder une partie : sans la condition « limite + balise », c'est une escalade de privilèges. |
| `ProtegerLeProfEtLAtelier`, `NePasSupprimerSonPropreCompte` | **Garder tels quels.** |

Règles :

- Aucun `Allow` sans lien avec l'espace de l'étudiant (nom `${aws:PrincipalTag/atelier-ns}-*`, balise de la ressource ou de la requête).
- Création d'une ressource à baliser : exige `aws:RequestTag/atelier-ns` = `${aws:PrincipalTag/atelier-ns}`.
- Les placeholders `ACCOUNT_ID` et `PROF_USER` sont remplacés par `preparer-atelier.sh` (ne les remplace pas dans le fichier).
- **Taille < 6 144 caractères** (limite des autorisations, c'est la limite des politiques gérées). `make check` calcule le pire cas.
- Une limite des autorisations est **unique par identité** : un étudiant n'a qu'une limite à la fois (voir [`architecture.md`](architecture.md#un-atelier-à-la-fois-pour-les-étudiants)).

### 3.3 La tag policy partagée

Si l'atelier crée de nouveaux types de ressources (`rds:db`, `s3:bucket`…), ajoute-les à
[`organization/tag-policies/AtelierTags.json`](../organization/tag-policies/AtelierTags.json)
(`enforced_for` pour l'application, `report_required_tag_for` pour le rapport). Tous les types ne sont pas
compatibles avec `enforced_for` (par exemple `iam:user` et `iam:role` ne le sont pas) : vérifie la page
*Services and resource types that support enforcement* de la documentation AWS Organizations.
Puis mets à jour la tag policy dans Organizations.

### 3.4 Les scripts : `scripts/`

- **Paramètres** en tête de chaque script (`LAB_NAME`, Région, noms de politique et de groupe) : déjà renseignés par `new-lab`.
- `preparer-atelier.sh` : écris `preparer_ressources_atelier()` pour les ressources **partagées** de l'atelier
(groupe de sécurité, compartiment de ressources, VPC…), de façon **idempotente** (vérifier l'existence avant de créer).
`REGLAGES_GLOBAUX=1` applique la politique de mots de passe et l'analyseur d'accès : à faire une fois pour le compte
(l'atelier IAM les fait déjà).
- `nettoyer-atelier.sh` : écris `nettoyer_ressources_atelier()` pour les ressources propres à l'atelier (bases, snapshots,
files…), **avant** le nettoyage générique. Filtre par balise `atelier-ns` ou préfixe `etuNN-`, jamais autrement. Utilise
`run <commande>` pour respecter la simulation.
- La lecture de la liste (CSV `nom;prenom`), l'attribution des espaces `etuNN` et l'écriture de `identifiants.csv` sont dans
[`labs/_lib/etudiants.sh`](../labs/_lib/etudiants.sh), **partagé** par tous les ateliers : ne le copie pas dans l'atelier.
Un étudiant garde son espace d'un atelier à l'autre (il est noté dans `identifiants.csv`) ; un étudiant déjà créé par un autre
atelier reçoit la limite et le groupe de ce nouvel atelier, sans nouveau mot de passe.
- Les options `--plan` et `--profil <nom>`, le contrôle des outils et l'affichage de l'identité AWS viennent aussi de `_lib` : les scripts
se lancent donc en local comme dans CloudShell ([`execution-locale.md`](execution-locale.md)). Garde `--profil` dans `nettoyer-atelier.sh`.
- Le nettoyage supprime **tout** ce qui commence par `etuNN-`, tous ateliers confondus.

### 3.5 L'énoncé : `enonce/enonce.md`

Le Markdown est la **source de vérité**. Suis la structure du gabarit (fiche, objectifs, scénario, rappels, déroulé en parties,
bonus, nettoyage, questions et annexe CLI):
encadrés `> [!NOTE]` / `[!TIP]` / `[!IMPORTANT]` / `[!WARNING]`, étiquettes `📸 **CAPTURE**`, tableaux de tests avec
colonne « Résultat attendu », noms de ressources en `code`, toujours préfixés `etuNN-`. Chaque action à tenter qui doit
être **refusée** est un point de contrôle de l'isolation : écris-la.

### 3.6 Le README de l'atelier

Guide enseignant : services, durée, fichiers, garde-fous, préparation pas à pas, résumé côté étudiant.
Modèle : [`labs/iam/README.md`](../labs/iam/README.md).

## 4. Quoi copier, quoi renommer, quoi modifier

| Dans le gabarit | Après `new-lab` | Action |
|---|---|---|
| `README.md` | `labs/<dossier>/README.md` | Compléter |
| `iam_policies/Atelier-XXX-Etudiant.json` | `iam_policies/Atelier-<Nom>-Etudiant.json` | Adapter (§ 3.2) |
| `scripts/preparer-atelier.sh` | idem | Compléter le hook |
| `scripts/nettoyer-atelier.sh` | idem | Compléter le hook |
| `enonce/enonce.md` | idem | Rédiger |
| — | `organization/scp/SandboxServices.json` | Ajouter le service s'il est nouveau (§ 3.1) |
| — | `organization/tag-policies/AtelierTags.json` | Ajouter les types de ressources |
| — | `README.md` (racine) | Ajouter une ligne au tableau des ateliers |

## 5. Contrôles automatiques

```bash
make check            # JSON, tailles, conventions, shellcheck, liens, secrets ; aussi lancé par GitHub Actions
make test             # scripts sans compte AWS (faux aws) : liste CSV, espaces, identifiants.csv, atelier généré
make validate-aws     # optionnel : IAM Access Analyzer (identifiants AWS requis)
```

## 6. Checklist de test avant la séance

À dérouler **sur le sandbox**, avec un faux étudiant (`etudiants.csv` d'une ligne), puis avec deux étudiants.

- [ ] `make check` et `make test` sont verts.
- [ ] `SandboxServices` est à jour dans Organizations (service ajouté, le cas échéant) ; le compte reste accessible (`OrganizationAccountAccessRole`, `prof-<prénom>`).
- [ ] `preparer-atelier.sh` s'exécute deux fois de suite sans erreur (idempotence).
- [ ] Le faux étudiant se connecte, change son mot de passe, voit sa limite et sa balise.
- [ ] L'**énoncé est déroulé en entier** avec ce compte : chaque action « Autorisé » fonctionne, chaque action « Refusé »
  ```
  est refusée **pour la bonne raison** (le message d'erreur nomme la SCP, la limite ou la politique).
  ```
- [ ] **Isolation** : avec deux étudiants, `etu01` ne voit pas, ne modifie pas et ne supprime pas ce qui est à `etu02`.
- [ ] Si les étudiants créent des identités : la création **sans limite ou sans balise est refusée**.
- [ ] **Protection du prof** : un étudiant ne peut modifier ni `prof-<prénom>`, ni `OrganizationAccountAccessRole`, ni `Atelier-`*.
- [ ] **Coût** : les ressources facturables sont plafonnées (type, taille) et résiliables ; le budget alerte.
- [ ] `nettoyer-atelier.sh` : la simulation liste ce qu'il faut ; avec `--go`, il ne reste rien en `etuNN-*`
  ```
  (EC2, S3, IAM, ressources propres à l'atelier) ; relancé, il ne trouve plus rien.
  ```

## 7. Mettre à jour la documentation

- Ajoute l'atelier au tableau du [`README.md`](../README.md) racine.
- Si l'atelier introduit un nouveau garde-fou ou une nouvelle règle, complète [`architecture.md`](architecture.md).
- Une anomalie constatée dans une politique existante se signale avant d'être corrigée.

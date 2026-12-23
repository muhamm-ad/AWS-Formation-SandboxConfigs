# AWS-Formation-SandboxConfigs

Configurations AWS pour donner des **ateliers pratiques** à des étudiants qui n'ont pas tous de compte AWS.
Tous travaillent dans **un compte sandbox dédié**, membre d'une organisation AWS et rangé dans une OU `Enseignement`.
Chaque étudiant a un utilisateur IAM `etuNN-<prénomnom>` et ne peut agir que dans son « espace » `etuNN-*`.

Le dépôt contient les politiques d'organisation communes (SCP, tag policy) et, pour chaque atelier, tout ce qu'il faut pour le **reproduire** : politique étudiante, scripts de préparation et de nettoyage, énoncé étudiant. Il est conçu pour **ajouter d'autres ateliers** (RDS, Lambda…) à partir d'un gabarit.

## Ateliers

### Ateliers actuels

| Atelier | Services | Guide enseignant | Énoncé étudiant |
|---|---|---|---|
| **IAM** | IAM, EC2 (`t3.micro`), S3, CloudShell | [`labs/iam/`](labs/iam/README.md) | [`enonce.md`](labs/iam/enonce/enonce.md) |
| **S3** | S3, CloudShell, Access Analyzer | [`labs/s3/`](labs/s3/README.md) | [`enonce.md`](labs/s3/enonce/enonce.md) |
| **EC2** | EC2 (`t3.micro`), EBS, AMI, rôle d'instance, CloudShell | [`labs/ec2/`](labs/ec2/README.md) | [`enonce.md`](labs/ec2/enonce/enonce.md) |
| **VPC** | VPC (partagé), EC2, Instance Connect Endpoint, CloudWatch Logs, CloudShell | [`labs/vpc/`](labs/vpc/README.md) | [`enonce.md`](labs/vpc/enonce/enonce.md) |

### Ajouter un atelier

Un nouvel atelier (RDS, Lambda…) part du gabarit [`labs/_template/`](labs/_template/README.md). Par exemple, pour RDS :

```bash
make new-lab DIR=rds NAME=RDS
```

La commande crée `labs/rds/`. Suis ensuite [`docs/ajouter-un-atelier.md`](docs/ajouter-un-atelier.md), puis ajoute l'atelier
au tableau des ateliers actuels.

## Comment les politiques s'empilent

```mermaid
flowchart TB
    ROOT["<b>Root</b><br/>FullAWSAccess<br/>ManagedAccountSecurityControlPolicy (AWS)"]
    OU["<b>OU Enseignement</b><br/>FullAWSAccess<br/>LimitRegions : Deny Régions, root, rôle d'accès"]
    ACC["<b>Compte sandbox</b><br/>AllowGlobalServicesAndConsole : socle (Allow)<br/>+ SandboxServices : services des ateliers (Allow + Deny de coût)<br/>AtelierTags"]
    ST["<b>Étudiant etuNN-prénomnom</b><br/>groupe Atelier-IAM-Etudiants (politique de l'atelier)<br/>limite : plafond commun Atelier-Plafond<br/>balise atelier-ns=etuNN"]
    ROOT --> OU --> ACC --> ST
```

- **Garde-fous par OU** (Régions, root) : en `Deny`, valables pour tous les comptes d'enseignement.
- **Liste d'autorisations par compte** : **une seule SCP de services** pour tous les ateliers ; on n'y touche que pour un service nouveau.
- **Isolation par étudiant** : espace `etuNN`, balise, limite des autorisations (le plafond commun de tous les ateliers), `Deny` sur le compte du prof.

Détails et règles d'évaluation : [`docs/architecture.md`](docs/architecture.md).

## Démarrage rapide

1. **Créer le compte sandbox**, les SCP et la tag policy, une fois : [`docs/sandbox-setup.md`](docs/sandbox-setup.md).
2. **Préparer un atelier** : le guide de [`labs/iam/`](labs/iam/README.md) (`./atelier.sh preparer iam`, test avec un faux étudiant, distribution des identifiants). CloudShell indisponible ? Les scripts se lancent aussi en local avec l'AWS CLI : [`docs/execution-locale.md`](docs/execution-locale.md).
3. **Après la séance** : `./atelier.sh nettoyer iam` (simulation, puis `--go`).

## Arborescence

```
README.md                 cette page
atelier.sh                point d'entrée : ./atelier.sh preparer|nettoyer <atelier> ...
Makefile                  make check | test | new-lab | validate-aws | odt | docx
docs/
  architecture.md         OU, SCP, RCP, tag policies, évaluation, isolation des étudiants
  sandbox-setup.md        création du compte sandbox, root, budget, utilisateur prof
  execution-locale.md     lancer les scripts en local avec l'AWS CLI (sans CloudShell)
  ajouter-un-atelier.md   procédure et checklist pour un nouvel atelier
organization/
  scp/                    LimitRegions (OU) ; socle et SandboxServices (compte sandbox)
  tag-policies/           AtelierTags (partagée par tous les ateliers)
labs/
  _template/              gabarit d'atelier (politique étudiante, lab.sh, énoncé)
  _lib/                   logique commune des scripts : préparer, nettoyer, plafond commun, liste d'étudiants CSV, espaces etuNN
  iam/ s3/ ec2/ vpc/      un dossier par atelier : README, lab.sh, iam_policies/, enonce/ (+ .odt), archive/
tools/                    check.sh, test-scripts.sh, nouvel-atelier.sh, validate-aws.sh, md2odt.py (énoncés .odt)
.github/workflows/        check.yml : make check et make test à chaque push
```

**Pourquoi cette organisation.** `organization/` contient ce qui est commun à tous les ateliers (garde-fous, socle, tag policy : une seule tag policy par clé de balise) ; `labs/<atelier>/` contient tout ce qui est propre à un atelier, de sorte qu'ajouter ou retirer un atelier ne touche qu'un dossier (et la SCP des services, seulement pour un service nouveau).

## Contrôles automatiques

```bash
make check
```

Vérifie le JSON, la taille des SCP (< 5 120 caractères minifiés), des tag policies (< 10 000) et des politiques IAM gérées (< 6 144), les conventions (`Sid`, opérateurs `ArnLike`), `shellcheck`, les liens relatifs des fichiers Markdown et l'absence de secrets (identifiants CSV, ID de compte, clés d'accès). Prérequis : `jq` ; `shellcheck` recommandé. Les mêmes contrôles tournent sur GitHub Actions ([`check.yml`](.github/workflows/check.yml)). `make validate-aws` (optionnel) passe les politiques dans IAM Access Analyzer.

```bash
make test
```

Teste les scripts **sans compte AWS** (faux `aws`) : lecture de la liste CSV, attribution des espaces `etuNN`, `identifiants.csv`, scripts de préparation et de nettoyage (dont les ateliers EC2 et VPC) et atelier généré depuis le gabarit.

## Énoncés au format LibreOffice

Le Markdown `enonce/enonce.md` est la source de vérité ; le `.odt` distribué aux étudiants se régénère après chaque modification :

```bash
make odt LAB=ec2
```

[`tools/md2odt.py`](tools/md2odt.py) (python3, sans dépendance) reprend la mise en page du document d'origine (`archive/`).
Il n'écrase pas un `.odt` qu'il n'a pas écrit lui-même ou que vous avez retouché avec LibreOffice : ajoutez `FORCE=1` pour le
remplacer. L'énoncé IAM a une mise en page retouchée à la main ; celui du S3 date d'avant ce script : `FORCE=1` la première fois.

## Confidentialité

Le dépôt ne contient **aucun** identifiant de compte réel, e-mail, mot de passe ni clé : seulement des placeholders (`<ID-du-compte>`, `<ID-sandbox>`, `ACCOUNT_ID`, `PROF_USER`). Les fichiers générés (`identifiants*.csv`, listes d'étudiants `etudiants*.csv`, PDF) sont dans [`.gitignore`](.gitignore).

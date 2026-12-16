# Exécuter les scripts en local (sans CloudShell)

Le script `atelier.sh` (préparer et nettoyer un atelier) ne dépend pas de CloudShell : c'est un script bash qui
appellent l'AWS CLI. Si CloudShell est indisponible (vérification du compte en cours, restriction, panne), on les lance depuis
son propre poste, **avec les mêmes commandes**, plus l'option `--profil <nom>` pour désigner le compte.

| | CloudShell | En local |
|---|---|---|
| Identifiants | ceux de la session de console | un **profil** AWS CLI (`--profil sandbox`) |
| Outils (bash, awk, sed, openssl, jq…) | déjà installés | à vérifier (§ 1) ; le script les contrôle au démarrage |
| Liste des étudiants, `identifiants.csv` | *Upload file* / *Download file* | un dossier du poste, **hors du dépôt** |

> [!WARNING]
> **Le piège du local : se tromper de compte.** Sans `--profil`, l'AWS CLI utilise le profil par défaut du poste, qui peut
> pointer vers le compte de gestion ou un compte personnel. Passe toujours `--profil`, lance d'abord `--plan` et relis la ligne
> « Identité AWS » affichée par le script. Garde-fou existant : le script s'arrête si `PROF_USER` n'existe pas dans le compte.

## 1. Prérequis

| Outil | Version | Installation |
|---|---|---|
| bash | ≥ 4.4 | Linux : déjà là. macOS : `brew install bash` (le bash 3.2 du système ne convient pas). Windows : WSL 2 |
| AWS CLI | v2, **≥ 2.32** pour `aws login` | [installateur officiel](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) ; macOS : `brew install awscli` |
| `awk`, `iconv`, `openssl` | courants | Linux : présents ; macOS : présents ou `brew install gawk openssl` |
| `jq` | courant | Linux : `apt install jq` ; macOS : `brew install jq` (assemble le plafond commun des ateliers) |
| `sed` **GNU** | — | Linux : déjà là. macOS : `brew install gnu-sed`, puis ajoute `$(brew --prefix)/opt/gnu-sed/libexec/gnubin` en tête du `PATH` |

```bash
bash --version | head -1
aws --version
sed --version | head -1      # doit afficher « GNU sed »
```

Si un outil manque, le script s'arrête avant toute action avec la liste de ce qui manque. Sous Windows, passe par WSL 2
(non éprouvé avec Git Bash).

## 2. Obtenir un profil AWS CLI pour le sandbox

Il faut des identifiants **du compte sandbox** avec les droits d'administration. Trois voies, de la plus simple à la moins
recommandée.

### Voie A : `aws login` avec `prof-<prénom>` (recommandée)

Une fois `prof-<prénom>` créé ([`sandbox-setup.md`](sandbox-setup.md), étape 5), la CLI peut utiliser ses identifiants de
console : aucune clé d'accès durable à stocker, la CLI reçoit des identifiants temporaires qu'elle renouvelle.

```bash
aws login --profile sandbox
```

Le navigateur s'ouvre : choisis la connexion **utilisateur IAM**, saisis l'ID du compte `<ID-sandbox>`, le nom
`prof-<prénom>`, le mot de passe (et la MFA si elle est activée). Si la Région est demandée : `eu-west-3`.
Sur une machine sans navigateur : `aws login --remote --profile sandbox`. Pour terminer : `aws logout --profile sandbox`.
([documentation AWS](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html))

### Voie B : rôle `OrganizationAccountAccessRole` depuis le compte de gestion

Indispensable la toute première fois si `prof-<prénom>` n'existe pas encore. Dans `~/.aws/config` :

```ini
[profile gestion]
# identifiants du compte de gestion (ex. : aws configure sso)
region = eu-west-3

[profile sandbox]
role_arn = arn:aws:iam::<ID-sandbox>:role/OrganizationAccountAccessRole
source_profile = gestion
region = eu-west-3
```

L'identité affichée est alors celle du rôle (`assumed-role/OrganizationAccountAccessRole/…`), administrateur du sandbox.
([documentation AWS](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-role.html))

### Voie C : clés d'accès de `prof-<prénom>` (déconseillée)

Une clé d'accès est un secret durable. Si tu n'as pas d'autre choix, crée-la pour `prof-<prénom>` seulement, garde-la dans
`aws configure --profile sandbox`, et **supprime-la** après la séance. Jamais pour un étudiant.

## 3. Vérifier avant de lancer

```bash
aws sts get-caller-identity --profile sandbox          # le compte doit être <ID-sandbox>, pas le compte de gestion
aws iam get-user --user-name prof-<prénom> --profile sandbox
```

## 4. Lancer

Garde la liste et `identifiants.csv` dans un dossier **hors du dépôt** : `identifiants.csv` est écrit à côté de la liste
(droits `600`), et il n'y a plus ni envoi ni téléchargement de fichier.

```bash
git clone <URL-du-dépôt> && cd <dépôt>
mkdir -p ~/classe                       # y mettre etudiants.csv (export d'Excel)

PROF_USER=prof-<prénom> ./atelier.sh preparer iam ~/classe/etudiants.csv --profil sandbox --plan   # plan, ne crée rien
PROF_USER=prof-<prénom> ./atelier.sh preparer iam ~/classe/etudiants.csv --profil sandbox

./atelier.sh nettoyer iam --profil sandbox           # simulation
./atelier.sh nettoyer iam --profil sandbox --go      # suppression
```

`--profil sandbox` équivaut à `AWS_PROFILE=sandbox` et se combine avec les autres options. `atelier.sh nettoyer` refuse
maintenant toute option inconnue (une faute de frappe sur `--go` ne passe plus inaperçue).

## 5. Dépannage

| Message ou symptôme | Cause et remède |
|---|---|
| `Outils manquants : …` | Installer l'outil (§ 1). |
| `bash ≥ 4.4 requis` | macOS : `brew install bash`, puis relancer avec ce bash (`/opt/homebrew/bin/bash ./atelier.sh preparer …`). |
| `GNU sed est requis` | macOS : `brew install gnu-sed` et `gnubin` en tête du `PATH`. |
| `Identifiants AWS absents ou expirés` | Relancer `aws login --profile sandbox` (voie A) ou rouvrir la session (voie B). Les scripts sont relançables sans risque. |
| `L'utilisateur prof-… n'existe pas` | Mauvais compte ou mauvais profil : refaire le § 3. |
| `AccessDenied` « no service control policy allows… » | Région hors Paris / `us-east-1` : mettre `region = eu-west-3` dans le profil. |
| `Option inconnue` | Options valides : `--plan` et `--profil <nom>` (préparation) ; `--go`, `--tout` et `--profil <nom>` (nettoyage). |

## Limites

- **Côté étudiants**, l'énoncé de l'atelier IAM utilise CloudShell pour son bonus en ligne de commande (les étudiants n'ont pas
  de clés d'accès). Si CloudShell reste indisponible, ce bonus est à sauter ou à faire passer par la console.
- Ce mode local n'a pas été éprouvé sur un vrai compte.
  `make test` le couvre avec un faux `aws` (profil transmis, outils manquants, identifiants absents).

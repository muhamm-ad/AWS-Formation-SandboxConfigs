# Atelier : gérer les identités et les accès avec AWS IAM

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027 · VERSION COMPTE PARTAGÉ**

*Utilisateurs, groupes, politiques, MFA et rôles : construire pas à pas les accès d’une petite entreprise, puis vérifier qu’ils respectent le principe du moindre privilège.*

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 2 h 30 environ (parties A à I), plus les défis bonus |
| **Prérequis** | Les identifiants donnés par l’enseignant : votre utilisateur `etuNN-<prénomnom>` (prénom et nom collés, sans accent, en minuscules : `etu01-fatoundiaye`), un mot de passe temporaire et l’URL de connexion du compte de l’atelier<br>Un smartphone avec une application d’authentification, ou une clé d’accès (passkey)<br>AWS CLI : facultatif, utilisée depuis CloudShell dans la console (annexe) |
| **Coût** | Rien à payer : tout se fait sur le compte de l’atelier. La partie H lance une petite instance EC2 (t3.micro uniquement) pendant quelques minutes. Résiliez-la à la fin (section 6). |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes.

> [!IMPORTANT]
> **Travailler sur le compte partagé de l’atelier**
>
> Tout le groupe travaille sur le même compte AWS : celui de l’atelier. L’enseignant vous attribue un **espace** (`etu01`, `etu02`…). Dans tout l’énoncé, remplacez `etuNN` par le vôtre.
>
> Vous ne pouvez créer, modifier ou supprimer que ce dont le nom commence par `etuNN-` : utilisateurs, groupes, politiques, rôles, compartiments S3, dispositifs MFA. Les ressources des autres étudiants et celles de l’enseignant vous sont interdites.
>
> À chaque création d’un **utilisateur** ou d’un **rôle**, posez la limite des autorisations `Atelier-Plafond` et la balise `atelier-ns` = votre espace. Sans elles, AWS refuse la création. C’est voulu : la question 9 vous demandera pourquoi.
>
> Pour alléger les tableaux, awa, moussa et khady désignent vos utilisateurs `etuNN-awa`, `etuNN-moussa` et `etuNN-khady`.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Comprendre pourquoi le compte root ne sert pas au quotidien et travailler avec votre propre utilisateur IAM ;
- Organiser les permissions avec des **groupes** plutôt qu’utilisateur par utilisateur ;
- Vérifier concrètement le **moindre privilège** : ce qui est autorisé, ce qui est refusé, et pourquoi ;
- Activer la **MFA** et définir une **politique de mots de passe** ;
- Écrire une **politique JSON** personnalisée et constater qu’un refus explicite l’emporte toujours ;
- Comprendre comment une limite des autorisations empêche l’escalade de privilèges ;
- Donner des droits à une application avec un **rôle IAM**, sans aucune clé d’accès ;
- Contrôler les accès avec le rapport d’identifiants et **IAM Access Analyzer**.

## 2. Le scénario : TerangaShop

TerangaShop est une jeune boutique en ligne dakaroise (entreprise fictive). Elle vient d’ouvrir son compte AWS et vous recrute comme responsable cloud. Votre mission : donner à chaque membre de l’équipe **exactement** les accès dont il a besoin, et rien de plus.

| **Personne** | **Rôle dans l’équipe** | **Ce dont elle a besoin** |
|----|----|----|
| Vous (`etuNN-<prénomnom>`) | Responsable cloud | Administrer l’espace etuNN de l’entreprise |
| **Awa** | Développeuse | Consulter les serveurs EC2, lire et déposer des documents dans le compartiment S3 du projet |
| **Moussa** | Développeur et exploitation | Les mêmes droits qu’Awa, plus l’administration du compte |
| **Khady** | Auditrice sécurité | Consulter la configuration de sécurité, sans rien pouvoir modifier |

**Architecture cible** à la fin de l’atelier :

![Architecture cible : utilisateurs, groupes, politiques et rôle EC2 de TerangaShop](../images/architecture-cible.png)

## 3. Rappels essentiels

IAM (Identity and Access Management) décide **qui** peut faire **quoi** sur **quelles ressources** de votre compte AWS. C’est un service **global** (pas de Région à choisir) et **gratuit**. Par défaut, il **refuse tout** : une identité n’a aucun droit tant qu’une politique ne l’autorise pas explicitement.

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **Utilisateur root** | L’identité créée avec le compte (e-mail + mot de passe) | Accès total. MFA obligatoire. À réserver aux tâches exceptionnelles. |
| **Utilisateur IAM** | Une personne ou une application, avec des identifiants permanents | Pour les humains, AWS recommande désormais IAM Identity Center (voir bonus 3). |
| **Groupe** | Un ensemble d’utilisateurs | On attache les politiques au groupe. Un groupe ne peut pas contenir d’autres groupes. |
| **Rôle** | Une identité sans mot de passe ni clé, que l’on « endosse » | Fournit des identifiants temporaires. Idéal pour EC2, Lambda ou un autre compte. |
| **Politique** | Un document JSON qui autorise (Allow) ou refuse (Deny) des actions | Une politique n’est pas une identité : on l’attache à une identité ou à une ressource. |
| **Limite des autorisations** | Une politique qui fixe le maximum de droits qu’une identité peut avoir | Elle n’accorde rien : les droits réels sont l’intersection de ses politiques et de la limite. |

**Comment AWS décide** (version simplifiée, valable pour cet atelier) :

![Logique d’évaluation : refus explicite, puis SCP et RCP, puis autorisation explicite, sinon refus implicite](../images/logique-evaluation.png)

*Le compte de l’atelier fait partie d’une organisation AWS Organizations : l’enseignant y applique des SCP (par exemple, seule la Région Europe (Paris) est autorisée). Pour les actions de l’atelier, la deuxième question est donc « oui ». Une vérification s’y ajoute : la limite des autorisations, qui plafonne vos droits et ceux des utilisateurs que vous créez.*

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter et découvrir votre espace (10 min)

1. Ouvrez l’**URL de connexion** donnée par l’enseignant (de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`) et connectez-vous avec `etuNN-<prénomnom>` et le mot de passe temporaire.
2. Choisissez votre nouveau mot de passe. La politique du compte exige au moins **14 caractères**, avec majuscule, minuscule, chiffre et caractère spécial.
3. **IAM** → **Utilisateurs** → `etuNN-<prénomnom>`. Repérez la **limite des autorisations** `Atelier-Plafond` et la **balise** `atelier-ns`, dont la valeur est votre espace.
4. Recommandé : onglet **Informations d’identification de sécurité** → **Attribuer un dispositif MFA**, nom `etuNN-<prénomnom>-mfa` (même méthode qu’à la partie F).

> [!IMPORTANT]
> **Point de contrôle**
>
> La page de votre utilisateur affiche la limite des autorisations `Atelier-Plafond` et la balise `atelier-ns`.

📸 **CAPTURE** — *La page de votre utilisateur, avec sa limite et sa balise (masquez l’identifiant du compte).*

> [!NOTE]
> **C’est quoi `Atelier-Plafond` ?**
>
> C’est la **limite des autorisations** commune à tous les ateliers du compte. Elle n’accorde aucun droit : vos droits viennent de vos groupes, et la limite en fixe le maximum. Si vous ouvrez cette politique, il est normal d’y voir des services d’autres ateliers. Vous ne pouvez pas la modifier. Choisissez-la pour **chaque** utilisateur et **chaque** rôle que vous créez.

### Partie A — Créer le groupe des administrateurs (10 min)

Objectif : préparer le groupe des administrateurs de TerangaShop. Votre propre administrateur existe déjà : c’est votre utilisateur `etuNN-<prénomnom>`, créé par l’enseignant.

1. Dans la barre de recherche de la console, tapez **IAM** et ouvrez le service.
2. Menu de gauche → **Groupes d’utilisateurs** → **Créer un groupe**. Nom : `etuNN-Administrateurs`. Dans la liste des politiques, cherchez et cochez `AdministratorAccess`. Cliquez sur **Créer un groupe**.
3. Repérez l’**URL de connexion** du compte : **IAM** → **Tableau de bord**, encadré **Compte AWS**. Vous en aurez besoin en partie D. Ne créez pas d’alias de compte : c’est un réglage global, réservé à l’enseignant.

> [!NOTE]
> **Pourquoi ?**
>
> Dans votre propre compte AWS, la première étape serait de sécuriser le root, puis de créer un administrateur personnel : le root peut tout faire, y compris fermer le compte, et aucune politique ne peut le limiter. Ici, le root appartient à l’enseignant. **Vous travaillez avec `etuNN-<prénomnom>`**, qui a beaucoup de droits, mais seulement dans votre espace, grâce à sa limite des autorisations.

📸 **CAPTURE** — *Le groupe etuNN-Administrateurs avec la politique AdministratorAccess.*

### Partie B — Créer les groupes métier (10 min)

Créez les deux groupes suivants, comme à l’étape A.2, en préfixant leur nom par votre espace : **Groupes d’utilisateurs** → **Créer un groupe** → nom → filtrez la liste des politiques par nom et cochez-les → **Créer un groupe**.

| **Groupe** | **Politique(s) à attacher** | **Membres prévus** |
|----|----|----|
| `etuNN-Developpeurs` | `AmazonEC2ReadOnlyAccess`<br>(une politique personnalisée s’ajoutera en partie G) | Awa, Moussa |
| `etuNN-Auditeurs` | `SecurityAudit` | Khady |

> [!WARNING]
> **Attention**
>
> L’ancienne version de cet atelier attachait `AmazonEC2FullAccess` et `IAMFullAccess` **directement** à un utilisateur. C’est à éviter pour deux raisons :
>
> - les droits attachés à une personne se gèrent mal : on les oublie quand elle change de poste ;
> - `IAMFullAccess` permet de créer des utilisateurs et de s’attribuer soi-même `AdministratorAccess`. C’est une **escalade de privilèges** : ce droit équivaut en pratique à être administrateur.

### Partie C — Créer les utilisateurs et les placer dans les groupes (15 min)

#### Méthode 1 : choisir le groupe pendant la création (Awa et Khady)

1. **Utilisateurs** → **Créer un utilisateur** → nom `etuNN-awa`.
2. Cochez l’accès à la console, choisissez **Je souhaite créer un utilisateur IAM**, puis **Mot de passe généré automatiquement**.
3. Laissez cochée l’option **Les utilisateurs doivent créer un nouveau mot de passe lors de la prochaine connexion**. → **Suivant**.
4. **Ajouter un utilisateur au groupe** → cochez `etuNN-Developpeurs`. Plus bas sur la même page, dépliez **Définir une limite des autorisations** → **Utiliser une limite des autorisations** → cochez `Atelier-Plafond` → **Suivant**.
5. Page de vérification → **Balises** → **Ajouter une nouvelle balise** : clé `atelier-ns`, valeur votre espace (par exemple `etu07`) → **Créer un utilisateur**.
6. Sur la page finale, **téléchargez le fichier .csv** ou notez le mot de passe : il ne sera plus affiché.
7. Recommencez pour `etuNN-khady`, dans le groupe `etuNN-Auditeurs`, avec la même limite et la même balise.
8. Créez enfin `etuNN-moussa` **sans l’ajouter à aucun groupe** (option **Attacher directement des politiques**, sans en cocher aucune), toujours avec la limite et la balise : vous l’ajouterez avec la méthode 2.
9. Essayez maintenant de créer `etuNN-test` **sans** limite des autorisations : la création doit être refusée. Notez l’action indiquée dans le message d’erreur.

#### Méthode 2 : ajouter un utilisateur à un groupe existant (Moussa)

1. **Groupes d’utilisateurs** → cliquez sur `etuNN-Developpeurs` → onglet **Utilisateurs** → **Ajouter des utilisateurs**.
2. Cochez `etuNN-moussa` → **Ajouter des utilisateurs**.
3. Faites l’inverse pour le groupe `etuNN-Administrateurs` : partez cette fois de l’utilisateur. **Utilisateurs** → `etuNN-moussa` → onglet **Groupes** → **Ajouter l’utilisateur aux groupes** → cochez `etuNN-Administrateurs`.

> [!IMPORTANT]
> **Point de contrôle**
>
> Dans la liste **Groupes d’utilisateurs**, vos groupes affichent : `etuNN-Administrateurs` 1 membre, `etuNN-Developpeurs` 2 membres, `etuNN-Auditeurs` 1 membre. Vous voyez aussi les groupes des autres étudiants, sans pouvoir les modifier.

📸 **CAPTURE** — *Vos trois groupes avec leur nombre de membres, et le refus obtenu pour etuNN-test.*

### Partie D — Tester le moindre privilège (20 min)

Ouvrez une **fenêtre de navigation privée**, rendez-vous sur l’URL de connexion du compte (partie A) et connectez-vous successivement avec `etuNN-khady` puis `etuNN-awa`. Changez le mot de passe demandé à la première connexion. Pour chaque action, notez le résultat obtenu.

| **#** | **Utilisateur** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|----|
| 1 | khady | IAM → Utilisateurs : afficher la liste | Autorisé : `SecurityAudit` permet de lire la configuration |  |
| 2 | khady | IAM → Créer un utilisateur | Refusé : aucune politique ne le permet (refus implicite) |  |
| 3 | awa | EC2 → Instances : consulter la liste | Autorisé : `AmazonEC2ReadOnlyAccess` |  |
| 4 | awa | EC2 → Lancer une instance | Refusé : lecture seule |  |
| 5 | awa | S3 → Créer un compartiment | Refusé : aucun droit S3 pour l’instant |  |

> [!TIP]
> **Astuce**
>
> Lisez attentivement les messages d’erreur : ils indiquent l’action refusée, par exemple `iam:CreateUser`. C’est le réflexe à avoir pour diagnostiquer un problème de droits.

📸 **CAPTURE** — *Le message de refus obtenu au test n° 2 ou n° 4.*

### Partie E — Examiner la politique de mots de passe (10 min)

La politique de mots de passe s’applique à tout le compte : l’enseignant l’a déjà réglée comme ci-dessous. Consultez-la : **IAM** → **Paramètres du compte** → **Politique de mot de passe**. Essayez ensuite **Modifier** : quelle action le message de refus indique-t-il ?

| **Paramètre** | **Valeur** | **Commentaire** |
|----|----|----|
| Longueur minimale | 14 caractères | L’énoncé initial demandait 8 ; 14 est aujourd’hui la recommandation courante |
| Au moins une majuscule | Oui |  |
| Au moins une minuscule | Oui |  |
| Au moins un chiffre | Oui |  |
| Au moins un caractère non alphanumérique | Oui | Par exemple ! @ \# \$ % |
| Empêcher la réutilisation | 5 derniers mots de passe |  |
| Expiration | Désactivée | Les recommandations actuelles (NIST SP 800-63B) préfèrent la MFA à un changement forcé régulier |

**Test :** connectez-vous pour la première fois avec `etuNN-moussa` et essayez le nouveau mot de passe `Teranga2026`. Il doit être refusé (trop court, pas de caractère spécial).

📸 **CAPTURE** — *La politique de mots de passe affichée et le refus obtenu en essayant de la modifier.*

### Partie F — Activer la MFA pour un utilisateur (10 min)

1. Avec `etuNN-<prénomnom>` : **Utilisateurs** → `etuNN-awa` → onglet **Informations d’identification de sécurité**.
2. Section **Authentification multifacteur (MFA)** → **Attribuer un dispositif MFA**. Nom du dispositif : `etuNN-awa-telephone` (il doit commencer par votre espace).
3. Choisissez le type : **Clé d’accès ou clé de sécurité** (passkey, résistante au phishing) ou **Application d’authentification**.
4. Avec une application : scannez le code QR, puis saisissez **deux codes consécutifs**. → **Ajouter la MFA**.
5. Reconnectez-vous avec `etuNN-awa` dans la fenêtre privée : un code MFA est désormais demandé.

> [!IMPORTANT]
> **Point de contrôle**
>
> La liste des utilisateurs affiche la MFA comme active pour `etuNN-awa` (et pour `etuNN-<prénomnom>` si vous l’avez activée à l’étape 0). AWS accepte jusqu’à 8 dispositifs MFA par utilisateur : en entreprise, on en enregistre au moins deux pour ne pas être bloqué en cas de perte.

📸 **CAPTURE** — *La page d’awa montrant le dispositif MFA.*

### Partie G — Écrire une politique personnalisée en JSON (25 min)

Objectif : donner aux développeurs l’accès à **un seul** compartiment S3, en lecture et en écriture, mais **sans pouvoir rien supprimer**.

#### G.1 Créer le compartiment du projet

1. **S3** → **Créer un compartiment**. Nom : `etuNN-terangashop-<initiales>` (le nom doit être unique au monde et commencer par votre espace, par exemple `etu07-terangashop-fd`). Région : **Europe (Paris) eu-west-3**.
2. Laissez **Bloquer tout l’accès public** coché → **Créer un compartiment**.
3. Ouvrez le compartiment et chargez un petit fichier `test.txt`.

#### G.2 Créer la politique

**IAM** → **Politiques** → **Créer une politique** → onglet **JSON**. Collez le document suivant en remplaçant `etuNN` et `<initiales>` aux deux endroits :

**TerangaShop-S3-Projet.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "VoirLaListeDesCompartiments",
      "Effect": "Allow",
      "Action": ["s3:ListAllMyBuckets", "s3:GetBucketLocation"],
      "Resource": "*"
    },
    {
      "Sid": "ListerLeCompartimentDuProjet",
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::etuNN-terangashop-<initiales>"
    },
    {
      "Sid": "LireEtDeposerDesFichiers",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::etuNN-terangashop-<initiales>/*"
    },
    {
      "Sid": "InterdireToutesSuppressions",
      "Effect": "Deny",
      "Action": ["s3:DeleteObject", "s3:DeleteBucket"],
      "Resource": "*"
    }
  ]
}
```

1. Cliquez sur **Suivant**, nommez la politique `etuNN-TerangaShop-S3-Projet`, puis **Créer une politique**.
2. **Groupes d’utilisateurs** → `etuNN-Developpeurs` → onglet **Autorisations** → **Ajouter des autorisations** → **Attacher des politiques** → cochez `etuNN-TerangaShop-S3-Projet`.

#### G.3 Tester

| **#** | **Utilisateur** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|----|
| 6 | awa | Télécharger `test.txt` | Autorisé |  |
| 7 | awa | Charger un nouveau fichier | Autorisé |  |
| 8 | awa | Supprimer `test.txt` | Refusé : le Deny explicite l’emporte |  |
| 9 | awa | Ouvrir le compartiment d’un autre étudiant | Refusé : refus implicite |  |
| 10 | moussa | Supprimer `test.txt` | **Refusé, alors que Moussa est administrateur** |  |

> [!NOTE]
> **Pourquoi ?**
>
> Moussa a `AdministratorAccess` grâce au groupe `etuNN-Administrateurs`, mais il hérite aussi du **Deny** du groupe `etuNN-Developpeurs`. Un refus explicite l’emporte toujours sur une autorisation, quelle qu’elle soit. Votre utilisateur `etuNN-<prénomnom>`, qui n’est pas dans `etuNN-Developpeurs`, peut, lui, supprimer le fichier.

**Vérification sans se connecter :** ouvrez le **simulateur de politiques** IAM (`https://policysim.aws.amazon.com`), sélectionnez l’utilisateur `etuNN-awa`, le service **S3** et l’action `DeleteObject`, puis lancez la simulation : le résultat doit être **denied**.

> [!NOTE]
> **Remarque**
>
> La console S3 peut afficher des avertissements sur certains onglets du compartiment (propriétés, autorisations) : la politique ne donne volontairement pas ces droits. Ce n’est pas une erreur.

📸 **CAPTURE** — *Le refus du test n° 10 et le résultat du simulateur de politiques.*

### Partie H — Un rôle IAM pour une instance EC2 (25 min)

Objectif : permettre à un programme qui tourne sur un serveur EC2 de lire S3, **sans copier la moindre clé d’accès** sur ce serveur.

#### H.1 Créer le rôle

1. **IAM** → **Rôles** → **Créer un rôle**. Type d’entité de confiance : **Service AWS**. Cas d’utilisation : **EC2** → **Suivant**.
2. Cochez la politique `AmazonS3ReadOnlyAccess`. Plus bas, dépliez **Définir une limite des autorisations** et choisissez `Atelier-Plafond` → **Suivant**.
3. Nom du rôle : `etuNN-ec2-lecture-s3`. Section **Balises** : ajoutez `atelier-ns` = votre espace. Avant de valider, lisez la **politique d’approbation** affichée : elle autorise le service `ec2.amazonaws.com` à exécuter `sts:AssumeRole`. → **Créer un rôle**.

#### H.2 Lancer une instance avec ce rôle

1. Vérifiez que la Région sélectionnée en haut à droite est **Europe (Paris)**. **EC2** → **Lancer une instance**. Nom : `etuNN-atelier-iam`.
2. Toujours dans **Nom et balises** → **Ajouter des balises supplémentaires** : clé `atelier-ns`, valeur votre espace, types de ressources **Instances**. Sans cette balise, le lancement est refusé.
3. Image : **Amazon Linux 2023**. Type : **t3.micro**. Paire de clés : **Continuer sans paire de clés**.
4. Paramètres réseau → **Modifier** → **Sélectionner un groupe de sécurité existant** → `atelier-ssh`. Ce groupe, préparé par l’enseignant, n’autorise SSH que depuis EC2 Instance Connect.
5. **Détails avancés** → **Profil d’instance IAM** : choisissez `etuNN-ec2-lecture-s3`. → **Lancer l’instance**.
6. Quand l’instance est **En cours d’exécution** : sélectionnez-la → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter**.

#### H.3 Observer

Dans le terminal qui s’ouvre, tapez :

**terminal — EC2 Instance Connect**

```bash
aws sts get-caller-identity          # qui suis-je ?
aws s3 ls                            # lister les compartiments : autorisé
aws s3 ls s3://etuNN-terangashop-<initiales>
aws s3 mb s3://test-$RANDOM          # créer un compartiment : refusé
ls ~/.aws                            # aucun fichier d'identifiants
```

> [!IMPORTANT]
> **Point de contrôle**
>
> `get-caller-identity` affiche un ARN contenant `assumed-role/etuNN-ec2-lecture-s3` : la CLI utilise le rôle.
>
> La création du compartiment échoue avec **AccessDenied** : le rôle est en lecture seule.
>
> Le dossier `~/.aws` n’existe pas : les identifiants sont temporaires, fournis et renouvelés automatiquement par le service de métadonnées de l’instance.

📸 **CAPTURE** — *Le résultat des cinq commandes.*

### Partie I — Contrôler les accès (10 min)

1. **IAM** → **Rapport sur les informations d’identification** → **Télécharger le rapport** (fichier CSV). Repérez les colonnes `password_enabled`, `mfa_active` et `access_key_1_active`. Qui n’a pas encore de MFA ?
2. **IAM** → **Utilisateurs** → `etuNN-khady` → onglet **Dernier accès** : quels services a-t-elle réellement utilisés ?
3. Région **Europe (Paris)** → **IAM** → **Analyseur d’accès** : ouvrez l’analyseur `atelier-analyseur` créé par l’enseignant (type **Accès externe**, zone de confiance **Compte actuel**) et consultez les résultats. Votre compartiment, resté privé, ne doit pas apparaître comme partagé.

> [!WARNING]
> **Attention**
>
> Créer un analyseur est réservé à l’enseignant. L’analyse des **accès externes** est gratuite ; celles des **accès inutilisés** et des **accès internes** sont payantes et ne sont pas activées.

📸 **CAPTURE** — *Le rapport d’identifiants ouvert dans un tableur (masquez l’identifiant du compte).*

## 5. Défis bonus

### Bonus 1 — Obliger les développeurs à utiliser la MFA

Créez une politique `etuNN-Exiger-MFA` et attachez-la au groupe `etuNN-Developpeurs`. Elle refuse toute action quand la session n’a pas été ouverte avec la MFA, sauf celles qui servent à configurer la MFA et à changer de mot de passe :

**Exiger-MFA.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "RefuserSansMFA",
    "Effect": "Deny",
    "NotAction": [
      "iam:CreateVirtualMFADevice", "iam:EnableMFADevice",
      "iam:GetUser", "iam:ListMFADevices", "iam:ListVirtualMFADevices",
      "iam:ResyncMFADevice", "iam:ChangePassword",
      "iam:GetAccountPasswordPolicy", "sts:GetSessionToken"
    ],
    "Resource": "*",
    "Condition": {
      "BoolIfExists": { "aws:MultiFactorAuthPresent": "false" }
    }
  }]
}
```

Testez avec `etuNN-moussa`, qui n’a pas encore de MFA : que se passe-t-il ? Expliquez le rôle de `NotAction` et de `BoolIfExists`.

### Bonus 2 — Refaire les parties B à D en ligne de commande

Ouvrez **CloudShell** (icône de terminal en haut de la console, Région Europe (Paris)) : la CLI y utilise déjà votre identité, sans clé d’accès. Lancez les commandes de l’annexe, puis comparez avec la console : qu’est-ce qui est plus rapide ? plus facile à relire ? à rejouer ?

### Bonus 3 — Découvrir IAM Identity Center (démonstration)

**IAM Identity Center** se configure au niveau de l’organisation : l’enseignant en fait la démonstration, avec le **portail d’accès** et un ensemble d’autorisations `ReadOnlyAccess`. En trois phrases : pourquoi AWS recommande-t-il cette approche pour les humains plutôt que des utilisateurs IAM ?

## 6. Nettoyage (obligatoire)

Avec votre utilisateur `etuNN-<prénomnom>`, dans cet ordre :

|  | **Action** | **Où** |
|----|----|----|
| ☐ | Résilier l’instance `etuNN-atelier-iam` | EC2 → Instances → État de l’instance → Résilier |
| ☐ | Ne pas supprimer le groupe de sécurité `atelier-ssh` : il est partagé | — |
| ☐ | Vider puis supprimer le compartiment `etuNN-terangashop-<initiales>` | S3 → Vider, puis Supprimer |
| ☐ | Supprimer le rôle `etuNN-ec2-lecture-s3` | IAM → Rôles |
| ☐ | Supprimer les utilisateurs `etuNN-awa`, `etuNN-moussa`, `etuNN-khady` | IAM → Utilisateurs |
| ☐ | Supprimer les groupes `etuNN-Developpeurs`, `etuNN-Auditeurs`, `etuNN-Administrateurs` et les politiques `etuNN-TerangaShop-S3-Projet`, `etuNN-Exiger-MFA` | IAM → Groupes d’utilisateurs, puis Politiques |
| ☐ | Ne pas supprimer l’analyseur `atelier-analyseur` : il appartient à l’enseignant | — |
| ☐ | Garder votre utilisateur `etuNN-<prénomnom>` : sa suppression est bloquée, et il servira aux prochains ateliers | — |

> [!NOTE]
> **Remarque**
>
> Moussa ne pourrait pas supprimer le compartiment : le Deny de la partie G le lui interdit. C’est donc à votre utilisateur `etuNN-<prénomnom>` de faire le ménage. L’enseignant passera ensuite un script de nettoyage sur tout le compte.

## 7. Questions de compréhension

Répondez dans votre compte-rendu, en quelques lignes par question.

1. Pourquoi ne faut-il pas utiliser le compte root au quotidien ? Citez deux actions que lui seul peut faire.
2. Quel est l’intérêt d’attacher une politique à un groupe plutôt qu’à chaque utilisateur ?
3. Pourquoi `IAMFullAccess` est-il presque aussi dangereux que `AdministratorAccess` ?
4. Moussa est administrateur mais ne peut pas supprimer `test.txt`. Expliquez précisément pourquoi.
5. Quelle différence faites-vous entre un refus implicite et un refus explicite ? Donnez un exemple de chaque tiré de l’atelier.
6. Pourquoi la politique de la partie G contient-elle deux ARN différents pour le même compartiment ?
7. D’où viennent les identifiants utilisés par la CLI sur l’instance EC2 de la partie H ? Pourquoi est-ce plus sûr qu’une clé d’accès ?
8. TerangaShop passe à 200 employés et 5 comptes AWS. Que changeriez-vous à l’organisation mise en place aujourd’hui ?
9. Pour créer un utilisateur ou un rôle, vous deviez poser la limite des autorisations `Atelier-Plafond` et la balise `atelier-ns`. Pourquoi l’enseignant impose-t-il cette règle ? Que pourriez-vous faire sans elle, à partir des groupes que vous avez créés ?

## Annexe — Équivalents en ligne de commande

Pour le bonus 2. Lancez ces commandes dans **CloudShell**, connecté avec `etuNN-<prénomnom>`, en remplaçant `etuNN` par votre espace et `<ID-du-compte>` par l’identifiant du compte. Documentation de référence : <https://docs.aws.amazon.com/IAM/latest/UserGuide/>

**terminal — bash**

```bash
# Partie B : groupes
aws iam create-group --group-name etuNN-Developpeurs
aws iam attach-group-policy --group-name etuNN-Developpeurs \
  --policy-arn arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess
aws iam create-group --group-name etuNN-Auditeurs
aws iam attach-group-policy --group-name etuNN-Auditeurs \
  --policy-arn arn:aws:iam::aws:policy/SecurityAudit

# Partie C : utilisateurs
aws iam create-user --user-name etuNN-awa \
  --permissions-boundary arn:aws:iam::<ID-du-compte>:policy/Atelier-Plafond \
  --tags Key=atelier-ns,Value=etuNN
aws iam add-user-to-group --user-name etuNN-awa --group-name etuNN-Developpeurs
aws iam create-login-profile --user-name etuNN-awa \
  --password '<mot-de-passe-temporaire>' --password-reset-required
aws iam list-groups-for-user --user-name etuNN-awa

# Partie E : lecture seule (réglage global, réservé à l’enseignant)
aws iam get-account-password-policy

# Partie G : politique personnalisée
aws iam create-policy --policy-name etuNN-TerangaShop-S3-Projet \
  --policy-document file://TerangaShop-S3-Projet.json
aws iam attach-group-policy --group-name etuNN-Developpeurs \
  --policy-arn arn:aws:iam::<ID-du-compte>:policy/etuNN-TerangaShop-S3-Projet

# Partie H : rôle et profil d'instance
aws iam create-role --role-name etuNN-ec2-lecture-s3 \
  --assume-role-policy-document file://trust.json \
  --permissions-boundary arn:aws:iam::<ID-du-compte>:policy/Atelier-Plafond \
  --tags Key=atelier-ns,Value=etuNN
aws iam attach-role-policy --role-name etuNN-ec2-lecture-s3 \
  --policy-arn arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess
aws iam create-instance-profile --instance-profile-name etuNN-ec2-lecture-s3
aws iam add-role-to-instance-profile \
  --instance-profile-name etuNN-ec2-lecture-s3 --role-name etuNN-ec2-lecture-s3
```

Contenu du fichier `trust.json` (politique d’approbation du rôle) :

**trust.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ec2.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
```

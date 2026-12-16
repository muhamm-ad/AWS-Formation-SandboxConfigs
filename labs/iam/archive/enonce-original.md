# Atelier : gérer les identités et les accès avec AWS IAM

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027**

*Utilisateurs, groupes, politiques, MFA et rôles : construire pas à pas les accès d’une petite entreprise, puis vérifier qu’ils respectent le principe du moindre privilège.*

> [!NOTE]
> Version **d’origine** de l’énoncé, écrite pour un compte AWS personnel par étudiant. Conservée pour référence : l’énoncé en vigueur est [`../enonce/enonce.md`](../enonce/enonce.md).

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 2 h 30 environ (parties A à I), plus les défis bonus |
| **Prérequis** | Un compte AWS personnel (offre gratuite) dont vous connaissez l’e-mail et le mot de passe root<br>Un smartphone avec une application d’authentification, ou une clé d’accès (passkey)<br>AWS CLI v2 : facultatif (annexe) |
| **Coût** | IAM est gratuit. La partie H lance une petite instance EC2 pendant quelques minutes, couverte par les crédits de l’offre gratuite. Supprimez-la à la fin (section 6). |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Ne plus utiliser le compte root au quotidien et travailler avec votre propre administrateur ;
- Organiser les permissions avec des **groupes** plutôt qu’utilisateur par utilisateur ;
- Vérifier concrètement le **moindre privilège** : ce qui est autorisé, ce qui est refusé, et pourquoi ;
- Activer la **MFA** et définir une **politique de mots de passe** ;
- Écrire une **politique JSON** personnalisée et constater qu’un refus explicite l’emporte toujours ;
- Donner des droits à une application avec un **rôle IAM**, sans aucune clé d’accès ;
- Contrôler les accès avec le rapport d’identifiants et **IAM Access Analyzer**.

## 2. Le scénario : TerangaShop

TerangaShop est une jeune boutique en ligne dakaroise (entreprise fictive). Elle vient d’ouvrir son compte AWS et vous recrute comme responsable cloud. Votre mission : donner à chaque membre de l’équipe **exactement** les accès dont il a besoin, et rien de plus.

| **Personne** | **Rôle dans l’équipe** | **Ce dont elle a besoin** |
|----|----|----|
| **Vous** (`admin-<prénom>`) | Responsable cloud | Administrer tout le compte |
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

**Comment AWS décide** (version simplifiée, valable pour cet atelier) :

![Logique d’évaluation : refus explicite, puis SCP et RCP, puis autorisation explicite, sinon refus implicite](../images/logique-evaluation.png)

*Dans un compte isolé comme le vôtre, il n’y a pas de SCP ni de RCP (elles viennent d’AWS Organizations) : la deuxième question est donc toujours « oui ».*

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter et sécuriser le compte root (10 min)

1. Ouvrez `https://console.aws.amazon.com` et connectez-vous en tant qu’**utilisateur root** avec l’e-mail du compte.
2. AWS impose la MFA sur le compte root. Si ce n’est pas déjà fait, enregistrez-la : menu du compte en haut à droite → **Informations d’identification de sécurité** → **Authentification multifacteur (MFA)** → **Attribuer un dispositif MFA**. Préférez une clé d’accès (passkey) ou une application d’authentification.
3. Sur la même page, section **Clés d’accès** : vérifiez que le root n’a **aucune** clé. S’il en a une, supprimez-la.
4. Recommandé : créez une alerte de coût. **Billing and Cost Management** → **Budgets** → **Créer un budget** → modèle **Budget à dépense zéro**, avec votre e-mail.

> [!IMPORTANT]
> **Point de contrôle**
>
> La page des informations d’identification du root affiche au moins un dispositif MFA et aucune clé d’accès.

📸 **CAPTURE** — *La section MFA du compte root (masquez l’identifiant du compte).*

### Partie A — Créer votre propre administrateur (15 min)

Objectif : ne plus jamais travailler avec le root. Vous allez créer un groupe d’administrateurs et votre utilisateur personnel.

1. Dans la barre de recherche de la console, tapez **IAM** et ouvrez le service.
2. Menu de gauche → **Groupes d’utilisateurs** → **Créer un groupe**. Nom : `Administrateurs`. Dans la liste des politiques, cherchez et cochez `AdministratorAccess`. Cliquez sur **Créer un groupe**.
3. Menu de gauche → **Utilisateurs** → **Créer un utilisateur**. Nom : `admin-<prénom>` (par exemple `admin-fatou`).
4. Cochez **Fournir aux utilisateurs l’accès à la console de gestion AWS**. Si la console vous propose IAM Identity Center, choisissez **Je souhaite créer un utilisateur IAM** : pour cet atelier, on reste sur IAM.
5. Choisissez un **mot de passe personnalisé** et décochez l’obligation de le changer à la prochaine connexion (c’est vous). Cliquez sur **Suivant**.
6. Options d’autorisations : **Ajouter un utilisateur au groupe** → cochez `Administrateurs` → **Suivant** → **Créer un utilisateur**.
7. Notez l’**URL de connexion** affichée, de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`. Facultatif : depuis le **Tableau de bord IAM**, créez un **alias de compte** pour obtenir une URL plus lisible.
8. Déconnectez-vous du root, puis reconnectez-vous avec cette URL et `admin-<prénom>`. Activez tout de suite la MFA sur cet utilisateur (même méthode qu’à la partie F).

> [!NOTE]
> **Pourquoi ?**
>
> Le root peut tout faire, y compris fermer le compte, et aucune politique ne peut le limiter. S’il est compromis, tout l’est. Votre administrateur personnel a presque les mêmes pouvoirs, mais il peut être restreint, surveillé ou désactivé. À partir de maintenant, **tout l’atelier se fait avec `admin-<prénom>`**.

📸 **CAPTURE** — *La page de votre utilisateur admin, avec son groupe et son dispositif MFA.*

### Partie B — Créer les groupes métier (10 min)

Créez les deux groupes suivants, comme à l’étape A.2 : **Groupes d’utilisateurs** → **Créer un groupe** → nom → filtrez la liste des politiques par nom et cochez-les → **Créer un groupe**.

| **Groupe** | **Politique(s) à attacher** | **Membres prévus** |
|----|----|----|
| `Developpeurs` | `AmazonEC2ReadOnlyAccess`<br>(une politique personnalisée s’ajoutera en partie G) | Awa, Moussa |
| `Auditeurs` | `SecurityAudit` | Khady |

> [!WARNING]
> **Attention**
>
> L’ancienne version de cet atelier attachait `AmazonEC2FullAccess` et `IAMFullAccess` **directement** à un utilisateur. C’est à éviter pour deux raisons :
>
> - les droits attachés à une personne se gèrent mal : on les oublie quand elle change de poste ;
> - `IAMFullAccess` permet de créer des utilisateurs et de s’attribuer soi-même `AdministratorAccess`. C’est une **escalade de privilèges** : ce droit équivaut en pratique à être administrateur.

### Partie C — Créer les utilisateurs et les placer dans les groupes (15 min)

#### Méthode 1 : choisir le groupe pendant la création (Awa et Khady)

1. **Utilisateurs** → **Créer un utilisateur** → nom `awa`.
2. Cochez l’accès à la console, choisissez **Je souhaite créer un utilisateur IAM**, puis **Mot de passe généré automatiquement**.
3. Laissez cochée l’option **Les utilisateurs doivent créer un nouveau mot de passe lors de la prochaine connexion**. → **Suivant**.
4. **Ajouter un utilisateur au groupe** → cochez `Developpeurs` → **Suivant** → **Créer un utilisateur**.
5. Sur la page finale, **téléchargez le fichier .csv** ou notez le mot de passe : il ne sera plus affiché.
6. Recommencez pour `khady`, dans le groupe `Auditeurs`.
7. Créez enfin `moussa` **sans l’ajouter à aucun groupe** (option **Attacher directement des politiques**, sans en cocher aucune) : vous l’ajouterez avec la méthode 2.

#### Méthode 2 : ajouter un utilisateur à un groupe existant (Moussa)

1. **Groupes d’utilisateurs** → cliquez sur `Developpeurs` → onglet **Utilisateurs** → **Ajouter des utilisateurs**.
2. Cochez `moussa` → **Ajouter des utilisateurs**.
3. Faites l’inverse pour le groupe `Administrateurs` : partez cette fois de l’utilisateur. **Utilisateurs** → `moussa` → onglet **Groupes** → **Ajouter l’utilisateur aux groupes** → cochez `Administrateurs`.

> [!IMPORTANT]
> **Point de contrôle**
>
> La liste **Groupes d’utilisateurs** affiche : `Administrateurs` 2 membres, `Developpeurs` 2 membres, `Auditeurs` 1 membre.

📸 **CAPTURE** — *La liste des groupes avec leur nombre de membres.*

### Partie D — Tester le moindre privilège (20 min)

Ouvrez une **fenêtre de navigation privée**, rendez-vous sur l’URL de connexion de votre compte (partie A, étape 7) et connectez-vous successivement avec `khady` puis `awa`. Changez le mot de passe demandé à la première connexion. Pour chaque action, notez le résultat obtenu.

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

### Partie E — Définir une politique de mots de passe (10 min)

Avec `admin-<prénom>` : **IAM** → **Paramètres du compte** → **Politique de mot de passe** → **Modifier** → **Personnalisée**. Réglez :

| **Paramètre** | **Valeur** | **Commentaire** |
|----|----|----|
| Longueur minimale | 14 caractères | L’énoncé initial demandait 8 ; 14 est aujourd’hui la recommandation courante |
| Au moins une majuscule | Oui |  |
| Au moins une minuscule | Oui |  |
| Au moins un chiffre | Oui |  |
| Au moins un caractère non alphanumérique | Oui | Par exemple ! @ \# \$ % |
| Empêcher la réutilisation | 5 derniers mots de passe |  |
| Expiration | Désactivée | Les recommandations actuelles (NIST SP 800-63B) préfèrent la MFA à un changement forcé régulier |

**Test :** connectez-vous pour la première fois avec `moussa` et essayez le nouveau mot de passe `Teranga2026`. Il doit être refusé (trop court, pas de caractère spécial).

📸 **CAPTURE** — *La politique de mots de passe enregistrée.*

### Partie F — Activer la MFA pour un utilisateur (10 min)

1. Avec `admin-<prénom>` : **Utilisateurs** → `awa` → onglet **Informations d’identification de sécurité**.
2. Section **Authentification multifacteur (MFA)** → **Attribuer un dispositif MFA**. Nom du dispositif : `awa-telephone`.
3. Choisissez le type : **Clé d’accès ou clé de sécurité** (passkey, résistante au phishing) ou **Application d’authentification**.
4. Avec une application : scannez le code QR, puis saisissez **deux codes consécutifs**. → **Ajouter la MFA**.
5. Reconnectez-vous avec `awa` dans la fenêtre privée : un code MFA est désormais demandé.

> [!IMPORTANT]
> **Point de contrôle**
>
> La liste des utilisateurs affiche la MFA comme active pour `awa` (et pour votre administrateur). AWS accepte jusqu’à 8 dispositifs MFA par utilisateur : en entreprise, on en enregistre au moins deux pour ne pas être bloqué en cas de perte.

📸 **CAPTURE** — *La page d’awa montrant le dispositif MFA.*

### Partie G — Écrire une politique personnalisée en JSON (25 min)

Objectif : donner aux développeurs l’accès à **un seul** compartiment S3, en lecture et en écriture, mais **sans pouvoir rien supprimer**.

#### G.1 Créer le compartiment du projet

1. **S3** → **Créer un compartiment**. Nom : `terangashop-<initiales>-docs` (le nom doit être unique au monde, par exemple `terangashop-fd-docs`). Région : **Europe (Paris) eu-west-3**.
2. Laissez **Bloquer tout l’accès public** coché → **Créer un compartiment**.
3. Ouvrez le compartiment et chargez un petit fichier `test.txt`.

#### G.2 Créer la politique

**IAM** → **Politiques** → **Créer une politique** → onglet **JSON**. Collez le document suivant en remplaçant `<initiales>` aux deux endroits :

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
      "Resource": "arn:aws:s3:::terangashop-<initiales>-docs"
    },
    {
      "Sid": "LireEtDeposerDesFichiers",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::terangashop-<initiales>-docs/*"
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

1. Cliquez sur **Suivant**, nommez la politique `TerangaShop-S3-Projet`, puis **Créer une politique**.
2. **Groupes d’utilisateurs** → `Developpeurs` → onglet **Autorisations** → **Ajouter des autorisations** → **Attacher des politiques** → cochez `TerangaShop-S3-Projet`.

#### G.3 Tester

| **#** | **Utilisateur** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|----|
| 6 | awa | Télécharger `test.txt` | Autorisé |  |
| 7 | awa | Charger un nouveau fichier | Autorisé |  |
| 8 | awa | Supprimer `test.txt` | Refusé : le Deny explicite l’emporte |  |
| 9 | awa | Ouvrir un autre compartiment (s’il en existe) | Refusé : refus implicite |  |
| 10 | moussa | Supprimer `test.txt` | **Refusé, alors que Moussa est administrateur** |  |

> [!NOTE]
> **Pourquoi ?**
>
> Moussa a `AdministratorAccess` grâce au groupe `Administrateurs`, mais il hérite aussi du **Deny** du groupe `Developpeurs`. Un refus explicite l’emporte toujours sur une autorisation, quelle qu’elle soit. Votre `admin-<prénom>`, qui n’est pas dans `Developpeurs`, peut, lui, supprimer le fichier.

**Vérification sans se connecter :** ouvrez le **simulateur de politiques** IAM (`https://policysim.aws.amazon.com`), sélectionnez l’utilisateur `awa`, le service **S3** et l’action `DeleteObject`, puis lancez la simulation : le résultat doit être **denied**.

> [!NOTE]
> **Remarque**
>
> La console S3 peut afficher des avertissements sur certains onglets du compartiment (propriétés, autorisations) : la politique ne donne volontairement pas ces droits. Ce n’est pas une erreur.

📸 **CAPTURE** — *Le refus du test n° 10 et le résultat du simulateur de politiques.*

### Partie H — Un rôle IAM pour une instance EC2 (25 min)

Objectif : permettre à un programme qui tourne sur un serveur EC2 de lire S3, **sans copier la moindre clé d’accès** sur ce serveur.

#### H.1 Créer le rôle

1. **IAM** → **Rôles** → **Créer un rôle**. Type d’entité de confiance : **Service AWS**. Cas d’utilisation : **EC2** → **Suivant**.
2. Cochez la politique `AmazonS3ReadOnlyAccess` → **Suivant**.
3. Nom du rôle : `ec2-lecture-s3`. Avant de valider, lisez la **politique d’approbation** affichée : elle autorise le service `ec2.amazonaws.com` à exécuter `sts:AssumeRole`. → **Créer un rôle**.

#### H.2 Lancer une instance avec ce rôle

1. Vérifiez que la Région sélectionnée en haut à droite est **Europe (Paris)**. **EC2** → **Lancer une instance**. Nom : `atelier-iam`.
2. Image : **Amazon Linux 2023**. Type : **t3.micro**. Paire de clés : **Continuer sans paire de clés**.
3. Paramètres réseau : gardez **Autoriser le trafic SSH**. C’est nécessaire pour EC2 Instance Connect ; vous supprimerez tout à la fin.
4. **Détails avancés** → **Profil d’instance IAM** : choisissez `ec2-lecture-s3`. → **Lancer l’instance**.
5. Quand l’instance est **En cours d’exécution** : sélectionnez-la → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter**.

#### H.3 Observer

Dans le terminal qui s’ouvre, tapez :

**terminal — EC2 Instance Connect**

```bash
aws sts get-caller-identity          # qui suis-je ?
aws s3 ls                            # lister les compartiments : autorisé
aws s3 ls s3://terangashop-<initiales>-docs
aws s3 mb s3://test-$RANDOM          # créer un compartiment : refusé
ls ~/.aws                            # aucun fichier d'identifiants
```

> [!IMPORTANT]
> **Point de contrôle**
>
> `get-caller-identity` affiche un ARN contenant `assumed-role/ec2-lecture-s3` : la CLI utilise le rôle.
>
> La création du compartiment échoue avec **AccessDenied** : le rôle est en lecture seule.
>
> Le dossier `~/.aws` n’existe pas : les identifiants sont temporaires, fournis et renouvelés automatiquement par le service de métadonnées de l’instance.

📸 **CAPTURE** — *Le résultat des cinq commandes.*

### Partie I — Contrôler les accès (10 min)

1. **IAM** → **Rapport sur les informations d’identification** → **Télécharger le rapport** (fichier CSV). Repérez les colonnes `password_enabled`, `mfa_active` et `access_key_1_active`. Qui n’a pas encore de MFA ?
2. **IAM** → **Utilisateurs** → `khady` → onglet **Dernier accès** : quels services a-t-elle réellement utilisés ?
3. **IAM** → **Analyseur d’accès** → **Créer un analyseur** → type **Accès externe**, zone de confiance **Compte actuel**. Après quelques minutes, consultez les résultats : votre compartiment, resté privé, ne doit pas apparaître comme partagé.

> [!WARNING]
> **Attention**
>
> L’analyse des **accès externes** est gratuite. Les analyses des **accès inutilisés** et des **accès internes** sont payantes : ne les activez pas pour cet atelier.

📸 **CAPTURE** — *Le rapport d’identifiants ouvert dans un tableur (masquez l’identifiant du compte).*

## 5. Défis bonus

### Bonus 1 — Obliger les développeurs à utiliser la MFA

Créez une politique `Exiger-MFA` et attachez-la au groupe `Developpeurs`. Elle refuse toute action quand la session n’a pas été ouverte avec la MFA, sauf celles qui servent à configurer la MFA et à changer de mot de passe :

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

Testez avec `moussa`, qui n’a pas encore de MFA : que se passe-t-il ? Expliquez le rôle de `NotAction` et de `BoolIfExists`.

### Bonus 2 — Refaire les parties B à D en ligne de commande

Utilisez les commandes de l’annexe avec un profil CLI administrateur, puis comparez avec la console : qu’est-ce qui est plus rapide ? plus facile à relire ? à rejouer ?

### Bonus 3 — Comparer avec IAM Identity Center

Activez **IAM Identity Center** (cela crée une organisation AWS Organizations, sans frais), créez-y un utilisateur, attribuez-lui l’ensemble d’autorisations `ReadOnlyAccess` sur votre compte et connectez-vous par le **portail d’accès**. En trois phrases : pourquoi AWS recommande-t-il cette approche pour les humains plutôt que des utilisateurs IAM ?

## 6. Nettoyage (obligatoire)

Avec `admin-<prénom>`, dans cet ordre :

|  | **Action** | **Où** |
|----|----|----|
| ☐ | Résilier l’instance `atelier-iam` | EC2 → Instances → État de l’instance → Résilier |
| ☐ | Supprimer le groupe de sécurité `launch-wizard-…` créé avec l’instance | EC2 → Groupes de sécurité |
| ☐ | Vider puis supprimer le compartiment `terangashop-<initiales>-docs` | S3 → Vider, puis Supprimer |
| ☐ | Supprimer le rôle `ec2-lecture-s3` | IAM → Rôles |
| ☐ | Supprimer les utilisateurs `awa`, `moussa`, `khady` | IAM → Utilisateurs |
| ☐ | Supprimer les groupes `Developpeurs`, `Auditeurs` et les politiques `TerangaShop-S3-Projet`, `Exiger-MFA` | IAM → Groupes d’utilisateurs, puis Politiques |
| ☐ | Supprimer l’analyseur d’accès | IAM → Analyseur d’accès → Analyseurs |
| ☐ | **Conserver** `admin-<prénom>` et sa MFA : vous en aurez besoin pour les prochains ateliers | — |

> [!NOTE]
> **Remarque**
>
> Moussa ne pourrait pas supprimer le compartiment : le Deny de la partie G le lui interdit. C’est donc à votre administrateur de faire le ménage.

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

## Annexe — Équivalents en ligne de commande

Pour le bonus 2. Ces commandes supposent un profil AWS CLI v2 configuré avec `admin-<prénom>`, de préférence via `aws configure sso` ou des identifiants temporaires. Documentation de référence : `https://docs.aws.amazon.com/IAM/latest/UserGuide/`

**terminal — bash**

```bash
# Partie B : groupes
aws iam create-group --group-name Developpeurs
aws iam attach-group-policy --group-name Developpeurs \
  --policy-arn arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess
aws iam create-group --group-name Auditeurs
aws iam attach-group-policy --group-name Auditeurs \
  --policy-arn arn:aws:iam::aws:policy/SecurityAudit

# Partie C : utilisateurs
aws iam create-user --user-name awa
aws iam add-user-to-group --user-name awa --group-name Developpeurs
aws iam create-login-profile --user-name awa \
  --password '<mot-de-passe-temporaire>' --password-reset-required
aws iam list-groups-for-user --user-name awa

# Partie E : politique de mots de passe
aws iam update-account-password-policy --minimum-password-length 14 \
  --require-uppercase-characters --require-lowercase-characters \
  --require-numbers --require-symbols --password-reuse-prevention 5

# Partie G : politique personnalisée
aws iam create-policy --policy-name TerangaShop-S3-Projet \
  --policy-document file://TerangaShop-S3-Projet.json
aws iam attach-group-policy --group-name Developpeurs \
  --policy-arn arn:aws:iam::<ID-du-compte>:policy/TerangaShop-S3-Projet

# Partie H : rôle et profil d'instance
aws iam create-role --role-name ec2-lecture-s3 \
  --assume-role-policy-document file://trust.json
aws iam attach-role-policy --role-name ec2-lecture-s3 \
  --policy-arn arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess
aws iam create-instance-profile --instance-profile-name ec2-lecture-s3
aws iam add-role-to-instance-profile \
  --instance-profile-name ec2-lecture-s3 --role-name ec2-lecture-s3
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

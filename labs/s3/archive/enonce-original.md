# Atelier : stocker, protéger et publier des données avec Amazon S3

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027**

*Compartiments, objets, URL présignées, versioning, classes de stockage, cycle de vie et site Web statique : construire pas à pas le stockage d’une petite boutique en ligne.*

> [!NOTE]
> Version **d’origine** de l’énoncé, écrite pour un compte AWS personnel par étudiant. Conservée pour référence : l’énoncé en vigueur est [`../enonce/enonce.md`](../enonce/enonce.md).

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 2 h 30 environ (parties A à G), plus les défis bonus |
| **Prérequis** | Un compte AWS et l’utilisateur admin-\<prénom> créé lors de l’atelier IAM (à défaut, un utilisateur ayant la politique AmazonS3FullAccess)<br>Quelques fichiers sur votre ordinateur : 3 images et 2 PDF<br>AWS CLI v2 : facultatif (annexe) |
| **Coût** | Quelques centimes au plus : les volumes sont minuscules et couverts par l’offre gratuite. Supprimez tout à la fin (section 6). |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Dans la console en français, un bucket s’appelle un **compartiment**.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Créer un compartiment et vérifier qu’il est **privé et chiffré par défaut** ;
- Déposer, organiser et supprimer des objets, et les partager avec une **URL présignée** ;
- Activer le **versioning** et récupérer un fichier supprimé ou écrasé ;
- Choisir une **classe de stockage** et automatiser les changements de classe avec une **règle de cycle de vie** ;
- Publier un **site Web statique** et mesurer ce que cela implique pour la sécurité ;
- Contrôler l’exposition de vos compartiments et **exiger HTTPS** par une politique.

## 2. Le scénario : TerangaShop

TerangaShop, la boutique en ligne dakaroise (fictive) de l’atelier IAM, a maintenant besoin de stocker ses données. Trois besoins :

- **Les photos des produits**, privées, partagées ponctuellement avec un lien temporaire ;
- **Les factures**, peu consultées après quelques semaines, à archiver puis supprimer automatiquement ;
- **Un site vitrine** simple, visible de tous.

Dans tout l’atelier, remplacez `xx` ou `<initiales>` par vos initiales (par exemple `fd`) : les noms de compartiments doivent être uniques au monde.

**Architecture cible** à la fin de l’atelier :

![Architecture cible : compartiment privé pour les produits et les factures, compartiment public pour le site vitrine](../images/architecture-cible-original.png)

## 3. Rappels essentiels

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **Compartiment** | Le conteneur des objets, créé dans une Région | Nom unique au monde, en minuscules, sans espace. |
| **Objet et clé** | Un fichier et son nom complet, par exemple `images/chemise.jpg` | Jusqu’à 50 To par objet. Durabilité de 99,999999999 %. |
| **Préfixe (« dossier »)** | Le début d’une clé, comme `images/` | S3 n’a pas de vrais dossiers : la console les simule avec les préfixes. |
| **Classe de stockage** | Le niveau de prix et de disponibilité d’un objet | Moins on accède à la donnée, moins elle coûte à stocker, mais plus elle coûte à récupérer. |
| **Versioning** | La conservation de chaque version d’un objet | Une suppression ajoute un marqueur ; rien n’est perdu. |
| **Politique de compartiment** | Un document JSON attaché au compartiment | Décide qui peut accéder au compartiment, y compris le public. |
| **URL présignée** | Un lien signé, valable un temps limité | Partage un objet privé sans le rendre public. |

## 4. Déroulé de l’atelier

### Étape 0 — Préparation (5 min)

1. Connectez-vous avec **admin-\<prénom>** (pas avec le compte root) via l’URL de connexion de votre compte.
2. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**.
3. Dans la barre de recherche, tapez **S3** et ouvrez le service.

> [!NOTE]
> **Pourquoi pas de défi d’autorisation ?**
>
> L’ancienne version de l’atelier commençait par un défi : « attribuez à votre utilisateur IAM l’autorisation `AmazonS3FullAccess` ». Votre administrateur de l’atelier IAM a déjà tous les droits nécessaires. Si vous voulez un utilisateur limité au stockage, créez plutôt un groupe `Stockage` avec cette politique et placez-y l’utilisateur : on attache les politiques aux groupes, pas aux personnes.

### Partie A — Créer un compartiment privé (15 min)

1. Cliquez sur **Créer un compartiment**. Type : **Usage général**.
2. Nom : `terangashop-<initiales>-produits` (par exemple `terangashop-fd-produits`).
3. Faites défiler la page **sans rien modifier** et observez les réglages proposés par défaut (tableau ci-dessous).
4. Cliquez sur **Créer un compartiment**.

| **Réglage** | **Valeur par défaut** | **Ce que cela signifie** |
|----|----|----|
| Propriété des objets | ACL désactivées (recommandé) | Le compartiment possède tous les objets ; l’accès passe uniquement par des politiques |
| Bloquer tout l’accès public | Coché | Impossible de rendre le compartiment public par erreur |
| Gestion des versions | Désactivée | Vous l’activerez en partie C |
| Chiffrement par défaut | SSE-S3 | Chaque objet est chiffré au repos, sans surcoût |

> [!IMPORTANT]
> **Point de contrôle**
>
> Votre compartiment apparaît dans la liste, avec la mention **Non public** (ou équivalente) dans la colonne d’accès. Depuis 2023, un compartiment est privé et chiffré sans que vous ayez rien à faire.

📸 **CAPTURE** — *La liste des compartiments avec votre compartiment produits.*

### Partie B — Déposer, organiser et partager des objets (20 min)

#### B.1 Organiser et déposer

1. Ouvrez le compartiment → **Créer un dossier** → nom `images` → **Créer un dossier**. Recommencez pour `factures`.
2. Ouvrez `images/` → **Charger** → **Ajouter des fichiers** → choisissez vos 3 images → **Charger**.
3. Faites de même dans `factures/` avec vos 2 PDF.
4. Cliquez sur une image et observez sa page : **clé** (avec le préfixe `images/`), taille, **classe de stockage** (Standard), chiffrement (SSE-S3) et **URL de l’objet**.

#### B.2 Tester l’accès

1. Copiez l’**URL de l’objet** d’une image et collez-la dans une **fenêtre de navigation privée**.
2. Revenez sur l’objet → menu **Actions d’objet** → **Partager avec une URL présignée** → durée **15 minutes** → **Créer une URL présignée**. Collez cette nouvelle URL dans la fenêtre privée.
3. Supprimez une des images : cochez-la → **Supprimer** → tapez `supprimer définitivement` pour confirmer.

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | Ouvrir l’URL de l’objet dans une fenêtre privée | Refusé : un message XML **AccessDenied** s’affiche, car le compartiment est privé |  |
| 2 | Ouvrir l’URL présignée dans la fenêtre privée | Autorisé : l’image s’affiche |  |
| 3 | Rouvrir l’URL présignée 15 minutes plus tard | Refusé : le lien a expiré |  |

> [!NOTE]
> **Pourquoi ?**
>
> L’URL présignée contient une signature calculée avec **vos** identifiants : elle prête temporairement votre droit de lecture sur **cet objet seulement**. C’est la bonne façon d’envoyer une facture à un client sans rendre le compartiment public. L’ancienne version de l’atelier ne présentait que l’URL de l’objet, qui ne fonctionne que sur un compartiment public.

📸 **CAPTURE** — *Le refus du test n° 1 et l’image affichée au test n° 2.*

### Partie C — Le versioning (20 min)

1. Dans le compartiment : onglet **Propriétés** → **Gestion des versions de compartiment** → **Modifier** → **Activer** → **Enregistrer les modifications**.
2. Sur votre ordinateur, créez un fichier `prix.txt` contenant `Chemise wax : 15 000 FCFA` et chargez-le à la racine du compartiment.
3. Modifiez le fichier en `Chemise wax : 12 000 FCFA` et chargez-le de nouveau, **sous le même nom**.
4. Activez l’interrupteur **Afficher les versions** au-dessus de la liste : `prix.txt` apparaît avec **deux versions**. Désactivez-le.
5. Supprimez `prix.txt` normalement (cochez-le → **Supprimer** → tapez `supprimer`). Le fichier disparaît de la liste.
6. Réactivez **Afficher les versions** : un **marqueur de suppression** est apparu au-dessus des deux versions.
7. Cochez **uniquement le marqueur de suppression** → **Supprimer** → tapez `supprimer définitivement`. Désactivez **Afficher les versions** : `prix.txt` est revenu, avec le prix à 12 000 FCFA.
8. Bonus : réaffichez les versions, cliquez sur la plus ancienne et téléchargez-la : l’ancien prix est toujours là.

![Les quatre étapes du versioning : envoi, nouvel envoi, suppression avec marqueur, restauration](../images/versioning.png)

> [!WARNING]
> **Attention**
>
> - Une fois activé, le versioning ne peut plus être désactivé, seulement **suspendu**.
> - Chaque version est stockée et **facturée**. En production, on l’accompagne d’une règle de cycle de vie qui supprime les anciennes versions (partie E).
> - Pour supprimer **vraiment** un fichier, il faut supprimer toutes ses versions.

📸 **CAPTURE** — *La liste des versions de prix.txt avec le marqueur de suppression (étape 6).*

### Partie D — Les classes de stockage (10 min)

1. Dans `images/`, chargez une nouvelle image. Avant de valider, ouvrez la section **Propriétés** de la page de chargement et choisissez la classe **Standard-IA** → **Charger**.
2. Cochez une autre image existante → **Actions** → **Modifier la classe de stockage** → **Glacier Flexible Retrieval** → **Enregistrer les modifications**.
3. Ouvrez cette image et essayez de la **télécharger** : S3 refuse, car l’objet est archivé. Le bouton **Lancer la restauration** apparaît : observez les options (Accéléré, Standard, En bloc) et leurs délais, **sans lancer la restauration**.

| **Classe** | **Pour quelles données ?** | **Délai d’accès** | **Durée minimale facturée** |
|----|----|----|----|
| Standard | Consultées souvent | Millisecondes | Aucune |
| Intelligent-Tiering | Fréquence d’accès inconnue | Millisecondes | Aucune |
| Standard-IA | Consultées environ une fois par mois | Millisecondes | 30 jours |
| One Zone-IA | Comme Standard-IA, mais recréables (une seule zone) | Millisecondes | 30 jours |
| Glacier Instant Retrieval | Archives consultées une fois par trimestre | Millisecondes | 90 jours |
| Glacier Flexible Retrieval | Archives consultées 1 à 2 fois par an | Minutes à 12 h | 90 jours |
| Glacier Deep Archive | Archives presque jamais consultées | 12 à 48 h | 180 jours |

📸 **CAPTURE** — *Le message obtenu en essayant de télécharger l’image archivée.*

### Partie E — Une règle de cycle de vie pour les factures (15 min)

Objectif : les factures restent 30 jours en Standard, passent en Standard-IA, sont archivées dans Glacier Flexible Retrieval au bout de 120 jours, puis supprimées au bout d’un an.

1. Dans le compartiment : onglet **Gestion** → **Créer une règle de cycle de vie**. Nom : `archivage-factures`.
2. Portée : **Limiter la portée de cette règle à l’aide d’un ou plusieurs filtres** → préfixe `factures/`.
3. Cochez les actions : **Transférer les versions actuelles des objets entre les classes de stockage**, **Faire expirer les versions actuelles des objets** et **Supprimer définitivement les versions non actuelles des objets**.
4. Transitions : **Standard-IA** après **30** jours, puis **Glacier Flexible Retrieval** après **120** jours. Cochez la case d’avertissement sur le coût des transitions de petits objets.
5. Expiration des versions actuelles : **365** jours. Suppression des versions non actuelles : **30** jours après qu’elles ne sont plus actuelles.
6. Vérifiez la frise récapitulative en bas de page, puis **Créer une règle**.

> [!NOTE]
> **Pourquoi l’énoncé a changé**
>
> Le défi d’origine demandait de passer en Glacier à 120 jours **et** de supprimer les objets à 120 jours : les deux actions tombaient le même jour, la transition ne servait donc à rien. Il faut aussi respecter les **durées minimales** : 30 jours en Standard avant Standard-IA, et 90 jours facturés au minimum en Glacier Flexible Retrieval. Avec une suppression à 365 jours, les factures restent 245 jours en Glacier.

> [!NOTE]
> **À savoir**
>
> Une règle de cycle de vie s’exécute une fois par jour : vous ne verrez pas les factures changer de classe pendant l’atelier. Par défaut, les objets de moins de 128 Ko ne sont pas transférés, car la transition coûterait plus cher que l’économie réalisée.

📸 **CAPTURE** — *La frise récapitulative de la règle archivage-factures.*

### Partie F — Héberger un site Web statique (25 min)

#### F.1 Créer le compartiment du site

1. **Créer un compartiment** → nom `terangashop-<initiales>-site`.
2. Dans **Paramètres de blocage de l’accès public**, **décochez Bloquer tout l’accès public**, puis cochez la case qui confirme que vous comprenez le risque.
3. **Créer un compartiment**.

#### F.2 Charger le site

1. Sur `https://html5up.net`, choisissez un modèle et cliquez sur **Download**. Décompressez l’archive sur votre ordinateur.
2. Ouvrez le compartiment → **Charger**. Faites glisser **le contenu** du dossier décompressé (le fichier `index.html` et les dossiers `assets`, `images`…), **pas le dossier lui-même** → **Charger**.

> [!IMPORTANT]
> **Point de contrôle**
>
> `index.html` doit apparaître **à la racine** du compartiment, et non dans un sous-dossier. Sinon, le site affichera une erreur 404.

#### F.3 Activer l’hébergement et autoriser la lecture publique

1. Onglet **Propriétés** → tout en bas, **Hébergement de site Web statique** → **Modifier** → **Activer** → **Héberger un site Web statique**.
2. Document d’index : `index.html`. Document d’erreur : `index.html` (les modèles HTML5 UP n’ont pas de page 404) → **Enregistrer les modifications**. Notez l’**adresse du point de terminaison** affichée.
3. Onglet **Autorisations** → **Stratégie de compartiment** → **Modifier**, collez la politique ci-dessous en remplaçant `<initiales>`, puis **Enregistrer les modifications**.

**politique-site.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "LecturePubliqueDuSite",
    "Effect": "Allow",
    "Principal": "*",
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::terangashop-<initiales>-site/*"
  }]
}
```

#### F.4 Tester

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 4 | Ouvrir l’adresse du point de terminaison (`http://terangashop-<initiales>-site.s3-website.eu-west-3.amazonaws.com`) | Le site s’affiche, page d’accueil comprise |  |
| 5 | Ajouter `/page-inexistante` à la fin de l’adresse | La page d’erreur (ici l’accueil) s’affiche |  |
| 6 | Remplacer `http://` par `https://` dans l’adresse | Échec : le point de terminaison « site Web » ne gère pas HTTPS |  |

> [!WARNING]
> **Attention**
>
> Ce compartiment est **public** : tout ce que vous y déposez est lisible par n’importe qui. Il ne doit contenir que le site, jamais de données.
>
> L’ancienne version de l’atelier ouvrait le site par l’**URL de l’objet** `index.html` : cela fonctionne, mais sans page d’index ni page d’erreur. Le point de terminaison « site Web » est la méthode prévue pour cela.
>
> En production, on garde le compartiment **privé** et on place **CloudFront** devant, avec HTTPS et un Origin Access Control (bonus 2).

📸 **CAPTURE** — *Le site affiché par le point de terminaison S3.*

### Partie G — Contrôler l’exposition et exiger HTTPS (15 min)

#### G.1 Repérer les compartiments publics

1. Revenez à la liste des compartiments : la colonne d’accès indique **Public** pour le site et non public pour les produits.
2. Si vous n’avez plus d’analyseur depuis l’atelier IAM : **IAM** → **Analyseur d’accès** → **Créer un analyseur**, type **Accès externe**, zone de confiance **Compte actuel**, dans la Région Paris.
3. Dans la console S3, menu de gauche → **Analyseur d’accès IAM pour S3** : le compartiment du site apparaît comme accessible publiquement.

#### G.2 Refuser tout accès sans HTTPS au compartiment des produits

Compartiment `terangashop-<initiales>-produits` → **Autorisations** → **Stratégie de compartiment** → **Modifier** :

**politique-https.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "RefuserSansHTTPS",
    "Effect": "Deny",
    "Principal": "*",
    "Action": "s3:*",
    "Resource": [
      "arn:aws:s3:::terangashop-<initiales>-produits",
      "arn:aws:s3:::terangashop-<initiales>-produits/*"
    ],
    "Condition": { "Bool": { "aws:SecureTransport": "false" } }
  }]
}
```

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 7 | Générer une nouvelle URL présignée et l’ouvrir telle quelle (HTTPS) | Autorisé |  |
| 8 | Ouvrir la même URL en remplaçant `https://` par `http://`. Si le navigateur repasse seul en HTTPS, utilisez `curl -I "http://…"` | Refusé : **403 AccessDenied**, le Deny explicite l’emporte |  |

> [!NOTE]
> **Pourquoi ?**
>
> Comme dans l’atelier IAM, un **Deny explicite l’emporte toujours** : même avec une URL correctement signée, une requête en HTTP clair est refusée. C’est ainsi qu’on impose le chiffrement **en transit**, en plus du chiffrement **au repos** déjà actif par défaut.

📸 **CAPTURE** — *Le résultat du test n° 8.*

## 5. Défis bonus

### Bonus 1 — Répliquer les produits dans une autre Région

Créez `terangashop-<initiales>-produits-copie` en **Europe (Irlande) eu-west-1**, avec le versioning activé. Dans le compartiment produits : **Gestion** → **Règles de réplication** → **Créer une règle de réplication**, destination ce nouveau compartiment, et laissez la console **créer un nouveau rôle IAM**. Chargez une nouvelle image : apparaît-elle dans la copie ? Et les images déposées avant la règle ?

### Bonus 2 — Mettre CloudFront devant le site

Créez une distribution **CloudFront** dont l’origine est le compartiment du site, avec un **Origin Access Control (OAC)**. Appliquez la politique de compartiment proposée par CloudFront, puis réactivez **Bloquer tout l’accès public** sur le compartiment. Le site est-il toujours accessible par l’adresse CloudFront ? En HTTPS ? Et par l’ancienne adresse S3 ?

### Bonus 3 — Refaire les parties A à E en ligne de commande

Utilisez les commandes de l’annexe et comparez avec la console : qu’est-ce qui est plus rapide ? plus facile à rejouer ?

## 6. Nettoyage (obligatoire)

|  | **Action** | **Où** |
|----|----|----|
| ☐ | Supprimer la distribution CloudFront (bonus 2) : la **désactiver**, attendre, puis la supprimer | CloudFront → Distributions |
| ☐ | **Vider** puis **supprimer** chaque compartiment : produits, site, copie (bonus 1). « Vider » supprime aussi toutes les versions | S3 → Compartiments → Vider, puis Supprimer |
| ☐ | Supprimer le rôle IAM créé pour la réplication (nom commençant par `s3crr_role`) | IAM → Rôles |
| ☐ | Supprimer l’analyseur d’accès créé en G.1 | IAM → Analyseur d’accès → Analyseurs |

> [!NOTE]
> **Remarque**
>
> La politique « HTTPS obligatoire » peut bloquer certaines actions de nettoyage faites en HTTP par de vieux outils. La console et la CLI utilisent HTTPS : elles ne sont pas concernées.

## 7. Questions de compréhension

Répondez dans votre compte-rendu, en quelques lignes par question.

1. Pourquoi le nom d’un compartiment doit-il être unique au monde ? Donnez deux règles de nommage.
2. Quelle différence faites-vous entre l’« URL de l’objet » et une URL présignée ? Dans quel cas utiliser chacune ?
3. À la partie C, où est passé le fichier `prix.txt` après sa suppression ? Comment le supprimer réellement ?
4. Pourquoi ne pas stocker toutes les données en Glacier Deep Archive, la classe la moins chère ?
5. Expliquez pourquoi l’énoncé initial du défi (Glacier à 120 jours, suppression à 120 jours) posait problème.
6. Pourquoi le site de la partie F n’est-il accessible qu’en HTTP ? Que proposeriez-vous pour la mise en production ?
7. Le compartiment des produits était privé et chiffré sans que vous fassiez rien. Depuis quand est-ce le cas, et pourquoi AWS a-t-il fait ce choix ?
8. TerangaShop doit conserver ses factures 10 ans, sans que personne ne puisse les modifier ou les supprimer, même un administrateur. Quelle fonctionnalité de S3 utiliser, et avec quel mode ?

## Annexe — Équivalents en ligne de commande

Pour le bonus 3. Ces commandes supposent un profil AWS CLI v2 configuré avec `admin-<prénom>`. Documentation : `https://docs.aws.amazon.com/AmazonS3/latest/userguide/`

**terminal — bash**

```bash
B=terangashop-<initiales>-produits

# Partie A : créer le compartiment (Paris)
aws s3 mb s3://$B --region eu-west-3
aws s3api get-public-access-block --bucket $B
aws s3api get-bucket-encryption --bucket $B

# Partie B : déposer, lister, partager
aws s3 cp ./images s3://$B/images/ --recursive
aws s3 cp ./factures s3://$B/factures/ --recursive
aws s3 ls s3://$B --recursive --human-readable
aws s3 presign s3://$B/factures/facture-001.pdf --expires-in 900

# Partie C : versioning
aws s3api put-bucket-versioning --bucket $B \
  --versioning-configuration Status=Enabled
aws s3api list-object-versions --bucket $B --prefix prix.txt

# Partie D : choisir la classe à l'envoi
aws s3 cp ./photo.jpg s3://$B/images/ --storage-class STANDARD_IA

# Partie E : cycle de vie
aws s3api put-bucket-lifecycle-configuration --bucket $B \
  --lifecycle-configuration file://cycle-de-vie.json

# Partie F : site statique
S=terangashop-<initiales>-site
aws s3 sync ./mon-site s3://$S
aws s3 website s3://$S --index-document index.html \
  --error-document index.html
```

Contenu du fichier `cycle-de-vie.json` (partie E). Dans l’API, `GLACIER` désigne la classe Glacier Flexible Retrieval :

**cycle-de-vie.json**

```json
{
  "Rules": [{
    "ID": "archivage-factures",
    "Filter": { "Prefix": "factures/" },
    "Status": "Enabled",
    "Transitions": [
      { "Days": 30, "StorageClass": "STANDARD_IA" },
      { "Days": 120, "StorageClass": "GLACIER" }
    ],
    "Expiration": { "Days": 365 },
    "NoncurrentVersionExpiration": { "NoncurrentDays": 30 }
  }]
}
```

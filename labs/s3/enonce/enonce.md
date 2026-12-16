# Atelier : stocker, protéger et publier des données avec Amazon S3

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027 · VERSION COMPTE PARTAGÉ**

*Compartiments, objets, URL présignées, versioning, classes de stockage, cycle de vie et site Web statique : construire pas à pas le stockage d’une petite boutique en ligne.*

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 2 h 30 environ (parties A à G), plus les défis bonus |
| **Prérequis** | Les identifiants donnés par l’enseignant : votre utilisateur `etuNN-<prénomnom>` (prénom et nom collés, sans accent, en minuscules : `etu01-fatoundiaye`), un mot de passe temporaire et l’URL de connexion du compte de l’atelier<br>Quelques fichiers sur votre ordinateur : 3 images et 2 PDF<br>AWS CLI : facultatif, utilisée depuis CloudShell dans la console (annexe) |
| **Coût** | Rien à payer : tout se fait sur le compte de l’atelier, et les volumes sont minuscules. Supprimez tout à la fin (section 6). |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Dans la console en français, un bucket s’appelle un **compartiment**.

> [!IMPORTANT]
> **Travailler sur le compte partagé de l’atelier**
>
> Tout le groupe travaille sur le même compte AWS : celui de l’atelier. L’enseignant vous attribue un **espace** (`etu01`, `etu02`…). Dans tout l’énoncé, remplacez `etuNN` par le vôtre.
>
> Vous ne pouvez créer, modifier ou supprimer que ce dont le nom commence par `etuNN-` : ici, vos compartiments S3 et ce qu’ils contiennent. La liste des compartiments du compte affiche aussi ceux des autres étudiants, mais vous ne pouvez pas les ouvrir.
>
> Travaillez dans la Région **Europe (Paris) eu-west-3** : les autres Régions sont refusées. Cet atelier ne demande de créer ni utilisateur ni rôle.
>
> Le compartiment de la partie F est **public** : il ne doit contenir que le site, jamais de données.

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

Dans tout l’atelier, remplacez `etuNN` par votre espace et `<initiales>` par vos initiales (par exemple `etu07` et `fd`) : le nom d’un compartiment doit être unique au monde et commencer par votre espace, par exemple `etu07-terangashop-fd-produits`.

**Architecture cible** à la fin de l’atelier (`xx` désigne vos initiales) :

![Architecture cible : compartiment produits (images, factures, cycle de vie) et compartiment site public](../images/architecture-cible.png)

## 3. Rappels essentiels

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **Compartiment** | Le conteneur des objets, créé dans une Région | Nom unique au monde, en minuscules, sans espace. Ici, il commence par `etuNN-`. |
| **Objet et clé** | Un fichier et son nom complet, par exemple `images/chemise.jpg` | Jusqu’à 50 To par objet. Durabilité de 99,999999999 %. |
| **Préfixe (« dossier »)** | Le début d’une clé, comme `images/` | S3 n’a pas de vrais dossiers : la console les simule avec les préfixes. |
| **Classe de stockage** | Le niveau de prix et de disponibilité d’un objet | Moins on accède à la donnée, moins elle coûte à stocker, mais plus elle coûte à récupérer. |
| **Versioning** | La conservation de chaque version d’un objet | Une suppression ajoute un marqueur ; rien n’est perdu. |
| **Politique de compartiment** | Un document JSON attaché au compartiment | Décide qui peut accéder au compartiment, y compris le public. |
| **URL présignée** | Un lien signé, valable un temps limité | Partage un objet privé sans le rendre public. |

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter et découvrir votre espace (10 min)

1. Ouvrez l’**URL de connexion** donnée par l’enseignant (de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`) et connectez-vous avec `etuNN-<prénomnom>` et le mot de passe temporaire.
2. Choisissez votre nouveau mot de passe.
3. **IAM** → **Utilisateurs** → `etuNN-<prénomnom>`. Repérez la **limite des autorisations** `Atelier-Plafond`, la **balise** `atelier-ns` (sa valeur est votre espace) et, dans l’onglet **Groupes**, le groupe `Atelier-S3-Etudiants`.
4. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**.
5. Dans la barre de recherche, tapez **S3** et ouvrez le service.

> [!IMPORTANT]
> **Point de contrôle**
>
> La page de votre utilisateur affiche la limite des autorisations `Atelier-Plafond`, la balise `atelier-ns` et le groupe `Atelier-S3-Etudiants`.

📸 **CAPTURE** — *La page de votre utilisateur, avec sa limite, sa balise et son groupe (masquez l’identifiant du compte).*

> [!NOTE]
> **Pourquoi pas de défi d’autorisation ?**
>
> L’ancienne version de l’atelier commençait par un défi : « attribuez à votre utilisateur IAM l’autorisation `AmazonS3FullAccess` ». Ici, vos droits S3 viennent du groupe `Atelier-S3-Etudiants` : sa politique n’autorise S3 que sur les compartiments dont le nom commence par votre espace. C’est ce qui rend l’atelier sûr sur un compte partagé.

### Partie A — Créer un compartiment privé (15 min)

1. Cliquez sur **Créer un compartiment**. Type : **Usage général**.
2. Nom : `etuNN-terangashop-<initiales>-produits` (par exemple `etu07-terangashop-fd-produits`).
3. Faites défiler la page **sans rien modifier**, sauf la section **Balises** : ajoutez la balise `atelier-ns` = `etuNN`. Observez les autres réglages proposés par défaut (tableau ci-dessous).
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

Testez maintenant les limites de votre espace :

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | **Créer un compartiment** nommé `terangashop-<initiales>-test` (sans `etuNN-`) | Refusé : **AccessDenied**, vous ne pouvez créer que des compartiments `etuNN-…` | |
| 2 | Dans la liste, ouvrir le compartiment `etuMM-…` d’un autre étudiant (s’il y en a un) | Refusé : refus implicite, ce n’est pas votre espace | |

> [!TIP]
> **Astuce**
>
> Lisez attentivement les messages d’erreur : ils indiquent l’action refusée et la ressource visée.

> [!NOTE]
> **Avertissements dans la console**
>
> La console S3 peut afficher des avertissements sur certaines pages (tableaux de bord Storage Lens, points d’accès…) : la politique de votre groupe ne donne volontairement pas ces droits. Ce n’est pas une erreur.

📸 **CAPTURE** — *La liste des compartiments avec votre compartiment produits, puis le refus du test n° 1.*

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
| 3 | Ouvrir l’URL de l’objet dans une fenêtre privée | Refusé : un message XML **AccessDenied** s’affiche, car le compartiment est privé | |
| 4 | Ouvrir l’URL présignée dans la fenêtre privée | Autorisé : l’image s’affiche | |
| 5 | Rouvrir l’URL présignée 15 minutes plus tard | Refusé : le lien a expiré | |

> [!NOTE]
> **Pourquoi ?**
>
> L’URL présignée contient une signature calculée avec **vos** identifiants : elle prête temporairement votre droit de lecture sur **cet objet seulement**. C’est la bonne façon d’envoyer une facture à un client sans rendre le compartiment public. L’ancienne version de l’atelier ne présentait que l’URL de l’objet, qui ne fonctionne que sur un compartiment public.

📸 **CAPTURE** — *Le refus du test n° 3 et l’image affichée au test n° 4.*

### Partie C — Le versioning (20 min)

1. Dans le compartiment : onglet **Propriétés** → **Gestion des versions de compartiment** → **Modifier** → **Activer** → **Enregistrer les modifications**.
2. Sur votre ordinateur, créez un fichier `prix.txt` contenant `Chemise wax : 15 000 FCFA` et chargez-le à la racine du compartiment.
3. Modifiez le fichier en `Chemise wax : 12 000 FCFA` et chargez-le de nouveau, **sous le même nom**.
4. Activez l’interrupteur **Afficher les versions** au-dessus de la liste : `prix.txt` apparaît avec **deux versions**. Désactivez-le.
5. Supprimez `prix.txt` normalement (cochez-le → **Supprimer** → tapez `supprimer`). Le fichier disparaît de la liste.
6. Réactivez **Afficher les versions** : un **marqueur de suppression** est apparu au-dessus des deux versions.
7. Cochez **uniquement le marqueur de suppression** → **Supprimer** → tapez `supprimer définitivement`. Désactivez **Afficher les versions** : `prix.txt` est revenu, avec le prix à 12 000 FCFA.
8. Bonus : réaffichez les versions, cliquez sur la plus ancienne et téléchargez-la : l’ancien prix est toujours là.

![Les quatre étapes du versioning : envoi, nouvel envoi, suppression, restauration](../images/versioning.png)

> [!WARNING]
> **Attention**
>
> Une fois activé, le versioning ne peut plus être désactivé, seulement **suspendu**.
>
> Chaque version est stockée et **facturée**. En production, on l’accompagne d’une règle de cycle de vie qui supprime les anciennes versions (partie E).
>
> Pour supprimer **vraiment** un fichier, il faut supprimer toutes ses versions.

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

1. **Créer un compartiment** → nom `etuNN-terangashop-<initiales>-site`. Ajoutez la balise `atelier-ns` = `etuNN`.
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
3. Onglet **Autorisations** → **Stratégie de compartiment** → **Modifier**, collez la politique ci-dessous en remplaçant `etuNN` et `<initiales>`, puis **Enregistrer les modifications**.

**politique-site.json**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "LecturePubliqueDuSite",
    "Effect": "Allow",
    "Principal": "*",
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::etuNN-terangashop-<initiales>-site/*"
  }]
}
```

> [!WARNING]
> **Si l’enregistrement est refusé**
>
> Un message indiquant que la politique est bloquée par les paramètres de blocage de l’accès public **du compte** signifie que l’enseignant n’a pas encore assoupli ce réglage : prévenez-le, ne cherchez pas à le contourner. Un message qui parle du **compartiment** signifie que vous avez oublié de décocher **Bloquer tout l’accès public** à l’étape F.1.

#### F.4 Tester

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 6 | Ouvrir l’adresse du point de terminaison (`http://etuNN-terangashop-<initiales>-site.s3-website.eu-west-3.amazonaws.com`) | Le site s’affiche, page d’accueil comprise | |
| 7 | Ajouter `/page-inexistante` à la fin de l’adresse | La page d’erreur (ici l’accueil) s’affiche | |
| 8 | Remplacer `http://` par `https://` dans l’adresse | Échec : le point de terminaison « site Web » ne gère pas HTTPS | |

> [!WARNING]
> **Attention**
>
> Ce compartiment est **public** : tout ce que vous y déposez est lisible par n’importe qui. Il ne doit contenir que le site, jamais de données.
>
> L’ancienne version de l’atelier ouvrait le site par l’**URL de l’objet** `index.html` : cela fonctionne, mais sans page d’index ni page d’erreur. Le point de terminaison « site Web » est la méthode prévue pour cela.
>
> En production, on garde le compartiment **privé** et on place **CloudFront** devant, avec HTTPS et un Origin Access Control.

📸 **CAPTURE** — *Le site affiché par le point de terminaison S3.*

### Partie G — Contrôler l’exposition et exiger HTTPS (15 min)

#### G.1 Repérer les compartiments publics

1. Revenez à la liste des compartiments : la colonne d’accès indique **Public** pour votre site et non public pour vos produits.
2. Menu de gauche → **Paramètres de blocage de l’accès public pour ce compte** : observez quels blocages sont actifs et lesquels l’enseignant a désactivés pour permettre la partie F.
3. Menu de gauche → **Analyseur d’accès IAM pour S3**, puis choisissez l’analyseur `atelier-analyseur` créé par l’enseignant (type **Accès externe**, zone de confiance **Compte actuel**, Région Paris) : le compartiment de votre site apparaît comme accessible publiquement, comme ceux des autres étudiants qui en sont à la même partie.

#### G.2 Refuser tout accès sans HTTPS au compartiment des produits

Compartiment `etuNN-terangashop-<initiales>-produits` → **Autorisations** → **Stratégie de compartiment** → **Modifier**, collez la politique ci-dessous en remplaçant `etuNN` et `<initiales>` :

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
      "arn:aws:s3:::etuNN-terangashop-<initiales>-produits",
      "arn:aws:s3:::etuNN-terangashop-<initiales>-produits/*"
    ],
    "Condition": { "Bool": { "aws:SecureTransport": "false" } }
  }]
}
```

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 9 | Générer une nouvelle URL présignée et l’ouvrir telle quelle (HTTPS) | Autorisé | |
| 10 | Ouvrir la même URL en remplaçant `https://` par `http://`. Si le navigateur repasse seul en HTTPS, utilisez `curl -I "http://…"` (dans CloudShell, par exemple) | Refusé : **403 AccessDenied**, le Deny explicite l’emporte | |

> [!NOTE]
> **Pourquoi ?**
>
> Comme dans l’atelier IAM, un **Deny explicite l’emporte toujours** : même avec une URL correctement signée, une requête en HTTP clair est refusée. C’est ainsi qu’on impose le chiffrement **en transit**, en plus du chiffrement **au repos** déjà actif par défaut.

📸 **CAPTURE** — *Le résultat du test n° 10.*

## 5. Défis bonus

### Bonus 1 — Refaire les parties A à E en ligne de commande

Utilisez les commandes de l’annexe dans **CloudShell**, sur un nouveau compartiment `etuNN-terangashop-<initiales>-cli`, et comparez avec la console : qu’est-ce qui est plus rapide ? plus facile à rejouer ?

### Bonus 2 — Compléter la règle de cycle de vie

Sur le compartiment produits, créez une règle `menage-versions` pour **tout le compartiment** (sans filtre de préfixe) : supprimer les **chargements partitionnés incomplets** après 7 jours, supprimer définitivement les versions non actuelles après 30 jours en **ne conservant que les 3 plus récentes**, et supprimer les **marqueurs de suppression expirés**. Quel coût invisible chacune de ces trois actions évite-t-elle ? Pourquoi est-ce particulièrement utile sur un compartiment versionné ?

## 6. Nettoyage (obligatoire)

Avec votre utilisateur `etuNN-<prénomnom>` :

|  | **Action** | **Où** |
|----|----|----|
| ☐ | **Vider** puis **supprimer** chaque compartiment : produits, site et, si vous avez fait le bonus 1, `-cli`. « Vider » supprime aussi toutes les versions | S3 → Compartiments → Vider, puis Supprimer |
| ☐ | Ne pas supprimer l’analyseur `atelier-analyseur` : il appartient à l’enseignant | — |
| ☐ | Garder votre utilisateur `etuNN-<prénomnom>` : sa suppression est bloquée, et il servira aux prochains ateliers | — |

> [!NOTE]
> **Remarque**
>
> La politique « HTTPS obligatoire » peut bloquer certaines actions de nettoyage faites en HTTP par de vieux outils. La console et la CLI utilisent HTTPS : elles ne sont pas concernées. L’enseignant passera ensuite un script de nettoyage sur tout le compte.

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
9. Pour la partie F, l’enseignant a dû assouplir un réglage de sécurité du compte. Lequel, quel risque cela crée-t-il, et pourquoi ne le ferait-on pas tel quel en production ?

## Annexe — Équivalents en ligne de commande

Pour le bonus 1. Lancez ces commandes dans **CloudShell**, connecté avec `etuNN-<prénomnom>`, en remplaçant `etuNN` par votre espace et `<initiales>` par vos initiales. Envoyez d’abord vos fichiers dans CloudShell (**Actions** → **Upload file**), dans les dossiers `images`, `factures` et `mon-site`. Documentation : <https://docs.aws.amazon.com/AmazonS3/latest/userguide/>

**terminal — bash**

```bash
B=etuNN-terangashop-<initiales>-cli
# Partie A : créer le compartiment (Paris), vérifier qu'il est privé et chiffré
aws s3 mb s3://$B --region eu-west-3
aws s3api put-bucket-tagging --bucket $B --tagging 'TagSet=[{Key=atelier-ns,Value=etuNN}]'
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
# Partie F : site statique (compartiment dédié, public : voir la partie F)
S=etuNN-terangashop-<initiales>-site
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

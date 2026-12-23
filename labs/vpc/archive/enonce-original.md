# Atelier : construire et sécuriser un réseau avec Amazon VPC

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027**

*Sous-réseaux publics et privés, tables de routage, passerelle Internet, NAT Gateway, groupes de sécurité, ACL réseau, endpoints et journaux de flux : construire pas à pas le réseau d’une boutique en ligne.*

> [!NOTE]
> Version **d’origine** de l’énoncé, écrite pour un compte AWS personnel par étudiant. Conservée pour référence : l’énoncé en vigueur est [`../enonce/enonce.md`](../enonce/enonce.md).

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 3 h environ (parties A à I), plus les défis bonus |
| **Prérequis** | Un compte AWS et l’utilisateur admin-\<prénom> créé lors de l’atelier IAM ; le cours VPC ; un navigateur récent. Aucune installation sur votre ordinateur. |
| **Coût** | Moins de 1 $ si vous supprimez tout le jour même (section 6). La NAT Gateway (environ 0,05 $ par heure plus le trafic) et chaque adresse IPv4 publique (0,005 $ par heure) sont facturées tant qu’elles existent. Les instances t3.micro peuvent être couvertes par l’offre gratuite de votre compte. |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Dans la console en français, un VPC s’appelle aussi « cloud privé virtuel », un sous-réseau « subnet » et une table de routage « route table ».

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Créer un **VPC** et le découper en **sous-réseaux** répartis sur deux zones de disponibilité ;
- Rendre un sous-réseau **public** grâce à une **passerelle Internet** et une **table de routage** ;
- Publier un serveur Web sans ouvrir le port SSH, et administrer une instance **privée** sans IP publique ;
- Donner un accès sortant à Internet au réseau privé avec une **NAT Gateway** ;
- Joindre Amazon S3 sans Internet grâce à un **endpoint de passerelle** ;
- Comprendre par l’expérience la différence entre **groupe de sécurité** (avec état) et **ACL réseau** (sans état) ;
- Observer le trafic accepté et refusé avec les **journaux de flux VPC**.

## 2. Le scénario : TerangaShop

TerangaShop, la boutique en ligne dakaroise (fictive) des ateliers IAM et S3, veut héberger son application sur AWS. L’équipe a trois exigences :

- **Le site** doit être joignable depuis Internet, mais rien d’autre ne doit l’être ;
- **Le serveur d’application** doit rester privé tout en pouvant télécharger ses mises à jour ;
- **L’équipe** doit pouvoir administrer les serveurs sans port SSH ouvert sur Internet et voir ce qui se passe sur le réseau.

Le réseau couvre deux zones de disponibilité, comme en production, même si l’atelier ne lance des serveurs que dans la première. Dans tout l’atelier, gardez les noms indiqués : ils sont repris d’une étape à l’autre et dans le nettoyage.

**Architecture cible** à la fin de l’atelier :

![Le VPC de TerangaShop : deux zones, des sous-réseaux publics et privés, deux tables de routage.](../images/architecture-cible-original.png)

## 3. Rappels essentiels

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **VPC** | Un réseau privé isolé dans une Région | Couvre toutes les zones de la Région |
| **Bloc CIDR** | La plage d’adresses, par exemple `10.0.0.0/16` | /16 = 65 536 adresses ; /24 = 256 |
| **Sous-réseau** | Une portion de la plage du VPC, dans une seule zone | AWS réserve 5 adresses par sous-réseau |
| **Table de routage** | Les règles qui disent où envoyer le trafic | La route `local` relie tout le VPC |
| **Passerelle Internet** | La porte du VPC vers Internet | Un sous-réseau est public s’il a une route vers elle |
| **NAT Gateway** | Sortie Internet pour les ressources privées | Internet ne peut pas initier de connexion ; payante |
| **Groupe de sécurité** | Pare-feu autour d’une ressource | Avec état, autorisations seulement |
| **ACL réseau** | Pare-feu à l’entrée d’un sous-réseau | Sans état, autorise et refuse, règles numérotées |
| **Endpoint VPC** | Accès privé à un service AWS | Passerelle (S3, DynamoDB) gratuite |
| **Journaux de flux** | L’historique des connexions du réseau | Métadonnées seulement, ACCEPT ou REJECT |

## 4. Déroulé de l’atelier

### Étape 0 — Préparation (5 min)

1. Connectez-vous avec **admin-\<prénom>** (pas avec le compte root) via l’URL de connexion de votre compte.
2. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**.
3. Dans la barre de recherche, tapez **VPC** et ouvrez le service. Ouvrez **Vos VPC** : un VPC par défaut existe déjà, avec la plage `172.31.0.0/16`.
4. Ouvrez **Sous-réseaux** et filtrez sur ce VPC par défaut : notez combien de sous-réseaux il contient et dans quelles zones.

> [!NOTE]
> **Pourquoi ne pas utiliser le VPC par défaut ?**
>
> Tous ses sous-réseaux sont publics : une instance qu’on y lance reçoit une IP publique. C’est pratique pour un test rapide, pas pour une application qui doit garder ses données à l’abri. Vous allez construire votre propre VPC, composant par composant.

### Partie A — Créer le VPC (10 min)

1. **Vos VPC** → **Créer un VPC**. Choisissez **VPC uniquement** (pas « VPC et plus » : l’assistant ferait tout à votre place).
2. Nom : `terangashop-vpc`. Bloc d’adresse CIDR IPv4 : **saisie manuelle**, `10.0.0.0/16`. Pas de bloc IPv6. Location : **Par défaut**. Cliquez sur **Créer un VPC**.
3. Sélectionnez le VPC → **Actions** → **Modifier les paramètres du VPC** → cochez **Activer les noms d’hôte DNS** → **Enregistrer**.
4. Dans le menu de gauche, ouvrez **Tables de routage**, **Listes ACL réseau** et **Groupes de sécurité**, filtrés sur `terangashop-vpc`.

> [!IMPORTANT]
> **Point de contrôle**
>
> AWS a créé automatiquement, avec votre VPC, une **table de routage principale** (une seule route : `10.0.0.0/16 → local`), une **ACL réseau par défaut** (tout autorisé) et un **groupe de sécurité par défaut**. Vous ne les supprimerez pas : ils disparaissent avec le VPC.

📸 **CAPTURE** — *Le VPC terangashop-vpc avec son bloc CIDR et sa table de routage principale.*

### Partie B — Découper le réseau en sous-réseaux (15 min)

1. **Sous-réseaux** → **Créer un sous-réseau** → VPC : `terangashop-vpc`.
2. Ajoutez les quatre sous-réseaux du tableau ci-dessous dans le même formulaire (bouton **Ajouter un nouveau sous-réseau**), puis cliquez sur **Créer un sous-réseau**.

| **Nom** | **Zone de disponibilité** | **Bloc CIDR** | **Rôle** |
|----|----|----|----|
| `public-a` | eu-west-3a | `10.0.1.0/24` | Serveur Web, accessible depuis Internet |
| `public-b` | eu-west-3b | `10.0.2.0/24` | Réserve pour la haute disponibilité |
| `prive-a` | eu-west-3a | `10.0.11.0/24` | Serveur d’application |
| `prive-b` | eu-west-3b | `10.0.12.0/24` | Réserve pour la haute disponibilité |

3. Sélectionnez `public-a` et regardez la colonne **Adresses IPv4 disponibles**.

> [!NOTE]
> **Pourquoi 251 et pas 256 ?**
>
> Dans chaque sous-réseau, AWS réserve 5 adresses : `.0` (adresse du réseau), `.1` (routeur du VPC), `.2` (serveur DNS), `.3` (usage futur) et `.255` (diffusion). L’ancienne version de l’atelier créait un seul sous-réseau sans choisir de zone : ici, chaque type de sous-réseau existe dans deux zones, ce qui permet de survivre à la panne d’une zone.

> [!IMPORTANT]
> **Point de contrôle**
>
> Les quatre sous-réseaux sont **Disponibles** et chacun est associé à la **table de routage principale**. À ce stade, ils sont tous privés : aucune route ne mène à Internet.

### Partie C — Ouvrir l’accès à Internet (15 min)

#### C.1 La passerelle Internet

1. **Passerelles Internet** → **Créer une passerelle Internet** → nom `terangashop-igw` → **Créer**.
2. Son état est **Detached**. **Actions** → **Attacher au VPC** → `terangashop-vpc` → **Attacher la passerelle Internet**.

#### C.2 Une table de routage pour les sous-réseaux publics

1. **Tables de routage** → **Créer une table de routage** → nom `rt-public`, VPC `terangashop-vpc` → **Créer**.
2. Onglet **Routes** → **Modifier les routes** → **Ajouter une route** : destination `0.0.0.0/0`, cible **Passerelle Internet** → `terangashop-igw` → **Enregistrer**.
3. Onglet **Associations de sous-réseau** → **Modifier les associations** → cochez `public-a` et `public-b` → **Enregistrer**.
4. Pour `public-a` puis `public-b` : **Sous-réseaux** → **Actions** → **Modifier les paramètres du sous-réseau** → cochez **Activer l’attribution automatique d’adresse IPv4 publique** → **Enregistrer**.

> [!NOTE]
> **Pourquoi une table dédiée plutôt que la table principale ?**
>
> Tout nouveau sous-réseau sans association explicite utilise la table principale. Si elle menait à Internet, chaque sous-réseau créé par erreur serait public. On garde donc la table principale **privée** et on associe volontairement les sous-réseaux publics à `rt-public`.

> [!IMPORTANT]
> **Point de contrôle**
>
> `rt-public` contient deux routes (`10.0.0.0/16 → local` et `0.0.0.0/0 → igw-…`) et deux associations. `prive-a` et `prive-b` utilisent toujours la table principale.

📸 **CAPTURE** — *Les routes et les associations de rt-public.*

### Partie D — Publier le serveur Web (20 min)

#### D.1 Le groupe de sécurité du serveur

1. **Groupes de sécurité** (dans VPC ou EC2) → **Créer un groupe de sécurité** → nom `sg-web`, description « HTTP depuis Internet », VPC `terangashop-vpc`.
2. Règle entrante : type **HTTP**, port 80, source **Anywhere-IPv4** (`0.0.0.0/0`). Pas de règle SSH. Laissez la règle sortante par défaut → **Créer**.

#### D.2 L’instance web-public

1. **EC2** → **Lancer des instances** → nom `web-public`, image **Amazon Linux 2023**, type **t3.micro**.
2. Paire de clés : **Continuer sans paire de clés** (vous n’en aurez pas besoin).
3. **Paramètres réseau** → **Modifier** : VPC `terangashop-vpc`, sous-réseau `public-a`, **Attribuer automatiquement l’IP publique : Activer**, groupe de sécurité existant `sg-web`.
4. **Détails avancés** → **Données utilisateur** : collez le script ci-dessous, puis **Lancer l’instance**.

**Données utilisateur de web-public**

```bash
#!/bin/bash
dnf install -y nginx
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
echo "<h1>TerangaShop</h1><p>Servi depuis le sous-réseau public, zone $AZ</p>" > /usr/share/nginx/html/index.html
systemctl enable --now nginx
```

5. Attendez que les **contrôles de statut** soient à 2/2, copiez l’**adresse IPv4 publique** et ouvrez `http://<IP publique>` dans votre navigateur (bien en `http`, pas en `https`).

#### D.3 Prouver que c’est la route qui rend le sous-réseau public

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | Ouvrir `http://<IP publique>` | La page TerangaShop s’affiche |  |
| 2 | Dans `rt-public`, supprimer la route `0.0.0.0/0`, puis recharger la page | Le chargement échoue après un long délai |  |
| 3 | Remettre la route `0.0.0.0/0 → terangashop-igw`, recharger | La page s’affiche de nouveau |  |

> [!IMPORTANT]
> **Point de contrôle**
>
> L’instance avait toujours son IP publique et son groupe de sécurité pendant le test 2 : c’est seulement la route vers la passerelle Internet qui faisait du sous-réseau un sous-réseau public.

📸 **CAPTURE** — *La page TerangaShop affichée dans le navigateur, avec l’adresse IP visible.*

### Partie E — Un serveur privé, administré sans rien exposer (20 min)

L’ancienne version de l’atelier testait une connexion SSH depuis Internet. Ici, le serveur d’application n’aura **ni IP publique, ni port SSH ouvert sur Internet**. Vous l’administrerez par un **EC2 Instance Connect Endpoint**, un point d’entrée privé et gratuit dans le VPC.

#### E.1 Deux groupes de sécurité qui se référencent

1. Créez `sg-eice` (description « Endpoint Instance Connect »), VPC `terangashop-vpc`, **aucune règle entrante**, règle sortante par défaut.
2. Créez `sg-app` (description « Serveur d’application »), VPC `terangashop-vpc`, règle entrante : type **SSH**, port 22, source **personnalisée** → le groupe `sg-eice`.

#### E.2 L’endpoint et l’instance

1. **VPC** → **Points de terminaison** → **Créer un point de terminaison** → nom `terangashop-eice`, type **Point de terminaison EC2 Instance Connect**, VPC `terangashop-vpc`, groupe de sécurité `sg-eice`, sous-réseau `prive-a` → **Créer**. Sa création prend quelques minutes.
2. Pendant ce temps, lancez une instance `app-privee` : Amazon Linux 2023, t3.micro, sans paire de clés, sous-réseau `prive-a`, **IP publique : Désactiver**, groupe de sécurité `sg-app`. Pas de données utilisateur.
3. Quand l’endpoint est **Disponible**, sélectionnez `app-privee` → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter à l’aide d’un point de terminaison EC2 Instance Connect** → **Se connecter**. Un terminal s’ouvre dans le navigateur.
4. Dans ce terminal, testez les commandes du tableau ci-dessous.

| **#** | **Commande** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | `curl -m 5 http://10.0.1.x` (IP privée de web-public) | La page TerangaShop : la route `local` relie tout le VPC |  |
| 2 | `curl -m 5 https://aws.amazon.com` | Échec après 5 secondes : aucune route vers Internet |  |
| 3 | `sudo dnf check-update` | Échec : le serveur ne peut pas télécharger ses mises à jour |  |

> [!NOTE]
> **Pourquoi ?**
>
> L’endpoint pousse une clé SSH temporaire valable 60 secondes et relaie la connexion à l’intérieur du VPC. Le port 22 de `app-privee` n’accepte que le trafic venant de `sg-eice` : aucune adresse IP n’est citée, et rien n’est ouvert sur Internet. L’accès est contrôlé par vos permissions IAM et journalisé dans CloudTrail.

📸 **CAPTURE** — *Le terminal de app-privee avec le résultat des tests 1 et 2.*

### Partie F — La NAT Gateway (15 min)

> [!WARNING]
> **Coût : à supprimer le jour même**
>
> Une NAT Gateway est facturée à l’heure (environ 0,05 $ dans la Région de Paris) et au gigaoctet traité, même si personne ne l’utilise : oubliée, elle coûte plus de 30 $ par mois. Elle figure en tête de la liste de nettoyage (section 6).

1. **VPC** → **Passerelles NAT** → **Créer une passerelle NAT** → nom `terangashop-nat`.
2. **Mode de disponibilité : Régional**, gestion des adresses **automatique**, VPC `terangashop-vpc` → **Créer**. Une NAT Gateway régionale (nouveauté de novembre 2025) s’étend toute seule aux zones où vous avez des ressources, sans sous-réseau public dans chaque zone.
3. **Si le mode régional n’apparaît pas** : choisissez le mode **zonal**, sous-réseau `public-b`, type de connectivité **Public**, puis **Allouer une adresse IP Elastic**.
4. Attendez l’état **Available**. Créez la table `rt-prive` (VPC `terangashop-vpc`), ajoutez la route `0.0.0.0/0` → **Passerelle NAT** → `terangashop-nat`, et associez-la à `prive-a` et `prive-b`.
5. Retournez dans le terminal de `app-privee` et relancez les tests 2 et 3 de la partie E, puis `curl -s https://checkip.amazonaws.com`.

> [!IMPORTANT]
> **Point de contrôle**
>
> Les tests passent maintenant. `checkip` affiche l’**adresse IP publique de la NAT Gateway**, pas celle du serveur : vu d’Internet, tout le trafic sortant du réseau privé vient de la NAT. Internet, lui, ne peut toujours pas joindre `app-privee`.

📸 **CAPTURE** — *La sortie de checkip et la page de terangashop-nat montrant la même adresse IP.*

### Partie G — Joindre S3 sans passer par Internet (10 min)

1. **Points de terminaison** → **Créer un point de terminaison** → nom `terangashop-s3`, type **Services AWS**, service `com.amazonaws.eu-west-3.s3` de type **Gateway**.
2. VPC `terangashop-vpc`, table de routage : cochez `rt-prive` uniquement. Politique : **Accès complet** → **Créer**.
3. Ouvrez `rt-prive` → onglet **Routes** : une nouvelle route a pour destination une **liste de préfixes** `pl-…` et pour cible `vpce-…`.

> [!NOTE]
> **Pourquoi ?**
>
> Le trafic du réseau privé vers S3 suit maintenant la route la plus précise, celle de l’endpoint, au lieu de passer par la NAT. Il reste sur le réseau d’AWS et ne coûte rien, alors que le même trafic via la NAT serait facturé au gigaoctet. Lien avec l’atelier S3 : une politique de compartiment peut exiger que l’accès passe par cet endpoint (condition `aws:SourceVpce`).

### Partie H — Groupe de sécurité ou ACL réseau : l’expérience (15 min)

Vous allez placer une ACL réseau devant `public-a` et voir, règle par règle, ce que « sans état » veut dire.

![Une ACL réseau ne se souvient pas de la requête : la réponse doit être autorisée elle aussi.](../images/acl-sans-etat-original.png)

1. **Listes ACL réseau** → **Créer une liste ACL réseau** → nom `nacl-public`, VPC `terangashop-vpc` → **Créer**. Une ACL neuve **refuse tout** par défaut.
2. Onglet **Associations de sous-réseau** → **Modifier** → cochez `public-a` → **Enregistrer**. Rechargez la page du site : test 1.
3. **Règles entrantes** → **Modifier** → règle **100** : HTTP (80), source `0.0.0.0/0`, **Autoriser**. Rechargez : test 2.
4. **Règles sortantes** → **Modifier** → règle **100** : TCP personnalisé, ports `1024-65535`, destination `0.0.0.0/0`, **Autoriser**. Rechargez : test 3.
5. Ouvrez `https://checkip.amazonaws.com` sur votre ordinateur pour connaître votre IP. Règles entrantes → ajoutez la règle **90** : tout le trafic, source `<votre IP>/32`, **Refuser**. Rechargez : test 4. Puis supprimez la règle 90.

| **#** | **Règles de nacl-public** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | Aucune règle (refus implicite) | Le site ne répond plus |  |
| 2 | Entrée HTTP autorisée | Toujours bloqué : la réponse ne peut pas sortir |  |
| 3 | Entrée HTTP et sortie 1024-65535 autorisées | Le site s’affiche |  |
| 4 | Règle 90 qui refuse votre IP, avant la règle 100 | Bloqué pour vous seul : la règle au plus petit numéro l’emporte |  |

6. Pour finir, réassociez `public-a` à l’**ACL par défaut** du VPC (dans l’ACL par défaut → **Associations de sous-réseau** → **Modifier**), afin de ne pas gêner la suite.

> [!WARNING]
> **Attention**
>
> - Un groupe de sécurité ne sait **pas** refuser : pour bloquer une adresse sur tout un sous-réseau, c’est l’ACL réseau qu’il faut.
> - Une erreur d’ACL bloque **tout le sous-réseau**, y compris une NAT Gateway zonale qui s’y trouverait. Testez toujours une ACL sur un sous-réseau à la fois.

📸 **CAPTURE** — *Les règles entrantes et sortantes de nacl-public au moment du test 3.*

### Partie I — Les journaux de flux (10 min, puis 10 min d’attente)

1. **Vos VPC** → sélectionnez `terangashop-vpc` → onglet **Journaux de flux** → **Créer un journal de flux**.
2. Nom `terangashop-flux`, filtre **Tout**, intervalle d’agrégation **1 minute**, destination **CloudWatch Logs**, groupe de journaux `/terangashop/vpc-flux`.
3. Rôle IAM : choisissez de **créer un nouveau rôle de service** si la console le propose. Sinon, créez le rôle avec les commandes de l’annexe et sélectionnez-le → **Créer**.
4. Rechargez plusieurs fois le site, lancez de nouveau `curl` depuis `app-privee`, puis attendez une dizaine de minutes.
5. **CloudWatch** → **Groupes de journaux** → `/terangashop/vpc-flux` → ouvrez le flux de l’interface réseau de `web-public`. Cherchez des lignes **ACCEPT** sur le port 80 et des lignes **REJECT** sur d’autres ports.

> [!NOTE]
> **À savoir**
>
> Dans les minutes qui suivent l’attribution d’une IP publique, des robots d’Internet tentent déjà de se connecter, souvent sur les ports 22 (SSH) et 3389 (RDP). Vous les verrez dans les lignes REJECT : c’est la preuve concrète qu’il ne faut jamais ouvrir SSH à `0.0.0.0/0`. Depuis juin 2026, les journaux de flux peuvent aussi inclure les étiquettes des instances EC2, ce qui facilite leur lecture.

📸 **CAPTURE** — *Trois lignes de journal : une ACCEPT sur le port 80 et deux REJECT, avec leurs ports.*

## 5. Défis bonus

### Défi 1 — Relier deux VPC par peering

Créez un second VPC `terangashop-vpc-2` en `10.1.0.0/16` avec un sous-réseau `10.1.1.0/24`, puis une **connexion d’appairage** entre les deux VPC (que vous acceptez). Ajoutez la route vers l’autre VPC dans `rt-prive` et dans la table du second VPC. Lancez-y une petite instance et montrez que `app-privee` la joint (ping ICMP autorisé depuis `10.0.0.0/16` dans son groupe de sécurité).

### Défi 2 — Pourquoi les plages ne doivent pas se chevaucher

Essayez de créer un VPC en `10.0.0.0/16` puis de l’appairer à `terangashop-vpc`. Notez le message d’erreur et expliquez-le. C’est aussi pourquoi on planifie l’adressage avant de relier un VPC à un réseau d’entreprise.

### Défi 3 — Comparer avec l’assistant « VPC et plus »

Ouvrez **Créer un VPC** → **VPC et plus** et regardez l’aperçu sans rien créer. Retrouvez chacun des composants que vous avez construits à la main. Que propose l’assistant pour les passerelles NAT et pour les endpoints S3 ?

### Défi 4 — Reachability Analyzer

Avec **Network Reachability Analyzer**, analysez le chemin entre `terangashop-igw` et `web-public` sur le port 80, puis vers `app-privee` sur le port 22. Expliquez chaque résultat. Attention : chaque analyse est facturée environ 0,10 $.

## 6. Nettoyage

Supprimez les ressources **dans cet ordre** : certaines en bloquent d’autres, et les plus coûteuses viennent en premier.

| **✓** | **Ressource** | **Où** | **Remarque** |
|----|----|----|----|
| ☐ | Instances `web-public`, `app-privee` (et celle du défi 1) | EC2 → Instances → Résilier | Attendre l’état Résiliée |
| ☐ | NAT Gateway `terangashop-nat` | VPC → Passerelles NAT → Supprimer | La plus coûteuse : vérifier l’état Deleted |
| ☐ | Adresse IP Elastic de la NAT (mode zonal) | EC2 → Adresses IP Elastic → Libérer | Facturée tant qu’elle n’est pas libérée |
| ☐ | Endpoints `terangashop-eice` et `terangashop-s3` | VPC → Points de terminaison |  |
| ☐ | Journal de flux et groupe `/terangashop/vpc-flux` | VPC (onglet Journaux de flux), puis CloudWatch | Et le rôle IAM créé pour eux |
| ☐ | Peering et `terangashop-vpc-2` (défis) | VPC → Connexions d’appairage, puis Vos VPC |  |
| ☐ | VPC `terangashop-vpc` | VPC → Vos VPC → Supprimer | Supprime avec lui passerelle Internet, sous-réseaux, tables, ACL et groupes de sécurité |
| ☐ | Vérification finale | EC2 → Adresses IP Elastic ; VPC → Passerelles NAT | Les deux listes doivent être vides |

## 7. Questions

1. Qu’est-ce qui distingue, techniquement, `public-a` de `prive-a` ? Appuyez-vous sur le test 2 de la partie D.
2. Combien d’adresses IP utilisables contient un sous-réseau `/24` dans AWS ? Et un `/28` ?
3. Pourquoi `app-privee` pouvait-elle joindre `web-public` (partie E, test 1) alors qu’elle n’atteignait pas Internet ?
4. Quelle adresse IP voit un site Internet quand `app-privee` le contacte ? Pourquoi ?
5. Dans la partie H, pourquoi le test 2 échoue-t-il alors que le port 80 est autorisé en entrée ? Que se serait-il passé avec un groupe de sécurité ?
6. Citez deux avantages de l’endpoint EC2 Instance Connect par rapport à un bastion SSH.
7. Pourquoi l’endpoint de passerelle S3 est-il préférable à la NAT pour accéder à S3 depuis le réseau privé ?
8. Les VPC A et B sont appairés, ainsi que B et C. A peut-il joindre C ? Quel service AWS permettrait de relier facilement des dizaines de VPC ?

## Annexe — Les mêmes étapes avec l’AWS CLI

Pour ceux qui ont installé l’AWS CLI v2 lors de l’atelier IAM. Ces commandes reproduisent les parties A à C ; remplacez les identifiants (`vpc-…`, `subnet-…`) par ceux que renvoient les commandes précédentes.

**terminal — bash**

```bash
# Partie A : le VPC
aws ec2 create-vpc --cidr-block 10.0.0.0/16 \
  --tag-specifications 'ResourceType=vpc,Tags=[{Key=Name,Value=terangashop-vpc}]'
aws ec2 modify-vpc-attribute --vpc-id vpc-xxxx --enable-dns-hostnames

# Partie B : un sous-réseau (répéter pour les trois autres)
aws ec2 create-subnet --vpc-id vpc-xxxx --cidr-block 10.0.1.0/24 \
  --availability-zone eu-west-3a \
  --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=public-a}]'

# Partie C : passerelle Internet et table publique
aws ec2 create-internet-gateway
aws ec2 attach-internet-gateway --internet-gateway-id igw-xxxx --vpc-id vpc-xxxx
aws ec2 create-route-table --vpc-id vpc-xxxx
aws ec2 create-route --route-table-id rtb-xxxx \
  --destination-cidr-block 0.0.0.0/0 --gateway-id igw-xxxx
aws ec2 associate-route-table --route-table-id rtb-xxxx --subnet-id subnet-xxxx
aws ec2 modify-subnet-attribute --subnet-id subnet-xxxx --map-public-ip-on-launch

# Partie F : NAT Gateway régionale
aws ec2 create-nat-gateway --vpc-id vpc-xxxx --availability-mode regional

# Vérifier : toutes les routes du VPC
aws ec2 describe-route-tables --filters Name=vpc-id,Values=vpc-xxxx \
  --query 'RouteTables[].Routes[]' --output table
```

**Rôle pour les journaux de flux (partie I)**, si la console ne le crée pas : créez un rôle de confiance pour le service `vpc-flow-logs.amazonaws.com` et attachez-lui une politique autorisant `logs:CreateLogStream`, `logs:PutLogEvents` et `logs:DescribeLogStreams` sur le groupe `/terangashop/vpc-flux`.

**Pour aller plus loin :** le guide de l’utilisateur Amazon VPC, docs.aws.amazon.com/vpc, en particulier les pages « Exemples de configurations VPC » et « Bonnes pratiques de sécurité pour votre VPC ».

# Atelier : construire et sécuriser un réseau avec Amazon VPC

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027 · VERSION COMPTE PARTAGÉ**

*Sous-réseaux publics et privés, tables de routage, passerelle Internet, NAT Gateway, groupes de sécurité, ACL réseau, endpoints et journaux de flux : construire pas à pas le réseau d’une boutique en ligne.*

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 3 h environ (parties A à I), plus les défis bonus |
| **Prérequis** | Les identifiants donnés par l’enseignant : votre utilisateur `etuNN-<prénomnom>` (prénom et nom collés, sans accent, en minuscules : `etu01-fatoundiaye`), un mot de passe temporaire et l’URL de connexion du compte de l’atelier<br>Le cours VPC ; un navigateur récent. Aucune installation sur votre ordinateur.<br>AWS CLI : facultatif, utilisée depuis CloudShell dans la console (annexe) |
| **Coût** | Rien à payer : tout se fait sur le compte de l’atelier. Mais instances et adresses publiques sont facturées au compte tant qu’elles existent : le nettoyage de la section 6 est obligatoire. |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Dans la console en français, un VPC s’appelle aussi « cloud privé virtuel », un sous-réseau « subnet » et une table de routage « route table ».

> [!IMPORTANT]
> **Un seul VPC pour toute la classe**
>
> Tout le groupe travaille sur le même compte AWS, et dans le **même VPC** : `atelier-vpc`, créé par l’enseignant. AWS n’en autorise que quelques-uns par Région.
>
> - Ce qui s’appelle `atelier-…` est **partagé** : vous l’utilisez, vous ne le modifiez pas.
> - Ce que vous créez s’appelle `etuNN-…` et porte la balise `atelier-ns` = `etuNN` (remplacez `etuNN` par l’espace que l’enseignant vous donne). Sans cette balise, la création est refusée.
> - Votre **bloc d’adresses** est `10.0.NN.0/24`, où `NN` est votre numéro **sans zéro devant** : `etu07` → `10.0.7.0/24`, `etu12` → `10.0.12.0/24`. N’en sortez pas : vous prendriez la place d’un autre.
>
> Travaillez dans la Région **Europe (Paris) eu-west-3**, avec des instances **t3.micro**, et n’ayez pas plus de **deux instances en marche** à la fois. Les listes de la console affichent aussi les ressources des autres : tapez votre `etuNN` dans la barre de filtre.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Découper un VPC en sous-réseaux répartis sur deux zones de disponibilité ;
- Rendre un sous-réseau public grâce à une passerelle Internet et une table de routage ;
- Publier un serveur Web sans ouvrir le port SSH, et administrer une instance privée sans IP publique ;
- Donner un accès sortant à Internet au réseau privé avec une NAT Gateway ;
- Joindre Amazon S3 sans Internet grâce à un endpoint de passerelle ;
- Comprendre par l’expérience la différence entre groupe de sécurité (avec état) et ACL réseau (sans état) ;
- Observer le trafic accepté et refusé avec les journaux de flux VPC.

## 2. Le scénario : TerangaShop

TerangaShop, la boutique en ligne dakaroise (fictive) des ateliers précédents, veut héberger son application sur AWS. L’équipe a trois exigences :

- Le site doit être joignable depuis Internet, mais **rien d’autre** ne doit l’être ;
- Le serveur d’application doit rester **privé** tout en pouvant télécharger ses mises à jour ;
- L’équipe doit pouvoir administrer les serveurs **sans port SSH ouvert** sur Internet et voir ce qui se passe sur le réseau.

Le réseau couvre deux zones de disponibilité, comme en production, même si l’atelier ne lance des serveurs que dans la première.

**Architecture cible** à la fin de l’atelier :

![Architecture cible : un VPC partagé avec sa passerelle, sa NAT et ses endpoints, et les quatre sous-réseaux d’un étudiant répartis sur deux zones](../images/architecture-cible.png)

## 3. Rappels essentiels

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **VPC** | Un réseau privé isolé dans une Région | Couvre toutes les zones de la Région |
| **Bloc CIDR** | La plage d’adresses, par exemple `10.0.0.0/16` | `/16` = 65 536 adresses ; `/24` = 256 ; `/26` = 64 |
| **Sous-réseau** | Une portion de la plage du VPC, dans une seule zone | AWS réserve 5 adresses par sous-réseau |
| **Table de routage** | Les règles qui disent où envoyer le trafic | La route `local` relie tout le VPC |
| **Passerelle Internet** | La porte du VPC vers Internet | Un sous-réseau est public s’il a une route vers elle |
| **NAT Gateway** | Sortie Internet pour les ressources privées | Internet ne peut pas initier de connexion ; payante |
| **Groupe de sécurité** | Pare-feu autour d’une ressource | Avec état, autorisations seulement |
| **ACL réseau** | Pare-feu à l’entrée d’un sous-réseau | Sans état, autorise et refuse, règles numérotées |
| **Endpoint VPC** | Accès privé à un service AWS | Passerelle (S3, DynamoDB) gratuite |
| **Journaux de flux** | L’historique des connexions du réseau | Métadonnées seulement, `ACCEPT` ou `REJECT` |

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter (5 min)

1. Ouvrez l’**URL de connexion** donnée par l’enseignant (de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`), connectez-vous avec `etuNN-<prénomnom>` et le mot de passe temporaire, puis choisissez votre nouveau mot de passe.
2. **IAM** → **Utilisateurs** → `etuNN-<prénomnom>`. Repérez la **limite des autorisations** `Atelier-Plafond`, la **balise** `atelier-ns` et, dans l’onglet **Groupes**, le groupe `Atelier-VPC-Etudiants`.
3. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**, puis ouvrez le service **VPC**.

### Partie A — Explorer le VPC partagé (10 min)

1. **Vos VPC** : vous voyez le VPC par défaut (`172.31.0.0/16`) et `atelier-vpc` (`10.0.0.0/16`). Ouvrez `atelier-vpc` et notez son bloc CIDR et le réglage **Noms d’hôte DNS**.
2. Ouvrez **Tables de routage**, **Listes ACL réseau** et **Groupes de sécurité**, filtrés sur `atelier-vpc`.
3. Calculez votre bloc (`10.0.NN.0/24`) et notez les quatre sous-réseaux de la partie B.

> [!IMPORTANT]
> **Point de contrôle**
>
> AWS a créé automatiquement, avec le VPC, une **table de routage principale** (une seule route : `10.0.0.0/16` → `local`), une **ACL réseau par défaut** (`atelier-acl-defaut`, tout autorisé) et un **groupe de sécurité par défaut**.

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | **Créer un VPC** (**VPC uniquement**), nom `etuNN-vpc`, bloc `10.9.0.0/16` | Refusé : seul l’enseignant crée des VPC | |

> [!NOTE]
> **Pourquoi ne pas utiliser le VPC par défaut ?**
>
> Tous ses sous-réseaux sont publics : une instance qu’on y lance reçoit une IP publique. C’est pratique pour un test rapide, pas pour une application qui doit garder ses données à l’abri.

📸 **CAPTURE** — *Le VPC atelier-vpc avec son bloc CIDR, et le refus du test n° 1.*

### Partie B — Découper votre bloc en sous-réseaux (15 min)

1. **Sous-réseaux** → **Créer un sous-réseau** → VPC : `atelier-vpc`.
2. Ajoutez les quatre sous-réseaux du tableau dans le même formulaire (bouton **Ajouter un nouveau sous-réseau**). Pour **chacun**, ajoutez la balise `atelier-ns` = `etuNN`. Puis **Créer un sous-réseau**.

| **Nom** | **Zone de disponibilité** | **Bloc CIDR** | **Rôle** |
|----|----|----|----|
| `etuNN-public-a` | `eu-west-3a` | `10.0.NN.0/26` | Serveur Web, accessible depuis Internet |
| `etuNN-public-b` | `eu-west-3b` | `10.0.NN.64/26` | Réserve pour la haute disponibilité |
| `etuNN-prive-a` | `eu-west-3a` | `10.0.NN.128/26` | Serveur d’application |
| `etuNN-prive-b` | `eu-west-3b` | `10.0.NN.192/26` | Réserve pour la haute disponibilité |

3. Sélectionnez `etuNN-public-a` et regardez la colonne **Adresses IPv4 disponibles**.

> [!NOTE]
> **Pourquoi 59 et pas 64 ?**
>
> Dans chaque sous-réseau, AWS réserve 5 adresses : la première (adresse du réseau), la deuxième (routeur du VPC), la troisième (DNS), la quatrième (usage futur) et la dernière (diffusion). Chaque type de sous-réseau existe dans deux zones, ce qui permet de survivre à la panne d’une zone.

> [!IMPORTANT]
> **Point de contrôle**
>
> Vos quatre sous-réseaux sont **Disponibles** et utilisent la table de routage principale. À ce stade, ils sont tous privés : aucune route ne mène à Internet.

### Partie C — Ouvrir l’accès à Internet (15 min)

#### C.1 La passerelle Internet

**Passerelles Internet** → ouvrez `atelier-igw` : elle est **attachée** à `atelier-vpc`. Un VPC n’a qu’une passerelle Internet, c’est pourquoi l’enseignant l’a créée pour tous.

#### C.2 Votre table de routage publique

1. **Tables de routage** → **Créer une table de routage** → nom `etuNN-rt-public`, VPC `atelier-vpc`, balise `atelier-ns` = `etuNN` → **Créer**.
2. Onglet **Routes** → **Modifier les routes** → **Ajouter une route** : destination `0.0.0.0/0`, cible **Passerelle Internet** → `atelier-igw` → **Enregistrer**.
3. Onglet **Associations de sous-réseau** → **Modifier les associations** → cochez `etuNN-public-a` et `etuNN-public-b` → **Enregistrer**.
4. Pour chacun de ces deux sous-réseaux : **Sous-réseaux** → **Actions** → **Modifier les paramètres du sous-réseau** → cochez **Activer l’attribution automatique d’adresse IPv4 publique** → **Enregistrer**.

> [!NOTE]
> **Pourquoi une table dédiée plutôt que la table principale ?**
>
> Tout nouveau sous-réseau sans association explicite utilise la table principale. Si elle menait à Internet, chaque sous-réseau créé par erreur serait public. On garde donc la table principale privée et on associe volontairement les sous-réseaux publics à une table dédiée.

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 2 | Table de routage **principale** de `atelier-vpc` → **Modifier les routes** → ajouter `0.0.0.0/0` → `atelier-igw` | Refusé : cette table est partagée | |

> [!IMPORTANT]
> **Point de contrôle**
>
> `etuNN-rt-public` contient deux routes (`10.0.0.0/16` → `local` et `0.0.0.0/0` → `igw-…`) et deux associations. Vos sous-réseaux privés utilisent toujours la table principale.

📸 **CAPTURE** — *Les routes et les associations de etuNN-rt-public.*

### Partie D — Publier le serveur Web (20 min)

#### D.1 Le groupe de sécurité du serveur

1. **Groupes de sécurité** → **Créer un groupe de sécurité** : nom `etuNN-sg-web`, description `HTTP depuis Internet`, VPC `atelier-vpc`.
2. Règle entrante : type **HTTP**, port 80, source **Anywhere-IPv4** (`0.0.0.0/0`). **Pas de règle SSH.** Laissez la règle sortante par défaut.
3. Balise `atelier-ns` = `etuNN` → **Créer un groupe de sécurité**.

#### D.2 L’instance `etuNN-web-public`

1. **EC2** → **Lancer des instances** : nom `etuNN-web-public`. **Ajouter des balises supplémentaires** : `atelier-ns` = `etuNN`, types de ressources **Instances et Volumes**.
2. Image **Amazon Linux 2023**, type `t3.micro`. Paire de clés : **Continuer sans paire de clés**.
3. **Paramètres réseau** → **Modifier** : VPC `atelier-vpc`, sous-réseau `etuNN-public-a`, attribution automatique de l’IP publique **Activer**, groupe de sécurité existant `etuNN-sg-web`.
4. **Détails avancés** → **Données utilisateur** : collez le script ci-dessous (remplacez `etuNN`), puis **Lancer l’instance**.

**user-data.sh**

```bash
#!/bin/bash
dnf install -y nginx
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
echo "<meta charset='utf-8'><h1>TerangaShop - etuNN</h1><p>Servi depuis le sous-réseau public, zone $AZ</p>" > /usr/share/nginx/html/index.html
systemctl enable --now nginx
```

5. Attendez que les contrôles de statut soient à **3/3** (ou 2/2), copiez l’adresse IPv4 publique et ouvrez `http://<IP publique>` dans votre navigateur (bien en `http`).

> [!WARNING]
> **Si le lancement échoue**
>
> Un long message **UnauthorizedOperation** signifie qu’une règle du compte refuse. Vérifiez : la balise `atelier-ns` porte sur **Instances et Volumes** ; le type est `t3.micro` ; le sous-réseau et le groupe de sécurité sont **les vôtres**.

#### D.3 Prouver que c’est la route qui rend le sous-réseau public

| **#** | **Action** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 3 | Ouvrir `http://<IP publique>` | La page TerangaShop s’affiche | |
| 4 | Dans `etuNN-rt-public`, supprimer la route `0.0.0.0/0`, puis recharger la page | Le chargement échoue après un long délai | |
| 5 | Remettre la route `0.0.0.0/0` → `atelier-igw`, recharger | La page s’affiche de nouveau | |

> [!IMPORTANT]
> **Point de contrôle**
>
> Pendant le test n° 4, l’instance avait toujours son IP publique et son groupe de sécurité : c’est **seulement la route** vers la passerelle Internet qui fait du sous-réseau un sous-réseau public.

📸 **CAPTURE** — *La page TerangaShop dans le navigateur, avec l’adresse IP visible.*

### Partie E — Un serveur privé, administré sans rien exposer (20 min)

Le serveur d’application n’aura ni IP publique, ni port SSH ouvert sur Internet. Vous l’administrerez par un **EC2 Instance Connect Endpoint**, un point d’entrée privé dans le VPC.

#### E.1 Deux groupes de sécurité qui se référencent

1. **Points de terminaison** → repérez `atelier-eice` (type **EC2 Instance Connect**). Son groupe de sécurité, `atelier-sg-eice`, n’a aucune règle entrante. Une seule paire « endpoint + groupe » sert à toute la classe.
2. Créez `etuNN-sg-app` (description `Serveur applicatif`), VPC `atelier-vpc`, avec la balise `atelier-ns` = `etuNN` et une règle entrante : type **SSH**, port 22, source **personnalisée** → le groupe `atelier-sg-eice`.

#### E.2 L’instance privée

1. Lancez `etuNN-app-privee` : Amazon Linux 2023, `t3.micro`, sans paire de clés, sous-réseau `etuNN-prive-a`, IP publique **Désactiver**, groupe de sécurité `etuNN-sg-app`, balise sur **Instances et Volumes**. Pas de données utilisateur.
2. Quand elle est prête, sélectionnez-la → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter à l’aide d’un point de terminaison EC2 Instance Connect** → `atelier-eice` → **Se connecter**. Un terminal s’ouvre dans le navigateur.
3. Dans ce terminal, testez les commandes du tableau (l’IP privée de `etuNN-web-public` commence par `10.0.NN.`).

| **#** | **Commande** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 6 | `curl -m 5 http://<IP privée de etuNN-web-public>` | La page TerangaShop : la route `local` relie tout le VPC | |
| 7 | `curl -m 5 https://aws.amazon.com` | Échec après 5 secondes : aucune route vers Internet | |
| 8 | `sudo dnf check-update` | Échec : le serveur ne peut pas télécharger ses mises à jour | |

> [!NOTE]
> **Pourquoi ?**
>
> L’endpoint pousse une clé SSH temporaire valable 60 secondes et relaie la connexion à l’intérieur du VPC. Le port 22 de `etuNN-app-privee` n’accepte que le trafic venant de `atelier-sg-eice` : aucune adresse IP n’est citée, et rien n’est ouvert sur Internet. L’accès est contrôlé par vos permissions IAM et journalisé dans CloudTrail.

📸 **CAPTURE** — *Le terminal de etuNN-app-privee avec le résultat des tests n° 6 et 7.*

### Partie F — La NAT Gateway (15 min)

> [!WARNING]
> **Coût : une seule pour la classe**
>
> Une NAT Gateway est facturée à l’heure (environ 0,05 $ dans la Région de Paris) et au gigaoctet traité, même si personne ne l’utilise : oubliée, elle coûte plus de 30 $ par mois. L’**enseignant** la crée devant vous et la supprimera à la fin.

1. Suivez la création par l’enseignant, puis ouvrez **Passerelles NAT** → `atelier-nat` : elle est dans le sous-réseau public `atelier-public` et possède une adresse IP publique fixe (adresse IP Elastic).
2. Quand elle est **Disponible**, créez la table `etuNN-rt-prive` (VPC `atelier-vpc`, balise `atelier-ns` = `etuNN`), ajoutez la route `0.0.0.0/0` → **Passerelle NAT** → `atelier-nat`, et associez-la à `etuNN-prive-a` et `etuNN-prive-b`.
3. Retournez dans le terminal de `etuNN-app-privee`, relancez les tests n° 7 et 8, puis `curl -s https://checkip.amazonaws.com`.

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 9 | **Passerelles NAT** → **Créer une passerelle NAT**, nom `etuNN-nat` | Refusé : les NAT sont réservées à l’enseignant | |

> [!IMPORTANT]
> **Point de contrôle**
>
> Les tests passent maintenant. `checkip` affiche l’adresse IP publique de la NAT, pas celle du serveur : vu d’Internet, tout le trafic sortant du réseau privé vient de la NAT. Internet, lui, ne peut toujours pas joindre `etuNN-app-privee`.

📸 **CAPTURE** — *La sortie de checkip et la page de atelier-nat montrant la même adresse IP.*

### Partie G — Joindre S3 sans passer par Internet (10 min)

L’endpoint de passerelle S3 du VPC, `atelier-s3`, est partagé. L’enseignant y ajoute les tables privées de la classe.

1. Prévenez l’enseignant quand `etuNN-rt-prive` existe.
2. Une fois votre table ajoutée, ouvrez `etuNN-rt-prive` → onglet **Routes** : une nouvelle route a pour destination une **liste de préfixes** `pl-…` et pour cible `vpce-…`.

> [!NOTE]
> **Pourquoi ?**
>
> Le trafic du réseau privé vers S3 suit maintenant la route la plus précise, celle de l’endpoint, au lieu de passer par la NAT. Il reste sur le réseau d’AWS et ne coûte rien, alors que le même trafic via la NAT serait facturé au gigaoctet. Lien avec l’atelier S3 : une politique de compartiment peut exiger que l’accès passe par cet endpoint (condition `aws:SourceVpce`).

📸 **CAPTURE** — *Les routes de etuNN-rt-prive, avec la route vers S3.*

### Partie H — Groupe de sécurité ou ACL réseau : l’expérience (15 min)

Vous allez placer une ACL réseau devant `etuNN-public-a` et voir, règle par règle, ce que « sans état » veut dire.

![Une ACL réseau ne se souvient pas de la requête : la réponse doit être autorisée elle aussi](../images/acl-sans-etat.png)

1. **Listes ACL réseau** → **Créer une liste ACL réseau** : nom `etuNN-nacl-public`, VPC `atelier-vpc`, balise `atelier-ns` = `etuNN`. Une ACL neuve refuse tout par défaut.
2. Onglet **Associations de sous-réseau** → **Modifier** → cochez `etuNN-public-a` → **Enregistrer**. Rechargez la page du site : test n° 10.
3. **Règles entrantes** → **Modifier** → règle 100 : **HTTP (80)**, source `0.0.0.0/0`, **Autoriser**. Rechargez : test n° 11.
4. **Règles sortantes** → **Modifier** → règle 100 : **TCP personnalisé**, ports `1024-65535`, destination `0.0.0.0/0`, **Autoriser**. Rechargez : test n° 12.
5. Ouvrez `https://checkip.amazonaws.com` sur **votre ordinateur** pour connaître votre IP. **Règles entrantes** → ajoutez la règle 90 : **tout le trafic**, source `<votre IP>/32`, **Refuser**. Rechargez : test n° 13. Puis supprimez la règle 90.

| **#** | **Règles de `etuNN-nacl-public`** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 10 | Aucune règle (refus implicite) | Le site ne répond plus | |
| 11 | Entrée HTTP autorisée | Toujours bloqué : la réponse ne peut pas sortir | |
| 12 | Entrée HTTP et sortie 1024-65535 autorisées | Le site s’affiche | |
| 13 | Règle 90 qui refuse votre IP, avant la règle 100 | Bloqué pour vous seul : la règle au plus petit numéro l’emporte | |

6. Pour finir : `etuNN-nacl-public` → **Associations de sous-réseau** → **Modifier** → **décochez** `etuNN-public-a` → **Enregistrer**. Le sous-réseau revient à l’ACL par défaut.

> [!WARNING]
> **Attention**
>
> Un groupe de sécurité ne sait pas refuser : pour bloquer une adresse sur tout un sous-réseau, c’est l’ACL réseau qu’il faut.
>
> Une erreur d’ACL bloque tout le sous-réseau, y compris une NAT qui s’y trouverait. Ne l’associez qu’à `etuNN-public-a`.

📸 **CAPTURE** — *Les règles entrantes et sortantes de etuNN-nacl-public au moment du test n° 12.*

### Partie I — Les journaux de flux (10 min, puis 10 min d’attente)

1. Ouvrez **CloudWatch** → **Journaux** → **Groupes de journaux** → **Créer un groupe de journaux** : nom `/etuNN/vpc-flux` (avec les deux barres obliques), conservation **1 jour**.
2. Revenez dans **VPC** → **Sous-réseaux** → sélectionnez `etuNN-public-a` → onglet **Journaux de flux** → **Créer un journal de flux**.
3. Nom `etuNN-flux`, filtre **Tout**, intervalle d’agrégation **1 minute**, destination **CloudWatch Logs**, groupe de journaux `/etuNN/vpc-flux`.
4. Rôle IAM : utilisez le rôle existant `Atelier-VPC-FluxLogs`. Ajoutez la balise `atelier-ns` = `etuNN` → **Créer un journal de flux**.
5. Rechargez plusieurs fois le site, lancez de nouveau `curl` depuis `etuNN-app-privee`, puis attendez une dizaine de minutes.
6. **CloudWatch** → votre groupe `/etuNN/vpc-flux` → ouvrez le flux de l’interface réseau (`eni-…`) de `etuNN-web-public`. Cherchez des lignes **ACCEPT** sur le port 80 et des lignes **REJECT** sur d’autres ports.

> [!NOTE]
> **À savoir**
>
> Dans les minutes qui suivent l’attribution d’une IP publique, des robots d’Internet tentent déjà de se connecter, souvent sur les ports 22 (SSH) et 3389 (RDP). Vous les verrez dans les lignes REJECT : c’est la preuve concrète qu’il ne faut jamais ouvrir SSH à `0.0.0.0/0`.
>
> La console CloudWatch peut afficher des erreurs sur d’autres encadrés : seuls les journaux de votre espace vous sont ouverts.

📸 **CAPTURE** — *Trois lignes de journal : une ACCEPT sur le port 80 et deux REJECT, avec leurs ports.*

## 5. Défis bonus

### Bonus 1 — Pourquoi les plages ne doivent pas se chevaucher

Essayez de créer un sous-réseau `etuNN-test` en `10.0.NN.32/27` (avec votre balise). Notez le message d’erreur et expliquez-le. Que se passerait-il de même si vous vouliez appairer deux VPC en `10.0.0.0/16` ?

### Bonus 2 — Comparer avec l’assistant « VPC et plus »

Ouvrez **Créer un VPC** → **VPC et plus** et regardez l’**aperçu sans rien créer**. Retrouvez chacun des composants que vous avez utilisés. Que propose l’assistant pour les passerelles NAT et pour les endpoints S3 ? Combien coûterait une NAT par zone, sur un mois ?

### Bonus 3 — Réflexion : relier des réseaux

Sans rien créer : comment `etuNN-app-privee` pourrait-elle joindre un serveur placé dans un **second VPC** en `10.1.0.0/16` ? Décrivez la connexion à créer, les routes à ajouter de chaque côté et la règle de groupe de sécurité nécessaire.

## 6. Nettoyage (obligatoire)

Avec votre utilisateur `etuNN-<prénomnom>`, dans cet ordre (certaines ressources en bloquent d’autres) :

|  | **Ressource** | **Où** | **Remarque** |
|----|----|----|----|
| ☐ | Instances `etuNN-web-public` et `etuNN-app-privee` | EC2 → Instances → Résilier | Attendre l’état **Résiliée** |
| ☐ | Journal de flux `etuNN-flux` | VPC → Sous-réseaux → onglet Journaux de flux → Actions → Supprimer |  |
| ☐ | Groupe de journaux `/etuNN/vpc-flux` | CloudWatch → Groupes de journaux → Actions → Supprimer |  |
| ☐ | Vos quatre sous-réseaux | VPC → Sous-réseaux → Supprimer |  |
| ☐ | `etuNN-rt-public` et `etuNN-rt-prive` | VPC → Tables de routage → Supprimer | Après les sous-réseaux. Si la suppression est refusée, demandez à l’enseignant de retirer votre table de `atelier-s3` |
| ☐ | `etuNN-nacl-public` | VPC → Listes ACL réseau → Supprimer |  |
| ☐ | `etuNN-sg-web` et `etuNN-sg-app` | VPC → Groupes de sécurité → Supprimer | Après la résiliation des instances |
| ☐ | Vérification finale | EC2 et VPC, filtre `etuNN` | Plus aucune ressource à vous |

> [!WARNING]
> **Attention**
>
> Ne touchez pas à ce qui s’appelle `atelier-…` : la passerelle, la NAT et les endpoints servent à toute la classe. L’enseignant les supprimera et passera un script de nettoyage sur tout le compte.

## 7. Questions de compréhension

Répondez dans votre compte-rendu, en quelques lignes par question.

1. Qu’est-ce qui distingue, techniquement, `etuNN-public-a` de `etuNN-prive-a` ? Appuyez-vous sur le test n° 4.
2. Combien d’adresses utilisables contient un sous-réseau `/26` dans AWS ? Et un `/24` ? Un `/28` ?
3. Pourquoi `etuNN-app-privee` pouvait-elle joindre `etuNN-web-public` (test n° 6) alors qu’elle n’atteignait pas Internet ?
4. Quelle adresse IP voit un site Internet quand `etuNN-app-privee` le contacte ? Pourquoi est-elle la même pour toute la classe ?
5. Dans la partie H, pourquoi le test n° 11 échoue-t-il alors que le port 80 est autorisé en entrée ? Que se serait-il passé avec un groupe de sécurité ?
6. Citez deux avantages de l’endpoint EC2 Instance Connect par rapport à un bastion SSH.
7. Pourquoi l’endpoint de passerelle S3 est-il préférable à la NAT pour accéder à S3 depuis le réseau privé ?
8. Les VPC A et B sont appairés, ainsi que B et C. A peut-il joindre C ? Quel service AWS permettrait de relier facilement des dizaines de VPC ?
9. Toute la classe partage `atelier-vpc`. Qu’est-ce qui empêche un autre étudiant de modifier vos ressources ? Le réseau vous isole-t-il de ses instances ? Appuyez-vous sur la route `local` et sur vos groupes de sécurité.

## Annexe — Les parties B et C avec l’AWS CLI

Lancez ces commandes dans **CloudShell**, dans la Région Paris, connecté avec `etuNN-<prénomnom>`, en remplaçant `etuNN` par votre espace. Elles créent les mêmes sous-réseaux que la console : votre bloc doit donc être libre (avant la partie B, ou après le nettoyage). Documentation : <https://docs.aws.amazon.com/vpc/>

**terminal — bash (CloudShell)**

```bash
NS=etuNN
N=$((10#${NS#etu}))        # votre numéro sans zéro : 7 pour etu07
VPC=$(aws ec2 describe-vpcs --filters Name=tag:Name,Values=atelier-vpc \
  --query 'Vpcs[0].VpcId' --output text)
IGW=$(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=$VPC \
  --query 'InternetGateways[0].InternetGatewayId' --output text)

# Partie B : les quatre sous-réseaux (nom, zone, dernier octet)
sous_reseau() {
  aws ec2 create-subnet --vpc-id $VPC --availability-zone eu-west-3$2 --cidr-block 10.0.$N.$3/26 \
    --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$NS-$1},{Key=atelier-ns,Value=$NS}]" \
    --query Subnet.SubnetId --output text
}
PUBA=$(sous_reseau public-a a 0);   PUBB=$(sous_reseau public-b b 64)
PRIA=$(sous_reseau prive-a a 128);  PRIB=$(sous_reseau prive-b b 192)

# Partie C : la table publique
RT=$(aws ec2 create-route-table --vpc-id $VPC \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$NS-rt-public},{Key=atelier-ns,Value=$NS}]" \
  --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id $RT --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW
for s in $PUBA $PUBB; do
  aws ec2 associate-route-table --route-table-id $RT --subnet-id $s
  aws ec2 modify-subnet-attribute --subnet-id $s --map-public-ip-on-launch
done

# Vérifier vos routes
aws ec2 describe-route-tables --filters Name=tag:atelier-ns,Values=$NS \
  --query 'RouteTables[].Routes[]' --output table

# Nettoyage de ces ressources
for s in $PUBA $PUBB $PRIA $PRIB; do aws ec2 delete-subnet --subnet-id $s; done
aws ec2 delete-route-table --route-table-id $RT
```

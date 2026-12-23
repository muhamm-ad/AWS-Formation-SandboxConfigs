# Atelier : lancer, sécuriser et cloner un serveur Web avec Amazon EC2

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027**

*Instance, paire de clés, groupe de sécurité, volume EBS, cycle de vie, rôle IAM, AMI et options d’achat : mettre en ligne le serveur Web d’une boutique, puis le dupliquer dans une seconde zone.*

> [!NOTE]
> Version **d’origine** de l’énoncé, écrite pour un compte AWS personnel par étudiant. Conservée pour référence : l’énoncé en vigueur est [`../enonce/enonce.md`](../enonce/enonce.md).

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 3 h environ (parties A à H), plus les défis bonus |
| **Prérequis** | Un compte AWS et l’utilisateur admin-\<prénom> créé lors de l’atelier IAM ; le cours EC2 ; un terminal (Terminal sur macOS et Linux, PowerShell sur Windows 10 ou 11, qui inclut déjà le client SSH). |
| **Coût** | Moins de 1 $ si vous supprimez tout le jour même (section 6). Le type t3.micro est éligible à l’offre gratuite, quelle que soit la date de création du compte. Restent facturés hors offre gratuite : chaque adresse IPv4 publique (0,005 $ par heure), le stockage des volumes EBS, des instantanés et des AMI tant qu’ils existent. |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Une instance « résiliée » est une instance « terminated » dans la console en anglais.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Lancer une **instance EC2** en choisissant l’AMI, le type, la paire de clés, le réseau et le stockage ;
- Écrire un **groupe de sécurité** qui ouvre le site à tous et l’administration à vous seul ;
- Vous connecter par **EC2 Instance Connect** et par un **client SSH** ;
- Ajouter, formater et monter un **volume EBS**, puis le sauvegarder avec un **instantané** ;
- Observer ce que deviennent l’IP et les données lors d’un **arrêt** et d’un **redémarrage** ;
- Donner des permissions à une instance avec un **rôle IAM**, sans aucune clé d’accès ;
- Créer une **AMI** et cloner le serveur dans une autre zone de disponibilité ;
- Comparer le prix d’une même instance selon les **options d’achat**.

## 2. Le scénario : TerangaShop

TerangaShop, la boutique en ligne dakaroise (fictive) des ateliers précédents, veut mettre en ligne la première version de son site. L’équipe demande :

- **Un serveur Web** accessible à tous en HTTP, et administrable par vous seul ;
- **Un disque de données** séparé du système, sauvegardé ;
- **Un accès en lecture à Amazon S3**, sans mot de passe ni clé stockée sur le serveur ;
- **Une copie du serveur** dans une seconde zone, prête à prendre le relais.

Pour aller vite, l’atelier utilise le **VPC par défaut** de la Région de Paris, dont les sous-réseaux sont publics (voir le cours VPC). Dans tout l’atelier, gardez les noms indiqués : ils servent dans le nettoyage.

**Architecture cible** à la fin de l’atelier :

![Le serveur web-01, ses deux volumes EBS et son rôle IAM, puis sa copie web-02 dans une autre zone.](../images/architecture-cible-original.png)

## 3. Rappels essentiels

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **Instance** | Un serveur virtuel dans une zone de disponibilité | Facturée à la seconde quand elle tourne |
| **AMI** | Le modèle de départ : système et logiciels | Propre à une Région, x86 ou Arm |
| **Type d’instance** | Processeur, mémoire et réseau, par exemple `t3.micro` | Famille, génération, attribut, taille |
| **Paire de clés** | Une clé publique sur l’instance, une clé privée chez vous | La clé privée ne se télécharge qu’une fois |
| **Groupe de sécurité** | Le pare-feu de l’instance | Tout est refusé en entrée sauf ce qui est autorisé |
| **Volume EBS** | Un disque réseau attaché à l’instance | Survit à l’arrêt ; facturé même instance arrêtée |
| **Instantané** | Une sauvegarde d’un volume EBS | Incrémentale, stockée dans S3 |
| **Rôle IAM** | Des permissions attribuées à l’instance | Identifiants temporaires, jamais de clés copiées |
| **IMDSv2** | Le service de métadonnées, avec jeton de session | À l’adresse `169.254.169.254` |

## 4. Déroulé de l’atelier

### Étape 0 — Préparation (5 min)

1. Connectez-vous avec **admin-\<prénom>** (pas avec le compte root) via l’URL de connexion de votre compte.
2. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**.
3. Ouvrez le service **EC2** et regardez le **tableau de bord** : nombre d’instances, de volumes, de paires de clés et de groupes de sécurité. Normalement, tout est à zéro, sauf le groupe de sécurité par défaut.
4. Ouvrez **Types d’instances** et filtrez sur **Éligible à l’offre gratuite** : notez les types proposés à votre compte.

> [!NOTE]
> **Pourquoi vérifier les types éligibles ?**
>
> L’ancienne version de l’atelier recommandait t2.micro. Les comptes créés depuis le 15 juillet 2025 ne l’ont plus dans l’offre gratuite : ils ont droit à t3.micro, t3.small, t4g.micro, t4g.small, c7i-flex.large et m7i-flex.large. L’atelier utilise t3.micro, éligible pour tous les comptes.

### Partie A — Lancer le serveur web-01 (25 min)

Cliquez sur **Lancer des instances** et remplissez l’assistant dans l’ordre.

#### A.1 Nom, AMI et type

1. Nom : `web-01`.
2. AMI : **Ubuntu**, puis **Ubuntu Server 24.04 LTS**, architecture **64 bits (x86)**. Repérez la mention **Éligible à l’offre gratuite**.
3. Type d’instance : **t3.micro** (2 vCPU, 1 Gio de mémoire).

#### A.2 La paire de clés

1. **Créer une paire de clés** → nom `terangashop-cle`, type **ED25519**, format **.pem** → **Créer**. Le fichier se télécharge.
2. Rangez `terangashop-cle.pem` dans un dossier dédié, par exemple `~/aws-atelier` ou `C:\Users\<vous>\aws-atelier`.

> [!WARNING]
> **Attention**
>
> - La clé privée ne peut **pas** être téléchargée une seconde fois. Perdue, elle ne permet plus de se connecter en SSH.
> - Ne la mettez jamais dans un dépôt Git, un e-mail ou une messagerie : qui a ce fichier entre sur le serveur.

#### A.3 Le réseau et le groupe de sécurité

1. **Paramètres réseau** → **Modifier**. VPC : le VPC par défaut. Sous-réseau : celui de **eu-west-3a**. **Attribuer automatiquement l’IP publique : Activer**.
2. **Créer un groupe de sécurité** → nom `sg-web-ec2`, description « Serveur Web TerangaShop ».
3. Laissez une seule règle entrante : type **SSH**, source **Mon IP**. Ne mettez **pas** de règle HTTP pour l’instant : c’est le défi de la partie C.

> [!NOTE]
> **Pourquoi « Mon IP » et pas « N’importe où » ?**
>
> L’ancienne version ouvrait SSH à `0.0.0.0/0`. Les robots d’Internet tentent en permanence des connexions sur le port 22 de toutes les adresses publiques. En limitant SSH à votre adresse (`x.x.x.x/32`), le port reste fermé pour le reste du monde. Si votre adresse change (autre Wi-Fi, partage de connexion), il faudra mettre à jour la règle.

#### A.4 Le stockage

1. Volume racine : **8 Gio**, type **gp3**.
2. **Ajouter un nouveau volume** : **2 Gio**, type **gp3**. Dans les options avancées de ce volume, vérifiez **Supprimer à la résiliation : Non** et **Chiffré : Oui** si l’option est proposée.

#### A.5 Détails avancés et lancement

1. **Détails avancés** → **Version des métadonnées** : vérifiez **V2 uniquement (jeton requis)**.
2. Dans le **Résumé** à droite, relisez la configuration, puis **Lancer l’instance**. Cliquez sur l’identifiant `i-…` pour ouvrir la page de l’instance.
3. Attendez l’état **En cours d’exécution** et les **contrôles de statut 3/3** (ou 2/2). Notez l’**adresse IPv4 publique** et le **DNS IPv4 public**.

> [!IMPORTANT]
> **Point de contrôle**
>
> L’onglet **Stockage** de l’instance montre deux volumes : la racine (`/dev/sda1`) supprimée à la résiliation, et le volume de 2 Gio qui ne l’est pas. L’onglet **Sécurité** montre `sg-web-ec2` avec sa seule règle SSH.

📸 **CAPTURE** — *La page de web-01 : état, type, zone de disponibilité et adresse IP publique.*

### Partie B — Se connecter (20 min)

#### B.1 Avec EC2 Instance Connect, dans le navigateur

1. Sur la page de `web-01` → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter**. Notez le résultat : la connexion échoue.
2. Dans `sg-web-ec2` → **Modifier les règles entrantes** → **Ajouter une règle** : type **SSH**, source : la **liste de préfixes** `com.amazonaws.eu-west-3.ec2-instance-connect` → **Enregistrer**.
3. Réessayez **Se connecter** : un terminal s’ouvre dans le navigateur, connecté en tant qu’utilisateur `ubuntu`.

> [!NOTE]
> **Pourquoi ?**
>
> EC2 Instance Connect se connecte depuis les serveurs d’AWS, pas depuis votre ordinateur. Avec la seule règle « Mon IP », le groupe de sécurité le refusait. La liste de préfixes gérée par AWS contient les adresses de ce service pour la Région : vous l’autorisez sans ouvrir le port 22 à tout Internet.

#### B.2 Avec un client SSH et votre clé

1. Ouvrez un terminal dans le dossier de la clé. Sur macOS et Linux, protégez-la : `chmod 400 terangashop-cle.pem`.
2. Sur Windows (PowerShell), retirez les droits des autres utilisateurs : `icacls terangashop-cle.pem /inheritance:r /grant:r "$($env:USERNAME):R"`.
3. Dans la console → **Se connecter** → onglet **Client SSH** : copiez la commande d’exemple, puis lancez-la. Elle ressemble à `ssh -i terangashop-cle.pem ubuntu@<DNS IPv4 public>`.
4. À la première connexion, tapez `yes` pour accepter l’empreinte du serveur.

| **Erreur fréquente** | **Cause** | **Correction** |
|----|----|----|
| `UNPROTECTED PRIVATE KEY FILE` | La clé est lisible par d’autres utilisateurs | `chmod 400` ou `icacls` ci-dessus |
| `Permission denied (publickey)` | Mauvais utilisateur ou mauvaise clé | Utilisateur `ubuntu` pour Ubuntu, `ec2-user` pour Amazon Linux |
| La commande attend puis échoue | Le groupe de sécurité ne vous autorise pas | Votre IP a changé : mettez à jour la règle « Mon IP » |

📸 **CAPTURE** — *Le terminal SSH connecté à web-01, avec le résultat de la commande hostname.*

### Partie C — Installer Apache et trouver la panne (20 min)

1. Dans votre session SSH : `sudo apt update && sudo apt install -y apache2`.
2. Vérifiez le service : `systemctl status apache2 --no-pager` (état **active (running)**), puis `curl -s localhost | head -n 5`.
3. Personnalisez la page : `echo "<h1>TerangaShop</h1><p>Servi par $(hostname)</p>" | sudo tee /var/www/html/index.html`.
4. Dans votre navigateur, ouvrez `http://<IP publique>` (bien en `http`). Notez ce qui se passe.

> [!NOTE]
> **Le défi**
>
> Apache fonctionne (`curl localhost` répond), mais le navigateur n’obtient rien. Avant de lire la suite, cherchez la cause à l’aide du cours, puis corrigez-la vous-même.

| **#** | **Vérification** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | `curl -s localhost` sur le serveur | La page s’affiche : Apache tourne |  |
| 2 | `http://<IP publique>` dans le navigateur | Échec après un long délai |  |
| 3 | Après ajout d’une règle **HTTP**, port 80, source `0.0.0.0/0` dans `sg-web-ec2` | La page TerangaShop s’affiche, sans redémarrage |  |
| 4 | `https://<IP publique>` | Échec : aucun certificat ni port 443 configuré |  |

> [!IMPORTANT]
> **Point de contrôle**
>
> La panne venait du **groupe de sécurité** : sans règle sur le port 80, il refuse les connexions entrantes. La règle prend effet immédiatement. C’est la réponse au « Défi 02 » de l’ancienne version de l’atelier.

📸 **CAPTURE** — *Les règles entrantes finales de sg-web-ec2 et la page TerangaShop dans le navigateur.*

### Partie D — Le volume de données (20 min)

#### D.1 Formater et monter le volume

1. Listez les disques : `lsblk`. Le volume de 2 Gio apparaît sans point de montage, souvent sous le nom `nvme1n1`.
2. Créez un système de fichiers : `sudo mkfs -t ext4 /dev/nvme1n1` (adaptez le nom si besoin).
3. Montez-le : `sudo mkdir /donnees && sudo mount /dev/nvme1n1 /donnees`, puis `df -h /donnees`.
4. Écrivez un fichier : `echo "Commandes du jour : 42" | sudo tee /donnees/commandes.txt`.

#### D.2 Le remonter automatiquement au démarrage

1. Relevez l’identifiant du volume : `sudo blkid /dev/nvme1n1` (valeur `UUID="…"`).
2. Ajoutez une ligne au fichier `/etc/fstab` : `echo "UUID=<votre-uuid> /donnees ext4 defaults,nofail 0 2" | sudo tee -a /etc/fstab`.
3. Testez sans redémarrer : `sudo umount /donnees && sudo mount -a && ls /donnees`.

> [!WARNING]
> **Attention**
>
> L’option `nofail` est importante : sans elle, si le volume est absent au démarrage, l’instance peut ne plus démarrer correctement. Le nom `nvme1n1` peut changer d’un démarrage à l’autre ; l’`UUID`, lui, ne change pas.

#### D.3 Sauvegarder avec un instantané

1. **EC2** → **Volumes** → sélectionnez le volume de 2 Gio → **Actions** → **Créer un instantané** → description « Données TerangaShop » → **Créer**.
2. Ouvrez **Instantanés** et attendez l’état **Terminé**.

📸 **CAPTURE** — *Le volume de 2 Gio monté (sortie de df -h /donnees) et son instantané terminé.*

### Partie E — Arrêter et redémarrer : ce qui reste, ce qui change (10 min)

![Le cycle de vie d’une instance et ce qui est facturé à chaque état.](../images/cycle-de-vie.png)

1. Notez l’IP publique actuelle de `web-01`. **État de l’instance** → **Arrêter l’instance** → confirmez. Attendez l’état **Arrêtée**.
2. Ouvrez **Volumes** : les deux volumes existent toujours, dans l’état **En cours d’utilisation**.
3. **État de l’instance** → **Démarrer l’instance**. Notez la nouvelle IP publique.
4. Reconnectez-vous (Instance Connect ou SSH avec la nouvelle adresse) et lancez `cat /donnees/commandes.txt`.

| **Élément** | **Avant l’arrêt** | **Après le redémarrage** | **Conservé ?** |
|----|----|----|----|
| Adresse IPv4 publique |  |  |  |
| Adresse IPv4 privée |  |  |  |
| Fichier `/donnees/commandes.txt` |  |  |  |
| Page Apache |  |  |  |

> [!NOTE]
> **Pourquoi ?**
>
> L’IP publique automatique est rendue à AWS à l’arrêt. Pour une adresse fixe, il faudrait une **adresse IP Elastic** (facturée elle aussi) ou, mieux, un nom de domaine devant un répartiteur de charge. Les données des volumes EBS, elles, sont conservées. Un stockage d’instance aurait été vidé.

### Partie F — Un rôle IAM pour l’instance (20 min)

#### F.1 Créer et attacher le rôle

1. **IAM** → **Rôles** → **Créer un rôle** → entité de confiance **Service AWS**, cas d’utilisation **EC2** → **Suivant**.
2. Politique : `AmazonS3ReadOnlyAccess` → nom du rôle `ec2-terangashop-s3-lecture` → **Créer le rôle**.
3. Retour dans **EC2** → `web-01` → **Actions** → **Sécurité** → **Modifier le rôle IAM** → choisissez `ec2-terangashop-s3-lecture` → **Mettre à jour le rôle IAM**.

#### F.2 Utiliser le rôle depuis le serveur

1. Installez l’AWS CLI : `sudo snap install aws-cli --classic`, puis `aws --version`.
2. Testez la lecture : `aws s3 ls`. La commande fonctionne (la liste peut être vide si vous avez supprimé vos compartiments de l’atelier S3).
3. Testez une écriture : `aws s3 mb s3://test-<initiales>-$RANDOM --region eu-west-3`. Notez le message.
4. Regardez d’où viennent les identifiants : `aws sts get-caller-identity` (l’ARN contient `assumed-role/ec2-terangashop-s3-lecture`).

#### F.3 Le service de métadonnées

```bash
# Sans jeton : refusé, car l’instance exige IMDSv2
curl -s -o /dev/null -w '%{http_code}\n' http://169.254.169.254/latest/meta-data/

# Avec jeton (IMDSv2) : la zone, puis les identifiants temporaires du rôle
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token \
  -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/iam/security-credentials/ec2-terangashop-s3-lecture
```

> [!IMPORTANT]
> **Point de contrôle**
>
> La lecture S3 fonctionne, l’écriture renvoie `AccessDenied` : le rôle applique le moindre privilège. Le service de métadonnées renvoie `401` sans jeton, puis des identifiants avec un champ `Expiration` : ils sont temporaires et AWS les renouvelle tout seul. Aucune clé d’accès n’a été copiée sur le serveur.

📸 **CAPTURE** — *Les résultats de aws s3 ls, de la tentative aws s3 mb et de aws sts get-caller-identity.*

### Partie G — Cloner le serveur avec une AMI (20 min)

1. `web-01` → **Actions** → **Image et modèles** → **Créer une image** → nom `terangashop-web`, description « Serveur Apache TerangaShop » → **Créer l’image**. L’instance redémarre pendant la création.
2. **Images** → **AMI** : attendez l’état **Disponible**. Ouvrez **Instantanés** : de nouveaux instantanés sont apparus, un par volume.
3. Sélectionnez l’AMI → **Lancer une instance à partir de l’AMI** → nom `web-02`, type **t3.micro**, paire de clés `terangashop-cle`.
4. **Paramètres réseau** → **Modifier** → sous-réseau de **eu-west-3b**, IP publique **Activer**, groupe de sécurité existant `sg-web-ec2` → **Lancer l’instance**.
5. Quand `web-02` est prête, ouvrez `http://<IP publique de web-02>`.

> [!IMPORTANT]
> **Point de contrôle**
>
> La page TerangaShop s’affiche sans aucune installation : Apache, la page et la configuration étaient dans l’AMI. La ligne `Servi par …` affiche toutefois le nom de `web-01` : le fichier a été copié tel quel. Sur `web-02`, le dossier `/donnees` existe aussi, avec son fichier.

📸 **CAPTURE** — *Les deux pages TerangaShop côte à côte, avec les deux adresses IP et les deux zones.*

### Partie H — Combien coûte ce serveur ? (15 min)

Le cours a présenté les options d’achat. Retrouvez vous-même les prix actuels, pour la Région de Paris, et complétez le tableau.

1. Prix **à la demande** : page « Tarification Amazon EC2 » ou **AWS Pricing Calculator**, Région Europe (Paris), Linux, `t3.micro` puis `m7i-flex.large`.
2. Prix **Spot** : **EC2** → **Instances Spot** → **Historique des prix**, type `t3.micro`, plateforme Linux/UNIX.
3. Prix avec un **Compute Savings Plan** sur 1 an sans paiement initial : AWS Pricing Calculator.

| **Type** | **À la demande ($/h)** | **Savings Plan 1 an ($/h)** | **Spot ($/h)** | **Coût d’un mois à la demande** |
|----|----|----|----|----|
| `t3.micro` |  |  |  |  |
| `m7i-flex.large` |  |  |  |  |

> [!NOTE]
> **À savoir**
>
> Un mois compte environ 730 heures. N’oubliez pas d’ajouter, pour un serveur réel, le stockage EBS, l’adresse IPv4 publique et le trafic sortant vers Internet.

## 5. Défis bonus

### Défi 1 — Un serveur Graviton

Lancez `web-arm` en **t4g.micro** avec l’AMI **Ubuntu Server 24.04 LTS, 64 bits (Arm)**. Connectez-vous et comparez `uname -m` sur `web-01` et sur `web-arm`. Pourquoi ne peut-on pas lancer l’AMI `terangashop-web` sur un type t4g ?

### Défi 2 — Un serveur qui s’installe tout seul

Lancez `web-03` depuis l’AMI Ubuntu d’origine, avec dans **Détails avancés** → **Données utilisateur** le script du cours (installation d’Apache et page TerangaShop). Sans vous connecter, vérifiez que la page s’affiche après quelques minutes.

### Défi 3 — Auto Scaling

Créez un **modèle de lancement** à partir de l’AMI `terangashop-web`, puis un **groupe Auto Scaling** `terangashop-asg` sur les sous-réseaux de eu-west-3a et eu-west-3b, capacité minimale 1, souhaitée 1, maximale 2. Résiliez l’instance créée par le groupe et observez l’onglet **Activité**. Que se passe-t-il, et en combien de temps ?

### Défi 4 — Une instance Spot

Lancez une `t3.micro` en cochant **Options d’achat** → **Instances Spot** dans les détails avancés. Comparez son prix horaire à celui de la partie H. Dans quels cas TerangaShop pourrait-elle utiliser des instances Spot, et dans quels cas pas ?

## 6. Nettoyage

Supprimez les ressources **dans cet ordre** : certaines en bloquent d’autres, et un groupe Auto Scaling recréerait les instances que vous résiliez.

| **✓** | **Ressource** | **Où** | **Remarque** |
|----|----|----|----|
| ☐ | Groupe Auto Scaling `terangashop-asg` et son modèle de lancement (défi 3) | EC2 → Groupes Auto Scaling, puis Modèles de lancement | Toujours en premier |
| ☐ | Instances `web-01`, `web-02` et celles des défis | EC2 → Instances → État → Résilier | Attendre l’état Résiliée |
| ☐ | Le volume de données de 2 Gio (et ses copies) | EC2 → Volumes, état **Disponible** → Supprimer | Il n’est pas supprimé avec l’instance |
| ☐ | AMI `terangashop-web` | EC2 → AMI → Actions → Désenregistrer | Avant ses instantanés |
| ☐ | Tous les instantanés | EC2 → Instantanés → Supprimer | Celui de la partie D et ceux de l’AMI |
| ☐ | Groupe de sécurité `sg-web-ec2` | EC2 → Groupes de sécurité | Après la résiliation des instances |
| ☐ | Paire de clés `terangashop-cle` | EC2 → Paires de clés | Supprimez aussi le fichier .pem |
| ☐ | Rôle `ec2-terangashop-s3-lecture` | IAM → Rôles |  |
| ☐ | Vérification finale | Tableau de bord EC2 | Zéro instance, zéro volume, aucune IP Elastic |

## 7. Questions

1. Pourquoi le site était-il inaccessible dans la partie C, alors qu’Apache fonctionnait ? Quelle règle a tout réglé ?
2. Pourquoi EC2 Instance Connect échouait-il au début de la partie B, alors que votre client SSH était autorisé ?
3. Que sont devenues l’IP publique, l’IP privée et les données lors de l’arrêt puis du démarrage (partie E) ? Expliquez.
4. Le volume de 2 Gio n’est pas supprimé à la résiliation. Quel avantage, et quel risque pour la facture ?
5. Pourquoi utiliser un rôle IAM plutôt que des clés d’accès copiées sur le serveur ? Citez deux raisons.
6. Dans le modèle de responsabilité partagée, qui devait installer les mises à jour d’Ubuntu sur web-01 ?
7. Quelle différence voyez-vous entre l’instantané de la partie D et l’AMI de la partie G ?
8. D’après votre tableau de la partie H, quelle option d’achat choisiriez-vous pour le site de TerangaShop, ouvert 24 h sur 24 toute l’année ? Et pour un calcul de statistiques chaque nuit ?

## Annexe — Les mêmes étapes avec l’AWS CLI

Pour ceux qui ont installé l’AWS CLI v2 lors de l’atelier IAM. Remplacez les identifiants (`sg-…`, `ami-…`, `i-…`) par ceux que renvoient les commandes précédentes.

**terminal — bash**

```bash
# Trouver l’AMI Ubuntu 24.04 la plus récente (paramètre public de Canonical)
aws ssm get-parameters --region eu-west-3 --names \
  /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query 'Parameters[0].Value' --output text

# Paire de clés et groupe de sécurité
aws ec2 create-key-pair --key-name terangashop-cle --key-type ed25519 \
  --query KeyMaterial --output text > terangashop-cle.pem
aws ec2 create-security-group --group-name sg-web-ec2 --description 'Serveur Web TerangaShop'
aws ec2 authorize-security-group-ingress --group-id sg-xxxx --protocol tcp --port 80 --cidr 0.0.0.0/0
aws ec2 authorize-security-group-ingress --group-id sg-xxxx --protocol tcp --port 22 --cidr <votre-ip>/32

# Lancer web-01 avec IMDSv2 exigé
aws ec2 run-instances --image-id ami-xxxx --instance-type t3.micro \
  --key-name terangashop-cle --security-group-ids sg-xxxx \
  --metadata-options HttpTokens=required \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=web-01}]'

# Lister les types éligibles à l’offre gratuite
aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true \
  --query 'InstanceTypes[].InstanceType' --output text

# Arrêter, démarrer, créer une AMI, résilier
aws ec2 stop-instances --instance-ids i-xxxx
aws ec2 start-instances --instance-ids i-xxxx
aws ec2 create-image --instance-id i-xxxx --name terangashop-web
aws ec2 terminate-instances --instance-ids i-xxxx
```

**Pour aller plus loin :** le guide de l’utilisateur Amazon EC2, docs.aws.amazon.com/ec2, en particulier les pages « Types d’instances », « Volumes Amazon EBS » et « Rôles IAM pour Amazon EC2 ».

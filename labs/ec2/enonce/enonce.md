# Atelier : lancer, sécuriser et cloner un serveur Web avec Amazon EC2

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE 2026–2027 · VERSION COMPTE PARTAGÉ**

*Instance, paire de clés, groupe de sécurité, volume EBS, cycle de vie, rôle IAM, AMI et options d’achat : mettre en ligne le serveur Web d’une boutique, puis le dupliquer dans une seconde zone.*

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | 3 h environ (parties A à H), plus les défis bonus |
| **Prérequis** | Les identifiants donnés par l’enseignant : votre utilisateur `etuNN-<prénomnom>` (prénom et nom collés, sans accent, en minuscules : `etu01-fatoundiaye`), un mot de passe temporaire et l’URL de connexion du compte de l’atelier<br>Le cours EC2<br>Un terminal : Terminal sur macOS et Linux, PowerShell sur Windows 10 ou 11 (le client SSH est inclus)<br>AWS CLI : facultatif, utilisée depuis CloudShell dans la console (annexe) |
| **Coût** | Rien à payer : tout se fait sur le compte de l’atelier. Mais instances, adresses publiques, volumes, instantanés et AMI sont facturés au compte tant qu’ils existent : le nettoyage de la section 6 est obligatoire. |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes. Une instance « résiliée » est une instance « terminated » dans la console en anglais.

> [!IMPORTANT]
> **Travailler sur le compte partagé de l’atelier**
>
> Tout le groupe travaille sur le même compte AWS : celui de l’atelier. L’enseignant vous attribue un **espace** (`etu01`, `etu02`…). Dans tout l’énoncé, remplacez `etuNN` par le vôtre.
>
> Vous ne pouvez agir que sur ce qui porte **votre balise**. À **chaque création** (paire de clés, groupe de sécurité, instance **et** volumes, instantané, AMI, rôle), ajoutez la balise `atelier-ns` = `etuNN`, écrite exactement ainsi. Sans elle, la création est refusée.
>
> Les listes de la console affichent aussi les ressources des autres étudiants : vous ne pouvez pas les modifier. Pour ne voir que les vôtres, tapez votre `etuNN` dans la barre de filtre.
>
> Travaillez dans la Région **Europe (Paris) eu-west-3**, avec des instances **t3.micro** uniquement. Le nombre de processeurs virtuels du compte est partagé entre tous : n’ayez pas plus de **deux instances en marche** à la fois.

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- Lancer une instance EC2 en choisissant l’AMI, le type, la paire de clés, le réseau et le stockage ;
- Écrire un groupe de sécurité qui ouvre le site à tous et l’administration à vous seul ;
- Vous connecter par EC2 Instance Connect et par un client SSH ;
- Ajouter, formater et monter un volume EBS, puis le sauvegarder avec un instantané ;
- Observer ce que deviennent l’IP et les données lors d’un arrêt et d’un redémarrage ;
- Donner des permissions à une instance avec un rôle IAM, sans aucune clé d’accès ;
- Créer une AMI et cloner le serveur dans une autre zone de disponibilité ;
- Comparer le prix d’une même instance selon les options d’achat.

## 2. Le scénario : TerangaShop

TerangaShop, la boutique en ligne dakaroise (fictive) des ateliers précédents, veut mettre en ligne la première version de son site. L’équipe demande :

- **Un serveur Web** accessible à tous en HTTP, et administrable par vous seul ;
- **Un disque de données** séparé du système, sauvegardé ;
- **Un accès en lecture à Amazon S3**, sans mot de passe ni clé stockée sur le serveur ;
- **Une copie du serveur** dans une seconde zone, prête à prendre le relais.

Pour aller vite, l’atelier utilise le **VPC par défaut** de la Région de Paris, dont les sous-réseaux sont publics (voir le cours VPC).

**Architecture cible** à la fin de l’atelier :

![Architecture cible : serveur web-01 avec ses deux volumes, son instantané et son rôle IAM, puis AMI et copie web-02 dans la zone eu-west-3b](../images/architecture-cible.png)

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
| **Balise** | Une étiquette clé = valeur sur une ressource | Ici, `atelier-ns` désigne son propriétaire |

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter et découvrir votre espace (5 min)

1. Ouvrez l’**URL de connexion** donnée par l’enseignant (de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`), connectez-vous avec `etuNN-<prénomnom>` et le mot de passe temporaire, puis choisissez votre nouveau mot de passe.
2. **IAM** → **Utilisateurs** → `etuNN-<prénomnom>`. Repérez la **limite des autorisations** `Atelier-Plafond`, la **balise** `atelier-ns` (sa valeur est votre espace) et, dans l’onglet **Groupes**, le groupe `Atelier-EC2-Etudiants`.
3. En haut à droite, choisissez la Région **Europe (Paris) eu-west-3**.
4. Ouvrez le service **EC2** et regardez le tableau de bord. Les compteurs portent sur tout le compte, donc aussi sur les ressources des autres. Des messages d’erreur dans certains encadrés (Auto Scaling, équilibreurs de charge) sont normaux.
5. Ouvrez **Types d’instances** et filtrez sur **Éligible à l’offre gratuite** : notez les types proposés.

> [!NOTE]
> **Pourquoi t3.micro ?**
>
> L’ancienne version de l’atelier recommandait `t2.micro`. Les comptes créés depuis le 15 juillet 2025 ne l’ont plus dans l’offre gratuite. L’atelier utilise `t3.micro`, éligible pour tous les comptes, et le compte de l’atelier refuse les types plus grands.

📸 **CAPTURE** — *La page de votre utilisateur, avec sa limite, sa balise et son groupe (masquez l’identifiant du compte).*

### Partie A — Préparer la clé et le pare-feu, puis lancer le serveur (30 min)

#### A.1 La paire de clés

1. **EC2** → menu de gauche **Réseau et sécurité** → **Paires de clés** → **Créer une paire de clés**.
2. Nom : `etuNN-cle`. Type : **ED25519**. Format : **.pem**.
3. **Balises** → **Ajouter une balise** : `atelier-ns` = `etuNN`.
4. **Créer une paire de clés**. Le fichier `etuNN-cle.pem` se télécharge : rangez-le dans un dossier dédié, par exemple `~/aws-atelier` ou `C:\Users\<vous>\aws-atelier`.

> [!WARNING]
> **Attention**
>
> La clé privée ne peut pas être téléchargée une seconde fois. Perdue, elle ne permet plus de se connecter en SSH.
>
> Ne la mettez jamais dans un dépôt Git, un e-mail ou une messagerie : qui a ce fichier entre sur le serveur.

#### A.2 Le groupe de sécurité

1. **Réseau et sécurité** → **Groupes de sécurité** → **Créer un groupe de sécurité**.
2. Nom : `etuNN-sg-web-ec2`. Description : `Serveur Web TerangaShop` (sans accent ni apostrophe). VPC : le VPC par défaut.
3. **Règles entrantes** → **Ajouter une règle** : type **SSH**, source **Mon IP**. Ne mettez pas de règle HTTP pour l’instant : c’est le défi de la partie C.
4. **Balises** → **Ajouter une balise** : `atelier-ns` = `etuNN`.
5. **Créer un groupe de sécurité**.

> [!NOTE]
> **Pourquoi « Mon IP » et pas « N’importe où » ?**
>
> Les robots d’Internet tentent en permanence des connexions sur le port 22 de toutes les adresses publiques. En limitant SSH à votre adresse (`x.x.x.x/32`), le port reste fermé pour le reste du monde. Si votre adresse change (autre Wi-Fi, partage de connexion), il faudra mettre à jour la règle.

> [!NOTE]
> **Pourquoi créer la clé et le groupe avant l’instance ?**
>
> L’assistant de lancement sait créer les deux, mais sans votre balise : la création serait refusée.

#### A.3 Lancer l’instance

**EC2** → **Instances** → **Lancer des instances**, puis remplissez l’assistant dans l’ordre.

1. **Nom et balises** : nom `etuNN-web-01`. Puis **Ajouter des balises supplémentaires** → **Ajouter une balise** : clé `atelier-ns`, valeur `etuNN`, **types de ressources : Instances et Volumes** (cochez bien les deux).
2. **AMI** : **Ubuntu**, puis **Ubuntu Server 24.04 LTS**, architecture **64 bits (x86)**.
3. **Type d’instance** : `t3.micro` (2 vCPU, 1 Gio de mémoire).
4. **Paire de clés** : `etuNN-cle`.
5. **Paramètres réseau** → **Modifier**. VPC : le VPC par défaut. Sous-réseau : celui de `eu-west-3a`. Attribuer automatiquement l’IP publique : **Activer**. Pare-feu : **Sélectionner un groupe de sécurité existant** → `etuNN-sg-web-ec2`.
6. **Configurer le stockage** : volume racine **8 Gio**, type **gp3**. **Ajouter un nouveau volume** : **2 Gio**, type **gp3**. Dans les options avancées de ce volume : **Supprimer à la résiliation : Non**, et **Chiffré : Oui** si l’option est proposée.
7. **Détails avancés** → **Version des métadonnées** : vérifiez **V2 uniquement (jeton requis)**.
8. Dans le **Résumé**, relisez la configuration (1 instance), puis **Lancer l’instance**. Cliquez sur l’identifiant `i-…`.
9. Attendez l’état **En cours d’exécution** et les contrôles de statut **3/3** (ou 2/2). Notez l’**adresse IPv4 publique** et le **DNS IPv4 public**.

> [!WARNING]
> **Si le lancement échoue**
>
> Un long message commençant par **UnauthorizedOperation** signifie qu’une règle du compte refuse. Vérifiez : la balise `atelier-ns` porte sur **Instances et Volumes** ; le type est `t3.micro` ; la paire de clés et le groupe de sécurité sont **les vôtres** (pas `launch-wizard-…`) ; la Région est Paris.
>
> Si l’instance passe aussitôt à l’état **Résiliée**, relancez sans chiffrer le volume et prévenez l’enseignant.

> [!IMPORTANT]
> **Point de contrôle**
>
> L’onglet **Stockage** de l’instance montre deux volumes : la racine (`/dev/sda1`), supprimée à la résiliation, et le volume de 2 Gio, qui ne l’est pas. L’onglet **Sécurité** montre `etuNN-sg-web-ec2` avec sa seule règle SSH.

Testez maintenant les limites de votre espace :

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | Lancer une instance `etuNN-web-test` avec les mêmes réglages, mais **sans** la balise `atelier-ns` | Refusé : **UnauthorizedOperation** | |
| 2 | Sélectionner l’instance d’un autre étudiant (s’il y en a une) → **État de l’instance** → **Arrêter l’instance** | Refusé : ce n’est pas votre espace | |
| 3 | Lancer une instance de type `t3.small`, avec vos balises | Refusé : seuls `t3.micro` et `t2.micro` sont autorisés | |

📸 **CAPTURE** — *La page de etuNN-web-01 (état, type, zone, adresse IP publique), puis le refus du test n° 2.*

### Partie B — Se connecter (20 min)

#### B.1 Avec EC2 Instance Connect, dans le navigateur

1. Sur la page de `etuNN-web-01` → **Se connecter** → onglet **EC2 Instance Connect** → **Se connecter**. Notez le résultat : la connexion échoue.
2. **Groupes de sécurité** → `etuNN-sg-web-ec2` → **Modifier les règles entrantes** → **Ajouter une règle** : type **SSH**, source : la liste de préfixes `com.amazonaws.eu-west-3.ec2-instance-connect` → **Enregistrer les règles**.
3. Réessayez **Se connecter** : un terminal s’ouvre dans le navigateur, connecté en tant qu’utilisateur `ubuntu`.

> [!NOTE]
> **Pourquoi ?**
>
> EC2 Instance Connect se connecte depuis les serveurs d’AWS, pas depuis votre ordinateur. Avec la seule règle « Mon IP », le groupe de sécurité le refusait. La **liste de préfixes** gérée par AWS contient les adresses de ce service pour la Région : vous l’autorisez sans ouvrir le port 22 à tout Internet.

#### B.2 Avec un client SSH et votre clé

1. Ouvrez un terminal dans le dossier de la clé. Sur macOS et Linux, protégez-la :

**terminal — bash**

```bash
chmod 400 etuNN-cle.pem
```

2. Sur Windows (PowerShell), retirez les droits des autres utilisateurs :

**terminal — PowerShell**

```powershell
icacls etuNN-cle.pem /inheritance:r /grant:r "$($env:USERNAME):R"
```

3. Dans la console → **Se connecter** → onglet **Client SSH** : copiez la commande d’exemple, puis lancez-la. Elle ressemble à `ssh -i "etuNN-cle.pem" ubuntu@<DNS IPv4 public>`.
4. À la première connexion, tapez `yes` pour accepter l’empreinte du serveur.

| **Erreur fréquente** | **Cause** | **Correction** |
|----|----|----|
| `UNPROTECTED PRIVATE KEY FILE` | La clé est lisible par d’autres utilisateurs | `chmod 400` ou `icacls` ci-dessus |
| `Permission denied (publickey)` | Mauvais utilisateur ou mauvaise clé | Utilisateur `ubuntu` pour Ubuntu, `ec2-user` pour Amazon Linux |
| La commande attend puis échoue | Le groupe de sécurité ne vous autorise pas | Votre IP a changé : remettez « Mon IP » sur la règle SSH |

📸 **CAPTURE** — *Le terminal SSH connecté à etuNN-web-01, avec le résultat de la commande `hostname`.*

### Partie C — Installer Apache et trouver la panne (20 min)

1. Dans votre session SSH :

**terminal — bash (sur etuNN-web-01)**

```bash
sudo apt update && sudo apt install -y apache2
systemctl status apache2 --no-pager
curl -s localhost | head -n 5
```

2. Le service doit être `active (running)`. Personnalisez la page (remplacez `etuNN`) :

**terminal — bash (sur etuNN-web-01)**

```bash
echo "<h1>TerangaShop - etuNN</h1><p>Servi par $(hostname)</p>" | sudo tee /var/www/html/index.html
```

3. Dans votre navigateur, ouvrez `http://<IP publique>` (bien en `http`). Notez ce qui se passe.

> [!IMPORTANT]
> **Le défi**
>
> Apache fonctionne (`curl localhost` répond), mais le navigateur n’obtient rien. Avant de lire la suite, cherchez la cause à l’aide du cours, puis corrigez-la vous-même.

| **#** | **Vérification** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 4 | `curl -s localhost` sur le serveur | La page s’affiche : Apache tourne | |
| 5 | `http://<IP publique>` dans le navigateur | Échec après un long délai | |
| 6 | Après ajout d’une règle HTTP, port 80, source `0.0.0.0/0` dans `etuNN-sg-web-ec2` | La page TerangaShop s’affiche, sans redémarrage | |
| 7 | `https://<IP publique>` | Échec : aucun certificat ni port 443 configuré | |

> [!IMPORTANT]
> **Point de contrôle**
>
> La panne venait du groupe de sécurité : sans règle sur le port 80, il refuse les connexions entrantes. La règle prend effet immédiatement.

📸 **CAPTURE** — *Les règles entrantes finales de etuNN-sg-web-ec2 et la page TerangaShop dans le navigateur.*

### Partie D — Le volume de données (20 min)

#### D.1 Formater et monter le volume

1. Listez les disques avec `lsblk`. Le volume de 2 Gio apparaît sans point de montage, souvent sous le nom `nvme1n1`.
2. Formatez-le, montez-le et écrivez un fichier (adaptez le nom du disque si besoin) :

**terminal — bash (sur etuNN-web-01)**

```bash
sudo mkfs -t ext4 /dev/nvme1n1
sudo mkdir /donnees
sudo mount /dev/nvme1n1 /donnees
df -h /donnees
echo "Commandes du jour : 42" | sudo tee /donnees/commandes.txt
```

#### D.2 Le remonter automatiquement au démarrage

1. Relevez l’identifiant du volume (valeur `UUID="…"`) :

**terminal — bash (sur etuNN-web-01)**

```bash
sudo blkid /dev/nvme1n1
```

2. Ajoutez une ligne au fichier `/etc/fstab`, puis testez sans redémarrer :

**terminal — bash (sur etuNN-web-01)**

```bash
echo "UUID=<votre-uuid> /donnees ext4 defaults,nofail 0 2" | sudo tee -a /etc/fstab
sudo umount /donnees && sudo mount -a && ls /donnees
```

> [!WARNING]
> **Attention**
>
> L’option `nofail` est importante : sans elle, si le volume est absent au démarrage, l’instance peut ne plus démarrer correctement. Le nom `nvme1n1` peut changer d’un démarrage à l’autre ; l’UUID, lui, ne change pas.

#### D.3 Sauvegarder avec un instantané

1. Sur la page de `etuNN-web-01` → onglet **Stockage** → cliquez sur l’identifiant du volume de **2 Gio**.
2. **Actions** → **Créer un instantané**. Description : `Donnees TerangaShop etuNN`.
3. **Balises** → **Ajouter une balise** : `atelier-ns` = `etuNN`, puis une seconde : `Name` = `etuNN-donnees`.
4. **Créer un instantané**, puis ouvrez **Instantanés** et attendez l’état **Terminé**.

📸 **CAPTURE** — *Le volume monté (sortie de `df -h /donnees`) et votre instantané terminé.*

### Partie E — Arrêter et redémarrer : ce qui reste, ce qui change (10 min)

![Le cycle de vie d’une instance et ce qui est facturé à chaque état](../images/cycle-de-vie.png)

1. Notez l’IP publique actuelle de `etuNN-web-01`. **État de l’instance** → **Arrêter l’instance** → confirmez. Attendez l’état **Arrêtée**.
2. Ouvrez **Volumes** et filtrez sur `etuNN` : vos deux volumes existent toujours, dans l’état **En cours d’utilisation**.
3. **État de l’instance** → **Démarrer l’instance**. Notez la nouvelle IP publique.
4. Reconnectez-vous (Instance Connect, ou SSH avec la nouvelle adresse) et lancez `cat /donnees/commandes.txt`.

| **Élément** | **Avant l’arrêt** | **Après le redémarrage** | **Conservé ?** |
|----|----|----|----|
| Adresse IPv4 publique | | | |
| Adresse IPv4 privée | | | |
| Fichier `/donnees/commandes.txt` | | | |
| Page Apache | | | |

> [!NOTE]
> **Pourquoi ?**
>
> L’IP publique automatique est rendue à AWS à l’arrêt. Pour une adresse fixe, il faudrait une adresse IP Elastic (facturée elle aussi) ou, mieux, un nom de domaine devant un répartiteur de charge. Les données des volumes EBS, elles, sont conservées. Un stockage d’instance aurait été vidé.

### Partie F — Un rôle IAM pour l’instance (20 min)

#### F.1 Créer et attacher le rôle

1. **IAM** → **Rôles** → **Créer un rôle** → entité de confiance **Service AWS**, cas d’utilisation **EC2** → **Suivant**.
2. Politique : cochez `AmazonS3ReadOnlyAccess`. Puis, en bas de page, dépliez **Définir une limite des autorisations** → **Utiliser une limite des autorisations** → `Atelier-Plafond` → **Suivant**.
3. Nom : `etuNN-ec2-s3-lecture`. **Ajouter des balises** : `atelier-ns` = `etuNN` (cette balise seulement) → **Créer le rôle**.
4. Retour dans **EC2** → `etuNN-web-01` → **Actions** → **Sécurité** → **Modifier le rôle IAM** → `etuNN-ec2-s3-lecture` → **Mettre à jour le rôle IAM**.

> [!NOTE]
> **Pourquoi une limite des autorisations ?**
>
> Sans elle, vous pourriez donner à un rôle plus de droits que les vôtres, puis vous en servir depuis une instance. Le compte impose donc que tout rôle créé par un étudiant porte la limite `Atelier-Plafond` et sa balise.

#### F.2 Utiliser le rôle depuis le serveur

1. Installez l’AWS CLI, puis testez une lecture, une écriture et l’identité utilisée :

**terminal — bash (sur etuNN-web-01)**

```bash
sudo snap install aws-cli --classic
aws --version
aws s3 ls
aws s3 mb s3://etuNN-test-$RANDOM --region eu-west-3
aws sts get-caller-identity
```

2. Comparez : `aws s3 ls` fonctionne (il affiche les noms des compartiments du compte), la création est refusée avec **AccessDenied**, et l’identité contient `assumed-role/etuNN-ec2-s3-lecture`.

#### F.3 Le service de métadonnées

**terminal — bash (sur etuNN-web-01)**

```bash
# Sans jeton : refusé, car l’instance exige IMDSv2
curl -s -o /dev/null -w '%{http_code}\n' http://169.254.169.254/latest/meta-data/

# Avec jeton (IMDSv2) : la zone, puis les identifiants temporaires du rôle
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token \
  -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/iam/security-credentials/etuNN-ec2-s3-lecture
```

> [!IMPORTANT]
> **Point de contrôle**
>
> La lecture S3 fonctionne, l’écriture renvoie **AccessDenied** : le rôle applique le moindre privilège. Le service de métadonnées renvoie `401` sans jeton, puis des identifiants avec un champ `Expiration` : ils sont temporaires et AWS les renouvelle tout seul. Aucune clé d’accès n’a été copiée sur le serveur.

📸 **CAPTURE** — *Les résultats de `aws s3 ls`, de la tentative `aws s3 mb` et de `aws sts get-caller-identity`.*

> [!WARNING]
> **Attention**
>
> Ne montrez jamais la sortie de la dernière commande (`security-credentials`) : ces identifiants temporaires restent utilisables tant qu’ils n’ont pas expiré.

### Partie G — Cloner le serveur avec une AMI (20 min)

1. `etuNN-web-01` → **Actions** → **Image et modèles** → **Créer une image**. Nom : `etuNN-web-ami`. Description : `Serveur Apache TerangaShop`.
2. **Balises** : laissez **Baliser l’image et les instantanés ensemble**, et ajoutez `atelier-ns` = `etuNN` → **Créer une image**. L’instance redémarre pendant la création.
3. **Images** → **AMI** (filtre **M’appartenant**) : attendez que votre AMI soit **Disponible**. Ouvrez **Instantanés** : de nouveaux instantanés sont apparus, un par volume.
4. Sélectionnez votre AMI → **Lancer une instance à partir de l’AMI**. Nom : `etuNN-web-02` ; ajoutez la balise `atelier-ns` = `etuNN` sur **Instances et Volumes** ; type `t3.micro` ; paire de clés `etuNN-cle`.
5. **Paramètres réseau** → **Modifier** : sous-réseau de `eu-west-3b`, IP publique **Activer**, groupe de sécurité existant `etuNN-sg-web-ec2` → **Lancer l’instance**.
6. Quand `etuNN-web-02` est prête, ouvrez `http://<IP publique de web-02>`.

> [!IMPORTANT]
> **Point de contrôle**
>
> La page TerangaShop s’affiche sans aucune installation : Apache, la page et la configuration étaient dans l’AMI. La ligne « Servi par … » affiche toutefois le nom de `etuNN-web-01` : le fichier a été copié tel quel. Sur `etuNN-web-02`, le dossier `/donnees` existe aussi, avec son fichier.

📸 **CAPTURE** — *Les deux pages TerangaShop côte à côte, avec les deux adresses IP et les deux zones.*

### Partie H — Combien coûte ce serveur ? (15 min)

Le cours a présenté les options d’achat. Retrouvez vous-même les prix actuels, pour la Région de Paris, et complétez le tableau.

1. **Prix à la demande** : page « Tarification Amazon EC2 » ou AWS Pricing Calculator, Région Europe (Paris), Linux, `t3.micro` puis `m7i-flex.large`.
2. **Prix Spot** : **EC2** → **Demandes Spot** → **Historique des prix**, type `t3.micro`, plateforme Linux/UNIX.
3. **Prix avec un Compute Savings Plan** sur 1 an sans paiement initial : AWS Pricing Calculator.

| **Type** | **À la demande ($/h)** | **Savings Plan 1 an ($/h)** | **Spot ($/h)** | **Coût d’un mois à la demande** |
|----|----|----|----|----|
| t3.micro | | | | |
| m7i-flex.large | | | | |

> [!NOTE]
> **À savoir**
>
> Un mois compte environ 730 heures. N’oubliez pas d’ajouter, pour un serveur réel, le stockage EBS, l’adresse IPv4 publique et le trafic sortant vers Internet.

## 5. Défis bonus

### Bonus 1 — Un serveur qui s’installe tout seul

**Arrêtez d’abord** `etuNN-web-02` (deux instances en marche au maximum). Lancez `etuNN-web-03` depuis l’AMI Ubuntu d’origine, avec vos balises, `etuNN-cle` et `etuNN-sg-web-ec2`. Dans **Détails avancés** → **Données utilisateur**, collez le script ci-dessous. Sans vous connecter, vérifiez que la page s’affiche après quelques minutes.

**user-data.sh**

```bash
#!/bin/bash
apt-get update
apt-get install -y apache2
echo "<h1>TerangaShop</h1><p>Servi par $(hostname)</p>" > /var/www/html/index.html
```

### Bonus 2 — Restaurer la sauvegarde dans une autre zone

Démarrez `etuNN-web-02` (et arrêtez `etuNN-web-03`). Depuis **Instantanés**, créez un **volume à partir de votre instantané** `etuNN-donnees`, dans la zone `eu-west-3b`, avec la balise `atelier-ns` = `etuNN`. Attachez-le à `etuNN-web-02`, puis retrouvez le fichier :

**terminal — bash (sur etuNN-web-02)**

```bash
lsblk                                   # repérez le nouveau disque de 2 Gio
sudo mkdir /restauration
sudo mount /dev/nvme2n1 /restauration   # adaptez le nom du disque
cat /restauration/commandes.txt
```

Pourquoi un instantané permet-il de changer de zone, alors qu’un volume ne le permet pas ?

### Bonus 3 — Réflexion : Graviton et Auto Scaling

Sans rien lancer (le compte n’autorise que les petits types x86) :

- Pourquoi ne pourrait-on pas lancer `etuNN-web-ami` sur un type `t4g` ? Que faudrait-il refaire pour passer le site sur Graviton, et qu’y gagnerait-on ?
- Décrivez comment un groupe Auto Scaling bâti sur votre AMI, avec les sous-réseaux de `eu-west-3a` et `eu-west-3b`, réagirait à la résiliation d’une instance. Pourquoi faudrait-il le supprimer **avant** les instances au nettoyage ?

## 6. Nettoyage (obligatoire)

Avec votre utilisateur `etuNN-<prénomnom>`, dans cet ordre (certaines ressources en bloquent d’autres) :

|  | **Ressource** | **Où** | **Remarque** |
|----|----|----|----|
| ☐ | Vos instances `etuNN-web-…` | EC2 → Instances → État de l’instance → Résilier | Attendre l’état **Résiliée** |
| ☐ | Vos volumes à l’état **Disponible** | EC2 → Volumes → Actions → Supprimer | Les volumes de données de 2 Gio ne sont pas supprimés avec les instances |
| ☐ | Votre AMI `etuNN-web-ami` | EC2 → AMI → Actions → Annuler l’enregistrement | Avant ses instantanés |
| ☐ | Vos instantanés | EC2 → Instantanés → Actions → Supprimer | Celui de la partie D et ceux de l’AMI |
| ☐ | Groupe de sécurité `etuNN-sg-web-ec2` | EC2 → Groupes de sécurité | Après la résiliation des instances |
| ☐ | Paire de clés `etuNN-cle` | EC2 → Paires de clés | Supprimez aussi le fichier `.pem` |
| ☐ | Rôle `etuNN-ec2-s3-lecture` | IAM → Rôles |  |
| ☐ | Vérification finale | EC2, filtre `etuNN` | Plus aucune instance en marche, aucun volume, instantané ou AMI à vous |

> [!WARNING]
> **Attention**
>
> Ne supprimez que **vos** ressources. Le VPC par défaut et ses sous-réseaux restent : ils servent à tout le monde. L’enseignant passera ensuite un script de nettoyage sur tout le compte.

## 7. Questions de compréhension

Répondez dans votre compte-rendu, en quelques lignes par question.

1. Pourquoi le site était-il inaccessible dans la partie C, alors qu’Apache fonctionnait ? Quelle règle a tout réglé ?
2. Pourquoi EC2 Instance Connect échouait-il au début de la partie B, alors que votre client SSH était autorisé ?
3. Que sont devenues l’IP publique, l’IP privée et les données lors de l’arrêt puis du démarrage (partie E) ? Expliquez.
4. Le volume de 2 Gio n’est pas supprimé à la résiliation. Quel avantage, et quel risque pour la facture ?
5. Pourquoi utiliser un rôle IAM plutôt que des clés d’accès copiées sur le serveur ? Citez deux raisons.
6. Dans le modèle de responsabilité partagée, qui devait installer les mises à jour d’Ubuntu sur `etuNN-web-01` ?
7. Quelle différence voyez-vous entre l’instantané de la partie D et l’AMI de la partie G ?
8. D’après votre tableau de la partie H, quelle option d’achat choisiriez-vous pour le site de TerangaShop, ouvert 24 h sur 24 toute l’année ? Et pour un calcul de statistiques chaque nuit ?
9. Au test n° 1, pourquoi le lancement sans balise est-il refusé ? À quoi le compte reconnaît-il qu’une ressource est la vôtre ?

## Annexe — Équivalents en ligne de commande

Lancez ces commandes dans **CloudShell**, dans la Région Paris, connecté avec `etuNN-<prénomnom>`, en remplaçant `etuNN` par votre espace. Elles créent une seconde série de ressources, à supprimer avec les dernières commandes. Documentation : <https://docs.aws.amazon.com/ec2/>

**terminal — bash (CloudShell)**

```bash
NS=etuNN
# AMI Ubuntu 24.04 la plus récente (paramètre public de Canonical) et VPC par défaut
AMI=$(aws ssm get-parameters \
  --names /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query 'Parameters[0].Value' --output text)
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)

# Types éligibles à l'offre gratuite
aws ec2 describe-instance-types --filters Name=free-tier-eligible,Values=true \
  --query 'InstanceTypes[].InstanceType' --output text

# Paire de clés et groupe de sécurité, balisés à la création
aws ec2 create-key-pair --key-name $NS-cle-cli --key-type ed25519 \
  --tag-specifications "ResourceType=key-pair,Tags=[{Key=atelier-ns,Value=$NS}]" \
  --query KeyMaterial --output text > $NS-cle-cli.pem
SG=$(aws ec2 create-security-group --group-name $NS-sg-cli --description "Serveur Web TerangaShop" \
  --vpc-id $VPC --tag-specifications "ResourceType=security-group,Tags=[{Key=atelier-ns,Value=$NS}]" \
  --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $SG --protocol tcp --port 80 --cidr 0.0.0.0/0

# Lancer une instance avec IMDSv2 exigé
ID=$(aws ec2 run-instances --image-id $AMI --instance-type t3.micro --key-name $NS-cle-cli \
  --security-group-ids $SG --metadata-options HttpTokens=required \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NS-web-cli},{Key=atelier-ns,Value=$NS}]" \
                       "ResourceType=volume,Tags=[{Key=atelier-ns,Value=$NS}]" \
  --query 'Instances[0].InstanceId' --output text)
aws ec2 wait instance-running --instance-ids $ID

# Arrêter, démarrer, créer une AMI
aws ec2 stop-instances --instance-ids $ID
aws ec2 wait instance-stopped --instance-ids $ID
aws ec2 start-instances --instance-ids $ID
aws ec2 wait instance-running --instance-ids $ID
IMG=$(aws ec2 create-image --instance-id $ID --name $NS-web-cli-ami \
  --tag-specifications "ResourceType=image,Tags=[{Key=atelier-ns,Value=$NS}]" \
                       "ResourceType=snapshot,Tags=[{Key=atelier-ns,Value=$NS}]" \
  --query ImageId --output text)
aws ec2 wait image-available --image-ids $IMG

# Nettoyage de cette série
aws ec2 terminate-instances --instance-ids $ID
aws ec2 wait instance-terminated --instance-ids $ID
SNAP=$(aws ec2 describe-images --image-ids $IMG \
  --query 'Images[0].BlockDeviceMappings[].Ebs.SnapshotId' --output text)
aws ec2 deregister-image --image-id $IMG
for s in $SNAP; do aws ec2 delete-snapshot --snapshot-id $s; done
aws ec2 delete-security-group --group-id $SG
aws ec2 delete-key-pair --key-name $NS-cle-cli
rm -f $NS-cle-cli.pem
```

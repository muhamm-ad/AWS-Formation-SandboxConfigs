# Atelier VPC sur un compte AWS partagé

Les étudiants travaillent sur le compte AWS sandbox de l'enseignement, comme pour l'[atelier IAM](../iam/README.md). Chacun a son **espace** (`etu01`, `etu02`…), mais tous partagent **un seul VPC** : chaque étudiant y crée ses sous-réseaux, ses tables de routage, son ACL, deux instances et ses journaux de flux.

Ce guide s'adresse à l'**enseignant**. L'énoncé distribué aux étudiants est dans [`enonce/`](enonce/enonce.md).

| | |
|---|---|
| **Services AWS** | VPC (cœur de l'atelier), EC2, EC2 Instance Connect Endpoint, CloudWatch Logs, CloudShell |
| **Durée de l'énoncé** | 3 h environ (parties A à I) + 3 défis bonus |
| **SCP** | pas de SCP propre : [`SandboxServices`](../../organization/scp/SandboxServices.json) autorise EC2 et CloudWatch Logs, et n'accepte que `t3.micro` / `t2.micro` |
| **Politique étudiante** | [`iam_policies/Atelier-VPC-Etudiant.json`](iam_policies/Atelier-VPC-Etudiant.json) : droits du groupe ; pour le plafond commun, [`iam_policies/Plafond-VPC.json`](iam_policies/Plafond-VPC.json) la remplace (version réduite) |
| **Paramètres et scripts** | [`lab.sh`](lab.sh) (ressources partagées, leur nettoyage) ; la logique est commune : [`atelier.sh`](../../atelier.sh) et [`labs/_lib/`](../_lib/preparer.sh) |
| **Énoncé** | [`enonce/enonce.md`](enonce/enonce.md) (source de vérité) ; version d'origine (compte AWS personnel) : [`archive/enonce-original.md`](archive/enonce-original.md), mise en page d'origine : [`archive/Atelier_VPC_original.odt`](archive/Atelier_VPC_original.odt) |

## Contenu du dossier

```
labs/vpc/
├── README.md                                  ce guide
├── iam_policies/Atelier-VPC-Etudiant.json     politique des étudiants (placeholders ACCOUNT_ID et PROF_USER)
├── iam_policies/Plafond-VPC.json              mêmes droits, écrits court, pour le plafond commun
├── lab.sh                                     paramètres + création et suppression du VPC partagé
├── enonce/enonce.md                           énoncé étudiant (Markdown, source de vérité)
├── images/                                    architecture et ACL sans état (PNG + SVG source) ; *-original.png : énoncé d'origine
└── archive/                                   énoncé d'origine (compte AWS personnel), pour référence
    ├── enonce-original.md                     version Markdown
    └── Atelier_VPC_original.odt               mise en page d'origine
```

## Pourquoi un seul VPC

Les quotas par défaut sont de **5 VPC**, **5 adresses IP Elastic** et **5 endpoints EC2 Instance Connect** par Région : un VPC par étudiant demanderait des augmentations de quota. Avec un VPC partagé, aucune n'est nécessaire pour le réseau, et une seule NAT Gateway est facturée.

| Ressource partagée | Créée par | Rôle |
|---|---|---|
| `atelier-vpc` (`10.0.0.0/16`), ACL par défaut `atelier-acl-defaut` | `preparer vpc` | Le réseau de la classe |
| `atelier-igw` | `preparer vpc` | Passerelle Internet |
| `atelier-public` (`10.0.200.0/24`), `atelier-rt-public` | `preparer vpc` | Accueille la NAT |
| `atelier-eice` (`10.0.201.0/24`), `atelier-sg-eice`, endpoint `atelier-eice` | `preparer vpc` | Administration des instances privées (partie E) |
| `atelier-s3` (endpoint de passerelle S3, sans table) | `preparer vpc` | Partie G |
| Rôle IAM `Atelier-VPC-FluxLogs` | `preparer vpc` | Journaux de flux, écrits seulement dans les groupes `/etuNN/…` |
| `atelier-nat` et son adresse IP Elastic | **vous**, en partie F | NAT Gateway, facturée à l'heure |

Chaque étudiant `etuNN` reçoit le bloc `10.0.NN.0/24` (numéro sans zéro devant), découpé en quatre `/26`. Un VPC accepte 200 sous-réseaux : **49 étudiants au maximum**.

## Quota de vCPU : à vérifier avant la séance

C'est le seul quota que le partage ne règle pas. Le quota « Running On-Demand Standard instances » d'un compte neuf peut n'être que de **5 vCPU**. Une `t3.micro` en prend 2 et l'énoncé en fait tourner deux à la fois :

```
besoin = nombre d'étudiants × 2 instances × 2 vCPU        (25 étudiants : 100 vCPU)
```

```bash
aws service-quotas get-service-quota --region eu-west-3 --service-code ec2 --quota-code L-1216C47A --query 'Quota.Value'
```

`preparer vpc` fait ce contrôle et avertit. S'il manque des vCPU : demandez l'augmentation dans **Service Quotas** quelques jours avant, ou faites passer la classe en plusieurs groupes.

## Comment c'est protégé

| Garde-fou | Effet |
|---|---|
| Politique `Atelier-VPC-Etudiant` attachée au groupe `Atelier-VPC-Etudiants` | Un étudiant ne modifie et ne supprime que ce qui porte **sa** balise `atelier-ns` |
| Création seulement avec la balise, et dans un VPC balisé `atelier-partage=oui` | Sous-réseaux, tables, ACL, groupes de sécurité, instances, journaux de flux |
| Ressources partagées sans balise `atelier-ns` | VPC, passerelle, NAT, endpoints, table et ACL par défaut : en lecture seule |
| Aucun droit sur les VPC, passerelles, NAT, adresses IP Elastic, endpoints ni appairages | Les ressources rares ou coûteuses restent au prof |
| Endpoint Instance Connect partagé : tunnel sur le port 22 seulement, clé poussée sur **ses** instances seulement | Un étudiant n'ouvre pas de session sur l'instance d'un autre |
| Journaux : uniquement les groupes `/etuNN/…` | Chacun ne lit que ses journaux |
| Lancement limité à `t3.micro` / `t2.micro`, Paris, 30 Gio au plus | Jamais dans le sous-réseau ou avec le groupe de sécurité d'un autre |
| Le **plafond commun** `Atelier-Plafond` posé comme **limite des autorisations** | Plafonne les étudiants et tout ce qu'ils créent |
| `Deny` explicite sur l'utilisateur du prof, `OrganizationAccountAccessRole` et `Atelier-*` | Le prof, l'atelier et le rôle des journaux sont intouchables |

**Limite connue** : IAM ne sait pas imposer le bloc d'adresses. Un étudiant qui crée un sous-réseau dans le bloc d'un autre le bloque (message « conflicts with another subnet ») : cherchez le sous-réseau fautif (sa balise dit qui), puis supprimez-le. Le réseau n'isole pas non plus les étudiants entre eux (route `local`) : ce sont les groupes de sécurité qui filtrent, et la question 9 de l'énoncé le fait travailler.

## Préparer l'atelier

```mermaid
flowchart TD
    A["Compte sandbox prêt<br/>(docs/sandbox-setup.md)"] --> B["Vérifier le quota de vCPU"]
    B --> C["CloudShell ou AWS CLI en local,<br/>Région Paris, utilisateur prof-<prénom>"]
    C --> D["atelier.sh preparer vpc etudiants.csv"]
    subgraph PREP["Ce que fait le script"]
        direction TB
        D1["1. Plafond Atelier-Plafond"] --> D2["2. Politique Atelier-VPC-Etudiant<br/>et groupe Atelier-VPC-Etudiants"]
        D2 --> D3["3. VPC partagé, endpoints, rôle des journaux,<br/>contrôle du quota de vCPU"]
        D3 --> D4["4. Étudiants : plafond + groupe ;<br/>nouveaux : utilisateur, balise, mot de passe"]
    end
    D --> D1
    D4 --> E["Test avec un faux étudiant,<br/>atelier complet avant la séance"]
    E --> F["Séance : NAT en partie F,<br/>endpoint S3 en partie G"]
    F --> G["atelier.sh nettoyer vpc --go"]
```

### Avant la séance

1. **SCP** : dans AWS Organizations, mettez à jour la `SandboxServices` attachée au compte sandbox avec [celle du dépôt](../../organization/scp/SandboxServices.json). L'action `logs:*` y a été ajoutée pour cet atelier.
2. **Prépare**, avec la **même liste** et le **même** `identifiants.csv` que pour les autres ateliers :
   ```bash
   PROF_USER=prof-<prénom> ./atelier.sh preparer vpc ~/etudiants.csv --plan   # contrôle la liste, ne crée rien
   PROF_USER=prof-<prénom> ./atelier.sh preparer vpc ~/etudiants.csv
   ```
   Le script est relançable : il ne recrée pas ce qui existe. En local : `--profil <nom>` ([`docs/execution-locale.md`](../../docs/execution-locale.md)).
3. **Teste** avec un faux étudiant et fais l'atelier en entier avant la séance.

### Pendant la séance

- **Partie F, la NAT** : créez-la devant la classe (console VPC, *Passerelles NAT*) : nom `atelier-nat`, mode **zonal**, sous-réseau `atelier-public`, type **public**, *Allouer une adresse IP Elastic*. Ou relancez la préparation avec `NAT=1` :
  ```bash
  NAT=1 PROF_USER=prof-<prénom> ./atelier.sh preparer vpc ~/etudiants.csv
  ```
- **Partie G, l'endpoint S3** : *Points de terminaison* → `atelier-s3` → *Actions* → *Gérer les tables de routage* → cochez toutes les tables `etuNN-rt-prive` de la classe → *Modifier*.

### Après la séance

```bash
./atelier.sh nettoyer vpc                 # simulation : affiche ce qui serait supprimé
./atelier.sh nettoyer vpc --go            # ressources des étudiants + NAT et son adresse ; le VPC partagé reste
./atelier.sh nettoyer vpc --go --tout     # supprime aussi le VPC partagé, son rôle et les comptes étudiants
```

**Faites-le le jour même** : la NAT est facturée à l'heure. Le VPC, la passerelle, les sous-réseaux et les deux endpoints restants sont gratuits. Le nettoyage retire **toutes** les ressources balisées `atelier-ns` ou préfixées `etuNN-`, tous ateliers confondus.

## Côté étudiant : ce que change le compte partagé

| Partie | Changement par rapport à l'énoncé d'origine |
|---|---|
| Fiche, encadré | Identifiants donnés par l'enseignant ; un seul VPC ; noms `etuNN-…`, balise `atelier-ns`, bloc `10.0.NN.0/24`. |
| A | **Observation** du VPC partagé au lieu de sa création ; un test de refus. |
| B | Quatre `/26` dans son bloc (59 adresses) au lieu de quatre `/24`. |
| C | Passerelle observée ; table `etuNN-rt-public` ; test de refus sur la table principale. |
| D | Noms `etuNN-…`, balises. |
| E | Endpoint et son groupe **partagés** : l'étudiant ne crée que `etuNN-sg-app` et son instance. |
| F | NAT créée par l'enseignant ; l'étudiant crée sa table privée ; test de refus. |
| G | L'enseignant relie les tables à `atelier-s3`, l'étudiant observe la route. |
| H | `etuNN-nacl-public` ; retour à l'ACL par défaut en décochant le sous-réseau. |
| I | Journal de flux sur **son sous-réseau** (le VPC est partagé), groupe `/etuNN/vpc-flux`, rôle `Atelier-VPC-FluxLogs`. |
| Bonus | **Retirés** : appairage de VPC (quota et droits) et Reachability Analyzer (facturé). **Remplacés** par : chevauchement de sous-réseaux, aperçu « VPC et plus », réflexion sur l'appairage. |
| Nettoyage, questions | Par ressources de l'étudiant ; ajout de la question 9 (partage du VPC). |
| Annexe | Lancée dans CloudShell, parties B et C avec les balises. |

## Points à vérifier sur un vrai compte

La politique et les scripts ont été vérifiés sur un simulateur et un faux `aws`, **pas sur AWS**. Pendant l'essai, regarde en priorité :

- la connexion à `app-privee` par l'endpoint partagé, depuis la console (partie E) ;
- la création du journal de flux avec le rôle existant, et l'arrivée des lignes (partie I) ;
- la suppression par l'étudiant d'une table reliée à `atelier-s3` (nettoyage) : en cas de refus, retirez la table de l'endpoint ;
- `nettoyer vpc --go --tout` sur le compte d'essai, jusqu'à la disparition du VPC (l'endpoint Instance Connect met quelques minutes à partir).

La console CloudWatch affiche des erreurs sur les autres encadrés : seuls les journaux sont autorisés, c'est normal.

## Modifier cet atelier

- Une action ajoutée à la politique doit aussi figurer dans `Plafond-VPC.json` (`make check` le contrôle).
- Une ressource partagée ne doit **jamais** porter la balise `atelier-ns` : les étudiants et le nettoyage la prendraient pour la leur.
- Énoncé modifié : régénérez le document distribué avec `make odt LAB=vpc`.
- Procédure complète : [`docs/ajouter-un-atelier.md`](../../docs/ajouter-un-atelier.md).

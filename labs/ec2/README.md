# Atelier EC2 sur un compte AWS partagé

Les étudiants travaillent sur le compte AWS sandbox de l'enseignement, comme pour l'[atelier IAM](../iam/README.md). Chacun a son **espace** (`etu01`, `etu02`…) : ils lancent un serveur Web, lui ajoutent un disque et un rôle IAM, puis le clonent avec une AMI.

Ce guide s'adresse à l'**enseignant**. L'énoncé distribué aux étudiants est dans [`enonce/`](enonce/enonce.md).

| | |
|---|---|
| **Services AWS** | EC2 (instances, EBS, AMI, groupes de sécurité), EC2 Instance Connect, IAM (un rôle par étudiant), CloudShell |
| **Durée de l'énoncé** | 3 h environ (parties A à H) + 3 défis bonus |
| **SCP** | pas de SCP propre : [`SandboxServices`](../../organization/scp/SandboxServices.json) autorise EC2 et n'accepte que `t3.micro` / `t2.micro` |
| **Politique étudiante** | [`iam_policies/Atelier-EC2-Etudiant.json`](iam_policies/Atelier-EC2-Etudiant.json) : droits du groupe ; pour le plafond commun, [`iam_policies/Plafond-EC2.json`](iam_policies/Plafond-EC2.json) la remplace (version réduite) |
| **Paramètres et scripts** | [`lab.sh`](lab.sh) (nom, Région, balise du VPC par défaut, contrôle du quota) ; la logique est commune : [`atelier.sh`](../../atelier.sh) et [`labs/_lib/`](../_lib/preparer.sh) |
| **Énoncé** | [`enonce/enonce.md`](enonce/enonce.md) (source de vérité) ; version d'origine (compte AWS personnel) : [`archive/enonce-original.md`](archive/enonce-original.md), mise en page d'origine : [`archive/Atelier_EC2_original.odt`](archive/Atelier_EC2_original.odt) |

## Contenu du dossier

```
labs/ec2/
├── README.md                                  ce guide
├── iam_policies/Atelier-EC2-Etudiant.json     politique des étudiants (placeholders ACCOUNT_ID et PROF_USER)
├── iam_policies/Plafond-EC2.json              mêmes droits, écrits court, pour le plafond commun
├── lab.sh                                     paramètres de l'atelier + préparation du VPC par défaut
├── enonce/enonce.md                           énoncé étudiant (Markdown, source de vérité)
├── images/                                    architecture (PNG + SVG source) et cycle de vie d'une instance ; *-original.png : énoncé d'origine
└── archive/                                   énoncé d'origine (compte AWS personnel), pour référence
    ├── enonce-original.md                     version Markdown
    └── Atelier_EC2_original.odt               mise en page d'origine
```

## Quota de vCPU : à vérifier avant la séance

C'est **le** point bloquant. Le quota « Running On-Demand Standard instances » d'un compte neuf peut n'être que de **5 vCPU**, pour toute la classe. Une `t3.micro` en prend 2 et l'énoncé en fait tourner deux à la fois :

```
besoin = nombre d'étudiants × 2 instances × 2 vCPU        (25 étudiants : 100 vCPU)
```

```bash
aws service-quotas get-service-quota --region eu-west-3 --service-code ec2 --quota-code L-1216C47A --query 'Quota.Value'
```

`preparer ec2` fait ce contrôle et avertit. S'il manque des vCPU : demandez l'augmentation dans **Service Quotas** quelques jours avant, ou faites passer la classe en plusieurs groupes. Les instances **arrêtées** ne comptent pas.

## Comment c'est protégé

| Garde-fou | Effet |
|---|---|
| Politique `Atelier-EC2-Etudiant` attachée au groupe `Atelier-EC2-Etudiants` | Un étudiant ne démarre, n'arrête, ne modifie et ne supprime que ce qui porte **sa** balise `atelier-ns` |
| Balise obligatoire à chaque création | Instance, volume, paire de clés, groupe de sécurité, instantané et AMI sans `atelier-ns=etuNN` : refusés |
| Lancement limité | `t3.micro` / `t2.micro`, Paris, volumes de 30 Gio au plus ; jamais avec l'AMI, la paire de clés, le sous-réseau ou le groupe de sécurité d'un autre |
| Groupes de sécurité seulement dans le VPC balisé `atelier-partage=oui` | Ici, le VPC par défaut (balisé par `preparer ec2`) |
| Rôles IAM avec la limite `Atelier-Plafond` et la balise, passés à EC2 seulement | Un rôle ne dépasse jamais les droits des ateliers |
| Le **plafond commun** `Atelier-Plafond` posé comme **limite des autorisations** | Plafonne les étudiants et tout ce qu'ils créent |
| `Deny` explicite sur l'utilisateur du prof, `OrganizationAccountAccessRole` et `Atelier-*` | Le prof et l'atelier sont intouchables |
| Aucun droit sur les adresses IP Elastic, NAT, VPC, répartiteurs de charge ni Auto Scaling | Les ressources coûteuses ou communes restent au prof |

## Préparer l'atelier

```mermaid
flowchart TD
    A["Compte sandbox prêt<br/>(docs/sandbox-setup.md)"] --> B["Vérifier le quota de vCPU<br/>(section précédente)"]
    B --> C["CloudShell ou AWS CLI en local,<br/>Région Paris, utilisateur prof-<prénom>"]
    C --> D["atelier.sh preparer ec2 etudiants.csv"]
    subgraph PREP["Ce que fait le script"]
        direction TB
        D1["1. Plafond Atelier-Plafond"] --> D2["2. Politique Atelier-EC2-Etudiant<br/>et groupe Atelier-EC2-Etudiants"]
        D2 --> D3["3. Balise le VPC par défaut,<br/>contrôle le quota de vCPU"]
        D3 --> D4["4. Étudiants : plafond + groupe ;<br/>nouveaux : utilisateur, balise, mot de passe"]
    end
    D --> D1
    D4 --> E["Test avec un faux étudiant,<br/>atelier complet avant la séance"]
    E --> F["Séance"]
    F --> G["atelier.sh nettoyer ec2"]
```

1. **SCP** : dans AWS Organizations, la `SandboxServices` attachée au compte sandbox doit être à jour avec [celle du dépôt](../../organization/scp/SandboxServices.json).
2. **Prépare**, avec la **même liste** et le **même** `identifiants.csv` que pour les autres ateliers :
   ```bash
   PROF_USER=prof-<prénom> ./atelier.sh preparer ec2 ~/etudiants.csv --plan   # contrôle la liste, ne crée rien
   PROF_USER=prof-<prénom> ./atelier.sh preparer ec2 ~/etudiants.csv
   ```
   En local : `--profil <nom>` ([`docs/execution-locale.md`](../../docs/execution-locale.md)). Le VPC par défaut de Paris doit exister : s'il a été supprimé, recrée-le (console VPC, *Actions*, *Créer un VPC par défaut*).
3. **Teste** avec un faux étudiant et fais l'atelier en entier avant la séance.
4. **Après la séance** :
   ```bash
   ./atelier.sh nettoyer ec2          # simulation : affiche ce qui serait supprimé
   ./atelier.sh nettoyer ec2 --go     # suppression (garde les comptes étudiants)
   ```
   Le nettoyage retire **toutes** les ressources balisées `atelier-ns` ou préfixées `etuNN-`, tous ateliers confondus : instances, AMI, instantanés, volumes, paires de clés, groupes de sécurité, rôles. Il ne touche pas au VPC par défaut. Une instance oubliée est facturée à l'heure : fais-le le jour même.

## Côté étudiant : ce que change le compte partagé

| Partie | Changement par rapport à l'énoncé d'origine |
|---|---|
| Fiche, encadré | Identifiants donnés par l'enseignant ; balise `atelier-ns` à chaque création ; deux instances en marche au maximum. |
| Étape 0 | Repérage de la limite, de la balise et du groupe ; le tableau de bord compte les ressources de toute la classe. |
| A | La paire de clés et le groupe de sécurité sont créés **avant** le lancement (l'assistant ne les balise pas). Balise sur **Instances et Volumes**. Trois tests de refus. Noms `etuNN-…`. |
| B à E | Inchangées, à part les noms. |
| F | Rôle `etuNN-ec2-s3-lecture` avec la limite `Atelier-Plafond` et la balise. |
| G, H | Noms `etuNN-…`, balises sur l'image et les instantanés. |
| Bonus | **Retirés** : Graviton (`t4g` interdit), Auto Scaling et Spot (hors politique). **Remplacés** par : serveur auto-installé, restauration d'un instantané dans une autre zone, questions de réflexion sur Graviton et Auto Scaling. |
| Nettoyage, questions | Par ressources de l'étudiant ; ajout de la question 9 (balises). |
| Annexe | Lancée dans CloudShell, avec les balises. |

## Points à vérifier sur un vrai compte

La politique a été vérifiée sur un simulateur, **pas sur AWS**. Pendant l'essai, regarde en priorité :

- l'assistant de lancement de la console (balises sur les instances et les volumes) ;
- le volume de données **chiffré** : en cas d'échec lié à KMS, l'énoncé fait relancer sans chiffrement ;
- la connexion par EC2 Instance Connect et l'ajout de la liste de préfixes ;
- la création du rôle avec sa limite depuis la console IAM.

L'onglet *Surveillance* d'une instance affiche des erreurs : CloudWatch n'est pas autorisé, c'est normal.

## Modifier cet atelier

- La politique étudiante est **presque à la limite** de 6 144 caractères : toute addition se pèse (`make check` affiche la taille).
- Une action ajoutée à la politique doit aussi figurer dans `Plafond-EC2.json` (`make check` le contrôle).
- Énoncé modifié : régénérez le document distribué avec `make odt LAB=ec2`.
- Procédure complète : [`docs/ajouter-un-atelier.md`](../../docs/ajouter-un-atelier.md).

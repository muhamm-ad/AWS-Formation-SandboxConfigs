# Architecture : OU, SCP, tag policies et évaluation des droits

Ce document explique **pourquoi** les politiques de ce dépôt sont réparties comme elles le sont.
Pour les créer concrètement, voir [`sandbox-setup.md`](sandbox-setup.md).

## 1. Vue d'ensemble

Les étudiants travaillent tous dans **un seul compte sandbox**, membre de l'organisation AWS de
l'enseignant, rangé dans l'OU `Enseignement`. Deux couches de protection se superposent :

| Couche | Outil | Ce qu'elle garantit | Où elle est définie |
|---|---|---|---|
| Organisation | SCP, tag policy | Le compte ne peut pas dépasser un périmètre fixé (Régions, services, types d'instance) | `organization/` |
| Compte | Politique IAM + limite des autorisations | Chaque étudiant reste dans son « espace » `etuNN-*` | `labs/<atelier>/iam_policies/` |

## 2. Hiérarchie et politiques attachées

```mermaid
flowchart TB
    GEST["Compte de gestion<br/>(non soumis aux SCP)"]
    subgraph ORG["Organisation AWS"]
        ROOT["<b>Root</b><br/>FullAWSAccess<br/>ManagedAccountSecurityControlPolicy<br/><i>(gérée par AWS)</i>"]
        OU["<b>OU Enseignement</b><br/>FullAWSAccess<br/>LimitRegions"]
        ACC["<b>Compte sandbox</b><br/>AllowGlobalServicesAndConsole <i>(socle)</i><br/>SandboxServices <i>(services des ateliers)</i><br/>AtelierTags"]
        ROOT --> OU --> ACC
    end
    GEST -. "crée et administre" .-> ORG
```

| Niveau | Politiques attachées | Rôle |
|---|---|---|
| **Root** | `FullAWSAccess`, `ManagedAccountSecurityControlPolicy` | `FullAWSAccess` laisse passer l'évaluation. `ManagedAccountSecurityControlPolicy` est gérée par AWS : elle bloque déjà `LeaveOrganization`, `CloseAccount` et `AcceptHandshake`, il ne faut donc pas la dupliquer. |
| **OU `Enseignement`** | `FullAWSAccess` (**à garder**), [`LimitRegions`](../organization/scp/LimitRegions.json) | Garde-fous communs à tous les comptes d'enseignement : Deny uniquement. |
| **Compte sandbox** | [`AllowGlobalServicesAndConsole`](../organization/scp/AllowGlobalServicesAndConsole.json) (socle) + [`SandboxServices`](../organization/scp/SandboxServices.json) (services de tous les ateliers) | Liste d'autorisations (Allow) : seuls les services listés existent dans le compte. **Pas** de `FullAWSAccess` attachée directement au compte. |
| **Compte sandbox** (tag policy) | [`AtelierTags`](../organization/tag-policies/AtelierTags.json) | Impose l'orthographe de la balise `atelier-ns` et de ses valeurs. |

> [!NOTE]
> **Pourquoi « liste d'autorisations par compte, garde-fous par OU » ?**
> Les garde-fous (Régions, root) valent pour tout compte d'enseignement futur : on les met sur l'OU
> en Deny. Les services propres à ce sandbox vont sur le compte, en Allow, dans **une seule SCP** qu'on
> ne complète que pour un service nouveau. Ce qui change d'un atelier à l'autre, ce sont les droits des
> étudiants : ils sont portés par la politique étudiante.
>
> **Contrepartie.** Les services de tous les ateliers restent ouverts dans le compte, même hors séance.

### Ce que fait chaque politique d'organisation

| Fichier | Instruction (`Sid`) | Effet |
|---|---|---|
| `LimitRegions` | `DenyRegionsOtherThanParisAndUsEast1` | Deny de toute action hors `eu-west-3`, `us-east-1` et `unspecified` (services globaux). `us-east-1` reste ouverte car les services globaux (IAM, Billing…) y sont rattachés. |
| | `DenyRootUser` | Deny de tout ce que fait l'utilisateur root d'un compte membre, sauf dans les sessions de tâche privilégiée (`sts:AssumeRoot`). |
| | `ProtectOrgAccessRole` | Seul `OrganizationAccountAccessRole` peut modifier ce rôle (`iam:*`) : ni le prof ni les étudiants ne peuvent le casser. |
| `AllowGlobalServicesAndConsole` | `AllowGlobalAndConsoleServices` | Allow des services globaux et de ceux que la console appelle en arrière-plan (IAM, STS, CloudShell, Access Analyzer, facturation, support…). Socle commun à tous les ateliers. |
| `SandboxServices` | `AllowWorkshopServices` | Allow des services des ateliers : EC2, EC2 Instance Connect, CloudWatch Logs (journaux de flux de l'atelier VPC), S3 et la lecture des paramètres SSM publics. |
| | `AllowOnlyMicroInstances` | Deny de `ec2:RunInstances` pour tout type autre que `t3.micro` / `t2.micro`. |
| `AtelierTags` | `atelier-ns` | Clé `atelier-ns`, valeurs `etu*` ; application sur instance, volume, compartiment, politique IAM, profil d'instance ; rapport des instances et compartiments sans balise. |

## 3. Comment les SCP sont évaluées

Une SCP **n'accorde jamais** de droits : elle fixe le **plafond** de ce que les identités du compte
peuvent recevoir. Les règles à retenir :

1. **Au même niveau**, les `Allow` de plusieurs SCP **s'additionnent** (c'est ce qui permet « socle + services »).
2. **Entre niveaux** (Root, OU, compte), les `Allow` **se croisent** : une action doit être autorisée à *chaque* niveau. C'est pourquoi `FullAWSAccess` doit rester sur la Root et sur l'OU, sinon plus rien ne passe.
3. Un **`Deny`** gagne toujours, où qu'il soit.
4. **Quota : 5 SCP par cible** (Root, OU ou compte), `FullAWSAccess` comprise. Au niveau du compte, le socle et `SandboxServices` n'en occupent que 2.
5. Les SCP ne s'appliquent **pas** au compte de gestion, et ne s'appliquent pas aux rôles liés aux services.

```mermaid
flowchart LR
    R["Requête d'un étudiant<br/>ex. ec2:RunInstances"] --> D{"Un Deny explicite<br/>s'applique ?<br/>(SCP, limite, politique)"}
    D -- oui --> X1["❌ Refusé"]
    D -- non --> S{"Allow dans les SCP<br/>à chaque niveau ?<br/>Root ∩ OU ∩ compte"}
    S -- non --> X2["❌ Refus implicite"]
    S -- oui --> B{"La limite des autorisations<br/>Atelier-Plafond l'autorise ?"}
    B -- non --> X3["❌ Refus implicite"]
    B -- oui --> I{"Une politique d'identité<br/>(groupe) l'autorise ?"}
    I -- non --> X4["❌ Refus implicite"]
    I -- oui --> OK["✅ Autorisé"]
```

Les droits effectifs d'un étudiant sont donc l'**intersection** de trois ensembles : ce que les SCP
laissent passer, ce que la limite des autorisations plafonne, ce que ses groupes lui donnent.

**Convention du dépôt : conditions sur les ARN.** Dans les conditions portant sur un ARN
(`aws:PrincipalArn`…), on utilise les opérateurs `ArnLike` / `ArnNotLike`, pas `StringLike`.

## 4. Isolation des étudiants

Chaque étudiant a un utilisateur IAM `etuNN-<prénomnom>` et ne peut agir que dans son **espace** :

```mermaid
flowchart TB
    subgraph U["Utilisateur etu07-fatoundiaye"]
        T["Balise atelier-ns = etu07"]
        L["Limite des autorisations = Atelier-Plafond"]
    end
    G["Groupe Atelier-IAM-Etudiants<br/>politique Atelier-IAM-Etudiant"] --> U
    U -- "crée seulement des ressources etu07-*" --> RES["etu07-awa (utilisateur)<br/>etu07-Developpeurs (groupe)<br/>etu07-terangashop-xx (bucket)<br/>etu07-ec2-lecture-s3 (rôle)"]
    U -. "ne peut pas créer sans<br/>limite ET balise atelier-ns=etu07" .-> X["Utilisateur ou rôle libre<br/>(escalade de privilèges)"]
    PROF["Utilisateur prof-&lt;prénom&gt;<br/>OrganizationAccountAccessRole<br/>Atelier-* (politique, groupe)"]
    U -. "Deny explicite" .-> PROF
```

- **Espace** = la balise `atelier-ns=etuNN` portée par l'utilisateur ; les ressources se nomment `etuNN-*`. Les politiques s'écrivent avec `${aws:PrincipalTag/atelier-ns}-*`, donc la même politique sert à tous les étudiants.
- **Le plafond commun `Atelier-Plafond` sert de limite des autorisations** (*permissions boundary*) sur chaque étudiant et sur tout ce qu'il crée. Même s'il s'attache `AdministratorAccess`, un utilisateur créé par un étudiant ne dépasse jamais ce plafond (détail ci-dessous).
- **Création d'utilisateur ou de rôle** autorisée seulement avec la limite `Atelier-Plafond` **et** la balise `atelier-ns` égale à celle de l'étudiant : on ne peut pas fabriquer d'identité « libre ».
- **`Deny` explicite** sur l'utilisateur du prof (`PROF_USER`), sur `OrganizationAccountAccessRole` et sur `Atelier-*` ; un étudiant ne peut pas supprimer son propre utilisateur.
- **EC2** : Paris uniquement, instances micro uniquement, disque ≤ 30 Go, balise obligatoire, groupe de sécurité partagé `atelier-ssh` créé par le prof.
- **Pas de clés d'accès** pour les étudiants : la CLI se fait dans CloudShell, avec leur identité.

### Plusieurs ateliers en même temps (le plafond commun)

`SandboxServices` ouvre tous les ateliers à la fois, mais **une limite des autorisations est unique par identité** : si la
limite d'un étudiant était la politique du dernier atelier préparé, les droits des autres ateliers seraient bloqués. La limite
est donc un **plafond commun**, `Atelier-Plafond`, qui contient les droits de **tous** les ateliers :

```mermaid
flowchart LR
    P1["Atelier-IAM-Etudiant<br/>(politique du groupe IAM)"] --> M{{"labs/_lib/plafond.sh<br/>fusion des Allow"}}
    P2["Atelier-S3-Etudiant<br/>(politique du groupe S3)"] --> M
    P3["Plafond-EC2, Plafond-VPC<br/>(versions courtes)"] --> M
    M --> PL["Atelier-Plafond<br/>limite de chaque étudiant<br/>et de ce qu'il crée"]
    G1["Groupe Atelier-IAM-Etudiants"] --> U["Étudiant etuNN"]
    G2["Groupe Atelier-S3-Etudiants"] --> U
    PL -. "borne" .-> U
```

- **Chaque atelier garde son groupe et sa politique** (`Atelier-<Nom>-Etudiants` / `Atelier-<Nom>-Etudiant`). Un étudiant peut
  être dans plusieurs groupes : ses droits sont la **réunion** des politiques de ses groupes, **bornée** par le plafond. Les
  ateliers se cumulent ; un étudiant qui n'est pas dans le groupe d'un atelier n'a pas ses droits, même si le plafond les contient.
- **Le plafond est construit par `./atelier.sh preparer`** (à chaque lancement, nouvelle version) en fusionnant les politiques
  de tous les ateliers de `labs/` : seules les instructions `Allow` y entrent, celles qui ont les mêmes `Effect`, `Resource` et
  `Condition` sont réunies (union des actions). Pour tenir dans la limite, la fusion est ensuite **compactée** sans changer les
  droits : ressources réunies quand actions et condition sont les mêmes, instructions et actions déjà couvertes retirées, `Sid`
  supprimés, ID du compte et partition remplacés par `*` dans les ARN de `Resource`. Le gabarit `_template` n'y entre pas.
- **Les `Deny` restent dans la politique de chaque atelier** (groupe) : placé dans le plafond, un `Deny` vaudrait pour tous les
  ateliers. Les `Allow` du plafond ne visent que l'espace `etuNN-*` (hors lectures), donc un utilisateur créé par un étudiant
  n'a pas besoin de ces `Deny` pour rester dans son espace.
- **Les ateliers créent avec le même plafond** : la condition « limite + balise » de chaque politique d'atelier exige
  `Atelier-Plafond`, jamais la politique de l'atelier.
- **Taille** : le plafond est une politique gérée, donc **< 6 144 caractères sans espaces**, comme chaque politique. `make check` le
  calcule ; `preparer` refuse de publier un plafond trop grand, avant de créer quoi que ce soit. Quand la fusion déborde, on écrit
  pour l'atelier le plus gros une version réduite, `iam_policies/Plafond-<Nom>.json`, qui remplace sa politique entière dans la
  fusion (voir [`ajouter-un-atelier.md`](ajouter-un-atelier.md#le-plafond-commun-limite-des-étudiants)).
- **Contrepartie** : un utilisateur ou un rôle créé par un étudiant a pour limite le plafond, donc **les droits de tous les ateliers**,
  y compris ceux d'un atelier auquel l'étudiant n'a pas accès, mais toujours dans l'espace `etuNN-*` de cet étudiant.
- **Pourquoi pas sans limite sur l'étudiant** : AWS ne permet pas de borner `iam:AddUserToGroup` par une condition (pas de
  balise sur les groupes). Sans limite, un étudiant créerait un groupe `etuNN-x`, y attacherait `AdministratorAccess` et s'y ajouterait.
- **Migration** : relancer `./atelier.sh preparer <atelier> liste.csv` pose le plafond sur les étudiants existants, sans changer
  leur mot de passe. Les utilisateurs et rôles déjà créés par les étudiants gardent leur ancienne limite et continuent de
  fonctionner jusqu'au nettoyage.
- **Quotas IAM** : environ 10 groupes et 10 politiques gérées par utilisateur, donc une dizaine d'ateliers par étudiant au plus.

## 5. Tag policy

La tag policy **ne contrôle pas les accès** : elle uniformise les balises. Elle vérifie que la clé s'écrit
exactement `atelier-ns`, que les valeurs commencent par `etu`, refuse un étiquetage non conforme sur
les types listés dans `enforced_for` et signale (rapport de conformité) les instances et compartiments
sans balise. Elle est **partagée par tous les ateliers** : un nouvel atelier qui crée de nouveaux types de
ressources (par ex. `rds:db`) ajoute ces types à ce fichier, au lieu d'en créer un second pour la même clé.

## 6. RCP (politiques de contrôle des ressources)

Les RCP limitent les permissions **sur les ressources** du compte (par exemple, empêcher tout accès
externe à un compartiment S3), là où les SCP limitent les **identités**. Elles ne sont **pas utilisées**
dans ce dépôt pour l'instant ; l'organisation garde `RCPFullAWSAccess`, si le type de politique est activé.
À envisager si un atelier doit garantir qu'aucune ressource n'est partageable hors de l'organisation.

## 7. Compte sandbox : accès root et réglages globaux

- **Pas d'identifiants root** dans le compte sandbox (gestion centralisée de l'accès root). On y entre par
  `OrganizationAccountAccessRole` depuis le compte de gestion, puis on utilise l'utilisateur IAM `prof-<prénom>`.
- Les actions normalement réservées au root passent par *IAM → Gestion de l'accès root → tâche privilégiée*
  (`LimitRegions` les laisse passer, testé le 10 décembre 2026).
- Les **réglages globaux** (politique de mots de passe, analyseur d'accès, blocage de l'accès public S3 du compte)
  sont faits par le prof uniquement ; les étudiants ne peuvent pas les modifier.

## 8. Contraintes de taille

| Type | Limite | Contrôlé par `make check` |
|---|---|---|
| SCP | 5 120 caractères (JSON minifié) | oui |
| Tag policy | 10 000 caractères | oui |
| Politique IAM gérée (dont le plafond commun, fusion de tous les ateliers) | 6 144 caractères sans les espaces | oui, après remplacement des placeholders |

La politique `Atelier-EC2-Etudiant` fait environ 6,0 ko sur 6 144, `Atelier-IAM-Etudiant` 5,5 ko, et le plafond fusionné (IAM, S3,
EC2, VPC) environ 5,8 ko : **très peu de marge** pour y ajouter des instructions ou un cinquième atelier (`make check` affiche les
tailles).

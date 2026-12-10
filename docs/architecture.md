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
| `SandboxServices` | `AllowWorkshopServices` | Allow des services des ateliers : EC2, EC2 Instance Connect, S3 et la lecture des paramètres SSM publics. |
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
    S -- oui --> B{"La limite des autorisations<br/>Atelier-Etudiant l'autorise ?"}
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
        L["Limite des autorisations = Atelier-Etudiant"]
    end
    G["Groupe Atelier-Etudiants<br/>politique Atelier-Etudiant"] --> U
    U -- "crée seulement des ressources etu07-*" --> RES["etu07-awa (utilisateur)<br/>etu07-Developpeurs (groupe)<br/>etu07-terangashop-xx (bucket)<br/>etu07-ec2-lecture-s3 (rôle)"]
    U -. "ne peut pas créer sans<br/>limite ET balise atelier-ns=etu07" .-> X["Utilisateur ou rôle libre<br/>(escalade de privilèges)"]
    PROF["Utilisateur prof-&lt;prénom&gt;<br/>OrganizationAccountAccessRole<br/>Atelier-* (politique, groupe)"]
    U -. "Deny explicite" .-> PROF
```

- **Espace** = la balise `atelier-ns=etuNN` portée par l'utilisateur ; les ressources se nomment `etuNN-*`. Les politiques s'écrivent avec `${aws:PrincipalTag/atelier-ns}-*`, donc la même politique sert à tous les étudiants.
- **La politique étudiante sert aussi de limite des autorisations** (*permissions boundary*) sur chaque étudiant et sur tout ce qu'il crée. Même s'il s'attache `AdministratorAccess`, un utilisateur créé par un étudiant ne dépasse jamais cette limite.
- **Création d'utilisateur ou de rôle** autorisée seulement avec la limite `Atelier-Etudiant` **et** la balise `atelier-ns` égale à celle de l'étudiant : on ne peut pas fabriquer d'identité « libre ».
- **`Deny` explicite** sur l'utilisateur du prof (`PROF_USER`), sur `OrganizationAccountAccessRole` et sur `Atelier-*` ; un étudiant ne peut pas supprimer son propre utilisateur.
- **EC2** : Paris uniquement, instances micro uniquement, disque ≤ 30 Go, balise obligatoire, groupe de sécurité partagé `atelier-ssh` créé par le prof.
- **Pas de clés d'accès** pour les étudiants : la CLI se fait dans CloudShell, avec leur identité.

### Un atelier à la fois pour les étudiants

`SandboxServices` ouvre tous les ateliers à la fois, mais **une limite des autorisations est unique par
identité**. Chaque nouvel atelier a sa propre politique étudiante (`Atelier-<Nom>-Etudiant`, voir
[`ajouter-un-atelier.md`](ajouter-un-atelier.md)) : quand on change d'atelier, le script `preparer`
du gabarit repose la nouvelle limite sur les étudiants déjà créés. L'atelier IAM, lui, garde le nom
historique `Atelier-Etudiant` et son script ignore les comptes existants.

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
| Politique IAM gérée (dont la limite des autorisations) | 6 144 caractères sans les espaces | oui, après remplacement des placeholders |

La politique `Atelier-Etudiant` fait environ 5,5 ko sur 6 144 : **peu de marge** pour y ajouter des instructions.

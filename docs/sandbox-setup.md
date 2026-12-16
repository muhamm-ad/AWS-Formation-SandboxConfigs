# Créer le compte sandbox

À faire **une seule fois**, depuis le compte de gestion de l'organisation. Ensuite, chaque atelier se
prépare avec sa propre procédure (voir `labs/<atelier>/README.md`).

Le contexte et les raisons de ces choix sont dans [`architecture.md`](architecture.md).
Dans tout le dépôt : `<ID-sandbox>` = identifiant du compte sandbox, `<ID-du-compte>` = identifiant d'un compte
quelconque. **N'écris jamais d'identifiant de compte réel ni d'e-mail dans le dépôt.**

## Vue d'ensemble

| # | Étape | Où |
|---|---|---|
| 1 | Créer le compte et l'OU `Enseignement` | Organizations (compte de gestion) |
| 2 | Attacher les SCP et la tag policy | Organizations |
| 3 | Supprimer les identifiants root du compte membre | IAM, *Gestion de l'accès root* |
| 4 | Créer un budget avec alerte | Billing (compte de gestion) |
| 5 | Entrer dans le sandbox et créer l'utilisateur `prof-<prénom>` | Console, *Changer de rôle* |
| 6 | Bloquer l'accès public S3 au niveau du compte | Sandbox, S3 |
| 7 | Préparer un atelier | Sandbox, CloudShell ou AWS CLI en local ([`execution-locale.md`](execution-locale.md)) : voir `labs/<atelier>/README.md` |

## 1. Créer le compte et l'OU

Dans le compte principal → **AWS Organizations** → *Ajouter un compte AWS* → *Créer* :

- e-mail dédié (par exemple `toi+atelier@exemple.org`, un alias de ta boîte suffit) ;
- nom de compte : `atelier-iam` ou `sandbox-enseignement` ;
- AWS crée automatiquement le rôle `OrganizationAccountAccessRole` dans le compte.

Crée ensuite l'OU **`Enseignement`** et déplace le compte dedans.

## 2. SCP et tag policy

Les fichiers à créer dans Organizations → *Politiques* :

| Fichier | Type | Cible |
|---|---|---|
| [`organization/scp/LimitRegions.json`](../organization/scp/LimitRegions.json) | SCP | **OU `Enseignement`** |
| [`organization/scp/AllowGlobalServicesAndConsole.json`](../organization/scp/AllowGlobalServicesAndConsole.json) | SCP | **Compte sandbox** |
| [`organization/scp/SandboxServices.json`](../organization/scp/SandboxServices.json) | SCP | **Compte sandbox** |
| [`organization/tag-policies/AtelierTags.json`](../organization/tag-policies/AtelierTags.json) | Politique de balises | **Compte sandbox** |

Procédure, **dans cet ordre** :

1. Sur la **Root** : garde `FullAWSAccess` (et `ManagedAccountSecurityControlPolicy`, gérée par AWS : elle bloque déjà la sortie de l'organisation).
2. Sur l'**OU `Enseignement`** : garde `FullAWSAccess` et attache `LimitRegions`.
3. Sur le **compte sandbox** : attache `AllowGlobalServicesAndConsole` **et** `SandboxServices`.
4. **Seulement ensuite**, détache `FullAWSAccess` du compte sandbox.
5. Tag policy : Organizations → *Politiques* → *Politiques de balises* → active le type de politique, crée `AtelierTags` à partir du fichier, attache-la au compte sandbox.

> [!WARNING]
> Détache `FullAWSAccess` du compte **après** avoir attaché le socle et `SandboxServices`. Dans l'ordre
> inverse, le compte n'a plus aucune autorisation pendant un moment, y compris pour `OrganizationAccountAccessRole`.

Rien à attacher ni à détacher d'un atelier à l'autre. Pour un atelier qui utilise un **service nouveau**, ajoute-le à
`SandboxServices.json` et mets à jour la politique dans Organizations.

> [!NOTE]
> **Sandbox installé avec l'ancienne SCP de l'atelier IAM ?** Crée et attache `SandboxServices` **d'abord**, puis
> détache l'ancienne : dans cet ordre, les droits ne sont jamais coupés.

<details>
<summary>Équivalent en ligne de commande (compte de gestion) — non testé</summary>

```bash
# Remplace les identifiants par les tiens ; p-FullAWSAccess est l'identifiant de la SCP gérée par AWS.
aws organizations create-policy --type SERVICE_CONTROL_POLICY --name LimitRegions \
  --description "Regions, root, role d'acces protege" \
  --content file://organization/scp/LimitRegions.json
aws organizations attach-policy --policy-id <p-id-LimitRegions> --target-id <ou-id-Enseignement>

aws organizations create-policy --type SERVICE_CONTROL_POLICY --name AllowGlobalServicesAndConsole \
  --description "Socle : services globaux et console" \
  --content file://organization/scp/AllowGlobalServicesAndConsole.json
aws organizations attach-policy --policy-id <p-id-Socle> --target-id <ID-sandbox>

aws organizations create-policy --type SERVICE_CONTROL_POLICY --name SandboxServices \
  --description "Services des ateliers et garde-fous de cout" \
  --content file://organization/scp/SandboxServices.json
aws organizations attach-policy --policy-id <p-id-Services> --target-id <ID-sandbox>

# Après avoir attaché le socle et SandboxServices :
aws organizations detach-policy --policy-id p-FullAWSAccess --target-id <ID-sandbox>

# Tag policy (le type doit être activé sur la Root : enable-policy-type --policy-type TAG_POLICY)
aws organizations create-policy --type TAG_POLICY --name AtelierTags \
  --description "Balise atelier-ns" \
  --content file://organization/tag-policies/AtelierTags.json
aws organizations attach-policy --policy-id <p-id-AtelierTags> --target-id <ID-sandbox>
```

</details>

## 3. Root du sandbox

Dans le compte de gestion → IAM → **Gestion de l'accès root** : active-la et **supprime les identifiants
root du compte membre**. Le sandbox n'a alors plus de mot de passe root ; on n'y entre jamais en root.

Pour une action normalement réservée au root, utilise *IAM → Gestion de l'accès root → tâche privilégiée*
depuis le compte de gestion.

> [!NOTE]
> `LimitRegions` refuse les actions du root (`DenyRootUser`), mais laisse passer les sessions de tâche
> privilégiée grâce à la condition `aws:AssumedRoot` (testé le 10 décembre 2026 avec AWS CLI en local).

## 4. Budget

Dans le compte principal : Billing → **Budgets**, filtré sur le compte sandbox (par exemple 10 $ avec une
alerte par e-mail). La facture du sandbox arrive sur le compte principal.

## 5. Entrer dans le sandbox et créer l'utilisateur du prof

1. Menu du compte → **Changer de rôle** : ID `<ID-sandbox>`, rôle `OrganizationAccountAccessRole`.
2. Dans le sandbox, crée l'utilisateur **`prof-<prénom>`** avec `AdministratorAccess` et la MFA. C'est lui qui
   montrera la console aux étudiants, avec la même URL de connexion qu'eux
   (`https://<ID-sandbox>.signin.aws.amazon.com/console`), et dont le nom sert de valeur à `PROF_USER`
   dans les scripts.

## 6. S3 : blocage de l'accès public

Dans le sandbox : S3 → *Paramètres de blocage de l'accès public pour ce compte* → **tout bloquer**.
C'est un réglage global : les étudiants ne peuvent pas le modifier.

> [!NOTE]
> L'atelier S3 (partie F, site Web public) demande d'assouplir **deux** de ces quatre blocages pendant la séance, puis de tout re-bloquer : voir [`labs/s3/README.md`](../labs/s3/README.md#réglage-du-compte-pour-la-partie-f). Par défaut, garde tout bloqué.

## 7. Et ensuite

Prépare un atelier : [`labs/iam/README.md`](../labs/iam/README.md) pour l'atelier IAM, ou
[`ajouter-un-atelier.md`](ajouter-un-atelier.md) pour en créer un nouveau.

## Vérification rapide du sandbox

- `OrganizationAccountAccessRole` fonctionne et `prof-<prénom>` se connecte avec la MFA.
- Dans le sandbox, une action hors des Régions autorisées (par exemple lancer une instance à Francfort) est refusée.
- Un service absent des SCP (par exemple Lambda) est refusé : c'est la liste d'autorisations qui travaille.
- `FullAWSAccess` n'apparaît plus dans les SCP *directement* attachées au compte.

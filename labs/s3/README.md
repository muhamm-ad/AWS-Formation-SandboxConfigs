# Atelier S3 sur un compte AWS partagé

Les étudiants travaillent sur le compte AWS sandbox de l'enseignement, comme pour l'[atelier IAM](../iam/README.md). Chacun a son **espace** (`etu01`, `etu02`…) et ne peut créer, modifier ou supprimer que ce qui commence par ce préfixe : ici, des compartiments S3 `etuNN-*`.

Ce guide s'adresse à l'**enseignant**. L'énoncé distribué aux étudiants est dans [`enonce/`](enonce/enonce.md).

| | |
|---|---|
| **Services AWS** | S3 (cœur de l'atelier), CloudShell, Access Analyzer (lecture) |
| **Durée de l'énoncé** | 2 h 30 environ (parties A à G) + 2 défis bonus |
| **SCP** | pas de SCP propre : [`SandboxServices`](../../organization/scp/SandboxServices.json) autorise déjà `s3:`* |
| **Politique étudiante** | [`iam_policies/Atelier-S3-Etudiant.json`](iam_policies/Atelier-S3-Etudiant.json) : droits du groupe ; elle entre aussi dans le plafond commun `Atelier-Plafond` (limite des autorisations) |
| **Paramètres et scripts** | [`lab.sh`](lab.sh) (nom, Région, contrôle du blocage public) ; la logique est commune : [`atelier.sh`](../../atelier.sh) et [`labs/_lib/`](../_lib/preparer.sh) |
| **Énoncé** | [`enonce/enonce.md`](enonce/enonce.md) (source de vérité) ; version d'origine (compte AWS personnel) : [`archive/enonce-original.md`](archive/enonce-original.md), mise en page d'origine : [`archive/Atelier_S3_original.odt`](archive/Atelier_S3_original.odt) |

## Contenu du dossier

```
labs/s3/
├── README.md                               ce guide
├── iam_policies/Atelier-S3-Etudiant.json   politique des étudiants (placeholders ACCOUNT_ID et PROF_USER)
├── lab.sh                                  paramètres de l'atelier (nom, Région) + contrôle du blocage public du compte
├── enonce/enonce.md                        énoncé étudiant (Markdown, source de vérité)
├── images/                                 schéma d'architecture (PNG + SVG source) et schéma du versioning ; *-original.png : énoncé d'origine
└── archive/                                énoncé d'origine (compte AWS personnel), pour référence
    ├── enonce-original.md                  version Markdown
    └── Atelier_S3_original.odt             mise en page d'origine
```

L'atelier fonctionne **seul** ou **après l'atelier IAM** : les étudiants gardent leur espace, leur utilisateur et leur mot de passe.
Les droits des deux ateliers s'additionnent (un groupe par atelier, un plafond commun : voir [`docs/architecture.md`](../../docs/architecture.md#plusieurs-ateliers-en-même-temps-le-plafond-commun)).

## Comment c'est protégé

| Garde-fou | Effet |
|---|---|
| Politique `Atelier-S3-Etudiant` attachée au groupe `Atelier-S3-Etudiants` | S3 uniquement sur les compartiments `etuNN-*` (et leurs objets) ; lecture seule ailleurs (liste des compartiments, réglages du compte) |
| Le **plafond commun** `Atelier-Plafond` posé comme **limite des autorisations** sur chaque étudiant | Même si un étudiant s'ajoute `AdministratorAccess`, il ne peut jamais dépasser les droits des ateliers |
| Aucun droit de créer un utilisateur ou un rôle dans cet atelier | La console S3 n'a pas besoin de rôle : la réplication et CloudFront, qui en créent hors de l'espace `etuNN-`, ne sont pas proposés |
| `Deny` explicite sur ton utilisateur, `OrganizationAccountAccessRole` et `Atelier-*` (politique et groupe) | Personne ne peut te modifier, ni modifier la politique ou le groupe de l'atelier |
| `LimitRegions` : Paris et `us-east-1` seulement | Pas de compartiment ailleurs ; l'énoncé travaille à Paris |
| Pas d'écriture sur les réglages du compte (blocage public, analyseur) | Ces réglages restent les tiens |

## Réglage du compte pour la partie F

La partie F publie un site Web statique : le compartiment de l'étudiant doit pouvoir porter une **politique de compartiment publique**. `docs/sandbox-setup.md` (§ 6) demande de tout bloquer au niveau du compte, ce qui l'empêche. Pendant l'atelier S3, assouplis **deux** réglages sur quatre. Les ACL restent bloquées, donc seule une politique écrite par l'étudiant sur **son** compartiment peut exposer des objets :

| Réglage du compte | Valeur de base | Pendant l'atelier S3 |
|---|---|---|
| `BlockPublicAcls` | vrai | **vrai** (inchangé) |
| `IgnorePublicAcls` | vrai | **vrai** (inchangé) |
| `BlockPublicPolicy` | vrai | **faux** |
| `RestrictPublicBuckets` | vrai | **faux** |

```bash
# Avant la séance : permettre les politiques publiques (un étudiant doit encore décocher le blocage sur SON compartiment)
aws s3control put-public-access-block --account-id <ID-du-compte> \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=false,RestrictPublicBuckets=false

# Après la séance (et le nettoyage) : tout re-bloquer
aws s3control put-public-access-block --account-id <ID-du-compte> \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

(Console : S3 → *Paramètres de blocage de l'accès public pour ce compte*.) Les scripts ne modifient **jamais** ce réglage ; `preparer s3` le lit et **avertit** s'il bloque encore la partie F.

> [!WARNING]
> Tant que le réglage est assoupli, chaque étudiant peut publier ses compartiments `etuNN-*` sur Internet (pas ceux des autres). Les volumes sont faibles, mais ne laisse pas ce réglage après la séance. Le nettoyage supprime les compartiments publics des étudiants.

## Préparer l'atelier

```mermaid
flowchart TD
    A["Compte sandbox prêt<br/>(docs/sandbox-setup.md)"] --> B["Assouplir le blocage public du compte<br/>(section précédente)"]
    B --> C["CloudShell ou AWS CLI en local,<br/>Région Paris, utilisateur prof-<prénom>"]
    C --> D["atelier.sh preparer s3 etudiants.csv"]
    subgraph PREP["Ce que fait le script"]
        direction TB
        D1["1. Plafond Atelier-Plafond<br/>(fusion des politiques de tous les ateliers)"] --> D2["2. Politique Atelier-S3-Etudiant<br/>et groupe Atelier-S3-Etudiants"]
        D2 --> D3["3. Contrôle du blocage public du compte<br/>(avertissement seulement)"]
        D3 --> D4["4. Étudiants : plafond + groupe ;<br/>nouveaux : utilisateur, balise, mot de passe"]
    end
    D --> D1
    D4 --> E["Test avec un faux étudiant,<br/>atelier complet avant la séance"]
    E --> F["Séance"]
    F --> G["atelier.sh nettoyer s3<br/>puis re-bloquer l'accès public"]
```

### Étapes

1. **Vérifie** que le socle `AllowGlobalServicesAndConsole` et `SandboxServices` sont attachées au compte sandbox : `SandboxServices` autorise déjà S3.
2. **Prérequis de la partie G** : l'analyseur d'accès `atelier-analyseur` (Région Paris, type *Accès externe*). L'atelier IAM le crée ; si la classe ne l'a pas fait, ajoute `REGLAGES_GLOBAUX=1` à la commande de l'étape 4 (cela applique aussi la politique de mots de passe).
3. **Assouplis le blocage public du compte** (section précédente).
4. **Prépare l'atelier**, avec la **même liste** et le **même** `identifiants.csv` que pour les autres ateliers :
   ```bash
     PROF_USER=prof-<prénom> ./atelier.sh preparer s3 ~/etudiants.csv --plan   # contrôle la liste, ne crée rien
     PROF_USER=prof-<prénom> ./atelier.sh preparer s3 ~/etudiants.csv
   ```

     Les étudiants déjà créés (atelier IAM) gardent leur utilisateur et leur mot de passe : ils reçoivent le plafond et le groupe `Atelier-S3-Etudiants`.
     Les nouveaux reçoivent un utilisateur `etuNN-<prénomnom>` et un mot de passe temporaire dans `identifiants.csv`
     (voir [`labs/iam/README.md`](../iam/README.md), étapes 2 à 6, pour la liste CSV et la distribution des identifiants).
5. **Tester** avec un faux étudiant (liste d'une seule ligne) et faire l'atelier en entier avant la séance, **partie F comprise** (c'est elle qui

   révèle un blocage du compte encore actif).
6. **Après la séance** :
   ```bash
     ./atelier.sh nettoyer s3               # simulation : affiche ce qui serait supprimé
     ./atelier.sh nettoyer s3 --go          # suppression (garde les comptes étudiants)
   ```

     Le nettoyage supprime tout ce qui commence par `etuNN-`, tous ateliers confondus. Pour les compartiments, il supprime d'abord **toutes les versions
     et les marqueurs de suppression** (la partie C active le versioning), puis le compartiment. Il ne touche pas au blocage de l'accès public
     du compte : **re-bloque-le toi-même** ensuite (deuxième commande de la section précédente).

## Côté étudiant : ce que change le compte partagé

L'énoncé [`enonce/enonce.md`](enonce/enonce.md) intègre déjà tous ces changements. Résumé par rapport à l'énoncé d'origine ([`archive/enonce-original.md`](archive/enonce-original.md), compte AWS personnel). L'étudiant remplace `etuNN` par son espace.

| Partie | Changement |
|---|---|
| Fiche, encadré | Prérequis : l'utilisateur `etuNN-<prénomnom>` donné par l'enseignant, plus `admin-<prénom>`. Encadré « Travailler sur le compte partagé » : espace, Région Paris, compartiment public réservé au site. |
| Étape 0 | Plus de connexion avec un administrateur personnel : connexion, nouveau mot de passe, repérage de la limite (`Atelier-Plafond`), de la balise et du groupe `Atelier-S3-Etudiants`. La note « Pourquoi pas de défi d'autorisation ? » explique que les droits viennent du groupe. |
| A | Noms `etuNN-terangashop-<initiales>-produits` ; balise `atelier-ns` ; **deux tests de refus** (nom sans `etuNN-`, compartiment d'un autre étudiant). Les tests suivants sont renumérotés (3 à 10). |
| B, C, D, E | Inchangées, à part les noms. |
| F | Noms `etuNN-…-site`, balise, politique avec l'ARN `etuNN-…`. Ajout de l'avertissement « Si l'enregistrement est refusé » (réglage du compte). La mention « bonus 2 » (CloudFront) disparaît. |
| G | G.1 : consultation du **réglage du compte** et de l'analyseur `atelier-analyseur` du prof (l'étudiant ne crée pas d'analyseur). G.2 : noms `etuNN-…`. |
| Bonus | **Retirés** : réplication (la console crée un rôle `s3crr_role…` hors espace `etuNN-`, et `eu-west-1` est refusée par `LimitRegions`) et CloudFront (service absent de `SandboxServices`, déploiement lent). **Remplacés** par : 1. les parties A à E en CLI dans CloudShell ; 2. un cycle de vie complémentaire (envois incomplets, anciennes versions, marqueurs expirés). |
| Nettoyage | Compartiments produits, site et `-cli` ; l'analyseur et l'utilisateur sont conservés. |
| Questions | Ajout de la question 9 (réglage assoupli du compte et risque). La question 6 ne renvoie plus à un bonus CloudFront. |
| Annexe | Commandes lancées dans CloudShell, sur un compartiment `-cli` distinct des compartiments de la console. |

## Modifier cet atelier

- La politique `Atelier-S3-Etudiant` contient les placeholders `ACCOUNT_ID` et `PROF_USER`, remplacés par `atelier.sh preparer`. Elle entre dans le plafond `Atelier-Plafond` (fusion de tous les ateliers) : lance `make check` après chaque modification, il en contrôle aussi la taille.
- Elle partage la même instruction `S3MesCompartiments` (mêmes ressources) que l'atelier IAM : la fusion les réunit, ce qui garde le plafond petit. Garde les mêmes ressources si tu y touches.
- Si tu ajoutes une action S3 (par exemple `s3:RestoreObject` pour une démonstration Glacier), vérifie qu'elle ne sort pas de l'espace `etuNN-*`.
- Pour créer un autre atelier : [`docs/ajouter-un-atelier.md`](../../docs/ajouter-un-atelier.md).

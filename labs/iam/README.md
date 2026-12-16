# Atelier IAM sur un compte AWS partagé

Les étudiants travaillent sur un compte AWS sandbox dédié à l'enseignement. Chacun reçoit un
**espace** (`etu01`, `etu02`…) et ne peut créer, modifier ou supprimer que ce qui commence
par ce préfixe. Le compte du professeur est protégé par un refus explicite.

Ce guide s'adresse à l'**enseignant**. L'énoncé distribué aux étudiants est dans [`enonce/`](enonce/enonce.md).

| | |
|---|---|
| **Services AWS** | IAM (cœur de l'atelier), EC2 (une instance `t3.micro`), S3, CloudShell, Access Analyzer |
| **Durée de l'énoncé** | 2 h 30 environ (parties A à I) + défis bonus |
| **SCP** | pas de SCP propre : [`SandboxServices`](../../organization/scp/SandboxServices.json), commune à tous les ateliers |
| **Politique étudiante** | [`iam_policies/Atelier-IAM-Etudiant.json`](iam_policies/Atelier-IAM-Etudiant.json) : droits du groupe ; elle entre aussi dans le plafond commun `Atelier-Plafond` (limite des autorisations) |
| **Paramètres et scripts** | [`lab.sh`](lab.sh) (nom, Région, groupe de sécurité partagé) ; la logique est commune : [`atelier.sh`](../../atelier.sh) et [`labs/_lib/`](../_lib/preparer.sh) |
| **Énoncé** | [`enonce/enonce.md`](enonce/enonce.md) (source de vérité) + [`.odt`](enonce/Atelier_IAM_compte_partage.odt) |

## Contenu du dossier

```
labs/iam/
├── README.md                               ce guide
├── iam_policies/Atelier-IAM-Etudiant.json  politique des étudiants (placeholders ACCOUNT_ID et PROF_USER)
├── lab.sh                                  paramètres de l'atelier (nom, Région, groupe de sécurité atelier-ssh)
├── enonce/
│   ├── enonce.md                           énoncé étudiant (Markdown, source de vérité)
│   ├── Atelier_IAM_compte_partage.odt      même énoncé au format LibreOffice Writer
│   └── images/
└── archive/                                énoncé d'origine (compte AWS personnel par étudiant), pour référence
```

La tag policy `atelier-ns` est **partagée par tous les ateliers** : elle est dans
[`organization/tag-policies/`](../../organization/tag-policies/AtelierTags.json).

## Comment c'est protégé

| Garde-fou | Effet |
|---|---|
| Politique `Atelier-IAM-Etudiant` attachée au groupe `Atelier-IAM-Etudiants` | Donne les droits de l'atelier, uniquement sur `etuNN-*` |
| Le **plafond commun** `Atelier-Plafond` (fusion des politiques de tous les ateliers) posé comme **limite des autorisations** sur chaque étudiant | Même si un étudiant s'ajoute `AdministratorAccess`, il ne peut jamais dépasser ces droits |
| Création d'utilisateur ou de rôle autorisée **seulement** avec cette limite + l'étiquette `atelier-ns=etuNN` | Impossible de créer un utilisateur « libre » pour contourner la limite |
| `Deny` explicite sur ton utilisateur, le rôle `OrganizationAccountAccessRole` et `Atelier-*` (politique et groupe) | Personne ne peut te modifier, ni modifier la politique ou le groupe de l'atelier |
| EC2 : uniquement `t3.micro` / `t2.micro`, disque ≤ 30 Go, Région Paris, étiquette obligatoire | Coûts maîtrisés, impossible de toucher à tes instances |
| S3 : uniquement les compartiments `etuNN-*` | Tes compartiments ne sont pas lisibles |
| Pas de clés d'accès, pas de réglages du compte (mots de passe, alias, analyseur) | La CLI se fait dans CloudShell |

Le détail de l'architecture (SCP, limite, évaluation) est dans [`docs/architecture.md`](../../docs/architecture.md).

## Préparer l'atelier

```mermaid
flowchart TD
    A["Compte sandbox prêt<br/>(docs/sandbox-setup.md)"] --> C["CloudShell ou AWS CLI en local,<br/>Région Paris, utilisateur prof-<prénom>"]
    C --> D["atelier.sh preparer iam etudiants.csv"]
    subgraph PREP["Ce que fait le script"]
        direction TB
        D1["1. Politique Atelier-IAM-Etudiant<br/>(ACCOUNT_ID et PROF_USER remplacés)"] --> D2["2. Groupe Atelier-IAM-Etudiants"]
        D2 --> D3["3. Politique de mots de passe<br/>+ analyseur d'accès (partie E et I)"]
        D3 --> D4["4. Groupe de sécurité atelier-ssh (partie H)"]
        D4 --> D5["5. Un utilisateur etuNN-prénomnom par ligne :<br/>limite + balise + mot de passe temporaire"]
    end
    D --> D1
    D5 --> E["identifiants.csv<br/>⚠ mots de passe : ne jamais versionner"]
    E --> F["Test avec un faux étudiant,<br/>atelier complet avant la séance"]
    F --> G["Séance : chaque étudiant reçoit SA ligne"]
    G --> H["atelier.sh nettoyer iam<br/>simulation, puis --go"]
```

### Prérequis

Le compte sandbox existe et les SCP sont en place : voir [`docs/sandbox-setup.md`](../../docs/sandbox-setup.md)
(compte, SCP, tag policy, root, budget, utilisateur `prof-<prénom>`, blocage public S3).

### Étapes

1. **Vérifie** que le socle `AllowGlobalServicesAndConsole` et `SandboxServices` sont attachées au compte sandbox (sans `FullAWSAccess` sur le compte).
2. **Récupère le dépôt dans CloudShell** (Région Paris, connecté avec `prof-<prénom>`), par exemple en clonant le dépôt,

   *(CloudShell indisponible ? La même commande se lance en local avec l'AWS CLI et l'option* `--profil <nom>` *: voir* [`docs/execution-locale.md`](../../docs/execution-locale.md)*)*,
    ou en important `atelier.sh` et le dossier `labs/` en entier (le script lit `labs/iam/lab.sh`, `labs/iam/iam_policies/Atelier-IAM-Etudiant.json` et `labs/_lib/` : garde donc l'arborescence) :
3. **Liste des étudiants** : exporte-la d'Excel en CSV (*Enregistrer sous → CSV UTF-8*), avec une ligne d'en-tête et les

   colonnes `nom` et `prenom` (modèle : [`etudiants.exemple.csv`](../_lib/etudiants.exemple.csv)) :

    Envoie le fichier dans CloudShell (*Actions → Upload file* : il arrive dans `~`). Le script reconnaît le séparateur
    (`;`, `,` ou tabulation), l'encodage (UTF-8 ou Windows-1252), ignore les lignes vides et les autres colonnes.
    Un `;` ou une `,` ne peut pas faire partie d'un nom.
   > [!IMPORTANT]
   > **Un espace** `etuNN` **par personne, attribué une seule fois.** Les nouveaux reçoivent le prochain numéro libre, dans
   > l'ordre de la liste ; le numéro est noté dans `identifiants.csv` (colonne `etu`) et ne change plus. Tu peux donc trier
   > la liste ou ajouter des étudiants n'importe où sans décaler personne, **à condition de garder** `identifiants.csv` à
   > côté de la liste. Garde **une** liste et **un** `identifiants.csv` pour toute la classe, réutilisés pour chaque atelier.
   > Ces deux fichiers (noms réels, mots de passe) sont ignorés par Git.
4. **Prépare l'atelier** :
   ```bash
    PROF_USER=prof-<prénom> ./atelier.sh preparer iam ~/etudiants.csv --plan   # affiche qui aura quel espace, ne crée rien
    PROF_USER=prof-<prénom> ./atelier.sh preparer iam ~/etudiants.csv
   ```

    Le script contrôle d'abord toute la liste (colonnes, doublons, espaces) et l'affiche avant de créer quoi que ce soit.
    Il crée ensuite le plafond `Atelier-Plafond`, la politique `Atelier-IAM-Etudiant`, le groupe `Atelier-IAM-Etudiants`, la politique de mots de passe
    (partie E), l'analyseur d'accès `atelier-analyseur` (partie I), le groupe de sécurité `atelier-ssh` (partie H)
    et un utilisateur `etuNN-<prénomnom>` par étudiant (prénom et nom collés, sans accent ni majuscule : `etu01-fatoundiaye`), avec le plafond comme limite des autorisations et la balise `atelier-ns`.
    Il peut être relancé : la politique reçoit alors une nouvelle version par défaut ; les utilisateurs déjà créés gardent leur mot de passe et reçoivent la limite et le groupe de cet atelier.
   > [!NOTE]
   > Si un utilisateur de mêmes prénom et nom existe déjà sous un autre numéro (`identifiants.csv` perdu, liste modifiée), le script
   > **s'arrête avant toute création** et l'explique : pour une même personne, ajoute à la liste une colonne `etu`
   > (par ex. `etu02`) qui impose son espace ; pour un homonyme exact, relance avec `FORCER=1`.
5. **Tester** avec un faux étudiant (liste d'une seule ligne) et faire l'atelier en entier avant la séance.
6. **Distribue** à chaque étudiant **sa** ligne de `identifiants.csv`, créé à côté de la liste (télécharge-le avec

   *Actions → Download file*). Colonnes : `etu ; nom ; prenom ; utilisateur ; mot_de_passe_temporaire ; url_connexion`
    (séparateur `;`, il s'ouvre directement dans Excel).
   > [!CAUTION]
   > `identifiants.csv` contient des mots de passe temporaires. Il est ignoré par Git : ne le versionne jamais
   > et ne le partage pas tel quel.
7. **Après la séance** :
   ```bash
    ./atelier.sh nettoyer iam               # simulation : affiche ce qui serait supprimé
    ./atelier.sh nettoyer iam --go          # suppression (garde les comptes étudiants)
    ./atelier.sh nettoyer iam --go --tout   # supprime aussi les comptes étudiants
   ```

    Le script supprime tout ce qui commence par `etuNN-` (compartiments S3, rôles et profils d'instance, utilisateurs,
    groupes, politiques gérées, dispositifs MFA) ainsi que les instances EC2 étiquetées `atelier-ns` (Paris et `us-east-1`). Les ressources du prof
    et `Atelier-*` ne sont pas touchées.

## Côté étudiant : ce que change le compte partagé

L'énoncé [`enonce/enonce.md`](enonce/enonce.md) intègre déjà tous ces changements. Résumé par rapport à
l'[énoncé d'origine](archive/enonce-original.md) (compte AWS personnel). L'étudiant remplace `etuNN` par son
espace (par exemple `etu07`).

| Partie    | Changement                                                                                                                                                                                                                                                               |
| --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Étape 0   | **Sécurisation du root à sauter** : le root appartient au professeur. Dans l'énoncé actuel, l'étape 0 devient « Se connecter et découvrir votre espace » (connexion, nouveau mot de passe, repérage de la limite et de la balise, MFA recommandée).                      |
| A         | Ton administrateur existe déjà : c'est ton utilisateur `etuNN-<prénomnom>`. Crée seulement le groupe `etuNN-Administrateurs` (avec `AdministratorAccess`).                                                                                                               |
| B         | Groupes `etuNN-Developpeurs` et `etuNN-Auditeurs`.                                                                                                                                                                                                                       |
| C         | Utilisateurs `etuNN-awa`, `etuNN-moussa`, `etuNN-khady`. **À chaque création :** section *Limite des autorisations* → `Atelier-Plafond`, et balise `atelier-ns` = `etuNN`. Sans ces deux réglages, la création est refusée (c'est voulu).                               |
| D         | Inchangée. Connecte-toi avec l'URL de connexion du professeur.                                                                                                                                                                                                           |
| E         | **Lecture seule** : la politique est déjà réglée par le professeur. Fais seulement le test avec `etuNN-moussa`.                                                                                                                                                          |
| F         | Nom du dispositif MFA : `etuNN-awa-telephone`.                                                                                                                                                                                                                           |
| G         | Compartiment `etuNN-terangashop-<initiales>`, politique `etuNN-TerangaShop-S3-Projet`.                                                                                                                                                                                   |
| H         | Rôle `etuNN-ec2-lecture-s3` (avec la limite `Atelier-Plafond` et la balise `atelier-ns`). Au lancement de l'instance : type `t3.micro`, **groupe de sécurité existant** `atelier-ssh`, et dans *Balises* ajoute `atelier-ns` = `etuNN` (type de ressource : Instances). |
| I         | Rapport d'identifiants et *Dernier accès* : inchangés. Analyseur : **consulte** celui du professeur, n'en crée pas.                                                                                                                                                      |
| Bonus 1   | Politique `etuNN-Exiger-MFA`.                                                                                                                                                                                                                                            |
| Bonus 2   | Utilise **CloudShell** (pas de clés d'accès). Ajoute `--permissions-boundary arn:aws:iam::<ID>:policy/Atelier-Plafond --tags Key=atelier-ns,Value=etuNN` à `create-user` et `create-role`.                                                                              |
| Bonus 3   | Démonstration par le professeur (Identity Center touche tout le compte).                                                                                                                                                                                                 |
| Nettoyage | Fais-le avec ton utilisateur `etuNN-<prénomnom>`. Ne supprime pas ton propre utilisateur (c'est bloqué).                                                                                                                                                                 |

**Question bonus pour la section 7 :** *« Pourquoi as-tu dû poser une limite des autorisations
et une balise sur chaque utilisateur que tu as créé ? Que se passerait-il sinon ? »*

## Modifier cet atelier

- La politique `Atelier-IAM-Etudiant` contient les placeholders `ACCOUNT_ID` et `PROF_USER`, remplacés par  
`atelier.sh preparer` (`labs/_lib/preparer.sh`). Elle approche la limite de 6 144 caractères : lance `make check` après chaque modification.
  Elle entre dans le plafond `Atelier-Plafond` (fusion de tous les ateliers) : `make check` en contrôle aussi la taille
  ([`docs/architecture.md`](../../docs/architecture.md#plusieurs-ateliers-en-même-temps-le-plafond-commun)).
- Pour créer un autre atelier (S3, EC2, RDS…) : [`docs/ajouter-un-atelier.md`](../../docs/ajouter-un-atelier.md).

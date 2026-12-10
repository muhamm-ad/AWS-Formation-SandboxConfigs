<!--
  GABARIT D'ÉNONCÉ : à copier avec `tools/nouvel-atelier.sh`, puis à remplir.
  - Les sections « TODO-ATELIER » sont à compléter ; supprime ces commentaires à la fin.
-->

# Atelier : TODO-ATELIER titre de l'atelier XXX

**ATELIER PRATIQUE · ANNÉE UNIVERSITAIRE TODO-ATELIER · VERSION COMPTE PARTAGÉ**

*TODO-ATELIER une phrase d'accroche : ce que l'étudiant construit, puis vérifie.*

| **Fiche de l’atelier** |  |
|----|----|
| **Durée** | TODO-ATELIER (parties A à …) plus les défis bonus |
| **Prérequis** | Les identifiants donnés par l’enseignant : votre utilisateur `etuNN-<prénomnom>` (prénom et nom collés, sans accent, en minuscules : `etu01-fatoundiaye`), un mot de passe temporaire et l’URL de connexion du compte de l’atelier<br>TODO-ATELIER autres prérequis (MFA, CLI via CloudShell…) |
| **Coût** | Rien à payer : tout se fait sur le compte de l’atelier. TODO-ATELIER ressources facturables lancées (type, durée) et à résilier à la fin (section 6). |
| **Livrable** | Un compte-rendu PDF contenant les captures signalées par l’étiquette CAPTURE et vos réponses aux questions de la section 7. |

> [!NOTE]
> **Note sur la console**
>
> Les intitulés de la console AWS changent régulièrement et peuvent varier légèrement selon la langue choisie. Si un bouton ne porte pas exactement le nom indiqué, cherchez l’intitulé le plus proche : les étapes restent les mêmes.

> [!IMPORTANT]
> **Travailler sur le compte partagé de l’atelier**
>
> Tout le groupe travaille sur le même compte AWS : celui de l’atelier. L’enseignant vous attribue un **espace** (`etu01`, `etu02`…). Dans tout l’énoncé, remplacez `etuNN` par le vôtre.
>
> Vous ne pouvez créer, modifier ou supprimer que ce dont le nom commence par `etuNN-`. Les ressources des autres étudiants et celles de l’enseignant vous sont interdites.
>
> À chaque création d’un **utilisateur** ou d’un **rôle**, posez la limite des autorisations `Atelier-XXX-Etudiant` et la balise `atelier-ns` = votre espace. Sans elles, AWS refuse la création. C’est voulu.
>
> TODO-ATELIER ajouter ici les règles propres à l’atelier (Région, taille des ressources, balise à poser au lancement…).

## 1. Objectifs

À la fin de l’atelier, vous saurez :

- TODO-ATELIER objectif 1 (verbe d’action) ;
- TODO-ATELIER objectif 2 ;
- TODO-ATELIER objectif 3.

## 2. Le scénario : TODO-ATELIER

TODO-ATELIER un contexte d’entreprise fictive et une mission.

| **Personne** | **Rôle dans l’équipe** | **Ce dont elle a besoin** |
|----|----|----|
| Vous (`etuNN-<prénomnom>`) | TODO-ATELIER | TODO-ATELIER |

**Architecture cible** à la fin de l’atelier :

<!-- TODO-ATELIER schéma : un diagramme Mermaid, ou une image placée dans le dossier images/ de l'énoncé -->

## 3. Rappels essentiels

TODO-ATELIER rappel court du service AWS (ce que c’est, global ou régional, coût).

| **Notion** | **Ce que c’est** | **À retenir** |
|----|----|----|
| **TODO-ATELIER** | TODO-ATELIER | TODO-ATELIER |

## 4. Déroulé de l’atelier

### Étape 0 — Se connecter et découvrir votre espace (10 min)

1. Ouvrez l’**URL de connexion** donnée par l’enseignant (de la forme `https://<ID-du-compte>.signin.aws.amazon.com/console`) et connectez-vous avec `etuNN-<prénomnom>` et le mot de passe temporaire.
2. Choisissez votre nouveau mot de passe.
3. **IAM** → **Utilisateurs** → `etuNN-<prénomnom>`. Repérez la **limite des autorisations** `Atelier-XXX-Etudiant` et la **balise** `atelier-ns`, dont la valeur est votre espace.

> [!IMPORTANT]
> **Point de contrôle**
>
> La page de votre utilisateur affiche la limite des autorisations `Atelier-XXX-Etudiant` et la balise `atelier-ns`.

📸 **CAPTURE** — *La page de votre utilisateur, avec sa limite et sa balise (masquez l’identifiant du compte).*

### Partie A — TODO-ATELIER titre (10 min)

Objectif : TODO-ATELIER.

1. TODO-ATELIER étape numérotée, avec les éléments de la console en **gras** et les noms de ressources en `code`.
2. Nommez toute ressource avec votre espace : `etuNN-TODO-ATELIER`.

> [!NOTE]
> **Pourquoi ?**
>
> TODO-ATELIER explication du principe derrière la manipulation.

📸 **CAPTURE** — *TODO-ATELIER ce que l’étudiant doit montrer.*

### Partie B — TODO-ATELIER tester (15 min)

| **#** | **Action à tenter** | **Résultat attendu** | **Votre résultat** |
|----|----|----|----|
| 1 | TODO-ATELIER | Autorisé : TODO-ATELIER | |
| 2 | TODO-ATELIER | Refusé : TODO-ATELIER | |

> [!TIP]
> **Astuce**
>
> Lisez attentivement les messages d’erreur : ils indiquent l’action refusée.

```bash
# TODO-ATELIER commandes à taper, avec des commentaires courts
aws sts get-caller-identity
```

> [!WARNING]
> **Attention**
>
> TODO-ATELIER piège fréquent ou action coûteuse.

## 5. Défis bonus

### Bonus 1 — TODO-ATELIER

TODO-ATELIER.

## 6. Nettoyage (obligatoire)

Avec votre utilisateur `etuNN-<prénomnom>`, dans cet ordre :

| | **Action** | **Où** |
|----|----|----|
| ☐ | Résilier ou supprimer TODO-ATELIER `etuNN-…` | TODO-ATELIER |
| ☐ | Garder votre utilisateur `etuNN-<prénomnom>` : sa suppression est bloquée, et il servira aux prochains ateliers | — |

## 7. Questions de compréhension

Répondez dans votre compte-rendu, en quelques lignes par question.

1. TODO-ATELIER question 1.
2. TODO-ATELIER question 2.
3. Pour créer un utilisateur ou un rôle, vous deviez poser la limite des autorisations `Atelier-XXX-Etudiant` et la balise `atelier-ns`. Pourquoi l’enseignant impose-t-il cette règle ?

## Annexe — Équivalents en ligne de commande

Pour le bonus. Lancez ces commandes dans **CloudShell**, connecté avec `etuNN-<prénomnom>`, en remplaçant `etuNN` par votre espace et `<ID-du-compte>` par l’identifiant du compte.

```bash
# TODO-ATELIER
aws iam create-user --user-name etuNN-exemple \
  --permissions-boundary arn:aws:iam::<ID-du-compte>:policy/Atelier-XXX-Etudiant \
  --tags Key=atelier-ns,Value=etuNN
```

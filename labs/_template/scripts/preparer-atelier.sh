#!/usr/bin/env bash
# Prépare le compte sandbox pour l'atelier XXX.
# À lancer avec le profil de l'utilisateur prof-<prénom> (administrateur du sandbox), par ex. dans CloudShell, ou en local avec l'AWS CLI (docs/execution-locale.md).
#
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv
#   REGLAGES_GLOBAUX=1 PROF_USER=... ./preparer-atelier.sh etudiants.csv   # 1re préparation du compte
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv --plan     # affiche le plan, ne crée rien
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv --profil sandbox   # en local : profil AWS CLI
#
# etudiants.csv : export CSV d'Excel, en-tête « nom;prenom » (détails et règles : ../../_lib/etudiants.sh).
#   Chaque étudiant garde son espace etuNN d'un atelier à l'autre tant qu'on réutilise le même identifiants.csv
#   (écrit à côté de la liste) : garde UNE liste et UN identifiants.csv pour toute la classe.
# Résultat : identifiants.csv = etu ; nom ; prenom ; utilisateur ; mot de passe temporaire ; URL.
#            Ce fichier contient des mots de passe : ne le versionne pas, ne le partage pas tel quel.
#
# Le script peut être relancé : les étudiants existants reçoivent la limite et le groupe de cet atelier,
# sans nouveau mot de passe.
set -euo pipefail

# ── Paramètres de l'atelier (à adapter) ──────────────────────────────────────────────────────────────
LAB_NAME="XXX"                                      # nom d'affichage, identique à celui des noms de fichiers de l'atelier
REGION="eu-west-3"                                  # Région de travail de l'atelier
POLICY_NAME="Atelier-${LAB_NAME}-Etudiant"          # politique des étudiants ET limite des autorisations
GROUP_NAME="Atelier-${LAB_NAME}-Etudiants"          # groupe des étudiants (nom protégé : Atelier-*)
# ─────────────────────────────────────────────────────────────────────────────────────────────────────

LISTE="${1:?Usage : PROF_USER=<utilisateur-iam-du-prof> $0 etudiants.csv [--plan] [--profil NOM]}"
PROF_USER="${PROF_USER:?Définis PROF_USER : le nom IAM de ton utilisateur prof, celui à protéger}"
DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../_lib/etudiants.sh
source "${DIR}/../../_lib/etudiants.sh"
etu_verifier_outils
etu_lire_options "${@:2}"   # --plan, --profil <nom>
etu_afficher_identite
POLICY_FILE="${DIR}/../iam_policies/Atelier-${LAB_NAME}-Etudiant.json"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
POLICY_ARN="arn:aws:iam::${ACCOUNT_ID}:policy/${POLICY_NAME}"
SIGNIN_URL="https://${ACCOUNT_ID}.signin.aws.amazon.com/console"
echo "Compte : ${ACCOUNT_ID} — atelier ${LAB_NAME} — utilisateur protégé : ${PROF_USER}"

aws iam get-user --user-name "$PROF_USER" >/dev/null \
  || { echo "L'utilisateur ${PROF_USER} n'existe pas : vérifie PROF_USER." >&2; exit 1; }

# 0. Liste des étudiants : lue, contrôlée et affichée AVANT de créer quoi que ce soit
etu_lire_csv "$LISTE" L_ETU L_NOM L_PRENOM
[ "${#L_NOM[@]}" -gt 0 ] || { echo "Aucun étudiant dans ${LISTE}." >&2; exit 1; }
OUT="${IDENTIFIANTS:-$(cd "$(dirname "$LISTE")" && pwd)/identifiants.csv}"
etu_attribuer_espaces "$OUT"
echo "${#L_NOM[@]} étudiant(s) — identifiants : ${OUT}"
if ! etu_afficher_plan && [ "${FORCER:-0}" != "1" ]; then
  echo >&2
  echo "Un utilisateur de mêmes prénom et nom existe déjà sous un autre numéro. S'il s'agit de la même personne, ajoute" >&2
  echo "la colonne « etu » à la liste (ex. etu02) ou remets son identifiants.csv à côté de la liste ;" >&2
  echo "s'il s'agit d'un homonyme exact, relance avec FORCER=1." >&2
  exit 1
fi
if [ "$PLAN_SEULEMENT" -eq 1 ]; then echo "Plan seulement : rien n'a été créé."; exit 0; fi
etu_sortie_initialiser "$OUT"

# Réglages globaux du compte : à faire une seule fois pour tous les ateliers (l'atelier IAM les fait déjà).
reglages_globaux() {
  aws iam update-account-password-policy --minimum-password-length 14 \
    --require-uppercase-characters --require-lowercase-characters \
    --require-numbers --require-symbols --password-reuse-prevention 5 \
    --allow-users-to-change-password
  echo "Politique de mots de passe appliquée."
  if [ -z "$(aws accessanalyzer list-analyzers --region "$REGION" --type ACCOUNT \
        --query 'analyzers[0].name' --output text 2>/dev/null | grep -v None)" ]; then
    aws accessanalyzer create-analyzer --region "$REGION" \
      --analyzer-name atelier-analyseur --type ACCOUNT >/dev/null
    echo "Analyseur d'accès externe créé."
  fi
}

# Ressources partagées propres à l'atelier XXX (groupe de sécurité, compartiment de ressources, VPC…).
# À compléter ; doit être idempotent (vérifier l'existence avant de créer). Variables utiles :
# REGION, ACCOUNT_ID, LAB_NAME. Les noms partagés commencent par « atelier- » (minuscules) ou « Atelier- ».
preparer_ressources_atelier() {
  : # TODO-ATELIER
}

# 1. Politique (sert à la fois de politique du groupe et de limite des autorisations)
TMP_POLICY="$(mktemp)"
trap 'rm -f "$TMP_POLICY"' EXIT
sed -e "s/ACCOUNT_ID/${ACCOUNT_ID}/g" -e "s/PROF_USER/${PROF_USER}/g" "$POLICY_FILE" > "$TMP_POLICY"

if aws iam get-policy --policy-arn "$POLICY_ARN" >/dev/null 2>&1; then
  echo "Politique ${POLICY_NAME} déjà présente : nouvelle version par défaut."
  # IAM garde 5 versions au plus : on supprime une ancienne version non par défaut si besoin.
  OLD="$(aws iam list-policy-versions --policy-arn "$POLICY_ARN" \
    --query 'Versions[?!IsDefaultVersion].VersionId' --output text | awk '{print $NF}')"
  COUNT="$(aws iam list-policy-versions --policy-arn "$POLICY_ARN" --query 'length(Versions)')"
  if [ "$COUNT" -ge 5 ] && [ -n "$OLD" ]; then
    aws iam delete-policy-version --policy-arn "$POLICY_ARN" --version-id "$OLD"
  fi
  aws iam create-policy-version --policy-arn "$POLICY_ARN" \
    --policy-document "file://${TMP_POLICY}" --set-as-default >/dev/null
else
  aws iam create-policy --policy-name "$POLICY_NAME" \
    --description "Atelier ${LAB_NAME} : droits des etudiants, limites a leur espace etuNN-*" \
    --policy-document "file://${TMP_POLICY}" >/dev/null
  echo "Politique ${POLICY_NAME} créée."
fi

# 2. Groupe des étudiants
aws iam get-group --group-name "$GROUP_NAME" >/dev/null 2>&1 \
  || aws iam create-group --group-name "$GROUP_NAME" >/dev/null
aws iam attach-group-policy --group-name "$GROUP_NAME" --policy-arn "$POLICY_ARN"

# 3. Réglages globaux (optionnel) et ressources propres à l'atelier
if [ "${REGLAGES_GLOBAUX:-0}" = "1" ]; then reglages_globaux; fi
preparer_ressources_atelier

# 4. Un utilisateur par étudiant : etuNN-prenomnom, limite + étiquette atelier-ns=etuNN
for i in "${!L_NOM[@]}"; do
  NS="${ESPACES[$i]}"
  ETU_USER="$(etu_utilisateur "$NS" "${L_PRENOM[$i]}" "${L_NOM[$i]}")"
  if aws iam get-user --user-name "$ETU_USER" >/dev/null 2>&1; then
    # Étudiant déjà créé (autre atelier ou relance) : limite et groupe de CET atelier, mot de passe inchangé.
    aws iam put-user-permissions-boundary --user-name "$ETU_USER" --permissions-boundary "$POLICY_ARN"
    aws iam add-user-to-group --user-name "$ETU_USER" --group-name "$GROUP_NAME"
    echo "  ${ETU_USER} existe déjà : limite et groupe de l'atelier ${LAB_NAME} appliqués."
    # Absent d'identifiants.csv (fichier perdu ou recréé) : on note la personne, sans mot de passe
    if [ -z "${ETU_DANS_REGISTRE[$NS]:-}" ]; then
      etu_sortie_ajouter "$OUT" "$NS" "${L_NOM[$i]}" "${L_PRENOM[$i]}" "$ETU_USER" "" "$SIGNIN_URL"
    fi
    continue
  fi
  aws iam create-user --user-name "$ETU_USER" \
    --permissions-boundary "$POLICY_ARN" \
    --tags "Key=atelier-ns,Value=${NS}" >/dev/null
  PASS="$(etu_genpass)"
  aws iam create-login-profile --user-name "$ETU_USER" --password "$PASS" --password-reset-required >/dev/null
  aws iam add-user-to-group --user-name "$ETU_USER" --group-name "$GROUP_NAME"
  etu_sortie_ajouter "$OUT" "$NS" "${L_NOM[$i]}" "${L_PRENOM[$i]}" "$ETU_USER" "$PASS" "$SIGNIN_URL"
  echo "  ${ETU_USER} créé (espace ${NS}-*)."
done

echo
echo "Terminé. Identifiants : ${OUT}"
echo "URL de connexion : ${SIGNIN_URL}"

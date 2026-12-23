#!/usr/bin/env bash
# shellcheck disable=SC2154
# (SC2154 : ROOT, LAB, LAB_DIR, LAB_NAME et REGION sont définis par atelier.sh et labs/<atelier>/lab.sh.)
#
# Logique commune de « ./atelier.sh preparer <atelier> etudiants.csv [--plan] [--profil NOM] ».
# Ce fichier se SOURCE (par atelier.sh), il ne s'exécute pas seul. Il prépare le compte sandbox pour UN atelier :
#   - le plafond commun Atelier-Plafond : la limite des autorisations des étudiants, fusion des politiques de TOUS les ateliers
#     (labs/_lib/plafond.sh) ; elle borne aussi ce que les étudiants créent. Les ateliers se cumulent : chacun garde son groupe ;
#   - la politique Atelier-<Nom>-Etudiant (depuis labs/<atelier>/iam_policies/), attachée au groupe de l'atelier ;
#   - le groupe Atelier-<Nom>-Etudiants ;
#   - les réglages globaux du compte (REGLAGES_GLOBAUX=1) et les ressources partagées de l'atelier (lab.sh) ;
#   - un utilisateur par étudiant : etuNN-prénomnom, avec le plafond et la balise atelier-ns=etuNN. Un étudiant déjà créé
#     (autre atelier ou relance) reçoit le plafond et est ajouté au groupe de CET atelier, sans nouveau mot de passe.
#
# Paramètres de l'atelier, dans labs/<atelier>/lab.sh :
#   LAB_NAME                     nom AWS (obligatoire)             REGION   Région de travail (défaut eu-west-3)
#   lab_preparer_ressources()    ressources partagées de l'atelier (facultatif, idempotent)
#   REGLAGES_GLOBAUX=1           politique de mots de passe et analyseur d'accès (une fois pour le compte)
#
# etudiants.csv : export CSV d'Excel, en-tête « nom;prenom » (détails et règles : labs/_lib/etudiants.sh).
#   Chaque étudiant garde son espace etuNN d'un atelier à l'autre tant qu'on réutilise le même identifiants.csv
#   (écrit à côté de la liste) : garde UNE liste et UN identifiants.csv pour toute la classe.
# Résultat : identifiants.csv = etu ; nom ; prenom ; utilisateur ; mot de passe temporaire ; URL.
#            Ce fichier contient des mots de passe : ne le versionne pas, ne le partage pas tel quel.
set -euo pipefail

LISTE="${1:?Usage : PROF_USER=<utilisateur-iam-du-prof> ./atelier.sh preparer ${LAB} etudiants.csv [--plan] [--profil NOM]}"
PROF_USER="${PROF_USER:?Définis PROF_USER : le nom IAM de ton utilisateur prof, celui à protéger}"
POLICY_NAME="Atelier-${LAB_NAME}-Etudiant"          # politique du groupe de l'atelier (le plafond commun est à part)
GROUP_NAME="Atelier-${LAB_NAME}-Etudiants"          # groupe des étudiants (nom protégé : Atelier-*)
POLICY_FILE="${LAB_DIR}/iam_policies/${POLICY_NAME}.json"
[ -f "$POLICY_FILE" ] || { echo "Politique introuvable : ${POLICY_FILE}" >&2; exit 1; }

# shellcheck source=etudiants.sh
source "${ROOT}/labs/_lib/etudiants.sh"
# shellcheck source=plafond.sh
source "${ROOT}/labs/_lib/plafond.sh"
etu_verifier_outils
etu_lire_options "${@:2}"   # --plan, --profil <nom>
etu_afficher_identite

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
POLICY_ARN="arn:aws:iam::${ACCOUNT_ID}:policy/${POLICY_NAME}"
SIGNIN_URL="https://${ACCOUNT_ID}.signin.aws.amazon.com/console"
PLAFOND_ARN="arn:aws:iam::${ACCOUNT_ID}:policy/${PLAFOND_NAME}"
echo "Compte : ${ACCOUNT_ID} — atelier ${LAB_NAME} — utilisateur protégé : ${PROF_USER}"

# Plafond commun : fusion des politiques de tous les ateliers, contrôlée AVANT de créer quoi que ce soit
TMP_POLICY="$(mktemp)"; TMP_PLAFOND="$(mktemp)"
trap 'rm -f "$TMP_POLICY" "$TMP_PLAFOND"' EXIT
plafond_construire "$ROOT" "$ACCOUNT_ID" "$PROF_USER" > "$TMP_PLAFOND"
PLAFOND_TAILLE="$(plafond_taille < "$TMP_PLAFOND")"
echo "Plafond ${PLAFOND_NAME} : ${PLAFOND_TAILLE} / ${PLAFOND_MAX} caractères (fusion de $(plafond_sources "$ROOT" | wc -l | tr -d ' ') atelier(s))"
if [ "$PLAFOND_TAILLE" -gt "$PLAFOND_MAX" ]; then
  echo "Le plafond fusionné dépasse la limite AWS d'une politique gérée (${PLAFOND_MAX}). Taille de chaque source :" >&2
  while IFS= read -r src; do
    echo "  $(sed -e "s/ACCOUNT_ID/${ACCOUNT_ID}/g" -e "s/PROF_USER/${PROF_USER}/g" "$src" | plafond_taille) caractères : ${src#"${ROOT}"/}" >&2
  done < <(plafond_sources "$ROOT")
  echo "Réduis une politique, ou écris pour l'atelier le plus gros une version réduite : iam_policies/Plafond-<Nom>.json" >&2
  echo "(docs/ajouter-un-atelier.md, « Le plafond commun »)." >&2
  exit 1
fi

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

# Réglages globaux du compte : à faire une seule fois pour tous les ateliers, jamais par les étudiants.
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

# 1. Politiques : le plafond commun (limite des étudiants) et celle de l'atelier (droits du groupe)
publier_politique() { # nom arn description fichier : crée la politique, ou publie une nouvelle version par défaut
  local name="$1" arn="$2" desc="$3" file="$4" old count
  if aws iam get-policy --policy-arn "$arn" >/dev/null 2>&1; then
    echo "Politique ${name} déjà présente : nouvelle version par défaut."
    # IAM garde 5 versions au plus : on supprime une ancienne version non par défaut si besoin.
    old="$(aws iam list-policy-versions --policy-arn "$arn" \
      --query 'Versions[?!IsDefaultVersion].VersionId' --output text | awk '{print $NF}')"
    count="$(aws iam list-policy-versions --policy-arn "$arn" --query 'length(Versions)')"
    if [ "$count" -ge 5 ] && [ -n "$old" ]; then
      aws iam delete-policy-version --policy-arn "$arn" --version-id "$old"
    fi
    aws iam create-policy-version --policy-arn "$arn" \
      --policy-document "file://${file}" --set-as-default >/dev/null
  else
    aws iam create-policy --policy-name "$name" --description "$desc" \
      --policy-document "file://${file}" >/dev/null
    echo "Politique ${name} créée."
  fi
}
publier_politique "$PLAFOND_NAME" "$PLAFOND_ARN" \
  "Plafond commun des etudiants : fusion des politiques des ateliers (limite des autorisations)" "$TMP_PLAFOND"
sed -e "s/ACCOUNT_ID/${ACCOUNT_ID}/g" -e "s/PROF_USER/${PROF_USER}/g" "$POLICY_FILE" > "$TMP_POLICY"
publier_politique "$POLICY_NAME" "$POLICY_ARN" \
  "Atelier ${LAB_NAME} : droits des etudiants, limites a leur espace etuNN-*" "$TMP_POLICY"

# 2. Groupe des étudiants
aws iam get-group --group-name "$GROUP_NAME" >/dev/null 2>&1 \
  || aws iam create-group --group-name "$GROUP_NAME" >/dev/null
aws iam attach-group-policy --group-name "$GROUP_NAME" --policy-arn "$POLICY_ARN"

# verifier_vcpu <instances simultanées par étudiant> : compare le quota « On-Demand Standard » (en vCPU) au besoin de la
# classe. Appelée par lab_preparer_ressources des ateliers qui lancent des instances ; avertit seulement.
verifier_vcpu() {
  local quota besoin=$(( ${#L_NOM[@]} * $1 * 2 ))   # t3.micro : 2 vCPU
  quota="$(aws service-quotas get-service-quota --region "$REGION" --service-code ec2 --quota-code L-1216C47A \
    --query Quota.Value --output text 2>/dev/null)" || quota=""
  quota="${quota%.*}"
  if [[ ! "$quota" =~ ^[0-9]+$ ]]; then
    echo "Quota de vCPU illisible : vérifie-le dans Service Quotas (EC2, « Running On-Demand Standard instances »). Besoin : ${besoin} vCPU." >&2
  elif [ "$quota" -lt "$besoin" ]; then
    echo "ATTENTION : quota de vCPU insuffisant en ${REGION} : ${quota} pour ${besoin} nécessaires (${#L_NOM[@]} étudiant(s) × $1 instance(s) t3.micro)." >&2
    echo "  Demande une augmentation dans Service Quotas avant la séance, ou fais passer la classe en plusieurs groupes." >&2
  else
    echo "Quota de vCPU en ${REGION} : ${quota} (besoin : ${besoin})."
  fi
}

# 3. Réglages globaux (si REGLAGES_GLOBAUX=1) et ressources partagées propres à l'atelier (lab.sh)
if [ "${REGLAGES_GLOBAUX:-0}" = "1" ]; then reglages_globaux; fi
if declare -F lab_preparer_ressources >/dev/null; then lab_preparer_ressources; fi

# 4. Un utilisateur par étudiant : etuNN-prenomnom, plafond + étiquette atelier-ns=etuNN
for i in "${!L_NOM[@]}"; do
  NS="${ESPACES[$i]}"
  ETU_USER="$(etu_utilisateur "$NS" "${L_PRENOM[$i]}" "${L_NOM[$i]}")"
  if aws iam get-user --user-name "$ETU_USER" >/dev/null 2>&1; then
    # Étudiant déjà créé (autre atelier ou relance) : plafond commun et groupe de CET atelier, mot de passe inchangé.
    aws iam put-user-permissions-boundary --user-name "$ETU_USER" --permissions-boundary "$PLAFOND_ARN"
    aws iam add-user-to-group --user-name "$ETU_USER" --group-name "$GROUP_NAME"
    echo "  ${ETU_USER} existe déjà : plafond et groupe de l'atelier ${LAB_NAME} appliqués."
    # Absent d'identifiants.csv (fichier perdu ou recréé) : on note la personne, sans mot de passe
    if [ -z "${ETU_DANS_REGISTRE[$NS]:-}" ]; then
      etu_sortie_ajouter "$OUT" "$NS" "${L_NOM[$i]}" "${L_PRENOM[$i]}" "$ETU_USER" "" "$SIGNIN_URL"
    fi
    continue
  fi
  aws iam create-user --user-name "$ETU_USER" \
    --permissions-boundary "$PLAFOND_ARN" \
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

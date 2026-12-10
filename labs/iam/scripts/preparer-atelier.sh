#!/usr/bin/env bash
# Prépare le compte AWS du professeur pour l'atelier IAM partagé.
# À lancer UNE fois, avec un profil administrateur (le tien), par ex. dans CloudShell, ou en local avec l'AWS CLI (docs/execution-locale.md).
# Lit la politique étudiante dans ../iam_policies/Atelier-IAM-Etudiant.json (chemin relatif au script).
#
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv --plan   # affiche le plan, ne crée rien
#   PROF_USER=prof-<prénom> ./preparer-atelier.sh etudiants.csv --profil sandbox   # en local : profil AWS CLI
#
# etudiants.csv : export CSV d'Excel, en-tête « nom;prenom » (détails et règles : ../../_lib/etudiants.sh).
#   Chaque étudiant garde son espace etuNN d'un atelier à l'autre tant qu'on réutilise le même identifiants.csv
#   (écrit à côté de la liste) : garde UNE liste et UN identifiants.csv pour toute la classe.
# Résultat : identifiants.csv = etu ; nom ; prenom ; utilisateur ; mot de passe temporaire ; URL.
#            Ce fichier contient des mots de passe : ne le partage pas tel quel.
set -euo pipefail

LISTE="${1:?Usage : PROF_USER=<ton-utilisateur-iam> $0 etudiants.csv [--plan] [--profil NOM]}"
PROF_USER="${PROF_USER:?Définis PROF_USER : ton nom utilisateur IAM, celui à protéger}"
REGION="eu-west-3"
POLICY_NAME="Atelier-Etudiant"
GROUP_NAME="Atelier-Etudiants"
SG_NAME="atelier-ssh"
DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../_lib/etudiants.sh
source "${DIR}/../../_lib/etudiants.sh"
etu_verifier_outils
etu_lire_options "${@:2}"   # --plan, --profil <nom>
etu_afficher_identite

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
POLICY_ARN="arn:aws:iam::${ACCOUNT_ID}:policy/${POLICY_NAME}"
SIGNIN_URL="https://${ACCOUNT_ID}.signin.aws.amazon.com/console"
echo "Compte : ${ACCOUNT_ID} — utilisateur protégé : ${PROF_USER}"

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

# 1. Politique (sert à la fois de politique du groupe et de limite des autorisations)
TMP_POLICY="$(mktemp)"
sed -e "s/ACCOUNT_ID/${ACCOUNT_ID}/g" -e "s/PROF_USER/${PROF_USER}/g" \
  "${DIR}/../iam_policies/Atelier-IAM-Etudiant.json" > "$TMP_POLICY"

if aws iam get-policy --policy-arn "$POLICY_ARN" >/dev/null 2>&1; then
  echo "Politique ${POLICY_NAME} déjà présente : nouvelle version par défaut."
  # IAM garde 5 versions max : on supprime la plus ancienne non par défaut si besoin.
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
    --description "Atelier IAM : droits des etudiants, limites a leur espace etuNN-*" \
    --policy-document "file://${TMP_POLICY}" >/dev/null
  echo "Politique ${POLICY_NAME} créée."
fi
rm -f "$TMP_POLICY"

# 2. Groupe des étudiants
aws iam get-group --group-name "$GROUP_NAME" >/dev/null 2>&1 \
  || aws iam create-group --group-name "$GROUP_NAME" >/dev/null
aws iam attach-group-policy --group-name "$GROUP_NAME" --policy-arn "$POLICY_ARN"

# 3. Réglages globaux faits par le prof (les étudiants ne peuvent pas les changer)
aws iam update-account-password-policy --minimum-password-length 14 \
  --require-uppercase-characters --require-lowercase-characters \
  --require-numbers --require-symbols --password-reuse-prevention 5 \
  --allow-users-to-change-password
echo "Politique de mots de passe appliquée (partie E)."

if [ -z "$(aws accessanalyzer list-analyzers --region "$REGION" --type ACCOUNT \
      --query 'analyzers[0].name' --output text 2>/dev/null | grep -v None)" ]; then
  aws accessanalyzer create-analyzer --region "$REGION" \
    --analyzer-name atelier-analyseur --type ACCOUNT >/dev/null
  echo "Analyseur d'accès externe créé (partie I)."
fi

# 4. Groupe de sécurité partagé pour EC2 Instance Connect (partie H)
VPC_ID="$(aws ec2 describe-vpcs --region "$REGION" --filters Name=is-default,Values=true \
  --query 'Vpcs[0].VpcId' --output text)"
SG_ID="$(aws ec2 describe-security-groups --region "$REGION" \
  --filters Name=group-name,Values="$SG_NAME" Name=vpc-id,Values="$VPC_ID" \
  --query 'SecurityGroups[0].GroupId' --output text)"
if [ "$SG_ID" = "None" ]; then
  SG_ID="$(aws ec2 create-security-group --region "$REGION" --vpc-id "$VPC_ID" \
    --group-name "$SG_NAME" --description "Atelier IAM - SSH via EC2 Instance Connect" \
    --query GroupId --output text)"
  PL_ID="$(aws ec2 describe-managed-prefix-lists --region "$REGION" \
    --filters Name=prefix-list-name,Values="com.amazonaws.${REGION}.ec2-instance-connect" \
    --query 'PrefixLists[0].PrefixListId' --output text)"
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$SG_ID" \
    --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,PrefixListIds=[{PrefixListId=${PL_ID}}]" >/dev/null
  echo "Groupe de sécurité ${SG_NAME} créé (${SG_ID})."
fi

# 5. Un utilisateur par étudiant : etuNN-prenomnom, limite + étiquette atelier-ns=etuNN
for i in "${!L_NOM[@]}"; do
  NS="${ESPACES[$i]}"
  ETU_USER="$(etu_utilisateur "$NS" "${L_PRENOM[$i]}" "${L_NOM[$i]}")"
  if aws iam get-user --user-name "$ETU_USER" >/dev/null 2>&1; then
    echo "  ${ETU_USER} existe déjà, ignoré."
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

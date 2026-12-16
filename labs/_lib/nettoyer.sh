#!/usr/bin/env bash
# shellcheck disable=SC2154
# (SC2154 : LAB_NAME est défini par atelier.sh et labs/<atelier>/lab.sh.)
#
# Logique commune de « ./atelier.sh nettoyer <atelier> [--go] [--tout] [--profil NOM] ».
# Ce fichier se SOURCE (par atelier.sh), il ne s'exécute pas seul.
# Supprime tout ce que les étudiants ont créé pendant l'atelier (tout ce qui commence par etuNN-).
# ATTENTION : le nettoyage porte sur tous les ateliers, pas seulement celui qu'on nomme : tout ce qui commence par etuNN- disparaît.
# Par défaut, garde les comptes des étudiants eux-mêmes (membres d'un groupe Atelier-<Nom>-Etudiants) pour les prochains
# ateliers. Ajoute --tout pour les supprimer aussi.
#
#   ./atelier.sh nettoyer iam            # simulation : affiche ce qui serait supprimé
#   ./atelier.sh nettoyer iam --go       # supprime pour de vrai
#   ./atelier.sh nettoyer iam --go --tout
#   ./atelier.sh nettoyer iam --profil sandbox   # en local : profil AWS CLI (se combine avec les autres options)
#
# Paramètres de l'atelier, dans labs/<atelier>/lab.sh :
#   REGIONS                      Régions où les étudiants ont pu créer des ressources (défaut : eu-west-3 us-east-1)
#   lab_nettoyer_ressources()    ressources propres à l'atelier, supprimées EN PREMIER (facultatif ; utiliser « run »)
set -uo pipefail

REGIONS="${REGIONS:-eu-west-3 us-east-1}"
PREFIX_RE='^etu[0-9][0-9]-'
GO=false; TOUT=false
while [ $# -gt 0 ]; do
  case "$1" in
    --go) GO=true ;;
    --tout) TOUT=true ;;
    --profil) export AWS_PROFILE="${2:?--profil demande un nom de profil AWS CLI}"; shift ;;
    -*) echo "Option inconnue : $1 (options : --go, --tout, --profil <nom>)" >&2; exit 2 ;;
    *) echo "Argument inattendu : $1 (le nettoyage ne prend pas de fichier ; options : --go, --tout, --profil <nom>)" >&2; exit 2 ;;
  esac
  shift
done
run() { if $GO; then "$@" >/dev/null 2>&1 || echo "    (échec : $*)"; else echo "    [simulation] $*"; fi; }

IDENTITE="$(aws sts get-caller-identity --query Arn --output text)" || {
  echo "Identifiants AWS absents ou expirés. En local : aws login --profile <nom> (voir docs/execution-locale.md)." >&2; exit 1; }
echo "Identité AWS : ${IDENTITE} — profil : ${AWS_PROFILE:-(par défaut)}"
$GO || echo "=== Mode simulation : rien n'est supprimé. Relance avec --go. ==="

# Étudiants à conserver : les membres de tous les groupes Atelier-<Nom>-Etudiants (un étudiant peut n'être que dans un autre atelier)
KEEP="$(for G in $(aws iam list-groups --output text \
          --query "Groups[?starts_with(GroupName,'Atelier-') && ends_with(GroupName,'-Etudiants')].GroupName" 2>/dev/null); do
          aws iam get-group --group-name "$G" --query 'Users[].UserName' --output text 2>/dev/null
        done | tr '\t' '\n' | sort -u)"
$TOUT && KEEP=""
# Garde-fou : sans la liste des étudiants à conserver, --go supprimerait aussi leurs comptes
if $GO && ! $TOUT && [ -z "$KEEP" ]; then
  echo "Aucun groupe Atelier-<Nom>-Etudiants avec des membres : les comptes des étudiants ne seraient pas reconnus et seraient supprimés." >&2
  echo "Lance d'abord « ./atelier.sh preparer <atelier> liste.csv », ou ajoute --tout." >&2
  exit 1
fi

# Ressources propres à l'atelier (lab.sh), à supprimer avant le nettoyage générique
if declare -F lab_nettoyer_ressources >/dev/null; then
  echo "0. Ressources propres à l'atelier ${LAB_NAME}"
  lab_nettoyer_ressources
fi

echo "1. Instances EC2 étiquetées atelier-ns"
for REGION in $REGIONS; do
  IDS="$(aws ec2 describe-instances --region "$REGION" \
    --filters Name=tag-key,Values=atelier-ns Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].InstanceId' --output text)"
  [ -n "$IDS" ] && run aws ec2 terminate-instances --region "$REGION" --instance-ids $IDS
done

echo "2. Compartiments S3 etuNN-*"
for B in $(aws s3api list-buckets --query 'Buckets[].Name' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
  # « rb --force » ne supprime que les objets courants : on supprime d'abord les versions et les marqueurs de
  # suppression (compartiment versionné, atelier S3), sans quoi le compartiment ne se supprime pas.
  for TYPE in Versions DeleteMarkers; do
    aws s3api list-object-versions --bucket "$B" --query "${TYPE}[].[Key,VersionId]" --output text 2>/dev/null \
      | while IFS=$'\t' read -r KEY VERSION; do
          [ -n "$KEY" ] && [ "$KEY" != "None" ] && run aws s3api delete-object --bucket "$B" --key "$KEY" --version-id "$VERSION"
        done
  done
  run aws s3 rb "s3://${B}" --force
done

echo "3. Rôles et profils d'instance etuNN-*"
for R in $(aws iam list-roles --query 'Roles[].RoleName' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
  for IP in $(aws iam list-instance-profiles-for-role --role-name "$R" --query 'InstanceProfiles[].InstanceProfileName' --output text); do
    run aws iam remove-role-from-instance-profile --instance-profile-name "$IP" --role-name "$R"
  done
  for P in $(aws iam list-attached-role-policies --role-name "$R" --query 'AttachedPolicies[].PolicyArn' --output text); do
    run aws iam detach-role-policy --role-name "$R" --policy-arn "$P"
  done
  for P in $(aws iam list-role-policies --role-name "$R" --query 'PolicyNames[]' --output text); do
    run aws iam delete-role-policy --role-name "$R" --policy-name "$P"
  done
  run aws iam delete-role --role-name "$R"
done
for IP in $(aws iam list-instance-profiles --query 'InstanceProfiles[].InstanceProfileName' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
  run aws iam delete-instance-profile --instance-profile-name "$IP"
done

echo "4. Utilisateurs etuNN-* créés par les étudiants"
for U in $(aws iam list-users --query 'Users[].UserName' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
  if echo "$KEEP" | grep -qx "$U"; then
    # Compte étudiant conservé : on retire seulement ses groupes etuNN-* et politiques ajoutées
    for G in $(aws iam list-groups-for-user --user-name "$U" --query 'Groups[].GroupName' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
      run aws iam remove-user-from-group --user-name "$U" --group-name "$G"
    done
    for P in $(aws iam list-attached-user-policies --user-name "$U" --query 'AttachedPolicies[].PolicyArn' --output text); do
      run aws iam detach-user-policy --user-name "$U" --policy-arn "$P"
    done
    continue
  fi
  for G in $(aws iam list-groups-for-user --user-name "$U" --query 'Groups[].GroupName' --output text); do
    run aws iam remove-user-from-group --user-name "$U" --group-name "$G"
  done
  for P in $(aws iam list-attached-user-policies --user-name "$U" --query 'AttachedPolicies[].PolicyArn' --output text); do
    run aws iam detach-user-policy --user-name "$U" --policy-arn "$P"
  done
  for P in $(aws iam list-user-policies --user-name "$U" --query 'PolicyNames[]' --output text); do
    run aws iam delete-user-policy --user-name "$U" --policy-name "$P"
  done
  for M in $(aws iam list-mfa-devices --user-name "$U" --query 'MFADevices[].SerialNumber' --output text); do
    run aws iam deactivate-mfa-device --user-name "$U" --serial-number "$M"
    run aws iam delete-virtual-mfa-device --serial-number "$M"
  done
  for K in $(aws iam list-access-keys --user-name "$U" --query 'AccessKeyMetadata[].AccessKeyId' --output text); do
    run aws iam delete-access-key --user-name "$U" --access-key-id "$K"
  done
  run aws iam delete-login-profile --user-name "$U"
  run aws iam delete-user --user-name "$U"
done

echo "5. Groupes etuNN-*"
for G in $(aws iam list-groups --query 'Groups[].GroupName' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
  for U in $(aws iam get-group --group-name "$G" --query 'Users[].UserName' --output text); do
    run aws iam remove-user-from-group --group-name "$G" --user-name "$U"
  done
  for P in $(aws iam list-attached-group-policies --group-name "$G" --query 'AttachedPolicies[].PolicyArn' --output text); do
    run aws iam detach-group-policy --group-name "$G" --policy-arn "$P"
  done
  for P in $(aws iam list-group-policies --group-name "$G" --query 'PolicyNames[]' --output text); do
    run aws iam delete-group-policy --group-name "$G" --policy-name "$P"
  done
  run aws iam delete-group --group-name "$G"
done

echo "6. Politiques gérées etuNN-*"
for ARN in $(aws iam list-policies --scope Local --query 'Policies[].Arn' --output text | tr '\t' '\n' \
             | grep -E ":policy/etu[0-9][0-9]-"); do
  for V in $(aws iam list-policy-versions --policy-arn "$ARN" --query 'Versions[?!IsDefaultVersion].VersionId' --output text); do
    run aws iam delete-policy-version --policy-arn "$ARN" --version-id "$V"
  done
  run aws iam delete-policy --policy-arn "$ARN"
done

echo "7. Dispositifs MFA virtuels etuNN-* orphelins"
for M in $(aws iam list-virtual-mfa-devices --assignment-status Unassigned --query 'VirtualMFADevices[].SerialNumber' --output text \
           | tr '\t' '\n' | grep -E ":mfa/etu[0-9][0-9]-"); do
  run aws iam delete-virtual-mfa-device --serial-number "$M"
done

echo "Terminé."

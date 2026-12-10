#!/usr/bin/env bash
# Supprime tout ce que les étudiants ont créé pendant l'atelier XXX (tout ce qui commence par etuNN-).
# ATTENTION : le nettoyage porte sur tous les ateliers, pas seulement XXX : tout ce qui commence par etuNN- disparaît.
# Par défaut, garde les comptes des étudiants eux-mêmes (membres du groupe de l'atelier) pour les prochains
# ateliers. Ajoute --tout pour les supprimer aussi.
#
#   ./nettoyer-atelier.sh            # simulation : affiche ce qui serait supprimé
#   ./nettoyer-atelier.sh --go       # supprime pour de vrai
#   ./nettoyer-atelier.sh --go --tout
#   ./nettoyer-atelier.sh --profil sandbox   # en local : profil AWS CLI (se combine avec les autres options)
set -uo pipefail

# ── Paramètres de l'atelier (à adapter) ──────────────────────────────────────────────────────────────
LAB_NAME="XXX"
REGIONS="eu-west-3 us-east-1"                       # Régions où les étudiants ont pu créer des ressources
GROUP_NAME="Atelier-${LAB_NAME}-Etudiants"          # groupe dont les membres sont conservés (sans --tout)
# ─────────────────────────────────────────────────────────────────────────────────────────────────────

PREFIX_RE='^etu[0-9][0-9]-'
GO=false; TOUT=false
while [ $# -gt 0 ]; do
  case "$1" in
    --go) GO=true ;;
    --tout) TOUT=true ;;
    --profil) export AWS_PROFILE="${2:?--profil demande un nom de profil AWS CLI}"; shift ;;
    -*) echo "Option inconnue : $1 (options : --go, --tout, --profil <nom>)" >&2; exit 2 ;;
    *) echo "Argument inattendu : $1 (nettoyer-atelier.sh ne prend pas de fichier ; options : --go, --tout, --profil <nom>)" >&2; exit 2 ;;
  esac
  shift
done
run() { if $GO; then "$@" >/dev/null 2>&1 || echo "    (échec : $*)"; else echo "    [simulation] $*"; fi; }

IDENTITE="$(aws sts get-caller-identity --query Arn --output text)" || {
  echo "Identifiants AWS absents ou expirés. En local : aws login --profile <nom> (voir docs/execution-locale.md)." >&2; exit 1; }
echo "Identité AWS : ${IDENTITE} — profil : ${AWS_PROFILE:-(par défaut)}"
$GO || echo "=== Mode simulation : rien n'est supprimé. Relance avec --go. ==="

# Ressources propres à l'atelier XXX à supprimer EN PREMIER (instances de bases, snapshots, files, fonctions…).
# À compléter. Filtrer sur la balise atelier-ns ou sur le préfixe etuNN-, jamais sur autre chose.
# Variables utiles : REGIONS, PREFIX_RE, GO. Utiliser « run <commande aws> » pour respecter la simulation.
nettoyer_ressources_atelier() {
  : # TODO-ATELIER
}

# Étudiants à conserver
KEEP="$(aws iam get-group --group-name "$GROUP_NAME" --query 'Users[].UserName' --output text 2>/dev/null | tr '\t' '\n')"
$TOUT && KEEP=""

echo "0. Ressources propres à l'atelier ${LAB_NAME}"
nettoyer_ressources_atelier

echo "1. Instances EC2 étiquetées atelier-ns"
for REGION in $REGIONS; do
  IDS="$(aws ec2 describe-instances --region "$REGION" \
    --filters Name=tag-key,Values=atelier-ns Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].InstanceId' --output text)"
  [ -n "$IDS" ] && run aws ec2 terminate-instances --region "$REGION" --instance-ids $IDS
done

echo "2. Compartiments S3 etuNN-*"
for B in $(aws s3api list-buckets --query 'Buckets[].Name' --output text | tr '\t' '\n' | grep -E "$PREFIX_RE"); do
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

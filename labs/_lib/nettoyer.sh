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
#   lab_nettoyer_partage()       ressources partagées créées par le prof, traitées EN DERNIER (facultatif ; GO et TOUT)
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

# Les boucles utilisent RG : REGION reste la Région de travail de l'atelier (fonctions de lab.sh)
# ec2_ids <région> <sous-commande> <requête> [options…] : identifiants des ressources renvoyées, un par ligne
ec2_ids() {
  local rg="$1" cmd="$2" query="$3"; shift 3
  aws ec2 "$cmd" --region "$rg" "$@" --query "$query" --output text | tr '\t' '\n' | grep -vx 'None'
}
ETIQUETE="Name=tag-key,Values=atelier-ns"

echo "1. Instances EC2 étiquetées atelier-ns"
for RG in $REGIONS; do
  IDS="$(ec2_ids "$RG" describe-instances 'Reservations[].Instances[].InstanceId' \
    --filters "$ETIQUETE" Name=instance-state-name,Values=pending,running,stopping,stopped)"
  [ -n "$IDS" ] || continue
  for ID in $IDS; do   # une protection contre la résiliation posée par un étudiant bloquerait le nettoyage
    run aws ec2 modify-instance-attribute --region "$RG" --instance-id "$ID" --no-disable-api-termination
  done
  run aws ec2 terminate-instances --region "$RG" --instance-ids $IDS
  # Volumes, groupes de sécurité et sous-réseaux ne se libèrent qu'une fois les instances résiliées
  if $GO; then
    aws ec2 wait instance-terminated --region "$RG" --instance-ids $IDS \
      || echo "    (instances pas encore résiliées : relance le nettoyage)"
  fi
done

echo "2. Journaux de flux, images, instantanés, volumes et paires de clés étiquetés atelier-ns"
for RG in $REGIONS; do
  for ID in $(ec2_ids "$RG" describe-flow-logs 'FlowLogs[].FlowLogId' --filter "$ETIQUETE"); do
    run aws ec2 delete-flow-logs --region "$RG" --flow-log-ids "$ID"
  done
  # Les instantanés d'une image sont relevés AVANT son désenregistrement (ils ne sont pas toujours étiquetés)
  SNAPS="$( { ec2_ids "$RG" describe-images 'Images[].BlockDeviceMappings[].Ebs.SnapshotId' --owners self --filters "$ETIQUETE"
              ec2_ids "$RG" describe-snapshots 'Snapshots[].SnapshotId' --owner-ids self --filters "$ETIQUETE"; } | sort -u )"
  for ID in $(ec2_ids "$RG" describe-images 'Images[].ImageId' --owners self --filters "$ETIQUETE"); do
    run aws ec2 deregister-image --region "$RG" --image-id "$ID"
  done
  for ID in $SNAPS; do run aws ec2 delete-snapshot --region "$RG" --snapshot-id "$ID"; done
  for ID in $(ec2_ids "$RG" describe-volumes 'Volumes[].VolumeId' --filters "$ETIQUETE" Name=status,Values=available); do
    run aws ec2 delete-volume --region "$RG" --volume-id "$ID"
  done
  for ID in $(ec2_ids "$RG" describe-key-pairs 'KeyPairs[].KeyPairId' --filters "$ETIQUETE"); do
    run aws ec2 delete-key-pair --region "$RG" --key-pair-id "$ID"
  done
done

echo "3. Réseau étiqueté atelier-ns : groupes de sécurité, sous-réseaux, tables de routage, ACL"
for RG in $REGIONS; do
  SGS="$(ec2_ids "$RG" describe-security-groups 'SecurityGroups[].GroupId' --filters "$ETIQUETE")"
  # On retire d'abord toutes les règles : deux groupes qui se référencent ne se supprimeraient pas
  for ID in $SGS; do
    for SENS in ingress egress; do
      case "$SENS" in ingress) FILTRE='SecurityGroupRules[?!IsEgress].SecurityGroupRuleId' ;;
                      egress)  FILTRE='SecurityGroupRules[?IsEgress].SecurityGroupRuleId' ;; esac
      REGLES="$(ec2_ids "$RG" describe-security-group-rules "$FILTRE" --filters Name=group-id,Values="$ID")"
      [ -n "$REGLES" ] && run aws ec2 "revoke-security-group-${SENS}" --region "$RG" --group-id "$ID" --security-group-rule-ids $REGLES
    done
  done
  for ID in $SGS; do run aws ec2 delete-security-group --region "$RG" --group-id "$ID"; done
  for ID in $(ec2_ids "$RG" describe-subnets 'Subnets[].SubnetId' --filters "$ETIQUETE"); do
    run aws ec2 delete-subnet --region "$RG" --subnet-id "$ID"
  done
  for ID in $(ec2_ids "$RG" describe-route-tables 'RouteTables[].RouteTableId' --filters "$ETIQUETE"); do
    run aws ec2 delete-route-table --region "$RG" --route-table-id "$ID"
  done
  for ID in $(ec2_ids "$RG" describe-network-acls 'NetworkAcls[].NetworkAclId' --filters "$ETIQUETE"); do
    run aws ec2 delete-network-acl --region "$RG" --network-acl-id "$ID"
  done
done

echo "4. Groupes de journaux /etuNN/…"
for RG in $REGIONS; do
  for G in $(aws logs describe-log-groups --region "$RG" --log-group-name-prefix /etu \
               --query 'logGroups[].logGroupName' --output text | tr '\t' '\n' | grep -E '^/etu[0-9][0-9]/'); do
    run aws logs delete-log-group --region "$RG" --log-group-name "$G"
  done
done

echo "5. Compartiments S3 etuNN-*"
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

echo "6. Rôles et profils d'instance etuNN-*"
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

echo "7. Utilisateurs etuNN-* créés par les étudiants"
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

echo "8. Groupes etuNN-*"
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

echo "9. Politiques gérées etuNN-*"
for ARN in $(aws iam list-policies --scope Local --query 'Policies[].Arn' --output text | tr '\t' '\n' \
             | grep -E ":policy/etu[0-9][0-9]-"); do
  for V in $(aws iam list-policy-versions --policy-arn "$ARN" --query 'Versions[?!IsDefaultVersion].VersionId' --output text); do
    run aws iam delete-policy-version --policy-arn "$ARN" --version-id "$V"
  done
  run aws iam delete-policy --policy-arn "$ARN"
done

echo "10. Dispositifs MFA virtuels etuNN-* orphelins"
for M in $(aws iam list-virtual-mfa-devices --assignment-status Unassigned --query 'VirtualMFADevices[].SerialNumber' --output text \
           | tr '\t' '\n' | grep -E ":mfa/etu[0-9][0-9]-"); do
  run aws iam delete-virtual-mfa-device --serial-number "$M"
done

# Ressources partagées de l'atelier (lab.sh), après tout le reste
if declare -F lab_nettoyer_partage >/dev/null; then
  echo "11. Ressources partagées de l'atelier ${LAB_NAME}"
  lab_nettoyer_partage
fi

echo "Terminé."

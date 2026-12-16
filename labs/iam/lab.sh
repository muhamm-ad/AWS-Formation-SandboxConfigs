#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# (SC2034 : ces variables sont lues par labs/_lib/*.sh ; SC2154 : REGION vient d'atelier.sh.)
#
# Paramètres de l'atelier IAM, lus par « ./atelier.sh preparer iam … » et « ./atelier.sh nettoyer iam … ».
# Ce fichier est sourcé, pas exécuté : il définit des variables et des fonctions. Politique étudiante :
# iam_policies/Atelier-IAM-Etudiant.json ; la logique commune est dans labs/_lib/ (docs/ajouter-un-atelier.md).

LAB_NAME="IAM"                                 # politique Atelier-IAM-Etudiant, groupe Atelier-IAM-Etudiants
REGION="eu-west-3"                             # Région de travail
REGIONS="eu-west-3 us-east-1"                  # nettoyage : Régions où les étudiants ont pu créer des ressources
# L'énoncé suppose la politique de mots de passe (partie E) et l'analyseur d'accès (partie I) : appliqués à chaque préparation.
REGLAGES_GLOBAUX="${REGLAGES_GLOBAUX:-1}"

# Groupe de sécurité partagé pour EC2 Instance Connect (partie H)
lab_preparer_ressources() {
  local sg_name="atelier-ssh" vpc_id sg_id pl_id
  vpc_id="$(aws ec2 describe-vpcs --region "$REGION" --filters Name=is-default,Values=true \
    --query 'Vpcs[0].VpcId' --output text)"
  sg_id="$(aws ec2 describe-security-groups --region "$REGION" \
    --filters Name=group-name,Values="$sg_name" Name=vpc-id,Values="$vpc_id" \
    --query 'SecurityGroups[0].GroupId' --output text)"
  if [ "$sg_id" = "None" ]; then
    sg_id="$(aws ec2 create-security-group --region "$REGION" --vpc-id "$vpc_id" \
      --group-name "$sg_name" --description "Atelier IAM - SSH via EC2 Instance Connect" \
      --query GroupId --output text)"
    pl_id="$(aws ec2 describe-managed-prefix-lists --region "$REGION" \
      --filters Name=prefix-list-name,Values="com.amazonaws.${REGION}.ec2-instance-connect" \
      --query 'PrefixLists[0].PrefixListId' --output text)"
    aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$sg_id" \
      --ip-permissions "IpProtocol=tcp,FromPort=22,ToPort=22,PrefixListIds=[{PrefixListId=${pl_id}}]" >/dev/null
    echo "Groupe de sécurité ${sg_name} créé (${sg_id})."
  fi
}

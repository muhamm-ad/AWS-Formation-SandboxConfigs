#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# (SC2034 : ces variables sont lues par labs/_lib/*.sh ; SC2154 : REGION vient d'atelier.sh.)
#
# Paramètres de l'atelier EC2, lus par « ./atelier.sh preparer ec2 … » et « ./atelier.sh nettoyer ec2 … ».
# Ce fichier est sourcé, pas exécuté : il définit des variables et des fonctions. Politique étudiante :
# iam_policies/Atelier-EC2-Etudiant.json ; la logique commune est dans labs/_lib/ (docs/ajouter-un-atelier.md).

LAB_NAME="EC2"                                 # politique Atelier-EC2-Etudiant, groupe Atelier-EC2-Etudiants
REGION="eu-west-3"                             # Région de travail de l'atelier
REGIONS="eu-west-3 us-east-1"                  # nettoyage : Régions où les étudiants ont pu créer des ressources

# L'atelier utilise le VPC par défaut de la Région. La politique n'autorise un étudiant à créer un groupe de sécurité
# que dans un VPC balisé atelier-partage=oui : on pose cette balise sur le VPC par défaut.
lab_preparer_ressources() {
  local vpc
  vpc="$(aws ec2 describe-vpcs --region "$REGION" --filters Name=is-default,Values=true \
    --query 'Vpcs[0].VpcId' --output text)"
  if [ "$vpc" = "None" ]; then
    echo "Pas de VPC par défaut en ${REGION} : recrée-le (console VPC, « Actions », « Créer un VPC par défaut »)." >&2
    return 1
  fi
  aws ec2 create-tags --region "$REGION" --resources "$vpc" --tags Key=atelier-partage,Value=oui
  echo "VPC par défaut (${vpc}) ouvert aux groupes de sécurité des étudiants."
  verifier_vcpu 2                              # web-01 et web-02 en même temps (parties G et H)
}

# Pas de ressource partagée à supprimer : le nettoyage générique s'occupe des instances, images, instantanés, volumes,
# groupes de sécurité, paires de clés et rôles des étudiants (balise atelier-ns ou préfixe etuNN-).

#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# (SC2034 : ces variables sont lues par labs/_lib/*.sh ; SC2154 : REGION et ACCOUNT_ID viennent d'atelier.sh et preparer.sh.)
#
# Paramètres de l'atelier S3, lus par « ./atelier.sh preparer s3 … » et « ./atelier.sh nettoyer s3 … ».
# Ce fichier est sourcé, pas exécuté : il définit des variables et des fonctions. Politique étudiante :
# iam_policies/Atelier-S3-Etudiant.json ; la logique commune est dans labs/_lib/ (docs/ajouter-un-atelier.md).

LAB_NAME="S3"                                  # nom AWS : politique Atelier-S3-Etudiant, groupe Atelier-S3-Etudiants
REGION="eu-west-3"                             # Région de travail de l'atelier
REGIONS="eu-west-3 us-east-1"                  # nettoyage : Régions où les étudiants ont pu créer des ressources
# La partie G suppose l'analyseur d'accès « atelier-analyseur » : l'atelier IAM le crée déjà ; sinon
# REGLAGES_GLOBAUX=1 ./atelier.sh preparer s3 … (applique aussi la politique de mots de passe).

# Pas de ressource partagée à créer. On vérifie seulement le blocage de l'accès public S3 du compte : la partie F (site Web
# public) échoue tant que BlockPublicPolicy ou RestrictPublicBuckets est actif. On ne change JAMAIS ce réglage ici :
# c'est une décision du prof (voir README.md, « Réglage du compte pour la partie F »).
lab_preparer_ressources() {
  local bpa
  if bpa="$(aws s3control get-public-access-block --account-id "$ACCOUNT_ID" \
      --query 'PublicAccessBlockConfiguration.[BlockPublicPolicy,RestrictPublicBuckets]' --output text 2>&1)"; then
    case "$bpa" in
      *True*) echo "ATTENTION : le blocage de l'accès public du compte bloque la partie F (site Web public) :" >&2
              echo "  BlockPublicPolicy / RestrictPublicBuckets = ${bpa}. Réglage du prof : labs/s3/README.md, « Réglage du compte pour la partie F »." >&2 ;;
      *) echo "Blocage de l'accès public du compte : les politiques de compartiment publiques sont permises (partie F possible)." ;;
    esac
  elif grep -q NoSuchPublicAccessBlockConfiguration <<< "$bpa"; then
    echo "Aucun blocage de l'accès public au niveau du compte (partie F possible, mais voir docs/sandbox-setup.md, § 6)."
  else
    echo "Blocage de l'accès public du compte : lecture impossible (${bpa}). Vérifie-le avant la partie F." >&2
  fi
}

# Pas de ressource propre à l'atelier à supprimer en premier : le nettoyage générique vide les compartiments etuNN-*,
# versions et marqueurs de suppression compris (partie C), puis les supprime.

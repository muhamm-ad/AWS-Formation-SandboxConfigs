#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154
# (SC2034 : ces variables sont lues par labs/_lib/*.sh ; SC2154 : REGION et ACCOUNT_ID viennent d'atelier.sh et preparer.sh.)
#
# Paramètres de l'atelier XXX, lus par « ./atelier.sh preparer xxx … » et « ./atelier.sh nettoyer xxx … ».
# Ce fichier est sourcé, pas exécuté : il définit des variables et, si besoin, des fonctions. Supprime les fonctions
# dont l'atelier n'a pas besoin. La logique commune est dans labs/_lib/ (docs/ajouter-un-atelier.md).

LAB_NAME="XXX"                                 # nom AWS : politique Atelier-XXX-Etudiant, groupe Atelier-XXX-Etudiants
REGION="eu-west-3"                             # Région de travail de l'atelier
REGIONS="eu-west-3 us-east-1"                  # nettoyage : Régions où les étudiants ont pu créer des ressources
# REGLAGES_GLOBAUX=1                           # politique de mots de passe + analyseur d'accès : une fois pour le compte
#                                              # (l'atelier IAM les applique déjà ; ou : REGLAGES_GLOBAUX=1 ./atelier.sh preparer …)

# Ressources partagées propres à l'atelier XXX (groupe de sécurité, compartiment de ressources, VPC…), créées par le prof.
# Doit être idempotent (vérifier l'existence avant de créer). Variables utiles : REGION, ACCOUNT_ID, LAB_NAME.
# Les noms partagés commencent par « atelier- » (minuscules) ou « Atelier- » (IAM) : ce préfixe est protégé.
lab_preparer_ressources() {
  : # TODO-ATELIER
}

# Ressources propres à l'atelier XXX à supprimer EN PREMIER (instances de bases, snapshots, files, fonctions…).
# Filtrer sur la balise atelier-ns ou sur le préfixe etuNN-, jamais sur autre chose.
# Variables utiles : REGIONS, PREFIX_RE, GO. Utiliser « run <commande aws> » pour respecter la simulation.
lab_nettoyer_ressources() {
  : # TODO-ATELIER
}

# Ressources PARTAGÉES créées par le prof, à supprimer EN DERNIER (facultatif : décommente si l'atelier en a).
# Variables utiles : REGION, GO, TOUT. Ce qui est facturé à l'heure part toujours ; le reste seulement si TOUT vaut true.
# lab_nettoyer_partage() {
#   :
# }
#
# Atelier qui lance des instances : dans lab_preparer_ressources, « verifier_vcpu <instances par étudiant> » avertit si le
# quota de vCPU du compte est insuffisant pour la classe.

#!/usr/bin/env bash
# Point d'entrée unique pour tous les ateliers : une seule logique, un petit fichier labs/<atelier>/lab.sh par atelier.
#
#   PROF_USER=prof-<prénom> ./atelier.sh preparer <atelier> etudiants.csv [--plan] [--profil NOM]
#   ./atelier.sh nettoyer <atelier> [--go] [--tout] [--profil NOM]
#   ./atelier.sh liste                      # ateliers disponibles
#
# Exemples :
#   PROF_USER=prof-awa ./atelier.sh preparer iam ~/classe/etudiants.csv --plan
#   ./atelier.sh nettoyer iam --go --profil sandbox
#
# Fonctionnement : lab.sh définit le nom de l'atelier (LAB_NAME), sa Région et, si besoin, des fonctions
# propres à l'atelier ; labs/_lib/preparer.sh et labs/_lib/nettoyer.sh font le reste (docs/ajouter-un-atelier.md).
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"

ateliers_disponibles() {
  local f d sep=""
  for f in "${ROOT}"/labs/*/lab.sh; do
    [ -e "$f" ] || continue
    d="$(basename "$(dirname "$f")")"
    case "$d" in _*) continue ;; esac
    printf '%s%s' "$sep" "$d"; sep=" "
  done
}
aide() {
  echo "Usage :"
  echo "  PROF_USER=prof-<prénom> $0 preparer <atelier> etudiants.csv [--plan] [--profil NOM]"
  echo "  $0 nettoyer <atelier> [--go] [--tout] [--profil NOM]"
  echo "  $0 liste"
  echo "Ateliers disponibles : $(ateliers_disponibles)"
}

ACTION="${1:-}"
case "$ACTION" in
  liste) ateliers_disponibles; echo; exit 0 ;;
  -h|--help|help) aide; exit 0 ;;
  preparer|nettoyer) ;;
  "") aide >&2; exit 2 ;;
  *) echo "Action inconnue : ${ACTION} (actions : preparer, nettoyer, liste)." >&2; aide >&2; exit 2 ;;
esac

LAB="${2:-}"
if [ -z "$LAB" ]; then
  echo "Il manque le nom de l'atelier (ateliers disponibles : $(ateliers_disponibles))." >&2
  exit 2
fi
if ! [[ "$LAB" =~ ^[a-z][a-z0-9-]*$ ]] || [ ! -f "${ROOT}/labs/${LAB}/lab.sh" ]; then
  echo "Atelier inconnu : ${LAB} (ateliers disponibles : $(ateliers_disponibles))." >&2
  exit 2
fi
shift 2

LAB_DIR="${ROOT}/labs/${LAB}"
# shellcheck source=/dev/null
source "${LAB_DIR}/lab.sh"
LAB_NAME="${LAB_NAME:?${LAB_DIR}/lab.sh doit définir LAB_NAME}"
REGION="${REGION:-eu-west-3}"

case "$ACTION" in
  preparer)
    # shellcheck source=labs/_lib/preparer.sh
    source "${ROOT}/labs/_lib/preparer.sh" "$@" ;;
  nettoyer)
    # shellcheck source=labs/_lib/nettoyer.sh
    source "${ROOT}/labs/_lib/nettoyer.sh" "$@" ;;
esac

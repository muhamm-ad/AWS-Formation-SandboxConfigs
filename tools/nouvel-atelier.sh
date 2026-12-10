#!/usr/bin/env bash
# Crée un nouvel atelier à partir du gabarit labs/_template.
#
#   tools/nouvel-atelier.sh <dossier> <Nom>
#   tools/nouvel-atelier.sh s3 S3          -> labs/s3/ (Atelier-S3-Etudiant.json…)
#   tools/nouvel-atelier.sh rds RDS
#
# <dossier> : minuscules, chiffres et tirets (remplace le jeton « xxx »).
# <Nom>     : lettres et chiffres uniquement, sans tiret ni espace (remplace le jeton « XXX ») ;
#             il sert dans les noms AWS (politique, groupe) et dans les Sid, qui doivent être alphanumériques.
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "Usage : $0 <dossier> <Nom>   (ex. : $0 s3 S3)" >&2
  exit 2
fi
DOSSIER="$1"
NOM="$2"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${ROOT}/labs/_template"
DST="${ROOT}/labs/${DOSSIER}"

[[ "$DOSSIER" =~ ^[a-z][a-z0-9-]*$ ]] || { echo "<dossier> invalide : minuscules, chiffres et tirets (ex. s3, ec2, rds)." >&2; exit 2; }
[[ "$NOM" =~ ^[A-Za-z0-9]+$ ]] || { echo "<Nom> invalide : lettres et chiffres uniquement (ex. S3, EC2, Lambda)." >&2; exit 2; }
[ "$DOSSIER" != "_template" ] || { echo "Nom réservé." >&2; exit 2; }
[ ! -e "$DST" ] || { echo "labs/${DOSSIER} existe déjà : rien n'est écrasé." >&2; exit 1; }

cp -R "$SRC" "$DST"

# Renommer les fichiers contenant XXX (Atelier-XXX-Etudiant.json…)
find "$DST" -depth -name '*XXX*' | while IFS= read -r f; do
  mv "$f" "$(dirname "$f")/$(basename "$f" | sed "s/XXX/${NOM}/g")"
done

# Remplacer les jetons dans le contenu des fichiers texte
find "$DST" -type f \( -name '*.md' -o -name '*.json' -o -name '*.sh' -o -name '*.txt' \) | while IFS= read -r f; do
  tmp="$(mktemp)"
  sed -e "s/XXX/${NOM}/g" -e "s/xxx/${DOSSIER}/g" "$f" > "$tmp"
  cat "$tmp" > "$f"      # conserve les droits d'exécution du fichier d'origine
  rm -f "$tmp"
done

echo "Atelier créé : labs/${DOSSIER}/ (nom AWS : ${NOM})"
echo
echo "À faire ensuite (détails : docs/ajouter-un-atelier.md) :"
echo "  1. Remplir les « TODO-ATELIER » :  grep -rn 'TODO-ATELIER' labs/${DOSSIER}"
echo "  2. Écrire la politique étudiante, l'énoncé et le README de l'atelier"
echo "     (service nouveau pour le sandbox ? l'ajouter à organization/scp/SandboxServices.json)"
echo "  3. Ajouter les types de ressources de l'atelier à organization/tag-policies/AtelierTags.json"
echo "  4. Lancer :  make check"

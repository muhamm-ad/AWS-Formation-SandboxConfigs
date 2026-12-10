#!/usr/bin/env bash
# (Optionnel) Valide les politiques avec IAM Access Analyzer : `make validate-aws`.
# Nécessite l'AWS CLI v2 et des identifiants AWS valides ; ne crée aucune ressource, n'a pas besoin d'analyseur.
# Les politiques du gabarit (labs/_template) sont ignorées : elles contiennent des actions factices.
#
#   AWS_REGION=eu-west-3 tools/validate-aws.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

REGION="${AWS_REGION:-eu-west-3}"
command -v aws >/dev/null 2>&1 || { echo "AWS CLI introuvable." >&2; exit 2; }
command -v jq  >/dev/null 2>&1 || { echo "jq introuvable." >&2; exit 2; }
aws sts get-caller-identity >/dev/null 2>&1 || { echo "Identifiants AWS invalides ou absents." >&2; exit 2; }

PROF64="$(printf 'x%.0s' $(seq 1 64))"
ERRORS=0

validate() { # fichier type
  local tmp out n
  tmp="$(mktemp)"
  sed -e 's/ACCOUNT_ID/123456789012/g' -e "s/PROF_USER/${PROF64}/g" "$1" > "$tmp"
  if ! out="$(aws accessanalyzer validate-policy --region "$REGION" --policy-type "$2" \
        --policy-document "file://${tmp}" --output json 2>&1)"; then
    echo "  ✗ $1 : appel refusé ou en erreur"; echo "$out" | sed 's/^/      /'; ERRORS=$((ERRORS + 1)); rm -f "$tmp"; return
  fi
  rm -f "$tmp"
  n="$(echo "$out" | jq '.findings | length')"
  if [ "$n" -eq 0 ]; then echo "  ✓ $1 : aucun constat"; return; fi
  echo "  $1 : $n constat(s)"
  echo "$out" | jq -r '.findings[] | "      [\(.findingType)] \(.issueCode) : \(.findingDetails)"'
  [ "$(echo "$out" | jq '[.findings[] | select(.findingType == "ERROR")] | length')" -gt 0 ] && ERRORS=$((ERRORS + 1))
}

echo "SCP (SERVICE_CONTROL_POLICY)"
for f in organization/scp/*.json; do
  [ -f "$f" ] && validate "$f" SERVICE_CONTROL_POLICY
done
echo "Politiques IAM (IDENTITY_POLICY)"
for f in labs/*/iam_policies/*.json; do
  case "$f" in labs/_template/*) continue ;; esac
  [ -f "$f" ] && validate "$f" IDENTITY_POLICY
done

echo
[ "$ERRORS" -eq 0 ] && echo "Aucune erreur (les avertissements et suggestions sont à lire)." || { echo "$ERRORS fichier(s) avec erreur."; exit 1; }

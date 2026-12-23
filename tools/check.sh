#!/usr/bin/env bash
# Contrôles automatiques du dépôt : `make check` (ou tools/check.sh).
# Dépendances : bash, jq, git (facultatif). shellcheck est recommandé : CHECK_STRICT=1 le rend obligatoire (CI).
#
# Limites AWS vérifiées :
#   - SCP : 5 120 caractères (JSON minifié)
#   - tag policy : 10 000 caractères
#   - politique IAM gérée (aussi utilisée comme limite des autorisations) : 6 144 caractères sans espaces,
#     après remplacement des placeholders ACCOUNT_ID (12 chiffres) et PROF_USER (64 caractères, le pire cas)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

SCP_MAX=5120
TAG_MAX=10000
IAM_MAX=6144
STRICT="${CHECK_STRICT:-0}"
ERRORS=0
WARNINGS=0

ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$*"; ERRORS=$((ERRORS + 1)); }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; WARNINGS=$((WARNINGS + 1)); }
SECTION_START=0
section() { SECTION_START=$ERRORS; printf '\n\033[1m%s\033[0m\n' "$*"; }
# Affiche « ✓ message » seulement si la section courante n'a produit aucune erreur
section_ok() { [ "$ERRORS" -eq "$SECTION_START" ] && ok "$*"; return 0; }

command -v jq >/dev/null 2>&1 || { echo "jq est requis (apt install jq / brew install jq)." >&2; exit 2; }

# Fichiers du dépôt, hors fichiers ignorés par Git
if git rev-parse --git-dir >/dev/null 2>&1; then
  FILES="$(git ls-files -co --exclude-standard | while IFS= read -r f; do [ -f "$f" ] && echo "$f"; done)"
else
  FILES="$(find . -type f -not -path './.git/*' | sed 's|^\./||')"
fi
list() { printf '%s\n' "$FILES" | grep -E "$1" || true; }

PROF64="$(printf 'x%.0s' $(seq 1 64))"
# JSON minifié d'un fichier, placeholders remplacés
minified() { sed -e 's/ACCOUNT_ID/123456789012/g' -e "s/PROF_USER/${PROF64}/g" "$1" | jq -c . | tr -d '\n'; }

# ---------------------------------------------------------------------------------------------
section "1. JSON valide"
JSON_FILES="$(list '\.json$')"
for f in $JSON_FILES; do
  if jq empty "$f" 2>/dev/null; then :; else fail "$f : JSON invalide"; fi
done
section_ok "$(printf '%s\n' "$JSON_FILES" | grep -c .) fichiers JSON valides"

# ---------------------------------------------------------------------------------------------
section "2. Taille des politiques"
check_size() { # fichier limite libellé
  local n; n="$(minified "$1" | wc -c)"
  if [ "$n" -le "$2" ]; then ok "$1 : $n / $2 ($3)"; else fail "$1 : $n / $2 caractères : trop grand ($3)"; fi
}
for f in $(list '^organization/scp/[^/]+\.json$'); do jq empty "$f" 2>/dev/null && check_size "$f" "$SCP_MAX" "SCP"; done
for f in $(list '^organization/tag-policies/[^/]+\.json$');         do jq empty "$f" 2>/dev/null && check_size "$f" "$TAG_MAX" "tag policy"; done
for f in $(list '^labs/[^/]+/iam_policies/[^/]+\.json$');                    do jq empty "$f" 2>/dev/null && check_size "$f" "$IAM_MAX" "politique IAM / limite"; done
# Plafond commun (limite des étudiants) = fusion des politiques de tous les ateliers : labs/_lib/plafond.sh
# shellcheck source=../labs/_lib/plafond.sh
source labs/_lib/plafond.sh
PL="$(plafond_construire "$PWD" 123456789012 "$PROF64" | plafond_taille)"
if [ "$PL" -le "$PLAFOND_MAX" ]; then ok "plafond fusionné ($(plafond_sources "$PWD" | wc -l | tr -d ' ') atelier(s)) : $PL / $PLAFOND_MAX ($PLAFOND_NAME)"
else fail "plafond fusionné : $PL / $PLAFOND_MAX caractères : trop grand ($PLAFOND_NAME) ; écrire un iam_policies/Plafond-<Nom>.json réduit pour l'atelier le plus gros"; fi
# Un Plafond-<Nom>.json doit couvrir les actions de la politique de son atelier (noms d'actions seulement, pas Resource
# ni Condition) : un oubli bloquerait les étudiants.
actions() { jq -r '.Statement[] | select(.Effect == "Allow") | .Action | if type == "array" then .[] else . end' "$1"; }
for f in $(list '^labs/[^/]+/iam_policies/Plafond-[^/]+\.json$'); do
  nom="${f##*/Plafond-}"; pol="${f%/*}/Atelier-${nom%.json}-Etudiant.json"; manque=""
  mapfile -t motifs < <(actions "$f")
  while IFS= read -r a; do
    couvert=""
    # shellcheck disable=SC2053  # à droite, un motif IAM avec « * »
    for m in "${motifs[@]}"; do [[ "$a" == $m ]] && { couvert=1; break; }; done
    [ -n "$couvert" ] || manque="$manque $a"
  done < <(actions "$pol")
  [ -z "$manque" ] || fail "$f : actions de ${pol##*/} absentes du plafond :$manque"
done
# Un atelier neuf (gabarit) doit encore tenir dans le plafond avec les ateliers existants
mapfile -t PL_SRC < <(plafond_sources "$PWD")
PLT="$(plafond_construire "$PWD" 123456789012 "$PROF64" "${PL_SRC[@]}" labs/_template/iam_policies/Atelier-XXX-Etudiant.json | plafond_taille)"
[ "$PLT" -le "$PLAFOND_MAX" ] || warn "plafond : un nouvel atelier tiré du gabarit le porterait à $PLT / $PLAFOND_MAX : prévoir un Plafond-<Nom>.json réduit"

# ---------------------------------------------------------------------------------------------
section "3. Conventions des politiques"
for f in $(list '^(organization/scp|labs/[^/]+/iam_policies)/[^/]+\.json$'); do
  jq empty "$f" 2>/dev/null || continue
  [ "$(jq -r '.Version' "$f")" = "2012-10-17" ] || fail "$f : Version doit être 2012-10-17"
  case "$f" in labs/*/iam_policies/*)
    # La limite exigée à la création d'un utilisateur ou d'un rôle est toujours le plafond commun
    jq -e '[.. | objects | select(has("iam:PermissionsBoundary")) | ."iam:PermissionsBoundary"]
           | all(. == "arn:aws:iam::ACCOUNT_ID:policy/Atelier-Plafond")' "$f" >/dev/null \
      || fail "$f : iam:PermissionsBoundary doit valoir arn:aws:iam::ACCOUNT_ID:policy/Atelier-Plafond" ;;
  esac
  jq -e '[.Statement[] | has("Sid")] | all' "$f" >/dev/null || fail "$f : chaque instruction doit avoir un Sid"
  jq -e '[.Statement[].Sid // empty] | (length == (unique | length))' "$f" >/dev/null || fail "$f : Sid en double"
  jq -e '[.Statement[].Sid // empty] | all(test("^[A-Za-z0-9]+$"))' "$f" >/dev/null || fail "$f : un Sid n'est pas alphanumérique"
  # Opérateurs ARN pour les clés ARN (pas StringLike / StringEquals)
  if jq -e '[.Statement[].Condition // {} | to_entries[]
             | select(.key | test("^(ForAnyValue:|ForAllValues:)?String(Not)?(Equals|Like)(IgnoreCase)?(IfExists)?$"))
             | .value | keys[] | select(test("[Aa]rn$"))] | length > 0' "$f" >/dev/null; then
    fail "$f : condition sur un ARN avec un opérateur String* : utiliser ArnLike / ArnNotLike"
  fi
done
for f in $(list '^organization/scp/[^/]+\.json$'); do
  jq empty "$f" 2>/dev/null || continue
  jq -e '[.Statement[] | has("Principal")] | any' "$f" >/dev/null && fail "$f : une SCP ne peut pas contenir Principal"
done
section_ok "Version, Sid uniques et alphanumériques, opérateurs ARN, pas de Principal dans les SCP"

# ---------------------------------------------------------------------------------------------
section "4. Scripts bash"
SH_FILES="$(list '\.sh$')"
for f in $SH_FILES; do
  bash -n "$f" 2>/dev/null || fail "$f : erreur de syntaxe bash"
  case "$f" in
    labs/_lib/*|labs/*/lab.sh) ;;   # bibliothèque et paramètres d'atelier : sourcés, pas exécutés
    *) [ -x "$f" ] || fail "$f : non exécutable (chmod +x)" ;;
  esac
done
if command -v shellcheck >/dev/null 2>&1; then
  # -S warning : les remarques de style/info (ex. découpage volontaire d'une liste d'ID) ne bloquent pas
  if shellcheck -x -S warning $SH_FILES; then ok "shellcheck : $(printf '%s\n' "$SH_FILES" | grep -c .) scripts sans avertissement"; else fail "shellcheck a signalé des problèmes"; fi
elif [ "$STRICT" = "1" ]; then
  fail "shellcheck est requis (CHECK_STRICT=1)"
else
  warn "shellcheck absent : contrôle ignoré (apt install shellcheck)"
fi

# ---------------------------------------------------------------------------------------------
section "5. Structure des ateliers"
for need in _lib/etudiants.sh _lib/etudiants.exemple.csv _lib/preparer.sh _lib/nettoyer.sh; do
  [ -f "labs/$need" ] || fail "labs/$need : fichier manquant (bibliothèque partagée des scripts)"
done
[ -x atelier.sh ] || fail "atelier.sh : point d'entrée manquant ou non exécutable"
NB_LABS=0
for d in labs/*/; do
  d="${d%/}"
  [ "$d" = "labs/_lib" ] && continue
  NB_LABS=$((NB_LABS + 1))
  for need in README.md enonce/enonce.md lab.sh; do
    [ -f "$d/$need" ] || fail "$d : fichier manquant : $need"
  done
  ls "$d"/scripts/*.sh >/dev/null 2>&1 && fail "$d : scripts/ n'est plus utilisé : la logique est dans labs/_lib/, les paramètres dans $d/lab.sh"
  if [ -f "$d/lab.sh" ]; then
    # Le nom d'atelier de lab.sh doit correspondre à la politique étudiante : Atelier-<LAB_NAME>-Etudiant.json
    LN="$(bash -c 'LAB_NAME=""; source "$1" >/dev/null 2>&1; printf "%s" "$LAB_NAME"' _ "$d/lab.sh")"
    if [[ ! "$LN" =~ ^[A-Za-z0-9]+$ ]]; then fail "$d/lab.sh : LAB_NAME absent ou invalide (lettres et chiffres uniquement)"
    else [ -f "$d/iam_policies/Atelier-${LN}-Etudiant.json" ] || fail "$d : iam_policies/Atelier-${LN}-Etudiant.json manquant (LAB_NAME=${LN} dans lab.sh)"; fi
  fi
  [ ! -e "$d/scp" ] || fail "$d : scp/ n'est plus utilisé : les services vont dans organization/scp/SandboxServices.json"
  ls "$d"/iam_policies/*.json >/dev/null 2>&1 || fail "$d : aucune politique étudiante dans iam_policies/"
  case "$d" in
    labs/_template) ;;
    *)
      if grep -rIn 'TODO-ATELIER' "$d" >/dev/null 2>&1; then warn "$d : $(grep -rIn 'TODO-ATELIER' "$d" | wc -l) « TODO-ATELIER » restants"; fi
      if grep -rIn 'XXX' "$d" >/dev/null 2>&1; then fail "$d : le jeton XXX du gabarit est encore présent"; fi ;;
  esac
done
section_ok "${NB_LABS} dossiers d'atelier conformes (gabarit compris)"

# ---------------------------------------------------------------------------------------------
section "6. Liens relatifs des fichiers Markdown"
for f in $(list '\.md$'); do
  dir="$(dirname "$f")"
  # Hors blocs de code et hors extraits `en ligne`
  for target in $(awk '/^```/{c=!c; next} !c' "$f" | sed 's/`[^`]*`//g' | grep -oE '\]\([^)[:space:]]+\)' | sed -e 's/^](//' -e 's/)$//'); do
    case "$target" in http://*|https://*|mailto:*|\#*) continue ;; esac
    path="${target%%#*}"
    [ -z "$path" ] && continue
    [ -e "$dir/$path" ] || { fail "$f : lien cassé : $target"; }
  done
done
section_ok "tous les liens relatifs existent"

# ---------------------------------------------------------------------------------------------
section "7. Secrets et données personnelles"
# Fichiers d'identifiants non ignorés
for f in $(list 'identifiants[^/]*\.csv$'); do fail "$f : fichier d'identifiants dans le dépôt (mots de passe)"; done
# Listes d'étudiants réelles (noms) : seul le modèle est versionné
for f in $(list '(^|/)etudiants[^/]*\.csv$'); do
  case "$f" in */etudiants.exemple.csv) ;; *) fail "$f : liste d'étudiants dans le dépôt (seul etudiants.exemple.csv est versionné)" ;; esac
done
TEXT_FILES="$(printf '%s\n' "$FILES" | grep -vE '\.(png|jpg|jpeg|gif|docx|odt|pdf|zip)$' || true)"
# Identifiants de compte AWS (12 chiffres), hors exemples
HITS="$(for f in $TEXT_FILES; do grep -HnE '(^|[^0-9])[0-9]{12}([^0-9]|$)' "$f" 2>/dev/null; done | grep -vE '123456789012|000000000000|111111111111' || true)"
[ -n "$HITS" ] && while IFS= read -r l; do fail "ID de compte probable : $l"; done <<< "$HITS"
# Clés d'accès AWS
HITS="$(for f in $TEXT_FILES; do grep -HnE '(AKIA|ASIA)[0-9A-Z]{16}' "$f" 2>/dev/null; done || true)"
[ -n "$HITS" ] && while IFS= read -r l; do fail "clé d'accès AWS probable : $l"; done <<< "$HITS"
# Adresses e-mail, hors domaines d'exemple
HITS="$(for f in $TEXT_FILES; do grep -HnoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$f" 2>/dev/null; done | grep -vE '@(exemple|example)\.(org|com)|\.\.\.' || true)"
[ -n "$HITS" ] && while IFS= read -r l; do warn "adresse e-mail : $l"; done <<< "$HITS"
section_ok "pas d'identifiants, d'ID de compte ni de clés d'accès"

# ---------------------------------------------------------------------------------------------
echo
if [ "$ERRORS" -eq 0 ]; then
  printf '\033[32mTout est bon\033[0m (%d avertissement(s)).\n' "$WARNINGS"
else
  printf '\033[31m%d erreur(s)\033[0m, %d avertissement(s).\n' "$ERRORS" "$WARNINGS"
  exit 1
fi

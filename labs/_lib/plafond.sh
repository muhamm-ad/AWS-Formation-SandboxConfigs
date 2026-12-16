#!/usr/bin/env bash
# shellcheck disable=SC2034
# (SC2034 : PLAFOND_NAME et PLAFOND_MAX servent à preparer.sh et à tools/check.sh, qui sourcent ce fichier.)
# Plafond commun des étudiants : la limite des autorisations « Atelier-Plafond ».
# Ce fichier se SOURCE (preparer.sh, tools/check.sh), il ne s'exécute pas seul.
#
# Pourquoi : une limite des autorisations est UNIQUE par identité. Si elle était la politique du dernier atelier, les droits
# des autres ateliers seraient bloqués. Le plafond est donc la FUSION des politiques de tous les ateliers : chaque étudiant a
# les droits de ses groupes (une politique par atelier), bornés par ce plafond, qui les contient tous. Les ateliers se cumulent.
# Ce que les étudiants créent (utilisateurs, rôles) reçoit le même plafond : les politiques d'atelier l'exigent à la création.
#
# Règles de fusion :
#   - Une source par atelier : iam_policies/Plafond-<Nom>.json si ce fichier existe (version réduite, à écrire quand la fusion
#     dépasse la limite), sinon la politique entière iam_policies/Atelier-<Nom>-Etudiant.json. Le gabarit labs/_template est ignoré.
#   - Seules les instructions Allow passent dans le plafond : un Deny reste dans la politique de son atelier (groupe de l'étudiant),
#     il ne s'applique donc pas aux étudiants des autres ateliers.
#   - Les instructions de même Effect/Resource/Condition sont réunies (union des actions) ; les Sid restent uniques.
#   - Limite AWS : 6 144 caractères (sans espaces) pour une politique gérée.

PLAFOND_NAME="Atelier-Plafond"
PLAFOND_MAX=6144

# Programme jq de fusion : reçoit les politiques sources (jq -s) et produit la politique du plafond.
PLAFOND_JQ='
def cle: {Effect, Resource: (.Resource | if type == "array" then sort else . end), NotResource, Condition};
def sids_uniques:
  reduce .[] as $s ({vus: {}, out: []};
    . as $st
    | ($s.Sid // "S") as $b
    | (if $st.vus[$b] then ([range(1; 1000) | $b + tostring | select($st.vus[.] | not)] | first) else $b end) as $n
    | .vus[$n] = true
    | .out += [$s + {Sid: $n}])
  | .out;
([.[].Statement[]] | map(select(.Effect == "Allow"))) as $st
| ($st | map(select(has("Action")))
       | group_by(cle)
       | map((.[0] | del(.Action)) + {Action: (map(.Action | if type == "array" then . else [.] end) | add | unique)})) as $fusion
| ($st | map(select(has("NotAction"))) | unique) as $autres
| {Version: "2012-10-17", Statement: (($fusion + $autres) | sids_uniques)}
'

# plafond_sources <racine> : une source par atelier (un chemin par ligne)
plafond_sources() {
  local d nom lab
  for d in "$1"/labs/*/; do
    d="${d%/}"; nom="$(basename "$d")"
    case "$nom" in _*) continue ;; esac
    [ -f "$d/lab.sh" ] || continue
    lab="$(bash -c 'LAB_NAME=""; source "$1" >/dev/null 2>&1; printf "%s" "$LAB_NAME"' _ "$d/lab.sh")"
    [ -n "$lab" ] || continue
    if [ -f "$d/iam_policies/Plafond-${lab}.json" ]; then echo "$d/iam_policies/Plafond-${lab}.json"
    else echo "$d/iam_policies/Atelier-${lab}-Etudiant.json"; fi
  done
}

# plafond_construire <racine> <id-compte> <utilisateur-prof> [source…] : politique fusionnée sur la sortie standard.
# Sans source, toutes celles de plafond_sources. Les placeholders ACCOUNT_ID et PROF_USER sont remplacés.
plafond_construire() {
  local racine="$1" compte="$2" prof="$3" f; shift 3
  if [ $# -eq 0 ]; then mapfile -t _sources < <(plafond_sources "$racine"); set -- "${_sources[@]}"; fi
  for f in "$@"; do
    sed -e "s/ACCOUNT_ID/${compte}/g" -e "s/PROF_USER/${prof}/g" "$f"
  done | jq -s "$PLAFOND_JQ"
}

# plafond_taille : taille AWS (caractères hors espaces) du JSON lu sur l'entrée standard
plafond_taille() { jq -c . | tr -d '\n' | wc -c | tr -d ' '; }

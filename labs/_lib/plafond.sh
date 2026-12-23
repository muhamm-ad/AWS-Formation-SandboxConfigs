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
#   - Les instructions de même Effect/Resource/Condition sont réunies (union des actions).
#   - Pour tenir dans la limite, la fusion est compactée SANS changer les droits : les instructions de mêmes actions et
#     Condition réunissent leurs ressources ; une instruction entièrement couverte par une autre sur « * » est retirée ;
#     une action déjà couverte par un joker est retirée ; les Sid (facultatifs) sont retirés ; dans Resource, l'ID du compte
#     et la partition « aws » deviennent « * » (la limite ne s'applique qu'aux identités de ce compte). Les conditions, dont l'ARN exact du plafond exigé à la création, ne sont pas touchées.
#   - Limite AWS : 6 144 caractères (sans espaces) pour une politique gérée.

PLAFOND_NAME="Atelier-Plafond"
PLAFOND_MAX=6144

# Programme jq de fusion : reçoit les politiques sources (jq -s) et produit la politique du plafond.
PLAFOND_JQ='
def cle: {Effect, Resource: (.Resource | if type == "array" then sort else . end), NotResource, Condition};
def liste: if type == "array" then . else [.] end;
# $b couvre $a : ressource « * », toutes les actions de $a, et aucune condition (ou seulement « la clé existe », alors
# que $a exige une valeur précise de cette clé)
def couvre($b; $a):
  $b.Resource == "*" and (($a.Action | liste) - ($b.Action | liste) | length) == 0
  and ($b.Condition == null
       or (($b.Condition | keys) == ["Null"]
           and ($b.Condition.Null | to_entries | all(.value == "false" and $a.Condition.StringEquals[.key] != null))));
def sans_redondance:
  . as $tous
  | [range(length) as $i | $tous[$i] as $a
     | select([range($tous | length) as $j | select($j != $i) | couvre($tous[$j]; $a)] | any | not) | $a];
def regroupe_ressources:
  (map(select(has("Resource"))) | group_by({Effect, a: (.Action | liste | sort), Condition})
   | map(.[0] + if length > 1 then {Resource: (map(.Resource | liste) | add | unique)} else {} end))
  + map(select(has("Resource") | not));
# Le joker $p couvre-t-il l action $a ? (noms d actions : lettres, « : », « - » et « * » seulement)
def joker($p; $a): ($p | contains("*")) and ($a | test("^" + ($p | gsub("[*]"; ".*")) + "$"; "i"));
# Retire les actions couvertes par un joker de la même instruction, ou déjà permises sur « * » sans condition
def sans_actions_couvertes:
  def partout: .Resource == "*" and .Condition == null;
  ([.[] | select(partout) | .Action | liste[]]) as $g
  | map(if has("Action") then
          partout as $ici | (.Action | liste) as $l
          | .Action = [$l[] as $a
              | select(([$l[] | select(. != $a and joker(.; $a))] | length) == 0
                       and ($ici or ([$g[] | select(. == $a or joker(.; $a))] | length) == 0))
              | $a]
        else . end)
  | map(select((has("Action") | not) or (.Action | length) > 0));
def sans_compte: sub(":[0-9]{12}:"; ":*:") | sub("^arn:aws:"; "arn:*:");
def compacte:
  del(.Sid)
  | if has("Resource") then .Resource |= (if type == "array" then map(sans_compte) else sans_compte end) else . end;
([.[].Statement[]] | map(select(.Effect == "Allow"))) as $st
| ($st | map(select(has("Action")))
       | group_by(cle)
       | map((.[0] | del(.Action)) + {Action: (map(.Action | if type == "array" then . else [.] end) | add | unique)})) as $fusion
| ($st | map(select(has("NotAction"))) | unique) as $autres
| {Version: "2012-10-17", Statement: (($fusion | sans_redondance | regroupe_ressources | sans_actions_couvertes | sort_by(cle)) + $autres | map(compacte))}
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

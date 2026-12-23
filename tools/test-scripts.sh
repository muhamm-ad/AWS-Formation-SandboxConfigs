#!/usr/bin/env bash
# Tests des scripts SANS compte AWS : `make test` (ou tools/test-scripts.sh).
# Un faux `aws` (placé en tête du PATH) journalise les appels et simule les utilisateurs IAM.
# Couvre : lecture de la liste CSV (formats Excel), attribution stable des espaces etuNN, erreurs,
# identifiants.csv, atelier.sh preparer (atelier IAM, atelier généré depuis le gabarit, 2e atelier) et nettoyer.
# Couvre aussi l'exécution locale (--profil, outils manquants, identifiants absents) et les arguments d'atelier.sh.
# Couvre enfin le plafond commun (labs/_lib/plafond.sh) : fusion des politiques d'ateliers, taille, limite des étudiants.
# Couvre aussi la génération des énoncés .odt (tools/md2odt.py).
# Dépendances : bash ≥ 4.4, awk, sed (GNU), iconv, openssl, jq, python3.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
ROOT="$PWD"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TESTS=0; FAILS=0

pass() { TESTS=$((TESTS + 1)); printf '  \033[32m✓\033[0m %s\n' "$*"; }
fail() { TESTS=$((TESTS + 1)); FAILS=$((FAILS + 1)); printf '  \033[31m✗\033[0m %s\n' "$*"; }
section() { printf '\n\033[1m%s\033[0m\n' "$*"; }
# eq <libellé> <attendu> <obtenu>
eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1"; printf '      attendu : %s\n      obtenu  : %s\n' "${2//$'\n'/ ¶ }" "${3//$'\n'/ ¶ }"; fi; }
# ko <libellé> <regex du message> <commande…> : la commande doit échouer ET afficher ce message
ko() {
  local l="$1" re="$2" out; shift 2
  if out="$("$@" 2>&1)"; then fail "$l (aurait dû échouer)"
  elif grep -qE "$re" <<< "$out"; then pass "$l"
  else fail "$l (message inattendu)"; printf '      obtenu : %s\n' "$out"; fi
}

# ── Faux aws ──────────────────────────────────────────────────────────────────────────────────────
mkdir -p "$TMP/bin"
cat > "$TMP/bin/aws" <<'EOF'
#!/usr/bin/env bash
S="${FAKE_STATE:?}"; mkdir -p "$S"; touch "$S/users"; echo "$*" >> "$S/calls.log"; echo "profil=${AWS_PROFILE:-}" >> "$S/profils.log"
arg() { local k="$1"; shift; while [ $# -gt 0 ]; do [ "$1" = "$k" ] && { echo "$2"; return; }; shift; done; }
rc=0
case "$1 $2" in
  "sts get-caller-identity") if [ -n "${FAKE_SANS_IDENTITE:-}" ]; then echo "Unable to locate credentials." >&2; rc=255; else echo 123456789012; fi ;;
  "iam get-user")      u="$(arg --user-name "$@")"; [ "$u" = prof-demo ] || grep -qx "$u" "$S/users" || rc=1 ;;
  "iam create-user")   arg --user-name "$@" >> "$S/users" ;;
  "iam list-users")    tr '\n' '\t' < "$S/users"; echo ;;
  "iam get-policy")    p="$(arg --policy-arn "$@")"; [ -f "$S/policy-${p##*/}" ] || rc=1 ;;
  "iam create-policy") n="$(arg --policy-name "$@")"; touch "$S/policy-$n"; cp "$(arg --policy-document "$@" | sed s#^file://##)" "$S/doc-$n" ;;
  "iam create-policy-version") a="$(arg --policy-arn "$@")"; cp "$(arg --policy-document "$@" | sed s#^file://##)" "$S/doc-${a##*/}" ;;
  "iam list-groups")   for f in "$S"/group-*; do [ -e "$f" ] && printf '%s\t' "${f##*/group-}"; done; echo ;;
  "iam get-group")     g="$(arg --group-name "$@")"; [ -f "$S/group-$g" ] || rc=1
                       case "$*" in *"Users[]"*) [ -f "$S/membres-$g" ] && cat "$S/membres-$g" ;; esac ;;
  "iam create-group")  touch "$S/group-$(arg --group-name "$@")" ;;
  "iam list-entities-for-policy")
    case "$*" in
      *length*)       if [ -f "$S/reste" ]; then cat "$S/reste"; else echo 0; fi ;;
      *PolicyUsers*)  [ -f "$S/limite-users" ] && cat "$S/limite-users" ;;
      *PolicyRoles*)  [ -f "$S/limite-roles" ] && cat "$S/limite-roles" ;;
    esac ;;
  "iam list-policy-versions") case "$*" in *"length(Versions)"*) echo 1 ;; esac ;;
  "s3api list-buckets") [ -f "$S/buckets" ] && cat "$S/buckets" ;;
  "s3api list-object-versions") b="$(arg --bucket "$@")"
                       case "$*" in *Versions*) [ -f "$S/versions-$b" ] && cat "$S/versions-$b" ;; *DeleteMarkers*) [ -f "$S/marqueurs-$b" ] && cat "$S/marqueurs-$b" ;; esac ;;
  "s3control get-public-access-block") if [ -f "$S/bpa" ]; then cat "$S/bpa"; else echo "An error occurred (NoSuchPublicAccessBlockConfiguration)" >&2; rc=254; fi ;;
  "ec2 describe-vpcs") if [ -f "$S/sans-vpc" ]; then echo None; else echo vpc-1; fi ;;
  "ec2 describe-security-groups") case "$*" in *tag-key*) [ -f "$S/sg-etu" ] && cat "$S/sg-etu" ;;
                                    *) if [ -f "$S/sg" ]; then echo sg-1; else echo None; fi ;; esac ;;
  "ec2 create-security-group") touch "$S/sg"; echo sg-1 ;;
  "ec2 describe-managed-prefix-lists") echo pl-1 ;;
  "ec2 describe-"*)     # un fichier d'état par type de ressource ; sinon « None » pour une requête [0], rien pour une liste
    case "$*" in
      *BlockDeviceMappings*) f=images-snaps ;;
      *"].State"*)           f=""; echo delete-complete ;;
      *RouteTableIds*)       f=tables-endpoint ;;
      *AllocationId*)        case "$2" in describe-nat-gateways) f=nat-adresses ;; *) f=adresses ;; esac ;;
      *)                     f="${2#describe-}" ;;
    esac
    if [ -n "$f" ] && [ -f "$S/$f" ]; then cat "$S/$f"; elif [ -n "$f" ]; then case "$*" in *"[0]"*) echo None ;; esac; fi ;;
  "ec2 create-"*|"ec2 allocate-address") echo nouveau-1 ;;
  "iam get-role")       [ -f "$S/role-$(arg --role-name "$@")" ] || rc=1 ;;
  "iam create-role")    touch "$S/role-$(arg --role-name "$@")" ;;
  "service-quotas get-service-quota") if [ -f "$S/quota" ]; then cat "$S/quota"; else echo 5.0; fi ;;
  "logs describe-log-groups") [ -f "$S/journaux" ] && cat "$S/journaux" ;;
esac
exit "$rc"
EOF
chmod +x "$TMP/bin/aws"
export PATH="$TMP/bin:$PATH"
unset AWS_PROFILE FAKE_SANS_IDENTITE
LIB="$ROOT/labs/_lib/etudiants.sh"
nouvel_etat() { export FAKE_STATE="$TMP/etat-$1"; rm -rf "$FAKE_STATE"; mkdir -p "$FAKE_STATE"; }
appels() { grep -c -- "$1" "$FAKE_STATE/calls.log" 2>/dev/null || true; }

# ── 1. Lecture de la liste ────────────────────────────────────────────────────────────────────────
section "1. Lecture de la liste CSV (formats d'export d'Excel)"
lire() { bash -c 'set -euo pipefail; source "$1"; etu_lire_csv "$2" E N P; for i in "${!N[@]}"; do echo "${N[$i]}|${P[$i]}|$(etu_slug "${P[$i]}")"; done' _ "$LIB" "$1"; }
D="$TMP/csv"; mkdir -p "$D"

eq "modèle fourni (séparateur « ; »)" \
"Ndiaye|Fatou|fatou
Diallo|Moussa|moussa
Sow|Aïssatou|aissatou
Fall|Cheikh|cheikh
Ba|Marie Claire|marie-claire" "$(lire "$ROOT/labs/_lib/etudiants.exemple.csv")"

printf '\xEF\xBB\xBF"Nom","PRÉNOM",Classe\r\n"Ndiaye","Fatou",L3\r\n\r\n"Diallo","Éloïse",L3\r\n,,\r\nSow,"N'"'"'Diaye Zoé",L2\r\n' > "$D/a.csv"
eq "virgules, BOM, CRLF, guillemets, colonne en plus, lignes vides" \
"Ndiaye|Fatou|fatou
Diallo|Éloïse|eloise
Sow|N'Diaye Zoé|n-diaye-zoe" "$(lire "$D/a.csv")"

printf 'nom;pr\xe9nom\nBa;Zo\xe9\nFall;A\xefssatou\n' > "$D/b.csv"
eq "encodage Windows-1252 / Latin-1" "Ba|Zoé|zoe
Fall|Aïssatou|aissatou" "$(lire "$D/b.csv")"

printf 'nom;pr\xe9nom\nBa;C\x9cur\n' > "$D/b2.csv"
eq "Windows-1252 : « œ » (octet 0x9C) lu correctement" "Ba|Cœur|coeur" "$(lire "$D/b2.csv")"

printf 'nom\tprenom\nBa\tAmadou\n' > "$D/c.csv"
eq "séparateur tabulation" "Ba|Amadou|amadou" "$(lire "$D/c.csv")"

printf 'nom;prenom\nBa;Zoe\xcc\x81\nFall;Ai\xcc\x88ssatou\n' > "$D/d.csv"
eq "accents décomposés (export macOS) : même identifiant qu'avec des accents simples" "zoe
aissatou" "$(lire "$D/d.csv" | cut -d'|' -f3)"

printf 'Dupont;Fatou\nSow;Moussa\n' > "$D/e.csv";        ko "refuse une liste sans en-tête" "introuvable\. La 1re ligne" lire "$D/e.csv"
printf 'nom;prenom\nSow;Moussa;extra\n' > "$D/f.csv";    ko "refuse une ligne avec trop de colonnes" "colonnes au lieu de" lire "$D/f.csv"
printf 'nom,prenom\n"Dupont, Jr",Fatou\n' > "$D/g.csv";  ko "refuse une virgule dans un nom (séparateur)" "colonnes au lieu de" lire "$D/g.csv"
printf 'nom;prenom\nA;\n' > "$D/h.csv";                  ko "refuse un prénom vide" "prénom vide" lire "$D/h.csv"
printf 'nom;prenom;etu\nA;B;etu7\n' > "$D/i.csv";        ko "refuse un espace mal formé (etu7)" "invalide" lire "$D/i.csv"
ko "refuse un fichier introuvable" "introuvable" lire "$D/inexistant.csv"

# ── 2. Attribution des espaces ────────────────────────────────────────────────────────────────────
section "2. Attribution des espaces etuNN"
attribuer() { # liste [registre]
  bash -c 'set -euo pipefail; source "$1"; etu_lire_csv "$2" L_ETU L_NOM L_PRENOM; etu_attribuer_espaces "$3"
           for i in "${!L_NOM[@]}"; do echo "${ESPACES[$i]} ${L_NOM[$i]} ${L_PRENOM[$i]}"; done' _ "$LIB" "$1" "${2:-/inexistant}"
}
nouvel_etat attrib
printf '\xEF\xBB\xBFetu;nom;prenom;utilisateur;mot_de_passe_temporaire;url_connexion\netu01;Ndiaye;Fatou;etu01-fatoundiaye;x;u\netu02;Diallo;Moussa;etu02-moussadiallo;x;u\netu03;Sow;Aïssatou;etu03-aissatousow;x;u\n' > "$D/registre.csv"

eq "numérotation dans l'ordre de la liste" "etu01 Ndiaye Fatou
etu02 Diallo Moussa
etu03 Sow Aïssatou
etu04 Fall Cheikh
etu05 Ba Marie Claire" "$(attribuer "$ROOT/labs/_lib/etudiants.exemple.csv")"

printf 'nom;prenom\nSow;Aissatou\nNew;Zoé\nDiallo;MOUSSA\nNdiaye;Fatou\nAlpha;Bob\n' > "$D/trie.csv"
eq "liste triée autrement + nouveaux : les anciens gardent leur espace (nom/prénom sans accent ni casse)" \
"etu03 Sow Aissatou
etu04 New Zoé
etu02 Diallo MOUSSA
etu01 Ndiaye Fatou
etu05 Alpha Bob" "$(attribuer "$D/trie.csv" "$D/registre.csv")"

printf 'etu01-fatoundiaye\netu02-moussadiallo\nprof-demo\n' > "$FAKE_STATE/users"
eq "registre perdu : les numéros des utilisateurs IAM existants ne sont pas réutilisés" \
"etu03 Sow Aissatou
etu04 New Zoé
etu05 Diallo MOUSSA
etu06 Ndiaye Fatou
etu07 Alpha Bob" "$(attribuer "$D/trie.csv")"
: > "$FAKE_STATE/users"

cp "$D/registre.csv" "$D/sortie-renvoyee.csv"; printf 'etu09;Neuf;Nine;;;\n' >> "$D/sortie-renvoyee.csv"
eq "le CSV d'identifiants renvoyé en entrée impose les espaces (colonne etu)" "etu01 Ndiaye Fatou
etu02 Diallo Moussa
etu03 Sow Aïssatou
etu09 Neuf Nine" "$(attribuer "$D/sortie-renvoyee.csv")"

printf 'nom;prenom\nA;X\nA;x\n' > "$D/j1.csv";                ko "refuse un doublon dans la liste" "Doublon" attribuer "$D/j1.csv"
printf 'nom;prenom;etu\nSow;Aissatou;etu07\n' > "$D/j2.csv";  ko "refuse un espace différent de celui du registre" "a déjà l.espace etu03" attribuer "$D/j2.csv" "$D/registre.csv"
printf 'nom;prenom;etu\nNew;Zoe;etu01\n' > "$D/j3.csv";       ko "refuse un espace déjà pris par quelqu'un d'autre" "déjà attribué à une autre personne" attribuer "$D/j3.csv" "$D/registre.csv"
printf 'nom;prenom\nA;日本\n' > "$D/j4.csv";                   ko "refuse un prénom sans lettre ni chiffre ASCII" "inutilisable" attribuer "$D/j4.csv"
{ echo 'nom;prenom'; for i in $(seq 1 100); do echo "N$i;P$i"; done; } > "$D/j5.csv"
ko "refuse plus de 99 étudiants" "Plus d.espace libre" attribuer "$D/j5.csv"

eq "nom d'utilisateur : etuNN-<prénomnom>, collés, sans accent ni séparateur" "etu01-fatoundiaye
etu03-aissatousow
etu05-marieclaireba
etu07-nzoelasow
64" "$(bash -c 'source "$1"; etu_utilisateur etu01 Fatou Ndiaye; etu_utilisateur etu03 Aïssatou Sow; etu_utilisateur etu05 "Marie Claire" Ba
  etu_utilisateur etu07 "N'"'"'Zoé-La" Sow; etu_utilisateur etu09 "$(printf "a%.0s" $(seq 1 40))" "$(printf "b%.0s" $(seq 1 40))" | tr -d "\n" | wc -c' _ "$LIB")"

# ── 3. Atelier IAM de bout en bout ────────────────────────────────────────────────────────────────
section "3. atelier.sh preparer iam (faux aws)"
W="$TMP/classe"; mkdir -p "$W"; cp "$ROOT/labs/_lib/etudiants.exemple.csv" "$W/etudiants.csv"
nouvel_etat iam
iam() { PROF_USER=prof-demo "$ROOT/atelier.sh" preparer iam "$@"; }

iam "$W/etudiants.csv" --plan > "$TMP/plan.txt" 2>&1
eq "--plan : aucune création, aucun fichier" "0 non" "$(appels 'iam create-') $([ -e "$W/identifiants.csv" ] && echo oui || echo non)"
grep -q 'etu05 .*Ba .*Marie Claire .*etu05-marieclaireba' "$TMP/plan.txt" && pass "--plan affiche le tableau (espace, nom, prénom, utilisateur)" || fail "--plan affiche le tableau (espace, nom, prénom, utilisateur)"
grep -qE "Plafond Atelier-Plafond : [0-9]+ / 6144 caractères" "$TMP/plan.txt" && pass "--plan affiche la taille du plafond fusionné" || fail "--plan affiche la taille du plafond fusionné"

iam "$W/etudiants.csv" > "$TMP/run1.txt" 2>&1
eq "5 utilisateurs créés, 5 mots de passe" "5 5" "$(appels 'iam create-user') $(appels 'iam create-login-profile')"
eq "atelier IAM (lab.sh) : groupe de sécurité partagé, mots de passe et analyseur appliqués une fois" "1 1 1" "$(appels 'ec2 create-security-group') $(appels 'iam update-account-password-policy') $(appels 'accessanalyzer create-analyzer')"
eq "utilisateurs créés avec balise et plafond commun" "5" "$(grep 'iam create-user' "$FAKE_STATE/calls.log" | grep -c -- '--permissions-boundary arn:aws:iam::123456789012:policy/Atelier-Plafond .*Key=atelier-ns,Value=etu0')"
eq "plafond commun et politique de l'atelier créés une fois chacun, politique attachée au groupe" "1 1 1" "$(appels 'iam create-policy --policy-name Atelier-Plafond ') $(appels 'iam create-policy --policy-name Atelier-IAM-Etudiant ') $(appels 'attach-group-policy --group-name Atelier-IAM-Etudiants --policy-arn .*policy/Atelier-IAM-Etudiant$')"
eq "aucune limite d'étudiant n'est la politique de l'atelier" "0" "$(grep -- 'permissions-boundary' "$FAKE_STATE/calls.log" | grep -vc 'policy/Atelier-Plafond' || true)"
eq "identifiants.csv : BOM UTF-8" "efbbbf" "$(head -c3 "$W/identifiants.csv" | od -An -tx1 | tr -d ' \n')"
eq "identifiants.csv : en-tête" "etu;nom;prenom;utilisateur;mot_de_passe_temporaire;url_connexion" "$(sed -n '1s/^\xEF\xBB\xBF//p' "$W/identifiants.csv")"
eq "identifiants.csv : etu, nom, prénom, utilisateur en tête de ligne" "etu01;Ndiaye;Fatou;etu01-fatoundiaye
etu03;Sow;Aïssatou;etu03-aissatousow
etu05;Ba;Marie Claire;etu05-marieclaireba" "$(awk -F';' 'NR==2||NR==4||NR==6{print $1";"$2";"$3";"$4}' "$W/identifiants.csv")"
eq "identifiants.csv : mot de passe (≥ 14 car.) et URL renseignés" "5" "$(awk -F';' 'NR>1 && length($5)>=14 && $6 ~ /^https:\/\/123456789012\.signin\.aws\.amazon\.com\/console$/' "$W/identifiants.csv" | wc -l | tr -d ' ')"
eq "identifiants.csv : droits 600" "600" "$(stat -c %a "$W/identifiants.csv")"
eq "aucun mot de passe affiché à l'écran" "0" "$(grep -c "$(awk -F';' 'NR==2{print $5}' "$W/identifiants.csv")" "$TMP/run1.txt" || true)"

cp "$W/identifiants.csv" "$TMP/avant.csv"
iam "$W/etudiants.csv" > /dev/null 2>&1
eq "relance : rien de recréé, identifiants.csv inchangé" "5 0" "$(appels 'iam create-user') $(diff -q "$W/identifiants.csv" "$TMP/avant.csv" >/dev/null && echo 0 || echo 1)"
eq "relance : plafond et groupe de l'atelier réappliqués aux 5 étudiants existants" "5 10" "$(appels 'put-user-permissions-boundary.*policy/Atelier-Plafond$') $(appels 'add-user-to-group.*Atelier-IAM-Etudiants')"

printf 'nom;prenom\nBa;Marie Claire\nNew;Zoé\nFall;Cheikh\nSow;Aïssatou\nDiallo;Moussa\nNdiaye;Fatou\n' > "$W/etudiants.csv"
iam "$W/etudiants.csv" > /dev/null 2>&1
eq "liste réordonnée + 1 nouvel étudiant : anciens inchangés, nouveau = etu06" "6 etu06;New;Zoé;etu06-zoenew" "$(appels 'iam create-user') $(awk -F';' 'END{print $1";"$2";"$3";"$4}' "$W/identifiants.csv")"

# identifiants.csv perdu : le script s'arrête (risque de doublons) au lieu de recréer des comptes
mv "$W/identifiants.csv" "$TMP/identifiants.perdu.csv"
ko "identifiants.csv perdu : arrêt avant toute création" "homonyme" iam "$W/etudiants.csv"
eq "… et rien n'a été créé" "6" "$(appels 'iam create-user')"
# remède : ajouter la colonne etu
printf 'nom;prenom;etu\nNdiaye;Fatou;etu01\nDiallo;Moussa;etu02\nSow;Aïssatou;etu03\nFall;Cheikh;etu04\nBa;Marie Claire;etu05\nNew;Zoé;etu06\n' > "$W/etudiants.csv"
iam "$W/etudiants.csv" > /dev/null 2>&1
eq "remède : colonne etu → aucun doublon, registre reconstitué sans mot de passe" "6 7 6" "$(appels 'iam create-user') $(wc -l < "$W/identifiants.csv" | tr -d ' ') $(awk -F';' 'NR>1 && $5==""' "$W/identifiants.csv" | wc -l | tr -d ' ')"

# ── 4. Atelier généré depuis le gabarit (+ 2e atelier, même classe) ───────────────────────────────
section "4. make new-lab + atelier.sh d'un deuxième atelier (faux aws)"
R="$TMP/depot"; mkdir -p "$R"
# sans les listes réelles d'étudiants ni les identifiants : rien de personnel dans le dossier temporaire
tar -C "$ROOT" --exclude=.git --exclude='identifiants*.csv' --exclude=etudiants.csv --exclude=ignoreme -cf - . | tar -C "$R" -xf -
( cd "$R" && tools/nouvel-atelier.sh rds RDS >/dev/null 2>&1 ) && pass "tools/nouvel-atelier.sh rds RDS" || fail "tools/nouvel-atelier.sh rds RDS"
eq "lab.sh généré : LAB_NAME du nouvel atelier, aucun jeton XXX" "1 0" "$(grep -c '^LAB_NAME="RDS"' "$R/labs/rds/lab.sh") $(grep -c 'XXX' "$R/labs/rds/lab.sh" || true)"
# fonctions propres à l'atelier : deux marqueurs pour vérifier qu'elles sont appelées
printf '%s\n' 'lab_preparer_ressources() { echo MARQUEUR-PREPARER-RDS; }' 'lab_nettoyer_ressources() { echo MARQUEUR-NETTOYER-RDS; }' >> "$R/labs/rds/lab.sh"
nouvel_etat rds
printf 'nom;prenom\nNdiaye;Fatou\nDiallo;Moussa\n' > "$W/etudiants.csv"
cp "$W/identifiants.csv" "$TMP/avant.csv"
printf 'etu01-fatoundiaye\netu02-moussadiallo\n' > "$FAKE_STATE/users"   # les étudiants existent déjà (créés par l'atelier IAM)
if PROF_USER=prof-demo "$R/atelier.sh" preparer rds "$W/etudiants.csv" > "$TMP/rds.txt" 2>&1; then pass "atelier.sh preparer rds s'exécute"
else fail "atelier.sh preparer rds s'exécute"; sed 's/^/      /' "$TMP/rds.txt"; fi
grep -q MARQUEUR-PREPARER-RDS "$TMP/rds.txt" && pass "la fonction lab_preparer_ressources de l'atelier est appelée" || fail "la fonction lab_preparer_ressources de l'atelier est appelée"
"$R/atelier.sh" nettoyer rds > "$TMP/rds-nett.txt" 2>&1
grep -q MARQUEUR-NETTOYER-RDS "$TMP/rds-nett.txt" && pass "la fonction lab_nettoyer_ressources de l'atelier est appelée" || fail "la fonction lab_nettoyer_ressources de l'atelier est appelée"
eq "politique « Atelier-RDS-Etudiant » créée une fois, groupe « Atelier-RDS-Etudiants »" "1 1" "$(appels 'iam create-policy --policy-name Atelier-RDS-Etudiant ') $(appels 'iam create-group --group-name Atelier-RDS-Etudiants')"
eq "étudiants existants : plafond + groupe de l'atelier, pas de nouveau compte, identifiants.csv intact" "2 2 0 0" "$(appels 'put-user-permissions-boundary.*policy/Atelier-Plafond$') $(appels 'add-user-to-group.*Atelier-RDS-Etudiants') $(appels 'iam create-user') $(diff -q "$W/identifiants.csv" "$TMP/avant.csv" >/dev/null && echo 0 || echo 1)"

eq "plafond commun et politique de l'atelier créés une fois chacun, politique attachée au groupe" "1 1 1" "$(appels 'iam create-policy --policy-name Atelier-Plafond ') $(appels 'iam create-policy --policy-name Atelier-RDS-Etudiant ') $(appels 'attach-group-policy --group-name Atelier-RDS-Etudiants --policy-arn .*policy/Atelier-RDS-Etudiant$')"
eq "aucune limite d'étudiant n'est la politique de l'atelier" "0" "$(grep -- 'permissions-boundary' "$FAKE_STATE/calls.log" | grep -vc 'policy/Atelier-Plafond' || true)"
PD="$FAKE_STATE/doc-Atelier-Plafond"
eq "plafond publié : les droits des ateliers (S3 et RDS généré)" "true true" "$(jq -r '[.Statement[].Action] | flatten | "\(index("s3:CreateBucket") != null) \(index("SERVICE:CreateRESOURCE") != null)"' "$PD")"
eq "plafond publié : aucun Deny, aucun placeholder" "0 0" "$(jq '[.Statement[] | select(.Effect == "Deny")] | length' "$PD") $(grep -c 'ACCOUNT_ID\|PROF_USER' "$PD" || true)"
eq "plafond publié : la limite exigée à la création est le plafond lui-même" "arn:aws:iam::123456789012:policy/Atelier-Plafond" "$(jq -r '[.. | objects | select(has("iam:PermissionsBoundary")) | ."iam:PermissionsBoundary"] | unique | .[]' "$PD")"

# plafond trop grand : l'atelier le plus gros fait déborder la fusion, rien n'est créé
mkdir -p "$R/labs/gros/iam_policies"
printf 'LAB_NAME="Gros"\n' > "$R/labs/gros/lab.sh"
jq -n '{Version: "2012-10-17", Statement: [{Sid: "Enorme", Effect: "Allow", Action: [range(0; 600) | "s3:Action\(.)ZZZZZZZZZZZZ"], Resource: "*"}]}' > "$R/labs/gros/iam_policies/Atelier-Gros-Etudiant.json"
nouvel_etat gros
printf 'etu01-fatoundiaye\netu02-moussadiallo\n' > "$FAKE_STATE/users"
out="$(PROF_USER=prof-demo "$R/atelier.sh" preparer rds "$W/etudiants.csv" 2>&1)"; rc=$?
eq "plafond trop grand : refusé" "1" "$rc"
if grep -q "dépasse la limite AWS" <<< "$out" && grep -q "Atelier-Gros-Etudiant.json" <<< "$out" && grep -q "Plafond-<Nom>.json" <<< "$out"; then
  pass "… avec la taille de chaque source et la marche à suivre"; else fail "… avec la taille de chaque source et la marche à suivre"; fi
eq "… et rien n'a été créé" "0" "$(appels 'iam create-')"
rm -rf "$R/labs/gros"

# ── 5. Exécution locale (AWS CLI) ─────────────────────────────────────────────────────────────────
section "5. Exécution locale : --profil, outils, identifiants"
nouvel_etat local
iam "$W/etudiants.csv" --plan > "$TMP/local1.txt" 2>&1
eq "sans --profil : le profil par défaut de l'AWS CLI est utilisé" "1" "$(sort -u "$FAKE_STATE/profils.log" | grep -cx 'profil=')"
grep -q 'profil : (par défaut)' "$TMP/local1.txt" && pass "l'identité et le profil sont affichés" || fail "l'identité et le profil sont affichés"
nouvel_etat local
iam "$W/etudiants.csv" --plan --profil sandbox > "$TMP/local2.txt" 2>&1
eq "--profil sandbox : tous les appels aws utilisent ce profil" "profil=sandbox" "$(sort -u "$FAKE_STATE/profils.log")"
grep -q 'profil : sandbox' "$TMP/local2.txt" && pass "le profil choisi est affiché" || fail "le profil choisi est affiché"
ko "option inconnue refusée (preparer)" "Option inconnue : --oups" iam "$W/etudiants.csv" --oups
ko "fichier en trop refusé avec un message explicite (preparer)" "Argument inattendu : liste2.csv" iam "$W/etudiants.csv" liste2.csv --profil sandbox
ko "--profil sans nom refusé (preparer)" "demande un nom de profil" iam "$W/etudiants.csv" --profil

nouvel_etat nettoyage
nett() { "$ROOT/atelier.sh" nettoyer iam "$@"; }
if nett --profil sandbox > "$TMP/nett.txt" 2>&1; then pass "atelier.sh nettoyer iam --profil sandbox (simulation)"; else fail "atelier.sh nettoyer iam --profil sandbox (simulation)"; fi
eq "nettoyage : profil utilisé partout, rien supprimé en simulation" "profil=sandbox 0" "$(sort -u "$FAKE_STATE/profils.log") $(grep -cE 'delete-|terminate-|s3 rb' "$FAKE_STATE/calls.log" || true)"
ko "fichier en trop refusé (nettoyer)" "Argument inattendu : liste.csv" nett liste.csv
ko "option inconnue refusée (nettoyer, évite une faute de frappe sur --go)" "Option inconnue : --got" nett --got

nouvel_etat garde
ko "nettoyage --go sans groupe des étudiants : refusé (leurs comptes seraient supprimés)" "Aucun groupe Atelier-<Nom>-Etudiants" nett --go
eq "… et rien n'a été supprimé" "0" "$(grep -cE 'delete-|terminate-|s3 rb' "$FAKE_STATE/calls.log" || true)"

export FAKE_SANS_IDENTITE=1
ko "identifiants absents : message clair (preparer)" "Identifiants AWS absents ou expirés" iam "$W/etudiants.csv" --plan
ko "identifiants absents : message clair (nettoyer)" "Identifiants AWS absents ou expirés" nett
unset FAKE_SANS_IDENTITE

SO="$TMP/sans-openssl"; mkdir -p "$SO"; for c in aws awk sed iconv jq; do ln -s "$(command -v "$c")" "$SO/$c"; done
ko "outil manquant (openssl) signalé" "Outils manquants : openssl" env PATH="$SO" "$BASH" -c 'source "$1"; etu_verifier_outils' _ "$LIB"
SB="$TMP/sed-bsd"; mkdir -p "$SB"; for c in aws awk iconv openssl jq; do ln -s "$(command -v "$c")" "$SB/$c"; done
printf '#!/bin/sh\nexit 1\n' > "$SB/sed"; chmod +x "$SB/sed"
ko "sed non GNU (macOS) signalé" "GNU sed est requis" env PATH="$SB" "$BASH" -c 'source "$1"; etu_verifier_outils' _ "$LIB"
SJ="$TMP/sans-jq"; mkdir -p "$SJ"; for c in aws awk sed iconv openssl; do ln -s "$(command -v "$c")" "$SJ/$c"; done
ko "outil manquant (jq) signalé" "Outils manquants : jq" env PATH="$SJ" "$BASH" -c 'source "$1"; etu_verifier_outils' _ "$LIB"
if bash -c 'source "$1"; etu_verifier_outils' _ "$LIB" >/dev/null 2>&1; then pass "outils présents : aucun message"; else fail "outils présents : aucun message"; fi

# ── 6. Point d'entrée atelier.sh ──────────────────────────────────────────────────────────────────
section "6. atelier.sh : arguments, ateliers disponibles, étudiants conservés par le nettoyage"
ATL="$ROOT/atelier.sh"
ko "action inconnue refusée" "Action inconnue : preparr" "$ATL" preparr iam
ko "nom d'atelier manquant" "Il manque le nom de l'atelier" "$ATL" preparer
ko "atelier inconnu : les ateliers disponibles sont listés" "Atelier inconnu : s4 .*iam" "$ATL" preparer s4
ko "le gabarit n'est pas un atelier" "Atelier inconnu : _template" "$ATL" nettoyer _template
ko "nom d'atelier invalide (pas de chemin)" "Atelier inconnu : \.\./iam" "$ATL" nettoyer ../iam
eq "liste : l'atelier iam y est, le gabarit non" "1 0" "$("$ATL" liste | tr ' ' '\n' | grep -cx iam) $("$ATL" liste | tr ' ' '\n' | grep -c '^_' || true)"
ko "preparer sans fichier de liste" "Usage : PROF_USER" env PROF_USER=prof-demo "$ATL" preparer iam

# Le nettoyage garde les étudiants de TOUS les groupes Atelier-<Nom>-Etudiants (un étudiant peut n'être que dans un autre atelier)
nouvel_etat garde-groupes
touch "$FAKE_STATE/group-Atelier-IAM-Etudiants" "$FAKE_STATE/group-Atelier-S3-Etudiants"
printf 'etu01-fatoundiaye\n' > "$FAKE_STATE/membres-Atelier-IAM-Etudiants"
printf 'etu02-moussadiallo\n' > "$FAKE_STATE/membres-Atelier-S3-Etudiants"
printf 'etu01-fatoundiaye\netu02-moussadiallo\netu03-outil\n' > "$FAKE_STATE/users"
nett --go > "$TMP/nett-go.txt" 2>&1
eq "nettoyage --go : seul l'utilisateur hors des groupes d'atelier est supprimé" "1 1" "$(appels 'iam delete-user --user-name etu03-outil') $(appels 'iam delete-user')"

# Nettoyage S3 : les versions et les marqueurs de suppression partent AVANT le compartiment (compartiment versionné, atelier S3)
nouvel_etat versions
touch "$FAKE_STATE/group-Atelier-S3-Etudiants"; printf 'etu01-fatoundiaye\n' > "$FAKE_STATE/membres-Atelier-S3-Etudiants"
printf 'etu01-fatoundiaye\n' > "$FAKE_STATE/users"
printf 'etu01-terangashop-fd-produits\tautre-compartiment\n' > "$FAKE_STATE/buckets"
printf 'prix.txt\tv1\nprix.txt\tv2\nimages/a b.jpg\tv9\n' > "$FAKE_STATE/versions-etu01-terangashop-fd-produits"
printf 'prix.txt\tm1\n' > "$FAKE_STATE/marqueurs-etu01-terangashop-fd-produits"
nett > "$TMP/nett-sim.txt" 2>&1
eq "nettoyage S3 en simulation : versions et marqueurs listés, rien supprimé" "4 0" "$(grep -c 'simulation.*delete-object' "$TMP/nett-sim.txt") $(grep -cE 'delete-object|s3 rb' "$FAKE_STATE/calls.log" || true)"
nett --go > "$TMP/nett-versions.txt" 2>&1
eq "nettoyage S3 --go : 3 versions + 1 marqueur supprimés (clé avec espace comprise), seul le compartiment etuNN-* est visé" "4 1 0" "$(appels 'delete-object --bucket etu01-terangashop-fd-produits --key') $(appels 's3 rb s3://etu01-terangashop-fd-produits --force') $(appels 'autre-compartiment')"
eq "nettoyage S3 --go : les suppressions de versions précèdent la suppression du compartiment" "ok" "$(awk '/delete-object/{d=NR} /s3 rb/{r=NR} END{print (d && r && d < r) ? "ok" : "ko"}' "$FAKE_STATE/calls.log")"
eq "nettoyage S3 --go : la version précise est ciblée" "1" "$(appels 'delete-object .*--key images/a b.jpg --version-id v9')"

# Atelier S3 : vérification (sans modification) du blocage de l'accès public du compte, avant la partie F
BPA_OUT() { PROF_USER=prof-demo "$ROOT/atelier.sh" preparer s3 "$W/etudiants.csv" 2>&1; }
nouvel_etat bpa-bloque; printf 'True\tTrue\n' > "$FAKE_STATE/bpa"
BPA_OUT > "$TMP/bpa1.txt"
grep -q "ATTENTION : le blocage de l'accès public du compte bloque la partie F" "$TMP/bpa1.txt" && pass "blocage actif : avertissement avant la partie F" || fail "blocage actif : avertissement avant la partie F"
nouvel_etat bpa-assoupli; printf 'False\tFalse\n' > "$FAKE_STATE/bpa"
BPA_OUT > "$TMP/bpa2.txt"
grep -q "les politiques de compartiment publiques sont permises" "$TMP/bpa2.txt" && ! grep -q ATTENTION "$TMP/bpa2.txt" && pass "blocage assoupli : aucun avertissement" || fail "blocage assoupli : aucun avertissement"
nouvel_etat bpa-absent
BPA_OUT > "$TMP/bpa3.txt"
grep -q "Aucun blocage de l'accès public au niveau du compte" "$TMP/bpa3.txt" && pass "aucune configuration : signalé sans erreur" || fail "aucune configuration : signalé sans erreur"
eq "le script ne modifie jamais le réglage du compte" "0" "$(appels 'put-public-access-block')"

# ── 7. Plafond commun : fusion des politiques d'ateliers ─────────────────────────────────────────
section "7. labs/_lib/plafond.sh : fusion des politiques en un plafond"
PL_LIB="$ROOT/labs/_lib/plafond.sh"
REP="$TMP/rep"
for l in a b _template; do mkdir -p "$REP/labs/$l/iam_policies"; done
printf 'LAB_NAME="A"\n' > "$REP/labs/a/lab.sh"; printf 'LAB_NAME="B"\n' > "$REP/labs/b/lab.sh"; printf 'LAB_NAME="XXX"\n' > "$REP/labs/_template/lab.sh"
CREE='{"Sid":"Cree","Effect":"Allow","Action":["iam:CreateUser"],"Resource":["arn:aws:iam::ACCOUNT_ID:user/x-*"],"Condition":{"StringEquals":{"iam:PermissionsBoundary":"arn:aws:iam::ACCOUNT_ID:policy/Atelier-Plafond"}}}'
cat > "$REP/labs/a/iam_policies/Atelier-A-Etudiant.json" <<EOF
{"Version":"2012-10-17","Statement":[
 {"Sid":"S1","Effect":"Allow","Action":["s3:GetObject"],"Resource":"arn:r1"},
 {"Sid":"Garde","Effect":"Deny","NotAction":["iam:Get*"],"Resource":"arn:aws:iam::ACCOUNT_ID:user/PROF_USER"},
 $CREE ]}
EOF
cat > "$REP/labs/b/iam_policies/Atelier-B-Etudiant.json" <<EOF
{"Version":"2012-10-17","Statement":[
 {"Sid":"S1","Effect":"Allow","Action":"s3:PutObject","Resource":"arn:r1"},
 {"Sid":"S1","Effect":"Allow","Action":["ec2:Describe*"],"Resource":"*"},
 {"Sid":"S11","Effect":"Allow","Action":["ec2:Start*"],"Resource":"arn:r3"},
 $CREE ]}
EOF
printf '{"Version":"2012-10-17","Statement":[{"Sid":"Enorme","Effect":"Allow","Action":["*"],"Resource":"*"}]}' > "$REP/labs/_template/iam_policies/Atelier-XXX-Etudiant.json"
fus() { bash -c 'source "$1"; plafond_construire "$2" 123456789012 prof-demo' _ "$PL_LIB" "$REP"; }
src() { bash -c 'source "$1"; plafond_sources "$2"' _ "$PL_LIB" "$REP" | xargs -n1 basename | tr '\n' ' '; }

eq "une source par atelier, gabarit ignoré" "Atelier-A-Etudiant.json Atelier-B-Etudiant.json " "$(src)"
eq "seules les instructions Allow passent dans le plafond (le Deny reste dans son atelier)" "0" "$(fus | jq '[.Statement[] | select(.Effect == "Deny")] | length')"
eq "même ressource : actions réunies" '["s3:GetObject","s3:PutObject"]' "$(fus | jq -c '.Statement[] | select(.Resource == "arn:r1") | .Action')"
eq "instruction identique dans deux ateliers : une seule" "1" "$(fus | jq '[.Statement[] | select(.Action == ["iam:CreateUser"])] | length')"
eq "plafond compacté : pas de Sid, ID du compte retiré des ressources, condition du plafond intacte" "0 0 1" "$(fus | jq '[.Statement[] | select(has("Sid"))] | length') $(fus | jq '[.Statement[].Resource] | flatten | map(select(test("123456789012"))) | length') $(fus | jq '[.. | objects | ."iam:PermissionsBoundary"? // empty | select(test("123456789012"))] | length')"
eq "placeholders remplacés par l'ID du compte" "0 oui" "$(fus | grep -c 'ACCOUNT_ID\|PROF_USER' || true) $(fus | grep -q 123456789012 && echo oui || echo non)"
eq "taille AWS : JSON minifié, sans espaces hors chaînes" "7" "$(echo '{ "a" : 1 }' | bash -c 'source "$1"; plafond_taille' _ "$PL_LIB")"
cat > "$REP/labs/b/iam_policies/Plafond-B.json" <<'EOF'
{"Version":"2012-10-17","Statement":[
 {"Sid":"Reduit","Effect":"Allow","Action":["s3:Get*"],"Resource":"arn:r2"},
 {"Sid":"Memes","Effect":"Allow","Action":["sqs:SendMessage"],"Resource":"arn:r4"},
 {"Sid":"Memes2","Effect":"Allow","Action":["sqs:SendMessage"],"Resource":"arn:r5"},
 {"Sid":"Large","Effect":"Allow","Action":"ec2:CreateTags","Resource":"*","Condition":{"Null":{"ec2:CreateAction":"false"}}},
 {"Sid":"Couverte","Effect":"Allow","Action":"ec2:CreateTags","Resource":"arn:r6","Condition":{"StringEquals":{"ec2:CreateAction":"RunInstances"}}},
 {"Sid":"Envoyer","Effect":"Allow","Action":"sqs:SendMessage","Resource":"arn:r8"},
 {"Sid":"Recevoir","Effect":"Allow","Action":["sqs:ReceiveMessage"],"Resource":"arn:r8"},
 {"Sid":"Partout","Effect":"Allow","Action":["sqs:ListQueues"],"Resource":"*"},
 {"Sid":"Jokers","Effect":"Allow","Action":["sqs:Get*","sqs:GetQueueUrl","sqs:ListQueues"],"Resource":"arn:r9"},
 {"Sid":"Partition","Effect":"Allow","Action":["sqs:PurgeQueue"],"Resource":"arn:aws:sqs:*:123456789012:q"},
 {"Sid":"PasCouverte","Effect":"Allow","Action":"ec2:CreateTags","Resource":"arn:r7","Condition":{"StringEquals":{"autre:cle":"v"}}} ]}
EOF
eq "Plafond-<Nom>.json prime sur la politique entière" "Atelier-A-Etudiant.json Plafond-B.json " "$(src)"
eq "… et seul son contenu est fusionné" "arn:r1 arn:r2" "$(fus | jq -r '[.Statement[] | select(.Resource == "arn:r1" or .Resource == "arn:r2") | .Resource] | sort | join(" ")')"
eq "mêmes actions et condition : les ressources sont réunies" '["arn:r4","arn:r5"]' "$(fus | jq -c '.Statement[] | select(.Action == ["sqs:SendMessage"]) | .Resource')"
eq "actions déjà couvertes (joker de la même instruction, ou permises sur « * ») : retirées" '["sqs:Get*"] ["sqs:ListQueues"]' "$(fus | jq -c '.Statement[] | select(.Resource == "arn:r9") | .Action') $(fus | jq -c '.Statement[] | select(.Resource == "*" and (.Condition == null)) | .Action')"
eq "partition « aws » remplacée dans Resource" "arn:*:sqs:*:*:q" "$(fus | jq -r '.Statement[] | select(.Action == ["sqs:PurgeQueue"]) | .Resource')"
eq "mêmes ressources et condition : les actions sont réunies" '["sqs:ReceiveMessage","sqs:SendMessage"]' "$(fus | jq -c '.Statement[] | select(.Resource == "arn:r8") | .Action')"
eq "instruction couverte par une autre sur « * » : retirée ; condition sur une autre clé : conservée" "0 1" "$(fus | jq '[.Statement[] | select(.Resource == "arn:r6")] | length') $(fus | jq '[.Statement[] | select(.Resource == "arn:r7")] | length')"

# ── 8. Ateliers EC2 et VPC : ressources partagées et nettoyage ────────────────────────────────────
section "8. Ateliers EC2 et VPC (faux aws)"
printf 'nom;prenom\nNdiaye;Fatou\nDiallo;Moussa\n' > "$W/etudiants.csv"; rm -f "$W/identifiants.csv"
lab() { PROF_USER=prof-demo "$ROOT/atelier.sh" preparer "$1" "$W/etudiants.csv" > "$TMP/lab.txt" 2>&1; }

nouvel_etat ec2
lab ec2 && pass "atelier.sh preparer ec2 s'exécute" || { fail "atelier.sh preparer ec2 s'exécute"; sed 's/^/      /' "$TMP/lab.txt"; }
eq "EC2 : le VPC par défaut est balisé atelier-partage, aucun VPC créé" "1 0" "$(appels 'create-tags .*--resources vpc-1 --tags Key=atelier-partage,Value=oui') $(appels 'ec2 create-vpc ')"
grep -q "quota de vCPU insuffisant en eu-west-3 : 5 pour 8" "$TMP/lab.txt" && pass "quota de vCPU trop bas : avertissement avec le besoin" || fail "quota de vCPU trop bas : avertissement avec le besoin"
echo 64.0 > "$FAKE_STATE/quota"; rm -f "$W/identifiants.csv"; : > "$FAKE_STATE/users"; lab ec2
grep -q "Quota de vCPU en eu-west-3 : 64 (besoin : 8)" "$TMP/lab.txt" && pass "quota suffisant : simple information" || fail "quota suffisant : simple information"

nouvel_etat vpc; touch "$FAKE_STATE/sans-vpc"; rm -f "$W/identifiants.csv"
lab vpc && pass "atelier.sh preparer vpc s'exécute" || { fail "atelier.sh preparer vpc s'exécute"; sed 's/^/      /' "$TMP/lab.txt"; }
eq "VPC partagé : 1 VPC, 2 sous-réseaux, 1 passerelle, 1 endpoint Instance Connect, 1 endpoint S3, 1 rôle" "1 2 1 1 1 1" "$(appels 'ec2 create-vpc ') $(appels 'ec2 create-subnet ') $(appels 'ec2 create-internet-gateway ') $(appels 'ec2 create-instance-connect-endpoint ') $(appels 'ec2 create-vpc-endpoint ') $(appels 'iam create-role ')"
eq "sans NAT=1 : ni adresse Elastic ni NAT Gateway (rien de facturé)" "0 0" "$(appels 'ec2 allocate-address') $(appels 'ec2 create-nat-gateway')"
NAT=1 lab vpc
eq "NAT=1 : 1 adresse Elastic et 1 NAT Gateway" "1 1" "$(appels 'ec2 allocate-address') $(appels 'ec2 create-nat-gateway')"

etat_a_nettoyer() {
  nouvel_etat "$1"
  touch "$FAKE_STATE/group-Atelier-VPC-Etudiants" "$FAKE_STATE/sg" "$FAKE_STATE/role-Atelier-VPC-FluxLogs"
  printf 'etu01-fatoundiaye\n' > "$FAKE_STATE/membres-Atelier-VPC-Etudiants"; printf 'etu01-fatoundiaye\n' > "$FAKE_STATE/users"
  printf 'i-1\n' > "$FAKE_STATE/instances"; printf 'sg-a\tsg-b\n' > "$FAKE_STATE/sg-etu"; echo sgr-1 > "$FAKE_STATE/security-group-rules"
  echo subnet-a > "$FAKE_STATE/subnets"; echo rtb-a > "$FAKE_STATE/route-tables"; echo acl-a > "$FAKE_STATE/network-acls"
  echo ami-a > "$FAKE_STATE/images"; echo snap-a > "$FAKE_STATE/images-snaps"; printf 'snap-a\tsnap-b\n' > "$FAKE_STATE/snapshots"
  echo vol-a > "$FAKE_STATE/volumes"; echo key-a > "$FAKE_STATE/key-pairs"; echo fl-a > "$FAKE_STATE/flow-logs"
  printf '/etu01/vpc-flux\t/etude/autre\n' > "$FAKE_STATE/journaux"
  echo nat-1 > "$FAKE_STATE/nat-gateways"; echo eipalloc-1 > "$FAKE_STATE/nat-adresses"
  echo vpce-1 > "$FAKE_STATE/vpc-endpoints"; echo rtb-a > "$FAKE_STATE/tables-endpoint"; echo eice-1 > "$FAKE_STATE/instance-connect-endpoints"
  echo igw-1 > "$FAKE_STATE/internet-gateways"
}
SUPPRIME='delete-|terminate-|revoke-|release-|detach-|deregister-|modify-|s3 rb'
# avant <motif A> <motif B> : « ok » si le premier appel A précède le premier appel B
avant() { awk -v a="$1" -v b="$2" '!x && $0 ~ a {x=NR} !y && $0 ~ b {y=NR} END {print (x && y && x < y) ? "ok" : "ko"}' "$FAKE_STATE/calls.log"; }

etat_a_nettoyer sim
"$ROOT/atelier.sh" nettoyer vpc > "$TMP/vpc-sim.txt" 2>&1
eq "nettoyage VPC en simulation : rien n'est supprimé ni modifié" "0" "$(grep -cE "$SUPPRIME" "$FAKE_STATE/calls.log" || true)"
eq "… mais les suppressions prévues sont listées (NAT, sous-réseau, groupe de journaux)" "oui oui oui" "$(for m in 'delete-nat-gateway' 'delete-subnet' 'delete-log-group'; do grep -q "simulation.*$m" "$TMP/vpc-sim.txt" && printf 'oui ' || printf 'non '; done | sed 's/ $//')"

etat_a_nettoyer go
"$ROOT/atelier.sh" nettoyer vpc --go > "$TMP/vpc-go.txt" 2>&1
eq "instances résiliées et attendues avant le réseau" "ok ok" "$(avant 'terminate-instances' 'wait instance-terminated') $(avant 'wait instance-terminated' 'delete-security-group')"
eq "règles retirées avant les groupes ; sous-réseaux supprimés avant tables et ACL" "ok ok ok" "$(avant 'revoke-security-group-ingress' 'delete-security-group') $(avant 'delete-subnet' 'delete-route-table') $(avant 'delete-subnet' 'delete-network-acl')"
eq "tables retirées de l'endpoint S3 partagé avant leur suppression" "ok" "$(avant 'modify-vpc-endpoint .*--remove-route-table-ids rtb-a' 'delete-route-table')"
eq "image désenregistrée ; chaque instantané supprimé une fois" "1 1 1" "$(appels 'deregister-image --region eu-west-3 --image-id ami-a') $(appels 'delete-snapshot --region eu-west-3 --snapshot-id snap-a') $(appels 'delete-snapshot --region eu-west-3 --snapshot-id snap-b')"
eq "volume, paire de clés et journal de flux supprimés" "1 1 1" "$(appels 'delete-volume --region eu-west-3 --volume-id vol-a') $(appels 'delete-key-pair --region eu-west-3 --key-pair-id key-a') $(appels 'delete-flow-logs --region eu-west-3 --flow-log-ids fl-a')"
eq "seuls les groupes de journaux /etuNN/ sont supprimés" "1 0" "$(appels 'logs delete-log-group --region eu-west-3 --log-group-name /etu01/vpc-flux') $(appels 'delete-log-group .*/etude/autre')"
eq "NAT supprimée en Région de l'atelier, puis son adresse libérée" "1 1 ok" "$(appels 'delete-nat-gateway ') $(appels 'release-address --region eu-west-3 --allocation-id eipalloc-1') $(avant 'wait nat-gateway-deleted' 'release-address')"
eq "sans --tout : le VPC partagé, son endpoint et son rôle sont conservés" "0 0 0" "$(appels 'ec2 delete-vpc ') $(appels 'delete-instance-connect-endpoint') $(appels 'iam delete-role --role-name Atelier-VPC-FluxLogs')"

etat_a_nettoyer tout
"$ROOT/atelier.sh" nettoyer vpc --go --tout > "$TMP/vpc-tout.txt" 2>&1
eq "--tout : endpoints, passerelle, VPC et rôle des journaux supprimés" "1 1 1 1 1" "$(appels 'delete-instance-connect-endpoint --region eu-west-3') $(appels 'delete-vpc-endpoints --region eu-west-3') $(appels 'delete-internet-gateway --region eu-west-3') $(appels 'ec2 delete-vpc --region eu-west-3 --vpc-id vpc-1') $(appels 'iam delete-role --role-name Atelier-VPC-FluxLogs')"

# ── 9. Énoncés .odt (tools/md2odt.py) ──────────────────────────────────────────────────────────────
section "9. Énoncés .odt depuis le Markdown (tools/md2odt.py)"
O="$TMP/odt"; mkdir -p "$O"
odt() { python3 -I "$R/tools/md2odt.py" "$@"; }
# odt_titre <fichier> : titre du document ; échoue si l'un des XML est mal formé
odt_titre() {
  python3 -I -c 'import re, sys, zipfile
from xml.dom import minidom
z = zipfile.ZipFile(sys.argv[1])
for n in ("content.xml", "styles.xml", "meta.xml", "META-INF/manifest.xml"): minidom.parseString(z.read(n))
print(re.search("<dc:title>(.*?)</dc:title>", z.read("meta.xml").decode()).group(1))' "$1"
}
for l in iam s3 ec2 vpc rds; do
  if odt "$l" -o "$O/$l.odt" > "$O/$l.txt" 2>&1; then
    eq "énoncé $l : XML bien formé, titre tiré du Markdown" "$(sed -n 's/^# //p' "$R/labs/$l/enonce/enonce.md" | head -1) (compte partagé)" "$(odt_titre "$O/$l.odt")"
  else fail "énoncé $l : génération"; sed 's/^/      /' "$O/$l.txt"; fi
done
eq "atelier sans document d'origine : en-tête à son nom, commentaires du gabarit absents" "1 0" "$(unzip -p "$O/rds.odt" styles.xml | grep -c '>Atelier RDS<') $(unzip -p "$O/rds.odt" content.xml | grep -c 'GABARIT')"
odt vpc -o "$O/vpc2.odt" > /dev/null 2>&1
cmp -s "$O/vpc.odt" "$O/vpc2.odt" && pass "régénérer un énoncé inchangé redonne le même fichier" || fail "régénérer un énoncé inchangé redonne le même fichier"
printf 'retouché à la main' > "$O/main.odt"
ko ".odt non écrit par le script : pas écrasé" "n'a pas été écrit par ce script" odt s3 -o "$O/main.odt"
eq "… et laissé tel quel" "retouché à la main" "$(cat "$O/main.odt")"
odt s3 -o "$O/main.odt" --force > /dev/null 2>&1 && odt s3 -o "$O/main.odt" > /dev/null 2>&1 \
  && pass "--force l'écrase ; ensuite le script le régénère sans --force" || fail "--force l'écrase ; ensuite le script le régénère sans --force"
printf '\n- a\n  - b\n' >> "$R/labs/rds/enonce/enonce.md"
ko "construction non gérée : arrêt avec le numéro de ligne" "enonce.md:[0-9]+ : liste ou bloc de code indenté" odt rds -o "$O/rds.odt"

printf '\n%d test(s)' "$TESTS"
if [ "$FAILS" -eq 0 ]; then printf ' : \033[32mtous réussis\033[0m.\n'; else printf ' : \033[31m%d en échec\033[0m.\n' "$FAILS"; exit 1; fi

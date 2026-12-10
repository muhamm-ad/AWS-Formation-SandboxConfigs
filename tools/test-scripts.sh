#!/usr/bin/env bash
# Tests des scripts SANS compte AWS : `make test` (ou tools/test-scripts.sh).
# Un faux `aws` (placé en tête du PATH) journalise les appels et simule les utilisateurs IAM.
# Couvre : lecture de la liste CSV (formats Excel), attribution stable des espaces etuNN, erreurs,
# identifiants.csv, scripts préparer-atelier.sh (atelier IAM, atelier généré depuis le gabarit, 2e atelier).
# Couvre aussi l'exécution locale (--profil, outils manquants, identifiants absents).
# Dépendances : bash ≥ 4.4, awk, sed (GNU), iconv, openssl.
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
  "iam get-policy")    [ -f "$S/policy" ] || rc=1 ;;
  "iam create-policy") touch "$S/policy" ;;
  "iam get-group")     [ -f "$S/group" ] || rc=1 ;;
  "iam create-group")  touch "$S/group" ;;
  "iam list-policy-versions") case "$*" in *"length(Versions)"*) echo 1 ;; esac ;;
  "ec2 describe-vpcs") echo vpc-1 ;;
  "ec2 describe-security-groups") if [ -f "$S/sg" ]; then echo sg-1; else echo None; fi ;;
  "ec2 create-security-group") touch "$S/sg"; echo sg-1 ;;
  "ec2 describe-managed-prefix-lists") echo pl-1 ;;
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
section "3. labs/iam/scripts/preparer-atelier.sh (faux aws)"
W="$TMP/classe"; mkdir -p "$W"; cp "$ROOT/labs/_lib/etudiants.exemple.csv" "$W/etudiants.csv"
nouvel_etat iam
iam() { PROF_USER=prof-demo "$ROOT/labs/iam/scripts/preparer-atelier.sh" "$@"; }

iam "$W/etudiants.csv" --plan > "$TMP/plan.txt" 2>&1
eq "--plan : aucune création, aucun fichier" "0 non" "$(appels 'iam create-') $([ -e "$W/identifiants.csv" ] && echo oui || echo non)"
grep -q 'etu05 .*Ba .*Marie Claire .*etu05-marieclaireba' "$TMP/plan.txt" && pass "--plan affiche le tableau (espace, nom, prénom, utilisateur)" || fail "--plan affiche le tableau (espace, nom, prénom, utilisateur)"

iam "$W/etudiants.csv" > "$TMP/run1.txt" 2>&1
eq "5 utilisateurs créés, 5 mots de passe" "5 5" "$(appels 'iam create-user') $(appels 'iam create-login-profile')"
eq "utilisateurs créés avec balise et limite" "5" "$(grep 'iam create-user' "$FAKE_STATE/calls.log" | grep -c -- '--permissions-boundary arn:aws:iam::123456789012:policy/Atelier-Etudiant .*Key=atelier-ns,Value=etu0')"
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
section "4. make new-lab + scripts d'un deuxième atelier (faux aws)"
R="$TMP/depot"; mkdir -p "$R"
tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$R" -xf -
( cd "$R" && tools/nouvel-atelier.sh s3 S3 >/dev/null 2>&1 ) && pass "tools/nouvel-atelier.sh s3 S3" || fail "tools/nouvel-atelier.sh s3 S3"
nouvel_etat s3
printf 'nom;prenom\nNdiaye;Fatou\nDiallo;Moussa\n' > "$W/etudiants.csv"
cp "$W/identifiants.csv" "$TMP/avant.csv"
printf 'etu01-fatoundiaye\netu02-moussadiallo\n' > "$FAKE_STATE/users"   # les étudiants existent déjà (créés par l'atelier IAM)
if PROF_USER=prof-demo "$R/labs/s3/scripts/preparer-atelier.sh" "$W/etudiants.csv" > "$TMP/s3.txt" 2>&1; then pass "labs/s3/scripts/preparer-atelier.sh s'exécute"
else fail "labs/s3/scripts/preparer-atelier.sh s'exécute"; sed 's/^/      /' "$TMP/s3.txt"; fi
eq "politique « Atelier-S3-Etudiant » créée une fois, groupe « Atelier-S3-Etudiants »" "1 1" "$(appels 'iam create-policy --policy-name Atelier-S3-Etudiant ') $(appels 'iam create-group --group-name Atelier-S3-Etudiants')"
eq "étudiants existants : nouvelle limite + groupe, pas de nouveau compte, identifiants.csv intact" "2 2 0 0" "$(appels 'put-user-permissions-boundary.*Atelier-S3-Etudiant') $(appels 'add-user-to-group.*Atelier-S3-Etudiants') $(appels 'iam create-user') $(diff -q "$W/identifiants.csv" "$TMP/avant.csv" >/dev/null && echo 0 || echo 1)"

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
NETT="$ROOT/labs/iam/scripts/nettoyer-atelier.sh"
if "$NETT" --profil sandbox > "$TMP/nett.txt" 2>&1; then pass "nettoyer-atelier.sh --profil sandbox (simulation)"; else fail "nettoyer-atelier.sh --profil sandbox (simulation)"; fi
eq "nettoyage : profil utilisé partout, rien supprimé en simulation" "profil=sandbox 0" "$(sort -u "$FAKE_STATE/profils.log") $(grep -cE 'delete-|terminate-|s3 rb' "$FAKE_STATE/calls.log" || true)"
ko "fichier en trop refusé (nettoyer)" "Argument inattendu : liste.csv" "$NETT" liste.csv
ko "option inconnue refusée (nettoyer, évite une faute de frappe sur --go)" "Option inconnue : --got" "$NETT" --got

export FAKE_SANS_IDENTITE=1
ko "identifiants absents : message clair (preparer)" "Identifiants AWS absents ou expirés" iam "$W/etudiants.csv" --plan
ko "identifiants absents : message clair (nettoyer)" "Identifiants AWS absents ou expirés" "$NETT"
unset FAKE_SANS_IDENTITE

SO="$TMP/sans-openssl"; mkdir -p "$SO"; for c in aws awk sed iconv; do ln -s "$(command -v "$c")" "$SO/$c"; done
ko "outil manquant (openssl) signalé" "Outils manquants : openssl" env PATH="$SO" "$BASH" -c 'source "$1"; etu_verifier_outils' _ "$LIB"
SB="$TMP/sed-bsd"; mkdir -p "$SB"; for c in aws awk iconv openssl; do ln -s "$(command -v "$c")" "$SB/$c"; done
printf '#!/bin/sh\nexit 1\n' > "$SB/sed"; chmod +x "$SB/sed"
ko "sed non GNU (macOS) signalé" "GNU sed est requis" env PATH="$SB" "$BASH" -c 'source "$1"; etu_verifier_outils' _ "$LIB"
if bash -c 'source "$1"; etu_verifier_outils' _ "$LIB" >/dev/null 2>&1; then pass "outils présents : aucun message"; else fail "outils présents : aucun message"; fi

printf '\n%d test(s)' "$TESTS"
if [ "$FAILS" -eq 0 ]; then printf ' : \033[32mtous réussis\033[0m.\n'; else printf ' : \033[31m%d en échec\033[0m.\n' "$FAILS"; exit 1; fi

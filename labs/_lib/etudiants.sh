#!/usr/bin/env bash
# Fonctions partagées par labs/_lib/preparer.sh : liste des étudiants en CSV (export d'Excel),
# attribution des espaces etuNN, écriture du CSV d'identifiants.
# Ce fichier se SOURCE, il ne s'exécute pas :
#   source "${ROOT}/labs/_lib/etudiants.sh"
# Dépendances : bash ≥ 4.4, awk, sed (GNU), iconv, openssl, aws. CloudShell les a toutes ; en local :
# docs/execution-locale.md (etu_verifier_outils les contrôle au démarrage).
#
# ── Liste d'entrée (CSV exporté d'Excel) ───────────────────────────────────────────────────────────
#   Colonnes reconnues par leur EN-TÊTE (1re ligne, majuscules et accents indifférents) :
#     nom ; prenom (ou prénom) ; etu (ou espace, facultatif : impose un espace, ex. etu07).
#   Les autres colonnes sont ignorées. Séparateur détecté tout seul (; , ou tabulation), encodage UTF-8
#   (avec ou sans BOM) ou Windows/Latin-1, fins de ligne Windows acceptées, lignes vides ignorées.
#   Limite : un nom ne peut pas contenir de « ; » ni de « , ».
#
# ── Attribution des espaces ────────────────────────────────────────────────────────────────────────
#   Pour chaque ligne, dans l'ordre de priorité :
#     1. colonne « etu » renseignée dans la liste ;
#     2. espace déjà attribué à la même personne (mêmes nom et prénom) dans le CSV d'identifiants ;
#     3. sinon le numéro libre suivant (plus grand numéro connu + 1), où « connu » = liste, CSV
#        d'identifiants et utilisateurs etuNN-* déjà présents dans IAM. Un numéro n'est jamais réutilisé.
#   Réordonner ou trier la liste dans Excel ne change donc pas les espaces des étudiants déjà créés,
#   tant que le CSV d'identifiants est conservé (ou renvoyé en entrée : il a les colonnes etu, nom, prenom).
#
# ── CSV de sortie (identifiants) ───────────────────────────────────────────────────────────────────
#   etu ; nom ; prenom ; utilisateur ; mot_de_passe_temporaire ; url_connexion
#   Séparateur « ; » par défaut (s'ouvre directement dans Excel en français), UTF-8 avec BOM.
#   CSV_SEP=, pour changer. CONTIENT DES MOTS DE PASSE : jamais versionné (voir .gitignore).

# shellcheck disable=SC2034  # variables globales lues par les scripts qui sourcent ce fichier

# bash ≥ 4.4 requis (tableaux associatifs, références de variables). macOS fournit bash 3.2 : brew install bash.
if [ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
  echo "bash ≥ 4.4 requis (version actuelle : ${BASH_VERSION}). macOS : brew install bash, puis relance avec ce bash." >&2
  exit 1
fi

ETU_SEP="${CSV_SEP:-;}"
ETU_ENTETE_SORTIE="etu nom prenom utilisateur mot_de_passe_temporaire url_connexion"
declare -gA ETU_DANS_REGISTRE=()   # espaces (etuNN) déjà présents dans le CSV d'identifiants

# ── Exécution en local (AWS CLI) ───────────────────────────────────────────────────────────────────
# Contrôle les outils nécessaires et arrête le script s'il en manque (CloudShell les a tous).
etu_verifier_outils() {
  local manque=() c
  for c in aws openssl iconv awk sed jq; do
    command -v "$c" >/dev/null 2>&1 || manque+=("$c")
  done
  if [ "${#manque[@]}" -gt 0 ]; then
    echo "Outils manquants : ${manque[*]}. Voir « Prérequis » dans docs/execution-locale.md." >&2
    exit 1
  fi
  if ! sed --version >/dev/null 2>&1; then
    echo "GNU sed est requis (macOS : brew install gnu-sed, puis place son dossier « gnubin » en tête du PATH)." >&2
    exit 1
  fi
}

# Options communes aux scripts, après la liste : --plan (affiche, ne crée rien) et --profil <nom> (profil AWS CLI,
# équivalent de AWS_PROFILE=<nom>). Définit PLAN_SEULEMENT.
etu_lire_options() {
  PLAN_SEULEMENT=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --plan) PLAN_SEULEMENT=1 ;;
      --profil)
        [ -n "${2:-}" ] || { echo "--profil demande un nom de profil AWS CLI." >&2; exit 2; }
        export AWS_PROFILE="$2"; shift ;;
      -*) echo "Option inconnue : $1 (options : --plan, --profil <nom>)" >&2; exit 2 ;;
      *)
        echo "Argument inattendu : $1" >&2
        echo "Un seul fichier de liste est attendu, en premier : ./atelier.sh preparer <atelier> liste.csv [--plan] [--profil <nom>]" >&2
        exit 2 ;;
    esac
    shift
  done
}

# Affiche l'identité AWS utilisée et le profil : à relire avant de créer quoi que ce soit (surtout en local, où le profil
# par défaut peut pointer vers un autre compte).
etu_afficher_identite() {
  local arn
  arn="$(aws sts get-caller-identity --query Arn --output text)" || {
    echo "Identifiants AWS absents ou expirés. En local : aws login --profile <nom> (voir docs/execution-locale.md)." >&2
    exit 1
  }
  echo "Identité AWS : ${arn} — profil : ${AWS_PROFILE:-(par défaut)}"
}

# Texte -> identifiant ASCII : « Fatou Ndiaye » -> fatou-ndiaye ; « Aïssatou » -> aissatou
# Table explicite (pas d'iconv) : même résultat quelle que soit la locale du système.
etu_slug() {
  printf '%s' "$1" | LC_ALL=C sed \
      -e 's/\xCC[\x80-\xBF]//g' -e 's/\xCD[\x80-\xAF]//g' \
      -e 's/à\|á\|â\|ã\|ä\|å\|À\|Á\|Â\|Ã\|Ä\|Å/a/g' -e 's/ç\|Ç/c/g' \
      -e 's/è\|é\|ê\|ë\|È\|É\|Ê\|Ë/e/g' -e 's/ì\|í\|î\|ï\|Ì\|Í\|Î\|Ï/i/g' \
      -e 's/ñ\|Ñ/n/g' -e 's/ò\|ó\|ô\|õ\|ö\|Ò\|Ó\|Ô\|Õ\|Ö/o/g' \
      -e 's/ù\|ú\|û\|ü\|Ù\|Ú\|Û\|Ü/u/g' -e 's/ý\|ÿ\|Ý/y/g' \
      -e 's/œ\|Œ/oe/g' -e 's/æ\|Æ/ae/g' -e 's/ß/ss/g' \
    | LC_ALL=C tr '[:upper:]' '[:lower:]' \
    | LC_ALL=C sed -e 's/[^a-z0-9]\+/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-40
}

# Nom d'utilisateur IAM : etuNN-<prénomnom> = prénom puis nom collés, sans accents, majuscules ni séparateurs.
#   « Fatou » « Ndiaye » -> etu01-fatoundiaye ; « Marie Claire » « Ba » -> etu05-marieclaireba
# 64 caractères au plus (limite IAM). Usage : etu_utilisateur etu01 "Fatou" "Ndiaye"
etu_utilisateur() {
  local nom_complet
  nom_complet="$(etu_slug "$2")$(etu_slug "$3")"
  printf '%s-%s\n' "$1" "${nom_complet//-/}" | cut -c1-64
}

# Clé d'identité d'une personne : nom et prénom sans accents ni majuscules
etu_cle() { printf '%s|%s' "$(etu_slug "$1")" "$(etu_slug "$2")"; }

etu_genpass() { echo "$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-16)Aa1!"; }

# Fichier CSV -> UTF-8, fins de ligne Unix, sans BOM (sur la sortie standard).
# Hors UTF-8, on suppose Windows-1252 (« CSV » d'Excel sous Windows), à défaut Latin-1 (qui accepte tous les octets).
etu_normaliser_csv() {
  if iconv -f UTF-8 -t UTF-8 "$1" >/dev/null 2>&1; then cat "$1"
  elif iconv -f CP1252 -t UTF-8 "$1" 2>/dev/null; then :
  else iconv -f ISO-8859-1 -t UTF-8 "$1"; fi \
    | tr -d '\r' | LC_ALL=C sed -e '1s/^\xEF\xBB\xBF//'
}

# Programme awk : CSV normalisé -> lignes « etu<US>nom<US>prenom » (US = caractère 037, qui n'est pas un blanc)
etu_programme_awk() {
  cat <<'AWK'
function nettoie(s) { gsub(/"/, "", s); gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
function cle(s,  t) {
  t = tolower(nettoie(s)); gsub(/é|É|è|È|ê|Ê/, "e", t); return t
}
BEGIN { err = 0 }
NR == 1 {
  l = $0; n1 = gsub(/;/, ";", l); l = $0; n2 = gsub(/,/, ",", l); l = $0; n3 = gsub(/\t/, "\t", l)
  sep = ";"; max = n1
  if (n2 > max) { sep = ","; max = n2 }
  if (n3 > max) { sep = "\t"; max = n3 }
  FS = sep; $0 = $0
  nf = NF
  for (i = 1; i <= NF; i++) {
    k = cle($i)
    if (k == "prenom") ip = i
    else if (k == "nom") inom = i
    else if (k == "etu" || k == "espace") ie = i
  }
  if (!ip) {
    printf "%s : colonne « prenom » introuvable. La 1re ligne doit être un en-tête (nom;prenom).\n", fichier > "/dev/stderr"
    err = 3; exit
  }
  next
}
{
  vide = 1
  for (i = 1; i <= NF; i++) if (nettoie($i) != "") vide = 0
  if (vide) next
  if (NF != nf) {
    printf "%s, ligne %d : %d colonnes au lieu de %d (un nom contient-il un « ; » ou une « , » ?)\n", fichier, NR, NF, nf > "/dev/stderr"
    err = 1; next
  }
  prenom = nettoie($ip); nom = inom ? nettoie($inom) : ""; etu = ie ? nettoie($ie) : ""
  if (prenom == "") { printf "%s, ligne %d : prénom vide\n", fichier, NR > "/dev/stderr"; err = 1; next }
  if (prenom ~ /[;,]/ || nom ~ /[;,]/) { printf "%s, ligne %d : « ; » et « , » interdits dans un nom\n", fichier, NR > "/dev/stderr"; err = 1; next }
  if (etu != "" && etu !~ /^etu[0-9][0-9]$/) { printf "%s, ligne %d : espace « %s » invalide (attendu : etu01 à etu99)\n", fichier, NR, etu > "/dev/stderr"; err = 1; next }
  printf "%s\037%s\037%s\n", etu, nom, prenom
}
END { exit err }
AWK
}

# etu_lire_csv <fichier> <tableau-etu> <tableau-nom> <tableau-prenom>   (noms de tableaux : variables du script appelant)
etu_lire_csv() {
  local __f="$1" __sortie __e __n __p
  local -n __te="$2" __tn="$3" __tp="$4"
  __te=(); __tn=(); __tp=()
  [ -f "$__f" ] || { echo "Fichier introuvable : $__f" >&2; return 1; }
  __sortie="$(etu_normaliser_csv "$__f" | awk -v fichier="$__f" "$(etu_programme_awk)")" || return 1
  [ -n "$__sortie" ] || return 0
  while IFS=$'\037' read -r __e __n __p; do
    __te+=("$__e"); __tn+=("$__n"); __tp+=("$__p")
  done <<< "$__sortie"
}

# etu_attribuer_espaces <csv-identifiants>
# Entrée : tableaux globaux L_ETU, L_NOM, L_PRENOM (lus avec etu_lire_csv). Sortie : tableau global ESPACES.
# Aucune modification AWS : on peut donc valider toute la liste avant de créer quoi que ce soit.
etu_attribuer_espaces() {
  local registre="$1"
  local -A reg=() own=() used=() vus=()
  local -a r_etu=() r_nom=() r_prenom=()
  local i k e n max total="${#L_NOM[@]}"
  ESPACES=(); ETU_DANS_REGISTRE=()

  # Attributions déjà faites (la dernière ligne d'une personne l'emporte)
  if [ -s "$registre" ]; then
    etu_lire_csv "$registre" r_etu r_nom r_prenom || return 1
    for i in "${!r_etu[@]}"; do
      [ -n "${r_etu[$i]}" ] || continue
      k="$(etu_cle "${r_nom[$i]}" "${r_prenom[$i]}")"
      reg[$k]="${r_etu[$i]}"; own[${r_etu[$i]}]="$k"; used[$((10#${r_etu[$i]#etu}))]=1
      ETU_DANS_REGISTRE[${r_etu[$i]}]=1
    done
  fi
  # Utilisateurs etuNN-* déjà présents dans IAM (numéros à ne pas réutiliser)
  IAM_ETU_USERS=()
  while IFS= read -r n; do
    if [ -n "$n" ]; then IAM_ETU_USERS+=("$n"); used[$((10#${n:3:2}))]=1; fi
  done < <(aws iam list-users --query 'Users[].UserName' --output text 2>/dev/null | tr '\t' '\n' | sed -n '/^etu[0-9][0-9]-/p')

  # 1re passe : doublons, espaces imposés par la liste, conflits
  for ((i = 0; i < total; i++)); do
    k="$(etu_cle "${L_NOM[$i]}" "${L_PRENOM[$i]}")"
    if [ -z "$(etu_slug "${L_PRENOM[$i]}")" ]; then
      echo "Prénom inutilisable (aucun caractère a-z ou 0-9) : « ${L_PRENOM[$i]} »" >&2; return 1
    fi
    if [ -n "${vus[$k]:-}" ]; then
      echo "Doublon dans la liste : ${L_NOM[$i]} ${L_PRENOM[$i]}" >&2; return 1
    fi
    vus[$k]=1
    ESPACES[i]=""
    e="${L_ETU[$i]}"
    [ -n "$e" ] || continue
    if [ -n "${reg[$k]:-}" ] && [ "${reg[$k]}" != "$e" ]; then
      echo "${L_NOM[$i]} ${L_PRENOM[$i]} a déjà l'espace ${reg[$k]} dans ${registre##*/} (la liste demande $e)." >&2; return 1
    fi
    if [ -n "${own[$e]:-}" ] && [ "${own[$e]}" != "$k" ]; then
      echo "L'espace $e est déjà attribué à une autre personne (${own[$e]//|/ }), pas à ${L_NOM[$i]} ${L_PRENOM[$i]}." >&2; return 1
    fi
    own[$e]="$k"; used[$((10#${e#etu}))]=1; ESPACES[i]="$e"
  done

  # 2e passe : espace déjà connu, sinon numéro libre suivant
  for ((i = 0; i < total; i++)); do
    [ -z "${ESPACES[$i]}" ] || continue
    k="$(etu_cle "${L_NOM[$i]}" "${L_PRENOM[$i]}")"
    if [ -n "${reg[$k]:-}" ]; then ESPACES[i]="${reg[$k]}"; continue; fi
    max=0
    for n in "${!used[@]}"; do
      if [ "$n" -gt "$max" ]; then max="$n"; fi
    done
    if [ "$max" -ge 99 ]; then echo "Plus d'espace libre : etu99 est atteint." >&2; return 1; fi
    max=$((max + 1)); used[$max]=1
    ESPACES[i]="$(printf 'etu%02d' "$max")"
  done
}

# Affiche ce que le script va faire, ligne par ligne, avant toute création.
# Retourne 1 si un étudiant « à créer » a le même prénom et le même nom qu'un utilisateur déjà présent sous un autre
# numéro (CSV d'identifiants perdu, liste modifiée…) : risque de second compte pour la même personne.
etu_afficher_plan() {
  local i u user suffixe statut doute=0 total="${#L_NOM[@]}"
  printf '  %-6s %-16s %-16s %-28s %s\n' "etu" "nom" "prénom" "utilisateur" "état"
  for ((i = 0; i < total; i++)); do
    user="$(etu_utilisateur "${ESPACES[$i]}" "${L_PRENOM[$i]}" "${L_NOM[$i]}")"; suffixe="${user#*-}"; statut="à créer"
    for u in "${IAM_ETU_USERS[@]}"; do
      if [ "$u" = "$user" ]; then statut="existe déjà"; fi
    done
    if [ "$statut" = "à créer" ]; then
      for u in "${IAM_ETU_USERS[@]}"; do
        if [[ "$u" == etu[0-9][0-9]-"$suffixe" ]]; then statut="⚠ $u existe déjà (même personne ? liste modifiée ?)"; doute=1; fi
      done
    fi
    printf '  %-6s %-16s %-16s %-28s %s\n' "${ESPACES[$i]}" "${L_NOM[$i]}" "${L_PRENOM[$i]}" "$user" "$statut"
  done
  [ "$doute" -eq 0 ]
}

# CSV de sortie : création (BOM + en-tête) ou reprise. Si le fichier existe, on garde SON séparateur.
etu_sortie_initialiser() {
  local f="$1" entete1
  if [ -s "$f" ]; then
    entete1="$(etu_normaliser_csv "$f" | sed -n '1p')"
    case "$entete1" in
      etu\;*) ETU_SEP=";" ;;
      etu,*)  ETU_SEP="," ;;
      *) echo "$f existe mais n'a pas le format attendu (1re colonne « etu »). Renomme-le ou déplace-le, puis relance." >&2; return 1 ;;
    esac
  else
    printf '\xEF\xBB\xBF' > "$f"
    local -a colonnes
    read -ra colonnes <<< "$ETU_ENTETE_SORTIE"
    (IFS="$ETU_SEP"; echo "${colonnes[*]}") >> "$f"
  fi
  chmod 600 "$f"
}

# etu_sortie_ajouter <fichier> <etu> <nom> <prenom> <utilisateur> <mot-de-passe> <url>
etu_sortie_ajouter() {
  local f="$1"; shift
  (IFS="$ETU_SEP"; echo "$*") >> "$f"
}

#!/bin/zsh
# Récupère sur le Mac les photos et vidéos de l'iPhone, par l'app PhotoRestore, par le câble ou le Wi-Fi.
#
#   ./export.sh /chemin/vers/destination            toute la photothèque
#   ./export.sh --limit 50 /chemin/vers/destination seulement les 50 éléments suivants (pour essayer)
#   ./export.sh --lot-size 500 /chemin/…            lots de 500 Mo au plus (1024 par défaut)
#   ./export.sh --since 2024-01-01 /chemin/…        seulement ce qui a été pris à partir de cette date
#
# Les originaux arrivent par lots dans <destination>/<lot>/, chacun avec un photorestore.json qui
# décrit ses éléments (date, favori, masqué, albums). Le dossier obtenu se restaure tel quel avec
# restore.sh.
#
# Configuration, par variables d'environnement ou dans un fichier `config.local` à côté du script :
#   DEVICE     identifiant de l'iPhone (voir `xcrun devicectl list devices`)
#   BUNDLE_ID  identifiant de l'app installée (celui choisi à la compilation)
#   PHOTORESTORE_LANG  langue des messages, fr ou en (par défaut celle du terminal)
#
# Transport : par défaut le câble, avec `xcrun devicectl` (Xcode). Pour passer par le Wi-Fi, sans
# devicectl :
#   PHOTORESTORE_TRANSPORT=network
#   PHOTORESTORE_COPY   chemin de l'outil de copie : le binaire de l'app Mac,
#                       PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac
#   PHOTORESTORE_CODE   code affiché par PhotoRestore sur l'iPhone
#   PHOTORESTORE_PEER   nom de l'iPhone sur le réseau (facultatif s'il n'y en a qu'un)
# DEVICE et BUNDLE_ID ne servent alors pas.
#
# Le script peut être relancé après une interruption : il reprend au premier lot non confirmé, sans
# redemander ce qui est déjà reçu et vérifié (liste tenue dans <destination>/.photorestore/done.txt).
set -u

HERE="${0:A:h}"
# Lancé par l'app Mac, tout vient de l'environnement : on ne charge pas de fichier à côté du script.
[[ -z "${PHOTORESTORE_MACHINE:-}" && -f "$HERE/config.local" ]] && source "$HERE/config.local"

# Langue des messages : PHOTORESTORE_LANG (fr ou en), sinon celle du terminal, sinon celle du Mac.
# Tout ce qui n'est pas du français est affiché en anglais.
pr_lang=${PHOTORESTORE_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}
[[ -z "$pr_lang" ]] && pr_lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2s/[^a-zA-Z]*\([a-zA-Z]*\).*/\1/p')
[[ "$pr_lang" == fr* ]] && pr_lang=fr || pr_lang=en

# say <clé> [arguments…] : affiche le message dans la langue retenue.
say() { local key=$1; shift; printf "${M[$key]}\n" "$@"; }
# machine <événement> [champs…] : ligne « @pr », séparée par des tabulations, que l'app Mac lit
# pour suivre l'avancement. Elle ne dépend pas de la langue et n'est émise que si l'app le demande
# (PHOTORESTORE_MACHINE=1). Si ces lignes changent, modifier PhotoRestoreMac/Transfer.swift avec.
machine() {
  [[ -n "${PHOTORESTORE_MACHINE:-}" ]] || return 0
  # Un champ ne doit pas pouvoir fabriquer une autre ligne « @pr » ni décaler les champs.
  local IFS=$'\t' field
  local -a clean
  for field in "$@"; do clean+=("${field//[$'\n\r\t']/ }"); done
  print -r -- "@pr"$'\t'"${clean[*]}"
}
# Vérifie l'iPhone et le code avant de commencer : un code faux ne doit pas faire attendre indéfiniment.
check_link() {
  "$PHOTORESTORE_COPY" --copy check
  local rc=$?
  (( rc == 0 )) && return 0
  machine link-error "$rc"
  exit 1
}

typeset -A M
if [[ $pr_lang == fr ]]; then
  M=(
    usage           "Usage : ./export.sh [options] <dossier de destination>\n  --limit N          seulement les N éléments suivants (pour essayer)\n  --lot-size Mo      taille maximale d'un lot en Mo (1024 par défaut)\n  --lot-count N      nombre maximal d'éléments par lot (500 par défaut)\n  --since AAAA-MM-JJ seulement ce qui a été pris à partir de cette date\nLe dossier obtenu se restaure tel quel avec restore.sh. Voir l'en-tête du script pour la configuration."
    need_number     "%s demande un nombre"
    need_size       "--lot-size demande une taille en Mo"
    need_date       "--since demande une date AAAA-MM-JJ"
    unknown_option  "Option inconnue : %s"
    not_a_number    "Valeur numérique attendue : %s"
    bad_date        "Date illisible : %s (attendu AAAA-MM-JJ)"
    positive        "--lot-size et --lot-count doivent être supérieurs à 0"
    missing_dest    "Indique le dossier de destination"
    missing_copy    "PHOTORESTORE_COPY manquant : chemin du binaire de l'app Mac (…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac)"
    missing_code    "PHOTORESTORE_CODE manquant : code affiché par PhotoRestore sur l'iPhone"
    missing_device  "DEVICE manquant : identifiant de l'iPhone (xcrun devicectl list devices)"
    missing_bundle  "BUNDLE_ID manquant : identifiant de l'app PhotoRestore installée"
    start           "Export vers %s (%s éléments déjà reçus). Garde l'iPhone déverrouillé, PhotoRestore au premier plan."
    unreachable     "iPhone injoignable (verrouillé, débranché, ou app non installée ?). Nouvel essai dans 10 s…"
    app_restarted   "[%s] l'app a été relancée, demande renvoyée… %s"
    lot_unreachable "[%s] iPhone injoignable, en attente… %s"
    total           "À exporter : %s éléments au total, dont %s déjà reçus."
    wrong_count     "[%s] %s fichiers reçus au lieu de %s"
    wrong_file      "[%s] fichier manquant ou de mauvaise taille : %s"
    copy_failed     "[%s] échec de la copie depuis l'iPhone (essai %s)"
    lot_lost        "[%s] impossible de récupérer ce lot. Rien n'est perdu : relance le script pour reprendre."
    lot_received    "[%s] reçu et vérifié : %s éléments, %s fichiers (%s), %s échecs — %s"
    ack_failed      "[%s] accusé de réception non envoyé, nouvel essai dans 10 s…"
    stopped_by_app  "Export arrêté par l'app : %s"
    finished        "Export terminé."
    sum_since       "  Éléments depuis le %s : %s"
    sum_library     "  Photothèque de l'iPhone   : %s éléments"
    sum_received    "  Reçus pendant cet export  : %s"
    sum_before      "  Déjà reçus auparavant     : %s"
    sum_failed      "  Échecs                    : %s"
    failed_detail   "  Détail des échecs dans %s (identifiant, nom, raison) ; ils seront retentés au prochain lancement."
    count_ok        "  Compte bon : %s + %s + %s = %s."
    count_bad       "  ATTENTION : %s + %s + %s ne fait pas %s. Relance le script pour compléter."
    restore_hint    "Pour remettre ces photos sur un iPhone : ./restore.sh \"%s\""
  )
else
  M=(
    usage           "Usage: ./export.sh [options] <destination folder>\n  --limit N          only the next N items (to try it out)\n  --lot-size MB      maximum size of a batch in MB (1024 by default)\n  --lot-count N      maximum number of items per batch (500 by default)\n  --since YYYY-MM-DD only what was taken from that date on\nThe resulting folder can be restored as is with restore.sh. See the header of the script for configuration."
    need_number     "%s needs a number"
    need_size       "--lot-size needs a size in MB"
    need_date       "--since needs a date, YYYY-MM-DD"
    unknown_option  "Unknown option: %s"
    not_a_number    "A number was expected: %s"
    bad_date        "Cannot read the date: %s (expected YYYY-MM-DD)"
    positive        "--lot-size and --lot-count must be greater than 0"
    missing_dest    "Give the destination folder"
    missing_copy    "PHOTORESTORE_COPY is missing: path of the Mac app binary (…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac)"
    missing_code    "PHOTORESTORE_CODE is missing: the code shown by PhotoRestore on the iPhone"
    missing_device  "DEVICE is missing: identifier of the iPhone (xcrun devicectl list devices)"
    missing_bundle  "BUNDLE_ID is missing: identifier of the installed PhotoRestore app"
    start           "Exporting to %s (%s items already received). Keep the iPhone unlocked, with PhotoRestore in the foreground."
    unreachable     "Cannot reach the iPhone (locked, unplugged, or app not installed?). Trying again in 10 s…"
    app_restarted   "[%s] the app was relaunched, request sent again… %s"
    lot_unreachable "[%s] cannot reach the iPhone, waiting… %s"
    total           "To export: %s items in total, %s of them already received."
    wrong_count     "[%s] %s files received instead of %s"
    wrong_file      "[%s] file missing or of the wrong size: %s"
    copy_failed     "[%s] copy from the iPhone failed (attempt %s)"
    lot_lost        "[%s] this batch could not be retrieved. Nothing is lost: run the script again to resume."
    lot_received    "[%s] received and verified: %s items, %s files (%s), %s failures — %s"
    ack_failed      "[%s] acknowledgement not sent, trying again in 10 s…"
    stopped_by_app  "Export stopped by the app: %s"
    finished        "Export finished."
    sum_since       "  Items since %s : %s"
    sum_library     "  iPhone photo library      : %s items"
    sum_received    "  Received during this run  : %s"
    sum_before      "  Already received before   : %s"
    sum_failed      "  Failures                  : %s"
    failed_detail   "  Details of the failures in %s (identifier, name, reason); they will be retried on the next run."
    count_ok        "  Count checks out: %s + %s + %s = %s."
    count_bad       "  WARNING: %s + %s + %s does not make %s. Run the script again to complete."
    restore_hint    "To put these photos back on an iPhone: ./restore.sh \"%s\""
  )
fi

limit=0
lot_mb=1024
lot_count=500
since=""
since_epoch=""
dest=""
while (( $# > 0 )); do
  case "$1" in
    --limit) (( $# > 1 )) || { say need_number --limit >&2; exit 2; }; limit=$2; shift 2 ;;
    --lot-size) (( $# > 1 )) || { say need_size >&2; exit 2; }; lot_mb=$2; shift 2 ;;
    --since) (( $# > 1 )) || { say need_date >&2; exit 2; }; since=$2; shift 2 ;;
    --lot-count) (( $# > 1 )) || { say need_number --lot-count >&2; exit 2; }; lot_count=$2; shift 2 ;;
    -h|--help) say usage; exit 0 ;;
    -*) say unknown_option "$1" >&2; exit 2 ;;
    *) dest=$1; shift ;;
  esac
done
for n in "$limit" "$lot_mb" "$lot_count"; do
  [[ "$n" == <-> ]] || { say not_a_number "$n" >&2; exit 2; }
done
if [[ -n "$since" ]]; then
  since_epoch=$(date -j -f '%Y-%m-%d %H:%M:%S' "$since 00:00:00" +%s 2>/dev/null) \
    || { say bad_date "$since" >&2; exit 2; }
fi
(( lot_mb > 0 && lot_count > 0 )) || { say positive >&2; exit 2; }

[[ -n "$dest" ]] || { say missing_dest >&2; exit 2; }
if [[ "${PHOTORESTORE_TRANSPORT:-cable}" == network ]]; then
  # Par le Wi-Fi : l'outil de copie de l'app Mac remplace devicectl, avec les mêmes arguments.
  [[ -n "${PHOTORESTORE_COPY:-}" ]] || { say missing_copy >&2; exit 1; }
  [[ -n "${PHOTORESTORE_CODE:-}" ]] || { say missing_code >&2; exit 1; }
  export PHOTORESTORE_CODE
  export PHOTORESTORE_LANG=$pr_lang
  [[ -n "${PHOTORESTORE_PEER:-}" ]] && export PHOTORESTORE_PEER
  check_link
else
  [[ -n "${DEVICE:-}" ]] || { say missing_device >&2; exit 1; }
  [[ -n "${BUNDLE_ID:-}" ]] || { say missing_bundle >&2; exit 1; }
fi

mkdir -p "$dest" || exit 1
DEST=${dest:A}
META="$DEST/.photorestore"
mkdir -p "$META"
touch "$META/done.txt"

dc() {
  local direction=$1; shift
  if [[ "${PHOTORESTORE_TRANSPORT:-cable}" == network ]]; then
    "$PHOTORESTORE_COPY" --copy "$direction" "$@" >/dev/null 2>&1
  else
    xcrun devicectl device copy "$direction" --device "$DEVICE" \
      --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" --quiet "$@" >/dev/null 2>&1
  fi
}

# Les lots s'appellent <préfixe>-0001, -0002… Le préfixe est fixé au premier export vers ce dossier.
[[ -s "$META/prefix" ]] || print -r -- "export-$(date +%Y%m%d)" > "$META/prefix"
prefix=$(<"$META/prefix")
# Ce nom sert à construire des chemins que le script déplace et supprime : un dossier préparé par un
# tiers ne doit pas pouvoir les faire sortir de la destination.
[[ "$prefix" =~ '^[A-Za-z0-9_-]+$' ]] || { prefix="export-$(date +%Y%m%d)"; print -r -- "$prefix" > "$META/prefix"; }

# Prochain numéro : un de plus que le dernier lot présent.
n=1
for d in "$DEST/$prefix"-<->(/N); do
  k=$(( 10#${${d:t}##*-} ))
  (( k >= n )) && n=$(( k + 1 ))
done
# Un lot à moitié copié lors d'une exécution précédente n'a jamais été confirmé : on le jette.
rm -rf "$DEST/$prefix"-<->.partial(/N)

run_id=$(uuidgen)
request="$META/request"
send_request() {
  {
    printf '#id\t%s\n' "$run_id"
    printf '#prefix\t%s\n' "$prefix"
    printf '#first\t%d\n' "$n"
    printf '#limit\t%d\n' "$remaining_limit"
    printf '#max\t%d\n' $(( lot_mb * 1024 * 1024 ))
    printf '#count\t%d\n' "$lot_count"
    [[ -n "$since_epoch" ]] && printf '#since\t%s\n' "$since_epoch"
    sed 's/^/done	/' "$META/done.txt"
  } > "$request"
  dc to --source "$request" --destination "Documents/export/request"
}

remaining_limit=$limit
already=$(wc -l < "$META/done.txt" | tr -d ' ')
say start "$DEST" "$already"
until send_request; do
  say unreachable >&2
  machine unreachable
  machine retry-in 10
  sleep 10
done

: > "$META/failed.txt"
received=0
library=""
before=""
announced=""
while true; do
  lot=$(printf '%s-%04d' "$prefix" "$n")
  ready="$META/$lot.ready"

  # Attend que l'app ait fini de préparer le lot. Si l'app a été relancée entre-temps, elle a oublié
  # l'export : son fichier d'état ne porte plus notre identifiant, et on lui renvoie la demande.
  polls=0
  down=0
  until dc from --source "Documents/export/out/$lot.ready" --destination "$ready" \
        && grep -q "$run_id" "$ready" 2>/dev/null; do
    rm -f "$ready"
    (( down )) && machine retry-in 5
    sleep 5
    polls=$(( polls + 1 ))
    if (( polls % 6 == 0 )); then
      if dc from --source "Documents/export/status" --destination "$META/status"; then
        down=0
        if ! grep -q "$run_id" "$META/status" 2>/dev/null; then
          # Les échecs notés jusqu'ici seront retentés par la nouvelle demande.
          say app_restarted "$lot" "$(date +%H:%M:%S)"
          machine app-restarted "$lot"
          : > "$META/failed.txt"
          send_request
        fi
      else
        say lot_unreachable "$lot" "$(date +%H:%M:%S)" >&2
        machine unreachable "$lot"
        down=1
      fi
      rm -f "$META/status"
    fi
  done

  files=$(grep -c '^file	' "$ready")
  assets=$(grep -c '^asset	' "$ready")
  failed=$(grep -c '^failed	' "$ready")
  # Ce fichier vient de l'iPhone : rien de ce qu'il contient ne doit atteindre un calcul sans avoir
  # été vérifié, car zsh exécute les commandes glissées dans une expression arithmétique.
  library=$(awk -F'\t' '$1=="#library"{print $2; exit}' "$ready")
  [[ "$library" =~ '^[0-9]+$' ]] || library=""
  # Ce que le Mac avait déjà au début de cet export (première réponse de l'app).
  [[ -z "$before" ]] && before=$(awk -F'\t' '$1=="#before"{print $2; exit}' "$ready")
  [[ "$before" =~ '^[0-9]+$' ]] || before=""
  end=$(awk -F'\t' '$1=="#end"{print $2; exit}' "$ready")
  error=$(awk -F'\t' '$1=="#error"{print $2}' "$ready")
  grep '^failed	' "$ready" | cut -f2- >> "$META/failed.txt"
  if [[ -z "$announced" && -n "$library" ]]; then
    say total "$library" "${before:-0}"
    machine total "$library" "${before:-0}"
    announced=1
  fi

  if (( files > 0 )); then
    # Copie puis vérification : nombre de fichiers, et taille de chacun, contre la liste de l'app.
    # Une copie qui échoue parce que l'iPhone ne répond plus n'est pas un essai perdu : on attend son
    # retour. Si l'app a été relancée entre-temps, le lot n'existe plus : on renvoie la demande et on
    # attend de nouveau ce même lot. Seuls les vrais échecs de copie ou de vérification sont comptés.
    ok=0
    redo=0
    try=1
    while (( try <= 5 )); do
      rm -rf "$DEST/$lot.partial"
      if dc from --source "Documents/export/out/$lot" --destination "$DEST/$lot.partial"; then
        ok=1
        got=$(find "$DEST/$lot.partial" -type f | wc -l | tr -d ' ')
        (( got == files )) || { say wrong_count "$lot" "$got" "$files" >&2; ok=0; }
        if (( ok )); then
          while IFS=$'\t' read -r kind fname fsize fepoch; do
            [[ "$kind" == file ]] || continue
            if [[ ! "$fsize" =~ '^[0-9]+$' || ! "$fepoch" =~ '^-?[0-9]+$' || -z "$fname" || "$fname" == */* || "$fname" == .* ]]; then
              say wrong_file "$lot" "${fname//[^[:print:]]/?}" >&2
              ok=0
              break
            fi
            f="$DEST/$lot.partial/$fname"
            if [[ ! -f "$f" ]] || (( $(stat -f '%z' "$f") != fsize )); then
              say wrong_file "$lot" "$fname" >&2
              ok=0
              break
            fi
            # Le fichier reprend la date de prise de vue : utile hors de PhotoRestore aussi.
            (( fepoch > 0 )) && touch -t "$(date -r "$fepoch" +%Y%m%d%H%M.%S)" "$f"
          done < "$ready"
        fi
      else
        say copy_failed "$lot" "$try" >&2
      fi
      (( ok )) && break
      if dc from --source "Documents/export/status" --destination "$META/status"; then
        if ! grep -q "$run_id" "$META/status" 2>/dev/null; then
          redo=1
          break
        fi
        try=$(( try + 1 ))
        machine copy-retry "$lot"
      else
        say lot_unreachable "$lot" "$(date +%H:%M:%S)" >&2
        machine unreachable "$lot"
      fi
      rm -f "$META/status"
      machine retry-in 10
      sleep 10
    done
    if (( redo )); then
      rm -rf "$DEST/$lot.partial"
      rm -f "$ready" "$META/status"
      say app_restarted "$lot" "$(date +%H:%M:%S)"
      machine app-restarted "$lot"
      : > "$META/failed.txt"
      until send_request; do
        machine unreachable "$lot"
        machine retry-in 10
        sleep 10
      done
      continue
    fi
    if (( ! ok )); then
      rm -rf "$DEST/$lot.partial"
      say lot_lost "$lot" >&2
      machine lot-lost "$lot"
      exit 1
    fi
    mv "$DEST/$lot.partial" "$DEST/$lot"
    grep '^asset	' "$ready" | cut -f2- >> "$META/done.txt"
    received=$(( received + assets ))
    size=$(du -sh "$DEST/$lot" | cut -f1 | tr -d ' ')
    say lot_received "$lot" "$assets" "$files" "$size" "$failed" "$(date +%H:%M:%S)"
    machine lot-received "$lot" "$assets" "$files" "$failed"
    (( limit > 0 )) && remaining_limit=$(( limit - received ))
  fi
  n=$(( n + 1 ))

  # Accusé de réception : l'app supprime le lot de l'iPhone et prépare le suivant.
  print -r -- "$run_id" > "$META/ack"
  until dc to --source "$META/ack" --destination "Documents/export/out/$lot.ack"; do
    say ack_failed "$lot" >&2
    machine copy-retry "$lot"
    machine retry-in 10
    sleep 10
  done
  rm -f "$ready" "$META/ack"

  if [[ -n "$error" ]]; then
    say stopped_by_app "$error" >&2
    machine stopped-by-app "$error"
    exit 1
  fi
  [[ "$end" == 1 ]] && break
done
rm -f "$request"

total_failed=$(wc -l < "$META/failed.txt" | tr -d ' ')
machine failures "$total_failed"
echo
say finished
if [[ -n "$since" ]]; then
  say sum_since "$since" "${library:-?}"
else
  say sum_library "${library:-?}"
fi
say sum_received "$received"
say sum_before "${before:-0}"
say sum_failed "$total_failed"
if (( total_failed > 0 )); then
  say failed_detail "$META/failed.txt"
fi
if (( limit == 0 )) && [[ -n "$library" ]]; then
  if (( received + ${before:-0} + total_failed == library )); then
    say count_ok "$received" "${before:-0}" "$total_failed" "$library"
  else
    say count_bad "$received" "${before:-0}" "$total_failed" "$library" >&2
  fi
fi
say restore_hint "$DEST"

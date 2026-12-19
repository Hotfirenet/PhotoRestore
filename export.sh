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
[[ -f "$HERE/config.local" ]] && source "$HERE/config.local"

limit=0
lot_mb=1024
lot_count=500
since=""
since_epoch=""
dest=""
while (( $# > 0 )); do
  case "$1" in
    --limit) limit=${2:?--limit demande un nombre}; shift 2 ;;
    --lot-size) lot_mb=${2:?--lot-size demande une taille en Mo}; shift 2 ;;
    --since) since=${2:?--since demande une date AAAA-MM-JJ}; shift 2 ;;
    --lot-count) lot_count=${2:?--lot-count demande un nombre}; shift 2 ;;
    -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Option inconnue : $1" >&2; exit 2 ;;
    *) dest=$1; shift ;;
  esac
done
for n in "$limit" "$lot_mb" "$lot_count"; do
  [[ "$n" == <-> ]] || { echo "Valeur numérique attendue : $n" >&2; exit 2; }
done
if [[ -n "$since" ]]; then
  since_epoch=$(date -j -f '%Y-%m-%d %H:%M:%S' "$since 00:00:00" +%s 2>/dev/null) \
    || { echo "Date illisible : $since (attendu AAAA-MM-JJ)" >&2; exit 2; }
fi
(( lot_mb > 0 && lot_count > 0 )) || { echo "--lot-size et --lot-count doivent être supérieurs à 0" >&2; exit 2; }

: "${dest:?Indique le dossier de destination}"
if [[ "${PHOTORESTORE_TRANSPORT:-cable}" == network ]]; then
  # Par le Wi-Fi : l'outil de copie de l'app Mac remplace devicectl, avec les mêmes arguments.
  : "${PHOTORESTORE_COPY:?PHOTORESTORE_COPY manquant : chemin du binaire de l'app Mac (…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac)}"
  : "${PHOTORESTORE_CODE:?PHOTORESTORE_CODE manquant : code affiché par PhotoRestore sur l'iPhone}"
  export PHOTORESTORE_CODE
  [[ -n "${PHOTORESTORE_PEER:-}" ]] && export PHOTORESTORE_PEER
  # Vérifie tout de suite l'iPhone et le code : un code faux ne doit pas faire attendre indéfiniment.
  "$PHOTORESTORE_COPY" --copy check || exit 1
else
  : "${DEVICE:?DEVICE manquant : identifiant de l'iPhone (xcrun devicectl list devices)}"
  : "${BUNDLE_ID:?BUNDLE_ID manquant : identifiant de l'app PhotoRestore installée}"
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
echo "Export vers $DEST ($already éléments déjà reçus). Garde l'iPhone déverrouillé, PhotoRestore au premier plan."
until send_request; do
  echo "iPhone injoignable (verrouillé, débranché, ou app non installée ?). Nouvel essai dans 10 s…" >&2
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
  until dc from --source "Documents/export/out/$lot.ready" --destination "$ready" \
        && grep -q "$run_id" "$ready" 2>/dev/null; do
    rm -f "$ready"
    sleep 5
    polls=$(( polls + 1 ))
    if (( polls % 6 == 0 )); then
      if dc from --source "Documents/export/status" --destination "$META/status"; then
        if ! grep -q "$run_id" "$META/status" 2>/dev/null; then
          # Les échecs notés jusqu'ici seront retentés par la nouvelle demande.
          echo "[$lot] l'app a été relancée, demande renvoyée… $(date +%H:%M:%S)"
          : > "$META/failed.txt"
          send_request
        fi
      else
        echo "[$lot] iPhone injoignable, en attente… $(date +%H:%M:%S)" >&2
      fi
      rm -f "$META/status"
    fi
  done

  files=$(grep -c '^file	' "$ready")
  assets=$(grep -c '^asset	' "$ready")
  failed=$(grep -c '^failed	' "$ready")
  library=$(awk -F'\t' '$1=="#library"{print $2}' "$ready")
  # Ce que le Mac avait déjà au début de cet export (première réponse de l'app).
  [[ -z "$before" ]] && before=$(awk -F'\t' '$1=="#before"{print $2}' "$ready")
  end=$(awk -F'\t' '$1=="#end"{print $2}' "$ready")
  error=$(awk -F'\t' '$1=="#error"{print $2}' "$ready")
  grep '^failed	' "$ready" | cut -f2- >> "$META/failed.txt"
  if [[ -z "$announced" && -n "$library" ]]; then
    echo "À exporter : $library éléments au total, dont ${before:-0} déjà reçus."
    announced=1
  fi

  if (( files > 0 )); then
    # Copie puis vérification : nombre de fichiers, et taille de chacun, contre la liste de l'app.
    ok=0
    for try in 1 2 3 4 5; do
      rm -rf "$DEST/$lot.partial"
      if dc from --source "Documents/export/out/$lot" --destination "$DEST/$lot.partial"; then
        ok=1
        got=$(find "$DEST/$lot.partial" -type f | wc -l | tr -d ' ')
        (( got == files )) || { echo "[$lot] $got fichiers reçus au lieu de $files" >&2; ok=0; }
        if (( ok )); then
          while IFS=$'\t' read -r kind fname fsize fepoch; do
            [[ "$kind" == file ]] || continue
            f="$DEST/$lot.partial/$fname"
            if [[ ! -f "$f" ]] || (( $(stat -f '%z' "$f") != fsize )); then
              echo "[$lot] fichier manquant ou de mauvaise taille : $fname" >&2
              ok=0
              break
            fi
            # Le fichier reprend la date de prise de vue : utile hors de PhotoRestore aussi.
            (( fepoch > 0 )) && touch -t "$(date -r "$fepoch" +%Y%m%d%H%M.%S)" "$f"
          done < "$ready"
        fi
      else
        echo "[$lot] échec de la copie depuis l'iPhone (essai $try)" >&2
      fi
      (( ok )) && break
      sleep 10
    done
    if (( ! ok )); then
      rm -rf "$DEST/$lot.partial"
      echo "[$lot] impossible de récupérer ce lot. Rien n'est perdu : relance le script pour reprendre." >&2
      exit 1
    fi
    mv "$DEST/$lot.partial" "$DEST/$lot"
    grep '^asset	' "$ready" | cut -f2- >> "$META/done.txt"
    received=$(( received + assets ))
    size=$(du -sh "$DEST/$lot" | cut -f1 | tr -d ' ')
    echo "[$lot] reçu et vérifié : $assets éléments, $files fichiers ($size), $failed échecs — $(date +%H:%M:%S)"
    (( limit > 0 )) && remaining_limit=$(( limit - received ))
  fi
  n=$(( n + 1 ))

  # Accusé de réception : l'app supprime le lot de l'iPhone et prépare le suivant.
  print -r -- "$run_id" > "$META/ack"
  until dc to --source "$META/ack" --destination "Documents/export/out/$lot.ack"; do
    echo "[$lot] accusé de réception non envoyé, nouvel essai dans 10 s…" >&2
    sleep 10
  done
  rm -f "$ready" "$META/ack"

  if [[ -n "$error" ]]; then
    echo "Export arrêté par l'app : $error" >&2
    exit 1
  fi
  [[ "$end" == 1 ]] && break
done
rm -f "$request"

total_failed=$(wc -l < "$META/failed.txt" | tr -d ' ')
echo
echo "Export terminé."
if [[ -n "$since" ]]; then
  echo "  Éléments depuis le $since : ${library:-?}"
else
  echo "  Photothèque de l'iPhone   : ${library:-?} éléments"
fi
echo "  Reçus pendant cet export  : $received"
echo "  Déjà reçus auparavant     : ${before:-0}"
echo "  Échecs                    : $total_failed"
if (( total_failed > 0 )); then
  echo "  Détail des échecs dans $META/failed.txt (identifiant, nom, raison) ; ils seront retentés au prochain lancement."
fi
if (( limit == 0 )) && [[ -n "$library" ]]; then
  if (( received + ${before:-0} + total_failed == library )); then
    echo "  Compte bon : $received + ${before:-0} + $total_failed = $library."
  else
    echo "  ATTENTION : $received + ${before:-0} + $total_failed ne fait pas $library. Relance le script pour compléter." >&2
  fi
fi
echo "Pour remettre ces photos sur un iPhone : ./restore.sh \"$DEST\""

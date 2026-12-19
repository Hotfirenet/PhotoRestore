#!/bin/zsh
# Envoie des lots de photos à l'app PhotoRestore sur l'iPhone et attend la fin de chaque import.
#
#   ./restore.sh /chemin/vers/sauvegarde          tous les sous-dossiers (100APPLE, 101APPLE…)
#   ./restore.sh /chemin/lot1 /chemin/lot2 …      seulement ces dossiers (chacun = un lot)
#
# Configuration, par variables d'environnement ou dans un fichier `config.local` à côté du script :
#   DEVICE     identifiant de l'iPhone (voir `xcrun devicectl list devices`)
#   BUNDLE_ID  identifiant de l'app installée (celui choisi à la compilation)
#   SOURCE     dossier de sauvegarde utilisé quand aucun argument n'est donné
#   PHOTORESTORE_STATE  dossier où noter les lots terminés (par défaut `state/` à côté du script)
#   PHOTORESTORE_LANG   langue des messages, fr ou en (par défaut celle du terminal)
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
# Un dossier produit par export.sh se restaure tel quel : chaque lot contient un photorestore.json,
# dont l'app se sert pour remettre les dates, les favoris et les albums.
#
# Un lot déjà terminé (state/<lot>.json présent) est sauté : le script peut être relancé sans risque.
# Rien n'est modifié ni supprimé dans le dossier source.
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
    missing_copy    "PHOTORESTORE_COPY manquant : chemin du binaire de l'app Mac (…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac)"
    missing_code    "PHOTORESTORE_CODE manquant : code affiché par PhotoRestore sur l'iPhone"
    missing_device  "DEVICE manquant : identifiant de l'iPhone (xcrun devicectl list devices)"
    missing_bundle  "BUNDLE_ID manquant : identifiant de l'app PhotoRestore installée"
    missing_source  "Indique un dossier en argument ou définis SOURCE"
    lot_skipped     "[%s] déjà fait, sauté"
    lot_missing     "[%s] dossier introuvable : %s"
    lot_start       "[%s] envoi de %s fichiers (%s)… %s"
    copy_failed     "[%s] échec de la copie vers l'iPhone"
    manifest_failed "[%s] échec de l'envoi du manifeste"
    lot_copied      "[%s] copie terminée, import en cours sur l'iPhone… %s"
    lot_done        "[%s] terminé %s : %s"
    all_done        "Tous les lots demandés sont traités."
  )
else
  M=(
    missing_copy    "PHOTORESTORE_COPY is missing: path of the Mac app binary (…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac)"
    missing_code    "PHOTORESTORE_CODE is missing: the code shown by PhotoRestore on the iPhone"
    missing_device  "DEVICE is missing: identifier of the iPhone (xcrun devicectl list devices)"
    missing_bundle  "BUNDLE_ID is missing: identifier of the installed PhotoRestore app"
    missing_source  "Give a folder as an argument, or set SOURCE"
    lot_skipped     "[%s] already done, skipped"
    lot_missing     "[%s] folder not found: %s"
    lot_start       "[%s] sending %s files (%s)… %s"
    copy_failed     "[%s] copy to the iPhone failed"
    manifest_failed "[%s] sending the manifest failed"
    lot_copied      "[%s] copy finished, import in progress on the iPhone… %s"
    lot_done        "[%s] done %s: %s"
    all_done        "All requested batches have been processed."
  )
fi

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

STATE="${PHOTORESTORE_STATE:-$HERE/state}"
mkdir -p "$STATE"

dc() {
  local direction=$1; shift
  if [[ "${PHOTORESTORE_TRANSPORT:-cable}" == network ]]; then
    "$PHOTORESTORE_COPY" --copy "$direction" "$@"
  else
    xcrun devicectl device copy "$direction" --device "$DEVICE" \
      --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" --quiet "$@"
  fi
}

if (( $# == 0 )); then
  [[ -n "${SOURCE:-}" ]] || { say missing_source >&2; exit 1; }
  set -- "$SOURCE"
fi

# Un seul argument contenant des sous-dossiers = une sauvegarde complète : un lot par sous-dossier.
if (( $# == 1 )); then
  subdirs=("$1"/*(/N))
  if (( ${#subdirs} > 0 )); then
    batches=("${subdirs[@]}")
  else
    batches=("$1")
  fi
else
  batches=("$@")
fi

for dir in "${batches[@]}"; do
  dir=${dir:A}
  name=${dir:t}
  if [[ -f "$STATE/$name.json" ]]; then
    say lot_skipped "$name"
    machine lot-skipped "$name"
    continue
  fi
  if [[ ! -d "$dir" ]]; then
    say lot_missing "$name" "$dir" >&2
    machine lot-error "$name" missing-folder
    exit 1
  fi

  # Manifeste « nom<TAB>date de modification » : sert de date pour les fichiers sans date interne.
  # La première ligne porte un identifiant d'envoi : l'app le recopie dans son résultat, ce qui
  # évite de prendre pour ce lot le résultat d'un ancien lot du même nom resté sur l'iPhone.
  manifest="$STATE/$name.ready"
  run_id=$(uuidgen)
  {
    printf '#id\t%s\n' "$run_id"
    # Entre parenthèses : le changement de dossier ne doit pas valoir pour les lots suivants.
    # Un nom de fichier contenant un retour à la ligne ou une tabulation fausserait le manifeste.
    (cd "$dir" && find . -maxdepth 1 -type f ! -name '.*' ! -name $'*\n*' ! -name $'*\t*' -exec stat -f '%N%t%m' {} + | sed 's|^\./||')
  } > "$manifest"
  count=$(( $(wc -l < "$manifest") - 1 ))
  size=$(du -sh "$dir" | cut -f1 | tr -d ' ')
  say lot_start "$name" "$count" "$size" "$(date +%H:%M:%S)"
  machine lot-start "$name" "$count" "$size"

  if ! dc to --source "$dir" --destination "Documents/inbox/$name"; then
    say copy_failed "$name" >&2
    machine lot-error "$name" copy-failed
    exit 1
  fi
  # Le manifeste part en dernier : c'est lui qui signale à l'app que le lot est complet.
  if ! dc to --source "$manifest" --destination "Documents/inbox/$name.ready"; then
    say manifest_failed "$name" >&2
    machine lot-error "$name" copy-failed
    exit 1
  fi

  say lot_copied "$name" "$(date +%H:%M:%S)"
  machine lot-copied "$name"
  until dc from --source "Documents/done/$name.json" --destination "$STATE/$name.json" 2>/dev/null \
        && grep -q "$run_id" "$STATE/$name.json" 2>/dev/null; do
    rm -f "$STATE/$name.json"
    sleep 10
  done
  rm -f "$manifest"
  say lot_done "$name" "$(date +%H:%M:%S)" "$(cat "$STATE/$name.json")"
  machine lot-done "$name" "$(tr -d '\n\t' < "$STATE/$name.json")"
done

say all_done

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
#
# Un dossier produit par export.sh se restaure tel quel : chaque lot contient un photorestore.json,
# dont l'app se sert pour remettre les dates, les favoris et les albums.
#
# Un lot déjà terminé (state/<lot>.json présent) est sauté : le script peut être relancé sans risque.
# Rien n'est modifié ni supprimé dans le dossier source.
set -u

HERE="${0:A:h}"
[[ -f "$HERE/config.local" ]] && source "$HERE/config.local"

: "${DEVICE:?DEVICE manquant : identifiant de l'iPhone (xcrun devicectl list devices)}"
: "${BUNDLE_ID:?BUNDLE_ID manquant : identifiant de l'app PhotoRestore installée}"

STATE="${PHOTORESTORE_STATE:-$HERE/state}"
mkdir -p "$STATE"

dc() {
  local direction=$1; shift
  xcrun devicectl device copy "$direction" --device "$DEVICE" \
    --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" --quiet "$@"
}

if (( $# == 0 )); then
  : "${SOURCE:?Indique un dossier en argument ou définis SOURCE}"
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
    echo "[$name] déjà fait, sauté"
    continue
  fi
  if [[ ! -d "$dir" ]]; then
    echo "[$name] dossier introuvable : $dir" >&2
    exit 1
  fi

  # Manifeste « nom<TAB>date de modification » : sert de date pour les fichiers sans date interne.
  # La première ligne porte un identifiant d'envoi : l'app le recopie dans son résultat, ce qui
  # évite de prendre pour ce lot le résultat d'un ancien lot du même nom resté sur l'iPhone.
  manifest="$STATE/$name.ready"
  run_id=$(uuidgen)
  {
    printf '#id\t%s\n' "$run_id"
    cd "$dir" && find . -maxdepth 1 -type f ! -name '.*' -exec stat -f '%N%t%m' {} + | sed 's|^\./||'
  } > "$manifest"
  count=$(( $(wc -l < "$manifest") - 1 ))
  size=$(du -sh "$dir" | cut -f1 | tr -d ' ')
  echo "[$name] envoi de $count fichiers ($size)… $(date +%H:%M:%S)"

  if ! dc to --source "$dir" --destination "Documents/inbox/$name"; then
    echo "[$name] échec de la copie vers l'iPhone" >&2
    exit 1
  fi
  # Le manifeste part en dernier : c'est lui qui signale à l'app que le lot est complet.
  if ! dc to --source "$manifest" --destination "Documents/inbox/$name.ready"; then
    echo "[$name] échec de l'envoi du manifeste" >&2
    exit 1
  fi

  echo "[$name] copie terminée, import en cours sur l'iPhone… $(date +%H:%M:%S)"
  until dc from --source "Documents/done/$name.json" --destination "$STATE/$name.json" 2>/dev/null \
        && grep -q "$run_id" "$STATE/$name.json" 2>/dev/null; do
    rm -f "$STATE/$name.json"
    sleep 10
  done
  rm -f "$manifest"
  echo "[$name] terminé $(date +%H:%M:%S) : $(cat "$STATE/$name.json")"
done

echo "Tous les lots demandés sont traités."

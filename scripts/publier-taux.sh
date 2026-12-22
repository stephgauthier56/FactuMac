#!/bin/zsh
# Publie taux/taux.json (taux et seuils par année) sur le dépôt public des mises à jour, signé avec la clé
# Sparkle du trousseau. FactuMac le lit à l'ouverture d'une base et remplit les années « à vérifier ».
#
#   scripts/publier-taux.sh [--sans-publier]
#
# Avant : corriger les valeurs, ajouter l'année, et mettre « version » à la date du jour (AAAA-MM-JJ).
# --sans-publier s'arrête après la signature.
set -euo pipefail

RACINE=${0:A:h:h}
FICHIER=$RACINE/taux/taux.json
DEPOT_PUBLIC=stephgauthier56/FactuMac-releases
TRAVAIL=$(mktemp -d)
VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$FICHIER")

SIGNER=$(find "${TMPDIR:-/tmp}" ~/Library/Developer/Xcode/DerivedData -path '*Sparkle*' -name sign_update -type f 2>/dev/null | head -1)
[[ -n "$SIGNER" ]] || { echo "Outil sign_update introuvable : compilez d'abord FactuMac."; exit 1; }
"$SIGNER" -p "$FICHIER" > "$TRAVAIL/taux.json.sig"
[[ -s "$TRAVAIL/taux.json.sig" ]] || { echo "Signature vide."; exit 1; }
[[ "${1:-}" == "--sans-publier" ]] && { echo "✓ Taux du $VERSION signés, rien n'a été publié : $TRAVAIL/taux.json.sig"; exit 0; }

gh repo clone $DEPOT_PUBLIC "$TRAVAIL/releases" -- -q
cp "$FICHIER" "$TRAVAIL/taux.json.sig" "$TRAVAIL/releases/"
git -C "$TRAVAIL/releases" add taux.json taux.json.sig
git -C "$TRAVAIL/releases" commit -qm "Taux et seuils du $VERSION"
git -C "$TRAVAIL/releases" push -q
echo "✓ Taux du $VERSION publiés."

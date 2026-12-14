# FactuMac

Logiciel de facturation macOS (Swift / SwiftUI / SwiftData) pour une micro-entreprise
en prestations de services (BIC), franchise en base de TVA.

## Fonctionnalités prévues

1. **Socle** : informations de l'entreprise, fiches clients, recherche des coordonnées par SIRET.
2. **Devis, factures, acomptes** : numérotation chronologique, avoirs, export PDF avec mentions obligatoires
   (format Factur-X anticipé pour l'obligation d'émission de septembre 2027).
3. **Paiements et livre de recettes** : pointage des règlements, impayés, export du livre de recettes.
4. **URSSAF et tableau de bord** : CA encaissé par période, estimation des cotisations, suivi des seuils.

## Prérequis

- macOS 15 (Sequoia) ou plus récent
- Xcode 16 ou plus récent

Ouvrir `FactuMac.xcodeproj` puis lancer avec ⌘R.
Lancer les tests avec ⌘U.

La signature est en « Sign to Run Locally » : aucune équipe de développement n'est nécessaire pour
un usage personnel. Les données sont stockées localement avec SwiftData (dans le conteneur de l'app).

## Organisation du code

- `FactuMac/Models` : modèles SwiftData (`Entreprise`, `Client`).
- `FactuMac/Services` : validation SIRET/SIREN/TVA et client de l'API
  [recherche-entreprises.api.gouv.fr](https://recherche-entreprises.api.gouv.fr) (gratuite, sans clé).
- `FactuMac/Views` : écrans SwiftUI.
- `FactuMacTests` : tests (Swift Testing).

# FactuMac

Logiciel de facturation macOS (Swift / SwiftUI / SwiftData) pour une micro-entreprise
en BNC, en BIC (prestations ou vente) ou en activité mixte, franchise en base de TVA.

## Fonctionnalités prévues

1. **Socle** : informations de l'entreprise, fiches clients, recherche des coordonnées par SIRET.
2. **Devis, factures, acomptes** : numérotation chronologique, avoirs, export PDF avec mentions obligatoires
   (format Factur-X anticipé pour l'obligation d'émission de septembre 2027).
3. **Paiements et livre de recettes** : pointage des règlements, impayés, export du livre de recettes.
4. **URSSAF et tableau de bord** : CA encaissé par période, estimation des cotisations, suivi des seuils.

## Règles appliquées (étape 2)

- Brouillon sans numéro, puis émission : numéro F-AAAA-NNNN attribué, identités figées, PDF archivé,
  facture en lecture seule. Une erreur se corrige par un avoir. Les devis ont leur série D-AAAA-NNNN.
- Contrôle d'intégrité : la liste des factures signale tout numéro manquant ou en double.
- Acompte au pourcentage du devis (débours exclus) ; la facture de solde déduit les acomptes émis.
- Trois types de ligne : prestation, frais refacturés (dans le CA) et débours (hors CA). Un débours exige
  un mandat du client, une facture fournisseur à son nom, et le cumul reste sous le plafond du mandat.
- Mentions générées : franchise de TVA (art. 293 B du CGI, puis L. 233-3 du CIBS dès le 01/01/2027), pénalités, indemnité de 40 € pour les clients professionnels,
  escompte néant, nature des opérations, SIREN du client.
- Factur-X (PDF/A-3 + XML) est prévu avant l'obligation de septembre 2027 ; le PDF actuel est un PDF simple.

## Règles appliquées (étape 3)

- Paiements par virement, carte bancaire ou Wero (pas de chèque ni d'espèces). Paiements partiels possibles ;
  statuts dérivés : à payer, partiellement payée, payée, en retard. Les avoirs émis réduisent le reste dû.
- Un encaissement ne se modifie pas : une erreur se corrige par une écriture d'annulation (contre-passation).
- La part de débours d'un encaissement est ventilée au prorata et exclue des recettes.
- Livre de recettes généré à partir des encaissements, par date de réception, totaux mensuels et
  trimestriels, export CSV (Numbers/Excel) et PDF.
- URSSAF : périodicité mensuelle (par défaut) ou trimestrielle, CA encaissé hors débours arrondi à l'euro,
  cotisations BNC, formation professionnelle, versement libératoire en option, échéance au dernier jour
  du mois suivant, suivi des déclarations faites. Taux et seuils stockés par année et modifiables.

## Règles appliquées (version 1.3, BIC)

- Trois catégories : vente (BIC), prestations BIC, prestations libérales (BNC). Activité principale sur l'entreprise,
  catégorie par ligne en activité mixte, figée à l'émission. Une ligne émise sans catégorie est en BNC (avant la 1.3).
- La recette de chaque encaissement est ventilée par catégorie au prorata de la facture, acomptes déduits.
- Seuils en mixte : total face aux seuils des ventes, part des services face aux seuils des services.
- Taux publiés à distance : `taux/taux.json`, signé et publié par `scripts/publier-taux.sh` ; une année vérifiée
  ou modifiée par l'utilisateur n'est jamais remplacée.

## Règles appliquées (version 1.4)

- Factures récurrentes : à chaque date prévue, un **brouillon** est préparé à l'ouverture de l'app ; jamais d'émission ni d'envoi automatique.
  Brouillon et échéance suivante sont enregistrés ensemble, pour ne pas créer de doublon.
- Relevé bancaire (OFX, CSV) : lu localement, propositions à valider. `Paiement.identifiantBancaire` évite de pointer deux fois une opération.
- Relances : dates notées sur la facture, rythme réglé dans l'entreprise, rappels par notifications locales (désactivés par défaut).

## Prérequis

- macOS 15 (Sequoia) ou plus récent
- Xcode 16 ou plus récent

Ouvrir `FactuMac.xcodeproj` puis lancer avec ⌘R.
Lancer les tests avec ⌘U.

La signature est en « Sign to Run Locally » : aucune équipe de développement n'est nécessaire pour
un usage personnel. Les données sont stockées localement avec SwiftData (dans le conteneur de l'app).

## Organisation du code

- `FactuMac/Models` : modèles SwiftData (`Entreprise`, `Client`, `Devis`, `Facture`, `Ligne`,
  `MandatDebours`, `Compteur`, `FactureRecurrente`).
- `FactuMac/Services/Emission.swift` : contrôles avant émission, numérotation, passage devis → acompte → solde, avoirs.
- `FactuMac/Services/ContenuDocument.swift` et `RenduPDF.swift` : mentions légales et rendu PDF A4.
- `FactuMac/Services` : validation SIRET/SIREN/TVA et client de l'API
  [recherche-entreprises.api.gouv.fr](https://recherche-entreprises.api.gouv.fr) (gratuite, sans clé).
- `FactuMac/Views` : écrans SwiftUI.
- `FactuMacTests` : tests (Swift Testing).

# FactuMac

Logiciel de facturation macOS (Swift / SwiftUI / SwiftData) pour une micro-entreprise
en BNC, en BIC (prestations ou vente) ou en activité mixte, franchise en base de TVA.

## Fonctionnalités

- **Clients et catalogue** : fiches, coordonnées retrouvées par SIRET, prestations réutilisables.
- **Devis, acomptes, factures, avoirs** : numérotation continue, mentions obligatoires, PDF Factur-X (PDF/A-3 + XML EN 16931).
- **Factures récurrentes**, relances, envoi par Mail.
- **Encaissements** : pointage à la main, par relevé bancaire (OFX, CSV) ou par lien de paiement Stripe.
- **Suivi** : tableau de bord, livre de recettes, registre des achats, URSSAF, seuils, dossier comptable annuel.
- **Plateforme agréée** (Super PDP) : envoi et réception des factures électroniques.
- **Plusieurs bases**, sauvegardes automatiques et restauration, mises à jour par Sparkle.

## Règles : devis et factures

- Brouillon sans numéro, puis émission : numéro F-AAAA-NNNN attribué, identités figées, PDF archivé,
  facture en lecture seule. Une erreur se corrige par un avoir. Les devis ont leur série D-AAAA-NNNN.
- Contrôle d'intégrité : la liste des factures signale tout numéro manquant ou en double.
- Acompte au pourcentage du devis (débours exclus) ; la facture de solde déduit les acomptes émis.
- Trois types de ligne : prestation, frais refacturés (dans le CA) et débours (hors CA). Un débours exige
  un mandat du client, une facture fournisseur à son nom, et le cumul reste sous le plafond du mandat.
- Mentions générées : franchise de TVA (art. 293 B du CGI, puis L. 233-3 du CIBS dès le 01/01/2027), pénalités, indemnité de 40 € pour les clients professionnels,
  escompte néant, nature des opérations, SIREN du client.
- Un avoir ne dépasse pas ce qui reste facturé. Un acompte annulé par un avoir n'est plus déduit du solde.

## Règles : encaissements et URSSAF

- Paiements par virement, carte bancaire ou Wero (pas de chèque ni d'espèces). Paiements partiels possibles ;
  statuts dérivés : à payer, partiellement payée, payée, en retard. Les avoirs émis réduisent le reste dû.
- Un encaissement ne se modifie pas : une erreur se corrige par une écriture d'annulation (contre-passation).
- La part de débours d'un encaissement est ventilée au prorata et exclue des recettes.
- Livre de recettes généré à partir des encaissements, par date de réception, totaux mensuels et
  trimestriels, export CSV (Numbers/Excel) et PDF.
- URSSAF : périodicité mensuelle (par défaut) ou trimestrielle, CA encaissé hors débours arrondi à l'euro,
  cotisations BNC, formation professionnelle, versement libératoire en option, échéance au dernier jour
  du mois suivant, suivi des déclarations faites. Taux et seuils stockés par année et modifiables.

## Règles : BIC et activité mixte

- Trois catégories : vente (BIC), prestations BIC, prestations libérales (BNC). Activité principale sur l'entreprise,
  catégorie par ligne en activité mixte, figée à l'émission. Une ligne émise sans catégorie est en BNC (avant la 1.3).
- La recette de chaque encaissement est ventilée par catégorie au prorata de la facture, acomptes déduits.
- Seuils en mixte : total face aux seuils des ventes, part des services face aux seuils des services.
- Taux publiés à distance : `taux/taux.json`, signé et publié par `scripts/publier-taux.sh` ; une année vérifiée
  ou modifiée par l'utilisateur n'est jamais remplacée.

## Règles : récurrences, relevés, relances

- Factures récurrentes : à chaque date prévue, un **brouillon** est préparé à l'ouverture de l'app ; jamais d'émission ni d'envoi automatique.
  Brouillon et échéance suivante sont enregistrés ensemble, pour ne pas créer de doublon.
- Relevé bancaire (OFX, CSV) : lu localement, propositions à valider. `Paiement.identifiantBancaire` évite de pointer deux fois une opération.
- Relances : dates notées sur la facture, rythme réglé dans l'entreprise, rappels par notifications locales (désactivés par défaut).

## Règles : bases de données

- Une base est un fichier SwiftData (`default.store` pour « Principale »), plus un dossier caché pour les PDF.
- Le modèle ne s'enrichit que par **ajout** de champs avec valeur par défaut ou facultatifs : SwiftData convertit alors une
  base ancienne tout seul. Ne jamais renommer ni supprimer un champ enregistré, ni changer une valeur enregistrée (`…Raw`).
- Avant de convertir une base réelle, l'app en range une copie restaurable dans son dossier interne de sauvegardes.
- `BaseVersion1Tests` ouvre une vraie base de la 1.0.0 et vérifie que rien n'est perdu (voir `scripts/base-1.0`).

## Prérequis

- macOS 15 (Sequoia) ou plus récent
- Xcode 16 ou plus récent

Ouvrir `FactuMac.xcodeproj` puis lancer avec ⌘R.
Lancer les tests avec ⌘U.

La signature est en « Sign to Run Locally » : aucune équipe de développement n'est nécessaire pour
un usage personnel. Les données sont stockées localement avec SwiftData (dans le conteneur de l'app).

## Organisation du code

- `FactuMac/Models` : modèles SwiftData et règles qui en dépendent directement.
- `FactuMac/Services` : calculs et traitements sans interface (émission, PDF, livre de recettes, bases, sauvegardes…).
  - `FacturX` : XML EN 16931 et PDF/A-3 ; `Stripe` : liens de paiement ; `SuperPDP` : plateforme agréée.
- `FactuMac/Views` : écrans SwiftUI, un dossier par rubrique ; éléments partagés dans `Documents/Communs.swift`.
- `FactuMacTests` : tests (Swift Testing). `xcodebuild test` lance l'app : changer d'abord `PRODUCT_BUNDLE_IDENTIFIER`
  dans une copie du projet, pour ne pas ouvrir ses vraies bases.
- `scripts` : publication d'une version et des taux. `docs` : notice et notes de version.

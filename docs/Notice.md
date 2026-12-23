---
title: "FactuMac 1.5 — Notice d'utilisation"
subtitle: "Facturation d'une micro-entreprise (BNC, BIC ou mixte), franchise de TVA"
date: "Version 1.5.0 (Release Candidate), décembre 2026"
lang: fr
---

# Présentation

FactuMac est une application macOS de facturation pour une micro-entreprise en franchise de TVA : prestations libérales (BNC), prestations commerciales ou artisanales (BIC), vente de marchandises (BIC), ou plusieurs à la fois. Elle couvre tout le cycle : fiche client retrouvée par SIRET, devis, factures d'acompte et de solde, avoirs, débours, encaissements, livre de recettes et déclaration de chiffre d'affaires à l'URSSAF.

Toutes les données restent sur votre Mac. Une connexion n'est nécessaire que pour rechercher une entreprise par son SIRET (annuaire public, sans compte ni clé) et pour les services que vous choisissez de régler : paiement par carte (Stripe) et facture électronique (Super PDP).

**Se déplacer.** ⌘1 à ⌘9 ouvrent les rubriques, ⌘0 le registre des achats (menu **Aller**). Dans la barre latérale, le nombre à côté de **Devis** indique les devis en attente de réponse, et celui à côté de **Paiements** les factures à encaisser.

Gardez une copie de vos factures PDF et choisissez un dossier de sauvegarde (voir *Sauvegarde*).

# Installation

**Configuration requise :** macOS 15 (Sequoia) ou plus récent, Mac Apple Silicon ou Intel.

1. Ouvrez le fichier `FactuMac-1.0.0.dmg`.
2. Glissez **FactuMac** sur le dossier **Applications**.
3. Éjectez le disque FactuMac.

**Premier lancement.** L'application n'est pas encore signée par un certificat Apple Developer ID. macOS bloque donc la première ouverture :

1. Double-cliquez sur FactuMac dans Applications. Un message indique que l'app ne peut pas être vérifiée : cliquez sur **Terminé**.
2. Ouvrez **Réglages Système › Confidentialité et sécurité**. En bas de la page, à côté de « FactuMac a été bloquée », cliquez sur **Ouvrir quand même**, puis confirmez.

Ces étapes ne sont à faire qu'une fois.

**Mise à jour.** Remplacez simplement l'ancienne application par la nouvelle dans Applications. Vos données sont conservées.

# Affichage simple (par défaut)

FactuMac s'ouvre sur un **accueil épuré** : une question, « Que veux-tu faire ? », et trois gros boutons.

- **Faire une facture** et **Faire un devis** lancent un **parcours pas à pas** en cinq étapes, une question par écran : pour qui, quoi, quand (ou les conditions du devis), on vérifie, c'est fait. Une barre montre l'avancement, et un panneau à droite rappelle les choix déjà faits. Les réponses habituelles sont déjà cochées : il suffit souvent d'appuyer sur Entrée (Échap revient en arrière).
- Tout est **enregistré au fur et à mesure** : « Quitter, je reprendrai plus tard » garde le brouillon, que l'accueil propose ensuite de reprendre. « Mode avancé » ouvre le même brouillon dans le formulaire complet (pour un débours, par exemple).
- À la dernière étape, la facture est émise (ou le devis finalisé) et peut partir par e-mail en un clic.
- **J'ai été payé** : choisissez la facture réglée, puis saisissez le paiement.

Sous les boutons, **une seule tâche** est mise en avant, la plus urgente : relancer une facture en retard quand sa relance est due (l'e-mail est préparé dans Mail), déclarer à l'URSSAF, relancer un devis expiré, facturer un devis accepté, terminer un brouillon. **Plus tard** passe à la suivante.

Le sélecteur **Simple / Complet** en haut de l'accueil, ou FactuMac › Réglages…, bascule vers l'affichage complet décrit ci-dessous.

# Accueil complet

En affichage complet, FactuMac s'ouvre sur le **tableau de bord** (⌘1). Chaque carte est cliquable et mène à la rubrique concernée :

- **Encaissé ce mois-ci**, comparé au mois précédent à la même date ;
- **Encaissé dans l'année**, avec la part du seuil de franchise de TVA et du plafond micro-entreprise déjà atteinte ;
- **Prochaine déclaration URSSAF** : la plus ancienne période terminée non déclarée (sinon la période en cours), son chiffre d'affaires, les cotisations estimées et la date limite ;
- **À encaisser** : total dû et part en retard ;
- un graphique des recettes de chaque mois de l'année.

En dessous, les listes d'actions : factures en retard, devis en attente de réponse (expirés en premier), devis acceptés pas encore facturés, brouillons à terminer. Un clic ouvre le document. La barre d'outils crée un client, un devis ou une facture.

**Alerte sur les seuils.** Dans les deux affichages, un bandeau apparaît en haut de l'accueil quand le chiffre d'affaires encaissé de l'année atteint 80 % de la franchise de TVA ou du plafond micro-entreprise, ou quand le rythme actuel mène à un dépassement avant la fin de l'année. Un clic ouvre la rubrique URSSAF. Le pourcentage se règle dans **Déclaration URSSAF**, avec les taux et seuils.

# Premiers pas : Mon entreprise

Avant toute facture, remplissez la rubrique **Mon entreprise** (barre latérale, en bas).

- **Identité :** prénom et nom. FactuMac ajoute automatiquement la mention « EI » exigée sur les documents d'un entrepreneur individuel.
- **SIRET :** saisissez-le puis cliquez sur **Compléter** pour remplir l'adresse et le code APE depuis l'annuaire des entreprises.
- **Déclaration URSSAF :** mensuelle (par défaut) ou trimestrielle.
- **Régime micro-entreprise :** votre activité principale (voir *Activités BNC, BIC et mixtes*).
- **Banque :** IBAN et BIC, imprimés sur les factures pour le virement.
- **Mentions :** la mention de TVA, le délai de paiement par défaut (60 jours maximum entre professionnels) et le taux des pénalités de retard. La mention de TVA suit la loi d'après la date du document : « art. 293 B du CGI » jusqu'au 31 décembre 2026, « art. L. 233-3 du CIBS » à partir du 1er janvier 2027. Si vous avez écrit votre propre texte, il est gardé tel quel.
- **Relances et rappels :** le rythme des relances et les notifications de macOS (voir *Relances*).
- **Devis :** durée de validité et pourcentage d'acompte proposés par défaut.
- **Apparence des documents :** **Choisir une image…** (ou glissez un fichier) importe votre logo, imprimé en haut à gauche des devis et factures. Formats conseillés : carré de 500 × 500 pixels ou long de 1000 × 500. Les documents déjà émis ne changent pas.

Une facture ne peut pas être émise tant que votre nom, votre SIRET et votre adresse ne sont pas renseignés.

# Activités BNC, BIC et mixtes

La **catégorie d'activité** décide des taux URSSAF, des seuils et de la case de la déclaration de revenus. Elle se règle dans **Mon entreprise**, section **Régime micro-entreprise** ; votre catégorie figure sur votre espace URSSAF.

| Catégorie | Cotisations 2026 | Formation | Impôt libératoire | Franchise de TVA | Plafond micro |
|---|---|---|---|---|---|
| **Prestations libérales (BNC)** | 25,6 % | 0,2 % | 2,2 % | 37 500 € | 83 600 € |
| **Prestations commerciales ou artisanales (BIC)** | 21,2 % | 0,2 % (artisan 0,3 %) | 1,7 % | 37 500 € | 83 600 € |
| **Vente de marchandises (BIC)** | 12,3 % | 0,1 % (artisan 0,3 %) | 1 % | 85 000 € | 203 100 € |

- **Commerçant ou artisan.** En BIC, indiquez votre statut : il change la contribution à la formation et la **taxe pour frais de chambre** (CCI ou CMA), ajoutée aux cotisations estimées. Les taux d'Alsace et de Moselle se corrigent dans **Taux et seuils**.
- **Activité mixte.** Cochez **J'exerce aussi une activité d'une autre catégorie** : un choix **Activité** apparaît sur chaque article du catalogue et chaque ligne. Sans choix, la ligne suit l'activité principale. Un acompte est alors réparti sur une ligne par catégorie, et chaque encaissement est ventilé au prorata de la facture.
- **Seuils en activité mixte.** Le total est comparé aux seuils des ventes, et la part des services (BIC et BNC réunis) aux seuils des services. L'accueil montre l'alerte la plus grave.
- **Factures.** La nature des opérations (livraisons de biens, prestations de services ou les deux) est imprimée et transmise dans le Factur-X.
- **Changer d'activité** ne modifie ni les factures déjà émises ni les encaissements déjà enregistrés. Tout ce qui a été émis avant la version 1.3 reste en BNC.

# Clients

Rubrique **Clients**, bouton **+** (ou ⌘N).

- Pour un **professionnel**, cherchez-le par nom ou par SIRET : FactuMac remplit raison sociale, adresse, code NAF et numéro de TVA. Vous pouvez toujours saisir à la main, par exemple pour une entreprise en diffusion partielle.
- Pour un **particulier**, le SIRET n'est pas demandé.
- Le type de client compte : l'indemnité forfaitaire de 40 € pour frais de recouvrement n'est imprimée que pour les professionnels, et le SIRET d'un client professionnel est obligatoire pour émettre une facture.

Un double-clic ouvre la **fiche du client** : coordonnées, montant encaissé dans l'année, reste dû, devis en attente, et l'historique de ses devis et factures (un clic ouvre le document). Les liens **Nouveau devis** et **Nouvelle facture** créent un document déjà adressé à ce client. **Modifier** (⌘E) ouvre le formulaire.

Pendant la saisie d'un devis ou d'une facture, le bouton à droite du choix du client crée un nouveau client sans quitter le document.

Un client qui a des devis ou des factures ne peut plus être supprimé.

# Catalogue

Rubrique **Catalogue** : vos prestations et frais habituels, chacun avec une **référence unique** (par exemple SITE-VIT ou RS-MOIS), une désignation, un type, une unité et un prix.

- **Nouvel article** (⌘N) propose une référence libre (PRE-001, FRA-001, DEB-001…) que vous pouvez remplacer. Deux articles ne peuvent pas avoir la même référence, majuscules et minuscules confondues.
- Pendant la saisie d'une ligne de devis ou de facture, tapez quelques lettres dans **Réf.** ou dans **Désignation** : les articles correspondants sont proposés. Choisissez-en un (flèche bas puis Entrée) pour remplir la désignation, le type, l'unité et le prix. Tout reste modifiable sur la ligne.
- Le menu **⋯** d'une ligne propose **Enregistrer dans le catalogue…** pour créer un article à partir d'une ligne saisie à la main.
- La référence de l'article est imprimée sous la désignation sur les devis et factures.
- Modifier un article ne change pas les documents déjà saisis. Pour ne plus proposer un article sans le supprimer, **archivez-le** (clic droit).

# Devis

Rubrique **Devis**, bouton **+**.

1. Choisissez le client, l'objet, le délai d'exécution, la validité et le pourcentage d'acompte demandé à la signature.
2. Ajoutez les lignes avec le menu **Ajouter** (voir *Les trois types de lignes* ci-dessous).
3. **Aperçu** affiche le PDF à tout moment.
4. **Finaliser** attribue un numéro (D-2026-0001, D-2026-0002…), fige le devis, archive son PDF et le passe au statut **Envoyé**. **Envoyer par e-mail…** ouvre Mail avec le PDF en pièce jointe, l'adresse du client et un message prêts ; **Enregistrer le PDF…** l'exporte.

Les filtres en haut de la liste (Brouillons, Envoyés, Acceptés, Refusés) et le total en bas suivent la recherche. Un devis envoyé dont la durée de validité est dépassée sans réponse est marqué **Expiré** : pensez à relancer le client.

Le PDF du devis comporte la mention « Devis gratuit », l'acompte demandé et une zone « Bon pour accord » à signer par le client.

Quand le client répond, passez le statut à **Accepté** ou **Refusé**. Tant qu'aucune facture n'en découle, **Modifier (repasser en brouillon)** permet de corriger un devis en gardant son numéro.

# Factures

## Cycle de vie

Une facture est d'abord un **brouillon** : modifiable, supprimable, sans numéro (le PDF porte le filigrane « BROUILLON »).

**Émettre** vérifie les mentions obligatoires, attribue le numéro suivant (F-2026-0001, F-2026-0002…), date la facture du jour, fige les coordonnées de l'émetteur et du client et archive le PDF. La facture émise est alors **définitive** : elle ne peut plus être modifiée ni supprimée. Une émission refusée ne consomme pas de numéro.

La liste des factures signale en orange tout numéro manquant ou en double.

## Depuis un devis accepté

Ouvrez le devis accepté, section **Facturer** :

- **Créer une facture d'acompte** : une ligne au pourcentage prévu par le devis, débours exclus, payable à réception.
- **Créer la facture de solde** : reprend toutes les lignes du devis et déduit automatiquement chaque acompte émis (numéro, date, montant). Le reste à payer apparaît en bas.
- S'il n'y a pas eu d'acompte, le bouton s'intitule **Créer la facture** : une facture complète du devis.

## Facture directe

Rubrique **Factures**, bouton **+** : pour une prestation sans devis. Renseignez la date de la prestation (ou une période), le délai de paiement, et si besoin le numéro de bon de commande du client et le lieu d'exécution.

## Corriger une facture émise : l'avoir

Ouvrez la facture émise puis **Créer un avoir**. L'avoir reprend toutes les lignes ; réduisez-les pour un avoir partiel, puis émettez-le. FactuMac refuse un avoir supérieur à ce qui reste facturé. Un acompte annulé par un avoir n'est plus déduit de la facture de solde. Il porte la référence de la facture corrigée et un numéro de la même série. Le montant de l'avoir est déduit de ce que le client doit. Si la facture était déjà payée, enregistrez le remboursement sur l'avoir (voir *Paiements*).

## Format Factur-X

Les factures, acomptes, soldes et avoirs émis sont des **Factur-X** : un PDF normal, qui contient aussi les données de la facture (profil EN 16931). La fiche d'une facture émise affiche son format. Pour une facture émise avant la version 0.8.0, le bouton **Ajouter les données Factur-X** complète le PDF archivé sans changer ce qu'il affiche.

## Mentions générées automatiquement

Vous n'avez rien à saisir : chaque facture porte la mention de franchise de TVA en vigueur à sa date, la nature des opérations (prestations de services, livraisons de biens ou les deux), la date d'échéance, le taux des pénalités de retard, l'indemnité de 40 € (clients professionnels), « Escompte pour paiement anticipé : néant », les moyens de paiement acceptés (virement, carte bancaire, Wero), le SIREN du client professionnel et votre IBAN.

# Factures récurrentes

Rubrique **Factures récurrentes** : pour un forfait mensuel, une maintenance ou un hébergement annuel. À chaque date prévue, FactuMac prépare une facture **brouillon** ; vous la vérifiez puis vous l'émettez. Rien n'est émis ni envoyé tout seul.

1. Créez-la avec **+**, ou depuis une facture existante avec **Rendre récurrente…** (clic droit dans la liste, ou bas de la fiche).
2. Choisissez le client, le rythme (tous les mois, 2, 3 ou 6 mois, tous les ans) et la date de la **prochaine facture**. Le 31 devient le dernier jour des mois plus courts.
3. **Prestation facturée** décide de la période imprimée : à partir du mois en cours, mois écoulés, ou de date à date. La période de la prochaine facture s'affiche en dessous.
4. Remplissez les lignes, puis cliquez sur **Activer**.

Les brouillons sont préparés à l'ouverture de FactuMac ou en y revenant. S'il est resté fermé, tous les brouillons manqués sont préparés. **Suspendre** arrête la préparation ; à la reprise, les échéances passées pendant la pause ne sont pas facturées. **S'arrête à une date** met fin au modèle tout seul. Modifier ou supprimer une facture récurrente ne change pas les factures déjà préparées.

Pour un **débours**, le numéro de la facture du fournisseur et le justificatif changent à chaque échéance : ils sont à compléter sur chaque brouillon avant de l'émettre.

# Les trois types de lignes

| Type | Quand l'utiliser | Chiffre d'affaires et URSSAF |
|---|---|---|
| **Prestation** | Votre travail : création, gestion, formation… | Inclus |
| **Frais refacturés** | Un achat fait **à votre nom** (licence, nom de domaine, hébergement sur votre compte) que vous refacturez, au prix coûtant ou avec marge | Inclus |
| **Débours** | Un achat fait **au nom et pour le compte du client**, refacturé au centime près | Exclu |

**Conditions d'un débours.** FactuMac refuse d'émettre une facture avec débours si l'une de ces conditions manque :

- un **mandat** signé par le client est rattaché à la ligne. Créez-le avec **Ajouter › Mandats de débours du client…** : nature des achats autorisés, date de signature et plafond ;
- la case **Facture au nom du client** est cochée : la facture du fournisseur est bien établie au nom du client ;
- le **fournisseur** et le **numéro de sa facture** sont renseignés ;
- le total des débours facturés sur ce mandat reste **sous le plafond**.

Les débours sont imprimés dans un bloc séparé, sous les prestations, avec la mention de l'article 267 II 2° du CGI. Ils s'ajoutent au total à payer mais restent hors chiffre d'affaires.

Dans la liste des factures, le clic droit permet aussi d'**émettre** un brouillon et d'**envoyer par e-mail** une facture émise. Le bas de la liste indique le nombre de documents affichés, leur total et le reste dû.

# Paiements

Rubrique **Paiements** : la liste des factures à encaisser, triée par échéance, avec le total dû et le montant en retard.

Pour enregistrer un encaissement, cliquez sur **Encaisser…** (ou ouvrez la facture, section **Paiements**) :

- date de réception de l'argent, montant, mode (**Virement**, **Carte bancaire** ou **Wero**) et une référence facultative ;
- un paiement partiel est possible ; le montant ne peut pas dépasser le reste dû.

Statuts d'une facture : **À payer**, **Partiellement payée**, **Payée**, **En retard** (échéance dépassée).

**Corriger une erreur de saisie.** Un encaissement ne se modifie pas. Dans la fiche de la facture, faites un clic droit sur l'encaissement puis **Annuler cet encaissement…** : une écriture inverse, datée du jour, est ajoutée au livre de recettes. Ressaisissez ensuite le bon encaissement.

**Remboursement.** Sur un avoir émis, **Enregistrer un remboursement…** inscrit une recette négative.

Si la facture comporte des débours, la part de débours de chaque encaissement est calculée au prorata et exclue des recettes.

## Importer un relevé bancaire

**Importer un relevé…** (barre d'outils, ou **J'ai été payé** dans l'affichage simple) évite de saisir les virements un par un. Téléchargez le relevé sur le site de votre banque, au format **OFX** de préférence (parfois appelé « Money »), ou **CSV**. Le fichier est lu sur votre Mac ; il n'est ni conservé ni envoyé.

FactuMac liste les sommes reçues et propose une facture pour chacune :

- **Reconnu** (coché) : le libellé cite le numéro de la facture, ou le montant est exact et le nom du client y figure ;
- **À vérifier** : le montant correspond, mais rien d'autre, ou plusieurs factures sont possibles. Cochez si c'est juste ;
- **Déjà pointé** : cette opération est déjà enregistrée, ou un encaissement du même montant existe à moins de 5 jours ;
- **Versement Stripe** : les paiements par carte sont déjà pointés facture par facture ;
- **Pas de facture** : choisissez-en une dans le menu si besoin.

**Pointer** enregistre les lignes cochées, à la date de la banque. Vous pouvez importer deux fois le même relevé sans risque de doublon. Un virement qui règle plusieurs factures se saisit à la main avec **Encaisser…**.

## Relances

Quand une facture dépasse son échéance, FactuMac propose de la relancer : sur l'accueil, dans la liste des paiements (colonne **Relance**, clic droit) ou dans la fiche de la facture. L'e-mail s'ouvre dans Mail, prêt à envoyer, et son texte devient plus ferme à partir de la deuxième relance.

- Chaque relance est **notée sur la facture** dès que l'e-mail s'ouvre. Si vous ne l'envoyez pas, **Retirer la dernière relance** l'efface. **Noter une relance faite autrement** sert pour un appel ou un courrier.
- Le rythme se règle dans **Mon entreprise › Relances et rappels** : par défaut, 1 jour après l'échéance, puis tous les 14 jours.
- **Me le rappeler même quand FactuMac est fermé** affiche une notification de macOS à 9 h quand une relance est due ou qu'une facture récurrente est à vérifier. macOS demande votre autorisation la première fois.

# Paiement par carte (Stripe)

Avec un compte Stripe, chaque facture émise peut porter un **lien de paiement par carte** et son **QR code**. Le lien est aussi repris dans l'e-mail d'envoi et dans la relance. Quand le client paie, FactuMac pointe le paiement tout seul (mode **Carte bancaire**, à la date du paiement, montant payé par le client) et désactive le lien.

**Créer la clé dans Stripe.** Commencez en **bac à sable** (mode test) :

1. Dans le tableau de bord Stripe, ouvrez **Développeurs › Clés API**, puis **Créer une clé secrète**.
2. Choisissez des **autorisations personnalisées** (jamais l'accès complet) et nommez la clé « FactuMac ».
3. Laissez tout sur **Aucun**, sauf : **Payment Links**, **Produits** et **Prix** en **Écriture**, **Checkout Sessions** en **Lecture**.
4. Créez la clé, validez le code reçu, puis copiez-la : elle commence par `rk_test_` et ne s'affiche qu'une fois.

**La saisir dans FactuMac.** Rubrique **Mon entreprise**, section **Paiement par carte (Stripe)** : collez la clé puis **Enregistrer et tester**. Elle est rangée dans le trousseau du Mac, pour la base ouverte seulement ; elle ne figure ni dans la base ni dans les sauvegardes. La base de démonstration n'accepte qu'une clé de test. Tant que la clé est de test, un badge **MODE TEST** s'affiche et la facture indique qu'aucun paiement réel ne sera débité : payez avec la carte `4242 4242 4242 4242`, une date future et n'importe quel code.

**À l'émission.** Le formulaire de la facture propose **Proposer le paiement par carte** (coché par défaut). FactuMac crée le lien juste avant d'émettre, pour un seul paiement du net à payer. Sans connexion, la facture est émise quand même, sans lien ; vous pourrez en créer un depuis sa fiche (le PDF déjà émis ne change pas, mais le lien part dans les e-mails). Pas de lien sur un avoir, ni en dessous de 0,50 €.

**Pointage.** FactuMac interroge Stripe à l'ouverture, en revenant dans l'app (au plus toutes les 10 minutes) et par **Vérifier les paiements par carte** dans la fiche de la facture. Le lien est désactivé dès qu'il ne correspond plus au reste dû : facture réglée, avoir, paiement partiel par un autre moyen. **Créer un lien de paiement** en refait un pour le reste dû. Si un client paie alors qu'il ne devait plus ce montant, FactuMac ne l'enregistre pas et vous prévient : remboursez-le depuis Stripe.

**Frais.** Stripe prélève environ 1,5 % + 0,25 € par carte européenne. Le livre de recettes garde le montant payé par le client : en micro-entreprise, la commission n'est pas déductible.

**Passer en réel.** Activez votre compte Stripe (SIRET, RIB), créez la même clé en mode réel (`rk_live_…`), puis dans FactuMac **Retirer la clé** et saisissez la nouvelle.

# Facture électronique (Super PDP)

Depuis le 1er septembre 2026, toute entreprise doit pouvoir **recevoir** ses factures fournisseurs par une plateforme agréée ; à partir du 1er septembre 2027, les factures à des entreprises françaises devront aussi être **émises** par une plateforme agréée. FactuMac passe par **Super PDP**, sans aucune manipulation une fois réglé :

- chaque facture émise à une entreprise établie en France est **déposée automatiquement** (format Factur-X), puis suivie : déposée, reçue par la plateforme du client, mise à disposition, approuvée, refusée… ;
- chaque paiement enregistré (virement, Wero, carte) est **déclaré encaissé** à la plateforme, ce qui couvre l'e-reporting des paiements de prestations ;
- les **factures de vos fournisseurs** reçues par Super PDP arrivent dans le **registre des achats**, avec leur PDF, marquées « à vérifier ».

FactuMac se synchronise à l'ouverture, en revenant dans l'app (au plus toutes les 10 minutes), juste après chaque émission, et par **Synchroniser maintenant**. Sans connexion, la file attend et repart à la synchronisation suivante. Une alerte ne s'affiche qu'en cas de rejet, de refus ou de litige, ou à l'arrivée d'une facture fournisseur.

**Coût.** Super PDP facture l'accès par API **0,01 € HT par facture**, avec un **minimum de 10 € HT par an**, plus 2 € HT une seule fois pour la vérification d'identité. Pour quelques dizaines de factures par an, comptez donc 10 € HT par an. Mon entreprise › Facture électronique affiche une estimation calculée sur vos factures des douze derniers mois.

**Mise en route.**

1. Créez un compte sur **superpdp.tech** et faites vérifier votre identité et votre entreprise (SIREN).
2. Pour **recevoir** vos factures par Super PDP, acceptez pendant l'inscription d'inscrire votre adresse de réception dans l'annuaire. Si une autre plateforme les reçoit déjà (Abby par exemple), voir *Changer de plateforme de réception* plus bas.
3. Ouvrez **Applications**, puis **Nouvelle application…**, choisissez votre entreprise et cliquez sur **Créer**.
4. Copiez aussitôt le **client_id** et le **client_secret** : le secret ne s'affiche qu'une fois. Ne les envoyez ni par e-mail ni dans une discussion.
5. Dans FactuMac, rubrique **Mon entreprise**, section **Facture électronique (Super PDP)** : collez les deux valeurs puis **Enregistrer et tester**. FactuMac vérifie l'entreprise auprès de Super PDP, range les identifiants dans le trousseau du Mac (pour cette base seulement) et renseigne votre adresse de facturation électronique.
6. Émettez une facture : sa fiche indique **Transmise**, puis le dernier statut reçu.

La base de démonstration n'accepte qu'une application du **bac à sable** Super PDP ; une vraie base n'accepte qu'une application du compte réel. Ainsi, aucune vraie facture ne part d'un essai.

Le SIRET de **Mon entreprise** doit correspondre au SIREN de l'entreprise du compte Super PDP : sinon toutes les factures seraient refusées, et FactuMac refuse l'application. Dans le bac à sable, l'entreprise est fictive (SIREN 000000002 pour Burger Queen) : FactuMac indique alors le SIRET à mettre dans la base de démonstration.

**Adresse de facturation électronique.** C'est l'adresse à laquelle une entreprise reçoit ses factures dans l'annuaire ; ce n'est pas toujours son SIREN. La fiche client a un champ **Adresse de facturation électronique** et un bouton **Annuaire** qui la cherche. Laissée vide, FactuMac la cherche tout seul juste avant d'émettre, et prend le SIREN si le client n'est pas encore inscrit.

**Rejet ou refus.** Une facture rejetée par la plateforme (format, adresse inconnue…) est marquée **Rejetée** avec le motif. Corrigez la cause (souvent l'adresse du client), créez un avoir et une nouvelle facture si le contenu était faux, ou utilisez **Renvoyer à Super PDP** si seule l'adresse ou la connexion était en cause. Un refus ou un litige vient du client : réglez-le avec lui, par un avoir si besoin.

**Factures reçues.** Elles arrivent dans **Achats** avec une enveloppe orange et le filtre **Reçus à vérifier** : ouvrez-les, choisissez la catégorie et la destination (pour mon activité, débours, refacturé), puis enregistrez.

**Non transmises.** Les factures aux particuliers et aux clients étrangers ne passent pas par la plateforme ; leur déclaration (e-reporting) viendra dans une version suivante, avant septembre 2027. Les factures émises avant le réglage ne partent pas toutes seules : **Transmettre à Super PDP** dans leur fiche.

**Changer de plateforme de réception.** C'est la nouvelle plateforme qui fait le changement dans l'annuaire : inscrivez votre adresse chez Super PDP (étape 2), l'ancienne plateforme est prévenue et a 5 jours ouvrés pour s'y opposer, puis l'annuaire est mis à jour sous 15 jours ouvrés. Comptez environ un mois. Gardez une copie de vos factures reçues chez l'ancienne plateforme, et ne la résiliez qu'une fois l'annuaire à jour.

# Registre des achats

Rubrique **Registre des achats** (⌘0) : vos dépenses, avec leur pièce justificative.

- Pour chaque achat, saisissez la date, le fournisseur, la désignation, la catégorie, le numéro de facture du fournisseur et le montant TTC, puis indiquez pour qui il est fait : débours au nom du client (hors CA), refacturé dans le CA, ou pour votre activité.
- Ajoutez le **justificatif** (PDF ou image) par glisser-déposer ou avec **Choisir un fichier…**. Il est conservé dans la base.
- **Refacturer** crée une facture brouillon pour le client, avec une ligne par achat choisi. L'état de chaque achat indique s'il est à refacturer, sur un brouillon ou déjà facturé.
- Dans une facture, le menu **⋯** d'une ligne de débours ou de frais permet aussi de **reprendre un achat du registre**.

Les conditions d'un débours restent les mêmes (voir *Les trois types de lignes*) : sans mandat du client, la facture ne peut pas être émise.

# Livre de recettes

Rubrique **Livre de recettes**. Le livre est **généré automatiquement** à partir des encaissements : une ligne par encaissement, à sa date de réception, avec le client, la nature (prestation, acompte, solde, remboursement, annulation), la recette, la part de débours, le mode de règlement et le numéro de facture.

- Choisissez l'année dans la barre d'outils.
- Le panneau de droite donne le total de l'année et les totaux **par mois** ou **par trimestre**.
- **Exporter** produit un fichier **CSV** (s'ouvre directement dans Numbers ou Excel) ou un **PDF** à conserver.
- **Exporter › Dossier comptable complet…** crée un dossier pour l'année : récapitulatif, livre de recettes, registre des factures et PDF de toutes les factures émises. Un dossier existant n'est jamais écrasé.

Le livre de recettes doit être conservé 10 ans. Exportez-le en PDF au moins une fois par an.

# Déclaration URSSAF

Rubrique **Déclaration URSSAF**.

**Réglages en haut de l'écran :**

- la périodicité, **mensuelle** ou **trimestrielle** ;
- le **versement libératoire** de l'impôt sur le revenu, si vous l'avez choisi ;
- **la date de début d'activité** : cliquez sur *Indiquer la date de début d'activité* lors de la première utilisation, sinon les périodes antérieures apparaissent « en retard ».

**Le tableau** donne, pour chaque mois ou trimestre : le chiffre d'affaires encaissé (débours exclus, arrondi à l'euro, c'est le montant à déclarer), les cotisations sociales, la contribution à la formation professionnelle (et la taxe de chambre en BIC), l'impôt libératoire le cas échéant, le total à payer, la date limite et l'état :

- **En cours** ou **À venir** : la période n'est pas terminée ;
- **À déclarer** : la période est terminée, la date limite n'est pas passée ;
- **En retard** : la date limite est dépassée ;
- **Déclarée** : vous avez enregistré la déclaration.

Les dates limites : le dernier jour du mois suivant en mensuel ; 30 avril, 31 juillet, 31 octobre et 31 janvier en trimestriel. Une période sans recette se déclare quand même, à zéro.

**Déclarer.** Faites la déclaration sur autoentrepreneur.urssaf.fr avec le montant affiché (réparti par catégorie si vous en avez plusieurs), puis cliquez sur **Déclarer…** dans FactuMac pour noter la date, le CA déclaré et le montant payé.

**Jauges.** Le CA encaissé de l'année est comparé au seuil de franchise de TVA (37 500 € en services), au seuil majoré (41 250 €), au plafond du régime micro-entreprise (83 600 €), ou aux seuils des ventes si vous vendez des marchandises, et au seuil de 10 000 € au-delà duquel un compte bancaire dédié devient obligatoire (après deux années consécutives).

**Taux et seuils.** Le bouton de réglages (en haut à droite) affiche les taux de l'année ; ceux du BIC n'apparaissent que si vous en avez besoin. Ils changent par loi de finances : en début d'année, FactuMac reprend les valeurs précédentes et les signale « à vérifier ». À l'ouverture, il cherche aussi un **fichier de taux publié avec les mises à jour**, vérifie sa signature et remplit les années encore à vérifier ; aucune donnée n'est envoyée. Dès que vous corrigez une valeur ou cochez **Valeurs vérifiées** vous-même, FactuMac ne la remplace plus.

Les montants calculés sont des estimations : le montant qui fait foi est celui de votre espace URSSAF.

# Mises à jour

FactuMac recherche lui-même les nouvelles versions une fois par jour. Quand une version est disponible, une fenêtre présente ses nouveautés et propose de l'installer : FactuMac la télécharge, vérifie sa signature, la remplace et redémarre. Vos bases ne sont pas touchées.

- **FactuMac › Rechercher les mises à jour…** lance une recherche immédiate.
- **FactuMac › Réglages… (⌘,)** permet de désactiver la recherche automatique et de choisir si les **pré-versions** sont proposées. Pour le moment, elles le sont par défaut.

# Plusieurs bases de données

FactuMac peut tenir plusieurs bases indépendantes : chacune a ses propres réglages d'entreprise, clients, catalogue, devis, factures, paiements et déclarations. Votre base existante s'appelle **Principale**.

- Le **sélecteur de base**, en bas de la barre latérale, et le menu **Base** de la barre des menus montrent la base ouverte et permettent d'en changer instantanément. La dernière base ouverte est rouverte au lancement suivant.
- **Nouvelle base…** crée une base vide.
- **Nouvelle base de démonstration** crée une base remplie de données fictives (clients, catalogue, devis, acompte, solde, encaissements) pour essayer l'application sans risque. Une base de démo s'affiche en orange avec une éprouvette.
- **Gérer les bases…** permet de renommer une base, de l'afficher dans le Finder ou de la supprimer. La base ouverte ne peut pas être supprimée, et la suppression efface définitivement tout son contenu.

# Sauvegarde

FactuMac sauvegarde automatiquement toutes vos bases (sauf celles de démonstration), PDF archivés compris : une fois par jour, en gardant les 30 dernières sauvegardes de chaque base. La fréquence et le nombre se règlent dans **FactuMac › Réglages…**, section **Sauvegarde**.

- **À faire une fois : choisir le dossier.** Cliquez sur **Choisir…** et prenez un dossier dans iCloud Drive. Sans ce choix, les sauvegardes restent sur ce Mac et seraient perdues avec lui.
- **Sauvegarder maintenant** (menu **Base**, ⌥⌘S) en fait une tout de suite.
- **Restaurer une sauvegarde…** (menu **Base**) ajoute la sauvegarde comme une nouvelle base. Vos bases actuelles ne sont pas modifiées.
- **Mise à jour de FactuMac.** Quand une nouvelle version doit convertir votre base, elle en garde d'abord une copie, « FactuMac Principale avant mise à jour… », dans le dossier de sauvegarde interne de l'app. Cette copie n'est jamais effacée automatiquement et se restaure comme les autres.

Les données sont enregistrées dans le dossier de l'application (un fichier par base, plus le registre `FactuMac-bases.json`) :

`~/Library/Containers/fr.factumac.FactuMac/Data/Library/Application Support/`

Time Machine les sauvegarde avec le reste de votre Mac. Conservez en plus les PDF de vos factures émises et l'export annuel du livre de recettes : la loi impose de garder factures, livre et justificatifs pendant 10 ans.

# Limites de cette version

- **Facturation électronique :** les factures aux entreprises françaises passent par Super PDP (voir *Facture électronique*). L'e-reporting des ventes aux particuliers et aux clients étrangers n'est pas encore géré.
- **Cas particuliers :** l'exonération de début d'activité (ACRE), les professions relevant de la Cipav et les meublés de tourisme ont d'autres taux, à saisir dans **Taux et seuils**.
- **Passage à la TVA :** non géré. Si vous dépassez le seuil de franchise, l'application devra être mise à jour.
- **Signature Apple :** l'application n'est pas notarisée (voir *Installation*).

FactuMac applique les règles en vigueur en décembre 2026 pour une micro-entreprise en franchise de TVA. Il ne remplace pas l'avis d'un expert-comptable.

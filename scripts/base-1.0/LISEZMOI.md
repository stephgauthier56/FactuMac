# Base d'essai de la 1.0.0

`FactuMacTests/Fixtures/Base-1.0.0.data` est une vraie sauvegarde écrite par le code de la 1.0.0, avec des
données fictives. `BaseVersion1Tests` l'ouvre avec le code actuel et compare tout ce qu'elle contient.

Pour la refabriquer, dans un clone à part :

1. `git checkout v1.0.0`
2. copier dans `FactuMacTests/` les fichiers `GenerationBase1Tests.swift` (ici) et `FactuMacTests/ReleveBase.swift` (de `main`) ;
3. dans `project.pbxproj`, remplacer `fr.factumac.FactuMac;` par un autre identifiant pour ne pas ouvrir les vraies bases,
   puis lancer `xcodebuild test -scheme FactuMac -only-testing:FactuMacTests/GenerationBase1Tests` ;
4. copier le fichier indiqué par la ligne « BASE-1.0.0 : … ».

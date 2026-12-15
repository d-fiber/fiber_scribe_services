# Les services : `fiber_scribe_services` et son registre

Ce dépôt est le paquet `fiber_scribe_services` : le modèle de services
d'un projet scribe, `@Service`, `ServiceImpl`, la portée qui tient un service par slot, le
démarrage et l'arrêt, les erreurs et les doublures de test. `scribe generate` écrit, à partir
des classes marquées `@Service()`, le registre `lib/gen/services.dart` du paquet où il tourne.
La page publique est `d-fiber/backend:docs/services.mdx` ; une note écrit `d-fiber/backend:<chemin>` pour un fichier de ce dépôt-là.

## Pourquoi un paquet à part

Le cap est celui d'un projet fiber : un projet scribe deviendra un monorepo, avec `backend/`
(le serveur, ses routes, qui dépend de `scribe` et de `services`) et `services/` (les
`@Service`, `lib/gen/`, les modèles, les migrations), qui ne dépend que de
`fiber_scribe_services`. Le serveur ne lit les services qu'à travers `services/`. Le runtime
`scribe` sera alors coupé en deux : le serveur dans `scribe`, et dans `fiber_scribe_services`
les capacités, les modèles et les doublures. Cette première étape ne pose que le modèle de
services : aucune capacité n'a bougé.

Le paquet est en Dart pur et ne dépend ni de `scribe` ni d'`engine` : un paquet `services/`
doit se résoudre et se tester sans le moteur. Il dépend de `fiber_observable` (pub.dev) pour
`isInitialized`, à la demande de l'auteur, de `meta` et de `test`, ce dernier pour que
`testing.dart` suffise aux tests d'un paquet de services.

## Ce qu'il range

```
lib/
  fiber_scribe_services.dart  Service, ServiceImpl, les erreurs, et fiber_observable
  registry.dart               ce que seul le code généré importe : ServiceScope,
                              ServiceSlot, CreatedService, les typedefs, ServicesStartup
  testing.dart                startServicesForTest, et package:test
  lints.yaml                  les règles d'un paquet de services
  src/service/
    service.dart, service_impl.dart
    errors/     ServiceSetupError (scellée) et ses quatre erreurs
    scope/      ServiceScope, ServiceSlot, CreatedService, releaseAll, les typedefs
    startup/    ServicesStartup, le démarrage que Services appelle
  src/testing/  startServicesForTest
test/src/
  registry/project/  un petit projet témoin (src/) et son registre généré (gen/), golden
  registry/services_test.dart, service/scope/service_scope_test.dart
```

`registry.dart` est public plutôt que `src/` avec `@internal` : le code généré l'importe sans
`ignore_for_file`, et rien d'autre n'a de raison de l'importer.

`lints.yaml` est celui de `scribe` sans les règles de Flutter et sans `one_member_abstracts` :
l'interface d'un service n'a souvent qu'un membre. Le paquet lui-même garde les imports
relatifs, comme les autres paquets du dépôt.

## Le cycle de vie

- `Services.initialize()` (généré) passe par `ServicesStartup`, qui appelle
  `ServiceScope.initialize(_create)`. `_create`
  remplit d'abord les slots des services paresseux avec ce qui les crée, puis crée les
  services étape par étape : dans une étape, ceux sans `init()` sont posés, les autres
  démarrés ensemble (`Future.wait`), chaque slot rempli une fois son `init()` terminé.
- Un service paresseux est créé à la première lecture de son getter ; une relecture pendant
  sa création lève `ServiceCycleError`. Il ne peut pas redéfinir `init()` (un getter
  n'attend pas) et n'a pas d'ordre.
- La libération (`Services.close()`, qui appelle `ServiceScope.dispose()`) vide les slots, puis appelle les `dispose()` dans
  l'ordre inverse de création, chacun même si un précédent lève, la première erreur levée à
  la fin (`releaseAll`). Un échec du démarrage libère ce qui avait démarré et relève l'erreur.
- `ServicesStartup` rend le même futur à un second `initialize()`, attend un `close()` en
  cours, et, avant un démarrage, ne fait que libérer les faux de `register`. C'est là que les capacités démarreront, autour des services, sans
  toucher au code généré.

## Le générateur

`d-fiber/backend:cli/lib/src/languages/dart/services/` :

```
services_codegen.dart  ServicesCodegen.generate(libraries, header:), le point d'entrée
models/      ServiceSpec, DependencySpec, ServicesRefusal, DartNames (les noms générés)
reading/     ServiceReader : les classes @Service d'une bibliothèque, refusées une à une
graph/       ServiceGraph : le typage des paramètres, le cycle, l'ordre, les étapes
writing/     ServiceGroup (les groupes par dossier) et ServicesWriter (le fichier)
```

Il tourne **dans `ModelCodegen.generate`**, sur les bibliothèques de `lib/` déjà résolues,
pas dans un générateur à part : `_staleFiles` supprime tout fichier de `lib/gen/` qui porte
`GENERATED CODE` et que la passe n'a pas produit, il aurait effacé le registre. Sans aucun
`@Service`, rien n'est écrit et un ancien registre est retiré ; en cas de refus, le chemin va
dans `failed`, et l'ancien fichier reste. `scribe generate`, `scribe dev` et `scribe build`
l'écrivent donc tous, et `--check` le signale en retard.

Les `TypeChecker` visent `package:fiber_scribe_services/src/service/service.dart#Service` et
`...service_impl.dart#ServiceImpl` par URL : la route `Service<T>` de scribe porte le même
nom, et seule l'URL les distingue.

`ServicesCodegen.generate` ne connaît pas le chemin du fichier : il reçoit les bibliothèques
d'un paquet avec leur URI `package:` (qui donne les dossiers des groupes) et rend le code.
À l'étape 2, le même appel servira le `services/lib/gen/` d'un monorepo : il suffira de lui
passer les bibliothèques de `services/lib/` et d'écrire là.

Les règles de lecture : le type lu est la superclasse abstraite, sinon l'unique interface,
sinon la classe ; le getter est ce type sans `Service`, première lettre en minuscule ; le
groupe est le chemin sous `lib/`, un premier `src` sauté. Les refus, chacun préfixé par
`fichier:ligne` : classe privée, abstraite, générique, sans `ServiceImpl`, sans constructeur
public sans nom ; type lu générique ; paresseux avec `init()` ou avec un ordre ; interne avec
un nom ou paresseux sans personne qui en a besoin ; nom invalide ; deux services du même type ;
paramètre requis sans service (« interface sans implémentation ») ; cycle (nommé
`A needs B needs A`) ; ordre plus petit que celui d'une dépendance ; deux getters du même nom
dans un groupe, ou un nom pris (`initialize`, `dispose`, `register`, `isInitialized`...).

## Les tests

- `test/` : le cycle de vie sur le projet témoin (ordre, étapes,
  paresseux, libération, échec puis redémarrage, `register`, `close()`,
  `startServicesForTest`), et la portée seule (cycle d'un paresseux, `releaseAll`).
- `d-fiber/backend:cli/test/src/languages/dart/services/services_codegen_test.dart` : le golden (le projet
  témoin copié dans un paquet temporaire résolu par `pub get --offline`, son registre comparé
  octet par octet à `test/src/registry/project/gen/services.dart`, les imports du projet
  rendus relatifs), `--check`, l'ordre des constructeurs, le cycle, l'interface manquante, le
  paresseux avec `init()`, le retrait d'un registre devenu inutile.

Un changement du générateur ou du témoin régénère le golden : lancer le test du golden avec
une écriture temporaire du fichier, comme pour les modèles de `scribe`.

## Ce qui reste ouvert

- **Étape 2** : déplacer les capacités, les modèles et les doublures de `scribe` vers ce
  paquet ; couper le serveur dans `d-fiber/backend:scribe/clients/dart/server` ; `scribe create` en monorepo
  (`backend/` et `services/`) ; migrer l'exemple ; refuser `routes/` au profit de
  `backend/lib/` ; brancher le générateur sur `services/lib/gen/`.
- **Le nom `Service`** : une bibliothèque qui importe `package:scribe/scribe.dart` et ce
  paquet voit deux `Service` (la route et l'annotation). Le monorepo l'évite, puisque
  `services/` n'importe pas `scribe` ; renommer la route reste à décider.
- **`ServiceImpl` ne donne encore rien aux services** : les getters des capacités (la base,
  le journal, les files...) viendront avec leur déplacement.
- **Le test bed** est une fonction : il prendra des doublures (base en mémoire...) quand les
  capacités seront là.

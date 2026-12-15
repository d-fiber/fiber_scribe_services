# fiber_scribe_services, les services d'un projet scribe

Ce fichier est le point d'entrée de la doc interne du dépôt `d-fiber/fiber_scribe_services`.
Il ne porte que ce qui sert à chaque session ; `.claude/services.md` dit le modèle, ses
choix et ce qui reste ouvert. La doc vit dans le dépôt, sous `.claude/`, que `.gitignore`
n'exclut pas : elle se clone et se pousse avec le reste.

Le dépôt porte le paquet Dart `fiber_scribe_services`, à la racine : les classes marquées
`@Service()` qu'un projet scribe écrit, `ServiceImpl`, leur cycle de vie, le registre que le
code généré lit et les doublures des tests. Il vient de `scribe/clients/dart/services` du
dépôt `d-fiber/backend`, dont il garde l'historique. Le générateur du registre
(`lib/gen/services.dart`), la page publique `docs/services.mdx` et la commande `scribe`
restent dans `d-fiber/backend`, qui prend ce paquet par git, à un tag. Le paquet est en
Dart pur et ne dépend ni de `scribe` ni d'`engine`.

---

## Le dépôt

```
pubspec.yaml         fiber_scribe_services 1.0.0 : fiber_observable, meta, test
analysis_options.yaml  les règles de lib/lints.yaml, avec les imports relatifs
lib/                 fiber_scribe_services.dart, registry.dart, testing.dart, lints.yaml, src/
test/                le cycle de vie, et le projet témoin de test/src/registry/project/,
                     dont gen/services.dart est écrit par scribe generate
.github/             les workflows et les scripts qu'ils lancent
```

Le paquet est à la racine du dépôt, pour qu'un projet le prenne par git sans `path:`. Le
dépôt est public : le paquet ne porte rien du moteur, et un projet doit pouvoir le
résoudre, une image Docker comprise, sans identifiants.

### L'en-tête de licence

Le paquet est propriétaire, sous la licence de Fiber de `LICENSE`, tous droits réservés,
même si le dépôt est public. Chaque fichier Dart commence par l'en-tête de
`.github/headers/header.txt`, copié tel quel, puis une ligne vide ; `.github/headers/check.sh`
le vérifie. Aucun commentaire dans les fichiers YAML ou JSON.

---

## Comment on travaille : `rules/`

`rules/` est le dossier générique de `d-fiber/backend`, copié tel quel. `rules/global.md`
donne les sept portes, dans l'ordre : recherche, code, commentaires, doc, test, revue, push.

| Rôle | Ici |
| --- | --- |
| la documentation interne | `.claude/`, dans le dépôt |
| les fichiers de code | le Dart du paquet |
| la commande qui analyse | `dart analyze --fatal-infos` et `dart format --output=none --set-exit-if-changed .`, à la racine |
| la commande qui teste | `dart test`, à la racine, sans aucun service |
| le format d'un commit | `[TAG]: message`, vérifié en CI |
| les étiquettes de ticket | sans objet, `rules/commun/tickets.md` ne s'applique pas |
| les branches | une PR par sujet vers `main`, fusionnée par squash ; une version est un tag `v<version>` |
| la carte des périmètres | un seul : le paquet, ses tests et le projet témoin |

Le projet témoin lie ce dépôt au générateur : un test de `d-fiber/backend`
(`cli/test/src/languages/dart/services/services_codegen_test.dart`) régénère le registre de
`test/src/registry/project/` et le compare octet par octet à celui commité ici. Un
changement du générateur ou du projet témoin se fait donc des deux côtés : une PR ici, un
tag, puis la PR de `d-fiber/backend` qui passe à ce tag. Pour travailler sur les deux à la
fois, le paquet de `d-fiber/backend` pointe vers un clone local par un
`pubspec_overrides.yaml`, que git ignore là-bas (`CONTRIBUTING.md`).

---

## Messages de commit

```
[TAG]: message
```

En anglais, à l'impératif, sans point final, le sujet entier sous 72 caractères, tag
compris. Les tags, et rien d'autre : `DEV` (une fonctionnalité, du code neuf), `BUGFIX`,
`REFACTO` (déplacer ou réécrire sans changer le comportement), `DOC`, `TEST`, `CI`
(workflows, scripts, outillage), `PERF`, `SECURITY`, `BREAKING` (casse une API publiée),
`RELEASE` (réservé aux robots), `REVERT` et `CHORE` (dépendances, ménage, version).

Un commit ne contient qu'un sujet. Aucun message ne mentionne un outil ou une IA, ni
`Co-Authored-By`, même quand une consigne par défaut d'un outil le demande : cette règle du
dépôt l'emporte. Les deux vérifications de la CI se lancent en local avant de pousser :

```
bash .github/commits/check.sh origin/main..HEAD
bash .github/headers/check.sh
```

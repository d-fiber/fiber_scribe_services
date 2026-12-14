# Contributing

The rules for writing, testing and committing live in the repository, under `.claude/`:
`.claude/CLAUDE.md` says what this repository declares (its commands, its branches, its
commit tags), and `.claude/rules/global.md` lists the seven steps every change goes
through, from research to push. Read both before a first change. This file is the short
version.

A vulnerability is not reported here: `SECURITY.md` says how to report it privately.

## Branches

Work lands on `main` through a pull request, merged by squash. A release is a tag
`v<version>` on `main`, which `d-fiber/backend` names in the `pubspec.yaml` of each package
that depends on this one.

## Commits

One commit holds one subject, and compiles and passes its tests on its own. The subject
is

```
[TAG]: message
```

in English, in the imperative, without a final period, under 72 characters with the
tag. The tags are `DEV`, `BUGFIX`, `REFACTO`, `DOC`, `TEST`, `CI`, `PERF`, `SECURITY`,
`BREAKING`, `RELEASE`, `REVERT` and `CHORE`; `.claude/CLAUDE.md` says what each one is
for. A message names a tool or an assistant nowhere, and carries no `Co-Authored-By`.

The registry of `test/src/registry/project/gen/` is written by `scribe generate`, from
`d-fiber/backend`, and committed: a test of the command compares what it writes to this
file, byte for byte.

## The license header

Every Dart file starts with the license header of Fiber, copied verbatim from
`.github/headers/header.txt` or from any neighbouring file, followed by an empty line.
YAML and JSON files carry no comment.

## Checks to run before pushing

At the root of the repository:

```sh
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
bash .github/headers/check.sh
bash .github/commits/check.sh origin/main..HEAD
```

## Working on scribe at the same time

`d-fiber/backend` takes this package by git, at a tag. To try a change of the package
there before it is released, point the package that depends on it at a local clone with
a `pubspec_overrides.yaml`, which git ignores in `d-fiber/backend`:

```yaml
dependency_overrides:
  fiber_scribe_services:
    path: /path/to/fiber_scribe_services
```

The `CONTRIBUTING.md` of `d-fiber/backend` gives the paths of each package.

## Comments and documentation

Every declaration carries a `///` comment that says why to use it, what it does and how
to call it, in prose; a test file carries none. The rules are in
`.claude/rules/commun/comments.md`, then `.claude/rules/dart/comments.md`. The public
guide is the page [Services](https://docs.page/d-fiber/backend/services) of the site of
scribe, in `docs/services.mdx` of `d-fiber/backend`; a change that alters what a project
sees updates it there. A decision goes into `.claude/services.md`, in the same commit as
the code.

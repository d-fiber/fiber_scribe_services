# Contributing

This file says how a change reaches `main`: its branch, its commits, the checks it passes
and the comments it carries.

A vulnerability is not reported here: `SECURITY.md` says how to report it privately.

## Branches

Work lands on `main` through a pull request, merged by squash. A release is a tag
`v<version>` on `main`, which `fiber_scribe_backend`, `scribe_cli` and the `services/`
package of a scribe project name in their `pubspec.yaml`.

## Commits

One commit holds one subject, and compiles and passes its tests on its own. The subject
is

```
[TAG]: message
```

in English, in the imperative, without a final period, under 72 characters with the
tag. The tags are `DEV`, `BUGFIX`, `REFACTO`, `DOC`, `TEST`, `CI`, `PERF`, `SECURITY`,
`BREAKING`, `RELEASE`, `REVERT` and `CHORE`. A message names a tool or an assistant
nowhere, and carries no `Co-Authored-By`.

The `gen/` folders under `lib/src/` and `test/src/` are written by `scribe generate` and
committed; they are never edited by hand. The registry of `test/src/registry/project/gen/`
is one of them: a test of the command compares what it writes to this file, byte for
byte.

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

Part of the tests reach Postgres, Valkey, an SMTP server, S3, Cloud Storage, SQS and
Pub/Sub. They read their addresses from `DATABASE_TEST_URL`, `VALKEY_TEST_URL`,
`SMTP_TEST_URL`, `MAILPIT_TEST_URL`, `S3_TEST_URL`, `GCS_TEST_URL`, `SQS_TEST_URL` and
`PUBSUB_TEST_URL`. `docker compose -f dev/compose.yaml up -d --wait` starts them on the
ports below, and the workflow `ci.yml` starts the same ones:

```sh
export DATABASE_TEST_URL='postgres://backend_app:backend@localhost:55432/backend?sslmode=disable'
export VALKEY_TEST_URL='valkey://:backend@localhost:56379'
export SQS_TEST_URL='sqs://us-east-1?endpoint=http://localhost:59400&create=true'
export PUBSUB_TEST_URL='pubsub://fiber-test?emulator=localhost:59401&create=true'
export S3_TEST_URL='s3://backend:backend-secret@fiber-test?endpoint=http://127.0.0.1:59402'
export GCS_TEST_URL='gs://fiber-test?emulator=127.0.0.1:59403'
export SMTP_TEST_URL='smtp://tester:secret@localhost:59425'
export MAILPIT_TEST_URL='http://127.0.0.1:59426'
```

The commits a merge brings from another history, such as the history of the
capabilities imported from `fiber_scribe_backend`, are checked where they were written:
`check.sh` reads the first parents of the range alone.

The language of the mail and the time zones of the crons are generated from data:
`dart run tools/generate_languages.dart` and `dart run tools/generate_time_zones.dart`
write `mail_language.g.dart` and `time_zone.g.dart` again.
## Working on scribe at the same time

`fiber_scribe_backend` and `scribe_cli` take this package by git, at a tag. To try a
change of the package there before it is released, point the package that depends on it
at a local clone with a `pubspec_overrides.yaml`, which git ignores:

```yaml
dependency_overrides:
  fiber_scribe_services:
    path: /path/to/fiber_scribe_services
```

The package takes `engine` by git, at a tag `engine-v<version>` of the private
`d-fiber/fiber_scribe`, which carries its compiled libraries; resolving it needs access
to that repository. The workflow reads it with a deploy key, from the secret
`FIBER_SCRIBE_SSH_KEY`. To try a change of the engine, point it at a local checkout the
same way:

```yaml
dependency_overrides:
  engine:
    path: /path/to/fiber_scribe/engine
```

## Comments and documentation

Every declaration carries a `///` comment that says why to use it, what it does and how
to call it, in prose; a test file carries none. The public guide is the page [Services](https://docs.page/d-fiber/backend/services) of the site of
scribe, in `docs/services.mdx` of `d-fiber/backend`; a change that alters what a project
sees updates it there.

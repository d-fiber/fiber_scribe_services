<h1 align="center">fiber_scribe_services</h1>

<p align="center">
  <strong>The services of a scribe project, and the capabilities they read.</strong>
</p>

<p align="center">
  <a href="https://github.com/d-fiber/fiber_scribe_services/actions/workflows/ci.yml"><img src="https://github.com/d-fiber/fiber_scribe_services/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/d-fiber/fiber_scribe_services/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-proprietary-lightgrey.svg" alt="License"></a>
</p>

<p align="center">
  <a href="https://github.com/d-fiber/fiber_scribe_backend">fiber_scribe_backend</a> |
  <a href="https://github.com/d-fiber/fiber_scribe_services/blob/main/CHANGELOG.md">Changelog</a> |
  <a href="https://github.com/d-fiber/fiber_scribe_services/blob/main/CONTRIBUTING.md">Contributing</a>
</p>

Interfaces the routes read, implemented by classes marked `@Service()`, which `scribe generate` creates in the order their constructors give, starts, stops and hands out through one typed getter each, `Services.billing.invoice`. With them come the capabilities they read, which `Services.initialize()` opens from the environment before the first service.

## Features

- **Services in order.** Each service is created after the ones its constructor takes, and reached through one typed getter.
- **Capabilities included.** The tables of Postgres, the cache, the queues, the crons, the stored files, the mail, the SMS, the accounts and the realtime families.
- **Configured from the environment.** `Services.initialize()` opens each capability the project uses before the first service starts.
- **The process in view.** The environment, the journal, the trace and the metrics in `process.dart`.
- **Doubles for tests.** `package:fiber_scribe_services/testing.dart` starts the services for a test, with a double of each capability.

## Installation

The package is not on pub.dev: a project takes it by git, at a tag. It depends on `engine`, the binding of the compiled engine, from the private repository `d-fiber/fiber_scribe`, so resolving it needs access to that repository.

```yaml
dependencies:
  fiber_scribe_services:
    git:
      url: https://github.com/d-fiber/fiber_scribe_services.git
      ref: fiber_scribe_services-v3.2.2
```

## Quick start

```dart
@Service()
final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
  InvoiceServiceImpl(this._payments);

  final PaymentService _payments;
}
```

| Import | What it brings |
| --- | --- |
| `package:fiber_scribe_services/fiber_scribe_services.dart` | `@Service`, `ServiceImpl` and every capability, in one import |
| `package:fiber_scribe_services/capabilities.dart` | the tables, the cache, the queues, the crons, the files, the mail, the SMS, the accounts |
| `package:fiber_scribe_services/process.dart` | the environment, the journal, the trace, the metrics |
| `package:fiber_scribe_services/types.dart` | the refusals, the values, the pagination, the models |
| `package:fiber_scribe_services/registry.dart` | what the generated `Services` reads |
| `package:fiber_scribe_services/testing.dart` | `package:test`, `startServicesForTest` and the doubles of the capabilities |
| `package:fiber_scribe_services/lints.yaml` | the rules of analysis of a services package |

## Documentation

The guide, with the options of `@Service`, the start and the stop, the tests and the errors, is the page Services of the documentation of scribe. [CHANGELOG.md](https://github.com/d-fiber/fiber_scribe_services/blob/main/CHANGELOG.md) lists what each release brings.

## Contributing

[CONTRIBUTING.md](https://github.com/d-fiber/fiber_scribe_services/blob/main/CONTRIBUTING.md) gives the rules for a change and the checks to run, and [SECURITY.md](https://github.com/d-fiber/fiber_scribe_services/blob/main/SECURITY.md) says how to report a vulnerability privately.

## License

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_services is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](https://github.com/d-fiber/fiber_scribe_services/blob/main/LICENSE).

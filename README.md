# fiber_scribe_services

The services of a scribe project: interfaces the routes read, implemented by classes marked
`@Service()`, which `scribe generate` creates in the order their constructors give, starts,
stops and hands out through one typed getter each, `Services.billing.invoice`. With them come
the capabilities they read, the tables of Postgres, the cache, the queues, the crons, the
stored files, the mail, the SMS, the accounts and the realtime families, which
`Services.initialize()` opens from the environment before the first service.

```dart
@Service()
final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
  InvoiceServiceImpl(this._payments);

  final PaymentService _payments;
}
```

## Install

The package is not on pub.dev: a project takes it by git, at a tag. It depends on `engine`,
the binding of the compiled engine, from the private repository `d-fiber/fiber_scribe`, so
resolving it needs access to that repository.

```yaml
dependencies:
  fiber_scribe_services:
    git:
      url: https://github.com/d-fiber/fiber_scribe_services.git
      ref: v2.0.0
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

The guide, with the options of `@Service`, the start and the stop, the tests and the errors,
is on the documentation site of scribe: [Services](https://docs.page/d-fiber/backend/services).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for a change and the checks to run, [SECURITY.md](SECURITY.md) says how to report a vulnerability privately, and [CHANGELOG.md](CHANGELOG.md) lists what each release brings.

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_services is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](LICENSE).

# fiber_scribe_services

The services of a scribe project: interfaces the routes read, implemented by classes marked
`@Service()`, which `scribe generate` creates in the order their constructors give, starts,
stops and hands out through one typed getter each, `Services.billing.invoice`.

```dart
@Service()
final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
  InvoiceServiceImpl(this._payments);

  final PaymentService _payments;
}
```

## Install

The package is not on pub.dev: a project takes it by git, at a tag.

```yaml
dependencies:
  fiber_scribe_services:
    git:
      url: https://github.com/d-fiber/fiber_scribe_services.git
      ref: v1.0.0
```

The guide, with the options of `@Service`, the start and the stop, the tests and the errors,
is on the documentation site of scribe: [Services](https://docs.page/d-fiber/backend/services).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for a change and the checks to run, [SECURITY.md](SECURITY.md) says how to report a vulnerability privately, and [CHANGELOG.md](CHANGELOG.md) lists what each release brings.

Copyright (C) 2026 Fiber. All rights reserved. fiber_scribe_services is proprietary: using, copying or redistributing it needs the written permission of Fiber. The terms are in [LICENSE](LICENSE).

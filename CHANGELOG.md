# Changelog

## 2.0.2

- The engine at `engine-v1.0.3`, which wakes an isolate through a native port: an isolate
  that ends with a Valkey subscriber it never closed no longer crashes the process at the
  next event of the subscription, and the engine stops the subscription itself.

## 2.0.0

- The capabilities come here from `fiber_scribe_backend`, which keeps the HTTP server: the
  tables of Postgres, the cache, the queues, the crons, the stored files, the mail, the
  SMS, the accounts and the realtime families (`capabilities.dart`), with their clients,
  `Environment`, `Logger` and `Metrics` (`process.dart`), the values every family shares
  (`types.dart`) and the rate limiter. `fiber_scribe_services.dart` exports them all.
- `Services.initialize()` opens the capabilities the environment configures, with the
  `ProjectCapabilities` the generated registry gives, before the first service, and
  starts their queues and crons once the last service is created; `Services.close()`
  closes them after the services, in the reverse order.
- `testing.dart` brings the doubles of the capabilities: `MemoryMailer`, `SmsOutbox`,
  `MemoryBroker`, `MemoryObjectStore`, `MemoryCacheStore`, `MemoryRateLimiter`,
  `TestDatabase`, `FixedClock`, `LogRecorder` and the conformity suites.
- `AuthCapability.isOpen`; the middleware that proves the bearer of an access token
  stays in `fiber_scribe_backend`.
- The package depends on `engine`, the binding of the compiled engine, from the private
  repository `d-fiber/fiber_scribe`.

## 1.0.0

- `@Service({name, isLazy, order, isInternal})` and `ServiceImpl`, with `init()` and
  `dispose()`.
- The registry `lib/gen/services.dart`, written by `scribe generate`: `Services`, one
  typed getter per service grouped by folder, with `Services.initialize()`,
  `isInitialized` and `close()`.
- `Services.register<T>()` and `startServicesForTest`, in `testing.dart`, for the tests.
- `ServiceSetupError` and its four errors, each saying what to write.
- `lints.yaml`, the rules of analysis of a services package.

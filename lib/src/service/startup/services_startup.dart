// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

import 'package:fiber_observable/fiber_observable.dart';

import '../../capabilities/opening/capabilities_startup.dart';
import '../../capabilities/opening/project_capabilities.dart';
import '../scope/lifecycle_callbacks.dart';

/// What the generated `Services.initialize()` and `Services.close()` run:
/// the opening of the capabilities, the start of the services, and their
/// release.
///
/// The start is one place so that what a project needs before its first
/// service, and releases after its last one, starts here, around the
/// services, without a change to the code `scribe generate` writes: the
/// capabilities the environment configures open before the first service
/// is created, their work starts once the last one is, and they close after
/// the services are released.
abstract final class ServicesStartup {
  /// The [initialize] running or completed, `null` before it and once
  /// [close] started.
  static Future<void>? _initializing;

  /// The [close] running, `null` when none is.
  static Future<void>? _closing;

  /// Releases the services [initialize] started, for [closeCurrent].
  static DisposeServices? _dispose;

  /// What [isInitialized] shows.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether [initialize] completed and [close] was not called since, now and
  /// as it changes; a failed [initialize] leaves it `false`.
  static final Observable<bool> isInitialized = _isInitialized.toObservable();

  /// Opens the capabilities [capabilities] declares, then runs
  /// [createServices], which creates the services of the generated
  /// `Services`, then starts the work of the capabilities.
  ///
  /// The capabilities open from `Environment.current`, for a process of
  /// [isolates] isolates. Without [capabilities], none opens: a test that
  /// only reads fakes, or services that need no capability, need no
  /// variable.
  ///
  /// Calling it again while it runs or once it ran gives the future of the
  /// first call. Called while a [close] runs, it starts once that [close]
  /// completed. When it throws, what it started is released with
  /// [disposeServices], the capabilities closed, and a later call tries
  /// again.
  static Future<void> initialize({
    required CreateServices createServices,
    required DisposeServices disposeServices,
    ProjectCapabilities? capabilities,
    int isolates = 1,
  }) {
    if (_initializing case final running?) return running;
    _dispose = disposeServices;
    late final Future<void> started;
    started =
        _startAfterClose(
          createServices,
          capabilities: capabilities,
          isolates: isolates,
        ).catchError((Object error, StackTrace stackTrace) async {
          if (identical(_initializing, started)) {
            _initializing = null;
          }
          try {
            await disposeServices();
          } on Object {
            // The error of the start explains more than one of the release.
          }
          try {
            await CapabilitiesStartup.close();
          } on Object {
            // The error of the start explains more than one of the closing.
          }
          Error.throwWithStackTrace(error, stackTrace);
        });
    return _initializing = started;
  }

  /// Releases the services the last [initialize] started and closes the
  /// capabilities, as [close] does, without the generated `Services`: the
  /// server of `fiber_scribe_backend` calls it once it stopped serving.
  ///
  /// It only closes the capabilities when [initialize] never ran.
  static Future<void> closeCurrent() {
    final dispose = _dispose;
    if (dispose == null) return CapabilitiesStartup.close();
    return close(dispose);
  }

  /// Releases the services with [disposeServices], which also releases the
  /// fakes a test registered, then closes the capabilities.
  ///
  /// Before [initialize], it releases only those fakes. Calling it again
  /// while it runs gives the future of the first call. It waits for an
  /// [initialize] still running, and does nothing more when that one failed,
  /// since it released what it started itself.
  static Future<void> close(DisposeServices disposeServices) {
    final initializing = _initializing;
    if (initializing == null) return _closing ?? disposeServices();
    _initializing = null;
    late final Future<void> closing;
    closing = _closeAfter(initializing: initializing, disposeServices: disposeServices).whenComplete(() {
      if (identical(_closing, closing)) {
        _closing = null;
      }
    });
    return _closing = closing;
  }

  /// Waits for a [close] still running, opens [capabilities] unless it is
  /// null, runs [createServices], then starts the work of the capabilities.
  static Future<void> _startAfterClose(
    CreateServices createServices, {
    required ProjectCapabilities? capabilities,
    required int isolates,
  }) async {
    if (_closing case final closing?) {
      await closing.then<void>((_) {}, onError: (Object _) {});
    }
    if (capabilities != null) {
      await CapabilitiesStartup.open(capabilities, isolates: isolates);
    }
    await createServices();
    if (capabilities != null) CapabilitiesStartup.start();
    _isInitialized.setTrue();
  }

  /// Waits for [initializing] when it has not completed, then releases the
  /// services with [disposeServices]; does nothing when it failed.
  static Future<void> _closeAfter({
    required Future<void> initializing,
    required DisposeServices disposeServices,
  }) async {
    if (!_isInitialized.value) {
      try {
        await initializing;
      } on Object {
        return;
      }
    }
    _isInitialized.setFalse();
    try {
      await disposeServices();
    } finally {
      await CapabilitiesStartup.close();
    }
  }
}

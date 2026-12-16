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

import 'package:engine/kit.dart'
    show ServerStartup, StartupCloseAlone, StartupCloseJoin, StartupCloseRun, StartupJoin, StartupRun, StartupStep;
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
///
/// The engine decides each call as calls overlap (`ServerStartup`): what
/// a start or a close runs, which future it joins and which it waits for.
/// This class keeps the futures and the callbacks, and runs the steps.
abstract final class ServicesStartup {
  /// The decisions of the engine.
  static final ServerStartup _startup = ServerStartup();

  /// The last start, by its run.
  static _Run? _started;

  /// The last close, by its run.
  static _Run? _closed;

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
    switch (_startup.initialize(isWithCapabilities: capabilities != null)) {
      case StartupJoin(:final run):
        return _future(_started, run);
      case StartupRun(:final run, :final after, :final steps):
        _dispose = disposeServices;
        late final Future<void> started;
        started =
            _start(
              steps,
              after: after == null ? null : _future(_closed, after),
              createServices: createServices,
              capabilities: capabilities,
              isolates: isolates,
            ).catchError((Object error, StackTrace stackTrace) async {
              final failure = _startup.failed(run);
              if (failure.isCurrent && identical(_started?.future, started)) _started = null;
              for (final step in failure.steps) {
                try {
                  await _undo(step, disposeServices: disposeServices);
                } on Object {
                  // The error of the start explains more than one of its undoing.
                }
              }
              Error.throwWithStackTrace(error, stackTrace);
            });
        _started = _Run(run: run, future: started);
        return started;
    }
  }

  /// Releases the services the last [initialize] started and closes the
  /// capabilities, as [close] does, without the generated `Services`: the
  /// server of `fiber_scribe_backend` calls it once it stopped serving.
  ///
  /// It only closes the capabilities when [initialize] never ran.
  static Future<void> closeCurrent() => _close(isServer: true, disposeServices: _dispose);

  /// Releases the services with [disposeServices], which also releases the
  /// fakes a test registered, then closes the capabilities.
  ///
  /// Before [initialize], it releases only those fakes. Calling it again
  /// while it runs gives the future of the first call. It waits for an
  /// [initialize] still running, and does nothing more when that one failed,
  /// since it released what it started itself.
  static Future<void> close(DisposeServices disposeServices) =>
      _close(isServer: false, disposeServices: disposeServices);

  /// Closes as the engine decides, [isServer] for [closeCurrent].
  static Future<void> _close({required bool isServer, required DisposeServices? disposeServices}) {
    switch (_startup.close(isServer: isServer)) {
      case StartupCloseJoin(:final run):
        return _future(_closed, run);
      case StartupCloseAlone(:final steps):
        return _undo(steps.single, disposeServices: disposeServices);
      case StartupCloseRun(:final run, :final after, :final steps):
        late final Future<void> closing;
        closing =
            _closeRun(
              steps,
              after: after == null ? null : _future(_started, after),
              disposeServices: disposeServices!,
            ).whenComplete(() {
              if (_startup.closed(run) && identical(_closed?.future, closing)) _closed = null;
            });
        _closed = _Run(run: run, future: closing);
        return closing;
    }
  }

  /// Runs the [steps] of a start, after [after] when a close runs.
  static Future<void> _start(
    List<StartupStep> steps, {
    required Future<void>? after,
    required CreateServices createServices,
    required ProjectCapabilities? capabilities,
    required int isolates,
  }) async {
    for (final step in steps) {
      switch (step) {
        case StartupStep.wait:
          await after?.then<void>((_) {}, onError: (Object _) {});
        case StartupStep.open:
          await CapabilitiesStartup.open(capabilities!, isolates: isolates);
        case StartupStep.create:
          await createServices();
        case StartupStep.start:
          CapabilitiesStartup.start();
        case StartupStep.ready:
          _mark(isReady: true);
        case StartupStep.unready || StartupStep.dispose || StartupStep.close:
          throw StateError('$step is not a step of a start');
      }
    }
  }

  /// Runs the [steps] of a close, after [after] when the start is not
  /// ready yet; the capabilities close even when the release throws.
  static Future<void> _closeRun(
    List<StartupStep> steps, {
    required Future<void>? after,
    required DisposeServices disposeServices,
  }) async {
    Object? failure;
    StackTrace? failureTrace;
    for (final step in steps) {
      switch (step) {
        case StartupStep.wait:
          try {
            await after;
          } on Object {
            return;
          }
        case StartupStep.unready:
          _mark(isReady: false);
        case StartupStep.dispose:
          try {
            await disposeServices();
          } on Object catch (error, stackTrace) {
            failure = error;
            failureTrace = stackTrace;
          }
        case StartupStep.close:
          await CapabilitiesStartup.close();
        case StartupStep.open || StartupStep.create || StartupStep.start || StartupStep.ready:
          throw StateError('$step is not a step of a close');
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureTrace!);
  }

  /// Runs [step], the release of the services or the closing of the
  /// capabilities.
  static Future<void> _undo(StartupStep step, {required DisposeServices? disposeServices}) => switch (step) {
    StartupStep.dispose => disposeServices!(),
    StartupStep.close => CapabilitiesStartup.close(),
    _ => throw StateError('$step does not undo a start'),
  };

  /// Records whether the services are ready, in the engine and in
  /// [isInitialized].
  static void _mark({required bool isReady}) {
    _startup.mark(isReady: isReady);
    if (isReady) {
      _isInitialized.setTrue();
    } else {
      _isInitialized.setFalse();
    }
  }

  /// The future of [run], which [last] holds.
  static Future<void> _future(_Run? last, int run) {
    if (last == null || last.run != run) throw StateError('no future is kept for the run $run');
    return last.future;
  }
}

/// A start or a close, by the run the engine gave it.
final class _Run {
  /// The [future] of [run].
  const _Run({required this.run, required this.future});

  /// The number of the run.
  final int run;

  /// What the run completes with.
  final Future<void> future;
}

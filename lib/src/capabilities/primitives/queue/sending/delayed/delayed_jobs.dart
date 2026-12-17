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

/// Where a job waits for its time: a push with a delay, a retry, a snooze,
/// a job over its rate limit and a debounced job.
///
/// Pub/Sub has no delay, and SQS one of at most fifteen minutes. A delay
/// of a day, a retry in ten minutes and a debounce must behave the same on
/// the three brokers, so they cannot rest on the broker: the job waits
/// here, and a loop on each instance publishes it once it is due.
///
/// Two places hold the waiting jobs. `PostgresDelayedJobs` writes them in
/// `__queue_delayed__`, so that they leave with a dump of the database and
/// survive a Valkey that restarts empty: it is the one of a server, which
/// always has a database. `ValkeyDelayedJobs` keeps them in a sorted set
/// of Valkey, for a test that opens the queues without a database. Both
/// keep the same promises: a due job is published by one instance at a
/// time, leased for [lease] while it is, and removed only once published,
/// so an instance that dies in between leaves a duplicate, never a loss.
/// The engine runs the turns and the loop that publish the due jobs.
///
/// `QueueRuntime.open` builds one; the consumer, the outbox and the gates
/// park through it, and `QueueClient.cancel` reaches it.
///
/// ```dart
/// await delayed.park('reminders', body, const Duration(hours: 24));
/// await delayed.cancel(jobId);
/// await delayed.promote(); // publishes what is due
/// ```
abstract interface class DelayedJobs {
  /// How long a due job stays out of the other instances' reach while one
  /// publishes it, thirty seconds.
  static const Duration lease = Duration(seconds: 30);

  /// Parks [body] for [queue], to be published after [delay].
  Future<void> park(String queue, String body, Duration delay);

  /// Parks [body] for [queue] for [quiet], in place of the job of
  /// [debounceKey] still waiting, if any.
  ///
  /// A job already being published when the next one comes runs as well:
  /// a debounce merges the pushes of a burst, it does not promise a single
  /// run.
  Future<void> debounce(
    String queue,
    String debounceKey,
    String body,
    Duration quiet,
  );

  /// Removes the job [id] while it still waits, and answers whether it
  /// did.
  ///
  /// A job whose time came and that is being published may still run.
  Future<bool> cancel(String id);

  /// Publishes the due jobs, and answers how many were published.
  Future<int> promote();

  /// Starts the loop that publishes due jobs every half second.
  void start();

  /// Stops the loop, once its current turn is over.
  Future<void> stop();

  /// Lets go of what the engine keeps for these jobs; the loop must be
  /// stopped. A later [promote] or [start] opens it again.
  void close();
}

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

import 'dart:typed_data';

import 'package:engine/kit.dart' as kit;
import 'package:meta/meta.dart';

import '../../../clients/cloud/signing/payload_hash.dart';
import '../../../process/logging/logger.dart';
import '../../../types/values/size.dart';
import 'content/file_type.dart';
import 'index/object_index.dart';
import 'index/stored_object.dart';
import 'object_store.dart';
import 'object_writes.dart';
import 'upload_refusals.dart';
import 'upload_result.dart';
import 'visibility.dart';

/// The journal of `storage`, which names an upload in parts that could not
/// be abandoned.
const Logger _log = Logger('bucket');

/// One run of `BucketClient.uploadStream` on a store that writes in parts.
///
/// The kit counts the bytes against the largest size and the size
/// announced, removes the metadata as they pass, hashes the file and cuts
/// it into parts, holding the last full part back until more bytes arrive,
/// so that the last part completes the upload and a file no larger than
/// one part is written in one call (`kit.UploadStream`). This run sends
/// what the kit hands it to the store: the upload in parts opens with the
/// first part sent.
@internal
final class StreamedUpload {
  /// A run that writes at [_path] in the bucket of [visibility], through
  /// [_store], a file of [type] of at most [maxSize], announced as [length]
  /// bytes, or of a size not announced when it is null, its metadata
  /// removed when [isCleaned].
  StreamedUpload(
    this._store,
    this._path, {
    required FileType type,
    required Visibility visibility,
    required Size maxSize,
    required int? length,
    required bool isCleaned,
  }) : _type = type,
       _visibility = visibility,
       _maxSize = maxSize,
       _length = length,
       _isCleaned = isCleaned;

  /// The bucket the file goes to.
  final Visibility _visibility;

  /// The largest the file may be.
  final Size _maxSize;

  /// The store that writes the parts.
  final CheckedObjectStore _store;

  /// The key of the object.
  final ObjectKey _path;

  /// The type the name of the file gave.
  final FileType _type;

  /// The size the sender announced, or null.
  final int? _length;

  /// Whether the metadata of the file are removed as it streams.
  final bool _isCleaned;

  /// The upload in parts, once a part was sent.
  PartUpload? _upload;

  /// Reads [body] to its end, writes it with [blurHash] as its preview,
  /// and answers what the upload ended as.
  ///
  /// Every early return and every error abandons the upload in parts, so
  /// that only a completed one leaves an object.
  Future<UploadResult> run(Stream<List<int>> body, String? blurHash) async {
    final stream = kit.UploadStream(
      kind: _type.name,
      largest: _maxSize.bytes,
      length: _length,
      clean: _isCleaned,
    );
    var written = false;
    try {
      await for (final chunk in body) {
        switch (stream.feed(chunk)) {
          case kit.UploadStreamParts(:final parts):
            for (final part in parts) {
              await _send(part);
            }
          case kit.UploadStreamRejected(:final rejection):
            return _refusalOf(rejection);
        }
      }
      final kit.UploadStreamWritten file;
      switch (stream.finish()) {
        case kit.UploadStreamRejected(:final rejection):
          return _refusalOf(rejection);
        case final kit.UploadStreamWritten written:
          file = written;
      }
      for (final part in file.sent) {
        await _send(part);
      }
      final previous = await findObject(_path);
      switch (file) {
        case kit.UploadStreamWhole(isOfType: false):
          return UploadRefusals.notOfType(_type);
        case kit.UploadStreamWhole(:final bytes):
          await writeObject(_path, bytes, checksum: file.checksum, type: _type, visibility: _visibility);
        case kit.UploadStreamInParts(:final then, :final complete):
          if (then != null) await _send(then);
          final upload = _upload ??= await _open();
          await upload.complete(complete, sha256: await sha256Hex(complete));
      }
      written = true;
      return await indexObjectWritten(
        _path,
        previous: previous,
        type: _type,
        size: file.stored,
        checksum: file.checksum,
        blurHash: blurHash,
        visibility: _visibility,
      );
    } finally {
      stream.close();
      if (!written) await _abandon();
    }
  }

  /// Sends [part] through the upload in parts, opened first when it is the
  /// first part.
  Future<void> _send(Uint8List part) async {
    final upload = _upload ??= await _open();
    await upload.send(part, sha256: await sha256Hex(part));
  }

  /// The refusal of the upload the kit turned down for [rejection].
  UploadResult _refusalOf(kit.UploadRejection rejection) => switch (rejection) {
    kit.UploadRejection.tooLarge => TooLarge(_maxSize),
    kit.UploadRejection.notAsAnnounced => UploadRefusals.notAsAnnounced,
    kit.UploadRejection.metadataUnreadable => UploadRefusals.metadataUnreadable,
    kit.UploadRejection.notOfType => UploadRefusals.notOfType(_type),
  };

  /// Opens the upload in parts in the bucket of the declaration.
  Future<PartUpload> _open() => _store.openUpload(
    _path,
    visibility: _visibility,
    contentType: _type.contentType,
    inline: _type.isShownInline,
  );

  /// Abandons the upload in parts, when one was opened; a failure to
  /// abandon is logged rather than thrown over the reason the upload
  /// stopped, and the provider drops the parts once they expire.
  Future<void> _abandon() async {
    try {
      await _upload?.abort();
    } on Object catch (error) {
      _log.warning(
        'upload not abandoned',
        fields: {'key': _path, 'error': '${error.runtimeType}'},
      );
    }
  }
}

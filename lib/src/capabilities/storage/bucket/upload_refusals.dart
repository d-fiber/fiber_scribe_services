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

import 'package:engine/kit.dart' as kit;
import 'package:meta/meta.dart';

import 'content/file_type.dart';
import 'upload_result.dart';

/// The refusals of an upload the steps of the host give, worded by the
/// kit of the engine; the refusals of its admission come from
/// `kit.admitToBucket` with their message.
@internal
abstract final class UploadRefusals {
  /// The upload sent fewer or more bytes than its client announced.
  static UploadRejected get notAsAnnounced => UploadRejected(kit.uploadNotAsAnnounced);

  /// The metadata of the file cannot be removed, so it is not kept.
  static UploadRejected get metadataUnreadable => UploadRejected(kit.uploadMetadataUnreadable);

  /// The bytes of the file do not carry the signature of [type].
  static UploadRejected notOfType(FileType type) =>
      UploadRejected(kit.bucketFileTypes.firstWhere((entry) => entry.name == type.name).notOfType);
}

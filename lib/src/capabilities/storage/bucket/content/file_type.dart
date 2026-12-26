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

/// The kinds of file a `BucketClient` accepts, with what each is served as and how
/// its first bytes are checked.
///
/// The type comes from the extension of the name sent, and the bytes must
/// then carry the signature of that type: a `payload.png` that is not a
/// PNG is refused before it reaches the bucket, instead of being served
/// under a type the browser trusts. Every type here has a check; the list
/// is short on purpose. SVG, HTML and JSON are not in it, because a browser
/// runs or renders them: sent to a client that accepts [binary], they are
/// served as `application/octet-stream`, to be downloaded.
///
/// The table of the types, their content types, extensions and
/// families, and their checks live in the kit of the engine, which names
/// each kind as this enum names its values, `png`, `jpeg`, `heic`: a value
/// renamed here must be renamed there.
enum FileType {
  /// PNG, signature `89 50 4E 47 0D 0A 1A 0A`.
  png,

  /// JPEG, signature `FF D8 FF`.
  jpeg,

  /// GIF, signature `GIF87a` or `GIF89a`.
  gif,

  /// WebP, a RIFF container of type `WEBP`.
  webp,

  /// BMP, signature `BM`.
  bmp,

  /// ICO, signature `00 00 01 00`.
  ico,

  /// TIFF, signature `II*` or `MM*`.
  tiff,

  /// AVIF, an ISO media file of brand `avif` or `avis`.
  avif,

  /// HEIC and HEIF, an ISO media file of an HEIF brand.
  heic,

  /// A raw photo, which a camera writes before any processing: a TIFF
  /// (DNG, CR2, NEF, ARW, PEF, SRW), the TIFF of Olympus or Panasonic (ORF,
  /// RW2), or an ISO media file of brand `crx` (CR3). A browser cannot show
  /// it, so it is downloaded.
  raw,

  /// MP4, an ISO media file of any other brand, M4V and 3GP among them.
  mp4,

  /// QuickTime, an ISO media file of brand `qt`, or one of its first atoms.
  mov,

  /// WebM, an EBML file.
  webm,

  /// Matroska, an EBML file, as WebM.
  mkv,

  /// AVI, a RIFF container of type `AVI `, which a browser does not play,
  /// so it is downloaded.
  avi,

  /// MP3, an ID3 tag or an MPEG frame.
  mp3,

  /// M4A, an ISO media file of an audio brand.
  m4a,

  /// WAV, a RIFF container of type `WAVE`.
  wav,

  /// Ogg, signature `OggS`.
  ogg,

  /// FLAC, signature `fLaC`, or the ID3 tag some encoders put first.
  flac,

  /// PDF, signature `%PDF-`.
  pdf,

  /// A Word document, a ZIP of the Office Open XML format.
  docx,

  /// An Excel workbook, a ZIP of the Office Open XML format.
  xlsx,

  /// A PowerPoint presentation, a ZIP of the Office Open XML format.
  pptx,

  /// An OpenDocument text, a ZIP whose first entry names it.
  odt,

  /// An OpenDocument spreadsheet, a ZIP whose first entry names it.
  ods,

  /// An OpenDocument presentation, a ZIP whose first entry names it.
  odp,

  /// Plain text, UTF-8 without a NUL byte.
  text,

  /// CSV, UTF-8 without a NUL byte.
  csv,

  /// ZIP, signature `PK` followed by a local, empty or spanned header.
  zip,

  /// Anything else, unchecked, always downloaded rather than shown.
  binary;

  /// The entry the kit declares for this type.
  kit.BucketFileType get _entry => _entries[index];

  /// The `Content-Type` the object is served with.
  String get contentType => _entry.contentType;

  /// The extensions that name this type, in lower case, without the dot.
  List<String> get extensions => _entry.extensions;

  /// The family of this type; only an image upload carries a preview.
  FileFamily get family => FileFamily.values[_entry.family];

  /// Whether a browser shows this type in the page, rather than download
  /// it.
  ///
  /// Text is downloaded too: served inline, an old browser could guess it
  /// is HTML, and an object store cannot add `X-Content-Type-Options`. So
  /// are a [raw] photo and an [avi], which a browser cannot show, and an
  /// office document, which it cannot open.
  bool get isShownInline => _entry.isShownInline;

  /// The type the extension of [filename] names among [accepted], or null.
  ///
  /// A name whose extension no type claims is [binary] when [accepted]
  /// holds it. It runs in Dart over the extensions the kit declares: one
  /// call of the kit would cost more than the lookup it replaces.
  static FileType? forName(String filename, Iterable<FileType> accepted) {
    final dot = filename.lastIndexOf('.');
    final extension = dot < 0 ? '' : filename.substring(dot + 1).toLowerCase();
    final claimants = _claimants[extension];
    if (claimants == null) return accepted.contains(binary) ? binary : null;
    for (final type in accepted) {
      if (claimants.contains(type)) return type;
    }
    return null;
  }

  /// Whether [bytes] start the way this type does.
  ///
  /// The check is the one of the kit of the engine (`fileMatches`): only
  /// the first 12 bytes are
  /// read, except for [text] and [csv], whose every byte must be UTF-8
  /// without a NUL byte. An [mp4] is any ISO media file whose brand no
  /// other type claims, an office document any ZIP, [mkv] the EBML file it
  /// shares with [webm], [raw] a TIFF or a CR3, and [binary] matches
  /// anything.
  ///
  /// ```dart
  /// FileType.png.matches(Uint8List.fromList([0xFF, 0xD8, 0xFF])); // false
  /// ```
  bool matches(Uint8List bytes) => kit.fileMatches(name, bytes);
}

/// The entries the kit declares, in the order of [FileType.values], read
/// once.
final List<kit.BucketFileType> _entries = [
  for (final type in FileType.values) kit.bucketFileTypes.firstWhere((entry) => entry.name == type.name),
];

/// The types that claim each extension, built once from the table of the
/// kit, so that [FileType.forName] looks an extension up once.
final Map<String, List<FileType>> _claimants = () {
  final claimants = <String, List<FileType>>{};
  for (final type in FileType.values) {
    for (final extension in type.extensions) {
      (claimants[extension] ??= []).add(type);
    }
  }
  return claimants;
}();

/// The family of a [FileType].
enum FileFamily {
  /// Pictures, the only family whose upload may carry a blurhash.
  image,

  /// Moving pictures.
  video,

  /// Sound.
  audio,

  /// Documents to read.
  document,

  /// Archives.
  archive,

  /// Anything else.
  other,
}

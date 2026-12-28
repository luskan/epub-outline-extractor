import 'dart:collection';

import 'package:quizpilgrim_book_model/quizpilgrim_book_model.dart';

import 'epub_image_position.dart';
import 'epub_image_types.dart';

/// Add image blocks for [figures] to [section]'s structured content.
///
/// An image goes between the paragraphs where it stood in the chapter, or to
/// the end of the section when the text around it cannot be found there.
///
/// Returns a new [BookSection] with the same identity but updated
/// `structuredContentJson`. If the section had no structured content,
/// one is synthesized with only the image blocks.
BookSection embedImagePathsInSection(
  BookSection section,
  List<ExtractedFigure> figures,
) {
  if (figures.isEmpty) return section;
  if (section.content.isEmpty) return section;

  final plainText = section.content.first;
  final existing = StructuredContent.tryParse(section.structuredContentJson);
  final isUsable = existing != null && existing.isValidFor(plainText);
  final blocks = isUsable ? existing.annotations : const <ContentBlock>[];

  final finder = ImagePositionFinder(plainText);
  final images = <ContentBlock>[];
  for (final figure in figures) {
    final position = finder.find(figure.context);
    final offset = position == null
        ? plainText.length
        : _betweenParagraphs(position, plainText, blocks);
    images.add(
      ContentBlock(
        type: ContentBlockType.image,
        start: offset,
        end: offset,
        imagePath: figure.figure.path,
      ),
    );
  }
  // Images whose place is unknown follow the others.
  final ordered = images.indexed.toList()
    ..sort((a, b) {
      final byStart = a.$2.start.compareTo(b.$2.start);
      return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
    });

  final merged = <ContentBlock>[];
  var next = 0;
  for (final block in blocks) {
    while (next < ordered.length && ordered[next].$2.start <= block.start) {
      merged.add(ordered[next++].$2);
    }
    merged.add(block);
  }
  merged.addAll(ordered.skip(next).map((entry) => entry.$2));

  final content = StructuredContent(
    schemaVersion: 1,
    baseTextHash: isUsable
        ? existing.baseTextHash
        : StructuredContent.computeHash(plainText),
    annotations: merged,
    sourceHeadingNumber: existing?.sourceHeadingNumber,
  );

  return section.copyWith(structuredContentJson: content.toJsonString());
}

/// Moves [offset] out of the block or the line that it would split: before it
/// when only space precedes the image there, otherwise after it.
int _betweenParagraphs(int offset, String text, List<ContentBlock> blocks) {
  var result = offset;
  var moved = true;
  // Overlapping blocks could send the image back and forth.
  for (var i = 0; moved && i <= blocks.length; i++) {
    moved = false;
    for (final block in blocks) {
      if (block.start >= result || block.end <= result) continue;
      result = text.substring(block.start, result).trim().isEmpty
          ? block.start
          : block.end;
      moved = true;
    }
    final lineStart = result == 0 ? 0 : text.lastIndexOf('\n', result - 1) + 1;
    if (text.substring(lineStart, result).trim().isEmpty) continue;
    if (blocks.any((b) => b.end == result || b.start == result)) continue;
    final lineEnd = text.indexOf('\n', result);
    result = lineEnd < 0 ? text.length : lineEnd + 1;
    moved = true;
  }
  return result;
}

/// Walk [root] and embed image paths into every section that has
/// figures attributed to it in [figuresBySection].
BookSection embedImagePathsInTree(
  BookSection root,
  Map<BookSection, List<ExtractedFigure>> figuresBySection,
) {
  final figures = figuresBySection[root] ?? const <ExtractedFigure>[];
  final updatedRoot = embedImagePathsInSection(root, figures);

  if (updatedRoot.subsections.isEmpty) return updatedRoot;

  final updatedChildren = <BookSection>[
    for (final child in updatedRoot.subsections)
      embedImagePathsInTree(child, figuresBySection),
  ];

  var changed = false;
  for (var i = 0; i < updatedChildren.length; i++) {
    if (!identical(updatedChildren[i], updatedRoot.subsections[i])) {
      changed = true;
      break;
    }
  }

  return changed
      ? updatedRoot.copyWith(subsections: updatedChildren)
      : updatedRoot;
}

/// Group an extraction result's figures by owner section.
Map<BookSection, List<ExtractedFigure>> groupFiguresBySection(
  EpubImageExtractionResult result,
) {
  final out = HashMap<BookSection, List<ExtractedFigure>>.identity();
  for (final f in result.figures) {
    final owner = f.ownerSection;
    if (owner == null) continue;
    out.putIfAbsent(owner, () => <ExtractedFigure>[]).add(f);
  }
  return out;
}

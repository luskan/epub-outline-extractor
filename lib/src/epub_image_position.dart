import 'dart:collection';

import 'package:html/dom.dart' as dom;
import 'package:meta/meta.dart';

/// The chapter text on both sides of an image.
///
/// Only lower-case letters and digits are kept, so the text can be found again
/// after the chapter was cleaned, split into sections and laid out anew.
@immutable
class ImageTextContext {
  final String before;
  final String after;

  const ImageTextContext({this.before = '', this.after = ''});

  static const _length = 80;

  /// The context of every image element below [root].
  static Map<dom.Element, ImageTextContext> ofImagesIn(dom.Node root) {
    final text = StringBuffer();
    final positions = HashMap<dom.Element, int>.identity();
    final stack = <dom.Node>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node is dom.Text) {
        text.write(_significant(node.data));
        continue;
      }
      if (node is dom.Element) {
        final tag = node.localName?.toLowerCase();
        if (tag == 'script' || tag == 'style' || tag == 'head') continue;
        if (tag == 'img' || tag == 'image') positions[node] = text.length;
      }
      for (var i = node.nodes.length - 1; i >= 0; i--) {
        stack.add(node.nodes[i]);
      }
    }

    final all = text.toString();
    return HashMap<dom.Element, ImageTextContext>.identity()..addAll({
      for (final MapEntry(key: image, value: at) in positions.entries)
        image: ImageTextContext(
          before: all.substring(at > _length ? at - _length : 0, at),
          after: all.substring(
            at,
            at + _length < all.length ? at + _length : all.length,
          ),
        ),
    });
  }

  static final _insignificant = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static String _significant(String text) =>
      text.toLowerCase().replaceAll(_insignificant, '');
}

/// Finds places of images in the text of one section, in reading order.
class ImagePositionFinder {
  final String _text;
  final String _significant;

  /// Offset in [_text] of every character of [_significant].
  final List<int> _offsets;
  int _from = 0;

  ImagePositionFinder._(this._text, this._significant, this._offsets);

  factory ImagePositionFinder(String text) {
    final significant = StringBuffer();
    final offsets = <int>[];
    for (final match in _word.allMatches(text)) {
      // Lower case can have another length, e.g. for a dotted capital I.
      for (var i = match.start; i < match.end; i++) {
        final char = text[i].toLowerCase();
        significant.write(char);
        for (var j = 0; j < char.length; j++) {
          offsets.add(i);
        }
      }
    }
    return ImagePositionFinder._(text, significant.toString(), offsets);
  }

  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static const _lengths = [80, 40, 20, 10];

  /// The offset where the image with [context] stood, or null when the text
  /// around it is missing or occurs more than once.
  int? find(ImageTextContext context) {
    final next = _findAfter(context) ?? _findBefore(context);
    if (next == null) return null;
    _from = next;
    if (next >= _offsets.length) return _text.length;

    // Keep an opening quote or a bullet with the word that follows it.
    var offset = _offsets[next];
    final end = next == 0 ? 0 : _offsets[next - 1] + 1;
    while (offset > end && _text[offset - 1].trim().isNotEmpty) {
      offset--;
    }
    return offset;
  }

  int? _findAfter(ImageTextContext context) {
    for (final length in _lengths) {
      if (context.after.length < length) continue;
      final found = _unique(
        context.after.substring(0, length),
        (at) => _endsWith(at, context.before),
      );
      if (found != null) return found;
    }
    return null;
  }

  int? _findBefore(ImageTextContext context) {
    final before = context.before;
    for (final length in _lengths) {
      if (before.length < length) continue;
      final found = _unique(
        before.substring(before.length - length),
        (at) => _significant.startsWith(_head(context.after), at + length),
      );
      if (found != null) return found + length;
    }
    return null;
  }

  static String _head(String text) =>
      text.length > 10 ? text.substring(0, 10) : text;

  bool _endsWith(int at, String before) {
    final tail = before.length > 10
        ? before.substring(before.length - 10)
        : before;
    return at >= tail.length && _significant.startsWith(tail, at - tail.length);
  }

  /// The only occurrence of [pattern], or the only one that [isExact].
  int? _unique(String pattern, bool Function(int at) isExact) {
    final all = <int>[];
    final searchFrom = _from > pattern.length ? _from - pattern.length : 0;
    for (
      var at = _significant.indexOf(pattern, searchFrom);
      at >= 0;
      at = _significant.indexOf(pattern, at + 1)
    ) {
      all.add(at);
    }
    if (all.length > 1) all.retainWhere(isExact);
    return all.length == 1 ? all.single : null;
  }
}

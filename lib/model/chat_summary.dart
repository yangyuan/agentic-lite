import 'package:characters/characters.dart';

/// The index holds searchable text. Images and recordings are decoded only
/// when a conversation is opened.
class ChatSummary {
  ChatSummary({
    required this.id,
    required this.title,
    required this.updated,
    required this.pinned,
    required this.searchText,
  });

  final String id;
  final String title;
  final DateTime updated;
  final bool pinned;
  final String searchText;
  late final _lowercase = searchText.toLowerCase();

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    return title.toLowerCase().contains(term) || _lowercase.contains(term);
  }

  // For a match in the body, show the words around it without cutting an
  // emoji or a combined character in half.
  String? excerpt(String query) {
    final term = query.trim();
    if (term.isEmpty || title.toLowerCase().contains(term.toLowerCase())) {
      return null;
    }
    final match = RegExp(
      RegExp.escape(term),
      caseSensitive: false,
      unicode: true,
    ).firstMatch(searchText);
    if (match == null) return null;
    final prefix = searchText
        .substring(0, match.start)
        .characters
        .takeLast(26)
        .toString();
    final suffix = searchText
        .substring(match.end)
        .characters
        .take(64)
        .toString();
    return [
      if (match.start > prefix.length) '…',
      prefix,
      match[0]!,
      suffix,
      if (match.end + suffix.length < searchText.length) '…',
    ].join().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  ChatSummary copyWith({String? title, bool? pinned}) => ChatSummary(
    id: id,
    title: title ?? this.title,
    updated: updated,
    pinned: pinned ?? this.pinned,
    searchText: searchText,
  );
}

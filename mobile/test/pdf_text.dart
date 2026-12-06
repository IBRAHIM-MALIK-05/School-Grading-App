// test/pdf_text.dart
// Test helper (not a test itself): the text printed in a PDF made by the pdf package,
// so tests can check what a printed result card says.

import 'dart:convert';
import 'dart:io';

// Every text drawn in a PDF made by the pdf package (its page streams are zlib-compressed)
String pdfText(List<int> bytes) {
  final raw = latin1.decode(bytes);
  final out = StringBuffer();
  for (final m in RegExp(r'(?<!end)stream\r?\n').allMatches(raw)) {
    final end = raw.indexOf('endstream', m.end);
    if (end < 0) continue;
    final data = bytes.sublist(m.end, end);
    String content;
    try {
      content = latin1.decode(zlib.decode(data));
    } catch (_) {
      content = latin1.decode(data);
    }
    // the pdf package draws each word as [(word)]TJ: join the words with spaces
    for (final s in RegExp(r'\[?\((.*?)(?<!\\)\)\]?\s*T[jJ]').allMatches(content)) {
      out.write(s.group(1)!.replaceAll(r'\(', '(').replaceAll(r'\)', ')'));
      out.write(' ');
    }
  }
  return out.toString();
}

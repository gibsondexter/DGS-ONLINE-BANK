import 'dart:convert';
import 'dart:html' as html;

Future<bool> downloadStatementCsv(String filename, String contents) async {
  final blob = html.Blob([utf8.encode(contents)], 'text/csv;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..download = filename
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
  return true;
}

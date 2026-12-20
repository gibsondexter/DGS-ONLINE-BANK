import 'statement_download_stub.dart'
    if (dart.library.html) 'statement_download_web.dart' as platform;

Future<bool> downloadStatementCsv(String filename, String contents) =>
    platform.downloadStatementCsv(filename, contents);

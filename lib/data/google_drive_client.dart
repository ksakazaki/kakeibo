import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../config.dart';
import 'api_errors.dart';

/// A spreadsheet in Google Drive.
typedef SpreadsheetFileInfo = ({String spreadsheetId, String fileName});

/// Finds spreadsheets in Google Drive.
final class GoogleDriveClient {
  final drive.DriveApi _driveApi;

  /// Creates a client that sends its requests through [client].
  GoogleDriveClient(http.Client client) : _driveApi = drive.DriveApi(client);

  /// Loads the email address of the user, or an empty string if it is hidden.
  Future<String> loadEmail() => translateReadErrors(() async {
    final about = await _driveApi.about.get($fields: 'user(emailAddress)');
    return about.user?.emailAddress ?? '';
  });

  /// Lists the user's kakeibo spreadsheets, most recently modified first.
  Future<List<SpreadsheetFileInfo>> listSpreadsheets() => translateReadErrors(
    () async {
      final fileList = await _driveApi.files.list(
        orderBy: 'modifiedTime desc',
        q:
            "mimeType='application/vnd.google-apps.spreadsheet' "
            "and name contains '$spreadsheetNameKeyword' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );
      return [
        for (final file in fileList.files ?? <drive.File>[])
          if (file.id != null && file.name != null)
            (spreadsheetId: file.id!, fileName: file.name!),
      ];
    },
  );
}

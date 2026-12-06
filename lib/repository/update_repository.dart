import 'dart:convert';

import 'package:yamata_launcher/constants/app_constants.dart';
import 'package:yamata_launcher/models/update_info.dart';
import 'package:yamata_launcher/utils/http_helper.dart';
import 'package:yamata_launcher/services/update_service.dart';

class UpdateRepository {
  Future<UpdateInfo?> fetchUpdateInfo() async {
    final url =
        "https://api.github.com/repos/${AppConstants.repositoryBasePath}/releases/latest";
    var fileToSearch = UpdateService.getUpdateFileName();
    if (fileToSearch == null) return null;
    final client = InactivityHttpClient();
    try {
      var res = await client.get(Uri.parse(url));
      if (res.statusCode == 200) {
        var json = jsonDecode(res.body);
        String? downloadUrl;
        for (var asset in json['assets']) {
          if (asset['name'] == fileToSearch) {
            downloadUrl = asset['browser_download_url'];
            break;
          }
        }
        if (downloadUrl == null) return null;
        return UpdateInfo(
          version: (json['tag_name'] ?? "").toString().replaceFirst("v", ""),
          changelog: json['body'] ?? "",
          fileToDownload: downloadUrl,
        );
      } else {
        return null;
      }
    } catch (e) {
      return null;
    } finally {
      client.close();
    }
  }
}

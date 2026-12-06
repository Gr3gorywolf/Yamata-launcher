import 'dart:convert';
import 'dart:io';

import 'package:yamata_launcher/constants/app_constants.dart';
import 'package:yamata_launcher/models/emulator_intent.dart';
import 'package:yamata_launcher/services/cache_service.dart';
import 'package:yamata_launcher/services/files_system_service.dart';
import 'package:yamata_launcher/services/native/intents_android_interface.dart';
import 'package:yamata_launcher/utils/cached_fetch.dart';
import 'package:yamata_launcher/utils/http_helper.dart';

class EmulatorIntentsRepository {
  Future<bool> updateEmulatorIntentsFile() async {
    var baseUrl = "${AppConstants.apiBasePath}/Configs/EmulatorIntents.json";
    final client = InactivityHttpClient();
    try {
      var res = await client.get(Uri.parse(baseUrl));
      if (res.statusCode == 200) {
        var consoleIntentsFile =
            File(FileSystemService.emulatorIntentsFilePath);
        await consoleIntentsFile.writeAsString(res.body);
        return true;
      }
    } catch (e) {
    } finally {
      client.close();
    }

    return false;
  }
}

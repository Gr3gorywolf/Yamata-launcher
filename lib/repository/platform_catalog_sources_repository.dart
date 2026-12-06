import 'dart:convert';

import 'package:yamata_launcher/models/platform_catalog_source.dart';
import 'package:yamata_launcher/utils/http_helper.dart';

class ConsoleSourcesRepository {
  Future<PlatformCatalogSource?> fetchSource(String sourceUrl) async {
    final client = InactivityHttpClient();
    try {
      var res = await client.get(Uri.parse(sourceUrl));
      if (res.statusCode == 200) {
        final decoded = utf8.decode(res.bodyBytes);
        var responseData = json.decode(decoded);
        return PlatformCatalogSource.fromJson(responseData);
      } else {
        return null;
      }
    } catch (e) {
      print('Error fetching catalog source: $e');
      return null;
    } finally {
      client.close();
    }
  }
}

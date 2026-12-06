import 'dart:convert';
import 'dart:io';
import 'package:collection/collection.dart';
import 'package:provider/provider.dart';
import 'package:yamata_launcher/constants/files_constants.dart';
import 'package:yamata_launcher/database/app_database.dart';
import 'package:yamata_launcher/database/daos/library_dao.dart';
import 'package:yamata_launcher/models/console.dart';
import 'package:yamata_launcher/models/launchbox_registry.dart';
import 'package:yamata_launcher/models/rom_info.dart';
import 'package:yamata_launcher/constants/app_constants.dart';
import 'package:yamata_launcher/models/rom_metadata.dart';
import 'package:yamata_launcher/services/console_service.dart';
import 'package:yamata_launcher/services/files_system_service.dart';
import 'package:yamata_launcher/services/rom_service.dart';
import 'package:yamata_launcher/utils/cached_fetch.dart';
import 'package:yamata_launcher/utils/http_helper.dart';
import 'package:yamata_launcher/utils/plain_text_search.dart';
import 'package:yamata_launcher/utils/string_helper.dart';

import '../providers/library_provider.dart';

class RomsRepository {
  Future<List<RomInfo>> fetchRoms(Console console,
      {bool forceCache = false}) async {
    Map<String, RomInfo> roms = {};
    final url =
        "${AppConstants.libretroMetadatasLastRelease}/${console.slug}.json";
    var externalConsoles = ConsoleService.externalPlatformCatalogs;
    var foundExternalSources =
        externalConsoles.where((c) => c.console.slug == console.slug).toList();
    final result =
        await CachedFetch.withContentLengthSignature<Map<String, RomInfo>>(
      key: console.slug ?? "unknown_console",
      url: url,
      parser: (json) {
        final Map<String, RomInfo> roms = {};
        for (final rom in json['games']) {
          roms[rom['slug'] ?? ""] = RomInfo.fromJson(rom);
        }
        return roms;
      },
      forceCache: forceCache,
    );

    if (result != null) roms.addAll(result);
    if (foundExternalSources.isNotEmpty) {
      for (var source in foundExternalSources) {
        var consoleSource = await ConsoleService.getConsoleSource(source);
        if (consoleSource == null) continue;

        for (var rom in consoleSource.games) {
          roms[rom.slug ?? ""] = rom;
        }
      }
    }

    return roms.values.toList();
  }

  Future<List<RomInfo>> searchRoms(String query) async {
    final client = InactivityHttpClient();
    var searchUrl =
        "${AppConstants.serverBaseUrl}search?q=${Uri.encodeComponent(query)}";
    try {
      var res = await client.get(Uri.parse(searchUrl));
      if (res.statusCode == 200) {
        var results = jsonDecode(res.body) as List<dynamic>;
        return results.map<RomInfo>((json) => RomInfo.fromJson(json)).toList();
      } else {
        return [];
      }
    } finally {
      client.close();
    }
  }

  Future<List<RomInfo>> searchFromExternalSources(String query) async {
    var externalConsoles = ConsoleService.externalPlatformCatalogs;
    var allRoms = <RomInfo>[];
    if (externalConsoles.isNotEmpty) {
      for (var console in externalConsoles) {
        var consoleSource = await ConsoleService.getConsoleSource(console);
        if (consoleSource == null) continue;
        for (var rom in consoleSource.games) {
          allRoms.add(rom);
        }
      }
    }
    var romTitles = allRoms.map((rom) => rom.name ?? "").toList();
    var searchResults =
        PlainTextSearch.search(query, romTitles).map((e) => e.item).toList();
    print(searchResults);
    print("Found ${searchResults.length} roms from external sources");
    return allRoms.where((rom) => searchResults.contains(rom.name)).toList();
  }

  Future<List<RomInfo>> getImportedRoms(String query) async {
    if (db == null) return [];
    var importedRoms = await LibraryDao(db!).getImported();

    var importedRomsTitles =
        importedRoms.map((rom) => rom?.rom.name ?? "").toList();
    var importedRomsResults = PlainTextSearch.search(query, importedRomsTitles)
        .map((res) => res.item)
        .toList();
    print(importedRomsResults);
    return importedRoms
        .where(
            (libraryRom) => importedRomsResults.contains(libraryRom.rom.name))
        .toList()
        .map((e) => e.rom)
        .toList();
  }

  Future<RomInfo?> fetchRomDetails(String infoLink) async {
    final client = InactivityHttpClient();
    try {
      var res = await client.get(Uri.parse(infoLink));
      if (res.statusCode == 200) {
        return RomInfo.fromJson(json.decode(res.body));
      } else {
        return null;
      }
    } finally {
      client.close();
    }
  }

  Future<List<String>> fetchWindowsExecutableNames() async {
    var url = "${AppConstants.libretroMetadatasLastRelease}/all-execs-raw.json";
    final result = await CachedFetch.withContentLengthSignature<List<String>>(
        key: "executables",
        url: url,
        parser: (json) {
          List<String> executables = [];
          for (final item in json) {
            if ([
              ...SETUP_FILE_NAMES,
              ...REDIST_FILE_MATCHES,
              ...ENGINE_FILE_MATCHES,
              ...UNINSTS_FILE_NAMES
            ].where((match) => item.toLowerCase().contains(match)).isNotEmpty) {
              continue;
            }
            var executableName =
                item.contains("/") ? item.split("/").last : item;
            executables.add(executableName.toLowerCase());
          }
          return executables;
        },
        timeout: Duration(seconds: 10));
    return result ?? [];
  }

  Future<List<LaunchboxRegistry>> fetchLaunchboxRegistry() async {
    var url = "${AppConstants.libretroMetadatasSite}/libretro-index.json";
    final result =
        await CachedFetch.withContentLengthSignature<List<LaunchboxRegistry>>(
            key: "launchbox_registry",
            url: url,
            parser: (json) {
              print("Parsing launchbox registry");
              List<LaunchboxRegistry> registry = [];
              for (final item in json) {
                registry.add(LaunchboxRegistry.fromJson(item));
              }
              return registry;
            },
            timeout: Duration(seconds: 10));
    return result ?? [];
  }

  Future<List<RomMetadata>?> fetchRomMetadata(
      String value, RomMetadataLookups lookup) async {
    var url =
        "${AppConstants.libretroMetadatasSite}/${lookup.value}/${value.toLowerCase().trim()}.json";
    final result =
        await CachedFetch.withContentLengthSignature<List<RomMetadata>>(
            key: "rom_metadata_${lookup.value}_$value",
            url: url,
            parser: (json) {
              List<RomMetadata> metadatas = [];
              if (lookup == RomMetadataLookups.SLUG) {
                // for slugs, the libretro metadatas site returns a list of matching roms with their metadata, since multiple roms can share the same slug (for example, different versions of the same game)
                var newMetadata = RomMetadata.fromJson(json);
                if (json['releaseDate'] != null ||
                    json['rating'] != null ||
                    json['portraitUrl'] != null) {
                  newMetadata.info = RomInfo.fromJson(json);
                }
                metadatas.add(newMetadata);
              } else if (lookup != RomMetadataLookups.EXEC_NAME) {
                for (final item in json) {
                  metadatas.add(RomMetadata.fromJson(item));
                }
              } else {
                // for executable names, we return a single metadata with the name as value, since the libretro metadatas site returns a list of executable names without any additional metadata
                metadatas
                    .add(RomMetadata(name: json['name'], console: "windows"));
              }
              return metadatas;
            },
            timeout: Duration(seconds: 10));
    return result;
  }
}

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../config/app_config.dart';
import '../utils/url_resolver.dart';

// The three providers below are initialised in main() and overridden there.
final documentsDirectoryProvider = Provider<Directory>(
  (ref) => throw UnimplementedError('documentsDirectoryProvider not set'),
);

final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider not set'),
);

final preferencesProvider = Provider<SharedPreferencesWithCache>(
  (ref) => throw UnimplementedError('preferencesProvider not set'),
);

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

final urlResolverProvider = Provider<UrlResolver>(
  (ref) => UrlResolver(AppConfig.baseUri),
);

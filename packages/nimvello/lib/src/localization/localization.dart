import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

extension NimvelloTrans on String {
  /// The text for this key in the current locale, with every `:name` replaced
  /// by its value in [params].
  ///
  /// ```dart
  /// 'posts.created'.trans({'name': 'Ada'}); // "Created by :name"
  /// ```
  ///
  /// A key that the locale lacks is read from the first one in
  /// `NimvelloConfig.locales`. A key that both lack is returned as it is.
  String trans([Map<String, Object> params = const {}]) =>
      translate(this, params: params);
}

/// [NimvelloTrans.trans] with a [fallback] text for a key that no locale has.
/// The framework's own texts use it, so that an app may translate them.
String translate(
  String key, {
  Map<String, Object> params = const {},
  String? fallback,
}) {
  final text =
      Get.translations['${Get.locale}']?[key] ??
      Get.translations['${Get.fallbackLocale}']?[key] ??
      fallback ??
      key;
  return text.replaceAllMapped(
    RegExp(r':(\w+)'),
    (match) => '${params[match[1]] ?? match[0]}',
  );
}

/// Reads `lang/<locale>.json` for every one of [locales].
Future<void> loadTranslations(List<String> locales) async {
  for (final locale in locales) {
    final json = await rootBundle.loadString('lang/$locale.json', cache: false);
    Get.addTranslations({
      locale: _flatten(jsonDecode(json) as Map<String, dynamic>),
    });
  }
}

/// `{"posts": {"created": "…"}}` as `{"posts.created": "…"}`.
Map<String, String> _flatten(Map<String, dynamic> json, [String prefix = '']) {
  return {
    for (final MapEntry(:key, :value) in json.entries)
      if (value is Map<String, dynamic>)
        ..._flatten(value, '$prefix$key.')
      else
        '$prefix$key': '$value',
  };
}

/// What `Nimvello.locale` returns. `null` without a booted, translated app.
final activeLocale = Rxn<Locale>();

/// Loads the locale to start with, and the fallback, and makes it the app's.
/// Leaves the app as it is when [isStale] after loading.
Future<void> startLocale(
  List<String> locales,
  String? saved, {
  required bool Function() isStale,
}) async {
  final current = pickLocale(locales, saved);
  await loadTranslations({locales.first, current}.toList());
  if (isStale()) return;
  Get.fallbackLocale = toLocale(locales.first);
  Get.locale = toLocale(current);
  activeLocale.value = Get.locale;
}

/// Undoes [startLocale].
void forgetLocale() {
  activeLocale.value = null;
  Get.locale = null;
  Get.fallbackLocale = null;
  Get.clearTranslations();
}

/// [saved], else the first language of the device that is in [locales], else
/// the first of [locales].
String pickLocale(List<String> locales, String? saved) {
  final device = WidgetsBinding.instance.platformDispatcher.locales;
  final wanted = [
    ?saved,
    for (final locale in device) ...[
      '${locale.languageCode}_${locale.countryCode}',
      locale.languageCode,
    ],
  ];
  return wanted.firstWhere(locales.contains, orElse: () => locales.first);
}

/// `en` or `pt_BR` as a [Locale].
Locale toLocale(String code) {
  final parts = code.split('_');
  return Locale(parts.first, parts.length > 1 ? parts[1] : null);
}

/// Rebuilds every widget. `trans` has no context to depend on, so a const
/// widget would otherwise keep the text of the previous locale.
void rebuildApp() {
  void rebuild(Element element) {
    element.markNeedsBuild();
    element.visitChildren(rebuild);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
}

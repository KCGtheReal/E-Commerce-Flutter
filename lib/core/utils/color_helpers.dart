import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

Color parseHexColor(String hex, {Color fallback = AppColors.onyxBlack}) {
  final cleaned = hex.trim().replaceAll('#', '');
  if (cleaned.length == 6) {
    final parsed = int.tryParse('FF$cleaned', radix: 16);
    if (parsed != null) {
      return Color(parsed);
    }
  } else if (cleaned.length == 8) {
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed != null) {
      return Color(parsed);
    }
  }
  return fallback;
}

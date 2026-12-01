import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'database_helper.dart';

class ScanResult {
  final String rawText;
  final Map<String, dynamic>? medicine;
  final DateTime? expiryDate;
  final String expiryStatus; // 'valid', 'expiring_soon', 'expired', 'unknown'
  final String expiryMessage;

  ScanResult({
    required this.rawText,
    this.medicine,
    this.expiryDate,
    required this.expiryStatus,
    required this.expiryMessage,
  });
}

class OcrService {
  static Future<ScanResult> analyzeImage(File imageFile) async {
    final inputImage = InputImage.fromFile(imageFile);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      String fullText = recognizedText.text;

      // 1. البحث عن الدواء في قاعدة البيانات
      final matchedMed = await DatabaseHelper.instance.findBestMatch(fullText);

      // 2. استخراج تاريخ الانتهاء
      DateTime? detectedExpiry = _extractExpiryDate(fullText);
      String status = 'unknown';
      String message = 'لم يتم رصد تاريخ انتهاء واضح على الصورة، يرجى التحقق يدوياً.';

      if (detectedExpiry != null) {
        final now = DateTime.now();
        final difference = detectedExpiry.difference(now).inDays;

        if (difference < 0) {
          status = 'expired';
          message = 'تحذير: الدواء منتهي الصلاحية! (${detectedExpiry.month}/${detectedExpiry.year}) - لا تستخدمه.';
        } else if (difference <= 30) {
          status = 'expiring_soon';
          message = 'تنبيه: تنتهي صلاحية الدواء قريباً (${detectedExpiry.month}/${detectedExpiry.year}).';
        } else {
          status = 'valid';
          message = 'صالح للاستخدام حتى (${detectedExpiry.month}/${detectedExpiry.year}).';
        }
      }

      return ScanResult(
        rawText: fullText,
        medicine: matchedMed,
        expiryDate: detectedExpiry,
        expiryStatus: status,
        expiryMessage: message,
      );
    } finally {
      textRecognizer.close();
    }
  }

  // استخراج أحدث تاريخ موجود على العلبة (تاريخ الانتهاء دائماً أحدث من تاريخ الإنتاج)
  static DateTime? _extractExpiryDate(String text) {
    List<DateTime> foundDates = [];

    // صيغ مثل: 08/2027 أو 08-27 أو 12.2026
    final regexMonthYear = RegExp(r'\b(0?[1-9]|1[0-2])[\/\-\.](20\d{2}|\d{2})\b');
    for (final match in regexMonthYear.allMatches(text)) {
      int month = int.parse(match.group(1)!);
      int year = int.parse(match.group(2)!);
      if (year < 100) year += 2000;
      if (year >= 2020 && year <= 2035) {
        // اعتبار الصلاحية لنهاية الشهر
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

    // صيغ مثل: 2027/08 أو 2027-08
    final regexYearMonth = RegExp(r'\b(20\d{2})[\/\-\.](0?[1-9]|1[0-2])\b');
    for (final match in regexYearMonth.allMatches(text)) {
      int year = int.parse(match.group(1)!);
      int month = int.parse(match.group(2)!);
      if (year >= 2020 && year <= 2035) {
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

    if (foundDates.isEmpty) return null;
    foundDates.sort();
    return foundDates.last; // أحدث تاريخ هو تاريخ الانتهاء
  }
}

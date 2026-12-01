import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:path/path.dart' as p;
import 'package:string_similarity/string_similarity.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static sqflite.Database? _database;

  DatabaseHelper._init();

  Future<sqflite.Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('mediscan_sudan_v2.db');
    return _database!;
  }

  Future<sqflite.Database> _initDB(String filePath) async {
    final dbPath = await sqflite.getDatabasesPath();
    final path = p.join(dbPath, filePath);
    return await sqflite.openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(sqflite.Database db, int version) async {
    await db.execute('''
      CREATE TABLE medicines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trade_name TEXT NOT NULL,
        generic_name TEXT NOT NULL,
        company TEXT NOT NULL,
        agent TEXT NOT NULL,
        indication TEXT NOT NULL,
        dosage TEXT NOT NULL,
        side_effects TEXT NOT NULL,
        storage TEXT NOT NULL
      )
    ''');

    final batch = db.batch();
    for (var item in _initialSudanMedicines) {
      batch.insert('medicines', {
        'trade_name': item[0],
        'generic_name': item[1],
        'company': item[2],
        'agent': item[3],
        'indication': item[4],
        'dosage': item[5],
        'side_effects': 'راجع النشرة الداخلية واستشر الطبيب أو الصيدلي.',
        'storage': 'يحفظ في مكان جاف في درجة حرارة أقل من 25 مئوية.'
      });
    }
    await batch.commit(noResult: true);
  }

  Future<List> getAllMedicines() async {
    final db = await instance.database;
    return await db.query('medicines', orderBy: 'trade_name ASC');
  }

  Future<List> getAlternatives(String genericName, int excludeId) async {
    final db = await instance.database;
    final cleanGeneric = genericName.trim().toLowerCase();
    final firstToken = cleanGeneric.split(RegExp(r'[\s\+\/\(\)]')).first;
    if (firstToken.length < 3) return [];

    final all = await db.query('medicines', where: 'id != ?', whereArgs: [excludeId]);
    return all.where((m) {
      final g = m['generic_name'].toString().toLowerCase();
      return g == cleanGeneric || g.contains(firstToken);
    }).toList();
  }

  Future<int> insertMedicine(Map row) async {
    final db = await instance.database;
    final data = Map<String, Object?>.from(row);
    return await db.insert('medicines', data);
  }

  Future<int> updateMedicine(int id, Map row) async {
    final db = await instance.database;
    final data = Map<String, Object?>.from(row);
    return await db.update('medicines', data, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteMedicine(int id) async {
    final db = await instance.database;
    return await db.delete('medicines', where: 'id = ?', whereArgs: [id]);
  }

  Future findBestMatch(String scannedText) async {
    final allMeds = await getAllMedicines();
    if (scannedText.trim().isEmpty) return null;

    final lines = scannedText.split('\n');
    Map? bestMed;
    double highestScore = 0.0;

    for (var med in allMeds) {
      String tradeName = med['trade_name'].toString().toLowerCase();
      String firstWord = tradeName.split(' ').first;

      for (var line in lines) {
        String cleanLine = line.trim().toLowerCase();
        if (cleanLine.length < 3) continue;

        double scoreFull = cleanLine.similarityTo(tradeName);
        double scoreFirst = (firstWord.length >= 4 && cleanLine.contains(firstWord))
            ? 0.85
            : cleanLine.similarityTo(firstWord);
        double maxLineScore = scoreFull > scoreFirst ? scoreFull : scoreFirst;

        if (maxLineScore > highestScore) {
          highestScore = maxLineScore;
          bestMed = med;
        }
      }
    }

    return highestScore >= 0.55 ? bestMed : null;
  }
}

class ScanResult {
  final String rawText;
  final Map? medicine;
  final DateTime? expiryDate;
  final String expiryStatus;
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
  // تحليل صورتين: الأولى للواجهة (الاسم/المادة) والثانية للتاريخ بشكل مستقل
  static Future<ScanResult> analyzeTwoImages(File frontImageFile, File? expiryImageFile) async {
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      // 1. قراءة نص الصورة الأولى (واجهة الدواء)
      final frontInput = InputImage.fromFile(frontImageFile);
      final RecognizedText frontRecognized = await textRecognizer.processImage(frontInput);
      String frontText = frontRecognized.text;

      final matchedMed = await DatabaseHelper.instance.findBestMatch(frontText);

      // 2. قراءة نص الصورة الثانية (تاريخ الصلاحية) إن وُجدت، وإلا البحث في الأولى كاحتياطي
      String expirySourceText = frontText;
      String combinedRawText = frontText;

      if (expiryImageFile != null) {
        final expiryInput = InputImage.fromFile(expiryImageFile);
        final RecognizedText expiryRecognized = await textRecognizer.processImage(expiryInput);
        expirySourceText = expiryRecognized.text;
        combinedRawText = '$frontText\n--- نص صورة التاريخ ---\n$expirySourceText';
      }

      DateTime? detectedExpiry = _extractExpiryDate(expirySourceText);
      if (detectedExpiry == null && expiryImageFile != null) {
        detectedExpiry = _extractExpiryDate(frontText);
      }

      String status = 'unknown';
      String message = 'لم يتم رصد تاريخ انتهاء واضح، يرجى التحقق يدوياً من العلبة.';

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
        rawText: combinedRawText,
        medicine: matchedMed,
        expiryDate: detectedExpiry,
        expiryStatus: status,
        expiryMessage: message,
      );
    } finally {
      textRecognizer.close();
    }
  }

  static DateTime? _extractExpiryDate(String text) {
    List<DateTime> foundDates = [];

    final regexMonthYear = RegExp(r'\b(0?[1-9]|1[0-2])[\/\-\.\s](20\d{2}|\d{2})\b');
    for (final match in regexMonthYear.allMatches(text)) {
      int month = int.parse(match.group(1)!);
      int year = int.parse(match.group(2)!);
      if (year < 100) year += 2000;
      if (year >= 2020 && year <= 2035) {
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

    final regexYearMonth = RegExp(r'\b(20\d{2})[\/\-\.\s](0?[1-9]|1[0-2])\b');
    for (final match in regexYearMonth.allMatches(text)) {
      int year = int.parse(match.group(1)!);
      int month = int.parse(match.group(2)!);
      if (year >= 2020 && year <= 2035) {
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

    if (foundDates.isEmpty) return null;
    foundDates.sort();
    return foundDates.last;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseHelper.instance.database;
  runApp(const MediScanApp());
}

class MediScanApp extends StatelessWidget {
  const MediScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MediScan - مساعد صيدلي ذكي',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.teal,
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: MainNavigationScreen(),
      ),
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _selectedIndex = 0;
  ScanResult? _latestResult;

  void _onScanComplete(ScanResult result) {
    setState(() {
      _latestResult = result;
      _selectedIndex = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      CameraScanScreen(onScanComplete: _onScanComplete),
      ResultScreen(
        result: _latestResult,
        onAddedToMeds: () {
          setState(() => _selectedIndex = 2);
        },
        onSelectAlternative: (altMed) {
          setState(() {
            _latestResult = ScanResult(
              rawText: altMed['trade_name'].toString(),
              medicine: altMed,
              expiryStatus: 'unknown',
              expiryMessage: 'بديل مطابق لنفس المادة الفعالة — يرجى التأكد من تاريخ الانتهاء.',
            );
          });
        },
      ),
      const MyMedsScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'MediScan | دليل الأدوية السوداني',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Colors.teal.shade700,
        centerTitle: true,
      ),
      body: screens[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        selectedItemColor: Colors.teal.shade800,
        onTap: (index) => setState(() => _selectedIndex = index),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.camera_alt_rounded),
            label: '1. مسح وبحث',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.medical_information_rounded),
            label: '2. التفاصيل والبدائل',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.alarm_rounded),
            label: '3. أدويتي',
          ),
        ],
      ),
    );
  }
}

class CameraScanScreen extends StatefulWidget {
  final Function(ScanResult) onScanComplete;
  const CameraScanScreen({super.key, required this.onScanComplete});

  @override
  State<CameraScanScreen> createState() => _CameraScanScreenState();
}

class _CameraScanScreenState extends State<CameraScanScreen> {
  bool _isLoading = false;
  String _loadingMessage = 'جاري تحليل الصور...';
  List _allMeds = [];
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadMeds();
  }

  Future<void> _loadMeds() async {
    final meds = await DatabaseHelper.instance.getAllMedicines();
    setState(() => _allMeds = meds);
  }

  // مسار التصوير على مرحلتين: (1) واجهة الدواء -> (2) تاريخ الصلاحية
  Future<void> _pickAndScanTwoSteps(ImageSource source) async {
    final picker = ImagePicker();

    // المرحلة 1: تصوير واجهة الدواء
    final frontPicked = await picker.pickImage(source: source, imageQuality: 85);
    if (frontPicked == null) return;

    if (!mounted) return;

    // المرحلة 2: نافذة تطلب تصوير تاريخ الصلاحية من كرتونة الدواء
    final bool? shouldCaptureExpiry = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.event_available, color: Colors.teal.shade700, size: 28),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'الخطوة 2: تصوير تاريخ الصلاحية',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
            ],
          ),
          content: const Text(
            'تم التقاط صورة اسم الدواء بنجاح ✅\n\nالآن يرجى تصوير تاريخ الانتهاء (EXP) المطبوع على جانب كرتونة الدواء للتحقق من صلاحيته.',
            style: TextStyle(fontSize: 15, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('تخطي التاريخ', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.camera_alt, color: Colors.white, size: 18),
              label: const Text('تصوير التاريخ الآن', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    XFile? expiryPicked;
    if (shouldCaptureExpiry == true) {
      expiryPicked = await picker.pickImage(source: source, imageQuality: 85);
    }

    setState(() {
      _isLoading = true;
      _loadingMessage = expiryPicked != null
          ? 'جاري استخراج اسم الدواء وتاريخ الصلاحية...'
          : 'جاري استخراج بيانات الدواء...';
    });

    try {
      final result = await OcrService.analyzeTwoImages(
        File(frontPicked.path),
        expiryPicked != null ? File(expiryPicked.path) : null,
      );
      widget.onScanComplete(result);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء الفحص: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showMedicineFormDialog({Map? existingMed}) async {
    final isEdit = existingMed != null;
    final tradeCtrl = TextEditingController(text: isEdit ? existingMed['trade_name'].toString() : '');
    final genericCtrl = TextEditingController(text: isEdit ? existingMed['generic_name'].toString() : '');
    final companyCtrl = TextEditingController(text: isEdit ? existingMed['company'].toString() : '');
    final agentCtrl = TextEditingController(text: isEdit ? existingMed['agent'].toString() : '');
    final indicationCtrl = TextEditingController(text: isEdit ? existingMed['indication'].toString() : '');
    final dosageCtrl = TextEditingController(text: isEdit ? existingMed['dosage'].toString() : '');
    final storageCtrl = TextEditingController(text: isEdit ? existingMed['storage'].toString() : 'يحفظ في مكان جاف أقل من 25 مئوية.');

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            isEdit ? 'تعديل بيانات الدواء' : 'إضافة دواء جديد للقاعدة',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: tradeCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم التجاري (Trade Name) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: genericCtrl,
                  decoration: const InputDecoration(labelText: 'المادة الفعالة (Generic Name) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: companyCtrl,
                  decoration: const InputDecoration(labelText: 'الشركة المصنعة (Company) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: agentCtrl,
                  decoration: const InputDecoration(labelText: 'الوكيل في السودان (Agent)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: indicationCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الاستخدام الطبي'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dosageCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الجرعة المعتادة'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: storageCtrl,
                  decoration: const InputDecoration(labelText: 'طريقة الحفظ'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700),
              onPressed: () async {
                if (tradeCtrl.text.trim().isEmpty || genericCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('يرجى إدخال الاسم التجاري والمادة الفعالة')),
                  );
                  return;
                }

                final medData = {
                  'trade_name': tradeCtrl.text.trim(),
                  'generic_name': genericCtrl.text.trim(),
                  'company': companyCtrl.text.trim().isEmpty ? 'غير محدد' : companyCtrl.text.trim(),
                  'agent': agentCtrl.text.trim().isEmpty ? 'غير محدد' : agentCtrl.text.trim(),
                  'indication': indicationCtrl.text.trim().isEmpty ? 'حسب الوصفة الطبية' : indicationCtrl.text.trim(),
                  'dosage': dosageCtrl.text.trim().isEmpty ? 'حسب إرشادات الطبيب' : dosageCtrl.text.trim(),
                  'side_effects': 'راجع النشرة الداخلية واستشر الطبيب أو الصيدلي.',
                  'storage': storageCtrl.text.trim(),
                };

                if (isEdit) {
                  await DatabaseHelper.instance.updateMedicine(existingMed['id'] as int, medData);
                } else {
                  await DatabaseHelper.instance.insertMedicine(medData);
                }

                await _loadMeds();
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(isEdit ? 'تم تعديل الدواء بنجاح' : 'تمت إضافة الدواء لقاعدة البيانات')),
                  );
                }
              },
              child: Text(isEdit ? 'حفظ التعديل' : 'إضافة الدواء', style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteMedicine(Map med) async {
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد الحذف'),
          content: Text('هل أنت متأكد من حذف "${med['trade_name']}"؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () async {
                await DatabaseHelper.instance.deleteMedicine(med['id'] as int);
                await _loadMeds();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حذف', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredMeds = _allMeds.where((m) {
      final name = m['trade_name'].toString().toLowerCase();
      final generic = m['generic_name'].toString().toLowerCase();
      final company = m['company'].toString().toLowerCase();
      final q = _searchQuery.toLowerCase();
      return name.contains(q) || generic.contains(q) || company.contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showMedicineFormDialog(),
        backgroundColor: Colors.teal.shade700,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('إضافة دواء', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.teal.shade300, width: 2),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.qr_code_scanner_rounded, size: 32, color: Colors.teal.shade700),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          '1. صوّر واجهة الدواء  ←  2. صوّر تاريخ الانتهاء',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_isLoading)
                    Column(
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 8),
                        Text(_loadingMessage, style: const TextStyle(fontSize: 13)),
                      ],
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _pickAndScanTwoSteps(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, color: Colors.white, size: 18),
                          label: const Text('بدء المسح بالكاميرا', style: TextStyle(color: Colors.white)),
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _pickAndScanTwoSteps(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: const Text('من الاستوديو'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: InputDecoration(
                hintText: 'بحث في ${_allMeds.length} دواء (الاسم، المادة الفعالة، الشركة)...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 70),
                itemCount: filteredMeds.length,
                itemBuilder: (context, index) {
                  final med = filteredMeds[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.medication, color: Colors.teal),
                      title: Text(med['trade_name'].toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      subtitle: Text(
                        '${med['generic_name']}\nالشركة: ${med['company']}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      isThreeLine: true,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit, color: Colors.blueGrey, size: 19),
                            onPressed: () => _showMedicineFormDialog(existingMed: med),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 19),
                            onPressed: () => _confirmDeleteMedicine(med),
                          ),
                        ],
                      ),
                      onTap: () {
                        widget.onScanComplete(
                          ScanResult(
                            rawText: med['trade_name'].toString(),
                            medicine: med,
                            expiryStatus: 'unknown',
                            expiryMessage: 'تم الاختيار من الدليل — يرجى التحقق من تاريخ الانتهاء.',
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ResultScreen extends StatefulWidget {
  final ScanResult? result;
  final VoidCallback onAddedToMeds;
  final Function(Map) onSelectAlternative;

  const ResultScreen({
    super.key,
    required this.result,
    required this.onAddedToMeds,
    required this.onSelectAlternative,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final FlutterTts _flutterTts = FlutterTts();
  List _alternatives = [];

  @override
  void initState() {
    super.initState();
    _initScreen();
  }

  @override
  void didUpdateWidget(covariant ResultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) {
      _initScreen();
    }
  }

  Future<void> _initScreen() async {
    if (widget.result?.expiryStatus == 'expired') {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
    final med = widget.result?.medicine;
    if (med != null) {
      final alts = await DatabaseHelper.instance.getAlternatives(
        med['generic_name'].toString(),
        med['id'] as int,
      );
      if (mounted) setState(() => _alternatives = alts);
    } else {
      if (mounted) setState(() => _alternatives = []);
    }
  }

  Future<void> _addBrandForSameGeneric(Map baseMed) async {
    final tradeCtrl = TextEditingController();
    final companyCtrl = TextEditingController();
    final agentCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة شركة / اسم تجاري لنفس المادة',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('المادة الفعالة: ${baseMed['generic_name']}',
                    style: TextStyle(color: Colors.teal.shade800, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: tradeCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم التجاري الجديد (Trade Name) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: companyCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الشركة المصنعة (Company) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: agentCtrl,
                  decoration: const InputDecoration(labelText: 'الوكيل في السودان (Agent)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.teal.shade700),
              onPressed: () async {
                if (tradeCtrl.text.trim().isEmpty || companyCtrl.text.trim().isEmpty) return;
                await DatabaseHelper.instance.insertMedicine({
                  'trade_name': tradeCtrl.text.trim(),
                  'generic_name': baseMed['generic_name'].toString(),
                  'company': companyCtrl.text.trim(),
                  'agent': agentCtrl.text.trim().isEmpty ? 'غير محدد' : agentCtrl.text.trim(),
                  'indication': baseMed['indication'].toString(),
                  'dosage': baseMed['dosage'].toString(),
                  'side_effects': baseMed['side_effects'].toString(),
                  'storage': baseMed['storage'].toString(),
                });
                await _initScreen();
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تمت إضافة الشركة البديلة لنفس المادة الفعالة بنجاح')),
                  );
                }
              },
              child: const Text('حفظ البديل', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _speakInstructions(Map med) async {
    await _flutterTts.setLanguage('ar-SA');
    String text =
        'اسم الدواء ${med['trade_name']}. المادة الفعالة ${med['generic_name']}. الاستخدام: ${med['indication']}';
    await _flutterTts.speak(text);
  }

  Future<void> _saveToMyMeds(Map med) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> saved = prefs.getStringList('my_meds') ?? [];
    saved.add(jsonEncode({
      'name': med['trade_name'],
      'dosage': med['dosage'],
      'time': '08:00 صباحاً و 08:00 مساءً',
    }));
    await prefs.setStringList('my_meds', saved);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تمت إضافة الدواء إلى جدول تنبيهاتك بنجاح')),
      );
      widget.onAddedToMeds();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.result == null) {
      return const Center(
        child: Text(
          'قم بمسح علبة دواء أو اختياره من القائمة لعرض التفاصيل والبدائل.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Colors.grey),
        ),
      );
    }

    final res = widget.result!;
    final med = res.medicine;

    Color bannerColor = Colors.blueGrey;
    IconData bannerIcon = Icons.info_outline;
    if (res.expiryStatus == 'valid') {
      bannerColor = Colors.green.shade700;
      bannerIcon = Icons.check_circle;
    } else if (res.expiryStatus == 'expiring_soon') {
      bannerColor = Colors.orange.shade800;
      bannerIcon = Icons.warning_amber_rounded;
    } else if (res.expiryStatus == 'expired') {
      bannerColor = Colors.red.shade800;
      bannerIcon = Icons.dangerous;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: bannerColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(bannerIcon, color: Colors.white, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    res.expiryMessage,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (med == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Text('لم يتم التعرف على الدواء في القاعدة.',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    Text('النص المقروء:\n${res.rawText}'),
                  ],
                ),
              ),
            )
          else ...[
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            med['trade_name'].toString(),
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.teal.shade900),
                          ),
                        ),
                        IconButton(
                          onPressed: () => _speakInstructions(med),
                          icon: const Icon(Icons.volume_up, color: Colors.teal, size: 28),
                        ),
                      ],
                    ),
                    Text('المادة الفعالة: ${med['generic_name']}',
                        style: TextStyle(color: Colors.teal.shade700, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text('الشركة المصنعة: ${med['company']}', style: const TextStyle(fontSize: 13)),
                    Text('الوكيل: ${med['agent']}', style: const TextStyle(fontSize: 13, color: Colors.grey)),
                    const Divider(height: 20),
                    _infoRow('الاستخدام:', med['indication'].toString()),
                    _infoRow('الجرعة المعتادة:', med['dosage'].toString()),
                    _infoRow('طريقة الحفظ:', med['storage'].toString()),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () => _saveToMyMeds(med),
              icon: const Icon(Icons.alarm_add, color: Colors.white),
              label: const Text('أضف إلى جدول أدويتي', style: TextStyle(color: Colors.white, fontSize: 15)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade700,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'بدائل نفس المادة الفعالة (${_alternatives.length}):',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                TextButton.icon(
                  onPressed: () => _addBrandForSameGeneric(med),
                  icon: const Icon(Icons.add_business, size: 18),
                  label: const Text('إضافة شركة بديلة'),
                ),
              ],
            ),
            if (_alternatives.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('لا توجد شركات بديلة مسجلة حالياً لهذه المادة الفعالة. يمكنك إضافتها من الزر أعلاه.',
                      style: TextStyle(color: Colors.grey, fontSize: 13)),
                ),
              )
            else
              ..._alternatives.map((alt) => Card(
                    color: Colors.teal.shade50,
                    child: ListTile(
                      leading: const Icon(Icons.swap_horiz, color: Colors.teal),
                      title: Text(alt['trade_name'].toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      subtitle: Text('الشركة: ${alt['company']}\nالوكيل: ${alt['agent']}',
                          style: const TextStyle(fontSize: 12)),
                      isThreeLine: true,
                      trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                      onTap: () => widget.onSelectAlternative(alt),
                    ),
                  )),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }
}

class MyMedsScreen extends StatefulWidget {
  const MyMedsScreen({super.key});

  @override
  State<MyMedsScreen> createState() => _MyMedsScreenState();
}

class _MyMedsScreenState extends State<MyMedsScreen> {
  List _myMeds = [];

  @override
  void initState() {
    super.initState();
    _loadSavedMeds();
  }

  Future<void> _loadSavedMeds() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('my_meds') ?? [];
    setState(() {
      _myMeds = saved.map((item) => jsonDecode(item)).toList();
    });
  }

  Future<void> _removeMed(int index) async {
    final prefs = await SharedPreferences.getInstance();
    _myMeds.removeAt(index);
    await prefs.setStringList('my_meds', _myMeds.map((e) => jsonEncode(e)).toList());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_myMeds.isEmpty) {
      return const Center(
        child: Text(
          'جدول أدويتك فارغ حالياً.\nامسح أي دواء وأضفه للتذكير بمواعيد الجرعات.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: Colors.grey),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _myMeds.length,
      itemBuilder: (context, index) {
        final item = _myMeds[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Colors.teal.shade100,
              child: Icon(Icons.alarm, color: Colors.teal.shade800),
            ),
            title: Text(item['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('الموعد: ${item['time']}\n${item['dosage']}'),
            isThreeLine: true,
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: () => _removeMed(index),
            ),
          ),
        );
      },
    );
  }
}

const List<List<String>> _initialSudanMedicines = [
  ['CLARITT-XL 500mg Tablet', 'CLARITHROMYCIN', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'مضاد حيوي لعلاج التهابات الجهاز التنفسي والجلد وجرثومة المعدة.', 'قرص واحد 500 مجم مرة يومياً مع الطعام.'],
  ['DERMA-T 1% w/v Topical Solution', 'CLINDAMYCIN PHOSPHATE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'محلول موضعي لعلاج حب الشباب والالتهابات الجلدية البكتيرية.', 'توضع طبقة رقيقة على المنطقة المصابة مرتين يومياً.'],
  ['GASTROPAN 40mg Tablet', 'Pantoprazole Sodium Sesquihydrate', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'علاج قرحة المعدة والارتجاع المريئي وحموضة المعدة.', 'قرص واحد 40 مجم يومياً قبل الإفطار بنصف ساعة.'],
  ['IVARIN 20mg Tablet', 'ROSUVASTATIN CALCIUM', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'خفض الكوليسترول والدهون الثلاثية والوقاية من أمراض القلب.', 'قرص واحد 20 مجم مرة يومياً مساءً.'],
  ['METFOR 500mg Tablet', 'Metformin Hydrochloride', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'تنظيم مستوى السكر في الدم لمرضى السكري من النوع الثاني.', 'قرص 500 مجم مرتين إلى ثلاث مرات يومياً مع الوجبات.'],
  ['METFOR 850mg Tablet', 'Metformin Hydrochloride', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'تنظيم مستوى السكر في الدم لمرضى السكري من النوع الثاني.', 'قرص 850 مجم مرتين يومياً مع الوجبات.'],
  ['Prof 400mg Infusion', 'IBUPROFEN', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'محلول وريدي مسكن للألم وخافض للحرارة ومضاد للالتهاب.', 'يُعطى بالتنقيط الوريدي تحت إشراف طبي.'],
  ['PROF Cold & Flu Film Coated Tablet', 'IBUPROFEN, PSEUDOEPHEDRINE, CHLORPHENIRAMINE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'تخفيف أعراض البرد والإنفلونزا واحتقان الأنف والصداع.', 'قرص واحد كل 8 ساعات بعد الأكل.'],
  ['PROSTA 0.4mg Tablet', 'TAMSULOSIN HYDROCHLORIDE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'علاج تضخم البروستاتا الحميد وتحسين تدفق البول.', 'قرص واحد 0.4 مجم يومياً بعد نفس الوجبة بنصف ساعة.'],
  ['REZAL XR 50 mg Extended-Release Tablet', 'QUETIAPINE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'علاج اضطرابات المزاج والذهان والقلق الحاد.', 'حسب الجرعة المحددة من الطبيب المختص.'],
  ['TABOCINE 100mg Tablet', 'DOXYCYCLINE HYCLATE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'مضاد حيوي واسع الطيف لعلاج الالتهابات البكتيرية وحب الشباب.', 'قرص 100 مجم كل 12 ساعة مع كوب ماء كبير.'],
  ['TABUVAN 80 MG Film Coated Tablet', 'VALSARTAN', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'علاج ارتفاع ضغط الدم وقصور القلب.', 'قرص واحد 80 مجم مرة يومياً.'],
  ['VALES 1000 mg Film-Coated Tablet', 'LEVETIRACETAM', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'مضاد للصرع والاختلاجات العصبية.', 'حسب جدول الجرعات الموصوف من طبيب الأعصاب.'],
  ['COLAT 500mg Injection', 'Vancomycin Hydrochloride', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'مضاد حيوي قوي لعلاج العدوى البكتيرية الشديدة بالمستشفيات.', 'يُعطى وريدياً ببطء تحت إشراف طبي.'],
  ['Illusof 350mg/ml Injection', 'IOHEXOL', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'صبغة طبية للتصوير بالأشعة المقطعية والملونة.', 'تُستخدم في أقسام الأشعة التشخيصية فقط.'],
  ['LAVOXIN Infusion', 'LEVOFLOXACIN 500mg/2ml', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'مضاد حيوي لعلاج الالتهاب الرئوي والتهابات المسالك البولية.', 'يُعطى بالتنقيط الوريدي البطيء تحت إشراف طبي.'],
  ['TOPRAZOLE 40 mg Powder for injection', 'PANTOPRAZOLE', 'Tabuk Pharmaceutical Manufacturing Co.', 'Al Dammam Pharmaceutical Trading Co. Ltd.', 'علاج حالات القرحة النازفة والارتجاع الشديد بالمستشفيات.', 'حقن وريدي 40 مجم مرة يومياً تحت إشراف طبي.'],
  ['ALDOCUMAR 1mg Tablet', 'WARFARINE', 'Laboratorio Aldo-Union SL', 'Al Khalefa Investment Co. Ltd', 'مضاد لتخثر الدم والوقاية من الجلطات الدموية.', 'حسب تحليل السيولة (INR) وتوجيهات الطبيب بدقة.'],
  ['ALDOCUMAR 3mg Tablet', 'WARFARINE', 'Laboratorio Aldo-Union SL', 'Al Khalefa Investment Co. Ltd', 'مضاد لتخثر الدم والوقاية من الجلطات الدموية.', 'حسب تحليل السيولة (INR) وتوجيهات الطبيب بدقة.'],
  ['ALDOCUMAR 5mg Tablet', 'WARFARINE', 'Laboratorio Aldo-Union SL', 'Al Khalefa Investment Co. Ltd', 'مضاد لتخثر الدم والوقاية من الجلطات الدموية.', 'حسب تحليل السيولة (INR) وتوجيهات الطبيب بدقة.'],
  ['AZISCOT-500mg Tablet', 'Azithromycin', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي لعلاج التهابات الحلق والجهاز التنفسي والجيوب الأنفية.', 'قرص واحد 500 مجم مرة يومياً لمدة 3 أيام.'],
  ['CIFRATAB 500mg Tablet', 'Ciprofloxacin', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي لعلاج التهابات المسالك البولية والتيفوئيد.', 'قرص 500 مجم كل 12 ساعة.'],
  ['DEPOX 200mg Tablet', 'Sodium Valproate & Valproic Acid', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'علاج الصرع والوقاية من نوبات التشنج والصداع النصفي.', 'حسب الجرعة المقررة من الطبيب المختص.'],
  ['DEPOX 500mg Tablet', 'Sodium Valproate & Valproic Acid', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'علاج الصرع والوقاية من نوبات التشنج.', 'حسب الجرعة المقررة من الطبيب المختص.'],
  ['FERPOD 100mg Tablet', 'Cefpodoxime Proxetil', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي من الجيل الثالث لعلاج التهابات الجهاز التنفسي والبولي.', 'قرص 100 مجم كل 12 ساعة بعد الأكل.'],
  ['FERPOD 200mg Tablet', 'Cefpodoxime Proxetil', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي من الجيل الثالث لعلاج الالتهابات البكتيرية.', 'قرص 200 مجم كل 12 ساعة بعد الأكل.'],
  ['FERPOD 50mg/5ml Oral Suspension', 'Cefpodoxime Proxetil', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'شراب مضاد حيوي للأطفال لعلاج التهابات الأذن والحلق.', 'حسب وزن الطفل كل 12 ساعة بعد الأكل.'],
  ['FERPOD 100mg/5ml Oral Suspension', 'Cefpodoxime Proxetil', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'شراب مضاد حيوي للأطفال لعلاج الالتهابات البكتيرية.', 'حسب وزن الطفل كل 12 ساعة بعد الأكل.'],
  ['Lbuscot 100mg/5ml Oral Suspension', 'Ibuprofen', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'شراب خافض للحرارة ومسكن للآلام للأطفال.', 'حسب وزن الطفل كل 6 إلى 8 ساعات بعد الأكل.'],
  ['LIPISAFE-20mg Tablet', 'Atorvastatin Calcium', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'خفض الكوليسترول الضار والوقاية من تصلب الشرايين.', 'قرص واحد 20 مجم يومياً مساءً.'],
  ['NOVAMENTIN 457mg/5ml Suspension', 'Amoxicillin + Clavulanic Acid', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي واسع المجال للأطفال.', 'حسب وزن الطفل كل 12 ساعة مع بداية الأكل.'],
  ['NOVAMENTIN 228.5mg/5ml Suspension', 'Amoxicillin + Clavulanic Acid', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'مضاد حيوي واسع المجال للأطفال والرضع.', 'حسب وزن الطفل كل 12 ساعة مع بداية الأكل.'],
  ['OLABENZ-10mg Tablet', 'Olanzapine', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'علاج الاضطرابات النفسية والذهانية وثنائي القطب.', 'قرص واحد يومياً حسب توجيهات الطبيب النفسي.'],
  ['OLABENZ-5mg Tablet', 'Olanzapine', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'علاج الاضطرابات النفسية وثنائي القطب.', 'قرص واحد يومياً حسب توجيهات الطبيب النفسي.'],
  ['PANTOCON 40mg Tablet', 'Pantoprazole Sodium', 'Scott-Edil Advance Research Lab', 'Atlal Medical Co. Ltd', 'علاج حموضة المعدة والقرحة والارتجاع المريئي.', 'قرص واحد 40 مجم قبل الإفطار بنصف ساعة.'],
  ['POLYMOL 120mg/5

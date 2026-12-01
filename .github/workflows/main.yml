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
    _database = await _initDB('mediscan_sudan.db');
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
        indication TEXT NOT NULL,
        dosage TEXT NOT NULL,
        side_effects TEXT NOT NULL,
        storage TEXT NOT NULL
      )
    ''');

    final initialMeds = [
      {
        'trade_name': 'Panadol Advance 500mg',
        'generic_name': 'Paracetamol 500mg',
        'indication': 'مسكن للآلام وخافض للحرارة (الصداع، آلام الأسنان، الحمى).',
        'dosage': 'قرص إلى قرصين كل 6 ساعات عند الحاجة (بحد أقصى 8 أقراص يومياً).',
        'side_effects': 'آمن غالباً، الجرعات الزائدة تسبب تلف الكبد.',
        'storage': 'يحفظ في مكان جاف في درجة حرارة أقل من 25 مئوية.'
      },
      {
        'trade_name': 'Amoclan 625mg',
        'generic_name': 'Amoxicillin + Clavulanic Acid',
        'indication': 'مضاد حيوي واسع المجال لعلاج التهابات الجهاز التنفسي، الأذن، والمسالك البولية.',
        'dosage': 'قرص واحد كل 12 ساعة لمدة 7 أيام (يجب إكمال الكورس كاملاً).',
        'side_effects': 'قد يسبب إسهال خفيف أو غثيان، يفضل أخذه مع بداية الأكل.',
        'storage': 'يحفظ في مكان بارد وجاف بعيداً عن الرطوبة.'
      },
      {
        'trade_name': 'Coartem 20/120',
        'generic_name': 'Artemether + Lumefantrine',
        'indication': 'علاج الملاريا غير المصحوبة بمضاعفات.',
        'dosage': 'حسب الوزن (للبالغين: 4 أقراص فوراً، ثم 4 بعد 8 ساعات، ثم 4 مرتين يومياً ليومين).',
        'side_effects': 'صداع، دوخة، فقدان شهية. يفضل تناوله مع طعام أو حليب لزيادة الامتصاص.',
        'storage': 'يحفظ في درجة حرارة الغرفة أقل من 30 مئوية.'
      },
      {
        'trade_name': 'Flagyl 500mg',
        'generic_name': 'Metronidazole 500mg',
        'indication': 'مضاد للطفيليات والبكتيريا اللاهوائية (التهابات المعدة، الأميبا، والتهابات اللثة).',
        'dosage': 'قرص واحد كل 8 ساعات بعد الأكل لمدة 5 إلى 7 أيام.',
        'side_effects': 'طعم معدني في الفم، غثيان، تغير لون البول للداكن.',
        'storage': 'يحفظ بعيداً عن الضوء والرطوبة.'
      },
      {
        'trade_name': 'Brufen 400mg',
        'generic_name': 'Ibuprofen 400mg',
        'indication': 'مسكن للألم ومضاد للالتهابات وخافض للحرارة (آلام المفاصل والعضلات).',
        'dosage': 'قرص واحد كل 8 ساعات بعد الأكل.',
        'side_effects': 'قد يسبب حموضة أو تهيج في المعدة؛ يُمنع لمرضى قرحة المعدة.',
        'storage': 'يحفظ في مكان جاف أقل من 25 مئوية.'
      },
      {
        'trade_name': 'Augmentin 1g',
        'generic_name': 'Amoxicillin 875mg + Clavulanic Acid 125mg',
        'indication': 'مضاد حيوي قوي لعلاج الالتهابات البكتيرية الحادة.',
        'dosage': 'قرص واحد كل 12 ساعة مع الطعام.',
        'side_effects': 'اضطرابات هضمية خفيفة أو طفح جلدي في حال وجود حساسية للبنسلين.',
        'storage': 'يحفظ في درجة حرارة أقل من 25 مئوية.'
      },
    ];

    for (var med in initialMeds) {
      await db.insert('medicines', med);
    }
  }

  Future<List> getAllMedicines() async {
    final db = await instance.database;
    return await db.query('medicines', orderBy: 'id DESC');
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
        double scoreFirst = cleanLine.contains(firstWord) ? 0.85 : cleanLine.similarityTo(firstWord);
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
  static Future<ScanResult> analyzeImage(File imageFile) async {
    final inputImage = InputImage.fromFile(imageFile);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    try {
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      String fullText = recognizedText.text;

      final matchedMed = await DatabaseHelper.instance.findBestMatch(fullText);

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

  static DateTime? _extractExpiryDate(String text) {
    List<DateTime> foundDates = [];

    final regexMonthYear = RegExp(r'\b(0?[1-9]|1[0-2])[\/\-\.](20\d{2}|\d{2})\b');
    for (final match in regexMonthYear.allMatches(text)) {
      int month = int.parse(match.group(1)!);
      int year = int.parse(match.group(2)!);
      if (year < 100) year += 2000;
      if (year >= 2020 && year <= 2035) {
        foundDates.add(DateTime(year, month + 1, 0));
      }
    }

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
      ),
      const MyMedsScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'MediScan | مساعد صيدلي ذكي',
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
            label: '1. مسح الدواء',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.medical_information_rounded),
            label: '2. التفاصيل',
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

  Future<void> _pickAndScan(ImageSource source) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: source, imageQuality: 85);
    if (pickedFile == null) return;

    setState(() => _isLoading = true);
    try {
      final result = await OcrService.analyzeImage(File(pickedFile.path));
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
    final indicationCtrl = TextEditingController(text: isEdit ? existingMed['indication'].toString() : '');
    final dosageCtrl = TextEditingController(text: isEdit ? existingMed['dosage'].toString() : '');
    final sideEffectsCtrl = TextEditingController(text: isEdit ? existingMed['side_effects'].toString() : '');
    final storageCtrl = TextEditingController(text: isEdit ? existingMed['storage'].toString() : 'يحفظ في مكان جاف في درجة حرارة أقل من 25 مئوية.');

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
                  decoration: const InputDecoration(labelText: 'الاسم التجاري (مثل: Panadol 500mg) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: genericCtrl,
                  decoration: const InputDecoration(labelText: 'المادة الفعالة (مثل: Paracetamol) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: indicationCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الاستخدام الطبي *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: dosageCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الجرعة المعتادة *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: sideEffectsCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الأعراض الجانبية والتحذيرات'),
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
                    const SnackBar(content: Text('يرجى إدخال الاسم التجاري والمادة الفعالة على الأقل')),
                  );
                  return;
                }

                final medData = {
                  'trade_name': tradeCtrl.text.trim(),
                  'generic_name': genericCtrl.text.trim(),
                  'indication': indicationCtrl.text.trim().isEmpty ? 'غير محدد' : indicationCtrl.text.trim(),
                  'dosage': dosageCtrl.text.trim().isEmpty ? 'حسب إرشادات الطبيب' : dosageCtrl.text.trim(),
                  'side_effects': sideEffectsCtrl.text.trim().isEmpty ? 'لا توجد ملاحظات إضافية' : sideEffectsCtrl.text.trim(),
                  'storage': storageCtrl.text.trim().isEmpty ? 'يحفظ في مكان جاف' : storageCtrl.text.trim(),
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
          content: Text('هل أنت متأكد من حذف "${med['trade_name']}" من قاعدة البيانات؟'),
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
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم حذف الدواء من قاعدة البيانات')),
                  );
                }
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
      final q = _searchQuery.toLowerCase();
      return name.contains(q) || generic.contains(q);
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
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.teal.shade300, width: 2),
              ),
              child: Column(
                children: [
                  Icon(Icons.qr_code_scanner_rounded,
                      size: 52, color: Colors.teal.shade700),
                  const SizedBox(height: 8),
                  const Text(
                    'وجّه الكاميرا نحو اسم الدواء أو تاريخ الانتهاء',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  if (_isLoading)
                    const CircularProgressIndicator()
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _pickAndScan(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, color: Colors.white),
                          label: const Text('فتح الكاميرا',
                              style: TextStyle(color: Colors.white, fontSize: 15)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal.shade700,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 10),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _pickAndScan(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library),
                          label: const Text('من الاستوديو'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: InputDecoration(
                hintText: 'بحث في قاعدة البيانات (${_allMeds.length} دواء)...',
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
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(med['generic_name'].toString()),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit, color: Colors.blueGrey, size: 20),
                            tooltip: 'تعديل',
                            onPressed: () => _showMedicineFormDialog(existingMed: med),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                            tooltip: 'حذف',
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
                            expiryMessage:
                                'تم الاختيار يدوياً — يرجى التأكد من تاريخ الانتهاء على العلبة.',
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
  const ResultScreen(
      {super.key, required this.result, required this.onAddedToMeds});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final FlutterTts _flutterTts = FlutterTts();

  @override
  void initState() {
    super.initState();
    if (widget.result?.expiryStatus == 'expired') {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
  }

  Future<void> _speakInstructions(Map med) async {
    await _flutterTts.setLanguage('ar-SA');
    String text =
        'اسم الدواء ${med['trade_name']}. الاستخدام: ${med['indication']}. الجرعة: ${med['dosage']}';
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
          'قم بمسح علبة دواء أولاً لعرض التفاصيل هنا.',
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
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: bannerColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(bannerIcon, color: Colors.white, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    res.expiryMessage,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (med == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Text(
                      'لم يتم التعرف على الدواء في قاعدة البيانات المحلية.',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Text('النص المقروء من العلبة:\n${res.rawText}'),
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
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal.shade900,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => _speakInstructions(med),
                          icon: const Icon(Icons.volume_up,
                              color: Colors.teal, size: 30),
                          tooltip: 'استمع للتعليمات',
                        ),
                      ],
                    ),
                    Text('المادة الفعالة: ${med['generic_name']}',
                        style: const TextStyle(color: Colors.grey)),
                    const Divider(height: 24),
                    _infoRow('الاستخدام:', med['indication'].toString()),
                    _infoRow('الجرعة المعتادة:', med['dosage'].toString()),
                    _infoRow('الأعراض الجانبية:', med['side_effects'].toString()),
                    _infoRow('طريقة الحفظ:', med['storage'].toString()),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _saveToMyMeds(med),
              icon: const Icon(Icons.alarm_add, color: Colors.white),
              label: const Text('أضف إلى جدول أدويتي',
                  style: TextStyle(color: Colors.white, fontSize: 16)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade700,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 14, height: 1.4)),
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
    await prefs.setStringList(
        'my_meds', _myMeds.map((e) => jsonEncode(e)).toList());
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
            title: Text(item['name'].toString(),
                style: const TextStyle(fontWeight: FontWeight.bold)),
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

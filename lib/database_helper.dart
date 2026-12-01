import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:string_similarity/string_similarity.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('mediscan_sudan.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(Database db, int version) async {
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

    // إدخال عينة من أشهر الأدوية في السودان (يمكنك زيادتها لـ 100 دواء بسهولة)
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

  Future<List>> getAllMedicines() async {
    final db = await instance.database;
    return await db.query('medicines');
  }

  // البحث الذكي باستخدام Fuzzy Matching لتجاوز أخطاء قراءة الكاميرا
  Future?> findBestMatch(String scannedText) async {
    final allMeds = await getAllMedicines();
    if (scannedText.trim().isEmpty) return null;

    final lines = scannedText.split('\n');
    Map<String, dynamic>? bestMed;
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

    // قبول المطابقة إذا كانت نسبة التشابه 55% فأكثر
    return highestScore >= 0.55 ? bestMed : null;
  }
}

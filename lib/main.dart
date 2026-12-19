import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const StepPetApp());

class StepPetApp extends StatelessWidget {
  const StepPetApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Step Pet',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFFF8A3D),
          useMaterial3: true,
        ),
        home: const GameScreen(),
      );
}

// ================= ข้อมูลเกม =================

enum Rarity { common, rare, legend }

const rarityName = {
  Rarity.common: 'ธรรมดา',
  Rarity.rare: 'หายาก',
  Rarity.legend: 'ตำนาน',
};

const rarityColor = {
  Rarity.common: Color(0xFF78909C),
  Rarity.rare: Color(0xFF42A5F5),
  Rarity.legend: Color(0xFFFFB300),
};

class Species {
  final String id;
  final String name;
  final List<String> stages;
  final Rarity rarity;
  const Species(this.id, this.name, this.stages, this.rarity);
}

const allSpecies = [
  Species('chick', 'ไก่น้อย', ['🐣', '🐥', '🐓'], Rarity.common),
  Species('cat', 'เหมียว', ['🐱', '🐈', '🐅'], Rarity.common),
  Species('dog', 'โฮ่ง', ['🐶', '🐕', '🐺'], Rarity.common),
  Species('bunny', 'กระต่าย', ['🐰', '🐇', '🦘'], Rarity.common),
  Species('dino', 'ไดโน', ['🦎', '🦖', '🦕'], Rarity.rare),
  Species('unicorn', 'ยูนิคอร์น', ['🐴', '🐎', '🦄'], Rarity.rare),
  Species('panda', 'แพนด้า', ['🐻', '🐨', '🐼'], Rarity.rare),
  Species('dragon', 'มังกร', ['🐍', '🐲', '🐉'], Rarity.legend),
  Species('peacock', 'วิหคทอง', ['🐤', '🦅', '🦚'], Rarity.legend),
];

class ShopItem {
  final String id, emoji, name, desc;
  final int price;
  final bool isHat;
  const ShopItem(this.id, this.emoji, this.name, this.desc, this.price,
      {this.isHat = false});
}

const shopItems = [
  ShopItem('apple', '🍎', 'แอปเปิ้ล', 'อิ่ม +25', 30),
  ShopItem('cake', '🍰', 'เค้กสตรอว์เบอร์รี', 'อิ่ม +15 สุข +20', 80),
  ShopItem('ball', '⚽', 'ลูกบอล', 'เล่นด้วยกัน สุข +25', 50),
  ShopItem('egg', '🥚', 'ไข่ใบใหม่', 'ลุ้นสัตว์หายากและตำนาน!', 800),
  ShopItem('cap', '🧢', 'หมวกแก๊ป', 'ดูสปอร์ตขึ้นทันที', 300, isHat: true),
  ShopItem('bow', '🎀', 'โบว์ชมพู', 'น่ารักขึ้น 200%', 300, isHat: true),
  ShopItem('grad', '🎓', 'หมวกบัณฑิต', 'ฉลาดขึ้นทันตา', 600, isHat: true),
  ShopItem('top', '🎩', 'หมวกสุภาพบุรุษ', 'ดูมีระดับ', 800, isHat: true),
  ShopItem('crown', '👑', 'มงกุฎ', 'ราชาแห่งการเดิน', 1500, isHat: true),
];

class Pet {
  String? speciesId; // null = ยังเป็นไข่
  String name;
  int eggStart; // ก้าวรวม ณ ตอนได้ไข่
  int xp;
  double hunger; // 0-100 (100 = อิ่มมาก)
  double happy; // 0-100
  String hat;

  Pet({
    this.speciesId,
    this.name = 'ไข่ปริศนา',
    required this.eggStart,
    this.xp = 0,
    this.hunger = 80.0,
    this.happy = 60.0,
    this.hat = '',
  });

  bool get isEgg => speciesId == null;
  Species get species => allSpecies.firstWhere((s) => s.id == speciesId,
      orElse: () => allSpecies.first);
  int get level => 1 + xp ~/ 100;
  int get stage => level >= 10 ? 2 : (level >= 5 ? 1 : 0);
  String get emoji => isEgg ? '🥚' : species.stages[stage];

  Map<String, dynamic> toJson() => {
        's': speciesId,
        'n': name,
        'e': eggStart,
        'x': xp,
        'h': hunger,
        'p': happy,
        'hat': hat,
      };

  factory Pet.fromJson(Map<String, dynamic> j) => Pet(
        speciesId: j['s'] as String?,
        name: j['n']?.toString() ?? 'ไข่ปริศนา',
        eggStart: (j['e'] as num?)?.toInt() ?? 0,
        xp: (j['x'] as num?)?.toInt() ?? 0,
        hunger: (j['h'] as num?)?.toDouble() ?? 80.0,
        happy: (j['p'] as num?)?.toDouble() ?? 60.0,
        hat: j['hat']?.toString() ?? '',
      );
}

class Quest {
  final String id, icon, title;
  final int now, target, reward;
  const Quest(this.id, this.icon, this.title, this.now, this.target, this.reward);
}

class _Fx {
  final int id;
  final String emoji;
  final double dx;
  _Fx(this.id, this.emoji, this.dx);
}

// ================= หน้าจอหลัก =================

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const eggNeed = 1500;

  final _health = Health();
  final _rng = Random();
  SharedPreferences? _prefs;
  bool _loaded = false;
  bool _authorized = false;
  int _tab = 0;
  String _status = 'กำลังเชื่อมต่อ...';

  // ก้าวเดิน
  DateTime _startDate = DateTime.now();
  int _totalSteps = 0;
  List<int> _week = List.filled(7, 0);
  int _testSteps = 0;
  int _testToday = 0;
  int _goal = 6000;

  // เศรษฐกิจและสัตว์เลี้ยง
  int _bonusCoins = 0;
  int _spentCoins = 0;
  Map<String, int> _inv = {'apple': 3, 'cake': 0, 'ball': 1};
  Set<String> _hats = {};
  List<Pet> _pets = [];
  int _active = 0;
  Set<String> _discovered = {};

  // รายวัน
  String _day = '';
  int _feedToday = 0, _playToday = 0, _petToday = 0;
  Set<String> _claimed = {};
  int _lastUpdate = 0;

  // แอนิเมชัน
  late final AnimationController _idle;
  late final AnimationController _jump;
  final List<_Fx> _fx = [];
  int _fxId = 0;
  String? _bubble;
  Timer? _bubbleTimer;
  Timer? _ticker;

  // ---------- getters ----------
  Pet get _pet => _pets[min(_active, _pets.length - 1)];
  int get _steps => _totalSteps + _testSteps;
  int get _today => _week.last + _testToday;
  int get _coins => max(0, _steps ~/ 10 + _bonusCoins - _spentCoins);
  int get _hour => DateTime.now().hour;
  bool get _isDark => _hour >= 19 || _hour < 6;
  bool get _sleeping => _hour >= 22 || _hour < 6;
  Color get _fg => _isDark ? Colors.white : const Color(0xFF3B2A1A);
  int _eggProgress(Pet p) => (_steps - p.eggStart).clamp(0, eggNeed).toInt();

  int get _streak {
    final days = List<int>.from(_week);
    days[6] += _testToday;
    int n = 0;
    int i = days[6] >= _goal ? 6 : 5;
    while (i >= 0 && days[i] >= _goal) {
      n++;
      i--;
    }
    return n;
  }

  List<Quest> get _quests => [
        Quest('walk3k', '👟', 'เดิน 3,000 ก้าว', _today, 3000, 100),
        Quest('walkGoal', '🏃', 'เดินครบเป้าหมายวันนี้', _today, _goal, 200),
        Quest('feed3', '🍎', 'ให้อาหาร 3 ครั้ง', _feedToday, 3, 60),
        Quest('play2', '⚽', 'เล่นด้วยกัน 2 ครั้ง', _playToday, 2, 60),
        Quest('pet10', '💖', 'ลูบหัว 10 ครั้ง', _petToday, 10, 40),
      ];

  int get _claimable => _quests
      .where((q) => q.now >= q.target && !_claimed.contains(q.id))
      .length;

  List<(String, String, bool)> get _badges => [
        ('👣', 'ก้าวแรก 1,000', _steps >= 1000),
        ('🚶', 'นักเดิน 10,000', _steps >= 10000),
        ('🏅', 'มาราธอน 42,195', _steps >= 42195),
        ('🦸', 'ซูเปอร์ฮีโร่ 100,000', _steps >= 100000),
        ('🔥', 'ครบเป้า 3 วันติด', _streak >= 3),
        ('📖', 'สะสมครบ 3 ชนิด', _discovered.length >= 3),
        ('✨', 'ได้สัตว์ตำนาน', allSpecies.any((s) =>
            s.rarity == Rarity.legend && _discovered.contains(s.id))),
        ('🏆', 'เลี้ยงถึง Lv.10', _pets.any((p) => !p.isEgg && p.level >= 10)),
      ];

  String get _moodLine {
    final p = _pet;
    if (p.isEgg) {
      return _eggProgress(p) >= eggNeed
          ? 'แกร๊ก... ไข่พร้อมฟักแล้ว! 🐣'
          : 'เดินให้ครบ ${_fmt(eggNeed)} ก้าวเพื่อฟักไข่นะ 🥚';
    }
    if (_sleeping) return 'Zzz... ฝันดีนะ 🌙';
    if (p.hunger < 25) return 'หิวมากเลย 😢 ไปเดินหาเหรียญซื้อข้าวให้หน่อย';
    if (p.happy < 25) return 'เหงาจัง... มาเล่นด้วยกันหน่อย 🥺';
    if (_today >= _goal) return 'วันนี้เดินครบเป้าแล้ว เก่งมาก! 🎉';
    if (p.happy > 80 && p.hunger > 60) return 'วันนี้มีความสุขสุดๆ 💕';
    return 'ออกไปเดินเล่นด้วยกันไหม? 👟';
  }

  // ---------- lifecycle ----------
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _idle = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat(reverse: true);
    _jump = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 450));
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {
        _checkNewDay();
        _applyDecay();
      });
      _save();
    });
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle.dispose();
    _jump.dispose();
    _ticker?.cancel();
    _bubbleTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loaded) {
      setState(() {
        _checkNewDay();
        _applyDecay();
      });
      _syncSteps();
    }
  }

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    _load();
    _checkNewDay();
    _applyDecay();
    setState(() => _loaded = true);
    try {
      await _health.configure();
      _authorized = await _health.requestAuthorization(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );
    } catch (_) {
      _authorized = false;
    }
    if (!_authorized) {
      if (mounted) {
        setState(() => _status =
            'ยังไม่ได้อนุญาตให้อ่านก้าวเดิน (ลองโหมดทดสอบในตั้งค่าได้)');
      }
      return;
    }
    await _syncSteps();
  }

  Future<void> _syncSteps() async {
    if (!_authorized) return;
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final total = await _health.getTotalStepsInInterval(_startDate, now) ?? 0;
      final week = <int>[];
      for (int i = 6; i >= 0; i--) {
        final s = today.subtract(Duration(days: i));
        final e = i == 0 ? now : s.add(const Duration(days: 1));
        week.add(await _health.getTotalStepsInInterval(s, e) ?? 0);
      }
      if (!mounted) return;
      setState(() {
        _totalSteps = total;
        _week = week;
        _status = 'ซิงก์ล่าสุด ${now.hour.toString().padLeft(2, '0')}:'
            '${now.minute.toString().padLeft(2, '0')}';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'ดึงข้อมูลก้าวไม่สำเร็จ ลองดึงจอลงเพื่อรีเฟรช');
    }
  }

  // ---------- บันทึก / โหลด ----------
  void _load() {
    final p = _prefs!;
    final now = DateTime.now();
    final old = p.getString('startDate');
    _startDate = old != null
        ? DateTime.parse(old)
        : DateTime(now.year, now.month, now.day);
    final raw = p.getString('save_v2');
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        int i(String k, int d) => (j[k] as num?)?.toInt() ?? d;
        List<String> l(String k) =>
            ((j[k] as List?) ?? const []).map((e) => e.toString()).toList();
        _testSteps = i('test', 0);
        _testToday = i('testToday', 0);
        _bonusCoins = i('bonus', 0);
        _spentCoins = i('spent', 0);
        _active = i('active', 0);
        _goal = i('goal', 6000);
        _feedToday = i('feed', 0);
        _playToday = i('play', 0);
        _petToday = i('pet', 0);
        _lastUpdate = i('last', 0);
        _day = j['day']?.toString() ?? '';
        _inv = Map<String, dynamic>.from(j['inv'] as Map)
            .map((k, v) => MapEntry(k, (v as num).toInt()));
        _hats = l('hats').toSet();
        _discovered = l('disc').toSet();
        _claimed = l('claimed').toSet();
        _pets = ((j['pets'] as List?) ?? const [])
            .map((e) => Pet.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {}
    }
    if (_pets.isEmpty) _pets = [Pet(eggStart: 0)];
    if (_lastUpdate == 0) _lastUpdate = now.millisecondsSinceEpoch;
    p.setString('startDate', _startDate.toIso8601String());
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setString(
      'save_v2',
      jsonEncode({
        'test': _testSteps,
        'testToday': _testToday,
        'bonus': _bonusCoins,
        'spent': _spentCoins,
        'active': _active,
        'goal': _goal,
        'feed': _feedToday,
        'play': _playToday,
        'pet': _petToday,
        'last': _lastUpdate,
        'day': _day,
        'inv': _inv,
        'hats': _hats.toList(),
        'disc': _discovered.toList(),
        'claimed': _claimed.toList(),
        'pets': _pets.map((e) => e.toJson()).toList(),
      }),
    );
  }

  String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  void _checkNewDay() {
    final k = _dayKey(DateTime.now());
    if (k != _day) {
      _day = k;
      _feedToday = 0;
      _playToday = 0;
      _petToday = 0;
      _testToday = 0;
      _claimed = {};
    }
  }

  double _c(double v) => v < 0 ? 0 : (v > 100 ? 100 : v);

  void _applyDecay() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final hours = (now - _lastUpdate) / 3600000;
    _lastUpdate = now;
    if (hours <= 0) return;
    final p = _pet;
    if (p.isEgg) return;
    p.hunger = _c(p.hunger - hours * 4);
    p.happy = _c(p.happy - hours * 3);
  }

  // ---------- การกระทำ ----------
  void _say(String s) {
    _bubbleTimer?.cancel();
    setState(() => _bubble = s);
    _bubbleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _bubble = null);
    });
  }

  void _spawn(String e, {int count = 3}) {
    for (int i = 0; i < count; i++) {
      final fx = _Fx(_fxId++, e, _rng.nextDouble() * 160 - 80);
      setState(() => _fx.add(fx));
      Future.delayed(Duration(milliseconds: 1200 + i * 80), () {
        if (mounted) setState(() => _fx.removeWhere((x) => x.id == fx.id));
      });
    }
  }

  void _toast(String s) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(s),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
  }

  void _tapPet() {
    final p = _pet;
    HapticFeedback.lightImpact();
    _jump.forward(from: 0);
    if (p.isEgg) {
      _say(_eggProgress(p) >= eggNeed
          ? 'แกร๊ก! กดปุ่มฟักไข่เลย!'
          : 'ไข่ขยับนิดนึง... 🥚');
      return;
    }
    if (_sleeping) {
      _say('Zzz... อย่าเพิ่งปลุกนะ 😴');
      _spawn('💤', count: 1);
      return;
    }
    const lines = [
      'ชอบจังเลย 💕',
      'อีกๆ! 😆',
      'ฮิฮิ จั๊กจี้ 🤭',
      'วันนี้ไปเดินที่ไหนกันดี? 👟',
      'รักเจ้าของที่สุด 🥰',
    ];
    setState(() {
      p.happy = _c(p.happy + 1);
      _petToday++;
    });
    _spawn('💖');
    _say(lines[_rng.nextInt(lines.length)]);
    _save();
  }

  void _use(String item) {
    final p = _pet;
    if (p.isEgg) return;
    if ((_inv[item] ?? 0) <= 0) {
      _toast('ของหมดแล้ว ไปซื้อที่ร้านค้าก่อนนะ 🛒');
      return;
    }
    final oldLevel = p.level;
    final oldStage = p.stage;
    setState(() {
      _inv[item] = _inv[item]! - 1;
      if (item == 'apple') {
        p.hunger = _c(p.hunger + 25);
        p.xp += 10;
        _feedToday++;
      } else if (item == 'cake') {
        p.hunger = _c(p.hunger + 15);
        p.happy = _c(p.happy + 20);
        p.xp += 20;
        _feedToday++;
      } else if (item == 'ball') {
        p.happy = _c(p.happy + 25);
        p.xp += 15;
        _playToday++;
      }
    });
    HapticFeedback.mediumImpact();
    _jump.forward(from: 0);
    _spawn(item == 'ball' ? '⚽' : '😋');
    _say(item == 'ball' ? 'สนุกมากเลย! ⚽' : 'อร่อยจัง! 😋');
    if (p.level > oldLevel) {
      if (p.stage > oldStage) {
        _celebrate('วิวัฒนาการ!', '${p.name} โตขึ้นแล้ว!', p.emoji);
      } else {
        _spawn('⭐', count: 5);
        _toast('เลเวลอัป! ${p.name} Lv.${p.level} 🎉');
      }
    }
    _save();
  }

  void _hatch() {
    final p = _pet;
    final r = _rng.nextDouble();
    final rarity =
        r < 0.05 ? Rarity.legend : (r < 0.30 ? Rarity.rare : Rarity.common);
    final pool = allSpecies.where((s) => s.rarity == rarity).toList();
    final sp = pool[_rng.nextInt(pool.length)];
    final isNew = !_discovered.contains(sp.id);
    setState(() {
      p.speciesId = sp.id;
      p.name = sp.name;
      p.hunger = 80;
      p.happy = 70;
      _discovered.add(sp.id);
    });
    _save();
    _celebrate(
      'ไข่ฟักแล้ว!',
      'ได้ ${sp.name} ระดับ${rarityName[sp.rarity]!}'
          '${isNew ? '\n✨ สายพันธุ์ใหม่! บันทึกลงสมุดสะสมแล้ว' : ''}',
      sp.stages[0],
    );
  }

  void _celebrate(String title, String text, String emoji) {
    HapticFeedback.heavyImpact();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.2, end: 1.0),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Text(emoji, style: const TextStyle(fontSize: 100)),
            ),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('เย้!'),
          ),
        ],
      ),
    );
  }

  void _claim(Quest q) {
    setState(() {
      _bonusCoins += q.reward;
      _claimed.add(q.id);
    });
    HapticFeedback.mediumImpact();
    _toast('ได้รับ 🪙 ${q.reward} เหรียญ!');
    _save();
  }

  void _buy(ShopItem it) {
    if (_coins < it.price) return;
    if (it.id == 'egg' && _pets.any((p) => p.isEgg)) {
      _toast('ยังมีไข่ที่ยังไม่ฟักอยู่ ไปเดินฟักก่อนนะ 🥚');
      return;
    }
    setState(() {
      _spentCoins += it.price;
      if (it.isHat) {
        _hats.add(it.emoji);
      } else if (it.id == 'egg') {
        _pets.add(Pet(eggStart: _steps));
        _active = _pets.length - 1;
        _tab = 0;
      } else {
        _inv[it.id] = (_inv[it.id] ?? 0) + 1;
      }
    });
    HapticFeedback.selectionClick();
    _toast('ซื้อ ${it.name} แล้ว!');
    _save();
  }

  void _wear(ShopItem it) {
    setState(() => _pet.hat = _pet.hat == it.emoji ? '' : it.emoji);
    _save();
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _pet.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ตั้งชื่อใหม่'),
        content: TextField(controller: c, autofocus: true, maxLength: 16),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ยกเลิก')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('บันทึก')),
        ],
      ),
    );
    if (!mounted) return;
    if (name != null && name.isNotEmpty) {
      setState(() => _pet.name = name);
      _save();
    }
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เริ่มเกมใหม่?'),
        content: const Text('สัตว์เลี้ยง เหรียญ และของทั้งหมดจะหายไป'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('เริ่มใหม่')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _testSteps = 0;
      _testToday = 0;
      _bonusCoins = 0;
      _spentCoins = _totalSteps ~/ 10;
      _inv = {'apple': 3, 'cake': 0, 'ball': 1};
      _hats = {};
      _discovered = {};
      _claimed = {};
      _pets = [Pet(eggStart: _totalSteps)];
      _active = 0;
      _tab = 0;
    });
    _save();
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ตั้งค่า',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('เปลี่ยนชื่อสัตว์เลี้ยง'),
                onTap: () {
                  Navigator.pop(ctx);
                  _rename();
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text('🎯 เป้าหมายก้าวต่อวัน'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [3000, 6000, 8000, 10000]
                      .map((g) => ChoiceChip(
                            label: Text(_fmt(g)),
                            selected: _goal == g,
                            onSelected: (_) {
                              setState(() => _goal = g);
                              setSheet(() {});
                              _save();
                            },
                          ))
                      .toList(),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.sync),
                title: const Text('ซิงก์ก้าวเดินใหม่'),
                onTap: () {
                  Navigator.pop(ctx);
                  _syncSteps();
                },
              ),
              ListTile(
                leading: const Icon(Icons.science),
                title: const Text('โหมดทดสอบ: +1,000 ก้าว'),
                subtitle: const Text('ไว้ลองเล่นโดยไม่ต้องเดินจริง'),
                onTap: () {
                  setState(() {
                    _testSteps += 1000;
                    _testToday += 1000;
                  });
                  _save();
                  _toast('+1,000 ก้าว (ทดสอบ)');
                },
              ),
              ListTile(
                leading: const Icon(Icons.restart_alt, color: Colors.red),
                title: const Text('เริ่มเกมใหม่',
                    style: TextStyle(color: Colors.red)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmReset();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================= UI =================

  String _fmt(int n) => n
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');

  List<Color> _sky() {
    final h = _hour;
    if (h >= 6 && h < 16) {
      return const [Color(0xFF8EC5FC), Color(0xFFFFF1D6)];
    }
    if (h >= 16 && h < 19) {
      return const [Color(0xFFFF9A8B), Color(0xFFFFD3A5)];
    }
    return const [Color(0xFF141E30), Color(0xFF35577D)];
  }

  Widget _card({required Widget child, EdgeInsets? padding}) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(238),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: child,
      );

  Widget _title(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Text(s,
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: _fg)),
      );

  Widget _bar(String icon, String label, double v, Color c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            SizedBox(width: 48, child: Text(label)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: v.clamp(0.0, 1.0).toDouble(),
                  minHeight: 12,
                  color: c,
                  backgroundColor: c.withAlpha(45),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 34,
              child: Text('${(v * 100).round()}', textAlign: TextAlign.right),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pages = [_homeTab(), _questTab(), _shopTab(), _collectionTab()];
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _sky(),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [_header(), Expanded(child: pages[_tab])],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.pets), label: 'บ้าน'),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _claimable > 0,
              label: Text('$_claimable'),
              child: const Icon(Icons.flag),
            ),
            label: 'ภารกิจ',
          ),
          const NavigationDestination(
              icon: Icon(Icons.storefront), label: 'ร้านค้า'),
          const NavigationDestination(
              icon: Icon(Icons.collections_bookmark), label: 'สะสม'),
        ],
      ),
    );
  }

  Widget _header() {
    final p = _pet;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: _fg)),
                Text(
                  p.isEgg
                      ? 'กำลังฟัก ${_fmt(_eggProgress(p))}/${_fmt(eggNeed)} ก้าว'
                      : 'Lv.${p.level} • ${rarityName[p.species.rarity]!}',
                  style: TextStyle(color: _fg.withAlpha(200)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(238),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('🪙 ${_fmt(_coins)}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          IconButton(
            onPressed: _openSettings,
            icon: Icon(Icons.settings, color: _fg),
          ),
        ],
      ),
    );
  }

  // ---------- แท็บบ้าน ----------
  Widget _homeTab() {
    final p = _pet;
    final prog = _eggProgress(p);
    return RefreshIndicator(
      onRefresh: _syncSteps,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _speech(),
          SizedBox(
            height: 300,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  bottom: 34,
                  child: Container(
                    width: 130,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(35),
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                GestureDetector(onTap: _tapPet, child: _petView(p, prog)),
                if (_sleeping && !p.isEgg)
                  const Positioned(
                    top: 24,
                    right: 60,
                    child: Text('💤', style: TextStyle(fontSize: 36)),
                  ),
                ..._fx.map(_fxView),
              ],
            ),
          ),
          if (p.isEgg) _eggCard(prog) else ...[_statsCard(p), _actionsRow()],
          _stepsCard(),
          Center(
            child: Text(_status,
                style: TextStyle(fontSize: 12, color: _fg.withAlpha(180))),
          ),
        ],
      ),
    );
  }

  Widget _speech() {
    final text = _bubble ?? _moodLine;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: Container(
        key: ValueKey(text),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(238),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15)),
      ),
    );
  }

  Widget _petView(Pet p, int prog) {
    final size = p.isEgg ? 120.0 : const [100.0, 130.0, 155.0][p.stage];
    final shake = p.isEgg ? 0.04 + 0.16 * prog / eggNeed : 0.0;
    final sad = !p.isEgg && (p.hunger < 25 || p.happy < 25);
    return AnimatedBuilder(
      animation: Listenable.merge([_idle, _jump]),
      builder: (context, child) {
        final t = _idle.value;
        final jump = -40 * sin(pi * _jump.value);
        final angle = p.isEgg
            ? shake * sin(t * pi * 2)
            : (sad || _sleeping ? 0.0 : 0.04 * sin(t * pi * 2));
        final sy = 1 + (_sleeping || sad ? 0.02 : 0.05) * t;
        return Transform.translate(
          offset: Offset(0, jump),
          child: Transform.rotate(
            angle: angle,
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(2 - sy, sy, 1),
              child: child,
            ),
          ),
        );
      },
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsets.only(top: p.hat.isEmpty ? 0 : size * 0.28),
            child: Text(p.emoji, style: TextStyle(fontSize: size)),
          ),
          if (p.hat.isNotEmpty && !p.isEgg)
            Text(p.hat, style: TextStyle(fontSize: size * 0.42)),
        ],
      ),
    );
  }

  Widget _fxView(_Fx f) => IgnorePointer(
        key: ValueKey(f.id),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1200),
          builder: (context, t, child) => Transform.translate(
            offset: Offset(f.dx, -60 - 150 * t),
            child: Opacity(
                opacity: (1 - t).clamp(0.0, 1.0).toDouble(), child: child),
          ),
          child: Text(f.emoji, style: const TextStyle(fontSize: 30)),
        ),
      );

  Widget _eggCard(int prog) {
    final ready = prog >= eggNeed;
    return _card(
      child: Column(
        children: [
          Text(
            ready
                ? 'ไข่พร้อมฟักแล้ว! 🎉'
                : 'เดินอีก ${_fmt(eggNeed - prog)} ก้าว ไข่จะฟัก',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
                value: prog / eggNeed, minHeight: 14),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: ready ? _hatch : null,
              icon: const Text('🐣', style: TextStyle(fontSize: 20)),
              label: const Text('ฟักไข่!'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsCard(Pet p) => _card(
        child: Column(
          children: [
            _bar('🍗', 'อิ่ม', p.hunger / 100, Colors.orange),
            _bar('💖', 'สุข', p.happy / 100, Colors.pink),
            _bar('⭐', 'Lv.${p.level}', (p.xp % 100) / 100, Colors.amber),
          ],
        ),
      );

  Widget _actionsRow() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          children: [
            _actionBtn('🍎', 'แอปเปิ้ล', 'apple'),
            _actionBtn('🍰', 'เค้ก', 'cake'),
            _actionBtn('⚽', 'เล่นบอล', 'ball'),
          ],
        ),
      );

  Widget _actionBtn(String emoji, String label, String item) {
    final n = _inv[item] ?? 0;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: Colors.white.withAlpha(238),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _use(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Badge(
                    label: Text('$n'),
                    child: Text(emoji, style: const TextStyle(fontSize: 32)),
                  ),
                  const SizedBox(height: 4),
                  Text(label),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepsCard() {
    final today = _today;
    final ratio = (today / _goal).clamp(0.0, 1.0).toDouble();
    return _card(
      child: Row(
        children: [
          SizedBox(
            width: 112,
            height: 112,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 112,
                  height: 112,
                  child: CircularProgressIndicator(
                    value: ratio,
                    strokeWidth: 11,
                    color: ratio >= 1 ? Colors.green : Colors.orange,
                    backgroundColor: Colors.orange.withAlpha(40),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('👣'),
                    Text(_fmt(today),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('/ ${_fmt(_goal)}',
                        style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ก้าววันนี้',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('🔥 ครบเป้าติดกัน $_streak วัน'),
                Text('🗺️ ~${(today * 0.75 / 1000).toStringAsFixed(1)} กม.'),
                Text('⚡ ~${(today * 0.04).round()} kcal'),
                Text('🌍 รวม ${_fmt(_steps)} ก้าว'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- แท็บภารกิจ ----------
  Widget _questTab() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _title('🎯 ภารกิจประจำวัน'),
          ..._quests.map(_questTile),
          _title('📊 ก้าวเดิน 7 วันล่าสุด'),
          _card(child: _weekChart()),
          _title('🏅 เหรียญตรา'),
          _card(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _badges
                  .map((b) => Chip(
                        avatar: Text(b.$3 ? b.$1 : '🔒'),
                        label: Text(b.$2),
                        backgroundColor:
                            b.$3 ? Colors.amber.shade100 : Colors.grey.shade200,
                      ))
                  .toList(),
            ),
          ),
        ],
      );

  Widget _questTile(Quest q) {
    final done = q.now >= q.target;
    final claimed = _claimed.contains(q.id);
    return _card(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Text(q.icon, style: const TextStyle(fontSize: 30)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(q.title,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (q.now / q.target).clamp(0.0, 1.0).toDouble(),
                    minHeight: 8,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmt(min(q.now, q.target))}/${_fmt(q.target)} • รางวัล 🪙${q.reward}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          claimed
              ? const Icon(Icons.check_circle, color: Colors.green, size: 34)
              : FilledButton(
                  onPressed: done ? () => _claim(q) : null,
                  child: const Text('รับ'),
                ),
        ],
      ),
    );
  }

  Widget _weekChart() {
    final now = DateTime.now();
    final days = List<int>.from(_week);
    days[6] += _testToday;
    final top = max(_goal, days.reduce(max)).toDouble();
    const names = ['จ', 'อ', 'พ', 'พฤ', 'ศ', 'ส', 'อา'];
    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(7, (i) {
          final d = now.subtract(Duration(days: 6 - i));
          final v = days[i];
          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : '$v',
                    style: const TextStyle(fontSize: 10)),
                const SizedBox(height: 4),
                Container(
                  height: max(4.0, 110 * v / top),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: v >= _goal ? Colors.green : Colors.orange,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  names[d.weekday - 1],
                  style: TextStyle(
                      fontWeight:
                          i == 6 ? FontWeight.bold : FontWeight.normal),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  // ---------- แท็บร้านค้า ----------
  Widget _shopTab() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _card(
            child: Row(
              children: [
                const Text('🪙', style: TextStyle(fontSize: 36)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('เหรียญของฉัน'),
                      Text(_fmt(_coins),
                          style: const TextStyle(
                              fontSize: 26, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                const Text('เดิน 10 ก้าว\n= 1 เหรียญ',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          _title('🍽️ อาหารและของเล่น'),
          ...shopItems.where((i) => !i.isHat).map(_shopTile),
          _title('🎩 หมวกแฟชั่น'),
          ...shopItems.where((i) => i.isHat).map(_shopTile),
        ],
      );

  Widget _shopTile(ShopItem it) {
    final owned = it.isHat && _hats.contains(it.emoji);
    final wearing = it.isHat && _pet.hat == it.emoji;
    final Widget action = owned
        ? OutlinedButton(
            onPressed: _pet.isEgg ? null : () => _wear(it),
            child: Text(wearing ? 'ถอด' : 'สวม'),
          )
        : FilledButton(
            onPressed: _coins >= it.price ? () => _buy(it) : null,
            child: Text('🪙 ${it.price}'),
          );
    final sub = (it.isHat || it.id == 'egg')
        ? it.desc
        : '${it.desc} • มี ${_inv[it.id] ?? 0}';
    return _card(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.orange.withAlpha(30),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(it.emoji, style: const TextStyle(fontSize: 30)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.name,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(sub, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          action,
        ],
      ),
    );
  }

  // ---------- แท็บสะสม ----------
  Widget _collectionTab() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _title('🐾 สัตว์เลี้ยงของฉัน (${_pets.length})'),
          ..._pets.asMap().entries.map((e) {
            final p = e.value;
            final selected = e.key == min(_active, _pets.length - 1);
            return _card(
              padding: const EdgeInsets.all(6),
              child: ListTile(
                leading: Text(p.emoji, style: const TextStyle(fontSize: 34)),
                title: Text(p.name,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(p.isEgg
                    ? 'ฟักไปแล้ว ${_fmt(_eggProgress(p))}/${_fmt(eggNeed)} ก้าว'
                    : 'Lv.${p.level} • ${rarityName[p.species.rarity]!}'),
                trailing: selected
                    ? const Chip(label: Text('กำลังเลี้ยง'))
                    : TextButton(
                        onPressed: () {
                          setState(() {
                            _active = e.key;
                            _tab = 0;
                          });
                          _save();
                        },
                        child: const Text('เลือก'),
                      ),
              ),
            );
          }),
          _title('📖 สมุดสะสม ${_discovered.length}/${allSpecies.length}'),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.85,
            children: allSpecies.map((s) {
              final has = _discovered.contains(s.id);
              return Container(
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(238),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: rarityColor[s.rarity]!, width: 2),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(has ? s.stages[2] : '❓',
                        style: const TextStyle(fontSize: 40)),
                    const SizedBox(height: 4),
                    Text(has ? s.name : '???',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(rarityName[s.rarity]!,
                        style: TextStyle(
                            fontSize: 12, color: rarityColor[s.rarity])),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
}

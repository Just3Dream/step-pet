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
        title: 'Hatchmile Step',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFFF7043),
          useMaterial3: true,
        ),
        home: const GameScreen(),
      );
}

// ================= ข้อมูลตัวละคร Hatchmile =================

enum ElementType { ember, tide, grove, terra, steam }
enum EvoPath { care, run, train }

const elementName = {
  ElementType.ember: 'Ember (ไฟ)',
  ElementType.tide: 'Tide (น้ำ)',
  ElementType.grove: 'Grove (พืช)',
  ElementType.terra: 'Terra (ดิน)',
  ElementType.steam: 'Steam (ไฟ+น้ำ)',
};

const elementColor = {
  ElementType.ember: Color(0xFFFF5722),
  ElementType.tide: Color(0xFF03A9F4),
  ElementType.grove: Color(0xFF4CAF50),
  ElementType.terra: Color(0xFF795548),
  ElementType.steam: Color(0xFFE91E63),
};

class PetSpecies {
  final String id;
  final String name;
  final ElementType element;
  final String eggEmoji;
  // [Evo1, Evo2(Lv.7), Evo3-Care(Lv.16), Evo3-Run(Lv.16), Evo3-Train(Lv.16), Evo4-Max(Lv.36+)]
  final List<String> sprites;
  const PetSpecies(this.id, this.name, this.element, this.eggEmoji, this.sprites);
}

const allSpecies = [
  PetSpecies('flicker', 'Flicker', ElementType.ember, '🔥', ['🔥', '🦊', '💖', '⚡', '🏋️', '🦊👑']),
  PetSpecies('drizzen', 'Drizzen', ElementType.tide, '💧', ['💧', '🐳', '💖', '⚡', '🏋️', '🐳👑']),
  PetSpecies('mosskin', 'Mosskin', ElementType.grove, '🌱', ['🌱', '🐰', '💖', '⚡', '🏋️', '🐰👑']),
  PetSpecies('cobblet', 'Cobblet', ElementType.terra, '🪨', ['🪨', '🐹', '💖', '⚡', '🏋️', '🐹👑']),
  PetSpecies('fumelet', 'Fumelet', ElementType.steam, '✨', ['✨', '🦄', '💖', '⚡', '🏋️', '🦄👑']),
];

class PetInstance {
  String speciesId;
  String name;
  int level;
  int xp;
  EvoPath path;
  double hunger;
  double happy;
  String hat;

  PetInstance({
    required this.speciesId,
    required this.name,
    this.level = 1,
    this.xp = 0,
    this.path = EvoPath.care,
    this.hunger = 80.0,
    this.happy = 80.0,
    this.hat = '',
  });

  PetSpecies get species => allSpecies.firstWhere((p) => p.id == speciesId, orElse: () => allSpecies.first);

  int get evoStage {
    if (level >= 36) return 5; // ร่างสูง / เมก้า
    if (level >= 16) return 3; // แยกตามสาย (Care=2, Run=3, Train=4)
    if (level >= 7) return 1;  // Evo 2
    return 0;                    // ไข่ / เริ่มต้น
  }

  String get emoji {
    int idx = evoStage;
    if (idx == 3) {
      if (path == EvoPath.run) idx = 3;
      else if (path == EvoPath.train) idx = 4;
      else idx = 2; // care
    }
    return species.sprites[min(idx, species.sprites.length - 1)];
  }

  Map<String, dynamic> toJson() => {
        'id': speciesId,
        'n': name,
        'lv': level,
        'xp': xp,
        'path': path.index,
        'h': hunger,
        'p': happy,
        'hat': hat,
      };

  factory PetInstance.fromJson(Map<String, dynamic> j) => PetInstance(
        speciesId: j['id']?.toString() ?? 'flicker',
        name: j['n']?.toString() ?? 'Flicker',
        level: (j['lv'] as num?)?.toInt() ?? 1,
        xp: (j['xp'] as num?)?.toInt() ?? 0,
        path: EvoPath.values[(j['path'] as num?)?.toInt() ?? 0],
        hunger: (j['h'] as num?)?.toDouble() ?? 80.0,
        happy: (j['p'] as num?)?.toDouble() ?? 80.0,
        hat: j['hat']?.toString() ?? '',
      );
}

// ================= หน้าจอหลัก =================

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  final _health = Health();
  SharedPreferences? _prefs;
  bool _loaded = false;
  bool _authorized = false;
  int _tab = 0;
  String _status = 'กำลังเชื่อมต่อนาฬิกา...';

  DateTime _startDate = DateTime.now();
  int _totalSteps = 0;
  int _testSteps = 0;
  int _lastProcessedSteps = 0;

  List<PetInstance> _pets = [];
  int _activePet = 0;
  int _coins = 300;

  late final AnimationController _idle;

  PetInstance get _pet => _pets.isNotEmpty ? _pets[_activePet] : PetInstance(speciesId: 'flicker', name: 'Flicker');
  int get _steps => _totalSteps + _testSteps;

  @override
  void initState() {
    super.initState();
    _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);
    _init();
  }

  @override
  void dispose() {
    _idle.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    _loadData();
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

    if (_authorized) {
      await _syncSteps();
    }
  }

  void _loadData() {
    final p = _prefs!;
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, now.day);
    
    _coins = p.getInt('coins') ?? 300;
    _testSteps = p.getInt('test_steps') ?? 0;
    _lastProcessedSteps = p.getInt('last_processed') ?? 0;

    final rawPets = p.getString('pets_v3');
    if (rawPets != null) {
      try {
        final list = jsonDecode(rawPets) as List;
        _pets = list.map((e) => PetInstance.fromJson(Map<String, dynamic>.from(e))).toList();
      } catch (_) {}
    }

    if (_pets.isEmpty) {
      _pets = [PetInstance(speciesId: 'flicker', name: 'Flicker')];
    }
  }

  Future<void> _saveData() async {
    final p = _prefs;
    if (p == null) return;
    await p.setInt('coins', _coins);
    await p.setInt('test_steps', _testSteps);
    await p.setInt('last_processed', _lastProcessedSteps);
    await p.setString('pets_v3', jsonEncode(_pets.map((e) => e.toJson()).toList()));
  }

  Future<void> _syncSteps() async {
    try {
      final now = DateTime.now();
      final steps = await _health.getTotalStepsInInterval(_startDate, now) ?? 0;
      setState(() {
        _totalSteps = steps;
        _checkStepProgress();
        _status = 'ซิงก์ก้าวสำเร็จ (${now.hour}:${now.minute.toString().padLeft(2, '0')})';
      });
    } catch (e) {
      setState(() => _status = 'ดึงก้าวไม่สำเร็จ (ใช้ปุ่มจำลองก้าวได้)');
    }
  }

  void _checkStepProgress() {
    final currentSteps = _steps;
    final diff = currentSteps - _lastProcessedSteps;
    if (diff >= 100) {
      final gainedLv = diff ~/ 100;
      _lastProcessedSteps += gainedLv * 100;
      setState(() {
        _pet.level += gainedLv;
        _coins += gainedLv * 10;
      });
      _saveData();
    }
  }

  void _showEggPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E2C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('เลือกไข่ธาตุ Hatchmile', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.3,
              children: allSpecies.map((pet) {
                return InkWell(
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _pets.add(PetInstance(speciesId: pet.id, name: pet.name));
                      _activePet = _pets.length - 1;
                    });
                    _saveData();
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: elementColor[pet.element]?.withAlpha(50),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: elementColor[pet.element]!, width: 2),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(pet.eggEmoji, style: const TextStyle(fontSize: 36)),
                        const SizedBox(height: 6),
                        Text(pet.name, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                        Text(elementName[pet.element]!.split(' ')[0], style: const TextStyle(fontSize: 11, color: Colors.white60)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final pages = [_homeTab(), _evoTab(), _shopTab()];

    return Scaffold(
      backgroundColor: const Color(0xFF121218),
      body: SafeArea(
        child: Column(
          children: [
            _topBar(),
            Expanded(child: pages[_tab]),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        backgroundColor: const Color(0xFF1E1E2C),
        indicatorColor: Colors.deepOrange,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home, color: Colors.white70), selectedIcon: Icon(Icons.home), label: 'หน้าแรก'),
          NavigationDestination(icon: Icon(Icons.account_tree, color: Colors.white70), selectedIcon: Icon(Icons.account_tree), label: 'สายวิวัฒนาการ'),
          NavigationDestination(icon: Icon(Icons.store, color: Colors.white70), selectedIcon: Icon(Icons.store), label: 'ร้านค้า'),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(_pet.emoji, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_pet.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                  Text('Lv.${_pet.level} • ${_pet.species.name}', style: const TextStyle(fontSize: 12, color: Colors.white60)),
                ],
              ),
            ],
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.amber.withAlpha(30), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.amber)),
                child: Text('🪙 $_coins', style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle, color: Colors.deepOrange),
                onPressed: () {
                  setState(() => _testSteps += 100);
                  _checkStepProgress();
                  _saveData();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('จำลองเดิน +100 ก้าว (+Lv & Coins!)')));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _homeTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          height: 280,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [elementColor[_pet.species.element]!.withAlpha(40), const Color(0xFF1E1E2C)]),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: elementColor[_pet.species.element]!, width: 2),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _idle,
                builder: (_, child) => Transform.translate(
                  offset: Offset(0, 6 * sin(_idle.value * pi * 2)),
                  child: child,
                ),
                child: Text(_pet.emoji, style: const TextStyle(fontSize: 100)),
              ),
              const SizedBox(height: 16),
              Text('${_pet.species.name} (Lv.${_pet.level})', style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: LinearProgressIndicator(
                  value: (_pet.level % 10) / 10,
                  color: elementColor[_pet.species.element],
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF1E1E2C), borderRadius: BorderRadius.circular(16)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _statItem('👣 ก้าววันนี้', '$_steps'),
              _statItem('⚡ แคลอรี่', '${(_steps * 0.04).round()} kcal'),
              _statItem('🗺️ ระยะ', '${(_steps * 0.75 / 1000).toStringAsFixed(1)} กม.'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white30)),
          onPressed: _showEggPicker,
          icon: const Icon(Icons.egg),
          label: const Text('เลือกไข่ธาตุอื่น (Ember, Tide, Grove, Terra, Steam)'),
        ),
        const SizedBox(height: 10),
        Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ],
    );
  }

  Widget _evoTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('เลือกสายวิวัฒนาการ', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
        const SizedBox(height: 8),
        const Text('กำหนดเส้นทางการเติบโตของสัตว์เลี้ยงเมื่อถึง Lv.16', style: TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 20),
        _pathCard(EvoPath.care, 'สายเลี้ยงดู (Care)', 'เติบโตจากการป้อนข้าวและดูแลเอาใจใส่', '💖'),
        _pathCard(EvoPath.run, 'สายวิ่ง (Run)', 'เติบโตจากการเดินเยอะและสะสมก้าว', '⚡'),
        _pathCard(EvoPath.train, 'สายฝึก (Train)', 'เติบโตจากการออกกำลังกายและกิจกรรม', '🏋️'),
      ],
    );
  }

  Widget _pathCard(EvoPath path, String title, String desc, String icon) {
    final selected = _pet.path == path;
    return GestureDetector(
      onTap: () {
        setState(() => _pet.path = path);
        _saveData();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: selected ? Colors.deepOrange.withAlpha(40) : const Color(0xFF1E1E2C),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? Colors.deepOrange : Colors.white24, width: 2),
        ),
        child: Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 32)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(desc, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check_circle, color: Colors.deepOrange),
          ],
        ),
      ),
    );
  }

  Widget _shopTab() => const Center(child: Text('ร้านค้าและไอเทมแต่งตัว', style: TextStyle(color: Colors.white)));

  Widget _statItem(String label, String val) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 4),
        Text(val, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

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

// ================= ข้อมูลธาตุและสัตว์ (ตามต้นฉบับ Hatchmile) =================

enum ElementType { ember, tide, grove, terra, steam }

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

class PetData {
  final String id;
  final String name;
  final ElementType element;
  final String eggEmoji;
  final List<String> stages; // Evo 1 ถึง Evo 5
  const PetData(this.id, this.name, this.element, this.eggEmoji, this.stages);
}

const allPets = [
  PetData('flicker', 'Flicker', ElementType.ember, '🔥', ['🔥', '🦊', '🦊👑', '🦊🔥', '👑🦊']),
  PetData('drizzen', 'Drizzen', ElementType.tide, '💧', ['💧', '🐳', '🐳👑', '🐳💧', '👑🐳']),
  PetData('mosskin', 'Mosskin', ElementType.grove, '🌱', ['🌱', '🐰', '🐰👑', '🐰🌱', '👑🐰']),
  PetData('cobblet', 'Cobblet', ElementType.terra, '🪨', ['🪨', '🐹', '🐹👑', '🐹🪨', '👑🐹']),
  PetData('fumelet', 'Fumelet', ElementType.steam, '✨', ['✨', '🦄', '🦄👑', '🦄✨', '👑🦄']),
];

class PetInstance {
  String petId;
  String name;
  int level;
  int xp;
  int stepCount; // ก้าวที่สะสมตั้งแต่เริ่มฟัก
  double hunger;
  double happy;
  String hat;

  PetInstance({
    required this.petId,
    required this.name,
    this.level = 1,
    this.xp = 0,
    this.stepCount = 0,
    this.hunger = 80.0,
    this.happy = 80.0,
    this.hat = '',
  });

  PetData get data => allPets.firstWhere((p) => p.id == petId, orElse: () => allPets.first);
  
  // คำนวณร่าง Evo ตามเลเวล (Evo 1: Lv.1, Evo 2: Lv.7, Evo 3: Lv.16, Evo 4: Lv.36, Evo 5: Lv.50)
  int get evoStage {
    if (level >= 50) return 4;
    if (level >= 36) return 3;
    if (level >= 16) return 2;
    if (level >= 7) return 1;
    return 0;
  }

  String get emoji => data.stages[evoStage];

  Map<String, dynamic> toJson() => {
        'id': petId,
        'n': name,
        'lv': level,
        'xp': xp,
        'steps': stepCount,
        'h': hunger,
        'p': happy,
        'hat': hat,
      };

  factory PetInstance.fromJson(Map<String, dynamic> j) => PetInstance(
        petId: j['id']?.toString() ?? 'flicker',
        name: j['n']?.toString() ?? 'Flicker',
        level: (j['lv'] as num?)?.toInt() ?? 1,
        xp: (j['xp'] as num?)?.toInt() ?? 0,
        stepCount: (j['steps'] as num?)?.toInt() ?? 0,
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
  int _tab = 0; // 0: หน้าแรก, 1: สัตว์, 2: ร้านค้า, 3: ห้องแต่งตัว
  String _status = 'กำลังเชื่อมต่อนาฬิกา...';

  DateTime _startDate = DateTime.now();
  int _totalSteps = 0;
  int _testSteps = 0;
  int _testToday = 0;

  List<PetInstance> _pets = [];
  int _activePet = 0;
  int _coins = 150;

  late final AnimationController _idle;

  PetInstance get _pet => _pets.isNotEmpty ? _pets[_activePet] : PetInstance(petId: 'flicker', name: 'Flicker');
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
    } else {
      setState(() => _status = 'ใช้โหมดทดสอบก้าวได้ในเมนูตั้งค่า');
    }
  }

  void _loadData() {
    final p = _prefs!;
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, now.day);
    
    _coins = p.getInt('coins') ?? 150;
    _testSteps = p.getInt('test_steps') ?? 0;
    _testToday = p.getInt('test_today') ?? 0;

    final rawPets = p.getString('pets_v1');
    if (rawPets != null) {
      try {
        final list = jsonDecode(rawPets) as List;
        _pets = list.map((e) => PetInstance.fromJson(Map<String, dynamic>.from(e))).toList();
      } catch (_) {}
    }

    // ถ้ายังไม่มีสัตว์ ให้เริ่มด้วยการเลือกไข่ตัวแรก
    if (_pets.isEmpty) {
      _pets = [PetInstance(petId: 'flicker', name: 'Flicker')];
    }
  }

  Future<void> _saveData() async {
    final p = _prefs;
    if (p == null) return;
    await p.setInt('coins', _coins);
    await p.setInt('test_steps', _testSteps);
    await p.setInt('test_today', _testToday);
    await p.setString('pets_v1', jsonEncode(_pets.map((e) => e.toJson()).toList()));
  }

  Future<void> _syncSteps() async {
    try {
      final now = DateTime.now();
      final steps = await _health.getTotalStepsInInterval(_startDate, now) ?? 0;
      setState(() {
        _totalSteps = steps;
        _status = 'ซิงก์ก้าวจากนาฬิกาสำเร็จ (${now.hour}:${now.minute.toString().padLeft(2, '0')})';
      });
    } catch (e) {
      setState(() => _status = 'ดึงก้าวไม่สำเร็จ (ใช้โหมดทดสอบได้)');
    }
  }

  // หน้าเลือกไข่เริ่มต้น / รับตัวใหม่
  void _showEggPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E1E2C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('เลือกไข่ธาตุเริ่มต้น', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
            const SizedBox(height: 8),
            const Text('เลือกธาตุที่คุณชื่นชอบเพื่อเริ่มฟักและเลี้ยงดู', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 20),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.3,
              children: allPets.map((pet) {
                return InkWell(
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _pets.add(PetInstance(petId: pet.id, name: pet.name));
                      _active = _pets.length - 1;
                    });
                    _saveData();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('รับไข่ ${pet.name} มาแล้ว!')));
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
                        Text(elementName[pet.element]!.split(' ')[0], style: const TextStyle(fontSize: 12, color: Colors.white60)),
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

  int get _active => _activePet;
  set _active(int v) => _activePet = v;

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final pages = [_homeTab(), _petTab(), _shopTab(), _wardrobeTab()];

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
          NavigationDestination(icon: Icon(Icons.pets, color: Colors.white70), selectedIcon: Icon(Icons.pets), label: 'สัตว์'),
          NavigationDestination(icon: Icon(Icons.store, color: Colors.white70), selectedIcon: Icon(Icons.store), label: 'ร้านค้า'),
          NavigationDestination(icon: Icon(Icons.checkroom, color: Colors.white70), selectedIcon: Icon(Icons.checkroom), label: 'ห้องแต่งตัว'),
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
                  Text('Lv.${_pet.level} • ${elementName[_pet.data.element]!.split(' ')[0]}', style: const TextStyle(fontSize: 12, color: Colors.white60)),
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
                icon: const Icon(Icons.settings, color: Colors.white70),
                onPressed: () {
                  setState(() => _testSteps += 500);
                  _saveData();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('จำลองเดิน +500 ก้าว')));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  // แท็บหน้าแรก (จำลองสไตล์ Hatchmile)
  Widget _homeTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // กล่องตัวละครหลัก
        Container(
          height: 280,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [elementColor[_pet.data.element]!.withAlpha(40), const Color(0xFF1E1E2C)]),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: elementColor[_pet.data.element]!, width: 2),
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
              Text('Evo ${_pet.evoStage + 1} (${_pet.data.name})', style: const TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: LinearProgressIndicator(
                  value: (_pet.xp % 100) / 100,
                  color: elementColor[_pet.data.element],
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // สถิติก้าวเดิน
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF1E1E2C), borderRadius: BorderRadius.circular(16)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _statItem('👣 ก้าววันนี้', '${_steps} ก้าว'),
              _statItem('⚡ แคลอรี่', '${(_steps * 0.04).round()} kcal'),
              _statItem('🗺️ ระยะทาง', '${(_steps * 0.75 / 1000).toStringAsFixed(1)} กม.'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // ปุ่มเพิ่มไข่ใหม่
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white30)),
          onPressed: _showEggPicker,
          icon: const Icon(Icons.add),
          label: const Text('ฟักไข่ธาตุใหม่เพิ่ม'),
        ),
        const SizedBox(height: 10),
        Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ],
    );
  }

  Widget _statItem(String label, String val) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 4),
        Text(val, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _petTab() => Center(child: Text('หน้าสมุดสะสมสัตว์เลี้ยง', style: TextStyle(color: Colors.white)));
  Widget _shopTab() => Center(child: Text('ร้านค้าอาหารและไข่', style: TextStyle(color: Colors.white)));
  Widget _wardrobeTab() => Center(child: Text('ห้องแต่งตัวและหมวก', style: TextStyle(color: Colors.white)));
}

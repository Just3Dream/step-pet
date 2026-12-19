import 'dart:math';
import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const StepPetApp());

class StepPetApp extends StatelessWidget {
  const StepPetApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.orange, useMaterial3: true),
        home: const PetScreen(),
      );
}

enum Stage { egg, baby, teen, adult }

class PetScreen extends StatefulWidget {
  const PetScreen({super.key});
  @override
  State<PetScreen> createState() => _PetScreenState();
}

class _PetScreenState extends State<PetScreen> with WidgetsBindingObserver {
  static const stepsToHatch = 2000;
  static const stepsPerFood = 100;

  final _health = Health();
  late SharedPreferences _prefs;
  DateTime? _startDate;
  int _steps = 0;
  int _foodUsed = 0;
  int _happiness = 50;
  String _status = 'กำลังเชื่อมต่อ...';

  int get _foodAvailable =>
      max(0, (max(0, _steps - stepsToHatch) ~/ stepsPerFood) - _foodUsed);

  Stage get _stage {
    if (_steps < stepsToHatch) return Stage.egg;
    if (_foodUsed < 20) return Stage.baby;
    if (_foodUsed < 60) return Stage.teen;
    return Stage.adult;
  }

  String get _sprite => const {
        Stage.egg: '🥚', Stage.baby: '🐣', Stage.teen: '🐥', Stage.adult: '🐓',
      }[_stage]!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // ดึงก้าวใหม่ทุกครั้งที่ผู้เล่นกลับเข้าแอป
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncSteps();
  }

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final saved = _prefs.getString('startDate');
    // นับตั้งแต่ต้นวันที่เริ่มเล่น ก้าวที่เดินมาแล้ววันนั้นจึงนับด้วย
    _startDate = saved != null
        ? DateTime.parse(saved)
        : DateTime(now.year, now.month, now.day);
    await _prefs.setString('startDate', _startDate!.toIso8601String());
    _foodUsed = _prefs.getInt('foodUsed') ?? 0;
    _happiness = _prefs.getInt('happiness') ?? 50;

    await _health.configure();
    final ok = await _health.requestAuthorization(
      [HealthDataType.STEPS],
      permissions: [HealthDataAccess.READ],
    );
    if (!ok) {
      setState(() => _status = 'ยังไม่ได้รับอนุญาตให้อ่านก้าวเดิน');
      return;
    }
    await _syncSteps();
  }

  Future<void> _syncSteps() async {
    if (_startDate == null) return;
    try {
      final s = await _health.getTotalStepsInInterval(_startDate!, DateTime.now());
      setState(() {
        _steps = s ?? 0;
        _status = 'ซิงก์ล่าสุด ${TimeOfDay.now().format(context)}';
      });
    } catch (e) {
      setState(() => _status = 'ดึงข้อมูลไม่สำเร็จ: $e');
    }
  }

  Future<void> _feed() async {
    if (_stage == Stage.egg || _foodAvailable <= 0) return;
    setState(() {
      _foodUsed++;
      _happiness = min(100, _happiness + 5);
    });
    await _prefs.setInt('foodUsed', _foodUsed);
    await _prefs.setInt('happiness', _happiness);
  }

  @override
  Widget build(BuildContext context) {
    final isEgg = _stage == Stage.egg;
    return Scaffold(
      appBar: AppBar(title: const Text('Step Pet')),
      body: RefreshIndicator(
        onRefresh: _syncSteps,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(child: Text(_sprite, style: const TextStyle(fontSize: 140))),
            const SizedBox(height: 16),
            Text('👣 ก้าวทั้งหมด: $_steps',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            if (isEgg) ...[
              Text('อีก ${stepsToHatch - _steps} ก้าวไข่จะฟัก!',
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _steps / stepsToHatch, minHeight: 12),
            ] else ...[
              Text('🍎 อาหาร: $_foodAvailable   ❤️ ความสุข: $_happiness',
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _happiness / 100, minHeight: 12),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _foodAvailable > 0 ? _feed : null,
                icon: const Icon(Icons.restaurant),
                label: const Text('ให้อาหาร'),
              ),
            ],
            const SizedBox(height: 24),
            Text(_status, textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

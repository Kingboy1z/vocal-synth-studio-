import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const VocalSynthStudioApp());
}

class VocalSynthStudioApp extends StatelessWidget {
  const VocalSynthStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vocal Synth Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF12131A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5FF),
          secondary: Color(0xFFFF4081),
        ),
      ),
      home: const StudioHomePage(),
    );
  }
}

class SynthNote {
  String lyric;
  int midi;
  int startStep; // 1 step = 0.25 sec
  int lengthSteps;
  double vibratoDepth;
  String style;

  SynthNote({
    required this.lyric,
    required this.midi,
    required this.startStep,
    this.lengthSteps = 2,
    this.vibratoDepth = 0.0,
    this.style = 'normal',
  });

  Map<String, dynamic> toJson() => {
        'lyric': lyric,
        'midi': midi.toDouble(),
        'duration_sec': lengthSteps * 0.25,
        'vibrato_speed': 5.4,
        'vibrato_depth': vibratoDepth,
        'style': style,
      };
}

class StudioHomePage extends StatefulWidget {
  const StudioHomePage({super.key});

  @override
  State<StudioHomePage> createState() => _StudioHomePageState();
}

class _StudioHomePageState extends State<StudioHomePage> {
  final TextEditingController _urlController =
      TextEditingController(text: 'https://trycloudflare.com');
  final AudioPlayer _player = AudioPlayer();

  String _engine = 'diffsinger'; // 'diffsinger' or 'utau'
  String _language = 'ja';
  double _tension = 0.0;
  double _breathiness = -6.0;
  double _gender = 0.0;
  bool _isRendering = false;
  String _statusText = 'Ready — Tap grid to add/edit notes';
  String? _lastWavPath;
  int? _selectedNoteIndex;

  final List<SynthNote> _notes = [
    SynthNote(lyric: 'sa', midi: 64, startStep: 0, lengthSteps: 2),
    SynthNote(lyric: 'ku', midi: 67, startStep: 2, lengthSteps: 2),
    SynthNote(lyric: 'ra', midi: 69, startStep: 4, lengthSteps: 2),
    SynthNote(lyric: 'ne', midi: 71, startStep: 6, lengthSteps: 4, vibratoDepth: 0.22),
  ];

  final List<String> _noteNames = [
    'C5', 'B4', 'A#4', 'A4', 'G#4', 'G4', 'F#4', 'F4', 'E4', 'D#4', 'D4', 'C#4', 'C4'
  ];

  void _switchEngine(String newEngine) {
    setState(() {
      _engine = newEngine;
      if (newEngine == 'utau') {
        const kanaMap = {'sa': 'さ', 'ku': 'く', 'ra': 'ら', 'ne': 'ね', 'a': 'あ', 'i': 'い', 'u': 'う', 'e': 'え', 'o': 'お'};
        for (var n in _notes) {
          if (kanaMap.containsKey(n.lyric.toLowerCase())) {
            n.lyric = kanaMap[n.lyric.toLowerCase()]!;
          }
        }
      } else {
        const romajiMap = {'さ': 'sa', 'く': 'ku', 'ら': 'ra', 'ね': 'ne', 'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o'};
        for (var n in _notes) {
          if (romajiMap.containsKey(n.lyric)) {
            n.lyric = romajiMap[n.lyric]!;
          }
        }
      }
    });
  }

  Future<void> _renderAndPlay() async {
    final baseUrl = _urlController.text.trim().replaceAll(RegExp(r'/$'), '');
    if (!baseUrl.startsWith('http')) {
      setState(() => _statusText = 'Enter your valid trycloudflare.com URL first');
      return;
    }
    if (_notes.isEmpty) return;

    setState(() {
      _isRendering = true;
      _statusText = 'Rendering with ${_engine.toUpperCase()}...';
    });

    try {
      final sorted = List<SynthNote>.from(_notes)..sort((a, b) => a.startStep.compareTo(b.startStep));
      final payload = jsonEncode({
        'engine': _engine,
        'language': _language,
        'notes': sorted.map((n) => n.toJson()).toList(),
        'tension': _tension,
        'breathiness': _breathiness,
        'gender': _gender,
        'pitch_bend': [],
      });

      final res = await http
          .post(
            Uri.parse('$baseUrl/synthesize'),
            headers: {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(const Duration(seconds: 45));

      if (res.statusCode == 200) {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/vocal_render_${DateTime.now().millisecondsSinceEpoch}.wav');
        await file.writeAsBytes(res.bodyBytes);
        _lastWavPath = file.path;

        await _player.stop();
        await _player.play(DeviceFileSource(file.path));
        setState(() => _statusText = 'Playing rendered vocal (${(res.bodyBytes.length / 1024).toStringAsFixed(0)} KB)');
      } else {
        setState(() => _statusText = 'Server error ${res.statusCode}: ${res.body}');
      }
    } catch (e) {
      setState(() => _statusText = 'Connection failed: Check Colab tunnel URL');
    } finally {
      setState(() => _isRendering = false);
    }
  }

  Future<void> _saveToDownloads() async {
    if (_lastWavPath == null) return;
    try {
      final dlDir = Directory('/storage/emulated/0/Download');
      if (await dlDir.exists()) {
        final dest = '${dlDir.path}/VocalSynth_${DateTime.now().millisecondsSinceEpoch}.wav';
        await File(_lastWavPath!).copy(dest);
        setState(() => _statusText = 'Saved to Downloads folder!');
      }
    } catch (_) {
      setState(() => _statusText = 'File cached at: $_lastWavPath');
    }
  }

  void _openNoteInspector(int index) {
    final note = _notes[index];
    final lyricCtrl = TextEditingController(text: note.lyric);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1E29),
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Note Inspector (MIDI ${note.midi})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.redAccent),
                    onPressed: () {
                      setState(() {
                        _notes.removeAt(index);
                        _selectedNoteIndex = null;
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
              TextField(
                controller: lyricCtrl,
                decoration: InputDecoration(
                  labelText: _engine == 'utau' ? 'Hiragana Lyric (e.g. さ, く, ら, ね)' : 'Lyric / Syllable (e.g. sa, ku, hello)',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => note.lyric = v),
              ),
              const SizedBox(height: 12),
              Text('Length: ${(note.lengthSteps * 0.25).toStringAsFixed(2)} sec'),
              Slider(
                value: note.lengthSteps.toDouble(),
                min: 1,
                max: 8,
                divisions: 7,
                onChanged: (v) {
                  setModalState(() => note.lengthSteps = v.round());
                  setState(() {});
                },
              ),
              Text('Vibrato Depth: ${note.vibratoDepth.toStringAsFixed(2)} semitones'),
              Slider(
                value: note.vibratoDepth,
                min: 0.0,
                max: 0.6,
                onChanged: (v) {
                  setModalState(() => note.vibratoDepth = v);
                  setState(() {});
                },
              ),
              if (_engine == 'utau') ...[
                const Text('Kasane Teto Expression Style:'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: ['normal', 'whisper', 'growl', 'shout', 'soft'].map((st) {
                    return ChoiceChip(
                      label: Text(st.toUpperCase()),
                      selected: note.style == st,
                      onSelected: (_) {
                        setModalState(() => note.style = st);
                        setState(() {});
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF181A24),
        title: const Text('Vocal Synth Studio', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        actions: [
          if (_lastWavPath != null)
            IconButton(
              icon: const Icon(Icons.download, color: Color(0xFF00E5FF)),
              tooltip: 'Save WAV to Downloads',
              onPressed: _saveToDownloads,
            ),
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.white70),
            tooltip: 'Clear Notes',
            onPressed: () => setState(() => _notes.clear()),
          ),
        ],
      ),
      body: Column(
        children: [
          // Top Server URL + Engine Selector Bar
          Container(
            padding: const EdgeInsets.all(10),
            color: const Color(0xFF181A24),
            child: Column(
              children: [
                TextField(
                  controller: _urlController,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Colab / HuggingFace Server URL',
                    prefixIcon: Icon(Icons.cloud, size: 18),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'diffsinger', label: Text('DiffSinger (CHiAKi)', style: TextStyle(fontSize: 11))),
                          ButtonSegment(value: 'utau', label: Text('UTAU (Teto)', style: TextStyle(fontSize: 11))),
                        ],
                        selected: {_engine},
                        onSelectionChanged: (s) => _switchEngine(s.first),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_engine == 'diffsinger')
                      DropdownButton<String>(
                        value: _language,
                        items: const [
                          DropdownMenuItem(value: 'ja', child: Text('JA')),
                          DropdownMenuItem(value: 'en', child: Text('EN')),
                        ],
                        onChanged: (v) => setState(() => _language = v ?? 'ja'),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Touch Piano Roll Grid (13 pitches x 16 time steps)
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: Column(
                  children: List.generate(_noteNames.length, (row) {
                    final midi = 72 - row;
                    final isBlackKey = _noteNames[row].contains('#');
                    return Row(
                      children: [
                        Container(
                          width: 44,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isBlackKey ? const Color(0xFF1E202B) : const Color(0xFF2B2E3D),
                            border: Border.all(color: Colors.black26, width: 0.5),
                          ),
                          child: Text(_noteNames[row], style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        ),
                        ...List.generate(16, (col) {
                          final noteIdx = _notes.indexWhere(
                            (n) => n.midi == midi && col >= n.startStep && col < n.startStep + n.lengthSteps,
                          );
                          final hasNote = noteIdx != -1;
                          final isNoteStart = hasNote && _notes[noteIdx].startStep == col;

                          return GestureDetector(
                            onTap: () {
                              if (hasNote) {
                                setState(() => _selectedNoteIndex = noteIdx);
                                _openNoteInspector(noteIdx);
                              } else {
                                setState(() {
                                  _notes.add(SynthNote(
                                    lyric: _engine == 'utau' ? 'あ' : 'a',
                                    midi: midi,
                                    startStep: col,
                                    lengthSteps: 2,
                                  ));
                                });
                              }
                            },
                            child: Container(
                              width: 38,
                              height: 32,
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 4),
                              decoration: BoxDecoration(
                                color: hasNote
                                    ? (_engine == 'diffsinger' ? const Color(0xFF00B8D4) : const Color(0xFFFF4081))
                                    : (isBlackKey ? const Color(0xFF151720) : const Color(0xFF1A1C26)),
                                border: Border.all(
                                  color: col % 4 == 0 ? Colors.white24 : Colors.white10,
                                  width: 0.5,
                                ),
                              ),
                              child: isNoteStart
                                  ? Text(
                                      _notes[noteIdx].lyric,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12),
                                    )
                                  : null,
                            ),
                          );
                        }),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ),

          // Pro Expression & Formant Sliders (Synth V / OpenUtau Parameters)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: const Color(0xFF181A24),
            child: Column(
              children: [
                _buildParamSlider('Tension', _tension, -10, 10, (v) => setState(() => _tension = v)),
                _buildParamSlider('Breath', _breathiness, -20, 10, (v) => setState(() => _breathiness = v)),
                _buildParamSlider('Gender', _gender, -12, 12, (v) => setState(() => _gender = v)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E5FF),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _isRendering ? null : _renderAndPlay,
                        icon: _isRendering
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                            : const Icon(Icons.play_arrow),
                        label: Text(_isRendering ? 'Rendering...' : 'Render & Sing', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _player.stop(),
                      icon: const Icon(Icons.stop),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(_statusText, style: const TextStyle(fontSize: 11, color: Colors.white60), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParamSlider(String label, double val, double min, double max, ValueChanged<double> onChanged) {
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(width: 55, child: Text(label, style: const TextStyle(fontSize: 11))),
          Expanded(
            child: Slider(value: val, min: min, max: max, onChanged: onChanged),
          ),
          SizedBox(width: 36, child: Text(val.toStringAsFixed(1), style: const TextStyle(fontSize: 11))),
        ],
      ),
    );
  }
}

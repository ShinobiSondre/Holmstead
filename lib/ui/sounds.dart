import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../net/saved_games.dart';

enum Sfx { dice, build, fanfare, steal, hurry, yourTurn }

/// Background music and sound effects. Every call is safe to make anywhere:
/// nothing plays until [enable] is called at app start, so tests and
/// platforms without audio stay silent instead of failing.
class Sounds extends ChangeNotifier {
  Sounds._();
  static final instance = Sounds._();

  bool _available = false;
  bool musicOn = true;
  bool effectsOn = true;

  AudioPlayer? _music;
  final Map<Sfx, AudioPlayer> _effects = {};
  bool _musicPlaying = false;

  static const _files = {
    Sfx.dice: 'audio/dice.wav',
    Sfx.build: 'audio/build.wav',
    Sfx.fanfare: 'audio/fanfare.wav',
    Sfx.steal: 'audio/steal.wav',
    Sfx.hurry: 'audio/hurry.wav',
    Sfx.yourTurn: 'audio/your_turn.wav',
  };

  /// Turns audio on. Called once from main().
  void enable() {
    _available = true;
    // Mix with other apps' audio (a podcast, Spotify) instead of stopping it.
    AudioPlayer.global
        .setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build())
        .catchError((_) {});
  }

  /// The music, played in turn. Each track plays the given number of times
  /// before the next one starts.
  static const playlist = [
    ('Mists of the Glen', 'audio/mists_of_the_glen.m4a', 1),
    ("The Harper's Rest", 'audio/the_harpers_rest.m4a', 1),
    ('Lantern Isle', 'audio/lantern_isle.m4a', 1),
    ('Hearthfire Lullaby', 'audio/hearthfire_lullaby.m4a', 1),
  ];
  int _track = 0;
  int _plays = 0;
  StreamSubscription<void>? _done;

  String get songName => playlist[_track].$1;

  /// Starts the music if it's on. Safe to call repeatedly.
  Future<void> startMusic() async {
    if (!_available || !musicOn || _musicPlaying) return;
    _musicPlaying = true;
    try {
      final m = _music ??= AudioPlayer();
      _done ??= m.onPlayerComplete.listen((_) => _onTrackDone());
      await m.setReleaseMode(ReleaseMode.stop);
      await m.setVolume(0.35);
      await _playCurrent();
    } catch (_) {
      _musicPlaying = false;
    }
  }

  Future<void> _playCurrent() async {
    try {
      await _music?.play(AssetSource(playlist[_track].$2));
    } catch (_) {}
  }

  void _onTrackDone() {
    if (!_musicPlaying) return;
    if (++_plays >= playlist[_track].$3) {
      _track = (_track + 1) % playlist.length;
      _plays = 0;
      notifyListeners();
    }
    _playCurrent();
  }

  /// Skips to the next song.
  void nextSong() {
    _track = (_track + 1) % playlist.length;
    _plays = 0;
    if (_musicPlaying) _playCurrent();
    notifyListeners();
  }

  Future<void> _stopMusic() async {
    _musicPlaying = false;
    try {
      await _music?.stop();
    } catch (_) {}
  }

  /// Puts back the music and sound choices from last time.
  void restore(Map<String, Object?> choices) {
    musicOn = choices['music'] as bool? ?? musicOn;
    effectsOn = choices['sfx'] as bool? ?? effectsOn;
    notifyListeners();
  }

  void toggleMusic() {
    musicOn = !musicOn;
    SavedGames.remember({'music': musicOn});
    musicOn ? startMusic() : _stopMusic();
    notifyListeners();
  }

  void toggleEffects() {
    effectsOn = !effectsOn;
    SavedGames.remember({'sfx': effectsOn});
    notifyListeners();
  }

  /// Plays a short effect. Each effect has its own player so overlapping
  /// effects don't cut each other off.
  Future<void> play(Sfx s) async {
    if (!_available || !effectsOn) return;
    try {
      final p = _effects[s] ??= AudioPlayer();
      await p.stop();
      await p.setVolume(s == Sfx.dice || s == Sfx.build ? 0.7 : 0.9);
      await p.play(AssetSource(_files[s]!));
    } catch (_) {}
  }
}

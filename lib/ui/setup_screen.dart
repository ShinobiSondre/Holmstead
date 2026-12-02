import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'golden_valley_ui.dart';
import 'package:flutter/material.dart';

import '../engine/bot.dart';
import '../engine/game.dart';
import '../engine/settings.dart';
import '../engine/types.dart';
import '../net/ble_transport.dart';
import '../net/online_transport.dart';
import '../net/profile_file.dart';
import '../net/protocol.dart';
import '../net/saved_games.dart';
import '../net/session.dart';
import '../net/transport.dart';
import 'game_controller.dart';
import 'game_screen.dart';
import 'home_backdrop.dart';
import 'how_to_play.dart';
import 'lobby_widgets.dart';
import 'sounds.dart';
import 'network_screens.dart';
import 'palette.dart';
import 'panels.dart';
import 'photos.dart';
import 'piece_styles.dart';
import 'placement_help.dart';
import 'plus_screen.dart';
import 'social.dart';
import 'tutorial.dart';
import 'friends_screen.dart';
import 'online_tabs.dart';
import '../net/friends.dart';
import '../net/push.dart';
import '../store/plus.dart';
import 'recap.dart';
import 'i18n.dart';
import 'updater.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with RouteAware {
  int _count = 4;
  final _names = [for (var i = 1; i <= Rules.maxPlayers; i++) TextEditingController(text: tr('Player $i', 'Spiller $i'))];
  final _colors = [0, 1, 2, 3, 4, 5];
  bool _hideHands = true;
  var _settings = const GameSettings();
  bool _passAndPlayOpen = false;
  final _myName = TextEditingController();

  /// Pictures: this phone's player, and each pass and play seat.
  String? _myPhoto;
  final List<String?> _photos = List.filled(Rules.maxPlayers, null);

  /// Pass and play seats the computer plays.
  final List<bool> _bots = List.filled(Rules.maxPlayers, false);

  /// Games that were left unfinished and can be picked up again.
  SavedGame? _localSave, _hostedSave;

  /// The game this phone last joined on someone else's phone.
  String? _joinedGame;

  /// Online games still going that this phone left (hosted or joined).
  OnlineGame? _hostedOnline;
  List<OnlineGame> _joinedOnline = const [];

  /// The rejoin question pops up once each time the app starts.
  static bool _askedRejoin = false;
  static bool _notedStart = false;

  // What the tour points at.
  final _tourTabs = List.generate(4, (_) => GlobalKey());
  final _tourProfile = GlobalKey();
  final _tourOnline = GlobalKey();
  final _tourBluetooth = GlobalKey();
  final _tourPassPlay = GlobalKey();
  final _tourHowTo = GlobalKey();
  final _tourPlus = GlobalKey();
  final _tourButton = GlobalKey();

  /// Set once the remembered choices are filled in. Until then edits are
  /// the defaults being replaced, and saving them would wipe what was saved.
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Friends.onJoin = _joinOnlineCode;
    startGameWith = _startGameWith;
    Push.onInviteTapped = _joinOnlineCode;
    Push.onFriendTapped = () {
      if (mounted) showFriends(context);
    };
    WidgetsBinding.instance.addPostFrameCallback((_) => Push.ready());
    _loadChoices();
    _loadSaves();
    // Names are saved as they are typed, so they survive closing the app.
    _myName.addListener(_saveMyName);
    for (final n in _names) {
      n.addListener(_savePassAndPlay);
    }
  }

  String? _savedMyName;
  void _saveMyName() {
    if (!_loaded || _myName.text == _savedMyName) return;
    _savedMyName = _myName.text;
    SavedGames.remember({'me': _myName.text});
    _saveProfile();
    Friends.instance.rename(_nameForNearby);
  }

  // --- The profile file ------------------------------------------------------

  /// The name, picture and pass and play players, as saved in their own file.
  Map<String, Object?> get _profile => {
        'me': _myName.text,
        'photo': _myPhoto,
        'names': [for (final n in _names) n.text],
        'photos': _photos,
        'colors': _colors,
        'count': _count,
        'bots': _bots,
      };

  Timer? _profileTimer, _savedTimer;

  /// Shown under the name: "Saved" for a moment, or what went wrong.
  String? _profileError;
  bool _justSaved = false;

  /// Saves the profile file shortly after the last change.
  void _saveProfile({bool now = false}) {
    if (!_loaded) return;
    _profileTimer?.cancel();
    if (now) {
      ProfileFile.update(_profile);
      return;
    }
    _profileTimer = Timer(const Duration(milliseconds: 300), () async {
      final error = await ProfileFile.update(_profile);
      if (!mounted) return;
      setState(() {
        _profileError = error;
        _justSaved = error == null && ProfileFile.enabled;
      });
      _savedTimer?.cancel();
      _savedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _justSaved = false);
      });
    });
  }

  /// The game settings picked last time this phone hosted.
  GameSettings? _hostSettings;

  void _applyProfileHost(Map<String, Object?> p) {
    final host = p['hostSettings'];
    if (host is Map) {
      try {
        final s = GameSettings.fromJson(Map<String, Object?>.from(host));
        if (s.isValid) _hostSettings = s;
      } catch (_) {}
    }
  }

  /// Wins, games and badges, shown under the name.
  PlayerRecord _record = const PlayerRecord(0, 0, {});

  void _applyProfile(Map<String, Object?> p) {
    _applyProfileHost(p);
    _record = PlayerRecord.from(p);
    final me = p['me'];
    if (me is String) _myName.text = me;
    if (p.containsKey('photo')) _myPhoto = p['photo'] is String ? p['photo'] as String : null;
    final count = p['count'];
    if (count is int && count >= 2 && count <= Rules.maxPlayers) _count = count;
    final names = p['names'];
    if (names is List) {
      for (var i = 0; i < names.length && i < _names.length; i++) {
        if (names[i] is String) _names[i].text = names[i] as String;
      }
    }
    final photos = p['photos'];
    if (photos is List) {
      for (var i = 0; i < photos.length && i < _photos.length; i++) {
        _photos[i] = photos[i] is String ? photos[i] as String : null;
      }
    }
    final bots = p['bots'];
    if (bots is List) {
      for (var i = 0; i < bots.length && i < _bots.length; i++) {
        _bots[i] = bots[i] == true;
      }
    }
    final colors = p['colors'];
    if (colors is List && colors.length == _colors.length && colors.every((x) => x is int) && colors.toSet().length == colors.length) {
      for (var i = 0; i < _colors.length; i++) {
        _colors[i] = (colors[i] as int).clamp(0, Palette.playerChoices.length - 1);
      }
    }
  }

  List<String>? _savedNames;
  void _savePassAndPlay() {
    if (!_loaded) return;
    final now = [for (final n in _names) n.text];
    if (listEquals(now, _savedNames)) return;
    _savedNames = now;
    _rememberPassAndPlay();
  }

  // The start screen tells the updater when it is showing, so updates are
  // only looked for and offered here, never in the middle of a game.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) updaterRouteObserver.subscribe(this, route);
  }

  @override
  void didPush() {
    Updater.instance.setHomeVisible(true);
    _startNearby();
  }

  @override
  void didPopNext() {
    Updater.instance.setHomeVisible(true);
    _startNearby();
  }

  @override
  void didPushNext() {
    Updater.instance.setHomeVisible(false);
    _stopNearby();
  }

  // --- Games nearby ------------------------------------------------------------

  /// While the start screen shows, it listens for games being hosted nearby
  /// so they can be joined with one tap.
  ClientLink? _scanner;
  StreamSubscription<List<FoundGame>>? _scanFound;
  List<FoundGame> _nearby = const [];
  bool _scanning = false;

  static bool get _canScan {
    if (kIsWeb) return false;
    try {
      if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
      return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
    } catch (_) {
      return false;
    }
  }

  Future<void> _startNearby() async {
    if (!_canScan || _scanning) return;
    _scanning = true;
    try {
      final link = _scanner ??= BleClientLink();
      _scanFound ??= link.found.listen((games) {
        if (mounted) setState(() => _nearby = games);
      });
      await link.startScan();
    } catch (_) {
      _scanning = false;
    }
  }

  Future<void> _stopNearby() async {
    if (!_scanning) return;
    _scanning = false;
    try {
      await _scanner?.stopScan();
    } catch (_) {}
  }

  /// Fills in everything as it was picked last time.
  Future<void> _loadChoices() async {
    final c = await SavedGames.choices();
    // A problem with the sound must never stop the name and picture loading.
    try {
      Sounds.instance.restore(c);
      Sounds.instance.startMusic();
    } catch (_) {}
    if (!mounted) return;
    // Name and picture first, on their own, so nothing below can stop them.
    setState(() {
      final me = c['me'];
      if (me is String) _myName.text = me;
      final photo = c['photo'];
      if (photo is String) _myPhoto = photo;
    });
    try {
      setState(() => _fillIn(c));
    } catch (_) {}
    // The profile file is the copy that counts for name, picture and players.
    final profile = await ProfileFile.load();
    if (!mounted) return;
    if (profile != null) {
      try {
        setState(() => _applyProfile(profile));
      } catch (_) {}
    }
    _savedMyName = _myName.text;
    _savedNames = [for (final n in _names) n.text];
    _loaded = true;
    // Friends and invites (online only; quietly waits without internet).
    if (ProfileFile.enabled) Friends.instance.start(_nameForNearby);
    // First start with the file: write it from what was saved before.
    if (profile == null) _saveProfile();
  }

  void _fillIn(Map<String, Object?> c) {
    {
      final count = c['count'];
      if (count is int && count >= 2 && count <= Rules.maxPlayers) _count = count;
      final names = c['names'];
      if (names is List) {
        for (var i = 0; i < names.length && i < _names.length; i++) {
          if (names[i] is String) _names[i].text = names[i] as String;
        }
      }
      final colors = c['colors'];
      if (colors is List && colors.every((x) => x is int) && colors.toSet().length == colors.length) {
        for (var i = 0; i < _colors.length && i < colors.length; i++) {
          _colors[i] = (colors[i] as int).clamp(0, Palette.playerChoices.length - 1);
        }
        // Any seats not saved get the colors nobody else has.
        final used = <int>{};
        for (var i = 0; i < _colors.length; i++) {
          if (!used.add(_colors[i])) {
            _colors[i] = [for (var c = 0; c < Palette.playerChoices.length; c++) c].firstWhere((c) => !used.contains(c));
            used.add(_colors[i]);
          }
        }
      }
      if (c['hide'] is bool) _hideHands = c['hide'] as bool;
      final me = c['me'];
      if (me is String) _myName.text = me;
      final photo = c['photo'];
      if (photo is String) _myPhoto = photo;
      final photos = c['photos'];
      if (photos is List) {
        for (var i = 0; i < photos.length && i < _photos.length; i++) {
          _photos[i] = photos[i] is String ? photos[i] as String : null;
        }
      }
      final set = c['settings'];
      if (set is Map<String, Object?>) {
        try {
          final s = GameSettings.fromJson(set);
          if (s.isValid) _settings = s;
        } catch (_) {}
      }
    }
  }

  void _rememberPassAndPlay() {
    _saveProfile();
    _rememberPassAndPlayChoices();
  }

  void _rememberPassAndPlayChoices() => SavedGames.remember({
        'count': _count,
        'names': [for (final n in _names) n.text],
        'colors': _colors,
        'hide': _hideHands,
        'settings': _settings.toJson(),
        'photos': _photos,
      });

  Future<void> _loadSaves() async {
    final level = (await SavedGames.flags())['botLevel'];
    GameController.botLevel = BotLevel.values.firstWhere((l) => l.name == level, orElse: () => BotLevel.medium);
    final local = await SavedGames.local();
    final hosted = await SavedGames.hosted();
    final joined = await SavedGames.lastJoined();
    final hostedOnline = await SavedGames.hostedOnline();
    final joinedOnline = await SavedGames.joinedOnlineGames();
    if (!_notedStart) {
      _notedStart = true;
      SavedGames.note('start: hosted room ${hostedOnline?.code ?? 'none'}${hostedOnline != null && hosted == null ? ' (moves missing: ${SavedGames.loadError})' : ''}, joined ${joinedOnline.isEmpty ? 'none' : joinedOnline.map((g) => g.code).join(', ')}');
    }
    if (mounted) {
      setState(() {
        _localSave = local;
        _hostedSave = hosted;
        _joinedGame = joined;
        _hostedOnline = hostedOnline;
        _joinedOnline = joinedOnline;
      });
      _askToRejoin();
    }
  }

  List<OnlineGame> get _activeOnline => [if (_hostedOnline != null) _hostedOnline!, ..._joinedOnline];

  /// Right after the app starts: a game the player dropped out of (the app
  /// was closed or the connection lost) is offered straight away.
  Future<void> _askToRejoin() async {
    if (_askedRejoin) return;
    _askedRejoin = true;
    final going = _activeOnline.where((g) => !g.left).toList();
    final g = going.firstOrNull;
    if (g == null) return _maybeTour();
    if (!mounted) return;
    if (going.length > 1) {
      // Several games at once: pick which one to go back to.
      final pick = await showDialog<OnlineGame>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(tr('Your games are still going', 'Spillene dine er fortsatt i gang')),
          children: [
            for (final x in going)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, x),
                child: Row(children: [
                  const Icon(Icons.play_arrow, color: Palette.accent),
                  const SizedBox(width: 8),
                  Expanded(child: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                  Text(x.code, style: const TextStyle(color: Palette.inkSoft)),
                ]),
              ),
            SimpleDialogOption(onPressed: () => Navigator.pop(c), child: Text(tr('Not now', 'Ikke nå'))),
          ],
        ),
      );
      if (pick != null && mounted) _rejoinOnline(pick);
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.replay_circle_filled, color: Palette.accent, size: 40),
        title: Text(tr('Rejoin your game?', 'Bli med i spillet igjen?')),
        content: Text(g.host
            ? tr('You were hosting "${g.name}" when Holmstead closed. The others are waiting to get back in.',
                'Du var vert for «${g.name}» da Holmstead ble lukket. De andre venter på å komme inn igjen.')
            : tr('"${g.name}" is still going. Jump back in where you left off.', '«${g.name}» er fortsatt i gang. Bli med igjen der du slapp.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Not now', 'Ikke nå'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(c, true),
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Rejoin', 'Bli med')),
          ),
        ],
      ),
    );
    if (go == true && mounted) _rejoinOnline(g);
  }

  /// The first time the app opens, a tour of the home screen.
  Future<void> _maybeTour() async {
    if (!tourOnFirstStart) return;
    if ((await SavedGames.flags())['tourDone'] == true) return;
    // Shown before the flag moved to its own file.
    if ((await SavedGames.choices())['tourDone'] == true) {
      SavedGames.setFlags({'tourDone': true});
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    await _tour();
  }

  Future<void> _tour() async {
    setState(() => _tab = 0);
    SavedGames.setFlags({'tourDone': true});
    void tab(int i) {
      if (mounted && _tab != i) setState(() => _tab = i);
    }

    await showTour(context, [
      TourStep(
        icon: Icons.waving_hand,
        title: tr('Welcome to Holmstead!', 'Velkommen til Holmstead!'),
        body: tr('Settle an island, trade with friends and build your way to victory. Here is a quick look around. Skip whenever you like.',
            'Bosett en øy, bytt med venner og bygg deg til seier. Her er en rask omvisning. Hopp over når du vil.'),
      ),
      TourStep(
        target: _tourProfile,
        icon: Icons.account_circle,
        title: tr('You', 'Deg'),
        body: tr('Your name and picture, as the other players see them. Tap the circle to pick a photo and place it just right. With Plus, animated GIFs work too.',
            'Navnet og bildet ditt, slik de andre ser dem. Trykk på sirkelen for å velge et bilde og plassere det. Med Plus kan du også bruke animerte GIF-er.'),
      ),
      TourStep(
        target: _tourOnline,
        icon: Icons.public,
        title: tr('Play online', 'Spill på nett'),
        body: tr('Host online to open a room with a 5-letter code. Friends anywhere join with the code, from the Rooms tab, or straight from your invite.',
            'Vert på nett åpner et rom med en kode på 5 tegn. Venner hvor som helst blir med med koden, fra Rom-fanen eller rett fra invitasjonen din.'),
      ),
      TourStep(
        target: _tourBluetooth,
        icon: Icons.bluetooth,
        title: tr('No internet? Use Bluetooth', 'Uten nett? Bruk Bluetooth'),
        body: tr('On a plane, at the cabin or on a train: one phone hosts over Bluetooth and the others join. Phones close to each other play together with no signal at all.',
            'På fly, på hytta eller på toget: én telefon er vert over Bluetooth, og de andre blir med. Telefoner som er nær hverandre spiller sammen helt uten dekning.'),
      ),
      TourStep(
        target: _tourPassPlay,
        icon: Icons.phone_android,
        title: tr('One phone for everyone', 'Én telefon til alle'),
        body: tr('Only one phone? Pass it around the table. You can add computer players here too, or play against them on your own.',
            'Bare én telefon? Send den rundt bordet. Her kan du også legge til datamaskinspillere, eller spille mot dem alene.'),
      ),
      TourStep(
        target: _tourTabs[1],
        before: () => tab(0),
        icon: Icons.public,
        title: tr('Rooms', 'Rom'),
        body: tr('Open online rooms you can join, and your own games still going, so you can jump back in if you closed the app.',
            'Åpne rom på nett du kan bli med i, og dine egne spill som fortsatt pågår, så du kan hoppe inn igjen om du lukket appen.'),
      ),
      TourStep(
        target: _tourTabs[2],
        icon: Icons.people,
        title: tr('Friends', 'Venner'),
        body: tr('Share your friend code, add friends, and invite them to your games. Invites pop up as a notification even when their app is closed.',
            'Del vennekoden din, legg til venner og inviter dem til spillene dine. Invitasjoner kommer som varsel selv når appen deres er lukket.'),
      ),
      TourStep(
        target: _tourTabs[3],
        icon: Icons.emoji_events,
        title: tr('Ranking', 'Rangering'),
        body: tr('Who has won the most online games: everyone, or just you and your friends.',
            'Hvem som har vunnet flest spill på nett: alle, eller bare deg og vennene dine.'),
      ),
      TourStep(
        target: _tourHowTo,
        icon: Icons.menu_book,
        title: tr('How to play', 'Slik spiller du'),
        body: tr('New to the game? The rules and tips are here, any time. In a game, help is one tap away too.',
            'Ny i spillet? Reglene og tipsene finner du her, når som helst. Inne i et spill er hjelpen også ett trykk unna.'),
      ),
      TourStep(
        target: _tourPlus,
        icon: Icons.auto_awesome,
        title: tr('Holmstead Plus', 'Holmstead Plus'),
        body: tr('Board themes, more colours, the map maker, animated pictures and effects everyone sees. One small payment, yours for good.',
            'Brett-temaer, flere farger, kartlageren, animerte bilder og effekter alle ser. Én liten betaling, din for alltid.'),
      ),
      TourStep(
        target: _tourButton,
        icon: Icons.tour,
        title: tr("That's it!", 'Det var det!'),
        body: tr('Want the tour again? It is right here. Have fun!', 'Vil du se omvisningen igjen? Den er her. Lykke til!'),
      ),
    ]);
  }

  /// Back into an online game that's still going.
  void _rejoinOnline(OnlineGame g) {
    if (g.host) {
      if (_hostedSave == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr("That game's moves couldn't be loaded: ${SavedGames.loadError ?? 'not saved'}",
                'Trekkene i det spillet kunne ikke lastes: ${SavedGames.loadError ?? 'ikke lagret'}'))));
        return;
      }
      _resumeHosted();
    } else {
      _joinOnlineCode(g.code, password: g.password.isEmpty ? null : g.password);
    }
  }

  Future<void> _forgetOnline(OnlineGame g) async {
    if (g.host) {
      await SavedGames.setHostedOnline(null);
      await SavedGames.saveHosted(null);
    } else {
      await SavedGames.forgetJoinedOnline(g.code);
    }
    await _loadSaves();
  }

  @override
  void dispose() {
    if (_profileTimer?.isActive ?? false) _saveProfile(now: true);
    _profileTimer?.cancel();
    _savedTimer?.cancel();
    updaterRouteObserver.unsubscribe(this);
    Updater.instance.setHomeVisible(false);
    _scanFound?.cancel();
    _scanner?.close();
    for (final n in _names) {
      n.dispose();
    }
    _myName.dispose();
    super.dispose();
  }

  /// The picture other phones see: marked when this player has Plus.
  String? get _netPhoto => sharedPhoto(_myPhoto, plus: Plus.instance.owned, effect: Plus.instance.effect ?? 'orbit', style: PieceStyles.shared);

  String get _nameForNearby => _myName.text.trim().isEmpty ? tr('Player', 'Spiller') : _myName.text.trim();

  Future<void> _host() async {
    SavedGames.remember({'me': _myName.text});
    await _stopNearby();
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => HostLobbyScreen(
            name: _nameForNearby,
            tracker: false,
            createLink: BleHostLink.new,
            settings: _hostSettings ?? _settings,
            photo: _netPhoto,
          ),
        ))
        .then((_) => _reloadAfterGame());
  }

  bool _onlineReady() {
    if (Online.available) return true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Online play is not switched on in this version yet.', 'Spill på nett er ikke slått på i denne versjonen ennå.'))));
    return false;
  }

  Future<void> _hostOnline() async {
    if (!_onlineReady()) return;
    final room = await askRoomSettings(context, defaultName: tr("$_nameForNearby's room", 'Rommet til $_nameForNearby'));
    if (room == null || !mounted) return;
    SavedGames.remember({'me': _myName.text});
    await _stopNearby();
    if (!mounted) return;
    // The game lives on the server, so nobody's phone has to stay open; the
    // creator joins it like everyone else, and can add bots and start it.
    final String code;
    try {
      code = await createOnlineGame(
        ownerToken: await SavedGames.playerToken(),
        hostName: _nameForNearby,
        room: room.name,
        password: room.password,
        listed: room.listed,
        settings: (_hostSettings ?? _settings).toJson(),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    await _joinOnlineCode(code, password: room.password.isEmpty ? null : room.password);
  }

  /// From inside a game: another game with the same settings and people.
  /// The game being played keeps going; this player's seat there is kept.
  Future<void> _startGameWith(GameSettings settings, List<String> invite) async {
    if (!_onlineReady()) return;
    final String code;
    try {
      code = await createOnlineGame(
        ownerToken: await SavedGames.playerToken(),
        hostName: _nameForNearby,
        room: tr("$_nameForNearby's room", 'Rommet til $_nameForNearby'),
        password: '',
        listed: false,
        settings: settings.toJson(),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    // The invites go out first, so the others can come straight in.
    await Future.wait([for (final f in invite) Friends.instance.invite(f, code).catchError((_) => (error: 'failed', pushed: false))]);
    if (!mounted) return;
    await _joinOnlineCode(code);
  }

  /// Joins an online game straight away (from an invite).
  Future<void> _joinOnlineCode(String code, {String? password}) async {
    final clean = Online.cleanCode(code);
    if (clean == null || !mounted) return;
    Friends.instance.joining(clean);
    // Back to the home screen first, if a game or menu is open.
    Navigator.of(context).popUntil((r) => r.isFirst);
    SavedGames.remember({'me': _myName.text});
    await _stopNearby();
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
            builder: (_) => JoinScreen(
                name: _nameForNearby,
                createLink: () => OnlineClientLink(clean, password: password),
                autoJoin: JoinScreen.joinFirst,
                photo: _netPhoto,
                onlineCode: clean)))
        .then((_) => _reloadAfterGame());
  }

  Future<void> _joinOnline() async {
    if (!_onlineReady()) return;
    final field = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Join an online game', 'Bli med i et spill på nett')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Type the code shown on the host\'s phone.', 'Skriv koden som vises på vertens telefon.')),
          const SizedBox(height: 12),
          TextField(
            controller: field,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            maxLength: 5,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 6),
            decoration: const InputDecoration(hintText: 'ABCDE', counterText: '', border: OutlineInputBorder()),
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel', 'Avbryt'))),
          FilledButton(onPressed: () => Navigator.pop(c, field.text), child: Text(tr('Join', 'Bli med'))),
        ],
      ),
    );
    final clean = code == null ? null : Online.cleanCode(code);
    if (code == null || !mounted) return;
    if (clean == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('A code is 5 letters or digits.', 'En kode er 5 bokstaver eller tall.'))));
      return;
    }
    Friends.instance.joining(clean);
    SavedGames.remember({'me': _myName.text});
    await _stopNearby();
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
            builder: (_) => JoinScreen(
                name: _nameForNearby,
                createLink: () => OnlineClientLink(clean),
                autoJoin: JoinScreen.joinFirst,
                photo: _netPhoto,
                onlineCode: clean)))
        .then((_) => _reloadAfterGame());
  }

  Future<void> _join({String? rejoin}) async {
    SavedGames.remember({'me': _myName.text});
    await _stopNearby();
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
            builder: (_) => JoinScreen(
                name: _nameForNearby, createLink: BleClientLink.new, autoJoin: rejoin, photo: _netPhoto)))
        .then((_) => _reloadAfterGame());
  }

  /// Back from a game: the closing game writes its save a moment after the
  /// screen goes, so look again once that has happened.
  Future<void> _reloadAfterGame() async {
    Social.maybeAskForReview();
    // The lobby may have changed the host settings.
    final profile = await ProfileFile.load();
    if (profile != null && mounted) {
      setState(() {
        _applyProfileHost(profile);
        _record = PlayerRecord.from(profile);
      });
    }
    await _loadSaves();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _loadSaves();
    // Settings may have changed in the host lobby.
    final c = await SavedGames.choices();
    final set = c['settings'];
    if (mounted && set is Map<String, Object?>) {
      try {
        final s = GameSettings.fromJson(set);
        if (s.isValid) setState(() => _settings = s);
      } catch (_) {}
    }
  }

  void _start() {
    if (List.generate(_count, (i) => _bots[i]).every((b) => b)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('At least one player has to be a person.', 'Minst én spiller må være en person.'))));
      return;
    }
    final players = [
      for (var i = 0; i < _count; i++)
        PlayerSetup(
          _names[i].text.trim().isEmpty ? tr('Player ${i + 1}', 'Spiller ${i + 1}') : _names[i].text.trim(),
          Palette.playerChoices[_colors[i]],
        ),
    ];
    final controller = GameController(
      players: players,
      seed: Random().nextInt(1 << 31),
      trackerEnabled: false,
      hideHandsBetweenTurns: _hideHands,
      settings: _settings,
      bots: {for (var i = 0; i < _count; i++) if (_bots[i]) i},
    );
    _rememberPassAndPlay();
    for (var i = 0; i < _count; i++) {
      PhotoBook.instance.put(players[i].name, _photos[i]);
    }
    _playLocal(controller, players);
  }

  void _continueLocal() {
    final save = _localSave;
    if (save == null) return;
    final players = [
      for (var i = 0; i < save.seats.length; i++) PlayerSetup(save.seats[i].name, Color(save.argbColors[i])),
    ];
    final controller = GameController(
      players: players,
      seed: save.seed,
      trackerEnabled: false,
      hideHandsBetweenTurns: save.hideHands,
      settings: save.settings,
      bots: {for (var i = 0; i < save.seats.length; i++) if (save.seats[i].token == 'bot') i},
    )..restore([for (final e in save.log) (e.player, e.action)]);
    // Pictures come from the seats with the same names.
    for (var i = 0; i < _names.length; i++) {
      final name = _names[i].text.trim();
      if (save.seats.any((s) => s.name == name)) PhotoBook.instance.put(name, _photos[i]);
    }
    _playLocal(controller, players);
  }

  /// Opens a pass and play game and saves it after every move.
  void _playLocal(GameController c, List<PlayerSetup> players) {
    var savedMoves = -1;
    void save() {
      if (c.history.length == savedMoves) return;
      savedMoves = c.history.length;
      final over = c.game.phase == Phase.gameOver;
      SavedGames.saveLocal(over
              ? null
              : SavedGame(
                  seed: c.seed,
                  settings: c.game.settings,
                  seats: [for (var i = 0; i < players.length; i++) SavedSeat(players[i].name, c.isBot(i) ? 'bot' : '', 0)],
                  log: [for (final (p, a) in c.history) LoggedAction(p, a)],
                  argbColors: [for (final p in players) p.color.toARGB32()],
                  hideHands: c.hideHandsBetweenTurns,
                ))
          .catchError((_) {});
    }

    c.addListener(save);
    save();
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => GameScreen(controller: c)))
        .then((_) => _reloadAfterGame());
  }

  /// Hosts the saved game again. The other phones reconnect by themselves.
  void _resumeHosted() {
    final save = _hostedSave;
    if (save == null) return;
    // A game hosted online goes back to the same room, so the others find it.
    final online = _hostedOnline;
    final HostLink link = online == null
        ? BleHostLink()
        : OnlineHostLink(room: online.name, password: online.password, listed: online.listed, resumeCode: online.code, resumeKey: online.key);
    final session = HostSession.resume(link, save, hostPhoto: _netPhoto);
    WidgetsBinding.instance.addPostFrameCallback((_) => session.open());
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => GameScreen(
            controller: session.controller!,
            leaveStyle: LeaveStyle.host,
            onLeave: (endForAll) => session.close(pause: !endForAll),
          ),
        ))
        .then((_) => _reloadAfterGame());
  }

  Future<void> _discard({required bool hosted}) async {
    await (hosted ? SavedGames.saveHosted(null) : SavedGames.saveLocal(null));
    await _loadSaves();
  }

  Widget _continueSection() {
    Widget row(SavedGame g, String kind, VoidCallback onTap, {required bool hosted}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: Icon(hosted ? Icons.wifi_tethering : Icons.people, color: Palette.accent),
            title: Text(kind, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(tr("${g.seats.map((s) => s.name).join(', ')} - ${g.settings.mode == GameMode.seafarers ? 'Island Hopping' : 'Original'}${g.settings.knights ? ' + Knights' : ''}, turn ${g.turnsPlayed + 1}", "${g.seats.map((s) => s.name).join(', ')} - ${g.settings.mode == GameMode.seafarers ? 'Øyhopping' : 'Original'}${g.settings.knights ? ' + Riddere' : ''}, tur ${g.turnsPlayed + 1}")),
            onTap: onTap,
            trailing: IconButton(
              tooltip: tr('Delete this saved game', 'Slett dette lagrede spillet'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _discard(hosted: hosted),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.history, color: Palette.oceanBottom),
        SizedBox(width: 6),
        Text(tr('Continue a game', 'Fortsett et spill'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ]),
      if (_hostedSave != null) row(_hostedSave!, tr('Resume hosted game', 'Fortsett spillet du var vert for'), _resumeHosted, hosted: true),
      if (_localSave != null) row(_localSave!, tr('Continue pass & play', 'Fortsett spillet på én telefon'), _continueLocal, hosted: false),
      if (_joinedGame != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: const Icon(Icons.bluetooth_searching, color: Palette.accent),
            title: Text(tr('Rejoin game', 'Bli med igjen'), style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(tr('"$_joinedGame" - the host phone must be hosting it', '«$_joinedGame» - verten må ha spillet åpent')),
            onTap: () => _join(rejoin: _joinedGame),
            trailing: IconButton(
              tooltip: tr('Forget this game', 'Glem dette spillet'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await SavedGames.setLastJoined(null);
                await _loadSaves();
              },
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final painted = GoldenValleyUi.enabled(context);
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: HomeBackdrop()),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                        alignment: painted ? WrapAlignment.center : WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: painted ? 12 : 0,
                        runSpacing: painted ? 9 : 0,
                        children: [
                    TextButton.icon(
                      key: _tourHowTo,
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () => showHowToPlay(context, settings: _settings, players: _count),
                      icon: const Icon(Icons.menu_book),
                      label: Text(tr('How to play', 'Slik spiller du'), style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (painted)
                      AudioToggles(leading: _homeTourButton())
                    else Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        key: _tourButton,
                        tooltip: tr('Show me around', 'Vis meg rundt'),
                        color: Colors.white,
                        onPressed: _tour,
                        icon: const Icon(Icons.tour),
                      ),
                      const AudioToggles(),
                    ]),
                  ])),
                  if (painted) const SizedBox(height: 8),
                  // The logo, with Plus beside it when there's room (else under it).
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      const HolmsteadLogo(),
                      AnimatedBuilder(
                        key: _tourPlus,
                        animation: Plus.instance,
                        builder: (context, _) => SparklyPlusButton(owned: Plus.instance.owned, onTap: () => showPlusScreen(context)),
                      ),
                    ],
                  ),
                  Text(tr('Settle, trade and build. Together.', 'Bosett, bytt og bygg. Sammen.'), style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 14),
                  _tabs(),
                  const SizedBox(height: 14),
                  if (_tab == 1) RoomsTab(onJoin: _joinRoom, onHost: _hostOnline, active: _activeOnline, onRejoin: _rejoinOnline, onForget: _forgetOnline),
                  if (_tab == 2) const FriendsScreen(embedded: true),
                  if (_tab == 3) const RankingTab(),
                  if (_tab == 0) ...[
                  // Games being hosted nearby come first: one tap to join.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    child: _nearby.isEmpty
                        ? const SizedBox(width: double.infinity)
                        : Padding(padding: const EdgeInsets.only(bottom: 14), child: _quickJoin()),
                  ),
                  // Friends with Holmstead open: join the ones waiting in a room.
                  ListenableBuilder(
                    listenable: Friends.instance,
                    builder: (context, _) => Friends.instance.online.isEmpty
                        ? const SizedBox.shrink()
                        : Padding(padding: const EdgeInsets.only(bottom: 14), child: _card(const OnlineFriends())),
                  ),
                  if (_localSave != null || _hostedSave != null || _joinedGame != null) ...[
                    _card(_continueSection()),
                    const SizedBox(height: 14),
                  ],
                  _card(_nearbySection()),
                  const SizedBox(height: 22),
                  // Pass and play is folded away until asked for; most games are nearby.
                  InkWell(
                    key: _tourPassPlay,
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _passAndPlayOpen = !_passAndPlayOpen),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Expanded(
                          child: Text(tr('Or pass one phone around', 'Eller send én telefon rundt'),
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                        AnimatedRotation(
                          turns: _passAndPlayOpen ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: const Icon(Icons.expand_more, color: Colors.white),
                        ),
                      ]),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    alignment: Alignment.topCenter,
                    child: !_passAndPlayOpen
                        ? const SizedBox(width: double.infinity)
                        : Column(children: [
                            const SizedBox(height: 8),
                            _card(_playersSection()),
                            const SizedBox(height: 12),
                            _card(_optionsSection()),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: painted ? Colors.transparent : Palette.accent),
                                onPressed: _start,
                                icon: const Icon(Icons.play_arrow),
                                label: Text(tr('Start pass & play', 'Start spill på én telefon'),
                                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ]),
                  ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _homeTourButton() => IconButton(
    key: _tourButton,
    tooltip: tr('Show me around', 'Vis meg rundt'),
    color: GoldenValleyUi.parchment,
    onPressed: _tour,
    icon: const Icon(Icons.tour),
  );

  /// Play here, open online rooms, and the ranking.
  int _tab = 0;

  Widget _tabs() => ListenableBuilder(
        listenable: Friends.instance,
        builder: (context, _) {
          final waiting = Friends.instance.requests.length + Friends.instance.invites.length;
          final painted = GoldenValleyUi.enabled(context);
          Widget tab(int i, IconData icon, String label, {int badge = 0}) {
            final on = _tab == i;
            return Expanded(
              child: InkWell(
                key: _tourTabs[i],
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _tab = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  foregroundDecoration: painted ? GoldenValleyUi.surface(12, selected: on) : null,
                  decoration: painted
                      ? GoldenValleyUi.surface(12, selected: on, solid: on, rim: false).copyWith(
                          color: on ? null : Colors.white.withValues(alpha: 0.14))
                      : BoxDecoration(color: on ? Colors.white : Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Badge(
                      isLabelVisible: badge > 0,
                      label: Text('$badge'),
                      child: Icon(icon, color: on ? (painted ? GoldenValleyUi.parchment : Palette.oceanBottom) : Colors.white, size: 22),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      child: Text(label,
                          style: TextStyle(color: on ? (painted ? GoldenValleyUi.parchment : Palette.oceanBottom) : Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                  ]),
                ),
              ),
            );
          }

          return Row(children: [
            tab(0, Icons.home, tr('Play', 'Spill')),
            SizedBox(width: painted ? 9 : 6),
            tab(1, Icons.public, tr('Rooms', 'Rom')),
            SizedBox(width: painted ? 9 : 6),
            tab(2, Icons.people, tr('Friends', 'Venner'), badge: waiting),
            SizedBox(width: painted ? 9 : 6),
            tab(3, Icons.emoji_events, tr('Ranking', 'Rangering')),
          ]);
        },
      );

  /// Joins a room from the Rooms list, asking for its password if it has one.
  Future<void> _joinRoom(OnlineRoom room) async {
    String? pw;
    if (room.locked) {
      final field = TextEditingController();
      pw = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Password for "${room.name}"', 'Passord for «${room.name}»')),
          content: TextField(
            controller: field,
            autofocus: true,
            obscureText: true,
            decoration: InputDecoration(hintText: tr('Password', 'Passord'), border: const OutlineInputBorder()),
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel', 'Avbryt'))),
            FilledButton(onPressed: () => Navigator.pop(c, field.text), child: Text(tr('Join', 'Bli med'))),
          ],
        ),
      );
      if (pw == null) return;
    }
    await _joinOnlineCode(room.code, password: pw);
  }

  Widget _card(Widget child) => Material(
        color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.parchment : Palette.panel,
        borderRadius: BorderRadius.circular(14),
        elevation: 4,
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      );

  Widget _playersSection() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Players', 'Spillere'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 3, label: Text('3')),
              ButtonSegment(value: 4, label: Text('4')),
              ButtonSegment(value: 5, label: Text('5')),
              ButtonSegment(value: 6, label: Text('6')),
            ],
            showSelectedIcon: false,
            selected: {_count},
            onSelectionChanged: (s) {
              setState(() => _count = s.first);
              _saveProfile();
            },
          ),
        ),
        if (_count > 4)
          Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(tr('5-6 players: a bigger board, more cards, and a bonus build for everyone between turns.', '5-6 spillere: et større brett, flere kort og en ekstra byggerunde for alle mellom turene.'),
                style: TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
          ),
        const SizedBox(height: 8),
        for (var i = 0; i < _count; i++) _playerRow(i),
        // How well the computer players play.
        if (_bots.take(_count).any((b) => b)) ...[
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.smart_toy, color: Palette.oceanBottom, size: 20),
            const SizedBox(width: 8),
            Text(tr('Computer players', 'Datamaskinspillere'), style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            SegmentedButton<BotLevel>(
              key: const ValueKey('bot-level'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final l in BotLevel.values) ButtonSegment(value: l, label: Text(botLevelName(l))),
              ],
              selected: {GameController.botLevel},
              onSelectionChanged: (v) {
                setState(() => GameController.botLevel = v.first);
                SavedGames.setFlags({'botLevel': v.first.name});
              },
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                switch (GameController.botLevel) {
                  BotLevel.noob => tr('Plays almost at random. Good for learning.', 'Spiller nesten tilfeldig. Fint for å lære.'),
                  BotLevel.medium => tr('Steady: good spots, saves up, trades spare cards.', 'Stødig: gode plasser, sparer opp, bytter kort den ikke trenger.'),
                  BotLevel.expert => tr(
                      'Plays to win: plans both first houses together, goes for harbors that fit, chases Great Road and Mightiest Army, counts cards, robs the leader.',
                      'Spiller for å vinne: planlegger begge husene sammen, går for havner som passer, jakter Storveien og Mektigste hær, teller kort og raner lederen.'),
                },
                style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
          ),
        ],
      ]);

  Widget _playerRow(int i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          _PhotoButton(
            photo: _photos[i],
            name: _names[i].text,
            color: Palette.playerChoices[_colors[i]],
            size: 44,
            onChanged: (p) {
              setState(() => _photos[i] = p);
              _rememberPassAndPlay();
            },
          ),
          IconButton(
            tooltip: _bots[i] ? tr('Computer player (tap for a person)', 'Datamaskin (trykk for en person)') : tr('Person (tap for a computer player)', 'Person (trykk for datamaskin)'),
            visualDensity: VisualDensity.compact,
            color: _bots[i] ? Palette.oceanBottom : Palette.inkSoft,
            onPressed: () {
              setState(() {
                _bots[i] = !_bots[i];
                final name = _names[i].text.trim();
                final isDefault = name.isEmpty || name == tr('Player ${i + 1}', 'Spiller ${i + 1}') || botNames.contains(name);
                if (isDefault) _names[i].text = _bots[i] ? botNames[i % botNames.length] : tr('Player ${i + 1}', 'Spiller ${i + 1}');
              });
              _saveProfile();
            },
            icon: Icon(_bots[i] ? Icons.smart_toy : Icons.person_outline),
          ),
          Expanded(
            child: TextField(
              controller: _names[i],
              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          // Room for a few dots; the rest (and Plus colors) are one tap away.
          for (var c = 0; c < 4; c++) _colorDot(i, c),
          if (_colors[i] >= 4) _colorDot(i, _colors[i]),
          GestureDetector(
            onTap: () async {
              final c = await pickColor(context,
                  selected: _colors[i], taken: {for (var o = 0; o < _count; o++) if (o != i) _colors[o]});
              if (c == null) return;
              setState(() => _colors[i] = c);
              _saveProfile();
            },
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red]),
              ),
              child: const Icon(Icons.add, size: 16, color: Colors.white),
            ),
          ),
        ]),
      );

  Widget _colorDot(int player, int color) {
    final selected = _colors[player] == color;
    final takenByOther = [for (var i = 0; i < _count; i++) if (i != player) _colors[i]].contains(color);
    final c = Palette.playerChoices[color];
    return GestureDetector(
      onTap: takenByOther
          ? null
          : () {
              setState(() => _colors[player] = color);
              _saveProfile();
            },
      child: Container(
        width: 24,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: takenByOther ? c.withValues(alpha: 0.2) : c,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? Palette.ink : Palette.darker(c, 0.3), width: selected ? 3 : 1),
        ),
      ),
    );
  }

  Widget _optionsSection() => Column(children: [
        SettingsEditor(
          value: _settings,
          onChanged: (v) {
            setState(() => _settings = v);
            SavedGames.remember({'settings': v.toJson()});
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Hide cards between turns', 'Skjul kortene mellom turene')),
          subtitle: Text(tr('Shows a "pass the device" screen', 'Viser en «gi telefonen videre»-skjerm')),
          value: _hideHands,
          onChanged: (v) {
            setState(() => _hideHands = v);
            SavedGames.remember({'hide': v});
          },
        ),
      ]);

  /// Quick join: every game hosted nearby, big enough to hit at a glance.
  Widget _quickJoin() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Palette.accent, width: 2.5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const _RadarDot(),
            const SizedBox(width: 10),
            Text(tr('Quick join', 'Bli med nå'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Games nearby', 'Spill i nærheten'),
                  overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 10),
          for (final g in _nearby)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: const Color(0xFFE7F1FB),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _join(rejoin: g.name),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    child: Row(children: [
                      const Icon(Icons.hexagon, color: Palette.oceanBottom, size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(g.name,
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Palette.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        ),
                        onPressed: () => _join(rejoin: g.name),
                        icon: const Icon(Icons.login, size: 22),
                        label: Text(tr('Join', 'Bli med'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _nearbySection() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.groups, color: Palette.oceanBottom),
          SizedBox(width: 6),
          Text(tr('Play together', 'Spill sammen'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
        const SizedBox(height: 4),
        Text(tr('Over Bluetooth with no internet, or online from anywhere with a code. Works between iPhone and Android.', 'Over Bluetooth uten internett, eller på nett fra hvor som helst med en kode. Virker mellom iPhone og Android.'),
            style: TextStyle(color: Palette.inkSoft)),
        const SizedBox(height: 10),
        Row(key: _tourProfile, children: [
          _PhotoButton(
            photo: _myPhoto,
            name: _myName.text,
            color: Palette.oceanBottom,
            size: 64,
            mine: true,
            onChanged: (p) {
              setState(() => _myPhoto = p);
              SavedGames.remember({'photo': p});
              _saveProfile();
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
          controller: _myName,
          textCapitalization: TextCapitalization.words,
          maxLength: 16,
          decoration: InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            labelText: tr('Your name', 'Navnet ditt'),
            counterText: '',
          ),
            ),
          ),
        ]),
        if (_profileError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tr("Couldn't save on this phone: $_profileError", 'Klarte ikke å lagre på telefonen: $_profileError'),
                style: const TextStyle(color: Palette.tokenRed, fontSize: 12)),
          )
        else
          AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: _justSaved ? 1 : 0,
            child: Padding(
              padding: const EdgeInsets.only(top: 4, left: 74),
              child: Row(children: [
                const Icon(Icons.check_circle, size: 14, color: Palette.accent),
                const SizedBox(width: 4),
                Text(tr('Saved on this phone', 'Lagret på telefonen'),
                    style: const TextStyle(color: Palette.accent, fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        const SizedBox(height: 10),
        // Online: the same game through the Holmstead server, from anywhere.
        Row(key: _tourOnline, children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: GoldenValleyUi.enabled(context) ? Colors.transparent : Palette.accent,
                minimumSize: const Size(0, 46),
              ),
              onPressed: _hostOnline,
              icon: const Icon(Icons.public),
              label: FittedBox(child: Text(tr('Host online', 'Vert på nett'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: GoldenValleyUi.enabled(context) ? Colors.transparent : Palette.oceanBottom,
                minimumSize: const Size(0, 46),
              ),
              onPressed: _joinOnline,
              icon: const Icon(Icons.vpn_key),
              label: FittedBox(child: Text(tr('Join with code', 'Bli med med kode'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        // Bluetooth: phones next to each other, no internet needed.
        Row(key: _tourBluetooth, children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
              ),
              onPressed: _host,
              icon: const Icon(Icons.bluetooth),
              label: FittedBox(child: Text(tr('Bluetooth host', 'Bluetooth-vert'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
              ),
              onPressed: _join,
              icon: const Icon(Icons.bluetooth_searching),
              label: FittedBox(child: Text(tr('Bluetooth join', 'Bli med via Bluetooth'), style: const TextStyle(fontWeight: FontWeight.w800))),
            ),
          ),
        ]),
        if (_record.played > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => showRecord(context, _record),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  const Icon(Icons.emoji_events, color: Palette.gold, size: 20),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr('${_record.won} wins · ${_record.played} games · ${_record.badges.length} badges',
                          '${_record.won} seire · ${_record.played} spill · ${_record.badges.length} merker'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Palette.inkSoft),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 6),
        ValueListenableBuilder<bool>(
          valueListenable: PlacementHelp.instance,
          builder: (context, on, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: Icon(on ? Icons.lightbulb : Icons.lightbulb_outline, color: on ? Palette.gold : Palette.inkSoft),
            title: Text(tr('Placement help', 'Plasseringshjelp'), style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(tr('Stars the best spots for you, picked to fit what you already have. Great for new players.',
                'Gir de beste stedene for deg en stjerne, valgt ut fra det du allerede har. Fint for nye spillere.')),
            value: on,
            onChanged: PlacementHelp.instance.set,
          ),
        ),
        const SizedBox(height: 6),
        Text(tr('One phone hosts, the others join.', 'Én telefon er vert, de andre blir med.'), style: TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
      ]);
}

/// A round picture button: tap to pick a photo, take one, or remove it.
class _PhotoButton extends StatelessWidget {
  final String? photo;
  final String name;
  final Color color;
  final double size;
  final ValueChanged<String?> onChanged;
  /// The player's own picture: shows the Plus sparkle when they have Plus.
  final bool mine;
  const _PhotoButton({required this.photo, required this.name, required this.color, required this.onChanged, this.size = 40, this.mine = false});

  bool get _hasCamera => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _choose(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: Text(tr('Choose a photo', 'Velg et bilde')),
            subtitle: Text(Plus.instance.owned
                ? tr('GIFs stay animated with Plus', 'GIF-er beveger seg med Plus')
                : tr('Animated GIFs come with Plus', 'Animerte GIF-er følger med Plus')),
            onTap: () => Navigator.pop(context, 'pick'),
          ),
          if (_hasCamera)
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: Text(tr('Take a photo', 'Ta et bilde')),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
          if (photo != null)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(tr('Remove picture', 'Fjern bildet')),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
        ]),
      ),
    );
    if (choice == null) return;
    if (choice == 'remove') return onChanged(null);
    if (!context.mounted) return;
    final picked = await pickPhoto(context, camera: choice == 'camera', allowGif: Plus.instance.owned);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = photo == null ? null : _decode(photo!);
    return Tooltip(
      message: tr('Player picture', 'Spillerbilde'),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _choose(context),
        child: Stack(clipBehavior: Clip.none, children: [
          PlayerAvatar(name.trim().isEmpty ? '?' : name.trim(), color, size: size, photo: bytes, plusOverride: mine && Plus.instance.owned),
          if (bytes == null)
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: Icon(Icons.add_a_photo, size: size * 0.32, color: Palette.inkSoft),
              ),
            ),
        ]),
      ),
    );
  }

  static final _cache = <String, Uint8List>{};
  static Uint8List? _decode(String data) {
    try {
      return _cache.putIfAbsent(data, () => base64Decode(data));
    } catch (_) {
      return null;
    }
  }
}

/// A dot with a ring pulsing out of it: "searching nearby".
class _RadarDot extends StatefulWidget {
  const _RadarDot();

  @override
  State<_RadarDot> createState() => _RadarDotState();
}

class _RadarDotState extends State<_RadarDot> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 18,
        height: 18,
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, _) => Stack(alignment: Alignment.center, children: [
            Container(
              width: 6 + 12 * _a.value,
              height: 6 + 12 * _a.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Palette.accent.withValues(alpha: 1 - _a.value), width: 2),
              ),
            ),
            Container(width: 7, height: 7, decoration: const BoxDecoration(color: Palette.accent, shape: BoxShape.circle)),
          ]),
        ),
      );
}

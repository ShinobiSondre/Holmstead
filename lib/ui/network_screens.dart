import 'package:flutter/foundation.dart';
import 'golden_valley_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../net/profile_file.dart';
import '../net/saved_games.dart';
import '../net/session.dart';
import '../net/online_transport.dart';
import '../net/transport.dart';
import 'game_screen.dart';
import '../net/friends.dart';
import 'friends_screen.dart';
import '../engine/settings.dart';
import '../engine/bot.dart';
import 'game_controller.dart';
import 'how_to_play.dart';
import 'lobby_widgets.dart';
import 'palette.dart';
import 'social.dart';
import 'panels.dart';
import 'photos.dart';
import 'i18n.dart';

/// Shared look for the lobby screens: ocean background, one centered card.
class _LobbyScaffold extends StatelessWidget {
  final String title;
  final Widget child;
  const _LobbyScaffold({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          backgroundColor: GoldenValleyUi.enabled(context) ? GoldenValleyUi.walnut : Palette.oceanTop,
          foregroundColor: Colors.white,
          actions: const [HowToPlayButton()],
        ),
        body: Container(
          decoration: BoxDecoration(
            image: GoldenValleyUi.enabled(context) ? const DecorationImage(
              image: AssetImage('${GoldenValleyUi.path}/lobby.jpg'), fit: BoxFit.cover,
              colorFilter: ColorFilter.mode(Color(0x33000000), BlendMode.srcOver),
            ) : null,
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Palette.oceanTop, Palette.oceanBottom],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Material(
                    color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.parchment : Palette.panel,
                    borderRadius: BorderRadius.circular(14),
                    elevation: 4,
                    child: Padding(padding: const EdgeInsets.all(18), child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

Widget _seatRow(String name, Color color, {String? note, bool faded = false}) => Opacity(
      opacity: faded ? 0.45 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          PlayerAvatar(name, color, size: 42),
          const SizedBox(width: 10),
          Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          if (note != null) Text(note, style: const TextStyle(color: Palette.inkSoft)),
        ]),
      ),
    );

Widget _problem(String text, {VoidCallback? onRetry}) => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        const Icon(Icons.error_outline, color: Palette.tokenRed),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
        if (onRetry != null) TextButton(onPressed: onRetry, child: Text(tr('Try again', 'Prøv igjen'))),
      ]),
    );

String get _bluetoothHint => tr('On a plane: turn on airplane mode, then switch Bluetooth back on. Keep the app open on both phones while you play.', 'På fly: slå på flymodus, og slå så Bluetooth på igjen. Hold appen åpen på alle telefonene mens dere spiller.');

// --- Host ---------------------------------------------------------------------

class HostLobbyScreen extends StatefulWidget {
  final String name;
  final bool tracker;
  final HostLink Function() createLink;

  /// The settings picked last time, to start from.
  final GameSettings settings;

  /// The host's picture, if they picked one.
  final String? photo;
  const HostLobbyScreen(
      {super.key,
      required this.name,
      required this.tracker,
      required this.createLink,
      this.settings = const GameSettings(),
      this.photo});

  @override
  State<HostLobbyScreen> createState() => _HostLobbyScreenState();
}

class _HostLobbyScreenState extends State<HostLobbyScreen> {
  late HostSession _session;
  bool _handedOff = false;

  @override
  void initState() {
    super.initState();
    _openSession();
  }

  void _openSession() {
    final session =
        HostSession(widget.createLink(),
            hostName: widget.name, tracker: widget.tracker, settings: widget.settings, hostPhoto: widget.photo);
    _session = session;
    session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => session.open());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    _session.removeListener(_changed);
    await _session.close();
    setState(_openSession);
  }

  void _start() {
    final link = _session.link;
    if (link is OnlineHostLink) link.markStarted();
    final controller = _session.start();
    _handedOff = true;
    _session.removeListener(_changed);
    final session = _session;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => GameScreen(
        controller: controller,
        leaveStyle: LeaveStyle.host,
        onLeave: (endForAll) => session.close(pause: !endForAll),
      ),
    ));
  }

  @override
  void dispose() {
    if (!_handedOff) {
      _session.removeListener(_changed);
      _session.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seats = _session.seats;
    final ready = seats.length >= 2 && _session.error == null;
    final online = _session.link is OnlineHostLink ? _session.link as OnlineHostLink : null;
    return _LobbyScaffold(
      title: online != null ? tr('Host an online game', 'Vær vert for et spill på nett') : tr('Host a game', 'Vær vert for et spill'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (online != null) ...[
          _OnlineCode(online.code, error: _session.error, onRetry: _retry),
          const SizedBox(height: 8),
          ValueListenableBuilder<String?>(
            valueListenable: online.code,
            builder: (context, code, _) => Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: code == null ? null : () => showFriends(context, inviteRoom: code),
                  icon: const Icon(Icons.group_add),
                  label: FittedBox(child: Text(tr('Invite friends', 'Inviter venner'), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: code == null
                      ? null
                      : () => Social.share(
                          context,
                          tr('Join my Holmstead game! Open the app, tap Join with code and type $code. No app yet? ${Social.storeLink}',
                              'Bli med i Holmstead-spillet mitt! Åpne appen, trykk Bli med med kode og skriv $code. Har du ikke appen? ${Social.storeLink}')),
                  icon: const Icon(Icons.share),
                  label: FittedBox(child: Text(tr('Share code', 'Del koden'), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
            ]),
          ),
        ]
        else
        Row(children: [
          const Icon(Icons.bluetooth_audio, color: Palette.oceanBottom, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _session.error == null ? tr('Your game "${widget.name}" is visible nearby', 'Spillet ditt «${widget.name}» er synlig i nærheten') : tr('Bluetooth is not ready', 'Bluetooth er ikke klart'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
          ),
        ]),
        if (_session.error != null && online == null) _problem(_session.error!, onRetry: _retry),
        const SizedBox(height: 6),
        Text(
            online != null
                ? tr('The others open Holmstead, tap Join with code and type this code. They can be anywhere.', 'De andre åpner Holmstead, trykker Bli med med kode og skriver inn denne koden. De kan være hvor som helst.')
                : tr('On the other phone, open Holmstead and tap Join.', 'Åpne Holmstead på den andre telefonen og trykk Bli med.'),
            style: TextStyle(color: Palette.inkSoft)),
        const Divider(height: 26),
        Text(tr('Players (${seats.length}/$maxPlayers)', 'Spillere (${seats.length}/$maxPlayers)'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        for (var i = 0; i < seats.length; i++)
          seats[i].isBot
              ? Row(children: [
                  Expanded(child: _seatRow(seats[i].name, Palette.playerChoices[seats[i].color], note: tr('computer', 'datamaskin'))),
                  IconButton(
                    tooltip: tr('Remove', 'Fjern'),
                    onPressed: () => _session.removeBot(i),
                    icon: const Icon(Icons.close, color: Palette.inkSoft),
                  ),
                ])
              : _seatRow(seats[i].name, Palette.playerChoices[seats[i].color], note: i == 0 ? tr('you, host', 'deg, vert') : tr('joined', 'med')),
        if (seats.length < maxPlayers)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _session.addBot,
              icon: const Icon(Icons.smart_toy),
              label: Text(tr('Add a computer player', 'Legg til en datamaskin')),
            ),
          ),
        if (seats.any((x) => x.isBot)) const BotLevelPicker(),
        if (seats.length < maxPlayers)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              const SizedBox(width: 30, height: 30, child: Padding(
                padding: EdgeInsets.all(6),
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )),
              const SizedBox(width: 10),
              Expanded(
                child: Text(seats.length < 2 ? tr('Waiting for another phone...', 'Venter på en annen telefon...') : tr('More can join, or start now', 'Flere kan bli med, eller start nå'),
                    style: const TextStyle(color: Palette.inkSoft)),
              ),
            ]),
          ),
        const Divider(height: 26),
        Text(tr('Your color', 'Fargen din'), style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ColorPicker(
          selected: seats[0].color,
          taken: {for (final s in seats.skip(1)) s.color},
          onPick: (c) => _session.pickColor(0, c),
        ),
        const Divider(height: 26),
        Text(tr('Game settings', 'Spillinnstillinger'), style: TextStyle(fontWeight: FontWeight.w800)),
        SettingsEditor(
          value: _session.settings,
          onChanged: (v) {
            _session.changeSettings(v);
            SavedGames.remember({'settings': v.toJson()});
            // Kept with the name and picture, for next time this phone hosts.
            ProfileFile.update({'hostSettings': v.toJson()});
          },
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Palette.accent),
            onPressed: ready ? _start : null,
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Start game', 'Start spillet'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 12),
        Text(online != null ? _onlineHint : _bluetoothHint, style: TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
      ]),
    );
  }
}

String get _onlineHint => tr('Keep Holmstead open on your phone while you play: your phone runs the game for everyone.', 'Hold Holmstead åpen på telefonen mens dere spiller: telefonen din kjører spillet for alle.');

/// The online room code, big, with a copy button.
class _OnlineCode extends StatelessWidget {
  final ValueListenable<String?> code;
  final String? error;
  final VoidCallback onRetry;
  const _OnlineCode(this.code, {this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: code,
        builder: (context, c, _) {
          if (error != null && c == null) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr("Couldn't open the online game", 'Klarte ikke å åpne spillet på nett'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 6),
              Text(error!, style: const TextStyle(color: Palette.tokenRed)),
              TextButton(onPressed: onRetry, child: Text(tr('Try again', 'Prøv igjen'))),
            ]);
          }
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Palette.accent, width: 2)),
            child: Column(children: [
              Text(tr('Game code', 'Spillkode'), style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.inkSoft)),
              const SizedBox(height: 4),
              c == null
                  ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      SelectableText(c, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 8)),
                      IconButton(
                        tooltip: tr('Copy', 'Kopier'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: c));
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Code copied. Send it to your friends!', 'Koden er kopiert. Send den til vennene dine!'))));
                        },
                        icon: const Icon(Icons.copy),
                      ),
                    ]),
            ]),
          );
        },
      );
}

// --- Join ---------------------------------------------------------------------

class JoinScreen extends StatefulWidget {
  final String name;
  final ClientLink Function() createLink;

  /// Joins this game by itself as soon as it shows up: rejoining.
  final String? autoJoin;

  /// This player's picture, if they picked one.
  final String? photo;
  /// Online: the room code being joined (shown while looking it up).
  final String? onlineCode;

  /// [autoJoin] value that joins the first game found (online codes).
  static const joinFirst = '\u0000first';

  const JoinScreen({super.key, required this.name, required this.createLink, this.autoJoin, this.photo, this.onlineCode});

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  ClientSession? _ready;
  bool _handedOff = false;
  bool _disposed = false;

  /// The game this phone last played in, so it can be offered as a rejoin.
  String? _lastGame;

  ClientSession get _session => _ready!;

  @override
  void initState() {
    super.initState();
    _open();
  }

  /// The phone's saved identity lets a host hand back its old seat.
  Future<void> _open() async {
    String? token, last;
    try {
      token = await SavedGames.playerToken();
      last = await SavedGames.lastJoined();
    } catch (_) {
      // Without a saved identity the phone can still join; it just can't
      // reclaim an old seat.
    }
    if (_disposed) return;
    final session = ClientSession(widget.createLink(),
        name: widget.name, token: token, photo: widget.photo, friendCode: Friends.instance.code, friendKey: Friends.instance.key);
    PhotoBook.instance.put(widget.name, widget.photo);
    session.addListener(_changed);
    setState(() {
      _ready = session;
      _lastGame = last;
    });
    // Start after the next frame: the scan notifies listeners right away.
    WidgetsBinding.instance.addPostFrameCallback((_) => session.scan());
  }

  bool _autoJoined = false;

  ClientStage? _lastStage;

  void _changed() {
    if (!mounted) return;
    // Back to searching (the connection dropped): join again when found.
    if (_session.stage == ClientStage.scanning && _lastStage != null && _lastStage != ClientStage.scanning) _autoJoined = false;
    _lastStage = _session.stage;
    final want = widget.autoJoin;
    if (want != null && !_autoJoined && _session.stage == ClientStage.scanning) {
      final game = want == JoinScreen.joinFirst ? _session.found.firstOrNull : _session.found.where((g) => g.name == want).firstOrNull;
      if (game != null) {
        _autoJoined = true;
        _session.join(game);
      }
    }
    if (_session.stage == ClientStage.playing && !_handedOff) {
      _handedOff = true;
      _session.removeListener(_changed);
      final session = _session;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => GameScreen(
          controller: session.controller!,
          leaveStyle: LeaveStyle.joined,
          onLeave: (_) => session.close(),
          inviteRoom: session.onServer ? widget.onlineCode : null,
        ),
      ));
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _disposed = true;
    final s = _ready;
    if (!_handedOff && s != null) {
      s.removeListener(_changed);
      s.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _ready;
    if (s == null) return _LobbyScaffold(title: tr('Join a game', 'Bli med i et spill'), child: _busy(tr('Getting ready...', 'Gjør klar...')));
    return _LobbyScaffold(
      title: tr('Join a game', 'Bli med i et spill'),
      child: switch (s.stage) {
        ClientStage.scanning => _scanning(s),
        ClientStage.connecting || ClientStage.reconnecting => _busy(tr('Connecting to "${s.joined?.name}"...', 'Kobler til «${s.joined?.name}»...')),
        ClientStage.lobby => _lobby(s),
        ClientStage.playing => _busy(tr('Starting...', 'Starter...')),
        ClientStage.ended => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _problem(s.message ?? tr('The game ended.', 'Spillet er over.')),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Back', 'Tilbake'))),
          ]),
      },
    );
  }

  Widget _busy(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 14),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _scanning(ClientSession s) => widget.onlineCode != null
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _busy(tr('Looking for game ${widget.onlineCode}...', 'Ser etter spill ${widget.onlineCode}...')),
          Text(tr('Check the code with the host. The game shows up as soon as the host is online.', 'Sjekk koden med verten. Spillet dukker opp så snart verten er på nett.'),
              textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
          if (s.message != null) _problem(s.message!, onRetry: s.scan),
        ])
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 12),
          Expanded(
            child: Text(tr('Looking for games nearby...', 'Ser etter spill i nærheten...'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(tr('On the other phone, tap Host first.', 'Trykk Vert på den andre telefonen først.'), style: TextStyle(color: Palette.inkSoft)),
        if (s.message != null) _problem(s.message!, onRetry: s.scan),
        const SizedBox(height: 12),
        if (s.found.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(tr('No games found yet', 'Ingen spill funnet ennå'), textAlign: TextAlign.center, style: TextStyle(color: Palette.inkSoft)),
          ),
        for (final g in s.found)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              tileColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: const Icon(Icons.hexagon, color: Palette.oceanBottom, size: 32),
              title: Text(g.name, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(g.name == _lastGame ? tr('Your game - tap to rejoin', 'Spillet ditt - trykk for å bli med igjen') : tr('Tap to join', 'Trykk for å bli med')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => s.join(g),
            ),
          ),
        const SizedBox(height: 8),
        Text(_bluetoothHint, style: TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
      ]);

  late final _code = ValueNotifier<String?>(widget.onlineCode);

  Widget _lobby(ClientSession s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s.onServer && widget.onlineCode != null) ...[
          _OnlineCode(_code, onRetry: () {}),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showFriends(context, inviteRoom: widget.onlineCode),
                icon: const Icon(Icons.group_add),
                label: FittedBox(child: Text(tr('Invite friends', 'Inviter venner'), style: const TextStyle(fontWeight: FontWeight.w800))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Social.share(
                    context,
                    tr('Join my Holmstead game! Open the app, tap Join with code and type ${widget.onlineCode}. No app yet? ${Social.storeLink}',
                        'Bli med i Holmstead-spillet mitt! Åpne appen, trykk Bli med med kode og skriv ${widget.onlineCode}. Har du ikke appen? ${Social.storeLink}')),
                icon: const Icon(Icons.share),
                label: FittedBox(child: Text(tr('Share code', 'Del koden'), style: const TextStyle(fontWeight: FontWeight.w800))),
              ),
            ),
          ]),
          const SizedBox(height: 14),
        ],
        Text(tr('Joined "${s.joined?.name}"', 'Med i «${s.joined?.name}»'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 4),
        Text(
            s.isOwner
                ? tr('Add computer players if you like, and start when everyone is here. Nobody has to keep the app open while playing: you get a notification when it is your turn.',
                    'Legg til datamaskinspillere om du vil, og start når alle er her. Ingen må ha appen åpen mens dere spiller: du får et varsel når det er din tur.')
                : tr('Waiting for the host to start the game...', 'Venter på at verten starter spillet...'),
            style: TextStyle(color: Palette.inkSoft)),
        const Divider(height: 26),
        for (var i = 0; i < s.lobby.length; i++)
          Row(children: [
            Expanded(
              child: _seatRow(s.lobby[i], Palette.playerChoices[i < s.lobbyColors.length ? s.lobbyColors[i] : i],
                  note: i == s.seat
                      ? tr('you', 'deg')
                      : s.lobbyBots.contains(i)
                          ? tr('computer', 'datamaskin')
                          : (i == (s.owner ?? 0) ? tr('host', 'vert') : null)),
            ),
            if (s.isOwner && s.lobbyBots.contains(i))
              IconButton(
                tooltip: tr('Remove', 'Fjern'),
                onPressed: () => s.removeBot(i),
                icon: const Icon(Icons.close, color: Palette.inkSoft),
              ),
          ]),
        if (s.isOwner && s.lobby.length < maxPlayers)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: s.addBot,
              icon: const Icon(Icons.smart_toy),
              label: Text(tr('Add a computer player', 'Legg til en datamaskinspiller')),
            ),
          ),
        if (s.isOwner && s.lobbyBots.isNotEmpty) const BotLevelPicker(),
        if (s.isOwner) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Palette.accent),
              onPressed: s.lobby.length >= 2 ? s.begin : null,
              icon: const Icon(Icons.play_arrow),
              label: Text(
                  s.lobby.length >= 2 ? tr('Start the game', 'Start spillet') : tr('Waiting for another player...', 'Venter på en spiller til...'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
          ),
        ],
        if (s.onServer && s.joined != null) ...[
          const Divider(height: 26),
          OnlineFriends(room: s.joined!.id, always: true),
        ],
        if (s.seat != null && s.seat! < s.lobbyColors.length) ...[
          const Divider(height: 26),
          Text(tr('Your color', 'Fargen din'), style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ColorPicker(
            selected: s.lobbyColors[s.seat!],
            taken: {for (var i = 0; i < s.lobbyColors.length; i++) if (i != s.seat) s.lobbyColors[i]},
            onPick: s.pickColor,
          ),
        ],
        const Divider(height: 26),
        Text(s.isOwner ? tr('Game settings', 'Spillinnstillinger') : tr('Game settings (the host picks these)', 'Spillinnstillinger (verten velger)'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        SettingsEditor(
          value: s.settings,
          onChanged: s.isOwner
              ? (v) {
                  s.changeSettings(v);
                  SavedGames.remember({'settings': v.toJson()});
                  // Kept with the name and picture, for next time this phone hosts.
                  ProfileFile.update({'hostSettings': v.toJson()});
                }
              : null,
        ),
      ]);
}

/// Noob / Medium / Expert for the computer players (remembered; the phone
/// that runs the bots decides how they play).
class BotLevelPicker extends StatefulWidget {
  const BotLevelPicker({super.key});

  @override
  State<BotLevelPicker> createState() => _BotLevelPickerState();
}

class _BotLevelPickerState extends State<BotLevelPicker> {
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 8, bottom: 4),
        child: Row(children: [
          Text(tr('Level', 'Nivå'), style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Flexible(
            child: SegmentedButton<BotLevel>(
              key: const ValueKey('lobby-bot-level'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [for (final l in BotLevel.values) ButtonSegment(value: l, label: Text(botLevelName(l)))],
              selected: {GameController.botLevel},
              onSelectionChanged: (v) {
                setState(() => GameController.botLevel = v.first);
                SavedGames.setFlags({'botLevel': v.first.name});
              },
            ),
          ),
        ]),
      );
}

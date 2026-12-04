import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'golden_valley_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../net/friends.dart';
import '../net/push.dart';
import '../net/game_turns.dart';
import '../net/saved_games.dart';
import '../engine/settings.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../engine/events.dart';
import '../engine/game.dart';
import '../engine/board.dart';
import '../engine/types.dart';
import 'board_view.dart';
import 'chat.dart';
import 'dialogs.dart';
import 'fx_layer.dart';
import 'game_controller.dart';
import 'game_layout.dart';
import 'hand_bar.dart';
import 'switch_voyage.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'knights_ui.dart';
import 'how_to_play.dart';
import 'palette.dart';
import 'panels.dart';
import 'pieces.dart';
import 'recap.dart';
import '../net/profile_file.dart';
import 'placement_help.dart';
import 'plus_screen.dart';
import 'sounds.dart';
import 'splash_layer.dart';
import 'stats.dart';
import 'friends_screen.dart';
import 'i18n.dart';

/// Who is leaving decides what leaving means.
enum LeaveStyle {
  /// Pass and play: the game is saved and can be continued.
  local,

  /// A joining phone: its seat is kept and it can rejoin.
  joined,

  /// The host: pause (others wait, resume later) or end it for everyone.
  host,
}

/// Starts another online game with [settings] and invites the friends with
/// these codes (set by the home screen, which knows how to make games).
Future<void> Function(GameSettings settings, List<String> invite)? startGameWith;

class GameScreen extends StatefulWidget {
  final GameController controller;
  final LeaveStyle leaveStyle;

  /// Disconnects from the other phones when this screen closes. [endForAll]
  /// is true when the host chose to end the game instead of pausing it.
  final Future<void> Function(bool endForAll)? onLeave;

  /// An online game's room code: shows a button to invite friends (back) in.
  final String? inviteRoom;

  const GameScreen({super.key, required this.controller, this.leaveStyle = LeaveStyle.local, this.onLeave, this.inviteRoom});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  int _seenError = 0;

  /// Each player's box, so cards and emojis know where to fly.
  final _panelKeys = List.generate(Rules.maxPlayers, (_) => GlobalKey());

  final _bankKey = GlobalKey();

  Rect? _bankRect() {
    final box = _bankKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Rect? _panelRect(int p) {
    if (p < 0 || p >= _panelKeys.length) return null;
    final box = _panelKeys[p].currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  GameController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChange);
    _fullBoard.addListener(_onFullBoard);
    if (widget.inviteRoom != null) {
      Push.onOtherGame = _otherGameNews;
      GameTurns.instance.watch(widget.inviteRoom);
    }
    GameLayout.instance.addListener(_relayout);
    // A sleeping phone drops its Bluetooth connection, so keep the screen on.
    WakelockPlus.enable().catchError((_) {});
    // Arrived here by switching games: the boat can land.
    if (SwitchVoyage.active) WidgetsBinding.instance.addPostFrameCallback((_) => SwitchVoyage.arrived());
  }

  @override
  void dispose() {
    if (Push.onOtherGame == _otherGameNews) Push.onOtherGame = null;
    if (widget.inviteRoom != null) GameTurns.instance.stop(widget.inviteRoom);
    _boardZoomed.dispose();
    GameLayout.instance.removeListener(_relayout);
    _dragging.dispose();
    if (_fullBoard.value) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge).catchError((_) {});
    _fullBoard.dispose();
    c.removeListener(_onChange);
    WakelockPlus.disable().catchError((_) {});
    widget.onLeave?.call(_endForAll);
    super.dispose();
  }

  bool _endForAll = false;
  bool _leaving = false;

  Future<void> _confirmLeave() async {
    if (c.game.phase == Phase.gameOver) {
      _leave(endForAll: true);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) {
        final (text, actions) = switch (widget.leaveStyle) {
          LeaveStyle.local => (
              tr('Your game is saved. Continue it any time from the start screen.', 'Spillet er lagret. Fortsett når du vil fra startskjermen.'),
              <Widget>[FilledButton(onPressed: () => Navigator.pop(context, 'leave'), child: Text(tr('Save & leave', 'Lagre og gå ut')))],
            ),
          LeaveStyle.joined => (
              tr('Your seat is kept. Tap Join on the start screen to rejoin the game.', 'Plassen din blir holdt av. Trykk Bli med på startskjermen for å komme tilbake.'),
              <Widget>[FilledButton(onPressed: () => Navigator.pop(context, 'leave'), child: Text(tr('Leave', 'Gå ut')))],
            ),
          LeaveStyle.host => (
              tr('Pause: the game is saved and the others wait. Tap "Resume hosted game" on the start screen to carry on, and their phones reconnect by themselves.', 'Pause: spillet lagres og de andre venter. Trykk «Fortsett spillet du var vert for» på startskjermen, så kobler telefonene deres seg til av seg selv.'),
              <Widget>[
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Palette.tokenRed),
                  onPressed: () => Navigator.pop(context, 'end'),
                  child: Text(tr('End for everyone', 'Avslutt for alle')),
                ),
                FilledButton(onPressed: () => Navigator.pop(context, 'leave'), child: Text(tr('Pause & leave', 'Pause og gå ut'))),
              ],
            ),
        };
        return AlertDialog(
          title: Text(tr('Leave the game?', 'Gå ut av spillet?')),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Stay', 'Bli'))),
            ...actions,
          ],
        );
      },
    );
    if (choice == null || !mounted) return;
    _leave(endForAll: choice == 'end');
  }

  // --- Several online games at once -------------------------------------------

  /// News from another online game (your turn there, a message): the
  /// switch games button lights up (no bar over the cards).
  void _otherGameNews(String room, String title, String body) {
    // No bar over the cards: the switch games button lights up instead.
    if (!mounted || room == widget.inviteRoom) return;
    GameTurns.instance.check();
  }


  /// The whole game screen, to take a picture of it when switching games.
  final _shotKey = GlobalKey();

  /// Off to another online game: a picture of this one shrinks away, the
  /// longship sails across, and the other game comes up.
  void _switchTo(String code, String name) {
    ui.Image? shot;
    try {
      final box = _shotKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      shot = box?.toImageSync(pixelRatio: 1);
    } catch (_) {}
    final me = c.localSeat;
    SwitchVoyage.start(context, from: shot, to: name, color: c.colorOf(me ?? c.game.currentPlayer));
    Friends.onJoin?.call(code);
  }

  /// Switch games, beside the main button (online games only).
  Widget? _switchGames({bool small = false}) =>
      widget.inviteRoom == null ? null : _SwitchGamesButton(onPressed: _showMyGames, size: small ? 38 : 48);

  /// Chat (with emoji at the top), in the row above the cards. Games on
  /// one phone have no chat: the button sends an emoji.
  List<Widget> _barButtons() => [
        BarButton(
          icon: c.hasChat ? Icons.chat_bubble : Icons.emoji_emotions,
          tooltip: c.hasChat ? tr('Chat and emoji', 'Chat og emoji') : tr('Send an emoji', 'Send en emoji'),
          badge: c.hasChat ? c.unreadChat : 0,
          color: c.hasChat ? Palette.accent : Palette.gold,
          onTap: () => c.hasChat ? showChat(context, c) : showEmojiPicker(context, c),
        ),
      ];

  /// The other online games this phone is in, to switch to, and a button
  /// to start another game with the same people.
  Future<void> _showMyGames() async {
    final here = widget.inviteRoom;
    final turns = GameTurns.instance;
    turns.check();
    final others = [for (final g in await SavedGames.joinedOnlineGames()) if (g.code != here) g]
      // Games waiting for you first.
      ..sort((a, b) => (turns.isYourTurn(b.code) ? 1 : 0) - (turns.isYourTurn(a.code) ? 1 : 0));
    if (!mounted) return;
    final me = c.localSeat;
    final people = [for (var p = 0; p < c.game.playerCount; p++) if (p != me) c.nameOf(p)];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Palette.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 14, 12, 12), children: [
            Row(children: [
              const Icon(Icons.hive, color: Palette.accent),
              const SizedBox(width: 8),
              Text(tr('Switch games', 'Bytt spill'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            ]),
            const SizedBox(height: 4),
            Text(
                tr('You can be in several games at once. Your seat here is kept while you play another, and you get a notification when it is your turn.',
                    'Du kan være med i flere spill samtidig. Plassen din her blir holdt mens du spiller et annet, og du får varsel når det er din tur.'),
                style: const TextStyle(color: Palette.inkSoft)),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                key: const ValueKey('new-game-same-people'),
                leading: const Icon(Icons.add_circle, color: Palette.accent, size: 32),
                title: Text(tr('Start another game with these players', 'Start et nytt spill med disse spillerne'),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(people.join(', ')),
                onTap: () {
                  Navigator.pop(sheet);
                  _newGameWithSamePeople();
                },
              ),
            ),
            if (others.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(tr('Your other games', 'De andre spillene dine'), style: const TextStyle(fontWeight: FontWeight.w900)),
              for (final g in others)
                _RoomCard(
                  game: g,
                  info: turns.info[g.code],
                  yourTurn: turns.isYourTurn(g.code),
                  onGo: () {
                    Navigator.pop(sheet);
                    _switchTo(g.code, g.name);
                  },
                ),
            ],
          ]),
        ),
      ),
    );
  }

  /// A new online game with the same settings, and invites to the other
  /// players who are your friends; this game keeps going.
  void _newGameWithSamePeople() {
    final me = c.localSeat;
    final names = {for (var p = 0; p < c.game.playerCount; p++) if (p != me) c.nameOf(p).trim().toLowerCase()};
    final invite = [for (final f in Friends.instance.friends) if (names.contains(f.name.trim().toLowerCase())) f.code];
    final start = startGameWith;
    if (start == null) return;
    start(c.game.settings, invite);
  }

  void _leave({required bool endForAll}) {
    _endForAll = endForAll;
    _leaving = true;
    Navigator.of(context).pop();
  }

  void _onChange() {
    if (c.game.phase == Phase.gameOver && !c.recorded) {
      c.recorded = true;
      _record();
    }
    if (c.infoSerial != _seenError) {
      _seenError = c.infoSerial;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(c.lastInfo ?? ''), duration: const Duration(seconds: 2)));
    }
  }

  /// Adds the finished game to the player's record on this phone: the seat
  /// this phone plays, or in pass and play the seat with the phone's name.
  Future<void> _record() async {
    try {
      var me = c.localSeat;
      if (me == null) {
        final profile = await ProfileFile.load();
        final name = (profile?['me'] as String?)?.trim();
        if (name == null || name.isEmpty) return;
        final seat = [for (var p = 0; p < c.game.playerCount; p++) p].where((p) => c.nameOf(p) == name);
        if (seat.isEmpty) return;
        me = seat.first;
      }
      // The ranking counts games played with other people on their own phones.
      if (c.isNetworked && c.game.playerCount - c.bots.length >= 2) {
        Friends.instance.reportResult(c.game.winner == me);
      }
      final fresh = await recordGame(c, me);
      if (!mounted || fresh.isEmpty) return;
      setState(() => c.earnedBadges = [for (final b in fresh) b.id]);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
      body: RepaintBoundary(
        key: _shotKey,
        child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final overlay = phaseOverlay(c, onNewGame: () => _leave(endForAll: true));
          return Stack(children: [
              // The sea fills the whole screen, top to bottom.
              const Positioned.fill(child: OceanBackdrop()),
              SafeArea(
                bottom: false,
                child: LayoutBuilder(builder: (context, box) {
                  // Full-board mode (double-tap the board): nothing but the board.
                  // Double-tap in your own layout: the side panels go, the
                  // players at the top and the cards at the bottom stay.
                  if (_fullBoard.value && GameLayout.instance.custom) return _dockLayout(box, sidesHidden: true);
                  if (_fullBoard.value) return _boardArea(full: true);
                  // The player's own layout: panels dragged to the sides, or tucked away.
                  if (GameLayout.instance.custom) return _dockLayout(box);
                  // Landscape (a laptop, a phone on its side, a fold opened
                  // sideways) gets the sidebar. Upright screens, from a fold's
                  // narrow cover screen to its nearly square inner screen, get
                  // the stacked layout, which gives the board the most room.
                  final wide = box.maxWidth > box.maxHeight * 1.05 && box.maxWidth >= 640;
                  if (wide) return _wideLayout(box);
                  // Small, nearly square screens (a Galaxy Z Flip's outer
                  // screen): slim player chips, the board, a compact hand.
                  if (box.maxHeight < 620) return _tinyLayout(box);
                  return _tallLayout(box);
                }),
              ),
              if (c.chatPopup case final line?)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 64, 12, 0),
                      child: Center(
                        child: GestureDetector(
                          onTap: () => showChat(context, c),
                          child: Material(color: Colors.transparent, child: ChatBubble(c, line)),
                        ),
                      ),
                    ),
                  ),
                ),
              // Each in its own layer, so a window opening doesn't make the
              // board and the flying cards repaint with it (and stutter).
              if (overlay != null) Positioned.fill(child: RepaintBoundary(child: overlay)),
              Positioned.fill(child: SplashLayer(controller: c)),
              Positioned.fill(child: RepaintBoundary(child: FxLayer(controller: c, panelRect: _panelRect, bankRect: _bankRect))),
              if (c.notice != null)
                Positioned(top: 0, left: 0, right: 0, child: SafeArea(child: _NoticeBanner(c.notice!))),
            ]);
        },
      )),
      ),
    );
  }

  /// Board left, sidebar right (bank, log, players), hand and actions along the bottom.
  /// On short screens (phones in landscape) the log shrinks to its latest line.
  Widget _wideLayout(BoxConstraints box) {
    // The sidebar stays narrow so the board and your hand get the room.
    final side = box.maxWidth >= 1300 ? 300.0 : (box.maxWidth >= 1000 ? 270.0 : 240.0);
    final short = box.maxHeight < 520;
    final players = [
      for (var p = 0; p < c.game.playerCount; p++)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: PlayerPanel(key: _panelKeys[p], controller: c, player: p, compact: short),
        ),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Column(children: [
          Expanded(child: _withTools(_boardArea())),
          HandBar(controller: c, stacked: !short && box.maxWidth - side < 760, sideTools: _sideTools, beside: _switchGames()),
        ]),
      ),
      SizedBox(
        width: side,
        // Clear of a taskbar or navigation bar along the bottom (a Galaxy Z
        // Fold's taskbar, say); the hand bar keeps clear of it on its own.
        child: SafeArea(
          top: false,
          left: false,
          child: Padding(
          padding: EdgeInsets.fromLTRB(14, short ? 4 : 8, 10, short ? 4 : 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FittedBox(fit: BoxFit.scaleDown, child: BankPanel(key: _bankKey, controller: c, cardWidth: short ? 18 : 24)),
            if (short) ...[
              Expanded(child: ListView(padding: EdgeInsets.zero, children: players)),
              const SizedBox(height: 4),
              _LatestEvent(c),
            ] else ...[
              const SizedBox(height: 8),
              Expanded(child: PanelBox(padding: EdgeInsets.zero, child: GameLog(controller: c))),
              const SizedBox(height: 2),
              ...players,
            ],
          ]),
        ),
        ),
      ),
    ]);
  }

  /// Phone held upright: players on top, board in the middle, hand at the bottom.
  Widget _tallLayout(BoxConstraints box) {
    final n = c.game.playerCount;
    // More player boxes per row on a wide upright screen (an open fold).
    final perRow = box.maxWidth >= 900 ? (n > 4 ? 3 : n) : (box.maxWidth >= 560 ? 3 : 2);
    final tileWidth = (box.maxWidth - 8 * 2 - 6 * (perRow - 1)) / perRow;
    // Wide enough to keep cards and buttons on one row, which leaves the board taller.
    // Knights games have many more buttons, so they keep the stacked bar.
    final roomy = box.maxWidth >= 900 && !c.game.isKnights;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (var p = 0; p < n; p++)
            SizedBox(width: tileWidth, child: PlayerPanel(key: _panelKeys[p], controller: c, player: p, compact: true)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
        child: FittedBox(fit: BoxFit.scaleDown, child: BankPanel(key: _bankKey, controller: c, cardWidth: 18)),
      ),
      if (GameLayout.instance.history == HistoryPlace.above) _historyBox(),
      Expanded(child: _withTools(_boardArea())),
      if (GameLayout.instance.history == HistoryPlace.below) _historyBox() else if (GameLayout.instance.history == HistoryPlace.line) _LatestEvent(c),
      HandBar(controller: c, stacked: !roomy, sideTools: _sideTools, beside: _switchGames()),
    ]);
  }

  /// The round buttons over the board. As many as fit are shown; on a narrow
  /// upright screen (a Galaxy Z Flip, say) the rest go in a "More" menu, so
  /// none are pushed off the edge.
  /// The round buttons (leave, stats, help...), as items for a row or column.
  List<_TopItem> _topItems() {
        final s = Sounds.instance;
        final help = PlacementHelp.instance.value;
        return <_TopItem>[
          _TopItem(
            rank: 0,
            button: IconButton(
              tooltip: tr('Leave the game', 'Gå ut av spillet'),
              color: Colors.white,
              onPressed: _confirmLeave,
              icon: const Icon(Icons.logout),
            ),
            entries: () => [(Icons.logout, tr('Leave the game', 'Gå ut av spillet'), _confirmLeave)],
          ),
          _TopItem(
            rank: 6,
            button: IconButton(
              tooltip: tr('Statistics', 'Statistikk'),
              color: Colors.white,
              onPressed: () => showStats(context, c),
              icon: const Icon(Icons.bar_chart),
            ),
            entries: () => [(Icons.bar_chart, tr('Statistics', 'Statistikk'), () => showStats(context, c))],
          ),
          _TopItem(
            rank: 7,
            button: HowToPlayButton(settings: c.game.settings, players: c.game.playerCount),
            entries: () => [
              (Icons.help_outline, tr('How to play', 'Slik spiller du'), () => showHowToPlay(context, settings: c.game.settings, players: c.game.playerCount))
            ],
          ),
          _TopItem(
            rank: 1,
            button: IconButton(
              tooltip: tr('Placement help: show the best spots', 'Plasseringshjelp: vis de beste stedene'),
              color: help ? Palette.gold : Colors.white,
              onPressed: () => setState(PlacementHelp.instance.toggle),
              icon: Icon(help ? Icons.lightbulb : Icons.lightbulb_outline),
            ),
            entries: () => [
              (help ? Icons.lightbulb : Icons.lightbulb_outline, help ? tr('Placement help off', 'Plasseringshjelp av') : tr('Placement help on', 'Plasseringshjelp på'),
                  () => setState(PlacementHelp.instance.toggle))
            ],
          ),
          if (widget.inviteRoom != null)
            _TopItem(
              rank: 2,
              button: IconButton(
                tooltip: tr('Invite friends back into this game', 'Inviter venner tilbake til spillet'),
                color: Colors.white,
                onPressed: () => showFriends(context, inviteRoom: widget.inviteRoom),
                icon: const Icon(Icons.group_add),
              ),
              entries: () => [(Icons.group_add, tr('Invite friends', 'Inviter venner'), () => showFriends(context, inviteRoom: widget.inviteRoom))],
            ),
          if (c.hasChat)
            _TopItem(
              rank: 2,
              button: IconButton(
                tooltip: tr('Chat', 'Chat'),
                color: Colors.white,
                onPressed: () => showChat(context, c),
                icon: Badge(
                  isLabelVisible: c.unreadChat > 0,
                  label: Text('${c.unreadChat}'),
                  child: const Icon(Icons.chat_bubble),
                ),
              ),
              entries: () => [(Icons.chat_bubble, c.unreadChat > 0 ? tr('Chat (${c.unreadChat} new)', 'Chat (${c.unreadChat} nye)') : tr('Chat', 'Chat'), () => showChat(context, c))],
            ),
          _TopItem(
            rank: 3,
            button: IconButton(
              tooltip: tr('Send an emoji', 'Send en emoji'),
              color: Colors.white,
              onPressed: () => showEmojiPicker(context, c),
              icon: const Icon(Icons.emoji_emotions),
            ),
            entries: () => [(Icons.emoji_emotions, tr('Send an emoji', 'Send en emoji'), () => showEmojiPicker(context, c))],
          ),
          _TopItem(
            rank: 5,
            button: IconButton(
              tooltip: tr('Skins: board theme and tiles', 'Utseende: bretttema og ruter'),
              color: Colors.white,
              onPressed: () => showSkins(context),
              icon: const Icon(Icons.palette),
            ),
            entries: () => [(Icons.palette, tr('Skins', 'Utseende'), () => showSkins(context))],
          ),
          _TopItem(
            rank: 8,
            button: IconButton(
              tooltip: tr('Layout: move the buttons and history', 'Oppsett: flytt knappene og historikken'),
              color: Colors.white,
              onPressed: () => showLayoutPicker(context),
              icon: const Icon(Icons.dashboard_customize),
            ),
            entries: () => [(Icons.dashboard_customize, tr('Layout', 'Oppsett'), () => showLayoutPicker(context))],
          ),
          // On the right: language, and one sound button.
          _TopItem(
            rank: 8,
            right: true,
            button: const _LanguageButton(),
            entries: () => [
              (Icons.translate, Language.instance.norwegian ? 'Language: English' : 'Språk: norsk',
                  () => Language.instance.set(Language.instance.norwegian ? Lang.en : Lang.no))
            ],
          ),
          _TopItem(
            rank: 4,
            right: true,
            button: const _SoundMenuButton(),
            entries: () => [
              (s.musicOn ? Icons.music_off : Icons.music_note, s.musicOn ? tr('Music off', 'Musikk av') : tr('Music on', 'Musikk på'), s.toggleMusic),
              if (s.musicOn && Sounds.playlist.length > 1) (Icons.skip_next, tr('Next song', 'Neste sang'), s.nextSong),
              (s.effectsOn ? Icons.volume_off : Icons.volume_up, s.effectsOn ? tr('Sounds off', 'Lyder av') : tr('Sounds on', 'Lyder på'), s.toggleEffects),
            ],
          ),
        ];
  }

  /// The round buttons in a column (docked at a side).
  Widget _menuColumn() => SizedBox(
        width: 58,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [for (final i in _topItems()) _RoundButton(child: i.button)]),
        ),
      );

  Widget _topButtons() => LayoutBuilder(builder: (context, box) {
        final items = _topItems();
        // Each round button takes 48 + 4 points.
        final room = (box.maxWidth / 52).floor();
        final ranked = [...items]..sort((a, b) => a.rank.compareTo(b.rank));
        final shown = items.length <= room ? items.toSet() : ranked.take(max(1, room - 1)).toSet();
        final folded = [for (final i in ranked) if (!shown.contains(i)) i];
        return Row(children: [
          for (final i in items)
            if (!i.right && shown.contains(i)) _RoundButton(child: i.button),
          const Spacer(),
          for (final i in items)
            if (i.right && shown.contains(i)) _RoundButton(child: i.button),
          if (folded.isNotEmpty)
            _RoundButton(
              child: PopupMenuButton<VoidCallback>(
                key: const ValueKey('more-buttons'),
                tooltip: tr('More', 'Mer'),
                icon: const Icon(Icons.more_vert, color: Colors.white),
                onSelected: (f) => f(),
                itemBuilder: (context) => [
                  for (final i in folded)
                    for (final (icon, label, action) in i.entries())
                      PopupMenuItem(value: action, child: ListTile(leading: Icon(icon), title: Text(label))),
                ],
              ),
            ),
        ]);
      });

  /// Tiny screens: a row of player chips (tap for the full boxes, the bank
  /// and the log), the board, and a compact hand.
  Widget _tinyLayout(BoxConstraints box) {
    final n = c.game.playerCount;
    return Column(children: [
      SizedBox(
        height: 44,
        child: Row(children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 3),
              children: [
                for (var p = 0; p < n; p++)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: GestureDetector(
                      onTap: _showTable,
                      child: PlayerPanel(key: _panelKeys[p], controller: c, player: p, mini: true),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: _RoundButton(
              child: IconButton(
                key: _bankKey,
                tooltip: tr('Bank, players and game log', 'Bank, spillere og spillogg'),
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                onPressed: _showTable,
                icon: const Icon(Icons.account_balance),
              ),
            ),
          ),
        ]),
      ),
      if (GameLayout.instance.history == HistoryPlace.above) _historyBox(height: 70),
      Expanded(child: _withTools(_boardArea(tiny: true))),
      if (GameLayout.instance.history == HistoryPlace.below) _historyBox(height: 70),
      HandBar(controller: c, compact: !_sideTools, sideTools: _sideTools, beside: _switchGames()),
    ]);
  }

  /// The bank, every player's full box and the game log, in a sheet.
  void _showTable() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Palette.panel,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        builder: (context) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
            child: AnimatedBuilder(
              animation: c,
              builder: (context, _) => ListView(padding: const EdgeInsets.all(10), shrinkWrap: true, children: [
                FittedBox(fit: BoxFit.scaleDown, child: BankPanel(controller: c, cardWidth: 18)),
                for (var p = 0; p < c.game.playerCount; p++)
                  Padding(padding: const EdgeInsets.only(top: 6), child: PlayerPanel(controller: c, player: p, compact: true)),
                const SizedBox(height: 8),
                SizedBox(height: 260, child: PanelBox(padding: EdgeInsets.zero, child: GameLog(controller: c))),
              ]),
            ),
          ),
        ),
      );

  /// Whether the board is zoomed in: the instruction then fades away.
  final _boardZoomed = ValueNotifier(false);

  /// The board fills the whole area. The buttons and the instruction float
  /// on top; the board leaves room for them when shown whole, and when zoomed
  /// in it reaches all the way to the top while the instruction fades out.
  // --- The player's own layout: drag panels to an edge, or tuck them away ---

  /// What's being dragged in layout editing, to light up the edges.
  final _dragging = ValueNotifier<Panel?>(null);

  Widget _dockLayout(BoxConstraints box, {bool sidesHidden = false}) {
    final l = GameLayout.instance;
    Widget side(Dock d) {
      if (sidesHidden && (d == Dock.left || d == Dock.right)) return const SizedBox.shrink();
      final panels = [for (final p in Panel.values) if (l.dockOf(p) == d) p];
      if (panels.isEmpty) return const SizedBox.shrink();
      final parts = [for (final p in panels) _dockPanel(p, d)];
      return d == Dock.top || d == Dock.bottom
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: parts)
          : Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: d == Dock.right ? parts.reversed.toList() : parts);
    }

    // The board fills the whole screen; the panels lie on top of it, and
    // the map is fitted into the space they leave free.
    // (Never more than most of the screen: the map always keeps some room.)
    double part(double v, double whole) => v.isFinite ? v.clamp(0.0, whole * 0.4) : 0.0;
    final ins = EdgeInsets.fromLTRB(
        part(_dockSizes[Dock.left]?.width ?? 0, box.maxWidth),
        part(_dockSizes[Dock.top]?.height ?? 0, box.maxHeight),
        part(_dockSizes[Dock.right]?.width ?? 0, box.maxWidth),
        part(_dockSizes[Dock.bottom]?.height ?? 0, box.maxHeight));
    Widget measured(Dock d) => _Measure(
          onSize: (size) {
            if (!mounted || _dockSizes[d] == size) return;
            setState(() => _dockSizes[d] = size);
          },
          child: side(d),
        );
    return Stack(children: [
      Positioned.fill(child: _boardArea(menu: false, dockInsets: ins)),
      Column(children: [
        measured(Dock.top),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            measured(Dock.left),
            const Expanded(child: SizedBox()),
            measured(Dock.right),
          ]),
        ),
        measured(Dock.bottom),
      ]),
      if (l.editing) Positioned.fill(child: _EditOverlay(dragging: _dragging)),
    ]);
  }

  /// How much room the panels at each edge take, measured after layout.
  final Map<Dock, Size> _dockSizes = {};

  /// One panel at its edge: itself, or a little tab when tucked away.
  Widget _dockPanel(Panel p, Dock d) {
    final l = GameLayout.instance;
    final across = d == Dock.top || d == Dock.bottom;
    if (l.isSmall(p) && !l.editing) return _PanelTab(panel: p, dock: d, onTap: () => l.toggleSmall(p));
    final Widget body = switch (p) {
      Panel.menu => across ? Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 2), child: _topButtons()) : _menuColumn(),
      Panel.info => across ? _infoRow() : _infoColumn(),
      Panel.history => across ? _historyRow() : _historyColumn(),
      Panel.tools => across ? ToolRow(controller: c, seeThrough: true) : Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ToolColumn(controller: c)),
      Panel.hand => HandBar(controller: c, sideTools: true, seeThrough: true, beside: _switchGames(small: true), topRow: _barButtons()),
    };
    if (!l.editing) return _withTuck(p, d, body);
    return _EditFrame(panel: p, dragging: _dragging, small: l.isSmall(p), child: body);
  }

  /// A panel with a little button on its inner side to tuck it away, so
  /// the layout editor isn't needed for that.
  Widget _withTuck(Panel p, Dock d, Widget body) {
    final across = d == Dock.top || d == Dock.bottom;
    final button = Tooltip(
      message: tr('Tuck away', 'Gjem bort'),
      child: Material(
        color: Colors.black.withValues(alpha: 0.35),
        shape: const CircleBorder(),
        child: InkWell(
          key: ValueKey('tuck-${p.name}'),
          customBorder: const CircleBorder(),
          onTap: () => GameLayout.instance.toggleSmall(p),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(
                switch (d) {
                  Dock.top => Icons.expand_less,
                  Dock.bottom => Icons.expand_more,
                  Dock.left => Icons.chevron_left,
                  Dock.right => Icons.chevron_right,
                },
                color: Colors.white,
                size: 18),
          ),
        ),
      ),
    );
    // At the top or bottom: a little tab in the middle of the edge that
    // faces the board, so the whole width is left for the panel.
    final tab = Material(
      color: Colors.black.withValues(alpha: 0.45),
      borderRadius: d == Dock.bottom
          ? const BorderRadius.vertical(top: Radius.circular(10))
          : const BorderRadius.vertical(bottom: Radius.circular(10)),
      child: InkWell(
        key: ValueKey('tuck-${p.name}'),
        onTap: () => GameLayout.instance.toggleSmall(p),
        child: SizedBox(
          width: 52,
          height: 20,
          child: Icon(d == Dock.bottom ? Icons.expand_more : Icons.expand_less, color: Colors.white, size: 18),
        ),
      ),
    );
    final Widget framed = across
        ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (d == Dock.bottom) Center(child: tab),
            body,
            if (d == Dock.top) Center(child: tab),
          ])
        : Column(mainAxisSize: MainAxisSize.max, children: [
            Expanded(child: body),
            Padding(padding: const EdgeInsets.only(bottom: 4, top: 2), child: button),
          ]);
    // Panels at the top or bottom lie straight on the map (their own bars
    // are see-through); those at the sides get a faint shade.
    if (p == Panel.info || across) return framed;
    return DecoratedBox(decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.18)), child: framed);
  }

  /// Bank, history and players, docked at a side.
  /// The width of a panel docked at a side.
  double get _sideWidth => min(250.0, MediaQuery.sizeOf(context).width * 0.4);

  /// The players as pictures (points and cards as badges): a narrow
  /// column at the side.
  Widget _infoColumn() => SafeArea(
        top: false,
        left: false,
        right: false,
        child: SizedBox(
          width: 80,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: Column(children: [
              for (var p = 0; p < c.game.playerCount; p++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PlayerPanel(key: _panelKeys[p], controller: c, player: p, avatarOnly: true),
                ),
            ]),
          ),
        ),
      );

  /// The game's history, docked at a side.
  Widget _historyColumn() => SizedBox(
        width: _sideWidth,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
          child: PanelBox(padding: EdgeInsets.zero, child: GameLog(controller: c)),
        ),
      );

  /// The history, docked at the top or bottom: a few lines.
  Widget _historyRow() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: SizedBox(
          height: min(120.0, MediaQuery.sizeOf(context).height * 0.16),
          child: PanelBox(padding: EdgeInsets.zero, child: GameLog(controller: c)),
        ),
      );



  /// Players, bank and the latest move, docked at the top or bottom.
  Widget _infoRow() => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
        // The players as pictures with their points and cards: one short row.
        child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (var p = 0; p < c.game.playerCount; p++) PlayerPanel(key: _panelKeys[p], controller: c, player: p, avatarOnly: true),
        ]),
      );

  /// The chosen layout puts the build buttons in a column at the side.
  bool get _sideTools => GameLayout.instance.toolbar != ToolbarPlace.bottom;

  /// The board with the build buttons beside it, if the layout says so.
  Widget _withTools(Widget board) {
    final t = GameLayout.instance.toolbar;
    if (t == ToolbarPlace.bottom) return board;
    final tools = Padding(
      padding: EdgeInsets.only(left: t == ToolbarPlace.left ? 6 : 0, right: t == ToolbarPlace.right ? 6 : 0),
      child: ToolColumn(controller: c),
    );
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (t == ToolbarPlace.left) tools,
      Expanded(child: board),
      if (t == ToolbarPlace.right) tools,
    ]);
  }

  /// The game's history in a box above or below the board (layout choice).
  Widget _historyBox({double height = 110}) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: SizedBox(height: height, child: PanelBox(padding: EdgeInsets.zero, child: GameLog(controller: c))),
      );

  /// Full-board mode: a double-tap on the board hides every button and panel
  /// (and the phone's status bar) and zooms in there; another brings them back.
  final _fullBoard = ValueNotifier(false);

  /// Keeps the one board (and its zoom) when the layout around it changes.
  final _boardKey = GlobalKey();

  void _relayout() {
    if (mounted) setState(() {});
  }

  void _onFullBoard() {
    SystemChrome.setEnabledSystemUIMode(_fullBoard.value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge).catchError((_) {});
    if (mounted) setState(() {});
  }

  Widget _boardArea({bool tiny = false, bool full = false, bool menu = true, EdgeInsets dockInsets = EdgeInsets.zero}) {
    // On tiny screens the instruction floats over the board's edge.
    final topRoom = full ? 8.0 : (!menu ? 48.0 : (tiny ? 56.0 : 100.0)) + (c.game.isKnights ? 52 : 0);
    final d = dockInsets;
    final board = Positioned.fill(
      // Its own layer: the board animates all the time, and windows and
      // panels over it shouldn't repaint with every frame.
      child: RepaintBoundary(
        child: BoardView(
            key: _boardKey,
            controller: c,
            fitInsets: d + EdgeInsets.only(top: topRoom - 8),
            zoomed: _boardZoomed,
            fullBoard: _fullBoard),
      ),
    );
    if (full) {
      return Stack(children: [
        board,
        // A moment's reminder of how to get everything back.
        Positioned(
          left: 0,
          right: 0,
          bottom: 24,
          child: IgnorePointer(
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 1, end: 0),
                duration: const Duration(milliseconds: 3200),
                curve: const Interval(0.6, 1),
                builder: (context, o, child) => Opacity(opacity: o, child: child),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('Double-tap the board to show everything again', 'Dobbelttrykk på brettet for å vise alt igjen'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ),
      ]);
    }
    return Stack(children: [
        board,
        Positioned(
          top: d.top,
          left: d.left,
          right: d.right,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (menu)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                child: _topButtons(),
              ),
            // Taps go through the instruction to the board underneath.
            IgnorePointer(
              child: ValueListenableBuilder<bool>(
                valueListenable: _boardZoomed,
                builder: (context, zoomed, _) => AnimatedOpacity(
                  duration: const Duration(milliseconds: 250),
                  opacity: zoomed ? 0.35 : 1,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(20)),
                        child: Text(c.prompt,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    if (c.game.isKnights)
                      FittedBox(fit: BoxFit.scaleDown, child: BarbarianVoyage(c.game)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        if (c.canHurry)
          Positioned(
            left: d.left + 10,
            bottom: d.bottom + 10,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Palette.tokenRed,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: c.hurry,
              icon: const Icon(Icons.alarm),
              label: Text(tr('Hurry up!', 'Skynd deg!'), style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        // The dice in the corner: they tumble there after a roll, then stay.
        Positioned(
          right: d.right + 10,
          bottom: d.bottom + 10,
          child: DiceRollShow(controller: c, eventDie: c.game.isKnights ? _EventDie(c.game.ck!.gate) : null),
        ),
      ]);
  }
}

/// Strongholds: the event die shows the barbarian ship or a city
/// gate in a track's color.
class _EventDie extends StatelessWidget {
  final Track? gate;
  const _EventDie(this.gate);

  @override
  Widget build(BuildContext context) {
    final color = gate == null ? Colors.white : Palette.track(gate!);
    return Tooltip(
      message: gate == null ? tr('Event die: the barbarians sail closer', 'Hendelsesterning: barbarene seiler nærmere') : tr('Event die: ${trackName(gate!)} city gate', 'Hendelsesterning: byport for ${trackName(gate!)}'),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: Palette.panelBorder),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Icon(gate == null ? GameIcons.barbarianShip : Icons.door_front_door,
            color: gate == null ? Palette.barbarian : Palette.onColor(color), size: 22),
      ),
    );
  }
}

/// One of your other games in the switch games list: a little picture of
/// its board, whose turn it is, the round, and everyone's points with a
/// crown on the leader.
class _RoomCard extends StatelessWidget {
  final OnlineGame game;
  final RoomInfo? info;
  final bool yourTurn;
  final VoidCallback onGo;
  const _RoomCard({required this.game, required this.info, required this.yourTurn, required this.onGo});

  @override
  Widget build(BuildContext context) {
    final i = info;
    final waitingFor = i == null ? '' : [for (final p in i.waiting) if (p != i.you && p < i.names.length) i.names[p]].join(', ');
    final status = yourTurn
        ? tr('Your turn', 'Din tur')
        : waitingFor.isNotEmpty
            ? tr('Waiting for $waitingFor', 'Venter på $waitingFor')
            : tr('Waiting for the others', 'Venter på de andre');
    final leader = i?.leader;
    return Card(
      key: ValueKey('game-${game.code}'),
      color: yourTurn ? const Color(0xFFFFF1C4) : null,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: yourTurn ? const BorderSide(color: Palette.gold, width: 2.5) : BorderSide.none),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onGo,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 64, height: 64, child: _MiniBoard(info: i)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(game.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text(
                    [status, if (i != null && i.round > 0) tr('round ${i.round}', 'runde ${i.round}')].join(' · '),
                    style: TextStyle(fontSize: 12.5, color: yourTurn ? const Color(0xFF854F0B) : Palette.inkSoft, fontWeight: FontWeight.w600)),
                if (i != null) ...[
                  const SizedBox(height: 5),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (var p = 0; p < i.names.length; p++)
                      Tooltip(
                        message: i.names[p],
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          PlayerAvatar(i.names[p], Palette.playerChoices[i.colors.length > p ? i.colors[p].clamp(0, Palette.playerChoices.length - 1) : 0],
                              size: 22),
                          const SizedBox(width: 3),
                          Text('${i.pointsOf(p)}', style: TextStyle(fontWeight: p == i.you ? FontWeight.w900 : FontWeight.w700, fontSize: 13)),
                          if (p == leader) const Padding(padding: EdgeInsets.only(left: 2), child: Icon(Icons.emoji_events, size: 14, color: Palette.gold)),
                        ]),
                      ),
                  ]),
                ],
              ]),
            ),
            const SizedBox(width: 6),
            FilledButton(onPressed: onGo, child: Text(tr('Go', 'Gå'))),
          ]),
        ),
      ),
    );
  }
}

/// A tiny picture of a game's board, built from its seed and settings.
class _MiniBoard extends StatelessWidget {
  final RoomInfo? info;
  const _MiniBoard({required this.info});

  static final _boards = <String, Board?>{};

  Board? _board() {
    final i = info;
    if (i == null || i.seed == null || i.settings == null) return null;
    final key = '${i.seed}-${i.names.length}-${i.settings}';
    return _boards.putIfAbsent(key, () {
      try {
        return Game.create(playerNames: i.names, seed: i.seed!, settings: GameSettings.fromJson(i.settings!)).board;
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _MiniBoardPainter(_board()));
}

class _MiniBoardPainter extends CustomPainter {
  final Board? board;
  _MiniBoardPainter(this.board);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF3D9FBF));
    final b = board;
    if (b == null) {
      PiecePainterIcon.hive(canvas, size);
      return;
    }
    final land = [for (final h in b.hexes) if (!h.isSea) h];
    if (land.isEmpty) return;
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final h in land) {
      minX = min(minX, h.x);
      maxX = max(maxX, h.x);
      minY = min(minY, h.y);
      maxY = max(maxY, h.y);
    }
    final scale = min((size.width - 8) / (maxX - minX + 2), (size.height - 8) / (maxY - minY + 2));
    final c = Offset(size.width / 2, size.height / 2), mid = Offset((minX + maxX) / 2, (minY + maxY) / 2);
    for (final h in land) {
      final at = c + (Offset(h.x, h.y) - mid) * scale;
      final path = Path();
      for (var k = 0; k < 6; k++) {
        final a = (60 * k - 30) * pi / 180;
        final p = at + Offset(cos(a), sin(a)) * scale * 0.97;
        k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = Palette.terrain(h.terrain));
      canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFFEFE0B4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8);
    }
  }

  @override
  bool shouldRepaint(_MiniBoardPainter old) => old.board != board;
}

/// Before the server has said anything about a game: the hex tiles icon.
class PiecePainterIcon {
  static void hive(Canvas canvas, Size size) {
    final tp = TextPainter(
      text: TextSpan(text: String.fromCharCode(Icons.hive.codePoint), style: TextStyle(fontFamily: Icons.hive.fontFamily, package: Icons.hive.fontPackage, fontSize: size.width * 0.5, color: Colors.white70)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2));
  }
}

/// Switch games: lights up (and pulses) when another of your games is
/// waiting for your move.
class _SwitchGamesButton extends StatefulWidget {
  final VoidCallback onPressed;
  final double size;
  const _SwitchGamesButton({required this.onPressed, this.size = 48});

  @override
  State<_SwitchGamesButton> createState() => _SwitchGamesButtonState();
}

class _SwitchGamesButtonState extends State<_SwitchGamesButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: GameTurns.instance,
      builder: (context, _) {
        final n = GameTurns.instance.yourTurn.length;
        if (n > 0 && !_pulse.isAnimating) _pulse.repeat(reverse: true);
        if (n == 0 && _pulse.isAnimating) _pulse.stop();
        final button = Tooltip(
          message: n > 0 ? tr('Your turn in another game!', 'Din tur i et annet spill!') : tr('Switch games', 'Bytt spill'),
          child: Material(
            color: n > 0 ? Palette.gold : const Color(0xFF3C3489),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('switch-games'),
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onPressed,
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: Center(
                  child: Badge(
                    isLabelVisible: n > 0,
                    label: Text('$n'),
                    child: Icon(Icons.hive, color: n > 0 ? Palette.ink : Colors.white, size: widget.size * 0.54),
                  ),
                ),
              ),
            ),
          ),
        );
        if (n == 0) return button;
        return AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: Palette.gold.withValues(alpha: 0.9), blurRadius: 6 + 12 * _pulse.value, spreadRadius: 1 + 3 * _pulse.value)],
            ),
            child: child,
          ),
          child: button,
        );
      },
    );
  }
}

/// One of the round buttons over the board. [rank]: the lower, the longer it
/// stays out when room is short. [entries]: what it does from the "More" menu.
class _TopItem {
  final int rank;
  final bool right;
  final Widget button;
  final List<(IconData, String, VoidCallback)> Function() entries;
  const _TopItem({required this.rank, required this.button, required this.entries, this.right = false});
}

/// A soft dark circle behind a floating button, so it shows on any tile.
class _RoundButton extends StatelessWidget {
  final Widget child;
  const _RoundButton({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.28), borderRadius: BorderRadius.circular(24)),
        child: GoldenValleyUi.texture(context, child, 24, round: true),
      );
}

/// Switches between English and Norwegian, as big as the other buttons.
class _LanguageButton extends StatelessWidget {
  const _LanguageButton();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Language.instance,
        builder: (context, _) => Tooltip(
          message: tr('Language: English. Tap for Norwegian.', 'Språk: norsk. Trykk for engelsk.'),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => Language.instance.set(Language.instance.norwegian ? Lang.en : Lang.no),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Text(Language.instance.norwegian ? 'NO' : 'EN',
                    style: TextStyle(
                      color: GoldenValleyUi.enabled(context) ? GoldenValleyUi.paleBrass : Colors.white,
                      fontSize: 17, fontWeight: FontWeight.w900,
                    )),
              ),
            ),
          ),
        ),
      );
}

/// One big button for sound: tap it for music, next song and sound effects.
class _SoundMenuButton extends StatelessWidget {
  const _SoundMenuButton();

  @override
  Widget build(BuildContext context) {
    final s = Sounds.instance;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) => PopupMenuButton<int>(
        tooltip: tr('Music and sounds', 'Musikk og lyder'),
        icon: Icon(s.musicOn ? Icons.music_note : (s.effectsOn ? Icons.volume_up : Icons.volume_off), color: Colors.white),
        onSelected: (i) {
          if (i == 0) {
            s.toggleMusic();
          } else if (i == 1) {
            s.nextSong();
          } else {
            s.toggleEffects();
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 0,
            child: ListTile(
              leading: Icon(s.musicOn ? Icons.music_note : Icons.music_off),
              title: Text(s.musicOn ? tr('Music off', 'Musikk av') : tr('Music on', 'Musikk på')),
            ),
          ),
          if (s.musicOn && Sounds.playlist.length > 1)
            PopupMenuItem(
              value: 1,
              child: ListTile(
                leading: const Icon(Icons.skip_next),
                title: Text(tr('Next song', 'Neste sang')),
                subtitle: Text(tr('Now: ${s.songName}', 'Nå: ${s.songName}')),
              ),
            ),
          PopupMenuItem(
            value: 2,
            child: ListTile(
              leading: Icon(s.effectsOn ? Icons.volume_up : Icons.volume_off),
              title: Text(s.effectsOn ? tr('Sounds off', 'Lyder av') : tr('Sounds on', 'Lyder på')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Music and sound effect on/off buttons.
class AudioToggles extends StatelessWidget {
  final Color color;
  final Widget? leading;
  const AudioToggles({super.key, this.color = Colors.white, this.leading});

  @override
  Widget build(BuildContext context) {
    final s = Sounds.instance;
    final painted = GoldenValleyUi.enabled(context);
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final ink = painted ? GoldenValleyUi.parchment : color;
        final actions = <Widget>[
        if (leading != null) leading!,
        // Each phone picks its own language.
        Tooltip(
          message: tr('Language: English. Tap for Norwegian.', 'Språk: norsk. Trykk for engelsk.'),
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: ink, padding: const EdgeInsets.symmetric(horizontal: 8)),
            onPressed: () => Language.instance.set(Language.instance.norwegian ? Lang.en : Lang.no),
            icon: const Icon(Icons.translate, size: 18),
            label: Text(Language.instance.norwegian ? 'NO' : 'EN', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        IconButton(
          tooltip: s.musicOn ? tr('Music off', 'Musikk av') : tr('Music on', 'Musikk på'),
          color: ink,
          onPressed: s.toggleMusic,
          icon: Icon(s.musicOn ? Icons.music_note : Icons.music_off),
        ),
        if (s.musicOn && Sounds.playlist.length > 1)
          IconButton(
            tooltip: tr('Next song (now: ${s.songName})', 'Neste sang (nå: ${s.songName})'),
            color: ink,
            onPressed: s.nextSong,
            icon: const Icon(Icons.skip_next),
          ),
        IconButton(
          tooltip: s.effectsOn ? tr('Sounds off', 'Lyder av') : tr('Sounds on', 'Lyder på'),
          color: ink,
          onPressed: s.toggleEffects,
          icon: Icon(s.effectsOn ? Icons.volume_up : Icons.volume_off),
        ),
        ];
        return painted
            ? Wrap(spacing: 7, runSpacing: 7, crossAxisAlignment: WrapCrossAlignment.center, children: actions)
            : Row(mainAxisSize: MainAxisSize.min, children: actions);
      },
    );
  }
}

/// Connection trouble, shown across the top of the screen.
class _NoticeBanner extends StatelessWidget {
  final String text;
  const _NoticeBanner(this.text);

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3CD),
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        child: Row(children: [
          const Icon(Icons.bluetooth_disabled, color: Color(0xFF8A6D00)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

/// The most recent log line, tap to open the full log. Used on narrow screens.
class _LatestEvent extends StatelessWidget {
  final GameController c;
  const _LatestEvent(this.c);

  @override
  Widget build(BuildContext context) {
    final events = c.game.events.take(c.shownEvents).where((e) => e is! TurnStarted).toList();
    return GestureDetector(
      onTap: () => showModalBottomSheet(
        context: context,
        backgroundColor: Palette.panel,
        builder: (_) => SizedBox(height: 420, child: AnimatedBuilder(animation: c, builder: (_, _) => GameLog(controller: c))),
      ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Palette.panel.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Icon(Icons.history, size: 16, color: Palette.inkSoft),
          const SizedBox(width: 6),
          Expanded(
            child: events.isEmpty
                ? Text(tr('Game log', 'Spillogg'), style: TextStyle(color: Palette.inkSoft))
                : Text.rich(TextSpan(children: describeEvent(events.last, c)),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ),
          const Icon(Icons.expand_less, size: 18, color: Palette.inkSoft),
        ]),
      ),
    );
  }
}


/// A panel tucked away: a little tab at its edge; tap to bring it back.
class _PanelTab extends StatelessWidget {
  final Panel panel;
  final Dock dock;
  final VoidCallback onTap;
  const _PanelTab({required this.panel, required this.dock, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final across = dock == Dock.top || dock == Dock.bottom;
    final arrow = switch (dock) {
      Dock.top => Icons.expand_more,
      Dock.bottom => Icons.expand_less,
      Dock.left => Icons.chevron_right,
      Dock.right => Icons.chevron_left,
    };
    final tab = Material(
      color: Colors.black.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Flex(
            direction: across ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(panelIcon(panel), color: Colors.white, size: 20),
              const SizedBox(width: 2, height: 2),
              Icon(arrow, color: Colors.white, size: 18),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Align(alignment: across ? Alignment.center : Alignment.center, widthFactor: 1, heightFactor: 1, child: GoldenValleyUi.outline(context, tab, 16)),
    );
  }
}

/// A panel while the layout is being edited: a frame, a grip to drag it to
/// another edge, and a button to tuck it away.
class _EditFrame extends StatelessWidget {
  final Panel panel;
  final ValueNotifier<Panel?> dragging;
  final bool small;
  final Widget child;
  const _EditFrame({required this.panel, required this.dragging, required this.small, required this.child});

  @override
  Widget build(BuildContext context) {
    final chip = Material(
      color: Palette.accent,
      borderRadius: BorderRadius.circular(18),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.open_with, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(panelName(panel), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
    return Stack(children: [
      Opacity(opacity: small ? 0.35 : 1, child: IgnorePointer(child: child)),
      Positioned.fill(
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              color: Palette.accent.withValues(alpha: 0.12),
              border: Border.all(color: Palette.accent, width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: Center(
          // Narrow panels (a column at a side) shrink the grip to fit.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Flex(direction: Axis.vertical, mainAxisSize: MainAxisSize.min, children: [
            Draggable<Panel>(
              data: panel,
              feedback: chip,
              childWhenDragging: Opacity(opacity: 0.4, child: chip),
              onDragStarted: () => dragging.value = panel,
              onDragEnd: (_) => dragging.value = null,
              onDraggableCanceled: (_, _) => dragging.value = null,
              child: chip,
            ),
            Material(
              color: Colors.white,
              shape: const CircleBorder(),
              elevation: 3,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: small ? tr('Show it', 'Vis den') : tr('Tuck it away', 'Skjul den'),
                onPressed: () => GameLayout.instance.toggleSmall(panel),
                icon: Icon(small ? Icons.open_in_full : Icons.close_fullscreen, color: Palette.accent, size: 20),
              ),
            ),
          ].expand((w) => [w, const SizedBox(height: 6)]).toList()..removeLast()),
          ),
        ),
      ),
    ]);
  }
}

/// While editing the layout: the four edges to drop a panel on, and Done.
class _EditOverlay extends StatelessWidget {
  final ValueNotifier<Panel?> dragging;
  const _EditOverlay({required this.dragging});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Panel?>(
        valueListenable: dragging,
        builder: (context, p, _) => Stack(children: [
          if (p != null)
            for (final d in Dock.values)
              if (GameLayout.instance.allows(p, d))
                Positioned(
                  top: d == Dock.bottom ? null : 0,
                  bottom: d == Dock.top ? null : 0,
                  left: d == Dock.right ? null : 0,
                  right: d == Dock.left ? null : 0,
                  height: d == Dock.top || d == Dock.bottom ? 110 : null,
                  width: d == Dock.left || d == Dock.right ? 110 : null,
                  child: DragTarget<Panel>(
                    onWillAcceptWithDetails: (det) => GameLayout.instance.allows(det.data, d),
                    onAcceptWithDetails: (det) => GameLayout.instance.dock(det.data, d),
                    builder: (context, hovering, _) => Container(
                      margin: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Palette.gold.withValues(alpha: hovering.isEmpty ? 0.25 : 0.6),
                        border: Border.all(color: Palette.gold, width: 3),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Center(
                        child: Text(dockName(d),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, shadows: [Shadow(blurRadius: 4)])),
                      ),
                    ),
                  ),
                ),
          if (p == null)
            Align(
              alignment: const Alignment(0, -0.35),
              child: Material(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(tr('Drag a panel by its grip to any edge.\nTuck away what you don\'t need.', 'Dra et panel i håndtaket til en kant.\nSkjul det du ikke trenger.'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                        onPressed: GameLayout.instance.resetDocks,
                        child: Text(tr('Reset', 'Tilbakestill'), style: const TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                        onPressed: () => GameLayout.instance.stopEditing(),
                        icon: const Icon(Icons.check),
                        label: Text(tr('Done', 'Ferdig')),
                      ),
                    ]),
                  ]),
                ),
              ),
            ),
        ]),
      );
}


/// Reports its child's size after each layout where it changed.
class _Measure extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _Measure({required this.onSize, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasure(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasure extends RenderProxyBox {
  ValueChanged<Size> onSize;
  Size? _last;
  _RenderMeasure(this.onSize);

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    final s = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(s));
  }
}

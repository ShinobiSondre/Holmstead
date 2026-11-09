import 'dart:async';

import 'package:flutter/material.dart';

import '../net/friends.dart';
import '../net/online_transport.dart';
import '../net/saved_games.dart';
import 'i18n.dart';
import 'palette.dart';

/// What the host picks for an online room.
class RoomSettings {
  final String name, password;
  final bool listed;
  const RoomSettings(this.name, this.password, this.listed);
}

/// Asks the host for the room's name, an optional password, and whether it
/// shows on the Rooms list.
Future<RoomSettings?> askRoomSettings(BuildContext context, {required String defaultName}) {
  final name = TextEditingController(text: defaultName);
  final pw = TextEditingController();
  var listed = true;
  return showDialog<RoomSettings>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(tr('Host an online room', 'Lag et rom på nett')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              maxLength: 32,
              decoration: InputDecoration(labelText: tr('Room name', 'Navn på rommet'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: pw,
              maxLength: 24,
              decoration: InputDecoration(
                labelText: tr('Password (optional)', 'Passord (valgfritt)'),
                helperText: tr('Only people with the password can join.', 'Bare de med passordet kan bli med.'),
                border: const OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: listed,
              onChanged: (v) => setState(() => listed = v),
              title: Text(tr('Show in Rooms', 'Vis under Rom'), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Off: only people with the code can find it.', 'Av: bare de med koden finner det.')),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel', 'Avbryt'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, RoomSettings(name.text.trim().isEmpty ? defaultName : name.text.trim(), pw.text, listed)),
            child: Text(tr('Open room', 'Åpne rommet')),
          ),
        ],
      ),
    ),
  );
}

Widget _panel(Widget child) => Material(
      color: Palette.panel,
      borderRadius: BorderRadius.circular(14),
      elevation: 4,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );

/// Open online rooms: tap one to join, no code needed.
class RoomsTab extends StatefulWidget {
  final void Function(OnlineRoom room) onJoin;
  final VoidCallback onHost;

  /// Games this phone left that are still going, to rejoin.
  final List<OnlineGame> active;
  final void Function(OnlineGame game) onRejoin;
  final void Function(OnlineGame game) onForget;
  const RoomsTab(
      {super.key, required this.onJoin, required this.onHost, this.active = const [], required this.onRejoin, required this.onForget});

  @override
  State<RoomsTab> createState() => _RoomsTabState();
}

class _RoomsTabState extends State<RoomsTab> {
  List<OnlineRoom>? _rooms;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rooms = await fetchRooms();
      if (mounted) setState(() {
        _rooms = rooms;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = tr("Couldn't reach the Holmstead server. Check your internet connection.", 'Fikk ikke kontakt med Holmstead-serveren. Sjekk internett.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    return _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.active.isNotEmpty) ...[
        Row(children: [
          const Icon(Icons.replay, color: Palette.accent),
          const SizedBox(width: 6),
          Text(tr('Your active games', 'Dine aktive spill'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        ]),
        const SizedBox(height: 8),
        for (final g in widget.active)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: const Color(0xFFE5F2E6),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onRejoin(g),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  child: Row(children: [
                    Icon(g.host ? Icons.star_rounded : Icons.sports_esports, color: Palette.accent, size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(g.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        Text(g.host ? tr('You are the host · ${g.code}', 'Du er vert · ${g.code}') : tr('Still going · ${g.code}', 'Fortsatt i gang · ${g.code}'),
                            style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
                      ]),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                      onPressed: () => widget.onRejoin(g),
                      child: Text(tr('Rejoin', 'Bli med')),
                    ),
                    IconButton(
                      tooltip: tr('Forget this game', 'Glem dette spillet'),
                      onPressed: () => widget.onForget(g),
                      icon: const Icon(Icons.close),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
      ],
      Row(children: [
        const Icon(Icons.public, color: Palette.oceanBottom),
        const SizedBox(width: 6),
        Expanded(
          child: GestureDetector(
            // A hidden diary of online games on this phone, for finding problems.
            onLongPress: () async {
              final notes = await SavedGames.notes();
              if (!context.mounted) return;
              showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Online game log'),
                  content: SingleChildScrollView(
                      child: SelectableText(notes.isEmpty ? 'Nothing yet.' : notes.reversed.join('\n'), style: const TextStyle(fontSize: 12))),
                  actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
                ),
              );
            },
            child: Text(tr('Open rooms', 'Åpne rom'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          ),
        ),
        IconButton(tooltip: tr('Refresh', 'Oppdater'), onPressed: _load, icon: const Icon(Icons.refresh)),
      ]),
      Text(tr('Tap a room to join. Rooms with a lock need a password.', 'Trykk på et rom for å bli med. Rom med lås krever passord.'),
          style: const TextStyle(color: Palette.inkSoft)),
      const SizedBox(height: 10),
      if (_error != null) Text(_error!, style: const TextStyle(color: Palette.tokenRed)),
      if (rooms == null && _error == null) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
      if (rooms != null && rooms.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(tr('No open rooms right now. Open one!', 'Ingen åpne rom akkurat nå. Lag et!'),
              textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
        ),
      for (final r in rooms ?? const <OnlineRoom>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: const Color(0xFFE7F1FB),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: r.players >= 8 ? null : () => widget.onJoin(r),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                child: Row(children: [
                  Icon(r.locked ? Icons.lock : Icons.hexagon, color: Palette.oceanBottom, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      Text(
                          [
                            if (r.host.isNotEmpty) tr('Host: ${r.host}', 'Vert: ${r.host}'),
                            tr('${r.players} in the room', '${r.players} i rommet'),
                          ].join(' · '),
                          style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
                    ]),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                    onPressed: r.players >= 8 ? null : () => widget.onJoin(r),
                    child: Text(r.players >= 8 ? tr('Full', 'Fullt') : tr('Join', 'Bli med')),
                  ),
                ]),
              ),
            ),
          ),
        ),
      const SizedBox(height: 6),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
        onPressed: widget.onHost,
        icon: const Icon(Icons.add),
        label: Text(tr('Open a room', 'Lag et rom'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    ]));
  }
}

/// Who has won the most online games: everyone, or you and your friends.
class RankingTab extends StatefulWidget {
  const RankingTab({super.key});

  @override
  State<RankingTab> createState() => _RankingTabState();
}

class _RankingTabState extends State<RankingTab> {
  bool _friends = false;
  List<RankRow>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await Friends.instance.ranking(friendsOnly: _friends);
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final me = Friends.instance.code;
    return _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.emoji_events, color: Palette.gold),
        const SizedBox(width: 6),
        Expanded(child: Text(tr('Most wins', 'Flest seire'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
        IconButton(tooltip: tr('Refresh', 'Oppdater'), onPressed: _load, icon: const Icon(Icons.refresh)),
      ]),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: false, label: Text(tr('Everyone', 'Alle'))),
          ButtonSegment(value: true, label: Text(tr('Friends', 'Venner'))),
        ],
        selected: {_friends},
        onSelectionChanged: (v) {
          _friends = v.first;
          _load();
        },
      ),
      const SizedBox(height: 6),
      Text(tr('Counts games played online or over Bluetooth with other people.', 'Teller spill på nett eller over Bluetooth med andre.'),
          style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
      const SizedBox(height: 8),
      if (_error != null) Text(_error!, style: const TextStyle(color: Palette.tokenRed)),
      if (rows == null && _error == null) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
      if (rows != null && rows.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(tr('No wins yet. Be the first!', 'Ingen seire ennå. Bli den første!'),
              textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
        ),
      for (var i = 0; i < (rows?.length ?? 0); i++)
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: rows![i].code == me ? Palette.gold.withValues(alpha: 0.25) : Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            SizedBox(
              width: 34,
              child: i < 3
                  ? Icon(Icons.emoji_events, color: [Palette.gold, const Color(0xFFB0BEC5), const Color(0xFFCD7F32)][i])
                  : Text('${i + 1}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, color: Palette.inkSoft)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(rows[i].code == me ? tr('${rows[i].name} (you)', '${rows[i].name} (deg)') : rows[i].name,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            Text(tr('${rows[i].wins} wins', '${rows[i].wins} seire'), style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(width: 8),
            Text(tr('${rows[i].played} games', '${rows[i].played} spill'), style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
          ]),
        ),
    ]));
  }
}

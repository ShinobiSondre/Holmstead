import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';

import '../net/friends.dart';
import '../net/push.dart';
import 'i18n.dart';
import 'palette.dart';
import 'social.dart';

Future<void> showFriends(BuildContext context, {String? inviteRoom}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => FriendsScreen(inviteRoom: inviteRoom)));

/// Your friend code, adding friends, requests, invites, and (from an online
/// lobby) inviting friends to the game.
class FriendsScreen extends StatefulWidget {
  /// The online game to invite friends to, when opened from its lobby.
  final String? inviteRoom;

  /// Shown as a tab on the home screen instead of a page of its own.
  final bool embedded;
  const FriendsScreen({super.key, this.inviteRoom, this.embedded = false});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _add = TextEditingController();
  final _invited = <String>{};
  String? _addError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Friends.instance.refresh();
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Scan a friend's QR code (shown on their Friends screen) to add them.
  Future<void> _scanFriend() async {
    final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _QrScanPage()));
    if (raw == null || !mounted) return;
    final code = Friends.codeFromQr(raw);
    if (code == null) {
      setState(() => _addError = tr("That QR code isn't a Holmstead friend code.", 'Den QR-koden er ikke en Holmstead-vennekode.'));
      return;
    }
    if (code == Friends.instance.code) {
      setState(() => _addError = tr("That's your own code.", 'Det er din egen kode.'));
      return;
    }
    _add.text = Friends.pretty(code);
    await _addFriend();
  }

  Future<void> _addFriend() async {
    final code = Friends.cleanCode(_add.text);
    if (code == null) {
      setState(() => _addError = tr('A friend code is 8 letters and digits.', 'En vennekode er 8 bokstaver og tall.'));
      return;
    }
    setState(() {
      _busy = true;
      _addError = null;
    });
    final err = await Friends.instance.add(code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      setState(() => _addError = err);
    } else {
      _add.clear();
      final f = Friends.instance;
      final now = f.friends.any((x) => x.code == code);
      _say(now ? tr("You're now friends!", 'Dere er venner nå!') : tr('Friend request sent.', 'Venneforespørsel sendt.'));
    }
  }

  Future<void> _invite(Friend f) async {
    final room = widget.inviteRoom!;
    final r = await Friends.instance.invite(f.code, room);
    if (!mounted) return;
    if (r.error != null) return _say(r.error!);
    setState(() => _invited.add(f.code));
    _say(r.pushed
        ? tr('Invited ${f.name}: sent to their phone as a notification.', '${f.name} er invitert: sendt som varsel til telefonen.')
        : tr("Invited ${f.name}, but their phone isn't set up for notifications, so they only see it when they open Holmstead. "
                'They need the newest update and to allow notifications.',
            '${f.name} er invitert, men telefonen deres har ikke varsler på, så de ser det bare når de åpner Holmstead. '
                'De trenger nyeste oppdatering og å tillate varsler.'));
  }

  @override
  Widget build(BuildContext context) {
    final content = ListenableBuilder(
      listenable: Friends.instance,
      builder: (context, _) {
        final children = _children(context);
        if (widget.embedded) {
          return Material(
            color: Palette.panel,
            borderRadius: BorderRadius.circular(14),
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: Friends.instance.refresh,
          child: ListView(padding: const EdgeInsets.all(16), children: children),
        );
      },
    );
    if (widget.embedded) return content;
    return Scaffold(
      backgroundColor: Palette.panel,
      appBar: AppBar(
        backgroundColor: Palette.panel,
        title: Text(widget.inviteRoom != null ? tr('Invite friends', 'Inviter venner') : tr('Friends', 'Venner')),
      ),
      body: content,
    );
  }

  List<Widget> _children(BuildContext context) {
    final f = Friends.instance;
    return [
                if (widget.embedded)
                  Row(children: [
                    const Icon(Icons.people, color: Palette.oceanBottom),
                    const SizedBox(width: 6),
                    Expanded(child: Text(tr('Friends', 'Venner'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
                    IconButton(tooltip: tr('Refresh', 'Oppdater'), onPressed: f.refresh, icon: const Icon(Icons.refresh)),
                  ]),
                if (f.code == null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 10),
                      Text(f.error ?? tr('Getting your friend code...', 'Henter vennekoden din...'), textAlign: TextAlign.center),
                    ]),
                  )
                else ...[
                  _myCode(f.code!),
                  const SizedBox(height: 14),
                  if (widget.inviteRoom == null) _notifications(f),
                  if (f.invites.isNotEmpty && widget.inviteRoom == null) ...[
                    _heading(tr('Game invites', 'Spillinvitasjoner')),
                    for (final i in f.invites)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.sports_esports, color: Palette.accent),
                          title: Text(tr('${i.name} invites you', '${i.name} inviterer deg'), style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(tr('Game ${i.room}', 'Spill ${i.room}')),
                          trailing: FilledButton(
                            onPressed: () {
                              Friends.instance.dismiss(i);
                              if (!widget.embedded) Navigator.pop(context);
                              Friends.onJoin?.call(i.room);
                            },
                            child: Text(tr('Join', 'Bli med')),
                          ),
                        ),
                      ),
                  ],
                  if (f.requests.isNotEmpty) ...[
                    _heading(tr('Friend requests', 'Venneforespørsler')),
                    for (final r in f.requests)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.person_add, color: Palette.oceanBottom),
                          title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(Friends.pretty(r.code)),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: tr('Decline', 'Avslå'),
                              onPressed: () => f.answer(r.code, false),
                              icon: const Icon(Icons.close),
                            ),
                            FilledButton(onPressed: () => f.answer(r.code, true), child: Text(tr('Accept', 'Godta'))),
                          ]),
                        ),
                      ),
                  ],
                  _heading(tr('Add a friend', 'Legg til en venn')),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: TextField(
                        controller: _add,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          hintText: tr("Their friend code", 'Vennekoden deres'),
                          errorText: _addError,
                          errorMaxLines: 3,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _addFriend(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                      onPressed: _busy ? null : _addFriend,
                      child: Text(tr('Add', 'Legg til')),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                      onPressed: _busy ? null : _scanFriend,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(tr("Scan a friend's QR code", 'Skann QR-koden til en venn'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  _heading(tr('Friends (${f.friends.length})', 'Venner (${f.friends.length})')),
                  if (f.friends.isEmpty)
                    Text(
                        tr('No friends yet. Send your code to a friend, or type theirs above.',
                            'Ingen venner ennå. Send koden din til en venn, eller skriv inn deres over.'),
                        style: const TextStyle(color: Palette.inkSoft)),
                  for (final fr in [...f.friends]..sort((a, b) => (f.online.containsKey(b.code) ? 1 : 0) - (f.online.containsKey(a.code) ? 1 : 0)))
                    Card(
                      child: ListTile(
                        leading: _FriendAvatar(fr.name, online: f.online.containsKey(fr.code)),
                        title: Text(fr.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(f.online[fr.code] == null ? Friends.pretty(fr.code) : onlineStatus(f.online[fr.code]!)),
                        trailing: widget.inviteRoom == null && (f.online[fr.code]?.canJoin ?? false)
                            ? FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: Palette.accent, visualDensity: VisualDensity.compact),
                                onPressed: () => Friends.onJoin?.call(f.online[fr.code]!.room!),
                                icon: const Icon(Icons.login, size: 16),
                                label: Text(tr('Join', 'Bli med')),
                              )
                            : widget.inviteRoom != null
                            ? (_invited.contains(fr.code)
                                ? const Icon(Icons.check_circle, color: Palette.accent)
                                : FilledButton.icon(
                                    style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                                    onPressed: () => _invite(fr),
                                    icon: const Icon(Icons.send, size: 18),
                                    label: Text(tr('Invite', 'Inviter')),
                                  ))
                            : PopupMenuButton<String>(
                                onSelected: (_) async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      title: Text(tr('Remove ${fr.name}?', 'Fjerne ${fr.name}?')),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel', 'Avbryt'))),
                                        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Remove', 'Fjern'))),
                                      ],
                                    ),
                                  );
                                  if (ok == true) await f.remove(fr.code);
                                },
                                itemBuilder: (_) => [PopupMenuItem(value: 'remove', child: Text(tr('Remove friend', 'Fjern venn')))],
                              ),
                      ),
                    ),
                  if (f.sent.isNotEmpty) ...[
                    _heading(tr('Waiting for an answer', 'Venter på svar')),
                    for (final s in f.sent)
                      ListTile(
                        leading: const Icon(Icons.hourglass_top, color: Palette.inkSoft),
                        title: Text(s.name),
                        subtitle: Text(Friends.pretty(s.code)),
                      ),
                  ],
                  if (f.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(f.error!, style: const TextStyle(color: Palette.tokenRed)),
                    ),
                ],
    ];
  }

  /// Whether invites will reach this phone while Holmstead is closed, with
  /// a button to try it.
  /// Shown only when invites can't arrive as notifications, with how to fix it.
  Widget _notifications(Friends f) {
    if (Push.on && f.serverHasPush) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Palette.tokenRed.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.notifications_off, color: Palette.tokenRed),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
              tr('Notifications are off: invites only show while Holmstead is open. Allow notifications for Holmstead in the phone settings.',
                  'Varsler er av: invitasjoner vises bare mens Holmstead er åpen. Tillat varsler for Holmstead i telefoninnstillingene.'),
              style: const TextStyle(fontSize: 12.5)),
        ),
      ]),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
      );

  Widget _myCode(String code) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Palette.oceanBottom, width: 2)),
        child: Column(children: [
          Text(tr('Your friend code', 'Vennekoden din'), style: const TextStyle(fontWeight: FontWeight.w800, color: Palette.inkSoft)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SelectableText(Friends.pretty(code), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 3)),
            IconButton(
              tooltip: tr('Copy', 'Kopier'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: tr('Add me on Holmstead! My friend code is ${Friends.pretty(code)}',
                    'Legg meg til på Holmstead! Vennekoden min er ${Friends.pretty(code)}')));
                _say(tr('Copied. Send it to a friend!', 'Kopiert. Send den til en venn!'));
              },
              icon: const Icon(Icons.copy),
            ),
          ]),
          Text(tr('Friends add you with this code, or by scanning the QR code.', 'Venner legger deg til med denne koden, eller ved å skanne QR-koden.'),
              textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft, fontSize: 12.5)),
          const SizedBox(height: 8),
          QrImageView(
            data: Friends.qrText(code),
            size: 170,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Palette.ink),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Palette.ink),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Social.share(
                context,
                tr('Play Holmstead with me! Add me with my friend code ${Friends.pretty(code)}. Get the game: ${Social.storeLink}',
                    'Spill Holmstead med meg! Legg meg til med vennekoden ${Friends.pretty(code)}. Last ned spillet: ${Social.storeLink}')),
            icon: const Icon(Icons.share),
            label: Text(tr('Share with a friend', 'Del med en venn'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      );
}

/// The camera, looking for a friend's QR code; returns what it read.
class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(tr("Scan a friend's QR code", 'Skann QR-koden til en venn'))),
        body: Stack(children: [
          MobileScanner(
            controller: _camera,
            onDetect: (capture) {
              if (_done) return;
              final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
              if (raw == null) return;
              _done = true;
              Navigator.of(context).pop(raw);
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                    tr("The camera couldn't start. Allow Holmstead to use the camera in your settings, or type the code instead.",
                        'Kameraet kunne ikke starte. Gi Holmstead lov til å bruke kameraet i innstillingene, eller skriv inn koden.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          ),
          // A frame to aim with.
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(20)),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Text(tr('Point the camera at the QR code on their Friends screen.', 'Pek kameraet mot QR-koden på venneskjermen deres.'),
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}

/// A game invite popping up over any screen while the app is open.
class InviteBanner extends StatelessWidget {
  final Widget child;
  const InviteBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Friends.instance,
        builder: (context, _) {
          final i = Friends.instance.fresh;
          return Stack(children: [
            child,
            if (i != null)
              Positioned(
                left: 12,
                right: 12,
                top: MediaQuery.of(context).padding.top + 8,
                child: Material(
                  elevation: 10,
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                    child: Row(children: [
                      const Icon(Icons.sports_esports, color: Palette.accent, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('${i.name} invites you to play!', '${i.name} inviterer deg til å spille!'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      ),
                      TextButton(onPressed: () => Friends.instance.dismiss(i), child: Text(tr('Not now', 'Ikke nå'))),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: Palette.accent),
                        onPressed: () {
                          Friends.instance.dismiss(i);
                          Friends.onJoin?.call(i.room);
                        },
                        child: Text(tr('Join', 'Bli med')),
                      ),
                    ]),
                  ),
                ),
              ),
          ]);
        },
      );
}

/// Friends with Holmstead open right now. In an online room's lobby ([room]
/// set), friends not in it get an Invite button; elsewhere (the home
/// screen), friends waiting in an open room get a Join button. Shows nothing
/// when no friend is online, unless [always].
class OnlineFriends extends StatefulWidget {
  final String? room;
  final bool always;
  const OnlineFriends({super.key, this.room, this.always = false});

  @override
  State<OnlineFriends> createState() => _OnlineFriendsState();
}

class _OnlineFriendsState extends State<OnlineFriends> {
  final _invited = <String>{};

  Future<void> _invite(Friend fr) async {
    final room = widget.room;
    if (room == null) return;
    setState(() => _invited.add(fr.code));
    final r = await Friends.instance.invite(fr.code, room);
    if (!mounted) return;
    if (r.error != null) {
      setState(() => _invited.remove(fr.code));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error!)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Invited ${fr.name}', 'Inviterte ${fr.name}'))));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Friends.instance,
        builder: (context, _) {
          final f = Friends.instance;
          final here = widget.room?.toUpperCase();
          final list = [
            for (final fr in f.friends)
              if (f.online[fr.code] case final o? when here == null || o.room?.toUpperCase() != here) (fr, o),
          ]..sort((a, b) => (b.$2.canJoin ? 1 : 0) - (a.$2.canJoin ? 1 : 0));
          if (list.isEmpty && !widget.always) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const _OnlineDot(),
              const SizedBox(width: 6),
              Text(here == null ? tr('Online now', 'Pålogget nå') : tr('Friends online', 'Venner som er pålogget'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
            const SizedBox(height: 4),
            if (list.isEmpty)
              Text(
                  f.friends.isEmpty
                      ? tr('Add friends on the Friends tab to see when they are online.', 'Legg til venner på Venner-fanen for å se når de er pålogget.')
                      : tr('None of your friends are online right now.', 'Ingen av vennene dine er pålogget akkurat nå.'),
                  style: const TextStyle(color: Palette.inkSoft)),
            for (final (fr, o) in list)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: _FriendAvatar(fr.name, online: true),
                title: Text(fr.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(onlineStatus(o)),
                trailing: here != null
                    ? (_invited.contains(fr.code)
                        ? const Icon(Icons.check_circle, color: Palette.accent)
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: Palette.accent, visualDensity: VisualDensity.compact),
                            onPressed: () => _invite(fr),
                            icon: const Icon(Icons.send, size: 16),
                            label: Text(tr('Invite', 'Inviter')),
                          ))
                    : (o.canJoin
                        ? FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: Palette.accent, visualDensity: VisualDensity.compact),
                            onPressed: () => Friends.onJoin?.call(o.room!),
                            icon: const Icon(Icons.login, size: 16),
                            label: Text(tr('Join', 'Bli med')),
                          )
                        : null),
              ),
          ]);
        },
      );
}

/// What an online friend is doing, in a few words.
String onlineStatus(FriendOnline o) => o.canJoin
    ? tr('Waiting in a room - join them', 'Venter i et rom - bli med')
    : o.playing
        ? tr('Playing a game', 'Spiller et spill')
        : tr('Online', 'Pålogget');

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();
  @override
  Widget build(BuildContext context) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: const Color(0xFF2ECC71),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
      );
}

/// A friend's initial, with a green dot when they're online.
class _FriendAvatar extends StatelessWidget {
  final String name;
  final bool online;
  const _FriendAvatar(this.name, {this.online = false});

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        CircleAvatar(
          backgroundColor: Palette.oceanBottom,
          child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        ),
        if (online) const Positioned(right: -1, bottom: -1, child: _OnlineDot()),
      ]);
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../net/online_transport.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'game_controller.dart';
import 'i18n.dart';
import 'golden_valley_ui.dart';
import 'palette.dart';
import 'panels.dart';

/// The game's chat, in a sheet over the game.
Future<void> showChat(BuildContext context, GameController c) async {
  c.openChat(true);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => ChatSheet(c),
  );
  c.openChat(false);
}

/// Quick things to say, one tap each.
List<String> get quickChat => [
      tr('Good luck! 🍀', 'Lykke til! 🍀'),
      tr('Anyone have wood? 🌲', 'Noen som har tre? 🌲'),
      tr('Want to trade?', 'Vil du bytte?'),
      tr('Nice move! 👏', 'Godt trekk! 👏'),
      tr('Hurry up 😴', 'Skynd deg 😴'),
      tr('Good game! 🎉', 'Godt spilt! 🎉'),
    ];

class ChatSheet extends StatefulWidget {
  final GameController c;
  const ChatSheet(this.c, {super.key});

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  final _text = TextEditingController();

  /// Talking instead of typing: tap the microphone, speak, and the words
  /// appear in the message box (tap again, or pause, to stop).
  final _speech = SpeechToText();
  bool _listening = false;
  String _before = '';

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    var ready = false;
    try {
      ready = await _speech.initialize(
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted) setState(() => _listening = false);
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
    } catch (_) {}
    if (!mounted) return;
    if (!ready) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr("Couldn't start the microphone. Allow Holmstead to use it in your settings.",
              'Kunne ikke starte mikrofonen. Gi Holmstead lov til å bruke den i innstillingene.'))));
      return;
    }
    _before = _text.text.trim();
    setState(() => _listening = true);
    await _speech.listen(
      localeId: Language.instance.norwegian ? 'nb_NO' : null,
      listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      onResult: (r) {
        final said = r.recognizedWords;
        final text = [if (_before.isNotEmpty) _before, said].join(' ');
        _text.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      },
    );
  }

  @override
  void dispose() {
    _speech.cancel();
    _text.dispose();
    super.dispose();
  }

  void _send([String? quick]) {
    final t = (quick ?? _text.text).trim();
    if (t.isEmpty) return;
    widget.c.sendChat(t);
    if (quick == null) _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: AnimatedBuilder(
            animation: c,
            builder: (context, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                child: Row(children: [
                  const Icon(Icons.chat_bubble, color: Palette.accent),
                  const SizedBox(width: 8),
                  Text(tr('Chat', 'Chat'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                ]),
              ),
              Expanded(
                child: c.chat.isEmpty
                    ? Center(
                        child: Text(tr('Say hello to the table!', 'Si hei til bordet!'), style: const TextStyle(color: Palette.inkSoft)),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        itemCount: c.chat.length,
                        itemBuilder: (context, i) => ChatBubble(c, c.chat[c.chat.length - 1 - i]),
                      ),
              ),
              // Emoji that fly across everyone's board, one tap each.
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    for (var i = 0; i < emojis.length; i++)
                      InkWell(
                        key: ValueKey('chat-emoji-$i'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.pop(context);
                          c.emote(i);
                        },
                        child: GoldenValleyUi.outline(context,
                          SizedBox(width: 44, height: 44, child: Center(child: Text(emojis[i], style: const TextStyle(fontSize: 26)))), 12),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    for (final q in quickChat)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(label: Text(q), onPressed: () => _send(q)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      maxLength: GameController.chatLength,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: _listening ? tr('Listening… speak now', 'Lytter… snakk nå') : tr('Write a message', 'Skriv en melding'),
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('chat-mic'),
                    tooltip: _listening ? tr('Stop listening', 'Slutt å lytte') : tr('Talk instead of typing', 'Snakk i stedet for å skrive'),
                    onPressed: _toggleMic,
                    style: _listening ? IconButton.styleFrom(backgroundColor: const Color(0xFFE53935)) : null,
                    icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? Colors.white : Palette.accent, size: 26),
                  ),
                  IconButton(
                    key: const ValueKey('chat-gif'),
                    tooltip: tr('Send a GIF', 'Send en GIF'),
                    onPressed: () async {
                      final id = await pickGif(context);
                      if (id != null) c.sendChat('$gifPrefix$id');
                    },
                    icon: const Icon(Icons.gif_box, color: Palette.accent, size: 30),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Palette.accent),
                    onPressed: _send,
                    icon: const Icon(Icons.send),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The emoji in a message, in order, each once.
List<String> emojisIn(String text) {
  final found = <String>[];
  for (final m in RegExp(r'\p{Extended_Pictographic}\u{FE0F}?', unicode: true).allMatches(text)) {
    final e = m.group(0)!;
    if (!found.contains(e)) found.add(e);
  }
  return found;
}

/// Emoji to send back, after the ones in the message itself.
const replyEmoji = ['👍', '😂', '😮', '😢', '😡', '❤️', '🎉', '👏', '🙏', '😴', '🍀', '🤝'];

/// Tapped a message with emoji in it: pick one to send back.
Future<void> showEmojiReply(BuildContext context, GameController c, ChatLine line) async {
  final theirs = emojisIn(line.text);
  final picks = [...theirs, for (final e in replyEmoji) if (!theirs.contains(e)) e];
  final picked = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Palette.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Send ${c.nameOf(line.from)} an emoji back', 'Send ${c.nameOf(line.from)} en emoji tilbake'),
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 10),
          Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 4, children: [
            for (final e in picks)
              InkWell(
                key: ValueKey('emoji-$e'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.pop(context, e),
                child: GoldenValleyUi.outline(context, Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: theirs.contains(e)
                      ? BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: GoldenValleyUi.enabled(context) ? null : Border.all(color: Palette.accent, width: 2))
                      : null,
                  child: Text(e, style: const TextStyle(fontSize: 30)),
                ), 14, selected: theirs.contains(e)),
              ),
          ]),
        ]),
      ),
    ),
  );
  if (picked != null) c.sendChat(picked);
}

/// One message: the player's name in their color, then what they said.
class ChatBubble extends StatelessWidget {
  final GameController c;
  final ChatLine line;
  const ChatBubble(this.c, this.line, {super.key});

  @override
  Widget build(BuildContext context) {
    final mine = line.from == c.localSeat;
    final color = c.colorOf(line.from);
    // Someone else's message with emoji in it: tap it to send one back.
    final reply = !mine && emojisIn(line.text).isNotEmpty;
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: mine ? Color.lerp(color, Colors.white, 0.75) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Color.lerp(color, Colors.white, 0.3)!, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (!mine)
            Text(c.nameOf(line.from), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: readableColor(color))),
          if (gifId(line.text) case final id?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ClipRRect(borderRadius: BorderRadius.circular(8), child: GifImage(id, height: 120)),
            )
          else
          Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(line.text, style: const TextStyle(fontSize: 15, color: Palette.ink))),
            if (reply) ...[
              const SizedBox(width: 8),
              const Icon(Icons.add_reaction_outlined, size: 18, color: Palette.inkSoft),
            ],
          ]),
        ]),
      ),
    );
    if (!reply) return bubble;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => showEmojiReply(context, c, line), child: bubble);
  }
}


// --- GIFs -------------------------------------------------------------------

/// A chat message that is a GIF: this prefix and a GIPHY id.
const gifPrefix = 'gif:';

/// The GIPHY id in a chat message, if it's a GIF.
String? gifId(String text) {
  if (!text.startsWith(gifPrefix)) return null;
  final id = text.substring(gifPrefix.length);
  return RegExp(r'^[A-Za-z0-9]{1,40}$').hasMatch(id) ? id : null;
}

/// A GIF from GIPHY, small and animated.
class GifImage extends StatelessWidget {
  final String id;
  final double height;
  const GifImage(this.id, {super.key, this.height = 120});

  @override
  Widget build(BuildContext context) => Image.network(
        'https://media.giphy.com/media/$id/200.gif',
        height: height,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        loadingBuilder: (context, child, p) => p == null
            ? child
            : SizedBox(height: height, width: height * 1.3, child: const Center(child: CircularProgressIndicator(strokeWidth: 2))),
        errorBuilder: (context, _, _) => SizedBox(
            height: 40, child: Center(child: Text(tr('GIF', 'GIF'), style: const TextStyle(color: Palette.inkSoft, fontWeight: FontWeight.w800)))),
      );
}

/// Search GIFs (trending before you type) and pick one; its id, or null.
Future<String?> pickGif(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => const _GifPicker(),
    );

class _GifPicker extends StatefulWidget {
  const _GifPicker();

  @override
  State<_GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<_GifPicker> {
  final _q = TextEditingController();
  List<String> _ids = const [];
  String? _error;
  bool _loading = true;
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final ask = ++_ask;
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse(Online.api).replace(path: '/gifs', queryParameters: {'q': _q.text.trim()});
      final res = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 10));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      if (ask != _ask || !mounted) return;
      setState(() {
        _ids = [for (final id in (j['ids'] as List?) ?? const []) '$id'];
        _error = j['error'] as String?;
        _loading = false;
      });
    } catch (_) {
      if (ask != _ask || !mounted) return;
      setState(() {
        _error = tr("Couldn't load GIFs. Check the connection.", 'Kunne ikke laste GIF-er. Sjekk tilkoblingen.');
        _loading = false;
      });
    } finally {
      client.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: TextField(
                  controller: _q,
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    hintText: tr('Search GIFs', 'Søk etter GIF-er'),
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                  ),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _ids.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(_error ?? tr('No GIFs found.', 'Fant ingen GIF-er.'),
                                  textAlign: TextAlign.center, style: const TextStyle(color: Palette.inkSoft)),
                            ),
                          )
                        : GridView.count(
                            crossAxisCount: 3,
                            padding: const EdgeInsets.all(8),
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 6,
                            children: [
                              for (final id in _ids)
                                InkWell(
                                  onTap: () => Navigator.pop(context, id),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: ColoredBox(color: Colors.black12, child: GifImage(id, height: 110)),
                                  ),
                                ),
                            ],
                          ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('Powered by GIPHY', style: TextStyle(fontSize: 11, color: Palette.inkSoft, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      );
}

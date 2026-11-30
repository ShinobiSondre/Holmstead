import 'package:flutter/material.dart';

import 'game_controller.dart';
import 'i18n.dart';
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

  @override
  void dispose() {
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
                        child: SizedBox(width: 44, height: 44, child: Center(child: Text(emojis[i], style: const TextStyle(fontSize: 26)))),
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
                        hintText: tr('Write a message', 'Skriv en melding'),
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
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
                child: Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: theirs.contains(e)
                      ? BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Palette.accent, width: 2))
                      : null,
                  child: Text(e, style: const TextStyle(fontSize: 30)),
                ),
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

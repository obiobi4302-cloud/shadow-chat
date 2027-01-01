import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';

final nicknames = ValueNotifier<Map<String, String>>({});

String get nickKey => 'nick_${FirebaseAuth.instance.currentUser!.uid}';

Future<void> loadNicknames() async {
  final saved = await const FlutterSecureStorage().read(key: nickKey);
  nicknames.value =
      saved == null ? {} : Map<String, String>.from(jsonDecode(saved));
}

Future<void> saveNickname(String user, String nick) async {
  final map = Map<String, String>.from(nicknames.value);
  nick.isEmpty ? map.remove(user) : map[user] = nick;
  nicknames.value = map;
  await const FlutterSecureStorage().write(key: nickKey, value: jsonEncode(map));
}

class ContactName extends StatelessWidget {
  const ContactName(this.user, {super.key});
  final String user;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: nicknames,
      builder: (_, map, __) => Text(map[user] ?? '@$user'));
}

class Avatar extends StatelessWidget {
  const Avatar(this.user, {super.key});
  final String user;
  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: FirebaseFirestore.instance.doc('avatars/$user').snapshots(),
        builder: (_, snap) {
          final data = snap.data?.data()?['data'];
          return CircleAvatar(
            backgroundImage: data == null ? null : MemoryImage(base64Decode(data)),
            child: data == null ? const Icon(Icons.person) : null,
          );
        },
      );
}

class MyAvatar extends StatelessWidget {
  const MyAvatar(this.me, {super.key});
  final String me;

  Future<void> change(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 200,
          maxHeight: 200,
          imageQuality: 60);
      if (file == null) return;
      await FirebaseFirestore.instance.doc('avatars/$me').set({
        'uid': FirebaseAuth.instance.currentUser!.uid,
        'data': base64Encode(await file.readAsBytes()),
      });
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not change photo')));
    }
  }

  @override
  Widget build(BuildContext context) =>
      IconButton(onPressed: () => change(context), icon: Avatar(me));
}

class ContactTile extends StatefulWidget {
  const ContactTile(this.me, this.other, this.open, {super.key});
  final String me, other;
  final VoidCallback open;
  @override
  State<ContactTile> createState() => _ContactTileState();
}

class _ContactTileState extends State<ContactTile> {
  DocumentReference<Map<String, dynamic>> get chat {
    final members = [widget.me, widget.other]..sort();
    return FirebaseFirestore.instance.doc('chats/${members.join('.')}');
  }

  @override
  void initState() {
    super.initState();
    loadNicknames();
  }

  Future<void> rename() async {
    final input =
        TextEditingController(text: nicknames.value[widget.other] ?? '');
    final nick = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Nickname'),
        content: TextField(controller: input, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, input.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (nick != null) await saveNickname(widget.other, nick);
  }

  Future<void> deleteChat() async {
    final messenger = ScaffoldMessenger.of(context);
    final ref = chat;
    final me = widget.me;
    try {
      final docs = (await ref.collection('messages').get()).docs;
      for (var i = 0; i < docs.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final d in docs.skip(i).take(400)) {
          batch.update(d.reference, {
            'hidden': FieldValue.arrayUnion([me])
          });
        }
        await batch.commit();
      }
      await ref.set({
        'cleared': {me: FieldValue.serverTimestamp()}
      }, SetOptions(merge: true));
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Could not delete chat')));
    }
  }

  void menu() => showModalBottomSheet(
        context: context,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
                title: const Text('Set nickname'),
                onTap: () {
                  Navigator.pop(sheet);
                  rename();
                }),
            ListTile(
                title: const Text('Delete chat'),
                onTap: () {
                  Navigator.pop(sheet);
                  deleteChat();
                }),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: chat.snapshots(),
        builder: (_, snap) {
          final data = snap.data?.data();
          final at = data?['at'] as Timestamp?;
          final cleared = (data?['cleared'] as Map?)?[widget.me] as Timestamp?;
          if (at != null && cleared != null && at.compareTo(cleared) <= 0) {
            return const SizedBox.shrink();
          }
          return ListTile(
            leading: Avatar(widget.other),
            title: ContactName(widget.other),
            onTap: widget.open,
            onLongPress: menu,
          );
        },
      );
}

class SettingsButton extends StatelessWidget {
  const SettingsButton(this.me, {super.key});
  final String me;

  @override
  Widget build(BuildContext context) => IconButton(
        icon: const Icon(Icons.settings),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Settings')),
              body: Center(
                child: Column(children: [
                  const SizedBox(height: 40),
                  Transform.scale(scale: 2.5, child: MyAvatar(me)),
                  const SizedBox(height: 50),
                  Text('@$me', style: const TextStyle(fontSize: 22)),
                  const SizedBox(height: 8),
                  const Text('Tap the photo to change it'),
                ]),
              ),
            ),
          ),
        ),
      );
}

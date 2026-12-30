import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

const photoTag = '\u0001img:';

// Firebase er google-services.json theke 4 ta man boshan
const options = FirebaseOptions(
  apiKey: 'AIzaSyBlA9dzM23OYhY6HrBvunkBmRuYFqRXMUI',
  appId: '1:454525209651:android:e2e484543fbf614724a746',
  messagingSenderId: '454525209651',
  projectId: 'shadow-chat-983ac',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: options);
  runApp(const MaterialApp(title: 'ShadowChat', home: Gate()));
}

class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (_, auth) {
          final user = auth.data;
          if (user == null) return const Login();
          return StreamBuilder(
            key: ValueKey(user.uid),
            stream: FirebaseFirestore.instance.doc('users/${user.uid}').snapshots(),
            builder: (_, snap) {
              if (!snap.hasData) {
                return const Scaffold(body: Center(child: CircularProgressIndicator()));
              }
              final name = snap.data!.data()?['username'];
              return name == null ? const PickName() : Home(name);
            },
          );
        },
      );
}

void say(BuildContext c, String text) {
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));
  }
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final email = TextEditingController(), pass = TextEditingController();

  Future<void> go(bool isNew) async {
    final auth = FirebaseAuth.instance;
    try {
      isNew
          ? await auth.createUserWithEmailAndPassword(
              email: email.text.trim(), password: pass.text)
          : await auth.signInWithEmailAndPassword(
              email: email.text.trim(), password: pass.text);
    } on FirebaseAuthException catch (e) {
      if (mounted) say(context, e.message ?? 'Login hoyni');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ShadowChat')),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email')),
          TextField(
              controller: pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password')),
          const SizedBox(height: 24),
          FilledButton(onPressed: () => go(false), child: const Text('Login')),
          TextButton(onPressed: () => go(true), child: const Text('Notun account')),
        ]),
      );
}

class PickName extends StatefulWidget {
  const PickName({super.key});
  @override
  State<PickName> createState() => _PickNameState();
}

class _PickNameState extends State<PickName> {
  final input = TextEditingController();

  Future<void> save() async {
    final name = input.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(name)) {
      say(context, '3-20 ta a-z, 0-9 ba _ din');
      return;
    }
    final db = FirebaseFirestore.instance;
    final uid = FirebaseAuth.instance.currentUser!.uid;
    try {
      final batch = db.batch();
      batch.set(db.doc('usernames/$name'), {'uid': uid});
      batch.set(db.doc('users/$uid'), {'username': name});
      await batch.commit();
    } on FirebaseException {
      if (mounted) say(context, 'Ei name neya ache, ba net somossa');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Username din')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            TextField(controller: input),
            const SizedBox(height: 24),
            FilledButton(onPressed: save, child: const Text('Save')),
          ]),
        ),
      );
}

final x25519 = X25519();

Future<SimpleKeyPair> myKeys() async {
  const store = FlutterSecureStorage();
  final id = 'sk_${FirebaseAuth.instance.currentUser!.uid}';
  final saved = await store.read(key: id);
  if (saved != null) return x25519.newKeyPairFromSeed(base64Decode(saved));
  final pair = await x25519.newKeyPair();
  await store.write(key: id, value: base64Encode(await pair.extractPrivateKeyBytes()));
  return pair;
}

class Home extends StatefulWidget {
  const Home(this.name, {super.key});
  final String name;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String result = '';
  late final chats = FirebaseFirestore.instance
      .collection('chats')
      .where('members', arrayContains: widget.name)
      .snapshots();

  @override
  void initState() {
    super.initState();
    publishKey();
  }

  Future<void> publishKey() async {
    try {
      final pub = await (await myKeys()).extractPublicKey();
      await FirebaseFirestore.instance.doc('keys/${widget.name}').set({
        'uid': FirebaseAuth.instance.currentUser!.uid,
        'key': base64Encode(pub.bytes),
      });
    } catch (e) {
      if (mounted) say(context, 'Key toiri hoyni: $e');
    }
  }

  void open(String other) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => ChatPage(widget.name, other)));

  Future<void> search(String q) async {
    final name = q.trim().toLowerCase().replaceAll('@', '');
    if (name.isEmpty || name.contains('/')) return;
    if (name == widget.name) {
      say(context, 'Eta apnar nijer name');
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance.doc('usernames/$name').get();
      if (!mounted) return;
      setState(() => result = doc.exists ? '' : 'Kauke paoa jayni');
      if (doc.exists) open(name);
    } on FirebaseException {
      if (mounted) say(context, 'Khuja jayni, net dekhun');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('@${widget.name}'), actions: [
          IconButton(
              onPressed: FirebaseAuth.instance.signOut,
              icon: const Icon(Icons.logout)),
        ]),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                onSubmitted: search,
                decoration: const InputDecoration(labelText: 'Username khujun')),
          ),
          Text(result),
          Expanded(
            child: StreamBuilder(
              stream: chats,
              builder: (_, snap) => ListView(children: [
                for (final d in snap.data?.docs ?? [])
                  for (final m in List<String>.from(d['members']))
                    if (m != widget.name)
                      ListTile(
                          leading: const Icon(Icons.lock),
                          title: Text('@$m'),
                          onTap: () => open(m)),
              ]),
            ),
          ),
        ]),
      );
}

class ChatPage extends StatefulWidget {
  const ChatPage(this.me, this.other, {super.key});
  final String me, other;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  final aes = AesGcm.with256bits();
  final opened = <String, Future<String>>{};
  SecretKey? secret;

  late final members = [widget.me, widget.other]..sort();
  late final chatId = members.join('.');
  late final chat = FirebaseFirestore.instance.doc('chats/$chatId');
  late final messages =
      chat.collection('messages').orderBy('at', descending: true).snapshots();

  @override
  void initState() {
    super.initState();
    prepare();
  }

  Future<void> prepare() async {
    try {
      final doc = await FirebaseFirestore.instance.doc('keys/${widget.other}').get();
      if (!doc.exists) {
        if (mounted) say(context, 'Onno user ke notun app e ekbar login korte hobe');
        return;
      }
      final shared = await x25519.sharedSecretKey(
        keyPair: await myKeys(),
        remotePublicKey: SimplePublicKey(base64Decode(doc['key']), type: KeyPairType.x25519),
      );
      final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
          .deriveKey(secretKey: shared, info: utf8.encode(chatId), nonce: const []);
      if (mounted) setState(() => secret = key);
    } catch (e) {
      if (mounted) say(context, 'Chat khola jayni: $e');
    }
  }

  Future<String> decrypt(String data, String from) async {
    try {
      final box = SecretBox.fromConcatenation(base64Decode(data),
          nonceLength: 12, macLength: 16);
      final clear = await aes.decrypt(box, secretKey: secret!, aad: utf8.encode(from));
      return utf8.decode(clear);
    } catch (_) {
      return 'Ei message pora jacche na';
    }
  }

  Future<void> sendPhoto() async {
    if (secret == null) return;
    final file = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 50);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 500000) {
      if (mounted) say(context, 'Photo ta onek boro');
      return;
    }
    await send(photoTag + base64Encode(bytes));
  }

  Future<void> send([String? photo]) async {
    final text = photo ?? input.text.trim();
    if (text.isEmpty || secret == null) return;
    if (photo == null) input.clear();
    try {
      final box = await aes.encrypt(utf8.encode(text),
          secretKey: secret!, aad: utf8.encode(widget.me));
      final batch = FirebaseFirestore.instance.batch();
      batch.set(chat, {'members': members});
      batch.set(chat.collection('messages').doc(), {
        'from': widget.me,
        'data': base64Encode(box.concatenation()),
        'at': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    } catch (e) {
      if (mounted) say(context, 'Message jayni: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('@${widget.other}')),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: secret == null
                  ? const Center(child: Text('Opekkha korun...'))
                  : StreamBuilder(
                      stream: messages,
                      builder: (_, snap) {
                        final docs = snap.data?.docs ?? [];
                        return ListView.builder(
                          reverse: true,
                          itemCount: docs.length,
                          itemBuilder: (_, i) {
                            final d = docs[i];
                            final mine = d['from'] == widget.me;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Card(
                                color: mine ? const Color(0xFFE5DBFF) : null,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: FutureBuilder<String>(
                                    future: opened.putIfAbsent(
                                        d.id, () => decrypt(d['data'], d['from'])),
                                    builder: (_, t) {
                                      final v = t.data ?? '...';
                                      return v.startsWith(photoTag)
                                          ? Image.memory(
                                              base64Decode(v.substring(photoTag.length)),
                                              width: 220,
                                              gaplessPlayback: true)
                                          : Text(v);
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                IconButton(onPressed: sendPhoto, icon: const Icon(Icons.photo)),
                Expanded(
                    child: TextField(
                        controller: input,
                        decoration: const InputDecoration(hintText: 'Message likhun'))),
                IconButton(onPressed: () => send(), icon: const Icon(Icons.send)),
              ]),
            ),
          ]),
        ),
      );
}

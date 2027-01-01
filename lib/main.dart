import 'dart:async';
import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'call.dart';
import 'photo.dart';
import 'update.dart';
import 'push.dart';

const voiceTag = '\u0001voice:';
final player = AudioPlayer();

const photoTag = '\u0001img:';

const options = FirebaseOptions(
  apiKey: 'AIzaSyBlA9dzM23OYhY6HrBvunkBmRuYFqRXMUI',
  appId: '1:454525209651:android:e2e484543fbf614724a746',
  messagingSenderId: '454525209651',
  projectId: 'shadow-chat-983ac',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: options);
  runApp(const MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ShadowChat', home: UpdateCheck(Gate())));
}

class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (_, auth) {
          if (auth.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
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
    final job = keyJob = Completer<void>();
    final password = pass.text;
    try {
      final result = isNew
          ? await auth.createUserWithEmailAndPassword(
              email: email.text.trim(), password: pass.text)
          : await auth.signInWithEmailAndPassword(
              email: email.text.trim(), password: pass.text);
      // Same password gives the same key, so messages survive a reinstall
      final uid = result.user!.uid;
      final seed = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 50000, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: utf8.encode(uid));
      await const FlutterSecureStorage()
          .write(key: 'key2_$uid', value: base64Encode(await seed.extractBytes()));
    } on FirebaseAuthException catch (e) {
      if (mounted) say(context, e.message ?? 'Login failed');
    } finally {
      job.complete();
    }
  }

  Future<void> forgot() async {
    final address = email.text.trim();
    if (address.isEmpty) return say(context, 'Type your email first');
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: address);
      if (mounted) say(context, 'Check your email (and spam) for the reset link');
    } on FirebaseAuthException catch (e) {
      if (mounted) say(context, e.message ?? 'Could not send the email');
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
          TextButton(onPressed: () => go(true), child: const Text('Create account')),
          TextButton(onPressed: forgot, child: const Text('Forgot password?')),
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
      say(context, 'Use 3-20 characters: a-z, 0-9 or _');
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
      if (mounted) say(context, 'Username is taken, or check your internet');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Choose a username')),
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
Completer<void>? keyJob;

Future<SimpleKeyPair> myKeys() async {
  await keyJob?.future;
  final saved = await const FlutterSecureStorage()
      .read(key: 'key2_${FirebaseAuth.instance.currentUser!.uid}');
  if (saved == null) throw StateError('no key');
  return x25519.newKeyPairFromSeed(base64Decode(saved));
}

DateTime? timeOf(Map data, String field, String name) =>
    ((data[field] as Map?)?[name] as Timestamp?)?.toDate();

bool isAfter(Timestamp? a, DateTime? b) =>
    a != null && (b == null || a.toDate().isAfter(b));

class Home extends StatefulWidget {
  const Home(this.name, {super.key});
  final String name;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String result = '';
  StreamSubscription? sub, calls;
  bool inCall = false;
  List<String> people = [];

  @override
  void initState() {
    super.initState();
    publishKey();
    setupPush(widget.name);
    final callDoc = FirebaseFirestore.instance.doc('calls/${widget.name}');
    calls = callDoc.snapshots(includeMetadataChanges: true).listen((s) async {
      final data = s.data();
      if (data == null || inCall || s.metadata.isFromCache || !mounted) return;
      inCall = true;
      await Navigator.push(context, MaterialPageRoute(
          builder: (_) => CallPage(data['from'],
              video: data['video'], offer: data['offer'], doc: callDoc)));
      inCall = false;
    });
    sub = FirebaseFirestore.instance
        .collection('chats')
        .where('members', arrayContains: widget.name)
        .snapshots()
        .listen((snap) {
      for (final d in snap.docs) {
        final data = d.data();
        if (!d.metadata.hasPendingWrites &&
            isAfter(data['at'], timeOf(data, 'delivered', widget.name))) {
          d.reference.set({
            'delivered': {widget.name: FieldValue.serverTimestamp()}
          }, SetOptions(merge: true));
        }
      }
      if (mounted) {
        setState(() => people = [
              for (final d in snap.docs)
                for (final m in List<String>.from(d['members']))
                  if (m != widget.name) m
            ]);
      }
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    calls?.cancel();
    super.dispose();
  }

  Future<void> publishKey() async {
    try {
      final pub = await (await myKeys()).extractPublicKey();
      await FirebaseFirestore.instance.doc('keys/${widget.name}').set({
        'uid': FirebaseAuth.instance.currentUser!.uid,
        'key': base64Encode(pub.bytes),
      });
    } on FirebaseException {
      if (mounted) say(context, 'Check your internet connection');
    } catch (_) {
      if (mounted) say(context, 'Please log in again');
      await FirebaseAuth.instance.signOut();
    }
  }

  void open(String other) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => ChatPage(widget.name, other)));

  Future<void> search(String q) async {
    final name = q.trim().toLowerCase().replaceAll('@', '');
    if (name.isEmpty || name.contains('/')) return;
    if (name == widget.name) return say(context, 'That is your own username');
    try {
      final doc = await FirebaseFirestore.instance.doc('usernames/$name').get();
      if (!mounted) return;
      setState(() => result = doc.exists ? '' : 'User not found');
      if (doc.exists) open(name);
    } on FirebaseException {
      if (mounted) say(context, 'Search failed, check your internet');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('@${widget.name}'), actions: [
          IconButton(
              onPressed: () => logout(widget.name),
              icon: const Icon(Icons.logout)),
        ]),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                onSubmitted: search,
                decoration: const InputDecoration(labelText: 'Search username')),
          ),
          Text(result),
          Expanded(
            child: ListView(children: [
              for (final m in people)
                ListTile(
                    leading: const Icon(Icons.lock),
                    title: Text('@$m'),
                    onTap: () => open(m)),
            ]),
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
  DocumentReference? editing;

  late final members = [widget.me, widget.other]..sort();
  late final chatId = members.join('.');
  late final chat = FirebaseFirestore.instance.doc('chats/$chatId');
  late final messages = chat
      .collection('messages')
      .orderBy('at', descending: true)
      .snapshots(includeMetadataChanges: true);
  late final info = FirebaseFirestore.instance
      .collection('chats')
      .where('members', arrayContains: widget.me)
      .snapshots();

  final recorder = AudioRecorder();
  bool recording = false;
  Timer? limit;

  @override
  void initState() {
    super.initState();
    prepare();
  }

  @override
  void dispose() {
    limit?.cancel();
    recorder.dispose();
    player.stop();
    super.dispose();
  }

  void call(bool video) => Navigator.push(context, MaterialPageRoute(
      builder: (_) => CallPage(widget.other,
          video: video,
          me: widget.me,
          doc: FirebaseFirestore.instance.doc('calls/${widget.other}'))));

  Future<void> record() async {
    if (secret == null) return;
    try {
      if (recording) {
        limit?.cancel();
        setState(() => recording = false);
        final path = await recorder.stop();
        if (path == null) return;
        final bytes = await XFile(path).readAsBytes();
        await send(voiceTag + base64Encode(bytes));
      } else {
        if (!await recorder.hasPermission()) return;
        final dir = await getTemporaryDirectory();
        await recorder.start(
            const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 32000),
            path: '${dir.path}/voice.m4a');
        setState(() => recording = true);
        limit = Timer(const Duration(seconds: 60), record);
      }
    } catch (e) {
      if (mounted) say(context, 'Voice message failed: $e');
    }
  }

  Future<void> prepare() async {
    try {
      final doc = await FirebaseFirestore.instance.doc('keys/${widget.other}').get();
      if (!doc.exists) {
        if (mounted) say(context, 'The other user must log in to the new app first');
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
      if (mounted) say(context, 'Could not open chat: $e');
    }
  }

  Future<String> decrypt(String data, String from) async {
    try {
      final box = SecretBox.fromConcatenation(base64Decode(data),
          nonceLength: 12, macLength: 16);
      final clear = await aes.decrypt(box, secretKey: secret!, aad: utf8.encode(from));
      return utf8.decode(clear);
    } catch (_) {
      return 'This message cannot be read';
    }
  }

  Future<void> sendPhoto() async {
    if (secret == null) return;
    final file = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 50);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 500000) {
      if (mounted) say(context, 'This photo is too large');
      return;
    }
    await send(photoTag + base64Encode(bytes));
  }

  Future<void> send([String? photo]) async {
    final text = photo ?? input.text.trim();
    if (text.isEmpty || secret == null) return;
    final old = photo == null ? editing : null;
    if (photo == null) {
      input.clear();
      setState(() => editing = null);
    }
    try {
      final box = await aes.encrypt(utf8.encode(text),
          secretKey: secret!, aad: utf8.encode(widget.me));
      final data = base64Encode(box.concatenation());
      if (old != null) return await old.update({'data': data, 'edited': true});
      final batch = FirebaseFirestore.instance.batch();
      batch.set(chat, {'members': members, 'at': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
      batch.set(chat.collection('messages').doc(),
          {'from': widget.me, 'data': data, 'at': FieldValue.serverTimestamp()});
      await batch.commit();
      sendPush(widget.other, 'message');
    } catch (e) {
      if (mounted) say(context, 'Message not sent: $e');
    }
  }

  void menu(DocumentReference ref, bool mine, bool deleted, String text) {
    showModalBottomSheet(
      context: context,
      builder: (sheet) {
        Widget item(String label, void Function() action) => ListTile(
            title: Text(label),
            onTap: () {
              Navigator.pop(sheet);
              action();
            });
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (mine && !deleted && !text.startsWith(photoTag) && !text.startsWith(voiceTag))
              item('Edit', () {
                setState(() => editing = ref);
                input.text = text;
              }),
            item('Delete for me', () => ref.update({
                  'hidden': FieldValue.arrayUnion([widget.me])
                })),
            if (mine && !deleted)
              item('Delete for everyone',
                  () => ref.update({'data': '', 'deleted': true})),
          ]),
        );
      },
    );
  }

  Widget bubble(QueryDocumentSnapshot<Map<String, dynamic>> d, Map state) {
    final m = d.data();
    final mine = m['from'] == widget.me;
    final deleted = m['deleted'] == true;
    final at = m['at'] as Timestamp?;
    Widget? tick;
    if (mine) {
      if (d.metadata.hasPendingWrites || at == null) {
        tick = const Icon(Icons.schedule, size: 16);
      } else if (!isAfter(at, timeOf(state, 'read', widget.other)) &&
          timeOf(state, 'read', widget.other) != null) {
        tick = const Icon(Icons.done_all, size: 16, color: Colors.red);
      } else if (!isAfter(at, timeOf(state, 'delivered', widget.other)) &&
          timeOf(state, 'delivered', widget.other) != null) {
        tick = const Icon(Icons.done_all, size: 16);
      } else {
        tick = const Icon(Icons.done, size: 16);
      }
    }
    return FutureBuilder<String>(
      future: deleted
          ? Future.value('This message was deleted')
          : opened.putIfAbsent(d.id + m['data'], () => decrypt(m['data'], m['from'])),
      builder: (_, t) {
        final v = t.data ?? '...';
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onLongPress: () => menu(d.reference, mine, deleted, v),
            child: Card(
              color: mine ? const Color(0xFFE5DBFF) : null,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  v.startsWith(photoTag) && !deleted
                      ? PhotoBubble(base64Decode(v.substring(photoTag.length)),
                          width: 220, gaplessPlayback: true)
                      : v.startsWith(voiceTag) && !deleted
                          ? TextButton.icon(
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('Voice message'),
                              onPressed: () => player.play(BytesSource(
                                  base64Decode(v.substring(voiceTag.length)),
                                  mimeType: 'audio/mp4')))
                          : Text(v),
                  if (m['edited'] == true && !deleted)
                    const Text('edited', style: TextStyle(fontSize: 11)),
                  tick ?? const SizedBox.shrink(),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  void markRead(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, Map state) {
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final theirs = docs.where((d) => d['from'] == widget.other);
    if (theirs.isEmpty) return;
    if (!isAfter(theirs.first['at'], timeOf(state, 'read', widget.me))) return;
    chat.set({
      'delivered': {widget.me: FieldValue.serverTimestamp()},
      'read': {widget.me: FieldValue.serverTimestamp()},
    }, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('@${widget.other}'), actions: [
          IconButton(onPressed: () => call(false), icon: const Icon(Icons.call)),
          IconButton(onPressed: () => call(true), icon: const Icon(Icons.videocam)),
        ]),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: secret == null
                  ? const Center(child: Text('Please wait...'))
                  : StreamBuilder(
                      stream: info,
                      builder: (_, chats) {
                        final found = chats.data?.docs.where((d) => d.id == chatId);
                        final doc = found == null || found.isEmpty ? null : found.first;
                        final Map state = doc?.data() ?? {};
                        return StreamBuilder(
                          stream: messages,
                          builder: (_, snap) {
                            final all = snap.data?.docs ?? [];
                            if (doc != null && !doc.metadata.hasPendingWrites) {
                              markRead(all, state);
                            }
                            final docs = all
                                .where((d) => !((d.data()['hidden'] as List?)
                                        ?.contains(widget.me) ??
                                    false))
                                .toList();
                            return ListView.builder(
                              reverse: true,
                              itemCount: docs.length,
                              itemBuilder: (_, i) => bubble(docs[i], state),
                            );
                          },
                        );
                      },
                    ),
            ),
            if (editing != null)
              ListTile(
                  title: const Text('Editing message'),
                  trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        setState(() => editing = null);
                        input.clear();
                      })),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                IconButton(onPressed: sendPhoto, icon: const Icon(Icons.photo)),
                Expanded(
                    child: TextField(
                        controller: input,
                        decoration: const InputDecoration(hintText: 'Type a message'))),
                IconButton(
                    onPressed: record,
                    icon: Icon(recording ? Icons.stop_circle : Icons.mic,
                        color: recording ? Colors.red : null)),
                IconButton(onPressed: () => send(), icon: const Icon(Icons.send)),
              ]),
            ),
          ]),
        ),
      );
}

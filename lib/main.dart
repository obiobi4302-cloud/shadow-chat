import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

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
  runApp(const MaterialApp(title: 'Shadow Chat', home: Gate()));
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
        appBar: AppBar(title: const Text('Shadow Chat')),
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

class Home extends StatefulWidget {
  const Home(this.name, {super.key});
  final String name;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String result = '';

  Future<void> search(String q) async {
    final name = q.trim().toLowerCase();
    if (name.isEmpty || name.contains('/')) return;
    try {
      final doc = await FirebaseFirestore.instance.doc('usernames/$name').get();
      if (mounted) {
        setState(() => result = doc.exists ? '@$name paoa geche' : 'Kauke paoa jayni');
      }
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
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            TextField(
                onSubmitted: search,
                decoration: const InputDecoration(labelText: 'Username khujun')),
            const SizedBox(height: 16),
            Text(result),
          ]),
        ),
      );
}

import 'dart:async';
import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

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
      title: 'ShadowChat', home: Gate()));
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
  State<Login

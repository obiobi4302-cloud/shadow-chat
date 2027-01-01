import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

const pushServer = 'https://shadowchat-push.obiobi4302.workers.dev';

Future<void> setupPush(String name) async {
  try {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    Future<void> save(String token) =>
        FirebaseFirestore.instance.doc('tokens/$name').set({
          'uid': FirebaseAuth.instance.currentUser!.uid,
          'token': token,
        });
    final token = await messaging.getToken();
    if (token != null) await save(token);
    messaging.onTokenRefresh.listen((t) {
      if (FirebaseAuth.instance.currentUser != null) save(t).catchError((_) {});
    });
  } catch (_) {
    // No internet: it is saved the next time the app opens
  }
}

Future<void> sendPush(String to, String type) async {
  try {
    final idToken = await FirebaseAuth.instance.currentUser!.getIdToken();
    final client = HttpClient();
    final request = await client.postUrl(Uri.parse(pushServer));
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'to': to, 'type': type}));
    final response = await request.close();
    await response.drain();
    client.close();
  } catch (_) {
    // The message or call still works without a notification
  }
}

Future<void> logout(String name) async {
  try {
    await FirebaseFirestore.instance
        .doc('tokens/$name')
        .delete()
        .timeout(const Duration(seconds: 3));
  } catch (_) {}
  await FirebaseAuth.instance.signOut();
}

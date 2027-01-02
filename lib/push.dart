import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'main.dart' show options;

const pushServer = 'https://shadowchat-push.obiobi4302.workers.dev';

@pragma('vm:entry-point')
Future<void> onBackgroundPush(RemoteMessage message) async {
  await Firebase.initializeApp(options: options);
  final data = message.data;
  final from = data['from'], to = data['to'];
  if (from == null || to == null) return;
  if (data['type'] == 'call') {
    await FlutterCallkitIncoming.showCallkitIncoming(CallKitParams(
      id: '6f1c2a34-9b7d-4e21-a5c8-1d2e3f4a5b6c',
      nameCaller: '@$from',
      appName: 'ShadowChat',
      handle: 'ShadowChat call',
      type: 0,
      duration: 30000,
      android: const AndroidParams(
  isCustomNotification: true,
  ringtonePath: 'system_ringtone_default',
),
    ));
    return;
  }
  // The message reached this phone: mark it as delivered (2 ticks)
  if (await FirebaseAuth.instance.authStateChanges().first == null) return;
  final members = [from as String, to as String]..sort();
  await FirebaseFirestore.instance.doc('chats/${members.join('.')}').set({
    'members': members,
    'delivered': {to: FieldValue.serverTimestamp()},
  }, SetOptions(merge: true));
}

Future<void> setupPush(String name) async {
  try {
    FirebaseMessaging.onBackgroundMessage(onBackgroundPush);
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
    await FlutterCallkitIncoming.endAllCalls();
    if (await FlutterCallkitIncoming.canUseFullScreenIntent() == false) {
      await FlutterCallkitIncoming.requestFullIntentPermission();
    }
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

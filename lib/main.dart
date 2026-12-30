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

Future

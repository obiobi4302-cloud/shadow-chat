import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'push.dart';

class CallPage extends StatefulWidget {
  const CallPage(this.other, {super.key, required this.video, required this.doc, this.offer, this.me});
  final String other;
  final bool video;
  final DocumentReference<Map<String, dynamic>> doc;
  final String? offer; // set for an incoming call
  final String? me; // set for an outgoing call
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  final local = RTCVideoRenderer(), remote = RTCVideoRenderer();
  RTCPeerConnection? pc;
  MediaStream? stream;
  StreamSubscription? sub;
  String status = 'Connecting...';
  bool accepted = false, muted = false, closed = false, created = false;

  bool get incoming => widget.offer != null;

  @override
  void initState() {
    super.initState();
    if (incoming) {
      status = 'Incoming call';
      watch();
    } else {
      start();
    }
  }

  void watch() {
    sub = widget.doc.snapshots(includeMetadataChanges: true).listen((s) async {
      if (s.metadata.hasPendingWrites) return;
      final data = s.data();
      if (data == null) {
        if (!s.metadata.isFromCache) close();
      } else if (!incoming && data['answer'] != null && !accepted) {
        accepted = true;
        await pc?.setRemoteDescription(RTCSessionDescription(data['answer'], 'answer'));
      }
    }, onError: (_) => close());
  }

  Future<void> start() async {
    setState(() {
      accepted = incoming;
      status = 'Connecting...';
    });
    try {
      await local.initialize();
      await remote.initialize();
      stream = await navigator.mediaDevices
          .getUserMedia({'audio': true, 'video': widget.video});
      local.srcObject = stream;
      pc = await createPeerConnection({
        'iceServers': [{'urls': 'stun:stun.l.google.com:19302'}],
        'sdpSemantics': 'unified-plan',
      });
      for (final t in stream!.getTracks()) {
        await pc!.addTrack(t, stream!);
      }
      pc!.onTrack = (e) {
        if (e.streams.isNotEmpty && mounted) {
          setState(() => remote.srcObject = e.streams.first);
        }
      };
      pc!.onConnectionState = (s) {
        if (!mounted || closed) return;
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          setState(() => status = 'Connected');
        } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          setState(() => status = 'Connection failed, try another network');
        }
      };
      final gathered = Completer<void>();
      pc!.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
            !gathered.isCompleted) {
          gathered.complete();
        }
      };
      if (incoming) {
        await pc!.setRemoteDescription(RTCSessionDescription(widget.offer, 'offer'));
      }
      await pc!.setLocalDescription(
          incoming ? await pc!.createAnswer() : await pc!.createOffer());
      await gathered.future.timeout(const Duration(seconds: 3), onTimeout: () {});
      final sdp = (await pc!.getLocalDescription())!.sdp;
      if (closed) return;
      if (incoming) {
        await widget.doc.update({'answer': sdp});
      } else {
        await widget.doc.set({'from': widget.me, 'video': widget.video, 'offer': sdp});
        created = true;
        sendPush(widget.other, 'call');
        if (closed) {
          await widget.doc.delete();
          return;
        }
        setState(() => status = 'Ringing...');
        watch();
      }
    } catch (e) {
      if (mounted) setState(() => status = 'Call failed (user may be busy): $e');
    }
  }

  void close() {
    if (!closed && mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    closed = true;
    sub?.cancel();
    if (incoming || created) widget.doc.delete().catchError((_) {});
    stream?.getTracks().forEach((t) => t.stop());
    stream?.dispose();
    pc?.close();
    local.dispose();
    remote.dispose();
    super.dispose();
  }

  Widget round(IconData icon, Color color, VoidCallback onTap) =>
      FloatingActionButton(
          heroTag: null, backgroundColor: color, onPressed: onTap, child: Icon(icon));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('@${widget.other}')),
        body: Stack(children: [
          if (widget.video && remote.srcObject != null)
            Positioned.fill(child: RTCVideoView(remote)),
          if (widget.video && local.srcObject != null)
            Positioned(
                top: 16, right: 16, width: 110, height: 160,
                child: RTCVideoView(local, mirror: true)),
          Center(child: Text(status, style: const TextStyle(fontSize: 20))),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                if (incoming && !accepted) round(Icons.call, Colors.green, start),
                if (accepted || !incoming)
                  round(muted ? Icons.mic_off : Icons.mic, Colors.grey, () {
                    setState(() => muted = !muted);
                    stream?.getAudioTracks().forEach((t) => t.enabled = !muted);
                  }),
                round(Icons.call_end, Colors.red, close),
              ]),
            ),
          ),
        ]),
      );
}

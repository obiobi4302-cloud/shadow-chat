import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const appBuild = int.fromEnvironment('BUILD');

class UpdateCheck extends StatefulWidget {
  const UpdateCheck(this.child, {super.key});
  final Widget child;
  @override
  State<UpdateCheck> createState() => _UpdateCheckState();
}

class _UpdateCheckState extends State<UpdateCheck> {
  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    try {
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse(
          'https://api.github.com/repos/obiobi4302-cloud/shadow-chat/releases/latest'));
      request.headers.set(HttpHeaders.userAgentHeader, 'ShadowChat');
      final response = await request.close();
      final data = jsonDecode(await response.transform(utf8.decoder).join());
      client.close();
      final latest = int.parse((data['tag_name'] as String).substring(1));
      if (latest <= appBuild || !mounted) return;
      final url = Uri.parse(data['assets'][0]['browser_download_url']);
      showDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Update available'),
          content: const Text('Download the new version, then tap it to install.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog), child: const Text('Later')),
            FilledButton(
                onPressed: () => launchUrl(url, mode: LaunchMode.externalApplication),
                child: const Text('Update')),
          ],
        ),
      );
    } catch (_) {
      // No internet or no release yet
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

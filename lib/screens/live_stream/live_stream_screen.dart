// Web preview stub.
//
// The real LiveStreamScreen uses agora_rtc_engine + flutter_svga, which are
// native-only plugins with no web implementation. This stub keeps the exact
// same constructor signature as the original screen so every call site in
// home_tab.dart works unmodified — it just shows a friendly message instead
// of live video.

import 'package:flutter/material.dart';

class LiveStreamScreen extends StatelessWidget {
  final String appId;
  final String channelName;
  final String token;
  final int uid;
  final bool isBroadcaster;
  final String broadcasterName;
  final String? broadcasterAvatar;
  final String myFirebaseUid;

  const LiveStreamScreen({
    Key? key,
    required this.appId,
    required this.channelName,
    required this.token,
    required this.uid,
    required this.isBroadcaster,
    required this.broadcasterName,
    required this.myFirebaseUid,
    this.broadcasterAvatar,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Live Stream')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_rounded, size: 56, color: Colors.grey),
              const SizedBox(height: 16),
              const Text(
                'Live streaming isn\'t available in this web preview.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'This feature uses native video/animation plugins that only run on Android/iOS. Try it in the mobile app build.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

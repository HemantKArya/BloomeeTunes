import 'dart:developer';

import 'package:url_launcher/url_launcher.dart';

Future<void> launch_Url(_url) async {
  if (!await launchUrl(_url, mode: LaunchMode.externalApplication)) {
    log('Could not launch $_url', name: "launch_Url");
  }
}

Future<void> openUpdateUrl(String url, void Function() onFailure) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (error) {
    log('Update link failed: $error', name: 'Updates');
  }
  onFailure();
}

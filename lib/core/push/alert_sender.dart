import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// What the alerts server can be asked to announce. The names match
/// `alerts-server/lib/events.js`.
enum AlertType {
  newReport('new_report'),
  reportReviewed('report_reviewed'),
  approvalRequested('approval_requested'),
  incomeForm('income_form'),
  signRequest('sign_request'),
  incomeFormChanged('income_form_changed'),
  pledgeMade('pledge_made'),
  pledgeChanged('pledge_changed'),
  givingRecorded('giving_recorded'),
  announcement('announcement'),
  event('event'),
  prayerShared('prayer_shared');

  const AlertType(this.value);

  final String value;
}

/// Tells the alerts server that something was just saved, so it can notify
/// people's phones.
///
/// Only the kind of thing and the record's id are sent, with the person's
/// sign-in token. The server reads the record itself and decides who is told and
/// in what words. Sending is never waited for and never fails what was saved: if
/// there is no connection, that alert is simply missed (the news is still in the
/// app, and in the bell).
class AlertSender {
  AlertSender({
    required this.serverUrl,
    required Future<String?> Function() idToken,
    http.Client? client,
  })  : _idToken = idToken,
        _client = client;

  /// The server's address. While empty, nothing is sent.
  final String serverUrl;
  final Future<String?> Function() _idToken;
  final http.Client? _client;

  void send(AlertType type, String id) {
    if (serverUrl.isEmpty || id.isEmpty) return;
    unawaited(deliver(type, id));
  }

  /// The request itself. Returns whether the server accepted it.
  Future<bool> deliver(AlertType type, String id) async {
    try {
      final token = await _idToken();
      if (token == null) return false;
      final client = _client ?? http.Client();
      try {
        final response = await client
            .post(
              Uri.parse('$serverUrl/api/notify'),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'type': type.value, 'id': id}),
            )
            .timeout(const Duration(seconds: 30));
        return response.statusCode == 200;
      } finally {
        if (_client == null) client.close();
      }
    } catch (_) {
      return false;
    }
  }
}

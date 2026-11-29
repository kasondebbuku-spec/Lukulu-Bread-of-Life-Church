import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:church_cms/core/push/alert_sender.dart';

void main() {
  late List<http.Request> requests;

  setUp(() => requests = []);

  AlertSender sender({
    String url = 'https://alerts.example',
    String? token = 'my-token',
    int status = 200,
    Object? failure,
  }) =>
      AlertSender(
        serverUrl: url,
        idToken: () async => token,
        client: MockClient((request) async {
          if (failure != null) throw failure;
          requests.add(request);
          return http.Response('{"ok":true}', status);
        }),
      );

  test('sends only the kind and the record id, with the sign-in token',
      () async {
    expect(await sender().deliver(AlertType.announcement, 'a1'), isTrue);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'https://alerts.example/api/notify');
    expect(request.headers['Authorization'], 'Bearer my-token');
    expect(jsonDecode(request.body), {'type': 'announcement', 'id': 'a1'});
  });

  test('does nothing while there is no server', () async {
    sender(url: '').send(AlertType.event, 'e1');
    await Future<void>.delayed(Duration.zero);
    expect(requests, isEmpty);
  });

  test('does nothing for someone signed out', () async {
    expect(await sender(token: null).deliver(AlertType.event, 'e1'), isFalse);
    expect(requests, isEmpty);
  });

  test('a refusal or a lost connection never throws', () async {
    expect(await sender(status: 500).deliver(AlertType.event, 'e1'), isFalse);
    expect(
        await sender(failure: http.ClientException('offline'))
            .deliver(AlertType.event, 'e1'),
        isFalse);
    final noToken = AlertSender(
        serverUrl: 'https://alerts.example',
        idToken: () async => throw StateError('signed out'));
    expect(await noToken.deliver(AlertType.event, 'e1'), isFalse);
  });

  // The app and the server are written in different languages: keep their
  // lists of alert kinds the same.
  test('the server knows every kind the app can ask for', () {
    final server = File('alerts-server/lib/events.js').readAsStringSync();
    for (final type in AlertType.values) {
      expect(server, contains('async ${type.value}('), reason: type.value);
    }
    final known = RegExp(r'^  async (\w+)\(', multiLine: true)
        .allMatches(server)
        .map((m) => m.group(1))
        .toSet();
    expect(known, {for (final t in AlertType.values) t.value});
  });
}

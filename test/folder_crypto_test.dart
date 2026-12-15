import 'package:flutter_test/flutter_test.dart';
import 'package:fiwi_wifi/main.dart';

ServerProfile validProfile() => ServerProfile(
      name: 'Node 1',
      proxyHost: 'proxy.example.com',
      proxyPort: 80,
      connectionMethod: 'http_upgrade',
      payload: 'GET / HTTP/1.1[crlf][crlf]',
      sshHost: 'ssh.example.com',
      sshPort: 22,
      sshUser: 'test-user',
      sshPass: 'test-pass',
    );

void main() {
  group('FiWi encrypted folder contract', () {
    test('AES-GCM folder round-trip preserves profile and auto-start', () async {
      final encrypted = await FolderCrypto.encryptFolder(
        folderName: 'FiWi-Test',
        expiresAt: 0,
        autoStart: false,
        profiles: [validProfile()],
      );

      final decoded = await FolderCrypto.decryptFolder(encrypted);
      expect(decoded.folderName, 'FiWi-Test');
      expect(decoded.expiresAt, 0);
      expect(decoded.autoStart, isFalse);
      expect(decoded.profiles, hasLength(1));
      expect(decoded.profiles.single.sshUser, 'test-user');
    });

    test('matches the shared Go daemon AES-GCM package fixture', () async {
      final encrypted = await FolderCrypto.encryptFolder(
        folderName: 'FiWi-Test',
        expiresAt: 0,
        autoStart: false,
        profiles: [
          ServerProfile(
            name: 'Node 1',
            proxyHost: 'proxy.example.com',
            proxyPort: 80,
            connectionMethod: 'http_upgrade',
            payload: 'GET / HTTP/1.1[crlf][crlf]',
            sshHost: 'ssh.example.com',
            sshPort: 22,
            sshUser: 'test-user',
            sshPass: 'test-pass',
          ),
        ],
        nonceOverride: List<int>.generate(12, (index) => index),
      );
      expect(
        encrypted,
        'AAECAwQFBgcICQoLbOewT9pJBqDOa5O+Tu5k7XcOTumzjCO+1aOvzrh1ecKj7wfJ9m23PyD9w+vhfr2u4zwBff60qgTdJaf9ycqbzB24sf+LR6AJkry1DP6aVRprgHk+JQaQZ0njXxZ/evPxoZUf4nhJCagrfLXrrk1lM3BdwBiw7M/kcgaXBnpnyn2uhzVfsBPkW5HTWsQios0qAo4+WM6UYKz5Wv44pD/Cx5Flmf/HU7sfK6nxefgxPvYgnsb30mK/Gu9c6hwIYqNPdRcw9dXB0Jh6rn0Nr3rOMZOAMfwaYC331IeW8nGVv/zMr1eDutaitaq5BoEU8gEIZO+5uHQcq+kkHQ7qGwh9IIUZvcvdQbtLYgsj2nMvlToEnAK1wnGp3Uo2Lj5YudFQYQL8MMZr5W86VJGWlQLFVpqbX6qd+mqJ4E2xLnEuvPNUEURHKW1gNoy4J/vF9AhntR68ssEqeMME',
      );
    });

    test('rejects empty profile lists before encryption', () async {
      await expectLater(
        FolderCrypto.encryptFolder(
          folderName: 'FiWi-Test',
          expiresAt: 0,
          autoStart: true,
          profiles: [],
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects invalid profile ports when parsing JSON', () {
      expect(
        () => ServerProfile.fromJson({
          'name': 'Node 1',
          'proxy_host': 'proxy.example.com',
          'proxy_port': 70000,
          'connection_method': 'http_upgrade',
          'payload': 'GET / HTTP/1.1[crlf][crlf]',
          'ssh_host': 'ssh.example.com',
          'ssh_port': 22,
          'ssh_user': 'test-user',
          'ssh_pass': 'test-pass',
        }),
        throwsFormatException,
      );
    });

    test('rejects unsupported connection methods before encryption', () async {
      final invalid = validProfile()..connectionMethod = 'unknown';
      await expectLater(
        FolderCrypto.encryptFolder(
          folderName: 'FiWi-Test',
          expiresAt: 0,
          autoStart: true,
          profiles: [invalid],
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects negative expiry values', () async {
      await expectLater(
        FolderCrypto.encryptFolder(
          folderName: 'FiWi-Test',
          expiresAt: -1,
          autoStart: true,
          profiles: [validProfile()],
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}

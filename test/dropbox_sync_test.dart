import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realmwise/services/dropbox_sync.dart';
import 'package:realmwise/services/dropbox_runtime.dart';
import 'package:realmwise/services/secure_storage_service.dart';
import 'package:realmwise/services/sync_contract.dart';
import 'package:realmwise/services/sync_debug.dart';

class _Store implements TokenStorage {
  final m = <String, String>{};
  @override
  Future<String?> read(String k) async => m[k];
  @override
  Future<void> write(String k, String v) async {
    m[k] = v;
  }

  @override
  Future<void> delete(String k) async {
    m.remove(k);
  }
}

class _Browser implements DropboxOAuthBrowser {
  Uri? opened;
  @override
  Future<void> open(Uri u) async {
    opened = u;
  }
}

class _Callback implements DropboxOAuthCallback {
  _Callback(this.uri);
  final Uri uri;
  @override
  Future<Uri> waitForCallback() async => uri;
}

class _CancellableCallback
    implements DropboxOAuthCallback, DropboxOAuthCallbackCancellation {
  final completer = Completer<Uri>();
  var cancelCount = 0;

  @override
  Future<Uri> waitForCallback() => completer.future;

  @override
  Future<void> cancel() async {
    cancelCount++;
  }
}

class _FailingBrowser implements DropboxOAuthBrowser {
  @override
  Future<void> open(Uri uri) => Future<void>.error(StateError('browser'));
}

String _dropboxHash(Uint8List bytes) =>
    sha256.convert(sha256.convert(bytes).bytes).toString();

void main() {
  group('Dropbox lease release', () {
    const session = SyncAuthSession(accountId: 'x');
    const target = SyncRemoteTarget(id: 'bundle', name: 'Bundle');
    late DropboxProvider provider;
    Map<String, dynamic>? remote;
    var revision = 0;
    final modes = <Object?>[];
    void Function()? beforeUpload;

    setUp(() async {
      remote = null;
      revision = 0;
      modes.clear();
      beforeUpload = null;
      final store = _Store();
      await store.write(
        'dropbox_oauth:id',
        '{"access_token":"a","account_id":"x"}',
      );
      final tokens = DropboxTokenStore(store);
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/2/files/get_metadata':
            if (remote == null) return http.Response('', 409);
            return http.Response('{"rev":"rev-$revision"}', 200);
          case '/2/files/download':
            return http.Response(jsonEncode(remote!), 200);
          case '/2/files/upload':
            final mode = jsonDecode(
              request.headers['dropbox-api-arg']!,
            )['mode'];
            modes.add(mode);
            beforeUpload?.call();
            if (remote == null
                ? mode['.tag'] != 'add'
                : mode['.tag'] != 'update' ||
                      mode['update'] != 'rev-$revision') {
              return http.Response('', 409);
            }
            remote = jsonDecode(request.body) as Map<String, dynamic>;
            revision++;
            return http.Response('{"rev":"rev-$revision"}', 200);
          default:
            fail('Unexpected Dropbox endpoint ${request.url.path}');
        }
      });
      provider = DropboxProvider(
        authenticator: DropboxOAuthAuthenticator(
          clientId: 'id',
          redirectUri: Uri.parse('http://localhost'),
          browser: _Browser(),
          callback: _Callback(Uri.parse('http://localhost')),
          tokenStore: tokens,
        ),
        tokenStore: tokens,
        httpClient: client,
      );
    });

    Future<SyncLease> acquire(String device) => provider.acquireLease(
      session,
      target,
      'catalog',
      deviceId: device,
      deviceName: device,
      duration: const Duration(minutes: 10),
    );

    Future<void> release(String device, String token) => provider.releaseLease(
      session,
      target,
      'catalog',
      deviceId: device,
      token: token,
    );

    test('another device can acquire immediately without takeover', () async {
      final a = await acquire('A');
      final original = remote!;
      await release('A', a.token);
      final expired = remote!;
      final b = await acquire('B');
      expect(int.parse(b.generation), greaterThan(int.parse(a.generation)));
      expect(modes[1], {'.tag': 'update', 'update': 'rev-1'});
      expect(expired, {...original, 'expiresAt': '1970-01-01T00:00:00.000Z'});
    });

    test(
      'missing lease, wrong device or stale token cause no upload',
      () async {
        await release('A', 'missing');
        expect(modes, isEmpty);
        final a = await acquire('A');
        await release('B', a.token);
        await release('A', 'stale');
        expect(modes, hasLength(1));
      },
    );

    test('a competing update survives a release conflict', () async {
      final a = await acquire('A');
      final newer = {
        ...remote!,
        'ownerDeviceId': 'B',
        'token': 'new',
        'generation': '2',
      };
      beforeUpload = () {
        remote = newer;
        revision++;
      };
      await expectLater(
        release('A', a.token),
        throwsA(isA<SyncLeaseLostException>()),
      );
      expect(modes.last, {'.tag': 'update', 'update': 'rev-1'});
      expect(remote, newer);
      expect(revision, 2);
    });
  });

  test(
    'reacquires own expired lease with a conditional generation update',
    () async {
      final old = {
        'catalogIdentity': 'catalog',
        'ownerDeviceId': 'device',
        'ownerDeviceName': 'Desktop',
        'generation': '7',
        'token': 'old-token',
        'issuedAt': '2020-01-01T00:00:00Z',
        'expiresAt': '2020-01-01T00:10:00Z',
        'lastRenewedAt': '2020-01-01T00:00:00Z',
      };
      var writes = 0;
      final store = _Store();
      await store.write(
        'dropbox_oauth:id',
        '{"access_token":"a","account_id":"x"}',
      );
      final tokens = DropboxTokenStore(store);
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/download'))
          return http.Response(jsonEncode(old), 200);
        if (request.url.path.endsWith('/upload')) {
          writes++;
          final arg = jsonDecode(request.headers['dropbox-api-arg']!) as Map;
          expect(arg['mode'], {'.tag': 'update', 'update': 'rev-7'});
          expect(jsonDecode(request.body)['generation'], '8');
          return http.Response('{"rev":"rev-8"}', 200);
        }
        return http.Response('{"rev":"rev-7"}', 200);
      });
      final auth = DropboxOAuthAuthenticator(
        clientId: 'id',
        redirectUri: Uri.parse('http://localhost'),
        browser: _Browser(),
        callback: _Callback(Uri.parse('http://localhost')),
        tokenStore: tokens,
      );
      final p = DropboxProvider(
        authenticator: auth,
        tokenStore: tokens,
        httpClient: client,
      );

      final lease = await p.acquireLease(
        const SyncAuthSession(accountId: 'x'),
        const SyncRemoteTarget(id: 'bundle', name: 'Bundle'),
        'catalog',
        deviceId: 'device',
        deviceName: 'Desktop',
        duration: const Duration(minutes: 10),
      );
      expect(lease.ownerDeviceId, 'device');
      expect(lease.generation, '8');
      expect(lease.token, isNot('old-token'));
      expect(lease.isValidAt(DateTime.now().toUtc()), isTrue);
      expect(writes, 1);
    },
  );

  test('Android Dropbox callback receives native callback URI', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('realmwise/dropbox_oauth');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'wait_for_callback') {
            expect(
              call.arguments['redirect_uri'],
              'com.realmwise.rpg.tracker://oauth2redirect/dropbox',
            );
            return 'com.realmwise.rpg.tracker://oauth2redirect/dropbox?code=opaque&state=opaque';
          }
          return null;
        });
    final callback = AndroidDropboxCallback(
      Uri.parse('com.realmwise.rpg.tracker://oauth2redirect/dropbox'),
    );
    expect(
      await callback.waitForCallback(),
      Uri.parse(
        'com.realmwise.rpg.tracker://oauth2redirect/dropbox?code=opaque&state=opaque',
      ),
    );
    expect(calls, ['wait_for_callback']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'Android Dropbox callback cancellation forwards to native bridge',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('realmwise/dropbox_oauth');
      final pending = Completer<String?>();
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'wait_for_callback') return pending.future;
            pending.completeError(
              PlatformException(code: 'authorization_cancelled'),
            );
            return null;
          });
      final callback = AndroidDropboxCallback(
        Uri.parse('com.realmwise.rpg.tracker://oauth2redirect/dropbox'),
      );
      final waiting = callback.waitForCallback();
      final waitingError = expectLater(
        waiting,
        throwsA(isA<PlatformException>()),
      );
      await callback.cancel();
      await waitingError;
      expect(calls, ['wait_for_callback', 'cancel_callback']);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    },
  );

  test('OAuth callback timeout cancels a pending callback', () async {
    final store = DropboxTokenStore(_Store());
    final callback = _CancellableCallback();
    final auth = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: callback,
      tokenStore: store,
      callbackTimeout: const Duration(milliseconds: 1),
    );

    await expectLater(
      auth.authenticate(),
      throwsA(isA<DropboxAuthException>()),
    );
    expect(callback.cancelCount, 1);
  });

  test('browser failure cancels a pending callback', () async {
    final store = DropboxTokenStore(_Store());
    final callback = _CancellableCallback();
    final auth = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _FailingBrowser(),
      callback: callback,
      tokenStore: store,
    );

    await expectLater(auth.authenticate(), throwsA(isA<StateError>()));
    expect(callback.cancelCount, 1);
  });

  test('token store round trip and provider id', () async {
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('k', {'access_token': 'x'});
    expect((await t.read('k'))['access_token'], 'x');
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb?error=access_denied')),
      tokenStore: t,
    );
    expect(
      DropboxProvider(authenticator: a, tokenStore: t).provider,
      'dropbox',
    );
  });
  test('refreshes OAuth token', () async {
    final logs = <String>[];
    SyncDebug.logger = logs.add;
    addTearDown(() => SyncDebug.logger = null);
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('dropbox_oauth:id', {
      'refresh_token': 'r',
      'account_id': 'acct',
      'expires_at': DateTime.now()
          .subtract(const Duration(days: 1))
          .toIso8601String(),
    });
    final c = MockClient(
      (r) async => r.url.path.endsWith('token')
          ? http.Response('{"access_token":"new","expires_in":3600}', 200)
          : http.Response('{"rev":"rev1","content_hash":"hash"}', 200),
    );
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb')),
      tokenStore: t,
      httpClient: c,
    );
    final p = DropboxProvider(authenticator: a, tokenStore: t, httpClient: c);
    expect(
      await p.metadata(
        const SyncAuthSession(accountId: 'acct'),
        const SyncRemoteTarget(id: 'id', name: 'x'),
      ),
      isNotNull,
    );
    expect((await t.read('dropbox_oauth:id'))['access_token'], 'new');
    expect(logs.single, contains('provider=dropbox'));
  });
  test('revision precondition conflict', () async {
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('dropbox_oauth:id', {
      'access_token': 'a',
      'account_id': 'acct',
      'expires_at': DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String(),
    });
    final c = MockClient((r) async {
      if (r.url.path.endsWith('get_metadata'))
        return http.Response('{"rev":"rev2","content_hash":""}', 200);
      return http.Response('', 500);
    });
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb')),
      tokenStore: t,
      httpClient: c,
    );
    final p = DropboxProvider(authenticator: a, tokenStore: t, httpClient: c);
    expect(
      () => p.upload(
        const SyncAuthSession(accountId: 'acct'),
        const SyncRemoteTarget(id: 'id', name: 'x'),
        Uint8List.fromList([1]),
        precondition: const SyncPrecondition(revision: SyncRevision('rev1')),
      ),
      throwsA(isA<SyncConflictException>()),
    );
  });
  test('content hash precondition conflict is enforced', () async {
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('dropbox_oauth:id', {
      'access_token': 'a',
      'account_id': 'acct',
      'expires_at': DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String(),
    });
    final c = MockClient(
      (r) async =>
          http.Response('{"rev":"rev2","content_hash":"remote-hash"}', 200),
    );
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb')),
      tokenStore: t,
      httpClient: c,
    );
    final p = DropboxProvider(authenticator: a, tokenStore: t, httpClient: c);
    expect(
      () => p.upload(
        const SyncAuthSession(accountId: 'acct'),
        const SyncRemoteTarget(id: 'id', name: 'x'),
        Uint8List.fromList([1]),
        precondition: const SyncPrecondition(contentHash: 'local-hash'),
      ),
      throwsA(isA<SyncConflictException>()),
    );
  });
  test('download fails closed when Dropbox content is not coherent', () async {
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('dropbox_oauth:id', {
      'access_token': 'a',
      'account_id': 'acct',
      'expires_at': DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String(),
    });
    var metadataCalls = 0;
    final c = MockClient((r) async {
      if (r.url.path.endsWith('get_metadata')) {
        metadataCalls++;
        final rev = metadataCalls.isEven ? 'rev2' : 'rev1';
        return http.Response('{"rev":"$rev","content_hash":"hash"}', 200);
      }
      return http.Response(
        'bytes',
        200,
        headers: {'dropbox-api-result': '{"rev":"rev1"}'},
      );
    });
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb')),
      tokenStore: t,
      httpClient: c,
    );
    final p = DropboxProvider(
      authenticator: a,
      tokenStore: t,
      httpClient: c,
      maxTransientRetries: 1,
      delay: (_) => Future.value(),
    );
    expect(
      () => p.download(
        const SyncAuthSession(accountId: 'acct'),
        const SyncRemoteTarget(id: 'id', name: 'x'),
      ),
      throwsA(isA<DropboxException>()),
    );
  });
  test('ambiguous upload error is reconciled without replay', () async {
    final s = _Store();
    final t = DropboxTokenStore(s);
    await t.write('dropbox_oauth:id', {
      'access_token': 'a',
      'account_id': 'acct',
      'expires_at': DateTime.now()
          .add(const Duration(hours: 1))
          .toIso8601String(),
    });
    var uploads = 0;
    var metadataCalls = 0;
    final hash = _dropboxHash(Uint8List.fromList([1]));
    final c = MockClient((r) async {
      if (r.url.path.endsWith('get_metadata')) {
        metadataCalls++;
        return http.Response(
          metadataCalls == 1
              ? '{"rev":"old","content_hash":"old"}'
              : '{"rev":"new","content_hash":"$hash"}',
          200,
        );
      }
      if (r.url.path.endsWith('/upload')) {
        uploads++;
        return http.Response('', 500);
      }
      return http.Response('', 500);
    });
    final a = DropboxOAuthAuthenticator(
      clientId: 'id',
      redirectUri: Uri.parse('http://localhost/cb'),
      browser: _Browser(),
      callback: _Callback(Uri.parse('http://localhost/cb')),
      tokenStore: t,
      httpClient: c,
    );
    final p = DropboxProvider(authenticator: a, tokenStore: t, httpClient: c);
    final result = await p.upload(
      const SyncAuthSession(accountId: 'acct'),
      const SyncRemoteTarget(id: 'id', name: 'x'),
      Uint8List.fromList([1]),
    );
    expect(result.metadata.revision.value, 'new');
    expect(uploads, 1);
  });
}

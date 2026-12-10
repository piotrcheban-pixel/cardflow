import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/images/image_identity.dart';
import 'package:tezo/domain/generation/images/image_identity_ledger.dart';

/// P2: идентичность изображения — нормализованный URL и SHA-256 содержимого.
void main() {
  group('normalizeImageUrl', () {
    test('регистр схемы и хоста, порт по умолчанию и фрагмент не важны', () {
      expect(
        normalizeImageUrl('HTTPS://Upload.WikiMedia.ORG:443/a/b.jpg#frag'),
        'https://upload.wikimedia.org/a/b.jpg',
      );
      expect(
        normalizeImageUrl('http://EXAMPLE.test:80/pic.png'),
        'http://example.test/pic.png',
      );
    });

    test('трекинг-параметры удаляются, порядок параметров не важен', () {
      expect(
        normalizeImageUrl(
          'https://x.test/i.png?b=2&utm_source=share&a=1&fbclid=abc',
        ),
        'https://x.test/i.png?a=1&b=2',
      );
      expect(
        normalizeImageUrl('https://x.test/i.png'),
        normalizeImageUrl('https://x.test/i.png?utm_campaign=spring'),
      );
    });

    test('параметры, меняющие файл, сохраняются', () {
      expect(
        normalizeImageUrl('https://x.test/i.png?w=800'),
        isNot(normalizeImageUrl('https://x.test/i.png?w=1200')),
      );
      expect(
        normalizeImageUrl('https://x.test/i.png?format=svg'),
        'https://x.test/i.png?format=svg',
      );
    });

    test('хвостовой слэш снимается, корень сохраняется', () {
      expect(normalizeImageUrl('https://x.test/a/'), 'https://x.test/a');
      expect(normalizeImageUrl('https://x.test/'), 'https://x.test/');
    });

    test('непустой порт сохраняется', () {
      expect(normalizeImageUrl('http://x.test:8080/a'), 'http://x.test:8080/a');
    });

    test('не-URL нормализуется без изменения структуры', () {
      expect(normalizeImageUrl(' Media/Foo.PNG '), 'media/foo.png');
      expect(normalizeImageUrl(''), '');
    });
  });

  group('imageContentDigest', () {
    test('SHA-256 байтов в нижнем регистре', () {
      // Контрольные векторы SHA-256 (FIPS 180-4).
      expect(
        imageContentDigest(const <int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        imageContentDigest(<int>[0x61, 0x62, 0x63]),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('разные байты — разные хэши', () {
      final Uint8List a = Uint8List.fromList(<int>[1, 2, 3]);
      final Uint8List b = Uint8List.fromList(<int>[1, 2, 4]);
      expect(imageContentDigest(a), isNot(imageContentDigest(b)));
    });
  });

  group('ImageIdentityLedger', () {
    test('резерв атомарен: занятая половина пары не занимает вторую', () {
      final ImageIdentityLedger ledger = ImageIdentityLedger();
      expect(ledger.reserve(url: 'https://a.test/1.png'), isNotNull);
      expect(
        ledger.reserve(
          url: 'https://a.test/2.png',
          hash: imageContentDigest(<int>[1]),
        ),
        isNotNull,
      );
      // Хэш занят — новый адрес не должен остаться занятым.
      expect(
        ledger.reserve(
          url: 'https://a.test/3.png',
          hash: imageContentDigest(<int>[1]),
        ),
        isNull,
      );
      expect(ledger.containsUrl('https://a.test/3.png'), isFalse);
    });

    test('освобождение возвращает обе идентичности', () {
      final ImageIdentityLedger ledger = ImageIdentityLedger();
      final ImageIdentityLease lease = ledger.reserve(
        url: 'https://a.test/1.png',
        hash: imageContentDigest(<int>[1]),
      )!;
      expect(ledger.containsUrl('https://a.test/1.png'), isTrue);
      ledger.release(lease);
      expect(ledger.containsUrl('https://a.test/1.png'), isFalse);
      expect(ledger.containsHash(imageContentDigest(<int>[1])), isFalse);
      expect(ledger.reserve(url: 'https://a.test/1.png'), isNotNull);
    });

    test('сравнение адресов идёт по нормализованному URL', () {
      final ImageIdentityLedger ledger = ImageIdentityLedger();
      ledger.seed(url: 'https://a.test/1.png?utm_source=x');
      expect(ledger.containsUrl('HTTPS://A.TEST:443/1.png'), isTrue);
      expect(ledger.containsUrl('https://a.test/2.png'), isFalse);
    });

    test('сет не отдаёт внутреннее состояние наружу', () {
      final ImageIdentityLedger ledger = ImageIdentityLedger();
      ledger.seed(url: 'https://a.test/1.png');
      expect(
        () => ledger.reservedUrls.add('https://a.test/evil.png'),
        throwsUnsupportedError,
      );
    });
  });
}

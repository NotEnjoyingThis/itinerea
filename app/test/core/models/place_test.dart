// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:itinerea/core/models/place.dart';
import 'package:itinerea/core/models/web_address.dart';

void main() {
  group('Coordinates.distanceTo', () {
    const duomo = Coordinates(lat: 43.77311, lon: 11.25598);
    const uffizi = Coordinates(lat: 43.76783, lon: 11.25529);

    test('is zero to the same point', () {
      expect(duomo.distanceTo(duomo), 0);
    });

    test('is the same both ways', () {
      expect(duomo.distanceTo(uffizi), uffizi.distanceTo(duomo));
    });

    test('a short walk in Florence', () {
      // About 590 m, as measured on the map.
      expect(duomo.distanceTo(uffizi), closeTo(590, 10));
    });

    test('Florence to Pisa', () {
      const pisa = Coordinates(lat: 43.72284, lon: 10.39659);
      // About 69 km in a straight line.
      expect(duomo.distanceTo(pisa) / 1000, closeTo(69.2, 0.5));
    });

    test('a quarter of the Earth along the equator', () {
      const a = Coordinates(lat: 0, lon: 0);
      const b = Coordinates(lat: 0, lon: 90);
      expect(a.distanceTo(b), closeTo(2 * pi * 6371008.8 / 4, 1));
    });
  });

  group('PlaceSnapshot', () {
    test('phone and website go through JSON with the unknown keys', () {
      final json = {
        'name': 'Galleria degli Uffizi',
        'coordinates': {'lat': 43.7683, 'lon': 11.2558},
        'osmId': 'W477279033',
        'openingHours': 'Tu-Su 08:15-18:30',
        'phone': '+39 055 294883',
        'website': 'https://www.uffizi.it',
        'fromANewerVersion': true,
      };

      final place = PlaceSnapshot.fromJson(json);

      expect(place.phone, '+39 055 294883');
      expect(place.website, 'https://www.uffizi.it');
      expect(place.toJson(), json);
    });

    test('the extent goes through JSON; without it the place is a point', () {
      const json = {'name': 'Sardegna', 'extentKm': 137};

      expect(PlaceSnapshot.fromJson(json).extentKm, 137);
      expect(PlaceSnapshot.fromJson(json).toJson(), json);
      expect(PlaceSnapshot.fromJson(const {'name': 'Siena'}).extentKm, isNull);
      expect(const PlaceSnapshot(name: 'Siena').toJson(), {'name': 'Siena'});
    });

    test('copyWith replaces, clears with null and keeps the rest', () {
      const place = PlaceSnapshot(
        name: 'Uffizi',
        extentKm: 3,
        osmId: 'W477279033',
        phone: '+39 055 294883',
        website: 'https://www.uffizi.it',
        unknown: {'x': 1},
      );

      final changed = place.copyWith(phone: '055 1', website: null);

      expect(changed.phone, '055 1');
      expect(changed.website, isNull);
      expect(changed.name, 'Uffizi');
      expect(changed.osmId, 'W477279033');
      expect(changed.extentKm, 3);
      expect(changed.unknown, {'x': 1});
      expect(changed.toJson().containsKey('website'), isFalse);
    });
  });

  group('PlaceDetails', () {
    final downloaded = PlaceDetails(
      fetchedAt: DateTime.utc(2026, 11, 16, 10),
      openingHours: 'Tu-Su 08:15-18:30; Mo off',
      phone: '+39 055 294883',
      website: 'https://www.uffizi.it',
      wikidataId: 'Q51252',
      access: 'customers',
      fee: 'yes',
      charge: '1 EUR',
      coordinates: const Coordinates(lat: 43.7683129, lon: 11.2558009),
    );

    test('go through the JSON of the cache', () {
      final read = PlaceDetails.fromJson(downloaded.toJson());

      expect(read.fetchedAt, downloaded.fetchedAt);
      expect(read.openingHours, downloaded.openingHours);
      expect(read.phone, downloaded.phone);
      expect(read.website, downloaded.website);
      expect(read.wikidataId, downloaded.wikidataId);
      expect(read.access, 'customers');
      expect(read.fee, 'yes');
      expect(read.charge, '1 EUR');
      expect(read.coordinates?.toJson(), downloaded.coordinates?.toJson());
    });

    test('wrong values in the cache are ignored', () {
      final read = PlaceDetails.fromJson({
        'fetchedAt': 'yesterday',
        'phone': 3,
        'website': '',
        'fee': true,
        'coordinates': {'lat': '43.7', 'lon': 11.2},
      });

      expect(
        read.fetchedAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
      expect(read.phone, isNull);
      expect(read.website, isNull);
      expect(read.fee, isNull);
      expect(read.coordinates, isNull);
    });

    test('are of a place up to 5 km away, or whose position is not known', () {
      bool areOf(double? lat) => downloaded.areOf(
        lat == null ? null : Coordinates(lat: lat, lon: 11.2558009),
      );

      expect(areOf(43.7683129), isTrue);
      expect(areOf(43.8128), isTrue, reason: '4.95 km');
      expect(areOf(43.8137), isFalse, reason: '5.05 km');
      expect(areOf(null), isTrue);
      expect(
        PlaceDetails(fetchedAt: DateTime.utc(2026))
            .areOf(const Coordinates(lat: 0, lon: 0)),
        isTrue,
      );
    });

    group('applyTo', () {
      const place = PlaceSnapshot(name: 'Uffizi', osmId: 'W477279033');

      test('fills the empty values', () {
        final filled = downloaded.applyTo(place);

        expect(filled.openingHours, 'Tu-Su 08:15-18:30; Mo off');
        expect(filled.phone, '+39 055 294883');
        expect(filled.website, 'https://www.uffizi.it');
        expect(filled.wikidataId, 'Q51252');
        expect(filled.name, 'Uffizi');
      });

      test('changes nothing in another place: the identifier was wrong', () {
        const elsewhere = PlaceSnapshot(
          name: 'Hotel Spagna',
          osmId: 'W477279033',
          coordinates: Coordinates(lat: 43.3186, lon: 11.3306),
        );

        expect(downloaded.applyTo(elsewhere), same(elsewhere));
      });

      test('keeps what the user wrote', () {
        final written = downloaded
            .applyTo(place)
            .copyWith(phone: '+39 333 1234567', website: 'https://uffizi.it');

        final after = PlaceDetails(
          fetchedAt: DateTime.utc(2026, 12, 20),
          phone: '+39 055 000000',
        ).applyTo(written);

        expect(after.phone, '+39 333 1234567');
        expect(
          after.website,
          'https://uffizi.it',
          reason: 'gone from OpenStreetMap, but it was not its own',
        );
        expect(after.wikidataId, 'Q51252', reason: 'the newest one there is');
      });

      test('replaces a value the user left as it came', () {
        final before = downloaded.applyTo(place);

        final after = PlaceDetails(
          fetchedAt: DateTime.utc(2026, 12, 20),
          openingHours: 'Tu-Su 08:15-19:00',
          website: 'https://www.uffizi.it',
          wikidataId: 'Q51252',
        ).applyTo(before);

        expect(after.openingHours, 'Tu-Su 08:15-19:00');
        expect(after.phone, isNull, reason: 'gone from OpenStreetMap');
        expect(after.website, 'https://www.uffizi.it');
      });

      test('without the details of last time only empty values change', () {
        final written = place.copyWith(phone: '+39 055 111111');

        final after = downloaded.applyTo(written);

        expect(after.phone, '+39 055 111111');
        expect(after.website, 'https://www.uffizi.it');
      });

      test('the place remembers its date and what it gave for the hours and '
          'contacts, nothing else', () {
        final details = downloaded.applyTo(place).details!;

        expect(details.toJson(), {
          'fetchedAt': downloaded.fetchedAt.toIso8601String(),
          'openingHours': 'Tu-Su 08:15-18:30; Mo off',
          'phone': '+39 055 294883',
          'website': 'https://www.uffizi.it',
        });
      });

      test('what it remembers fills again what the user cleared', () {
        final cleared = downloaded
            .applyTo(place)
            .copyWith(openingHours: null, phone: '+39 333 1234567');

        final filled = cleared.details!.applyTo(cleared);

        expect(filled.openingHours, 'Tu-Su 08:15-18:30; Mo off');
        expect(filled.phone, '+39 333 1234567');
        expect(filled.wikidataId, 'Q51252');
      });
    });

    test('of a place survive JSON and a change, with the keys of a newer '
        'version', () {
      final json = {
        'name': 'Uffizi',
        'phone': '+39 055 294883',
        'details': {
          'fromANewerVersion': 1,
          'fetchedAt': '2026-11-16T10:00:00.000Z',
          'phone': '+39 055 294883',
        },
      };
      final place = PlaceSnapshot.fromJson(json);

      expect(place.toJson(), json);
      expect(place.unknown, isEmpty);
      expect(place.details!.fetchedAt, DateTime.utc(2026, 11, 16, 10));
      final changed = place.copyWith(phone: '055 1234');
      expect(changed.toJson()['details'], json['details']);
      expect(
        changed.details!.applyTo(changed).toJson()['details'],
        json['details'],
      );
      expect(downloaded.applyTo(place).details!.unknown, {
        'fromANewerVersion': 1,
      });
      // Without a date nobody can say of when they are.
      for (final date in [null, 'yesterday']) {
        expect(
          PlaceSnapshot.fromJson({
            ...json,
            'details': {'fetchedAt': ?date, 'phone': '055 1234'},
          }).details,
          isNull,
        );
      }
    });
  });

  group('parseWebAddress', () {
    test('adds https to an address without a scheme', () {
      expect(
        parseWebAddress('  www.uffizi.it '),
        Uri.parse('https://www.uffizi.it'),
      );
      expect(
        parseWebAddress('http://www.uffizi.it/en'),
        Uri.parse('http://www.uffizi.it/en'),
      );
    });

    test('refuses what is not a web page, or hides where it goes', () {
      for (final text in [
        '',
        'uffizi',
        'www.uffizi .it',
        'ftp://uffizi.it',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'mailto:info@uffizi.it',
        'https://www.uffizi.it@example.org',
        'www.uffizi.it@example.org',
      ]) {
        expect(parseWebAddress(text), isNull, reason: text);
      }
    });
  });
}

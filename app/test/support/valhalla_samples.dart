// SPDX-License-Identifier: GPL-3.0-or-later

// Answers of Valhalla for the tests: recorded ones (see
// test/fixtures/valhalla/README.md) and small made-up ones.

import 'dart:convert';
import 'dart:io';

import 'package:itinerea/core/net/http_transport.dart';

/// The polyline of a straight way from Florence (43.7696, 11.2558) to Siena
/// (43.3188, 11.3308).
const String florenceSienaLine = '_onnrAo~~mT~moZonqC';

/// The recorded answer named [name], for example moto_fastest.
String valhallaRecorded(String name) =>
    File('test/fixtures/valhalla/$name.json').readAsStringSync();

/// A short answer of Valhalla: one leg of [seconds] and [km], with one
/// manoeuvre per entry of [flagged] (its length in km, by flag such as
/// highway or rough).
TransportResponse valhallaAnswer({
  num seconds = 600,
  num km = 5,
  String shape = florenceSienaLine,
  Map<String, num> flagged = const {},
}) {
  final summary = {'time': seconds, 'length': km};
  return TransportResponse(
    200,
    jsonEncode({
      'trip': {
        'units': 'kilometers',
        'summary': summary,
        'legs': [
          {
            'summary': summary,
            'shape': shape,
            'maneuvers': [
              for (final MapEntry(:key, :value) in flagged.entries)
                {'type': 1, 'length': value, key: true},
            ],
          },
        ],
      },
    }),
  );
}

/// The answer of Valhalla when it finds no route: HTTP 400 with its error
/// code, as Valhalla 3.9 writes it.
TransportResponse valhallaError(int code, [String error = 'Some error']) =>
    TransportResponse(
      400,
      jsonEncode({
        'error_code': code,
        'error': error,
        'status_code': 400,
        'status': 'Bad Request',
      }),
    );

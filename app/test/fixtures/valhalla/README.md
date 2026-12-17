# Recorded Valhalla answers

Two answers of the public Valhalla instance run by FOSSGIS
(`https://valhalla1.openstreetmap.de/route`, Valhalla 3.9.3), recorded by
hand on 17/12/2026 for the tests of F1.5. Tests never reach the network.

Both go from Florence (43.7696, 11.2558) to Siena (43.3188, 11.3308) by
motorbike, with `directions_type: maneuvers` and `units: kilometers`:

| File | Costing options | Time | Length |
|---|---|---|---|
| `moto_fastest.json` | none | 4245 s | 79.8 km |
| `moto_curvy.json` | `motorcycle.use_curvature: 1` | 9113 s | 90.9 km |

The routes are made from OpenStreetMap data: © OpenStreetMap contributors,
available under the Open Database License (ODbL).

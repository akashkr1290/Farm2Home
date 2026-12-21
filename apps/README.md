# EDIDS mobile apps

Two Flutter apps (Android) and one shared Dart package.

| Folder | What it is | Who uses it |
|---|---|---|
| `customer_app/` | Customer App: login, address, browse eggs, order, pay, track | Customers |
| `business_app/` | Business App: one app, login decides the screens | Farm owner, farm staff, retailers |
| `packages/edids_core/` | API client, models, Hindi/English text, shared widgets | Both apps |

There are no web dashboards: owner and retailers work from the phone (SRS v1.1).

## Size budget (NFR-025: 20–30 MB installed, APK well below that)

- No map SDK: location comes from the phone GPS (`geolocator`) plus a typed address.
- No state-management or HTTP framework packages: plain `ChangeNotifier` and `package:http`.
- Release builds use R8 shrinking and `--split-per-abi`, so each phone downloads only its own CPU build.

## Requirements

Flutter 3.47 or newer (uses the `material_ui` package).

## Build

See `make apps-help` in the repository root, or:

```bash
cd apps/customer_app
flutter pub get
flutter build apk --release --split-per-abi --dart-define=API_BASE=https://YOUR_DOMAIN/api/v1
```

`API_BASE` is required for release builds. For testing against a laptop with a
self-signed certificate add `--dart-define=ALLOW_SELF_SIGNED=true` (debug builds only;
release builds always check certificates).
